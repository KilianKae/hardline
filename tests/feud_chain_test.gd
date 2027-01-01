extends SceneTree
## Feudline's building chains (Shift) through half-built sites: headless, in seconds.
##
##   $GODOT --headless --path . -s res://tests/feud_chain_test.gd

const D = preload("res://scripts/feud/feud_data.gd")
const Do = FeudSim.Do
var fails := 0
var count := 0

func ok(good: bool, what: String) -> void:
	count += 1
	if not good:
		fails += 1
	print("[feud-chain] %s %s" % ["OK  " if good else "FAIL", what])

func fresh() -> FeudSim:
	var sim := FeudSim.new()
	sim.start(3)
	sim.sides[0].iron = 3000.0
	sim.sides[0].food = 6000.0
	return sim

func run(sim: FeudSim, seconds: float) -> void:
	var to := sim.time + seconds
	while sim.time < to and sim.winner < 0:
		sim.step()

## Free ground for a building near `off` metres from home.
func spot(sim: FeudSim, type: int, off: Vector2) -> Vector2i:
	for r in 12:
		for i in 16:
			var at := sim.snap(type, FeudMap.center(FeudMap.base(0)) + off + Vector2.from_angle(i * TAU / 16.0) * r * 2.0)
			if sim.why_not(0, type, at) == "":
				return at
	return Vector2i(-1, -1)

func at_work(sim: FeudSim, type: int, off: Vector2) -> FeudSim.Building:
	sim.order_build([sim.lord(0).id], type, spot(sim, type, off))
	while sim.side_buildings(0, type).is_empty() and sim.time < 60.0:
		sim.step()
	run(sim, 3.0)
	return sim.side_buildings(0, type)[0]

func _initialize() -> void:
	through()
	by_himself()
	stale()
	yard()
	twice()
	cut()
	cut_last()
	next()
	print("[feud-chain] %s" % ("all %d passed" % count if fails == 0 else "%d of %d FAILED" % [fails, count]))
	quit(0 if fails == 0 else 1)

func through() -> void:
	var sim := fresh()
	var lord := sim.lord(0)
	var farm := at_work(sim, D.Build.FARM, Vector2(16, 14))
	ok(not farm.done(), "a farm stands half built")
	sim.order_build([lord.id], D.Build.TOWER, spot(sim, D.Build.TOWER, Vector2(16, -14)))
	sim.order_help([lord.id], farm.id, true)
	ok(lord.orders.size() == 2 and sim.site_of(0, lord.orders[1]) == farm, "it can be lined up behind something new")
	run(sim, 120.0)
	var towers := sim.side_buildings(0, D.Build.TOWER)
	ok(towers.size() == 1 and towers[0].done() and farm.done() and lord.orders.is_empty(), "and both get finished")

func by_himself() -> void:
	var sim := fresh()
	var lord := sim.lord(0)
	var farm := at_work(sim, D.Build.FARM, Vector2(16, 14))
	sim.order_stop([lord.id])
	run(sim, 2.0)
	ok(lord.orders.is_empty() and lord.site == farm.id, "without orders he helps by himself")
	sim.order_build([lord.id], D.Build.TOWER, spot(sim, D.Build.TOWER, Vector2(16, -14)), true)
	ok(lord.orders.size() == 2 and int(lord.orders[0].do) == Do.HELP and int(lord.orders[0].target) == farm.id, "lining something up keeps that site first")
	run(sim, 1.0)
	var before := farm.progress
	run(sim, 3.0)
	ok(farm.progress > before, "and he stays at it")
	sim.order_stop([lord.id])
	run(sim, 2.0)
	sim.order_build([lord.id], D.Build.TOWER, spot(sim, D.Build.TOWER, Vector2(16, -14)))
	ok(lord.orders.size() == 1, "without Shift he leaves it")

func stale() -> void:
	var sim := fresh()
	var lord := sim.lord(0)
	var farm := at_work(sim, D.Build.FARM, Vector2(16, 14))
	sim.order_stop([lord.id])
	run(sim, 2.0)
	sim.order_move([lord.id], FeudMap.center(FeudMap.base(0)) + Vector2(-30, -20))
	run(sim, 30.0)
	sim.order_move([lord.id], FeudMap.center(FeudMap.base(0)) + Vector2(-24, -20), false, true)
	ok(not farm.done() and lord.orders.size() == 1 and int(lord.orders[0].do) == Do.MOVE, "a site he left long ago does not call him back")

func yard() -> void:
	var sim := fresh()
	var lord := sim.lord(0)
	var y := at_work(sim, D.Build.YARD, Vector2(16, 14))
	sim.order_help([lord.id], y.id)
	run(sim, 90.0)
	ok(y.done() and lord.orders.size() == 1, "alone, helping a yard goes on once it stands")
	sim.order_build([lord.id], D.Build.TOWER, spot(sim, D.Build.TOWER, Vector2(16, -14)), true)
	run(sim, 60.0)
	ok(sim.side_buildings(0, D.Build.TOWER).size() == 1 and lord.orders.is_empty(), "with more lined up he goes on to that")

