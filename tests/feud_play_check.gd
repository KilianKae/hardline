extends Node
## The checks of feud_play_test.gd. Plays the first minutes of a Feudline match with real mouse and key events: selects the Lord,
## builds mines, a farm and a yard, trains, sets a rally point, groups, marches, stops, pauses, and
## then has the rival's Lord fall to see the result screen.

const D = preload("res://scripts/feud/feud_data.gd")
var fails := 0
var count := 0
var shots := ""
var game: Node

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()

func ok(good: bool, what: String) -> void:
	count += 1
	if not good:
		fails += 1
	print("[feud-play] %s %s" % ["OK  " if good else "FAIL", what])

func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

## Game seconds, run fast.
func play(seconds: float) -> void:
	var to: float = game.sim.time + seconds
	FeudConfig.speed = 12.0
	var stop := Time.get_ticks_msec() + 20000
	while game.sim.time < to and game.sim.winner < 0 and Time.get_ticks_msec() < stop:
		await get_tree().process_frame
	FeudConfig.speed = 1.0

func move(at: Vector2, pressed := false) -> void:
	var m := InputEventMouseMotion.new()
	m.position = at
	m.global_position = at
	m.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	get_tree().root.push_input(m, true)

func click(at: Vector2, button := MOUSE_BUTTON_LEFT) -> void:
	move(at)
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = button
		e.pressed = down
		e.position = at
		e.global_position = at
		get_tree().root.push_input(e, true)
	await frames(2)

func drag(a: Vector2, b: Vector2, button := MOUSE_BUTTON_LEFT, label := "drag") -> void:
	move(a)
	var e := InputEventMouseButton.new()
	e.button_index = button
	e.pressed = true
	e.position = a
	get_tree().root.push_input(e, true)
	await frames(1)
	move(b, true)
	await frames(2)
	await shot(label)
	e = e.duplicate()
	e.pressed = false
	e.position = b
	get_tree().root.push_input(e, true)
	await frames(2)

func key(code: Key, ctrl := false, alt := false, shift := false) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.pressed = down
		e.ctrl_pressed = ctrl
		e.alt_pressed = alt
		e.shift_pressed = shift
		get_tree().root.push_input(e, true)
	await frames(2)

func shot(label: String) -> void:
	if shots != "":
		await frames(2)
		RenderingServer.force_draw()
		get_tree().root.get_texture().get_image().save_png("%s_%s.png" % [shots, label])

func at(p: Vector2, y := 0.0) -> Vector2:
	return game.to_screen(p, y)

## Puts the camera over a spot, close enough to click it.
func look(p: Vector2, dist := 60.0) -> void:
	game.look_at_spot(p)
	game._want_dist = dist
	game._dist = dist
	await frames(2)

