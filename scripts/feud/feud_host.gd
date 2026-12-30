class_name FeudHost
extends RefCounted
## The host's part of a Feudline war with others (feudline.gd owns one while Net hosts): who sits
## where, the lobby, the orders that come in and, through FeudWire, what goes out. Seat n is side n
## of the FeudSim: even ones in the west, odd ones in the east. A bot holds every seat nobody has,
## takes over from whoever leaves, and gives its seat to whoever joins, also in the middle of a war.

const D = preload("res://scripts/feud/feud_data.gd")
const MOST_LANDS := 3
const NAMES := ["Aldric", "Isolde", "Oswin", "Rowena", "Godfrey", "Matilda"]   # the bots', by seat

## Kept while the scene is loaded anew for the next war.
static var carry: FeudHost

var game: Node
var lands := 1
var seats: Array[int] = []     # by seat: the player's Net id, 0: a bot
var names := {}                # Net id -> name
var live := false
var setup := {}
var sim: FeudSim
var bots := {}                 # seat -> FeudBot
var over: Array = []           # the F_OVER message, once it is
var _wires := {}               # team -> FeudWire.Sender
var _luck := 1
var sent := 0                  # bytes, for the tests

func _init() -> void:
	lands = FeudConfig.lands
	seats.resize(lands * 2)
	seats.fill(0)
	_sit(Net.local_id, Settings.player_name)

func seat_of(id: int) -> int:
	return seats.find(id)

func people() -> int:
	return seats.size() - seats.count(0)

func name_at(seat: int) -> String:
	return str(names.get(seats[seat], "")) if seats[seat] != 0 else "%s (bot)" % NAMES[seat]

# --- Seats -------------------------------------------------------------------------------

## The free seat that keeps the teams even; the bots of the west go first. -1: none.
func _free() -> int:
	var here := [0, 0]
	for i in seats.size():
		here[i % 2] += int(seats[i] != 0)
	var best := -1
	for i in seats.size():
		if seats[i] == 0 and not (live and sim.sides[i].lost) and (best < 0 or here[i % 2] < here[best % 2]):
			best = i
	return best

func _sit(id: int, pname: String) -> int:
	var seat := _free()
	if seat < 0 and not live and lands < MOST_LANDS:
		set_lands(lands + 1)
		seat = _free()
	if seat >= 0:
		seats[seat] = id
		names[id] = pname
	return seat

## Fewer realms than people is not possible: it stays as large as it must be.
func set_lands(n: int) -> void:
	n = clampi(n, ceili(people() / 2.0), MOST_LANDS)
	var homeless := []
	for i in range(n * 2, seats.size()):
		if seats[i] != 0:
			homeless.append(seats[i])
	var had := seats.size()
	seats.resize(n * 2)
	for i in range(had, seats.size()):
		seats[i] = 0
	lands = n
	for id: int in homeless:
		seats[_free()] = id

## Somebody wants this seat: only a bot makes room.
func ask_seat(id: int, seat: int) -> void:
	var now := seat_of(id)
	if live or seat < 0 or seat >= seats.size() or seats[seat] != 0 or now < 0:
		return
	seats[now] = 0
	seats[seat] = id
	tell()

func lobby() -> Dictionary:
	var who := []
	for i in seats.size():
		who.append([seats[i], name_at(i)])
	return {"live": live, "lands": lands, "valley": FeudConfig.valley, "skill": FeudConfig.skill, "fog": FeudConfig.fog, "seats": who, "host": Settings.player_name}

## Everybody learns how the lobby stands, this machine too.
func tell() -> void:
	for id: int in names:
		if id != Net.local_id:
			Net.send_to(id, [Proto.F_LOBBY, lobby()])
	Lan.game_tag = "feud"
	Lan.game_map = "%d v %d · %s" % [lands, lands, "war under way" if live else "in the lobby"]
	if game != null:
		game.lobby_changed(lobby())

# --- What comes in -----------------------------------------------------------------------

func handle(from: int, msg: Array) -> void:
	match int(msg[0]):
		Proto.HELLO: _hello(from, Settings.clean_name(str(msg[2])))
		Proto.F_SEAT: ask_seat(from, int(msg[1]))
		Proto.F_ORDER:
			if live and seat_of(from) >= 0:
				FeudOrders.apply(sim, seat_of(from), msg)
		Proto.F_MARK:
			if live and seat_of(from) >= 0 and (msg[1] as Vector2).is_finite():
				mark(seat_of(from), msg[1])

