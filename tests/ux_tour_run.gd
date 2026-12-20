extends Node
## The steps of tests/ux_tour.gd (see there).

var _prefix := "tour"
var _arena: Node

func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--ux-prefix="):
			_prefix = arg.get_slice("=", 1)
		elif arg.begins_with("--ux-res="):
			var wh := arg.get_slice("=", 1).split("x")
			DisplayServer.window_set_size(Vector2i(wh[0].to_int(), wh[1].to_int()))
	_run()

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout

func _shot(step: String) -> void:
	await RenderingServer.frame_post_draw
	var path := "res://test-output/ux_%s_%s.png" % [_prefix, step]
	get_viewport().get_texture().get_image().save_png(path)
	print("[ux] %s  (%d fps)" % [path, Engine.get_frames_per_second()])

func _server() -> MatchServer:
	return _arena.get("server") as MatchServer

func _phase() -> int:
	return int(_arena.get("phase"))

func _until(cond: Callable, limit := 30.0) -> void:
	var t := 0.0
	while not cond.call() and t < limit:
		await get_tree().process_frame
		t += get_process_delta_time()

func _run() -> void:
	while true:
		_arena = get_tree().current_scene
		if _arena != null and _arena.get("server") != null and _arena.get("local_player") != null:
			break
		await _wait(0.05)
	var hud: Node = _arena.get("hud")
	# Countdown ("GET READY" / 3-2-1).
	await _wait(1.2)
	await _shot("countdown")
	await _until(func() -> bool: return _phase() == MatchServer.Phase.PLAYING)
	await _wait(0.15)
	await _shot("go")
	await _wait(7.0)
	await _shot("play")
	await _wait(6.0)
	await _shot("play2")
	# Scoreboard (Tab held).
	Input.action_press("scoreboard")
	await _wait(0.35)
	await _shot("scoreboard")
	Input.action_release("scoreboard")
	# Pause menu.
	hud.call("toggle_pause")
	await _wait(0.3)
	await _shot("pause")
	hud.call("_open_howto")
	await _wait(0.3)
	await _shot("howto")
	hud.call("toggle_pause")
	# Final minute.
	_server().time_left = 61.0
	await _wait(1.6)
	await _shot("final")
	# Death screen: fragged by the first other player.
	var me: Player = _arena.get("local_player")
	var killer := -1
	for id: int in _server().players:
		if id != me.id:
			killer = id
			break
	await _until(func() -> bool: return me.alive, 6.0)
	var rec: MatchServer.Rec = _server().players[me.id]
	_server().apply_damage(rec, killer, 999, Weapons.SMG)
	await _wait(0.7)
	await _shot("death")
	await _wait(2.6)
	await _until(func() -> bool: return me.alive, 4.0)
	await _wait(1.0)
	await _shot("respawn")
	# Results, awards, vote, next countdown.
	_server().call("_end_match")
	await _wait(2.8)
	await _shot("results")
	await _wait(4.5)
	await _shot("results2")
	await _until(func() -> bool: return _phase() == MatchServer.Phase.VOTE, 15.0)
	await _wait(2.5)
	await _shot("vote")
	await _until(func() -> bool: return _phase() == MatchServer.Phase.COUNTDOWN, 15.0)
	await _wait(0.6)
	await _shot("countdown2")
	await _until(func() -> bool: return _phase() == MatchServer.Phase.PLAYING, 8.0)
	await _wait(2.0)
	await _shot("newmap")
	print("[ux] tour done")
	preload("res://tests/test_quit.gd").now(get_tree())
