extends SceneTree
## What it takes to break a Watchtower, headless: for each soldier the fewest that bring one down,
## and what they cost beside it. Beyond All Reason's tier 1 tower of the same size, beside its
## raiders (armhlt, corhlt), falls to 1.1-1.9 times its price in tier 1 units; so must ours.
##
##   $GODOT --headless --path . -s res://tests/feud_tower_test.gd

const D = preload("res://scripts/feud/feud_data.gd")
const WANT := [1.1, 1.9]   # times the tower's price
const KINDS := [D.Unit.SPEARS, D.Unit.ARCHERS, D.Unit.RIDERS, D.Unit.AXES]

func _initialize() -> void:
	var fails := 0
	var tower: Dictionary = D.BUILDS[D.Build.TOWER]
	var cost := float(tower.iron) + float(tower.food) * 0.25
	for type: int in KINDS:
		var price := float(D.UNITS[type].iron) + float(D.UNITS[type].food) * 0.25
		var n := 1
		while n < 40 and not breaks(type, n):
			n += 1
		var share := n * price / cost
		var good: bool = share >= WANT[0] and share <= WANT[1]
		fails += int(not good)
		print("[feud-tower] %s %s bring down a tower: %.2f times its price" % ["OK  " if good else "FAIL", D.some(type, n), share])
	print("[feud-tower] %s" % ("all passed" if fails == 0 else "%d FAILED" % fails))
	quit(0 if fails == 0 else 1)

## Do `n` of them win against one tower, most times out of five?
func breaks(type: int, n: int) -> bool:
	var won := 0
	for i in 5:
		won += int(siege(type, n, i + 1))
	return won >= 3

func siege(type: int, n: int, seed_value: int) -> bool:
	var sim := FeudSim.new()
	sim.start(seed_value)
	for s in sim.sides:
		s.food = 1e6
		for t: int in s.auto:
			s.auto[t] = false
	var tower := sim._add_building(1, D.Build.TOWER, sim.snap(D.Build.TOWER, Vector2(98, 98)))
	tower.progress = 1.0
	tower.hp = tower.hp_max
	var ids := []
	for i in n:
		ids.append(sim.add_unit(0, type, tower.pos + Vector2(-32 - i / 8 * 2.3, (i % 8 - minf(n - 1, 7) * 0.5) * 2.3)).id)
	sim.order_attack(ids, tower.id)
	for i in 2400:
		sim.step()
		if not sim.buildings.has(tower.id):
			return true
		if not ids.any(func(id: int) -> bool: return sim.units.has(id)):
			return false
	return false