func built(type: int) -> int:
	return game.sim.side_buildings(0, type).filter(func(b: FeudSim.Building) -> bool: return b.done()).size()

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--feud-shots="):
			shots = a.get_slice("=", 1)
	await frames(3)
	FeudConfig.ensure()
	FeudConfig.seed = 5
	FeudConfig.skill = 0
	FeudConfig.guide = true
	get_tree().change_scene_to_file("res://scenes/feud.tscn")
	await frames(6)
	game = get_tree().current_scene
	var sim: FeudSim = game.sim
	var home := FeudMap.center(FeudMap.base(0))
	await frames(30)
	await shot("start")
	var lord := sim.lord(0)
	await key(KEY_ESCAPE)
	ok(get_tree().paused, "Escape pauses")
	await shot("pause")
	var t := sim.time
	await frames(20)
	ok(sim.time == t, "the war stands still while paused")
	await key(KEY_ESCAPE)
	ok(not get_tree().paused, "Escape goes on")
	await click(at(home + Vector2(24, 2)))
	ok(game.selection().is_empty(), "a click on grass selects nothing")
	await click(at(lord.pos, 1.5))
	ok(game.selection() == [lord.id], "a click selects the Lord")
	# Two mines.
	var veins := Array(sim.map.veins).map(func(v: Vector2i) -> Vector2: return (Vector2(v) + Vector2.ONE) * 2.0)
	veins.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.distance_to(home) < b.distance_to(home))
	await _auto_mine(veins, lord)
	for i in 2:
		await look(veins[i])
		await key(KEY_Q)
		ok(game.aiming(), "Q starts placing mine %d" % (i + 1))
		move(at(veins[i]))
		await frames(3)
		if i == 0:
			await shot("place")
		if i == 1:
			Input.parse_input_event(_shift(true))
			await frames(2)
		await click(at(veins[i]))
		if i == 1:
			Input.parse_input_event(_shift(false))
			await frames(2)
			game.cancel_aim()
	ok(lord.orders.size() == 2, "Shift lines the second mine up (%d orders)" % lord.orders.size())
	await play(70.0)
	ok(built(D.Build.MINE) == 2, "both mines stand after 70 s (%d)" % built(D.Build.MINE))
	await _auto_deep(veins[0], lord)
	# A farm where the game says it grows best near home.
	var best := Vector2i.ZERO
	var most := 0.0
	for y in range(-14, 15):
		for x in range(-14, 15):
			var tile := sim.snap(D.Build.FARM, home + Vector2(x, y) * 2.0)
			if sim.why_not(0, D.Build.FARM, tile) == "":
				var sum := 0.0
				for f in sim.farm_plan(tile):
					sum += sim.field_yield(f)
				if sum > most:
					most = sum
					best = tile
	var farm_at := FeudSim.build_center(D.Build.FARM, best)
	await look(farm_at)
	await key(KEY_E)
	move(at(farm_at))
	await frames(12)
	await shot("farm")
	ok(str(game.cursor_hint()).contains("food a second"), "the pointer tells what the farm will give: %s" % game.cursor_hint())
	await click(at(farm_at))
	await _half_built(farm_at, lord)
	await play(45.0)
	ok(built(D.Build.FARM) == 1, "the farm stands")
	# A yard near home, wherever it fits.
	var yard_at := Vector2.ZERO
	for y in range(-12, 13, 2):
		for x in range(8, 20, 2):
			var p := home + Vector2(x, y) * 2.0
			if yard_at == Vector2.ZERO and sim.why_not(0, D.Build.YARD, sim.snap(D.Build.YARD, p)) == "":
				yard_at = p
	await look(yard_at)
	await key(KEY_R)
	await click(at(yard_at))
	ok(sim.side_buildings(0, D.Build.YARD).size() == 1 or not lord.orders.is_empty(), "the yard is ordered")
	for i in 30:
		if not sim.side_buildings(0, D.Build.YARD).is_empty():
			break
		await play(1.0)
	await play(3.0)
	var yard: FeudSim.Building = sim.side_buildings(0, D.Build.YARD)[0]
	await click(at(yard.pos))
	ok(not yard.done() and game.selection() == [yard.id], "a click selects the half-built yard")
	await key(KEY_Q)
	await frames(3)
	await click((game.hud._buttons.get_child(1) as Control).get_global_rect().get_center())
	await frames(3)
	ok(yard.queue == [D.Unit.SPEARS, D.Unit.ARCHERS] and game.hud._info.text.contains("2 waiting"), "its keys and buttons line men up already: %s" % game.hud._info.text)
	await shot("early")
	for i in 2:
		await click((game.hud._queue.get_child(-1) as Control).get_global_rect().get_center())
		await frames(3)
	ok(yard.queue.is_empty(), "and clicks on the list take them off")
	await play(75.0)
	ok(built(D.Build.YARD) == 1, "the yard stands")
	await look(yard.pos)
	await click(at(yard.pos))
	ok(game.selection() == [yard.id], "a click selects the yard")
	sim.sides[0].iron += 900.0   # two mines alone would take minutes
	for k in [KEY_G, KEY_Q, KEY_Q, KEY_E, KEY_R, KEY_T]:
		await key(k)
	ok(yard.queue.size() == 6, "six men in the queue")
	await key(KEY_B)
	ok(yard.again, "B: the yard repeats its list")
	ok(not yard.loops.has(false), "all that was on it")
	await key(KEY_B)
	ok(not yard.again and not yard.loops.has(true), "B once more: nothing repeats")
	await key(KEY_Q, false, true)
	ok(yard.queue.size() == 7 and yard.loops[6] and yard.loops.count(true) == 1, "Alt + Q: spearmen again and again, the rest once")
	await frames(3)
	var button := func() -> Vector2: return (game.hud._buttons.get_child(1) as Control).get_global_rect().get_center()   # made anew after each order
	move(button.call())
	await frames(20)
	ok(game.hud._tip.visible and game.hud._tip_key.contains("Archer"), "the mouse on a button explains it")
	await shot("tip")
	await click(button.call(), MOUSE_BUTTON_RIGHT)
	ok(yard.queue.size() == 8 and yard.queue[7] == D.Unit.ARCHERS and yard.loops[7], "a right click on the archers' button: them too")
	await click(button.call())
	ok(yard.queue.size() == 9 and not yard.loops[8], "a left click: once")
	await shot("repeat")
	for i in 3:   # their buttons on the list cancel them
		await click((game.hud._queue.get_child(-1) as Control).get_global_rect().get_center())
	ok(yard.queue.size() == 6 and not yard.loops.has(true), "clicks on the list take them off again")
	var flag := yard.pos + Vector2(9, 0)
	await click(at(flag), MOUSE_BUTTON_RIGHT)
	ok(yard.rally.distance_to(flag) < 1.0, "a right click sets where they gather")
	await play(6.0)
	await shot("yard")
	for i in 6:
		await play(30.0)
		if yard.queue.is_empty():
			break
	ok(sim.side_units(0).size() == 7, "all six came out (%d units)" % sim.side_units(0).size())
	ok(sim.fields.values().has(sim.side_buildings(0, D.Build.FARM)[0].id), "the farm ploughed fields")
	# Choose the army with C, group it, march and fight.
	await key(KEY_C)
	var army: Array = game.selection()
	ok(army.size() == 5, "C selects the five soldiers (%d)" % army.size())
	await key(KEY_1, true)
	await key(KEY_X)
	await look(yard.rally)
	var box := Rect2(at(yard.rally), Vector2.ZERO)
	for id: int in army:
		box = box.expand(at((sim.units[id] as FeudSim.Unit).pos))
	await drag(box.position - Vector2(30, 40), box.end + Vector2(30, 30))
	ok(not game.selection().is_empty() and game.selection().all(func(id: int) -> bool: return D.is_soldier((sim.units[id] as FeudSim.Unit).type)), "a box over the army takes the soldiers (%d)" % game.selection().size())
	await shot("army")
	await click(at(yard.rally + Vector2(-26, 12)))
	var seat: Vector2 = game._focus
	await key(KEY_1)
	ok(game.selection().size() == army.size(), "1 calls the group")
	ok(game._focus.distance_to(seat) < 0.5, "and leaves the camera, however soon after a click")
	await key(KEY_C)
	game.narrow(D.Unit.SPEARS)
	await get_tree().create_timer(0.4).timeout   # sooner would be "twice": look there
	await click((game.hud._groups.get_child(0) as Control).get_global_rect().get_center())
	ok(game.selection().size() == army.size(), "and so does its button over the small map")
	await key(KEY_F)
	await click(at(yard.rally + Vector2(8, 4)))
	var first: FeudSim.Unit = sim.units[army[0]]
	ok(not first.orders.is_empty() and int(first.orders[0].do) == FeudSim.Do.FIGHT, "F and a click: march and fight")
	await key(KEY_X)
	ok(first.orders.is_empty(), "X stops them")
	await click(at(yard.rally + Vector2(6, 6)), MOUSE_BUTTON_RIGHT)
	ok(not first.orders.is_empty() and int(first.orders[0].do) == FeudSim.Do.MOVE, "a right click: go there")
	await drag(at(yard.rally + Vector2(-12, 14)), at(yard.rally + Vector2(12, 14)), MOUSE_BUTTON_RIGHT, "line")
	var spots: Array = army.map(func(id: int) -> Vector2: return (sim.units[id] as FeudSim.Unit).orders[0].pos)
	var wide := 0.0
	for p: Vector2 in spots:
		wide = maxf(wide, p.distance_to(spots[0]))
	ok(wide > 6.0 and spots.all(func(p: Vector2) -> bool: return absf(p.y - yard.rally.y - 14) < 7.0), "a line drawn with the right button: they form up on it (%.0f m wide)" % wide)
	# Skills: one at once, one aimed, one switched to automatic.
	var of := func(type: int) -> FeudSim.Unit: return sim.units[army.filter(func(id: int) -> bool: return (sim.units[id] as FeudSim.Unit).type == type)[0]]
	await key(KEY_Q)
	ok(of.call(D.Unit.SPEARS).buff > 0.0, "Q: the spearmen make a shield wall")
	await key(KEY_E)
	ok(game.aiming() and not game.skill_aim().is_empty(), "E: the archers' rain wants a place")
	await click(at(of.call(D.Unit.ARCHERS).pos + Vector2(8, 5)))
	ok(of.call(D.Unit.ARCHERS).hush > 0.0 and not game.aiming(), "a click there, and it falls")
	await shot("skills")
	var was: bool = sim.sides[0].auto[D.Unit.RIDERS]
	await key(KEY_R, false, true)
	ok(sim.sides[0].auto[D.Unit.RIDERS] != was, "Alt + R: the riders spur of themselves")
	game.narrow(D.Unit.SPEARS)
	ok(game.selection().size() == 2, "a click on a kind keeps only the two spearmen")
	# The small map moves the camera.
	var map: Control = game.hud.minimap
	await click(map.get_global_rect().get_center())
	ok((game._focus as Vector2).distance_to(FeudMap.SIZE * 0.5) < 8.0, "a click on the small map looks there")
	await key(KEY_TAB)
	ok(game.selection().size() == 1 and float((sim.units[game.selection()[0]] as FeudSim.Unit).data().labour) > 0.0, "Tab finds an idle builder")
	# Idle builders: named on top, all chosen at once, and only after a moment without work.
	var hands: Array = sim.side_units(0).filter(func(c: FeudSim.Unit) -> bool: return c.labour > 0.0)
	var ids: Array = hands.map(func(c: FeudSim.Unit) -> int: return c.id)
	sim.order_stop(ids)
	await play(3.0)
	var free: Array = game.idle_builders().map(func(c: FeudSim.Unit) -> int: return c.id)
	ok(free.size() == hands.size() and free.size() == 2, "the Lord and the mason are idle (%d of %d)" % [free.size(), hands.size()])
	ok(str(game.hud._idle.text).begins_with("LORD + 1 MASON IDLE"), "the bar names them: %s" % game.hud._idle.text)
	await key(KEY_TAB, false, false, true)
	var chosen: Array = game.selection()
	ok(chosen.size() == free.size() and free.all(func(id: int) -> bool: return chosen.has(id)), "Shift + Tab takes all idle builders")
	await look(sim.lord(0).pos, 50.0)
	await shot("idle_near")
	await look(sim.lord(0).pos, 110.0)
	await shot("idle_far")
	sim.order_move(free, sim.lord(0).pos + Vector2(3, 3))
	await frames(2)
	ok(game.idle_builders().is_empty() and game.hud._idle.text == "ALL BUSY", "with an order nobody is idle")
	sim.order_stop(free)
	game._find_idle()
	ok(game.idle_builders().is_empty(), "nor in the first moment after it")
	await play(3.0)
	ok(game.idle_builders().size() == free.size(), "but soon again")
	await click(game.hud._idle.get_global_rect().get_center())
	ok(game.selection().size() == 1, "a click on the button takes one of them")
	# The end.
	sim.lord(1).hp = 0.5
	sim.lord(1).pos = yard.pos + Vector2(0, 14)
	sim.order_attack(army, sim.lord(1).id, false)
	await play(40.0)
	ok(sim.winner == 0, "their Lord falls: won")
	await frames(2)
	ok(game.idle_builders().is_empty(), "nobody is called idle after the war")
	await get_tree().create_timer(2.4).timeout
	ok(game.hud._results != null, "the result is shown")
	await shot("result")
	print("[feud-play] %s" % ("all %d passed" % count if fails == 0 else "%d of %d FAILED" % [fails, count]))
	preload("res://tests/test_quit.gd").now(get_tree(), 0 if fails == 0 else 1)

