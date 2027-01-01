extends "res://tests/feud_play_check.gd"
## The checks of feud_ranks_test.gd.

const S := D.Unit.SPEARS
const R := D.Unit.RIDERS
const A := D.Unit.ARCHERS
const L := D.Unit.LORD

func troop(sim: FeudSim, at: Vector2, kinds: Dictionary) -> Array:
	var ids := []
	for type: int in kinds:
		for i in kinds[type]:
			ids.append(sim.add_unit(0, type, at + Vector2(ids.size() % 6, ids.size() / 6) * 2.0).id)
	return ids

## The kinds from front to back by where their men are sent, and whether each is wholly before the next.
func order_of(sim: FeudSim, ids: Array, face: Vector2) -> Array:
	var near := {}
	var far := {}
	for id: int in ids:
		var c: FeudSim.Unit = sim.units[id]
		var d: float = (c.orders[-1].pos as Vector2).dot(face)
		near[c.type] = maxf(near.get(c.type, -INF), d)
		far[c.type] = minf(far.get(c.type, INF), d)
	var kinds := near.keys()
	kinds.sort_custom(func(a: int, b: int) -> bool: return near[a] > near[b])
	for i in range(1, kinds.size()):
		if far[kinds[i - 1]] <= near[kinds[i]] + 0.5:
			return ["mixed"]
	return kinds

func wheel(at_: Vector2, button := MOUSE_BUTTON_WHEEL_DOWN) -> void:
	await get_tree().create_timer(0.12).timeout
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = button
		e.pressed = down
		e.position = at_
		e.global_position = at_
		get_tree().root.push_input(e, true)
	await frames(2)