func twice() -> void:
	var sim := fresh()
	var lord := sim.lord(0)
	var farm := at_work(sim, D.Build.FARM, Vector2(16, 14))
	sim.order_help([lord.id], farm.id, true)
	ok(lord.orders.size() == 1, "the site he builds is not lined up a second time")
	sim.order_stop([lord.id])
	run(sim, 2.0)
	sim.order_help([lord.id], farm.id, true)
	sim.order_help([lord.id], farm.id, true)
	ok(lord.orders.size() == 1 and int(lord.orders[0].do) == Do.HELP, "nor however often it is clicked")

## Three towers' tiles near home, with room between them.
func towers(sim: FeudSim) -> Array:
	return [Vector2(16, -14), Vector2(26, 0), Vector2(16, 14)].map(func(off: Vector2) -> Vector2i: return spot(sim, D.Build.TOWER, off))

func tiles(c: FeudSim.Unit) -> Array:
	return c.orders.map(func(o: Dictionary) -> Variant: return o.get("tile"))

func cut() -> void:
	const T := D.Build.TOWER
	var sim := fresh()
	var lord := sim.lord(0)
	var mason := sim.add_unit(0, D.Unit.MASONS, lord.pos + Vector2(2, 2))
	var t := towers(sim)
	for at: Vector2i in t:
		sim.order_build([lord.id], T, at, FeudSim.Place.LAST)
	sim.order_build([lord.id], T, t[1], FeudSim.Place.LAST)
	ok(tiles(lord) == t, "a planned site is on a chain only once")
	sim.order_build([mason.id], T, t[2])
	sim.order_cut([lord.id, mason.id], T, t[1])
	ok(tiles(lord) == [t[0], t[2]] and tiles(mason) == [t[2]], "one from the middle goes, whoever does not have it is left alone")
	sim.order_cut([lord.id, mason.id], T, t[2])
	ok(tiles(lord) == [t[0]] and mason.orders.is_empty(), "one goes off both chains")
	sim.order_build([lord.id], T, t[2], FeudSim.Place.LAST)
	while sim.side_buildings(0, T).is_empty() and sim.time < 60.0:
		sim.step()
	run(sim, 2.0)
	var begun: FeudSim.Building = sim.side_buildings(0, T)[0]
	var iron: float = sim.sides[0].iron
	sim.order_cut([lord.id], T, t[0])
	ok(tiles(lord) == [t[2]] and sim.sides[0].iron == iron and sim.buildings.has(begun.id), "the one he is at: on to the next, the walls stay, nothing is paid back")
	sim.order_cut([lord.id], T, Vector2i(3, 3))
	sim.order_cut([lord.id], D.Build.FARM, t[2])
	ok(tiles(lord) == [t[2]], "what is not on it changes nothing")
	run(sim, 120.0)
	ok(sim.side_buildings(0, T).any(func(b: FeudSim.Building) -> bool: return b.tile == t[2] and b.done()) and not begun.done(), "he builds the next and leaves the other be")

func cut_last() -> void:
	var sim := fresh()
	var lord := sim.lord(0)
	var farm := at_work(sim, D.Build.FARM, Vector2(16, 14))
	sim.order_cut([lord.id], farm.type, farm.tile)
	var before := farm.progress
	run(sim, 8.0)
	ok(lord.orders.is_empty() and farm.progress == before, "his only site taken off: he does not go back to it by himself")
	sim.order_help([lord.id], farm.id, FeudSim.Place.LAST)
	run(sim, 1.0)
	ok(farm.progress > before, "told to, he does")
	sim.order_cut([lord.id], farm.type, farm.tile)
	sim.order_stop([lord.id])
	run(sim, 2.0)
	ok(lord.site == farm.id, "a new start, and he helps of his own accord as ever")
	sim.order_help([lord.id], farm.id)
	sim._remove_building(farm)
	sim.order_cut([lord.id], farm.type, farm.tile)
	run(sim, 1.0)
	ok(lord.orders.is_empty(), "a site that is gone does no harm")

func next() -> void:
	const T := D.Build.TOWER
	const NEXT := FeudSim.Place.NEXT
	var sim := fresh()
	var lord := sim.lord(0)
	var t := towers(sim)
	sim.order_build([lord.id], T, t[0], NEXT)
	ok(tiles(lord) == [t[0]], "next, with nothing to do, is now")
	sim.order_build([lord.id], T, t[1], FeudSim.Place.LAST)
	sim.order_build([lord.id], T, t[2], NEXT)
	ok(tiles(lord) == [t[0], t[2], t[1]], "next comes behind the work at hand, ahead of the rest")
	sim.order_build([lord.id], T, t[1], NEXT)
	ok(tiles(lord) == [t[0], t[1], t[2]], "one that waits already moves up")
	sim.order_build([lord.id], T, t[0], NEXT)
	ok(tiles(lord) == [t[0], t[1], t[2]], "the one at hand stays")
	sim.order_move([lord.id], lord.pos + Vector2(6, 0), false, NEXT)
	ok(lord.orders.size() == 4 and int(lord.orders[1].do) == Do.MOVE, "a march can come next too")

	var other := fresh()
	var chief := other.lord(0)
	var farm := at_work(other, D.Build.FARM, Vector2(16, 14))
	other.order_stop([chief.id])
	run(other, 2.0)
	other.order_build([chief.id], T, spot(other, T, Vector2(16, -14)), NEXT)
	ok(chief.orders.size() == 2 and other.site_of(0, chief.orders[0]) == farm, "the site he helps at unasked is finished first")
