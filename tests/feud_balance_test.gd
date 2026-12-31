extends SceneTree
## Every kind of soldier against every other at equal price, headless, beside what the same fight
## gives in Beyond All Reason. +0.40 means: the first wins with 40% of his worth left.
##
##   $GODOT --headless --path . -s res://tests/feud_balance_test.gd [-- --part=0/4]
##
## WANT comes from a small simulation of BAR's own units (unit files, December 2026; energy at 70 to
## a metal): range, speed, reload, flight of the shells, splash and keeping one's distance, with
## equal money on both sides. Who stands for whom: riders - Pawn and Grunt; archers - Rocketeer;
## spearmen - Mace; axemen - Centurion; men-at-arms - Welder and Can; crossbowmen - Hound and
## Sniper; knights - Bull and Jaguar; elephants - Razorback; the Walking Keep - Juggernaut.
## Where BAR has no answer (a braced spear, a horse among bowmen) the medieval one stands: marked *.

const D = preload("res://scripts/feud/feud_data.gd")
const U := D.Unit
const NEAR := 0.25          # so far from BAR a fight may be, and
const NEAR_GREAT := 0.4     # a Great Work's, which is one man against a crowd
const PURSES := [350.0, 700.0, 1400.0]   # a skirmish, a fight, a battle
const WANT := [
	[U.SPEARS, U.RIDERS, 0.3], [U.RIDERS, U.ARCHERS, 0.3],   # *
	[U.ARCHERS, U.AXES, 0.4], [U.AXES, U.SPEARS, 0.25],      # *
	[U.SPEARS, U.ARCHERS, 0.1], [U.RIDERS, U.AXES, 0.3],
	[U.ARMS, U.SPEARS, 0.4], [U.ARMS, U.AXES, 0.3], [U.ARMS, U.ARCHERS, 0.2], [U.ARMS, U.RIDERS, -0.2],
	[U.CROSSBOWS, U.ARMS, 0.3], [U.CROSSBOWS, U.SPEARS, 0.0], [U.CROSSBOWS, U.AXES, 0.1], [U.CROSSBOWS, U.ARCHERS, 0.2], [U.CROSSBOWS, U.RIDERS, -0.4],
	[U.KNIGHTS, U.CROSSBOWS, 0.35], [U.KNIGHTS, U.ARMS, -0.1], [U.KNIGHTS, U.SPEARS, -0.35],   # *
	[U.KNIGHTS, U.AXES, 0.2], [U.KNIGHTS, U.ARCHERS, 0.35], [U.KNIGHTS, U.RIDERS, 0.1],
	[U.ELEPHANTS, U.SPEARS, -0.5], [U.ELEPHANTS, U.ARCHERS, -0.3], [U.ELEPHANTS, U.RIDERS, -0.2], [U.ELEPHANTS, U.AXES, -0.2],
	[U.ELEPHANTS, U.ARMS, -0.3], [U.ELEPHANTS, U.CROSSBOWS, 0.0], [U.ELEPHANTS, U.KNIGHTS, 0.0],
	[U.BASTION, U.SPEARS, -0.45], [U.BASTION, U.ARCHERS, 0.0], [U.BASTION, U.RIDERS, 0.0], [U.BASTION, U.AXES, -0.45],
	[U.BASTION, U.ARMS, -0.5], [U.BASTION, U.CROSSBOWS, 0.1], [U.BASTION, U.KNIGHTS, 0.1],
]

## Iron felled for each iron spent in two like armies of all levies: BAR's figures, and how far off
## (as a factor) ours may be. Bowmen shoot over the men in front and blades must touch, so archers
## stay above BAR and riders below.
const MIXED := {U.SPEARS: [0.95, 1.6], U.AXES: [0.6, 1.6], U.ARCHERS: [1.3, 1.7], U.RIDERS: [0.5, 2.6]}

func _initialize() -> void:
	var part := [0, 1]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--part="):
			part = [a.get_slice("=", 1).get_slice("/", 0).to_int(), a.get_slice("/", 1).to_int()]
	var fails := 0
	for i in WANT.size():
		if i % int(part[1]) != int(part[0]):
			continue
		var w: Array = WANT[i]
		var got := even(w[0], w[1])
		var good := absf(got - float(w[2])) <= (NEAR_GREAT if D.UNITS[w[0]].has("great") else NEAR)
		fails += int(not good)
		print("[feud-balance] %s %-12s v %-12s %+.2f   BAR %+.2f" % ["OK  " if good else "FAIL", D.UNITS[w[0]].name, D.UNITS[w[1]].name, got, w[2]])
	if int(part[0]) == 0:
		var kills: Dictionary = load("res://tests/feud_mixed.gd").kills(false)
		for t: int in MIXED:
			var good := absf(log(float(kills[t]) / float(MIXED[t][0]))) <= log(float(MIXED[t][1]))
			fails += int(not good)
			print("[feud-balance] %s %-12s in a mixed army fells %.2f times his price   BAR %.2f" % ["OK  " if good else "FAIL", D.UNITS[t].name, kills[t], MIXED[t][0]])
	print("[feud-balance] %s" % ("all passed" if fails == 0 else "%d FAILED" % fails))
	quit(0 if fails == 0 else 1)

static func price(t: int) -> float:
	return float(D.UNITS[t].iron) + float(D.UNITS[t].food) * 0.25

## The mean of fights of three sizes for the same money.
static func even(a: int, b: int) -> float:
	var match_test: GDScript = load("res://tests/feud_match_test.gd")
	if D.UNITS[a].has("great"):
		return match_test.duel({a: 1}, {b: roundi(price(a) / price(b))})
	var sum := 0.0
	for purse: float in PURSES:
		sum += match_test.duel({a: roundi(purse / price(a))}, {b: roundi(purse / price(b))}) / PURSES.size()
	return sum