## Pointing at an ore vein with a builder chosen shows the mine, a right click builds it.
func _auto_mine(veins: Array, lord: FeudSim.Unit) -> void:
	var sim: FeudSim = game.sim
	await look(veins[0])
	move(at(veins[0]))
	await frames(3)
	ok(not game.aiming() and game.view._ghost.visible and game.view._ghost_type == D.Build.MINE, "the pointer on a vein shows the mine by itself")
	ok(str(game.cursor_hint()).begins_with("Right click: build a mine"), "and says so: %s" % game.cursor_hint())
	await shot("auto_mine")
	move(at(veins[0] + Vector2(9, 0)))
	await frames(3)
	ok(not game.view._ghost.visible, "beside the vein it is gone")
	await click(at(veins[0]), MOUSE_BUTTON_RIGHT)
	ok(lord.orders.size() == 1 and int(lord.orders[0].do) == FeudSim.Do.BUILD and lord.orders[0].build == D.Build.MINE, "a right click there builds it")
	Input.parse_input_event(_shift(true))
	await look(veins[1])
	await click(at(veins[1]), MOUSE_BUTTON_RIGHT)
	Input.parse_input_event(_shift(false))
	await frames(2)
	ok(lord.orders.size() == 2 and int(lord.orders[1].do) == FeudSim.Do.BUILD, "Shift lines the next one up")
	game.select([])
	await frames(3)
	ok(not game.view._ghost.visible, "without builders nothing shows")
	game.select([lord.id])
	await key(KEY_X)

