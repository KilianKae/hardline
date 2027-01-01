extends Node
## The work of tests/artillery_arsenal_test.gd.

var from := 0
var to := 31
var shots := ""
var failures: Array[String] = []
var _g: Node

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		var v := a.get_slice("=", 1)
		if a.begins_with("--from="):
			from = v.to_int()
		elif a.begins_with("--to="):
			to = v.to_int()
		elif a.begins_with("--shots="):
			shots = v
	Engine.time_scale = 1.5 if shots != "" else 4.0
	_run()

func _check(ok: bool, what: String) -> void:
	if not ok:
		failures.append(what)
		print("[arc-arsenal] FAILED %s" % what)

func _key(k: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = k
		e.keycode = k
		e.pressed = down
		Input.parse_input_event(e)
		await get_tree().process_frame
	await get_tree().process_frame

func _hold(k: Key, secs: float) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = k
	e.keycode = k
	e.pressed = true
	Input.parse_input_event(e)
	await get_tree().create_timer(secs).timeout
	e = e.duplicate()
	e.pressed = false
	Input.parse_input_event(e)
	await get_tree().process_frame

func _snap(what: String) -> void:
	if shots == "":
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_jpg("%s/%s.jpg" % [shots, what], 0.75)

## Waits until `what` holds; false after `secs` of game time.
func _until(what: Callable, secs := 40.0) -> bool:
	var t := 0.0
	while not what.call():
		await get_tree().process_frame
		t += get_process_delta_time()
		if t > secs:
			return false
	return true

func _my_go() -> bool:
	return _g.my_turn() and (_g._shot as Dictionary).is_empty() and _g._pending_turn.is_empty()

func _run() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	_g = get_tree().current_scene
	var flown := 0
	for k in range(from, to + 1):
		var nm: String = ArcSim.SHELL_NAMES[k]
		# Everyone stays alive and the round young, so all weapons get a go.
		if not await _until(_my_go):
			_check(false, "%s: my turn never came" % nm)
			break
		_g.server.turn_in_round = 1
		for sim: ArcSim in [_g.server.sim, _g.view.sim]:
			for c in sim.cannons:
				c.hp = ArcSim.HP
				c.ammo = PackedInt32Array(ArcSim.AMMO)
		await _key(KEY_TAB)
		_check(_g.hud.arsenal_open, "%s: TAB opens the arsenal" % nm)
		var turn: int = _g.turn
		var cur: int = _g.hud.arsenal_cursor
		for i in range(posmod(k / 8 - cur / 8, 4)):
			await _key(KEY_DOWN)
		for i in range(posmod(k % 8 - cur % 8, 8)):
			await _key(KEY_RIGHT)
		_check(_g.hud.arsenal_cursor == k, "%s: the cursor reaches it" % nm)
		if k % 8 == 3:
			await _snap("%02d_drawer" % k)
		await _key(KEY_SPACE)
		_check(not _g.hud.arsenal_open and int(_g._aim[2]) == k, "%s: SPACE takes it" % nm)
		_check(int(_g.turn) == turn and _my_go(), "%s: taking it doesn't fire" % nm)
		if not ArcSim.is_target_weapon(k):
			_g._aim[0] = 60.0 if _g.view.sim.cannon(_g.my_seat()).x < 960.0 else 135.0
			_g._aim[1] = 70.0
		var before: Array = _g._aim.duplicate()
		await _hold(KEY_RIGHT, 0.7)
		if ArcSim.is_target_weapon(k):
			_check(float(_g._aim[1]) > float(before[1]), "%s: → slides the target right" % nm)
			_check(is_equal_approx(float(_g._aim[0]), float(before[0])), "%s: → leaves the sweep" % nm)
		else:
			_check(float(_g._aim[0]) < float(before[0]), "%s: → swings the barrel right" % nm)
		await _snap("%02d_%s_aim" % [k, nm])
		var fired := _g.my_turn() as bool
		await _key(KEY_SPACE)
		if not await _until(func() -> bool: return not (_g._shot as Dictionary).is_empty(), 5.0):
			_check(false, "%s: nothing flew (my turn %s)" % [nm, fired])
			continue
		var rec: Dictionary = _g._shot
		_check(int(rec.shell) == k, "%s: flew as %s" % [nm, ArcSim.SHELL_NAMES[int(rec.shell)]])
		flown += 1
		if shots != "":
			var first := 0.3
			for e: Array in rec.events:
				if int(e[1]) != ArcSim.Ev.BOUNCE and int(e[1]) != ArcSim.Ev.LOCK:
					first = float(e[0])
					break
			await _until(func() -> bool: return _g._shot_t >= first * 0.6 or (_g._shot as Dictionary).is_empty())
			await _snap("%02d_%s_fly" % [k, nm])
			await _until(func() -> bool: return _g._shot_t >= first + 0.12 or (_g._shot as Dictionary).is_empty())
			await _snap("%02d_%s_hit" % [k, nm])
		var gone: bool = await _until(func() -> bool: return (_g._shot as Dictionary).is_empty(), 30.0)
		_check(gone, "%s: the shot ends" % nm)
	# The barrel's own aim survives a strike weapon, and ESC only closes the drawer.
	if await _until(_my_go):
		await _key(KEY_TAB)
		await _key(KEY_ESCAPE)
		_check(not _g.hud.arsenal_open and not _g.paused, "ESC closes the arsenal, no pause")
		for sim: ArcSim in [_g.server.sim, _g.view.sim]:
			for c in sim.cannons:
				c.ammo = PackedInt32Array(ArcSim.AMMO)
		_g.pick_shell(0)
		var barrel := [float(_g._aim[0]), float(_g._aim[1])]
		_g.pick_shell(ArcSim.Shell.AIRSTRIKE)
		await _hold(KEY_LEFT, 0.5)
		_g.pick_shell(0)
		_check(is_equal_approx(barrel[0], _g._aim[0]) and is_equal_approx(barrel[1], _g._aim[1]), "the barrel's aim comes back after a strike")
	_check(int(_g._stats.resyncs) == 0, "%d resyncs" % int(_g._stats.resyncs))
	print("[arc-arsenal] weapons %d-%d flown=%d passed=%s failed=%d" % [from, to, flown, str(failures.is_empty()), failures.size()])
	Engine.time_scale = 1.0
	Audio.quit_game(0 if failures.is_empty() else 1)
