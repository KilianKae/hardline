class_name DiceRules
extends RefCounted
## Bluffline's rules, pure and headless (the host, the bots, the views and
## the tests all use these). Traditional liar's dice:
##
## - Everyone rolls their dice hidden under a cup.
## - In turn, players bid on how many dice on the whole table show a face
##   ("four 5s"). A bid must go higher: more dice, or as many of a higher face.
## - Instead of bidding, the player in turn calls LIAR on the last bid. Every
##   cup lifts and the dice showing that face are counted. Fewer than bid:
##   the bidder loses a die. At least as many: the caller loses one.
## - Optional: 1s are wild (count as any face; nobody bids on 1s then).
## - Optional: SPOT ON, a call that the count is exactly the bid. Right: the
##   caller gets a die back (never above the starting count). Wrong: the
##   caller loses one.
## - A player out of dice is out. The last player with dice wins.

const FACES := 6
const START_DICE := 5
const MAX_DICE := 5

enum Call { LIAR, EXACT }

## The reveal: the cups lift (LIFT), the matching dice are counted one by
## one (`count_schedule`), the verdict holds (VERDICT), the lost die leaves
## the table (REMOVE). Host and clients use the same numbers.
const LIFT := 1.25
const VERDICT := 2.2
const REMOVE := 1.0
## Gap between two counted dice: the first ones slow, then faster.
const STEP_SLOW := 0.52
const STEP_FAST := 0.24
## Extra suspense before the die that would make the bid good, and after the
## last die when the count falls short.
const SUSPENSE := 0.55

static func lowest_face(wild: bool) -> int:
	return 2 if wild else 1

static func face_ok(face: int, wild: bool) -> bool:
	return face >= lowest_face(wild) and face <= FACES

## Whether (q, f) may follow the bid (q0, f0) (q0 0: no bid yet), with
## `total` dice on the table.
static func is_raise(q: int, f: int, q0: int, f0: int, wild: bool, total: int) -> bool:
	if not face_ok(f, wild) or q < 1 or q > total:
		return false
	if q0 <= 0:
		return true
	return q > q0 or (q == q0 and f > f0)

## The smallest bid on face `f` that beats (q0, f0).
static func min_qty_for(f: int, q0: int, f0: int) -> int:
	if q0 <= 0:
		return 1
	return q0 if f > f0 else q0 + 1

## The smallest legal raise as Vector2i(q, f), or (0, 0) if none fits on
## the table.
static func min_raise(q0: int, f0: int, wild: bool, total: int) -> Vector2i:
	var lo := lowest_face(wild)
	var r := Vector2i(1, lo) if q0 <= 0 else (Vector2i(q0, f0 + 1) if f0 < FACES else Vector2i(q0 + 1, lo))
	return r if r.x <= total else Vector2i.ZERO

static func matches(die: int, face: int, wild: bool) -> bool:
	return die == face or (wild and die == 1 and face != 1)

static func count_in(dice: PackedInt32Array, face: int, wild: bool) -> int:
	var n := 0
	for d in dice:
		if matches(d, face, wild):
			n += 1
	return n

## Chance one unseen die counts for `face`.
static func face_p(face: int, wild: bool) -> float:
	return 2.0 / FACES if wild and face != 1 else 1.0 / FACES

static func _choose(n: int, k: int) -> float:
	if k < 0 or k > n:
		return 0.0
	k = mini(k, n - k)
	var c := 1.0
	for i in range(k):
		c = c * float(n - i) / float(i + 1)
	return c

## P(X == k) for X ~ Binomial(n, p).
static func p_exactly(n: int, p: float, k: int) -> float:
	if k < 0 or k > n:
		return 0.0
	return _choose(n, k) * pow(p, k) * pow(1.0 - p, n - k)

## P(X >= k) for X ~ Binomial(n, p).
static func p_at_least(n: int, p: float, k: int) -> float:
	if k <= 0:
		return 1.0
	if k > n:
		return 0.0
	var s := 0.0
	for i in range(k, n + 1):
		s += p_exactly(n, p, i)
	return clampf(s, 0.0, 1.0)

static func roll(n: int, rng: RandomNumberGenerator) -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in range(n):
		out.append(rng.randi_range(1, FACES))
	out.sort()
	return out

## Seconds from the start of the count to each counted die (m of them), for
## a bid of q. The die that reaches q waits a little longer.
static func count_schedule(m: int, q: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var t := 0.0
	for i in range(m):
		var step := lerpf(STEP_SLOW, STEP_FAST, clampf(i / 7.0, 0.0, 1.0))
		if i + 1 == q and q > 1:
			step += SUSPENSE
		t += step
		out.append(t)
	return out

## How long the count runs (to the last tick, plus a beat).
static func count_time(m: int, q: int) -> float:
	var s := count_schedule(m, q)
	var t := s[s.size() - 1] if s.size() > 0 else 0.0
	return t + (SUSPENSE + 0.35 if m < q else 0.45)

static func reveal_time(m: int, q: int) -> float:
	return LIFT + count_time(m, q) + VERDICT + REMOVE

static func face_word(f: int, plural := true) -> String:
	var w: String = ["", "one", "two", "three", "four", "five", "six"][clampi(f, 0, 6)]
	if not plural:
		return w
	return "sixes" if f == 6 else w + "s"

static func qty_word(q: int) -> String:
	const W := ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
		"eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen", "twenty"]
	return W[q] if q >= 0 and q < W.size() else str(q)

## "four 5s", "one 6".
static func bid_text(q: int, f: int) -> String:
	return "%s %d%s" % [qty_word(q), f, "s" if q != 1 else ""]