## The farm just begun: clicks that send the Lord on with it. Leaves him building it.
func _half_built(farm_at: Vector2, lord: FeudSim.Unit) -> void:
	var sim: FeudSim = game.sim
	for i in 30:
		if not sim.side_buildings(0, D.Build.FARM).is_empty():
			break
		await play(1.0)
	await play(3.0)
	var farm: FeudSim.Building = sim.side_buildings(0, D.Build.FARM)[0]
	ok(not farm.done(), "the farm stands half built")
	move(at(farm_at))
	await frames(3)
	ok(game.hover == farm and str(game.cursor_hint()).begins_with("Right click: go on building"), "the pointer over it tells of the right click: %s" % game.cursor_hint())
	await key(KEY_X)
	await key(KEY_R)
	move(at(farm_at))
	await frames(3)
	ok(game.hover == farm and str(game.cursor_hint()).begins_with("Click: go on building"), "and of the click while placing: %s" % game.cursor_hint())
	await click(at(farm_at))
	ok(not game.aiming() and lord.orders.size() == 1 and int(lord.orders[0].do) == FeudSim.Do.HELP, "a click with a yard in hand goes on with the farm")
	# Shift: a tower first, then the farm, then another tower.
	var free := []
	for y in range(-14, 15, 2):
		for x in range(-14, 15, 2):
			var p := farm_at + Vector2(x, y)
			if sim.why_not(0, D.Build.TOWER, sim.snap(D.Build.TOWER, p)) == "" and p.distance_to(farm_at) > 9.0 and (free.is_empty() or free.size() == 1 and p.distance_to(free[0]) > 14.0):
				free.append(p)
	await key(KEY_X)
	await key(KEY_T)
	Input.parse_input_event(_shift(true))
	await frames(2)
	lord.orders.clear()
	lord.site = 0
	await click(at(free[0]))
	await click(at(farm_at))
	ok(game.aiming(), "Shift keeps placing")
	await click(at(free[1]))
	ok(lord.orders.size() == 3 and int(lord.orders[1].do) == FeudSim.Do.HELP, "Shift lines the half-built farm up between two towers (%d orders)" % lord.orders.size())
	move(at(farm_at))
	await frames(2)
	await shot("chain")
	game.cancel_aim()
	await _click_shift(at(farm_at))
	ok(lord.orders.size() == 2 and sim.chain_at(lord, farm.type, farm.tile) < 0 and game.selection() == [lord.id], "Shift and a click on what is lined up takes it off")
	await _click_shift(at(farm_at))
	ok(lord.orders.size() == 3 and sim.chain_at(lord, farm.type, farm.tile) == 2, "once more lines it up again, without placing")
	var first: Vector2i = lord.orders[0].tile
	var second: Vector2 = lord.orders[1].pos
	move(at(second))
	await frames(3)
	ok(not game.chained.is_empty() and str(game.cursor_hint()).contains("take it off"), "the pointer over a planned one tells how: %s" % game.cursor_hint())
	await click(at(second), MOUSE_BUTTON_RIGHT)
	ok(lord.orders.size() == 2 and sim.chain_at(lord, farm.type, farm.tile) == 1, "Shift and a right click takes a planned one off")
	await key(KEY_T)
	await click(at(second))
	ok(lord.orders.size() == 3, "placed there again")
	await click(at(second))
	ok(lord.orders.size() == 2 and game.aiming(), "and the same click while placing takes it off")
	Input.parse_input_event(_shift(false))
	await frames(2)
	# Space: next, ahead of the rest; only a tap jumps to the alert.
	game._last_alert = farm_at + Vector2(30, 0)
	var eye: Vector2 = game._focus
	await _space(true)
	await click(at(second))
	await _space(false)
	ok(lord.orders.size() == 3 and lord.orders[0].tile == first and lord.orders[1].pos == second, "Space and a click: it comes next")
	ok(game._focus.distance_to(eye) < 1.0 and game._last_alert != Vector2.INF, "and the camera stays")
	await click(at(farm_at), MOUSE_BUTTON_RIGHT)
	ok(not game.flashes.is_empty() and game.flashes[-1][0] == farm.pos, "a right click on a site: brackets close on it")
	await shot("help")
	await frames(3)
	await shot("help2")
	await key(KEY_SPACE)
	ok(game._focus.distance_to(farm_at + Vector2(30, 0)) < 1.0, "a tap of Space looks at the last alert")
	await look(farm_at)
	await click(at(farm_at))
	ok(game.selection() == [farm.id], "a plain click still selects the farm")
	game.select([lord.id])
	await click(at(farm_at), MOUSE_BUTTON_RIGHT)
	ok(lord.orders.size() == 1 and int(lord.orders[0].do) == FeudSim.Do.HELP, "a right click: only the farm")