func press(at_: Vector2, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_RIGHT
	e.pressed = down
	e.position = at_
	get_tree().root.push_input(e, true)
	await frames(2)

## Open ground with room round it, near home.
func field(sim: FeudSim, near: Vector2, r: int) -> Vector2:
	var best := Vector2.INF
	for y in range(20, int(FeudMap.SIZE.y) - 20, 4):
		for x in range(20, int(FeudMap.SIZE.x) - 20, 4):
			var p := Vector2(x, y)
			if p.distance_to(near) >= best.distance_to(near) or p.distance_to(near) < 30.0:
				continue
			var t := FeudMap.tile(p)
			var free := true
			for dy in range(-r, r + 1):
				for dx in range(-r, r + 1):
					free = free and sim.map.is_open(t + Vector2i(dx, dy))
			if free:
				best = p
	return best

func rules() -> void:
	var seen := {}
	for type: int in D.UNITS:
		seen[FeudSim.RANK[type]] = true
	ok(seen.size() == D.UNITS.size() and seen.size() == FeudSim.RANK.size(), "every kind has a place of its own")
	var sim := FeudSim.new()
	sim.start(3)
	var goal := field(sim, FeudMap.center(FeudMap.base(0)), 9)
	var from := goal + Vector2(-60, 0)
	var ids := troop(sim, from, {S: 12, R: 7, A: 9})
	var mid := Vector2.ZERO
	for id: int in ids:
		mid += sim.units[id].pos / ids.size()
	var face := (goal - mid).normalized()
	for want: Array in [[-1, [S, R, A]], [R, [R, A, S]], [A, [A, S, R]], [S, [S, R, A]]]:
		sim.order_move(ids, goal, false, false, want[0])
		ok(order_of(sim, ids, face) == want[1], "a march, %d in front: %s" % [want[0], order_of(sim, ids, face)])
		for half: float in [5.0, 14.0]:
			var side := Vector2(0, half)
			var line := PackedVector2Array([goal - side, goal + side])
			sim.order_line(ids, line, true, false, want[0])
			var f: Vector2 = sim.units[ids[0]].orders[0].face
			ok(f.x > 0.9 and order_of(sim, ids, f) == want[1], "a line of %d m: %s" % [half * 2, order_of(sim, ids, f)])
			var plan := sim.line_plan(ids, line, false, want[0])
			ok(plan.men.size() == ids.size() and range(ids.size()).all(func(i: int) -> bool: return (plan.men[i].orders[0].pos as Vector2).distance_to(plan.spots[i]) < 0.1), "the preview is what they do")
	# One man alone shares a rank, unless he was turned to the front.
	var few := troop(sim, from, {L: 1, A: 1})
	sim.order_move(few, goal)
	ok(order_of(sim, few, (goal - from).normalized()) == ["mixed"], "two single men go side by side")
	sim.order_move(few, goal, false, false, A)
	ok(order_of(sim, few, (goal - from).normalized()) == [A, L], "turned, the archer goes first")
	# Over the wire, and nonsense in it.
	FeudOrders.apply(sim, 0, FeudOrders.message(FeudOrders.Op.MOVE, ids, goal, R + 1))
	ok(order_of(sim, ids, face) == [R, A, S], "the host hears who is in front")
	for n: int in [-5, 999]:
		ok(FeudOrders.apply(sim, 0, FeudOrders.message(FeudOrders.Op.MOVE, ids, goal, n)) == 1 and order_of(sim, ids, face) == [S, R, A], "nonsense (%d) is the usual order" % n)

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
	FeudConfig.fog = false
	get_tree().change_scene_to_file("res://scenes/feud.tscn")
	await frames(6)
	game = get_tree().current_scene
	var sim: FeudSim = game.sim
	var goal := field(sim, FeudMap.center(FeudMap.base(0)), 9)
	var from := goal + Vector2(-40, 0)
	var ids := troop(sim, from, {S: 12, R: 7, A: 9})
	await play(0.2)
	game.select(ids)
	await look(goal)
	var a := goal + Vector2(0, -12)
	var b := goal + Vector2(0, 12)
	var dist: float = game._want_dist
	# Draw, turn twice with the wheel, let go.
	move(at(a))
	await press(at(a), true)
	move(at(b), true)
	await frames(2)
	ok(game.kinds() == [S, R, A] and str(game.cursor_hint()).contains("Spearmen in front"), "drawing: %s" % game.cursor_hint())
	await shot("spears")
	await wheel(at(b))
	ok(game.kinds() == [R, A, S] and str(game.cursor_hint()).contains("Riders in front"), "the wheel: %s" % game.cursor_hint())
	await shot("riders")
	await wheel(at(b))
	ok(game.kinds() == [A, S, R], "again: %s" % game.cursor_hint())
	await shot("archers")
	ok(game._want_dist == dist, "the camera stays")
	await press(at(b), false)
	ok(order_of(sim, ids, sim.units[ids[0]].orders[0].face) == [A, S, R], "they go as drawn")
	await wheel(at(b))
	ok(game._want_dist > dist and game.kinds() == [A, S, R], "without a line the wheel is the camera's")
	# L, while they march: they change places.
	await key(KEY_L)
	ok(game.kinds() == [S, R, A] and game._first == -1, "L: round to the usual order")
	ok(order_of(sim, ids, sim.units[ids[0]].orders[0].face) == [S, R, A], "men on their way change places")
	await key(KEY_L, false, false, true)
	ok(game.kinds() == [A, S, R], "Shift + L: back")
	await key(KEY_X)
	await key(KEY_L)
	ok(ids.all(func(id: int) -> bool: return sim.units[id].orders.is_empty()), "after Stop nobody starts off again")
	# Groups remember it, a new choice does not.
	await key(KEY_1, true)
	await key(KEY_L)
	game.select(ids)
	ok(game.kinds() == [S, R, A], "chosen anew: the usual order")
	await key(KEY_1)
	ok(game.kinds() == [R, A, S], "group 1 remembers")
	await look(goal)
	await click(at(goal), MOUSE_BUTTON_RIGHT)
	var mid := Vector2.ZERO
	for id: int in ids:
		mid += sim.units[id].pos / ids.size()
	ok(order_of(sim, ids, (goal - mid).normalized()) == [R, A, S], "a plain right click keeps it too")
	await shot("card")
	# One kind alone: nothing to turn.
	game.select(ids.slice(0, 12))
	await key(KEY_L)
	ok(game._first == -1, "one kind has nothing to turn")
	await look(goal)
	dist = game._want_dist
	await press(at(a), true)
	move(at(b), true)
	await wheel(at(b))
	ok(game._want_dist > dist, "and the wheel zooms while its line is drawn")
	await press(at(b), false)
	game.select(ids)
	await key(KEY_ESCAPE)
	await shot("pause")
	print("[feud-play] %s" % ("all %d passed" % count if fails == 0 else "%d of %d FAILED" % [fails, count]))
	Audio.quit_game(0 if fails == 0 else 1)
