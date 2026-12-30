extends Node
## The checks of feud_zoom_test.gd.

var fails := 0
var count := 0
var shots := ""
var game: Node

func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--feud-shots="):
			shots = arg.get_slice("=", 1)
	_run.call_deferred()

func ok(good: bool, what: String) -> void:
	count += 1
	if not good:
		fails += 1
	print("[feud-zoom] %s %s" % ["OK  " if good else "FAIL", what])

func shot(label: String) -> void:
	if shots != "":
		for i in 4:   # hidden windows draw rarely: the frame must have run, then it is drawn by hand
			await get_tree().process_frame
		RenderingServer.force_draw()
		RenderingServer.force_draw()
		get_tree().root.get_texture().get_image().save_png("%s_%s.png" % [shots, label])

func wheel(button: MouseButton, at: Vector2, times: int) -> void:
	for i in times:
		var e := InputEventMouseButton.new()
		e.button_index = button
		e.pressed = true
		e.position = at
		e.global_position = at
		get_tree().root.push_input(e, true)
		game._move_camera(0.5)   # the camera has caught up

## A bot match has the small valley: swaps in one for teams, as a network match has it.
func _team_valley() -> void:
	game.remove_child(game._cam)
	game.view.free()
	game.hud.free()
	game.sim = FeudSim.new()
	game.sim.start(4, 0, FeudConfig.lands)
	game.names = ["You", "Two", "Three", "Four", "Five", "Six"]
	game._show()

func _run() -> void:
	FeudConfig.ensure()
	FeudConfig.seed = 4
	FeudConfig.fog = false
	game = (load("res://scenes/feud.tscn") as PackedScene).instantiate()
	get_tree().root.add_child(game)
	for i in 5:
		await get_tree().process_frame
	if FeudConfig.lands > 1:
		_team_valley()
	var screen := get_viewport().get_visible_rect()
	var mid := screen.size * 0.5
	await shot("start")
	wheel(MOUSE_BUTTON_WHEEL_DOWN, mid, 40)
	print("[feud-zoom] valley %s, from %.0f m up" % [FeudMap.SIZE, game._dist])
	ok(absf(game._dist - game.farthest()) < 1.0 and game._dist > 120.0, "the wheel goes out to the end")
	var size := FeudMap.SIZE
	game.look_at_spot(size)
	game._move_camera(0.5)
	ok(game.to_screen(Vector2(size.x * 0.5, size.y)).y < screen.size.y * 0.78, "its south can be brought out from under the panels")
	game.look_at_spot(size * 0.5)
	game._move_camera(0.5)
	for p: Vector2 in [Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y)]:
		ok(screen.has_point(game.to_screen(p)), "the valley's corner %s is on the screen, at %s" % [p, game.to_screen(p)])
	ok(game._cam.far > game._cam.position.distance_to(Vector3(0, 0, 0)), "and not cut off")
	var spot := Vector2(40, 40)
	ok(game.to_ground(game.to_screen(spot)).distance_to(spot) < 0.5, "a click from up there lands where it points")
	await shot("far")
	var pointer: Vector2 = game.to_screen(spot)
	wheel(MOUSE_BUTTON_WHEEL_UP, pointer, 40)
	ok(absf(game._dist - game.NEAR) < 0.5, "the wheel goes back in to the men")
	ok(game._focus.distance_to(spot) < 25.0, "to where the pointer was: %.0f m off" % game._focus.distance_to(spot))
	wheel(MOUSE_BUTTON_WHEEL_DOWN, mid, 14)
	await shot("middling")
	print("[feud-zoom] %s" % ("all %d passed" % count if fails == 0 else "%d of %d FAILED" % [fails, count]))
	get_tree().quit(0 if fails == 0 else 1)
