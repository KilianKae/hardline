extends SceneTree
## A beginner's first Beltline war through real mouse and key events, about
## 50 s: flies, places a factory, drags belts between machines, adds miners,
## an ammo press and a tower, attacks, fetches scrap. It aims at the screen,
## so camera, HUD, routes and commands are all in it. Every step of the
## coach's list must tick off.
##
##   $GODOT --headless --path . -s res://tests/belt_play_test.gd -- --port=25010 --discovery-port=25019
##   tools/godot_quiet.sh --path . --resolution 1600x900 -s res://tests/belt_play_test.gd -- --port=25010 --discovery-port=25019 --shots=/abs/prefix

const D = preload("res://scripts/belt/belt_data.gd")
const Quit = preload("res://tests/test_quit.gd")
const K = D.K
var g: Node
## By path at run time: autoloads have no names yet when this script compiles.
var _cfg: GDScript
var _fails := 0
var _shots := ""

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, what: String) -> void:
	_fails += int(not ok)
	print("[belt-play] %s %s" % ["OK  " if ok else "FAIL", what])

func _wait(sec: float) -> void:
	await create_timer(sec).timeout

func _shot(id: String) -> void:
	if _shots != "":
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("%s_%s.png" % [_shots, id])

func _to(tile: Vector2) -> void:
	g.test_pointer = g.get_viewport().get_canvas_transform() * (tile * 64.0)
	await process_frame
	await process_frame

func _button(down: bool, which := MOUSE_BUTTON_LEFT) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = which
	e.pressed = down
	e.position = g.test_pointer
	root.push_input(e, true)

func _click(tile: Vector2) -> void:
	await _to(tile)
	_button(true)
	await process_frame
	_button(false)
	await _wait(0.15)

func _drag(a: Vector2, b: Vector2) -> void:
	await _to(a)
	_button(true)
	await _wait(0.1)
	await _to(b)
	await _wait(0.1)
	await _shot("drag")
	_button(false)
	await _wait(0.2)

