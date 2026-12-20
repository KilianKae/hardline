class_name DiceHuman
extends Node
## A model of a person at the table, for playtests (`--dice-human=<0..2>`).
## It plays only through real key presses (Input.parse_input_event: arrow
## keys on the picker, Enter to bid, L for LIAR, E for SPOT ON) at human
## reaction times, and judges from what the screen shows: its own dice, the
## bid, the dice in play. Rough mental maths, no probability tables:
## "about one die in six shows a face; plus mine".
##
## 0 = newcomer (slow, sloppy, never says spot on), 1 = casual, 2 = sharp.

var game: DiceGame
var level := 1
var brain: Brain
var _plan: Dictionary = {}
var _wait := -1.0
var _my_turn_round := -1
var _presses := 0
var _turns := 0
var _seen_results := -1
var places: Array = []

const THINK := [[3.0, 7.0], [2.0, 5.0], [1.2, 3.5]]
const KEY_GAP := [[0.25, 0.45], [0.16, 0.3], [0.12, 0.22]]
var rng := RandomNumberGenerator.new()

func _init(g: DiceGame, p_level: int) -> void:
	game = g
	level = clampi(p_level, 0, 2)
	rng.seed = 5150 + level
	brain = Brain.new(level, 6151 + level)

func _process(delta: float) -> void:
	var r: float = game.rate()
	var me: int = game.my_turn()
	if me != 0 and game.phase == DiceServer.Phase.BID:
		if _my_turn_round != int(game.round_no) * 1000 + game.history.size():
			# A fresh turn: look at the table, think.
			_my_turn_round = int(game.round_no) * 1000 + game.history.size()
			_turns += 1
			_plan = {}
			_wait = rng.randf_range(THINK[level][0], THINK[level][1])
		_wait -= delta * r
		if _wait <= 0.0:
			if _plan.is_empty():
				_plan = _decide(me)
			_act()
			_wait = rng.randf_range(KEY_GAP[level][0], KEY_GAP[level][1])
	if game.phase == DiceServer.Phase.RESULTS and int(game.match_no) != _seen_results and not game.results.is_empty():
		_seen_results = int(game.match_no)
		for row: Array in game.results:
			if game.is_local(int(row[0])):
				places.append(int(row[4]))
				print("[dice-human] level %d, match %d: place %d of %d (%d turns, %d key presses so far)" % [level, int(game.match_no),
					int(row[4]), game.results.size(), _turns, _presses])

func _decide(me: int) -> Dictionary:
	var d := brain.decide(me, game.dice.get(me, PackedInt32Array()), game.total_dice(), int(game.bid_q), int(game.bid_f),
		game.history, game.wild(), bool(game.rules.get("exact", false)))
	match str(d.kind):
		"liar": return {"key": KEY_L}
		"exact": return {"key": KEY_E}
	return {"q": int(d.q), "f": int(d.f)}

## One key press towards the plan.
func _act() -> void:
	if _plan.has("key"):
		_press(int(_plan.key))
		_plan = {"done": true}
		return
	if _plan.has("done"):
		return
	var f := int(_plan.f)
	var q := int(_plan.q)
	if _presses > 400 * (_turns + 1):
		return
	if int(game.pick_f) != f:
		var lo := DiceRules.lowest_face(game.wild())
		var n := 7 - lo
		var right := posmod(f - int(game.pick_f), n)
		_press(KEY_RIGHT if right <= n - right else KEY_LEFT)
	elif int(game.pick_q) < q:
		_press(KEY_UP)
	elif int(game.pick_q) > q:
		_press(KEY_DOWN)
	else:
		_press(KEY_ENTER)
		_plan = {"done": true}

func _press(k: Key) -> void:
	_presses += 1
	for down in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		ev.keycode = k
		ev.pressed = down
		Input.parse_input_event(ev)

## The judgement itself, without the hands (the balance test plays it
## against bots headless): same moves as DiceBot.decide().
class Brain:
	extends RefCounted
	const NOISE := [1.8, 1.0, 0.5]
	## How far over my guess a bid must be before I call it, in spreads
	## (one spread is about the square root of a sixth of the hidden dice).
	const DOUBT := [0.9, 0.9, 0.9]
	## Dice I credit to a rival who bid this face (people read the table).
	const READ := [0.0, 0.2, 0.4]
	var level := 1
	## Tests file wins under 10 + level.
	var skill := 11
	var rng := RandomNumberGenerator.new()

	func _init(p_level: int, seed_value: int) -> void:
		level = clampi(p_level, 0, 2)
		skill = 10 + level
		rng.seed = seed_value

	## What a person would make of the table: one die in six, plus mine.
	func _guess(f: int, mine: PackedInt32Array, unseen: int, wild: bool) -> float:
		var p := 1.0 / 3.0 if wild and f != 1 else 1.0 / 6.0
		return DiceRules.count_in(mine, f, wild) + unseen * p + rng.randf_range(-NOISE[level], NOISE[level]) * 0.5

	func _read(me: int, f: int, history: Array) -> float:
		var seen := {}
		for h: Array in history:
			if int(h[0]) != me and int(h[2]) == f:
				seen[int(h[0])] = true
		return minf(1.2, READ[level] * seen.size())

	func decide(me: int, mine: PackedInt32Array, total: int, q0: int, f0: int, history: Array, wild: bool, exact: bool) -> Dictionary:
		var unseen := total - mine.size()
		var lo := DiceRules.lowest_face(wild)
		var spread := maxf(0.8, sqrt(unseen * (1.0 / 3.0 if wild else 1.0 / 6.0)))
		var doubt: float = DOUBT[level] * spread
		if q0 > 0:
			var g := _guess(f0, mine, unseen, wild) + _read(me, f0, history)
			if exact and level > 0 and absf(float(q0) - g) < 0.35 and rng.randf() < 0.25:
				return {"kind": "exact"}
			if float(q0) > g + doubt:
				return {"kind": "liar"}
		# The raise that feels safest: the face I hold most, smallest legal count.
		var best := {}
		var best_score := -99.0
		for f in range(lo, 7):
			var q := DiceRules.min_qty_for(f, q0, f0) if q0 > 0 else maxi(1, floori(_guess(f, mine, unseen, wild) * rng.randf_range(0.6, 0.95)))
			if q > total:
				continue
			var score := _guess(f, mine, unseen, wild) + _read(me, f, history) - q
			if level > 0 and DiceRules.count_in(mine, f, wild) == 0 and rng.randf() < 0.1:
				score += 1.0  # a little bluff
			if score > best_score:
				best_score = score
				best = {"q": q, "f": f}
		if best.is_empty() or (q0 > 0 and best_score < -doubt):
			return {"kind": "liar"} if q0 > 0 else {"kind": "bid", "q": 1, "f": lo}
		return {"kind": "bid", "q": int(best.q), "f": int(best.f)}
