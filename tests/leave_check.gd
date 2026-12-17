extends Node
## The checks of tests/leave_test.gd (see there), loaded at run time once
## the autoloads exist.

const TIMEOUT := 120.0

## Scripted input: stands still, never fires.
class Brain extends RefCounted:
	func think(me: Player, _delta: float) -> Dictionary:
		return {"move": Vector2.ZERO, "aim": me.global_position + Vector2.RIGHT * 100.0, "fire": false,
			"dash": false, "grenade": false, "slot": -1, "cycle": 0, "last": false, "reload": false}

var arena: Node
var server: MatchServer
var failures: Array[String] = []
var passed: Array[String] = []
var _elapsed := 0.0
var _done := false

func _ready() -> void:
	_run()

func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed > TIMEOUT and not _done:
		failures.append("timed out")
		_finish()

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout

func _until(check: Callable, limit: float) -> bool:
	var t := 0.0
	while not check.call():
		await _wait(0.1)
		t += 0.1
		if t > limit or _done:
			return false
	return true

func _expect(label: String, ok: bool) -> void:
	if ok:
		passed.append(label)
	else:
		failures.append(label)

func _bot() -> Player:
	for p: Player in (arena.get("players") as Dictionary).values():
		if p.is_bot and p.alive and p.owned:
			return p
	return null

func _run() -> void:
	await _until(func() -> bool:
		arena = get_tree().current_scene
		return arena != null and arena.get("server") != null and (arena.get("server") as MatchServer).phase == MatchServer.Phase.PLAYING \
			and _bot() != null, 20.0)
	server = arena.get("server")
	if server == null or server.mode.id != "koth":
		failures.append("needs a King of the Hill host (--mode=koth)")
		_finish()
		return
	await _wait(1.0)
	var leaver := _bot()
	var id := leaver.id
	var rec: MatchServer.Rec = server.players[id]
	leaver.bot = Brain.new()
	# Everyone else waits far from the hill: the leaver holds it alone.
	var koth := server.mode as ModeKoth
	var hill: Vector2 = koth.zones[koth.hill].center
	for p: Player in (arena.get("players") as Dictionary).values():
		if p != leaver and p.alive:
			var r: MatchServer.Rec = server.players[p.id]
			r.alive = false
			r.respawn_at = MatchServer.now() + 60.0
	_place(leaver, hill)
	# The rocket launcher (the pad's next one waits on it), a power-up, a bounty.
	rec.clip[Weapons.ROCKET] = int(Weapons.def(Weapons.ROCKET).mag)
	leaver.take_weapon(Weapons.ROCKET)
	var slot: ArsenalServer.Slot = server.arsenal.slots[Powerups.SLOT_WEAPON]
	var has_pad := not slot.pads.is_empty()
	if has_pad:
		slot.pad = 0
		slot.ready = false
		slot.waiting = false
		slot.due = MatchServer.now() - 0.01
	server.arsenal._give_power(rec, Powerups.Kind.HASTE)
	server.mode._stat(id).streak = GameMode.BOUNTY_STREAK
	await _wait(2.5)
	var view: ModeView = arena.get("modes")
	var pups: Powerups = (arena.get("arsenal") as Arsenal).powerups
	_expect("holds the hill", koth.holder == id)
	_expect("bounty flag seen", (view.flags_of(id) & Proto.FLAG_BOUNTY) != 0)
	_expect("power-up seen", pups.kind_of(id) == Powerups.Kind.HASTE)
	if has_pad:
		_expect("power weapon waits on the holder", slot.waiting)
	# The seat empties (as when a human leaves: the record goes, a bot fills).
	# The new bot takes the lowest free id, often this one: compare objects.
	var arms: Variant = server.arsenal.arms.get(id)
	var stat: Variant = server.mode._stats.get(id)
	var line: Variant = server.stats._line(id)
	line.streak = GameMode.BOUNTY_STREAK
	server._remove_bot(id)
	server.fill_bots()
	await _wait(2.0)
	_expect("gone from the host's players", server.players.get(id) != rec)
	_expect("gone from the arena", (arena.get("players") as Dictionary).get(id) != leaver and not is_instance_valid(leaver))
	_expect("arsenal forgot it", arms != null and server.arsenal.arms.get(id) != arms)
	_expect("mode forgot it", stat != null and server.mode._stats.get(id) != stat and int(koth.points.get(id, 0)) < 2)
	_expect("award numbers forgotten", server.stats._lines.get(id) != line)
	_expect("hill holder moved on", koth.holder != id)
	_expect("power-up holder cleared", pups.kind_of(id) < 0)
	_expect("mode flags cleared", view.flags_of(id) == 0)
	if has_pad:
		_expect("power weapon countdown restarted", not slot.waiting and (slot.due > 0.0 or slot.ready))
	_expect("a bot took the seat", server.players.size() == 1 + Settings.bot_count)
	for r: MatchServer.Rec in server.players.values():
		if not r.alive and r.respawn_at > MatchServer.now() + 10.0:
			r.respawn_at = MatchServer.now() + 0.5
	# Leave in the middle of the vote, after voting.
	server.time_left = 0.5
	if not await _until(func() -> bool: return server.phase == MatchServer.Phase.VOTE, 25.0):
		failures.append("no vote")
		_finish()
		return
	await _until(func() -> bool:
		for r: MatchServer.Rec in server.players.values():
			if r.bot and server.flow.votes.has(r.id):
				return true
		return false, 5.0)
	var voter := -1
	for r: MatchServer.Rec in server.players.values():
		if r.bot and server.flow.votes.has(r.id):
			voter = r.id
	_expect("a bot voted", voter >= 0)
	if voter >= 0:
		server._remove_bot(voter)
		server.fill_bots()
		_expect("its vote is gone", not server.flow.votes.has(voter))
		_expect("the new bot votes", await _until(func() -> bool: return server.flow.votes.has(voter) \
			or server.phase != MatchServer.Phase.VOTE, 4.0) and server.flow.votes.has(voter))
	_expect("the next match counts down", await _until(func() -> bool: return server.phase == MatchServer.Phase.COUNTDOWN, 15.0))
	_expect("and plays", await _until(func() -> bool: return server.phase == MatchServer.Phase.PLAYING, 6.0))
	_finish()

## Puts a player (and the host's record of it) at `pos`.
func _place(p: Player, pos: Vector2) -> void:
	var rec: MatchServer.Rec = server.players[p.id]
	p.correct(pos)
	rec.pos = pos
	rec.history.clear()
	rec.budget = MatchServer.MOVE_CAP
	rec.air_link = -1
	rec.last_state_time = MatchServer.now()
	rec.last_seq = int(p.get("_seq"))

func _finish() -> void:
	if _done:
		return
	_done = true
	print("[leave] passed=%d failed=%d :: %s%s" % [passed.size(), failures.size(), ", ".join(passed),
		"" if failures.is_empty() else " || FAILED: " + "; ".join(failures)])
	if failures.is_empty():
		Audio.quit_game()  # stops the music and pools: nothing left at exit
	else:
		get_tree().quit(1)