func _key(code: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = code
		e.keycode = code
		e.pressed = down
		root.push_input(e, true)
	await _wait(0.1)

## Flies to within a tile with the movement keys.
func _fly(tile: Vector2) -> void:
	for i in range(400):
		var d := tile - Vector2(g.me().x, g.me().y) / D.U
		for a: Array in [["move_right", d.x > 1.0], ["move_left", d.x < -1.0], ["move_down", d.y > 1.0], ["move_up", d.y < -1.0]]:
			if a[1]:
				Input.action_press(a[0])
			else:
				Input.action_release(a[0])
		if absf(d.x) <= 1.0 and absf(d.y) <= 1.0:
			break
		await process_frame
	await _wait(0.4)

func _put(key: Key, kind: int, near: Vector2i, gap := 2) -> Vector2i:
	var at := BeltPlan.site(g.sim(), 0, kind, near, gap)
	await _fly(Vector2(at))
	await _key(key)
	await _click(Vector2(at) + Vector2.ONE * D.SIZE[kind] * 0.5)
	await _key(KEY_Q)
	var b: BeltSim.Building = g.sim().at(at.x, at.y)
	_check(b != null and b.kind == kind, "a %s at %s" % [D.NAMES[kind], at])
	return at

func _mid(b: BeltSim.Building) -> Vector2:
	return Vector2(b.x, b.y) + Vector2.ONE * D.SIZE[b.kind] * 0.5

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			_shots = a.get_slice("=", 1)
	# Whatever happens, no window stays open.
	create_timer(100.0).timeout.connect(func() -> void:
		print("[belt-play] FAIL ran out of time")
		quit(1))
	await process_frame
	var net := root.get_node("Net")
	var settings := root.get_node("Settings")
	_cfg = load("res://scripts/belt/belt_config.gd")
	_cfg.ensure()
	_cfg.quick = false
	_cfg.start_now = true
	_cfg.coop = false
	_cfg.skill = 0
	_cfg.first_seed = 3
	net.host_lan(settings.port)
	change_scene_to_file("res://scenes/belt.tscn")
	await _wait(0.6)
	g = current_scene
	g.test_pointer = Vector2(640, 300)
	await _shot("start")
	var s: BeltSim = g.sim()
	var sm: BeltSim.Building
	for b in s.list:
		if b.team == 0 and b.kind == K.SMELTER:
			sm = b
	await _fly(Vector2(sm.x + 6, sm.y))
	var f := await _put(KEY_4, K.FACTORY, Vector2i(sm.x + 6, sm.y - 5))
	var belts := s.list.size()
	await _drag(_mid(sm), Vector2(f) + Vector2(1.5, 1.5))
	_check(s.list.size() > belts, "a dragged belt lies there (%d tiles)" % (s.list.size() - belts))
	_cfg.speed = 4
	await _wait(1.0)
	await _shot("line")
	# More ore for the smelter.
	var row := BeltPlan.mining_row(s, 0, BeltMap.T.IRON, 2, Vector2i(sm.x, sm.y))
	for c: Array in row.cmds:
		if int(c[0]) == BeltSim.Op.BUILD and int(c[1]) == K.MINER:
			await _fly(Vector2(c[2], c[3]))
			while int(s.metal[0]) < 60:
				await _wait(0.2)
			await _key(KEY_Q)
			await _key(KEY_2)
			await _click(Vector2(c[2], c[3]) + Vector2.ONE)
			var m := s.at(c[2], c[3])
			_check(m != null and m.kind == K.MINER, "a MINER at %d,%d%s" % [c[2], c[3], "" if m != null else " (cell %s tool %d over HUD %s tip '%s' drone %s)" % [g.cell, g.tool, g.hud.over_ui(g.test_pointer), g.hud._tip, Vector2(g.me().x, g.me().y) / D.U]])
			await _shot("miners")
	await _key(KEY_Q)
	var line: PackedInt32Array
	for c: Array in row.cmds:
		if int(c[0]) == BeltSim.Op.LINE:
			line = c[1]
	await _drag(Vector2(line[0], line[1]) + Vector2(0.5, 0.5), _mid(sm))
	while int(s.metal[0]) < 180 and s.winner < 0:
		await _wait(0.2)
	var press := await _put(KEY_5, K.PRESS, Vector2i(sm.x + 9, sm.y + 1))
	await _drag(_mid(sm), Vector2(press) + Vector2.ONE)
	while int(s.metal[0]) < 100 and s.winner < 0:
		await _wait(0.2)
	var gun := await _put(KEY_6, K.TURRET, press + Vector2i(5, -2))
	await _drag(Vector2(press) + Vector2.ONE, Vector2(gun) + Vector2(0.5, 0.5))
	await _wait(0.5)
	await _shot("tower")
	# The factory's window, and a click in it that must not reach the map.
	await _fly(Vector2(f))
	await _click(Vector2(f) + Vector2(1.5, 1.5))
	await _shot("choice")
	_check(g.view.selected == s.at(f.x, f.y).id, "a click opens the factory")
	await _key(KEY_ESCAPE)
	_check(g.view.selected == 0 and not g.paused, "Esc closes it first")
	for i in range(200):
		if s.army(0, 0) >= 6 or s.winner >= 0:
			break
		await _wait(0.1)
	_check(s.army(0, 0) >= 6, "six bots wait at the flag (%d)" % s.army(0, 0))
	await _key(KEY_F)
	_check(s.army(0, 1) >= 6, "F sends them off")
	await _shot("attack")
	# On this side of the map: the enemy's guns hold the rest.
	for i in range(450):
		if int(s.stats[0][3]) > 0 or s.winner >= 0:
			break
		var near := s.scraps.filter(func(c: BeltSim.Scrap) -> bool: return c.x < 40 * D.U)
		if not near.is_empty():
			await _fly(Vector2(near[0].x, near[0].y) / D.U)
			for a in ["move_left", "move_right", "move_up", "move_down"]:
				Input.action_release(a)
		await _wait(0.1)
	await _shot("war")
	_check(int(s.stats[0][3]) > 0, "scrap fetched (%d)" % s.stats[0][3])
	_check(g.hud._coach_i == g.hud.COACH.size(), "the coach's list is done (%d of %d)" % [g.hud._coach_i, g.hud.COACH.size()])
	print("[belt-play] at %d s: metal %s stats %s, needs: %s" % [s.seconds(), s.metal, s.stats, "FAIL" if _fails else "OK"])
	Quit.now(self, 1 if _fails > 0 else 0)