func _hello(from: int, pname: String) -> void:
	if names.has(from):
		return
	var seat := _sit(from, pname)
	if seat < 0 or live and sim.winner >= 0:
		if seat >= 0:
			seats[seat] = 0
			names.erase(from)
		Net.refuse(from, "This war is full" if seat < 0 else "This war has just ended: try again in a moment")
		return
	Net.accept(from)
	if live:
		bots.erase(seat)
		_hand_over(seat)
		_wires.erase(seat % 2)   # the next step tells the whole team everything
		setup.names = _who()
	Net.send_to(from, [Proto.WELCOME, from, Proto.PROTOCOL, {"game": "feud", "lobby": lobby(), "setup": _setup_for(seat) if live else {}}])
	print("[feud-host] %s joined, seat %d (%d people)" % [pname, seat, people()])
	tell()
	if live:
		game.joined(seat)

## A realm changes hands: a person starts from what a person has.
func _hand_over(seat: int) -> void:
	var s := sim.sides[seat]
	s.bonus = 1.0
	s.wits = 1.0
	for t: int in D.SKILL:
		s.auto[t] = D.SKILL[t].auto

## Who left while the scene was loading anew.
func prune() -> void:
	for id: int in names.keys():
		if id != Net.local_id and not Net.members.has(id):
			gone(id)

func gone(id: int) -> void:
	var seat := seat_of(id)
	var pname := str(names.get(id, ""))
	names.erase(id)
	if seat < 0:
		return
	seats[seat] = 0
	if live:
		_bot(seat)
		setup.names = _who()
	print("[feud-host] %s left, a bot takes seat %d" % [pname, seat])
	tell()
	if live:
		game.left(pname, seat)

func mark(seat: int, at: Vector2) -> void:
	for i in range(seat % 2, seats.size(), 2):
		if seats[i] == Net.local_id:
			game.marked(at, seat)
		elif seats[i] != 0:
			Net.send_to(seats[i], [Proto.F_MARKED, at, seat])

# --- The war -----------------------------------------------------------------------------

func _who() -> Array:
	return range(seats.size()).map(name_at)

func _bot(seat: int) -> void:
	bots[seat] = FeudBot.new(seat, FeudConfig.rival_skill(), _luck + seat * 9)

func _setup_for(seat: int) -> Dictionary:
	var out := setup.duplicate()
	out.seat = seat
	return out

func begin() -> void:
	if live:
		return
	live = true
	over = []
	_luck = FeudConfig.seed if FeudConfig.seed != 0 else randi() % 100000 + 1
	setup = {"valley": FeudConfig.pick_valley(_luck), "lands": lands, "fog": FeudConfig.fog, "names": _who(), "seat": seat_of(Net.local_id)}
	for i in seats.size():
		if seats[i] == 0:
			_bot(i)
		elif seats[i] != Net.local_id:
			Net.send_to(seats[i], [Proto.F_START, _setup_for(i)])
	print("[feud-host] a war begins: %d v %d, %d people" % [lands, lands, people()])
	game.begin(setup)
	tell()

func make_sim() -> FeudSim:
	sim = FeudSim.new()
	sim.start(_luck, setup.valley, lands)
	if setup.fog:
		sim.hide()
	return sim

func _away() -> Array:
	return range(seats.size()).filter(func(i: int) -> bool: return seats[i] != 0 and seats[i] != Net.local_id)

## After every step: each team gets its own view of it.
func after_step() -> void:
	var away := _away()
	for team in 2:
		var mine := away.filter(func(i: int) -> bool: return i % 2 == team)
		if mine.is_empty():
			_wires.erase(team)
			continue
		if not _wires.has(team):
			_wires[team] = FeudWire.Sender.new(team)
		_send(mine, (_wires[team] as FeudWire.Sender).step(sim, mine))

func _send(to: Array, msg: Array) -> void:
	for i: int in to:
		Net.send_to(seats[i], msg)
	sent += Proto.encode(msg).size() * to.size() if Settings.automated() else 0

## The war is over: the fog lifts for everybody.
func finish(history: Array) -> void:
	var away := _away()
	if away.is_empty():
		return
	var sums := sim.sides.map(func(s: FeudSim.Realm) -> Dictionary: return s.stats)
	over = [Proto.F_OVER, sim.winner, {"history": PackedVector2Array(history), "stats": sums}]
	_send(away, FeudWire.Sender.new(-1).step(sim, away))
	_send(away, over)

## Back to the lobby with everybody who is still here (the scene loads anew).
func to_lobby() -> void:
	live = false
	sim = null
	bots.clear()
	_wires.clear()
	carry = self
	game = null
	tell()
