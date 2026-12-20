extends Node3D
## Contact sheet (run windowed: --path . --resolution 1280x860 res://tests/tilt_board_sheet.tscn):
## 12 real machines (seeds from --sheet-seeds=a,b, boards 1-6), drawn by the
## game's own board shader, playfields face-on. Writes --sheet-out or
## test-output/tilt_boards.png.

func _ready() -> void:
	var seeds := [301, 302]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--sheet-seeds="):
			seeds = Array(a.get_slice("=", 1).split(",")).map(func(x): return int(x))
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.06, 0.06, 0.08)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.6, 0.6, 0.65)
	e.ambient_light_energy = 0.6
	env.environment = e
	add_child(env)
	var grid := GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	grid.position = Vector2(6, 6)
	var canvas := CanvasLayer.new()
	add_child(canvas)
	canvas.add_child(grid)
	var i := 0
	for s in seeds:
		for n in range(1, 7):
			var b := TiltBoard.make(s, n)
			var box := VBoxContainer.new()
			var svc := SubViewportContainer.new()
			svc.stretch = true
			svc.custom_minimum_size = Vector2(205, 410)
			var sv := SubViewport.new()
			sv.size = Vector2i(205, 410)
			sv.own_world_3d = true
			svc.add_child(sv)
			var l := Label.new()
			l.text = "s%d b%d %s · %s" % [s, n, b.board_name(), TiltBoard.PATTERNS[b.pattern]]
			l.add_theme_font_size_override("font_size", 11)
			box.add_child(l)
			box.add_child(svc)
			grid.add_child(box)
			var cab := TiltCabinet.new(true, Color(0.9, 0.3, 0.3), "x")
			sv.add_child(cab)
			cab.set_board(b)
			cab.set_target(1)
			var cam := Camera3D.new()
			sv.add_child(cam)
			var c := cab.world_point(Vector2(TiltSim.W * 0.5, TiltSim.H * 0.5))
			var nrm := cab.field.global_transform.basis.z.normalized()
			cam.look_at_from_position(c + nrm * 1.6, c, Vector3.UP)
			cam.fov = 34.0
			i += 1
	get_tree().create_timer(2.5).timeout.connect(func() -> void:
		var out := "res://test-output/tilt_boards.png"
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--sheet-out="):
				out = a.get_slice("=", 1)
		get_viewport().get_texture().get_image().save_png(out)
		preload("res://tests/test_quit.gd").now(get_tree()))
