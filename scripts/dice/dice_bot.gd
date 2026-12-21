class_name DiceBot
extends RefCounted
## A Bluffline bot: decides from the odds of its own dice. Every unseen die
## counts for a face with p = 1/6 (1/3 with wild 1s), so the chance a bid of
## q holds is P(Binomial(unseen, p) >= q - mine). It calls LIAR when the bid
## on the table looks less likely than its own best raise; it bids the raise
## most likely to hold, preferring small steps. Sometimes it bluffs: a bid
## on a face it barely holds, to throw the table off.
##
## Skill: EASY misjudges the odds (noise), never reads the table and bluffs
## at random; NORMAL plays the odds of its own dice; HARD also reads the
## others' bids (a rival bidding 4s probably holds 4s) and bluffs with care.

enum Skill { EASY, NORMAL, HARD }

const NAMES := ["Rosa", "Old Tam", "Mags", "Dutch", "Inez", "Bram", "Lou", "Vic", "Juno", "Pike",
	"Hettie", "Sal", "Cobb", "Nell", "Amos", "Wren"]
## How much one rival's bid on a face is worth, in dice (normal, hard).
const READ := [0.0, 0.1, 0.45]
const NOISE := [0.32, 0.1, 0.0]
const BLUFF := [0.24, 0.16, 0.2]
## Extra will to call liar (easy bots call wildly either way).
const CALL_BIAS := [0.0, 0.0, 0.04]
## An easy bot misjudges the odds, but never so far that it calls LIAR (or
## SPOT ON) on a bid its own dice make all but certain ("1 one" with 20 dice
## in play): it raises instead. Measured on the odds without its noise.
const SURE := 0.85
## Tests: false brings back the old easy bot (for before/after numbers).
static var sane := true
## Tests: every call any bot makes, [skill, p the bid holds (no noise), kind].
static var call_log: Array = []
static var log_calls := false

var skill := Skill.NORMAL
var rng := RandomNumberGenerator.new()
## Personality: a bluffer (up to +0.12) or a careful one.
var bluff_rate := 0.15
var nerve := 0.0

func _init(p_skill := 1, seed_value := 0) -> void:
	skill = clampi(p_skill, 0, 2) as Skill
	if seed_value != 0:
		rng.seed = seed_value
	else:
		rng.randomize()
	bluff_rate = BLUFF[skill] + rng.randf_range(-0.06, 0.1)
	nerve = rng.randf_range(-0.05, 0.05)

static func bot_name(n: int) -> String:
	return NAMES[posmod(n, NAMES.size())]

## The move for this turn: {kind: "bid", q, f} or {kind: "liar"} or
## {kind: "exact"}. `history` is this round's bids, [[id, q, f], ...].
func decide(me: int, mine: PackedInt32Array, total: int, bid_q: int, bid_f: int, history: Array,
		wild: bool, exact: bool) -> Dictionary:
	var unseen := maxi(0, total - mine.size())
	if bid_q <= 0:
		return _open(me, mine, unseen, total, history, wild)
	var p_cur := estimate(me, mine, unseen, bid_q, bid_f, history, wild)
	var options := _raises(me, mine, unseen, total, bid_q, bid_f, history, wild)
	if options.is_empty():
		return _called("liar", me, mine, unseen, bid_q, bid_f, history, wild)
	var d := _decide_call(me, mine, unseen, bid_q, bid_f, history, wild, exact, p_cur, options)
	if not d.is_empty():
		if skill == Skill.EASY and sane and str(d.kind) == "liar" and clean_p(me, mine, unseen, bid_q, bid_f, history, wild) >= SURE:
			d = {}  # all but certain: raise instead
		else:
			return _called(str(d.kind), me, mine, unseen, bid_q, bid_f, history, wild)
	var best: Dictionary = options[0]
	if rng.randf() < bluff_rate and options.size() > 1:
		var bluff := _bluff(options, mine, wild, float(best.p))
		if not bluff.is_empty():
			return {"kind": "bid", "q": int(bluff.q), "f": int(bluff.f), "bluff": true}
	return {"kind": "bid", "q": int(best.q), "f": int(best.f)}

func _called(kind: String, me: int, mine: PackedInt32Array, unseen: int, q: int, f: int, history: Array, wild: bool) -> Dictionary:
	if log_calls:
		call_log.append([int(skill), clean_p(me, mine, unseen, q, f, history, wild), kind])
	return {"kind": kind}

## How likely (q, f) holds from where this bot sits, without its noise.
func clean_p(me: int, mine: PackedInt32Array, unseen: int, q: int, f: int, history: Array, wild: bool) -> float:
	var need := float(q - DiceRules.count_in(mine, f, wild)) - _read(me, f, history)
	return clampf(_tail(unseen, DiceRules.face_p(f, wild), need), 0.0, 1.0)