## The same over an own mine: nothing without a castle, the deep mine with one.
func _auto_deep(vein: Vector2, lord: FeudSim.Unit) -> void:
	var sim: FeudSim = game.sim
	await look(vein)
	move(at(vein))
	await frames(3)
	ok(not game.view._ghost.visible, "an own mine without a castle shows nothing")
	var castle: FeudSim.Building = sim._add_building(0, D.Build.CASTLE, sim.snap(D.Build.CASTLE, FeudMap.center(FeudMap.base(0)) + Vector2(24, 4)))
	castle.progress = 1.0
	await frames(3)
	ok(game.view._ghost.visible and game.view._ghost_type == D.Build.DEEP, "with one, the deep mine")
	await click(at(vein), MOUSE_BUTTON_RIGHT)
	ok(lord.orders.size() == 1 and int(lord.orders[0].do) == FeudSim.Do.BUILD and lord.orders[0].build == D.Build.DEEP, "and a right click digs it")
	await key(KEY_X)
	sim._remove_building(castle)
	await frames(2)

func _click_shift(p: Vector2) -> void:
	move(p)
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.shift_pressed = true
		e.position = p
		e.global_position = p
		get_tree().root.push_input(e, true)
	await frames(2)

func _space(on: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = KEY_SPACE
	e.physical_keycode = KEY_SPACE
	e.pressed = on
	Input.parse_input_event(e)
	await frames(2)

func _shift(on: bool) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = KEY_SHIFT
	e.physical_keycode = KEY_SHIFT
	e.pressed = on
	return e
