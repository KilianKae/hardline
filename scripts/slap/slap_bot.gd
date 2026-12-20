class_name SlapBot
extends RefCounted
## A Slapline bot's hands: for each card flipped it decides whether to slap
## and after how long. Reaction times are drawn per bot from its skill (its
## own mean, so two Normal bots differ), then per card from a skewed
## distribution around that mean: mostly close, sometimes slow, never
## superhuman. Bots also miss a slap now and then, and slap look-alikes by
## mistake (a queen for a jack, a 6 on a 7 for a pair).

## Per skill: [mean reaction s, spread of bot means, per-card spread, miss chance, mistake chance].
const SKILL := [
	[0.74, 0.08, 0.15, 0.20, 0.012],  # easy
	[0.56, 0.06, 0.11, 0.10, 0.004],  # normal
	[0.40, 0.04, 0.07, 0.04, 0.002],  # hard
]
const MIN_REACT := 0.19
## Test (--slap-human): every bot gets its skill's mean exactly.
static var even := false
const NAMES := ["Mara", "Otto", "Juno", "Rafe", "Ines", "Bodhi", "Kit", "Nell", "Cass", "Dex", "Wren", "Hugo",
	"Pip", "Tova", "Ziggy", "Moss"]

var skill := 1
var mean := 0.56
var spread := 0.11
var miss := 0.1
var mistake := 0.02
var rng := RandomNumberGenerator.new()

## skill 0-2, or 3 (mixed): each bot draws one of the three.
func _init(p_skill := 1, seed := 0) -> void:
	rng.seed = seed * 7919 + 17
	skill = p_skill if p_skill <= 2 else [0, 1, 1, 2][rng.randi() % 4]
	var s: Array = SKILL[skill]
	mean = maxf(MIN_REACT + 0.05, float(s[0]) + (0.0 if even else rng.randfn(0.0, float(s[1]))))
	spread = float(s[2])
	miss = float(s[3])
	mistake = float(s[4])

static func bot_name(i: int) -> String:
	return NAMES[posmod(i, NAMES.size())]

## A card was flipped; `up` is the pile's face-up run with it on top. The
## seconds until this bot slaps, or -1 for no slap.
func react(up: Array, rules: int, sudden := false) -> float:
	var hit := SlapRules.matches(up, rules)
	if hit != 0:
		if rng.randf() < miss:
			return -1.0
		# A jack alone is the easiest to see; a sandwich or a run takes a beat.
		var think := 0.0
		if not hit & (SlapRules.JACK | SlapRules.PAIR):
			think = 0.06 + 0.04 * float(skill == 0)
		return _sample() + think - (0.08 if sudden else 0.0)  # everyone leans in
	var near := SlapRules.lookalike(up, rules)
	var p := mistake * (1.0 + 4.0 * near) * (1.4 if sudden else 1.0)
	if rng.randf() < p:
		return _sample() * 0.9
	return -1.0

## Skewed: a gamma-ish tail (log-normal) above a hard floor.
func _sample() -> float:
	var t := mean * exp(rng.randfn(0.0, spread / mean))
	if rng.randf() < 0.08:
		t += rng.randf_range(0.1, 0.35)  # distracted
	return maxf(MIN_REACT, t)