## LIAR / SPOT ON, or {} to raise.
func _decide_call(me: int, mine: PackedInt32Array, unseen: int, bid_q: int, bid_f: int, history: Array,
		wild: bool, exact: bool, p_cur: float, options: Array) -> Dictionary:
	var best: Dictionary = options[0]
	# The bid on the table is false with 1 - p_cur; my best raise holds with
	# best.p (and might never be called).
	var doubt := 1.0 - p_cur
	var hold := float(best.p) + 0.06
	var p_ex := 0.0
	if exact:
		var m := DiceRules.count_in(mine, bid_f, wild)
		p_ex = DiceRules.p_exactly(unseen, DiceRules.face_p(bid_f, wild), bid_q - m)
		if skill == Skill.EASY:
			p_ex += rng.randf_range(-0.1, 0.1)
		if p_ex > 0.3 and p_ex > doubt - 0.05 and p_ex > hold - 0.15 and rng.randf() < 0.75:
			return {"kind": "exact"}
	if doubt + CALL_BIAS[skill] + nerve > hold:
		# About to challenge a bid that sits right on the odds: now and then
		# gamble on SPOT ON instead (a die back if it is dead right).
		if p_ex > 0.2 and doubt < 0.75 and rng.randf() < 0.1 + (p_ex - 0.2):
			return {"kind": "exact"}
		return {"kind": "liar"}
	# Easy bots lose their nerve now and then and call anything.
	if skill == Skill.EASY and doubt > 0.3 and rng.randf() < 0.25:
		return {"kind": "liar"}
	return {}

## How likely (q, f) holds from where this bot sits.
func estimate(me: int, mine: PackedInt32Array, unseen: int, q: int, f: int, history: Array, wild: bool) -> float:
	var need := float(q - DiceRules.count_in(mine, f, wild))
	need -= _read(me, f, history)
	var p := _tail(unseen, DiceRules.face_p(f, wild), need)
	if NOISE[skill] > 0.0:
		p += rng.randf_range(-NOISE[skill], NOISE[skill])
	return clampf(p, 0.0, 1.0)

## Dice a bot credits to rivals that bid on face f this round.
func _read(me: int, f: int, history: Array) -> float:
	if READ[skill] <= 0.0:
		return 0.0
	var seen := {}
	for h: Array in history:
		if int(h[0]) != me and int(h[2]) == f:
			seen[int(h[0])] = true
	return minf(1.5, READ[skill] * seen.size())

## P(X >= x) for a fractional x (linear between the whole numbers).
static func _tail(n: int, p: float, x: float) -> float:
	var lo := floori(x)
	var a := DiceRules.p_at_least(n, p, lo)
	var b := DiceRules.p_at_least(n, p, lo + 1)
	return lerpf(a, b, x - lo)

## Legal raises worth thinking about, best first: for each face, its
## smallest raise and the next two.
func _raises(me: int, mine: PackedInt32Array, unseen: int, total: int, q0: int, f0: int, history: Array, wild: bool) -> Array:
	var out: Array = []
	for f in range(DiceRules.lowest_face(wild), DiceRules.FACES + 1):
		var lo := DiceRules.min_qty_for(f, q0, f0)
		for q in range(lo, mini(lo + 3, total + 1)):
			var p := estimate(me, mine, unseen, q, f, history, wild)
			# Small steps keep the pressure on the next player, not on me.
			var score := p - 0.035 * (q - lo) + 0.01 * f
			out.append({"q": q, "f": f, "p": p, "score": score})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.score) > float(b.score))
	return out

## A raise on a face the bot holds little of that is not much worse than
## the best one.
func _bluff(options: Array, mine: PackedInt32Array, wild: bool, best_p: float) -> Dictionary:
	var floor_p := maxf(0.12 if skill == Skill.EASY else 0.28, best_p - (0.45 if skill == Skill.EASY else 0.2))
	var pick: Dictionary = {}
	var least := 99
	for o: Dictionary in options:
		if float(o.p) < floor_p:
			continue
		var held := DiceRules.count_in(mine, int(o.f), wild)
		if held < least or (held == least and rng.randf() < 0.4):
			least = held
			pick = o
	return pick

func _open(me: int, mine: PackedInt32Array, unseen: int, total: int, history: Array, wild: bool) -> Dictionary:
	var best_f := DiceRules.lowest_face(wild)
	var best_m := -1
	for f in range(DiceRules.lowest_face(wild), DiceRules.FACES + 1):
		var m := DiceRules.count_in(mine, f, wild)
		if m > best_m or (m == best_m and rng.randf() < 0.5):
			best_m = m
			best_f = f
	var f := best_f
	if rng.randf() < bluff_rate:
		f = rng.randi_range(DiceRules.lowest_face(wild), DiceRules.FACES)
	var m := DiceRules.count_in(mine, f, wild)
	var expect := unseen * DiceRules.face_p(f, wild)
	var bold := rng.randf_range(0.35, 0.8) if skill != Skill.EASY else rng.randf_range(0.2, 1.1)
	var q := clampi(m + floori(expect * bold), 1, maxi(1, total))
	# Never open on something this bot itself thinks is a long shot.
	while q > 1 and estimate(me, mine, unseen, q, f, history, wild) < 0.45:
		q -= 1
	return {"kind": "bid", "q": q, "f": f}

## Seconds a bot sits on its move: quick on easy calls, longer when it is
## close (the table sees it think).
func think_time(p_close: float) -> float:
	var base := rng.randf_range(0.7, 1.5) + (0.3 if skill == Skill.HARD else 0.0)
	return base + 1.1 * (1.0 - absf(p_close - 0.5) * 2.0) * rng.randf()
