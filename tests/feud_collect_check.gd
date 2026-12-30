extends "res://tests/feud_play_check.gd"
## The checks of feud_collect_test.gd.

func fresh() -> FeudSim:
	var sim := FeudSim.new()
	sim.start(3)
	return sim

func run(sim: FeudSim, seconds: float) -> void:
	var to := sim.time + seconds
	while sim.time < to and sim.winner < 0:
		sim.step()

## The tile of this ground nearest to p that somebody gets to.
func nearest(sim: FeudSim, p: Vector2, what: int) -> Vector2i:
	var best := Vector2i(-1, -1)
	for t in sim.growth(p, 150.0, what):
		if sim.map.in_reach(t) and (best.x < 0 or FeudMap.center(t).distance_to(p) < FeudMap.center(best).distance_to(p)):
			best = t
	return best

func shift(down: bool) -> void:
	Input.parse_input_event(_shift(down))
	await frames(2)

func rules() -> void:
	var home := FeudMap.center(FeudMap.base(0))
	var sim := fresh()
	var tree := nearest(sim, home, D.Take.TREES)
	var p := FeudMap.center(tree)
	var m := sim.add_unit(0, D.Unit.MASONS, p + Vector2(3, 0))
	sim.order_collect([m.id], p, false, 1.0, D.Take.TREES)
	run(sim, 9.0)
	ok(sim.map.at(tree) == FeudMap.GRASS and absf(sim.sides[0].stats.wood - D.TREE_FOOD) < 0.1, "a tree gives its food (%.1f) and leaves grass" % sim.sides[0].stats.wood)
	ok(sim.sides[0].stats.stone == 0.0 and m.orders.is_empty(), "only that one, then he is done")

	sim = fresh()
	var stone := nearest(sim, home, D.Take.STONES)
	p = FeudMap.center(stone)
	m = sim.add_unit(0, D.Unit.MASONS, FeudMap.center(sim.map.open_tile(stone, home)))
	ok(sim.map.solid(stone), "a rock is in the way")
	sim.order_collect([m.id], p, false, 12.0, D.Take.STONES)
	var there := sim.growth(p, 12.0, D.Take.STONES).size()
	run(sim, there * 24.0 + 30.0)
	ok(sim.growth(p, 12.0, D.Take.STONES).is_empty(), "a whole heap of %d rocks is broken up, those inside too" % there)
	ok(absf(sim.sides[0].stats.stone - there * D.STONE_IRON) < 0.5 and not sim.map.solid(stone) and sim.map.is_open(stone), "all its iron is in (%.0f), and one can walk there" % sim.sides[0].stats.stone)

	sim = fresh()
	p = FeudMap.center(nearest(sim, home, D.Take.TREES))
	m = sim.add_unit(0, D.Unit.MASONS, p + Vector2(3, 0))
	var other := sim.add_unit(0, D.Unit.MASONS, p + Vector2(4, 1))
	var spear := sim.add_unit(0, D.Unit.SPEARS, p + Vector2(4, 3))
	sim._drop_spoils(p + Vector2(2, 0), 30.0)
	var trees := sim.growth(p, 6.0, D.Take.TREES).size()
	sim.order_collect([m.id, other.id, spear.id], p, false, 6.0, D.TAKE_IRON)
	ok(spear.orders.is_empty(), "soldiers do not collect")
	run(sim, 12.0)
	ok(sim.sides[0].stats.spoils > 29.0 and sim.growth(p, 6.0, D.Take.TREES).size() == trees, "for iron: the spoils, no tree")
	sim.order_collect([m.id, other.id], p, false, 6.0, D.TAKE_ALL)
	sim.step()
	ok(m.chop != other.chop and m.chop.x >= 0 and other.chop.x >= 0, "two of them begin on different trees")
	var gap := m.pos + Vector2(12, 0)
	sim.order_move([m.id], gap, false, true)
	ok(m.orders.size() == 2, "another order waits behind it")
	run(sim, trees * 8.0 + 10.0)
	ok(sim.growth(p, 6.0, D.Take.TREES).is_empty() and m.orders.is_empty(), "the circle is bare, then he goes on with the next order")

	sim = fresh()
	m = sim.add_unit(0, D.Unit.MASONS, home + Vector2(14, 0))
	run(sim, 40.0)
	ok(sim.sides[0].stats.wood == 0.0, "nobody fells trees unasked")
	sim.order_collect([m.id], home, false, 60.0, D.Take.TREES)
	run(sim, 20.0)
	sim.order_stop([m.id])
	var had: float = sim.sides[0].stats.wood
	run(sim, 10.0)
	ok(had > 0.0 and sim.sides[0].stats.wood == had, "Stop ends it")

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--feud-shots="):
			shots = a.get_slice("=", 1)
	await frames(3)
	rules()
	FeudConfig.ensure()
	FeudConfig.seed = 5
	FeudConfig.skill = 0
	FeudConfig.guide = false
	FeudConfig.fog = true
	get_tree().change_scene_to_file("res://scenes/feud.tscn")
	await frames(6)
	game = get_tree().current_scene
	var sim: FeudSim = game.sim
	var home := FeudMap.center(FeudMap.base(0))
	var lord := sim.lord(0)
	var tree := FeudMap.center(nearest(sim, home, D.Take.TREES))
	var rock := FeudMap.center(nearest(sim, home, D.Take.STONES))
	game.select([lord.id])
	await look(tree)
	await frames(3)
	ok(game.hud._card.get_global_rect().end.x <= game.hud._root.size.x, "the Lord's buttons fit on the screen")
	await key(KEY_U)
	ok(game.aiming() and str(game.cursor_hint()).contains("circle"), "U: choosing what to collect")
	await click(at(tree), MOUSE_BUTTON_RIGHT)
	ok(not game.aiming() and lord.orders.is_empty(), "a right click cancels")
	await key(KEY_U)
	await click(at(tree))
	ok(lord.orders.size() == 1 and int(lord.orders[0].do) == FeudSim.Do.COLLECT and int(lord.orders[0].what) == D.Take.TREES and lord.orders[0].radius == 1.0, "a click on a tree: that one")
	ok(not game.aiming(), "and the command is done")
	await key(KEY_X)
	# A circle, begun on a tree, from its middle out.
	await key(KEY_U)
	await drag(at(tree), at(tree + Vector2(14, 0)), MOUSE_BUTTON_LEFT, "circle")
	var o: Dictionary = lord.orders[0]
	ok((o.pos as Vector2).distance_to(tree) < 0.5 and absf(o.radius - 14.0) < 1.0 and int(o.what) == D.Take.TREES, "a circle begun on a tree: its trees, %.0f m round the first point" % o.radius)
	# Shift lines up more, and keeps the command.
	await shift(true)
	await key(KEY_U, false, false, true)
	await look(rock)
	await drag(at(rock), at(rock + Vector2(9, 0)), MOUSE_BUTTON_LEFT, "stones")
	ok(lord.orders.size() == 2 and int(lord.orders[1].what) == D.TAKE_IRON and game.aiming(), "Shift: a circle of stones waits behind it, and the command goes on")
	var open := Vector2.ZERO
	for x in range(8, 40):   # grass, with something to take round it
		var q := home + Vector2(x, 22)
		if open == Vector2.ZERO and game._growth_under(at(q)).is_empty() and sim.worth(0, q, 25.0, D.TAKE_ALL) != Vector2.ZERO:
			open = q
	await look(open)
	open = game.to_ground(at(open))
	await click(at(open))
	ok(lord.orders.size() == 2 and game.aiming(), "a click on bare grass orders nothing")
	await drag(at(open), at(open + Vector2(25, 0)), MOUSE_BUTTON_LEFT, "all")
	ok(lord.orders.size() == 3 and int(lord.orders[2].what) == D.TAKE_ALL, "begun on grass: everything")
	await look(open, 20.0)
	sim.order_collect([lord.id], open, true, 80.0, D.TAKE_ALL)   # reaches behind the camera
	await frames(3)
	await shot("huge")
	lord.orders.pop_back()
	await shift(false)
	await click(at(open), MOUSE_BUTTON_RIGHT)
	ok(not game.aiming() and lord.orders.size() == 3, "a right click ends it and keeps the queue")
	await look(tree, 75.0)
	await shot("queue")
	await play(12.0)
	await shot("work")
	ok(sim.sides[0].stats.wood > 30.0, "he fells trees (%.0f food)" % sim.sides[0].stats.wood)
	ok(not game.view.cleared.is_empty() and game.hud._map_bare == game.view.cleared.size(), "they fall in the picture and on the small map")
	await play(15.0)
	await shot("bare")
	# Without the command: a right click on a tree or rock, and a circle with the right button.
	await key(KEY_X)
	await look(rock)
	await click(at(rock), MOUSE_BUTTON_RIGHT)
	ok(int(lord.orders[0].do) == FeudSim.Do.COLLECT and int(lord.orders[0].what) == D.Take.STONES, "a right click on a rock breaks it")
	var m := sim.add_unit(0, D.Unit.MASONS, home + Vector2(14, 0))
	var s := sim.add_unit(0, D.Unit.SPEARS, home + Vector2(16, 0))
	await play(0.3)
	tree = FeudMap.center(nearest(sim, home, D.Take.TREES))
	await look(tree)
	game.select([m.id])
	await drag(at(tree), at(tree + Vector2(10, 0)), MOUSE_BUTTON_RIGHT, "right")
	ok(int(m.orders[0].do) == FeudSim.Do.COLLECT and (m.orders[0].pos as Vector2).distance_to(tree) < 0.5, "a mason's circle with the right button")
	game.select([m.id, s.id])
	await click(at(tree), MOUSE_BUTTON_RIGHT)
	ok(int(m.orders[0].do) == FeudSim.Do.MOVE and int(s.orders[0].do) == FeudSim.Do.MOVE, "with soldiers along, a right click into the woods is a march")
	print("[feud-play] %s" % ("all %d passed" % count if fails == 0 else "%d of %d FAILED" % [fails, count]))
	Audio.quit_game(0 if fails == 0 else 1)
