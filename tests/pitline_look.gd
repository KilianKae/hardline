extends SceneTree
## Pitline look check: one board on the bench, a bot rolling the ball, a
## screenshot after a few seconds (windowed, not headless):
##   $GODOT --path . -s res://tests/pitline_look.gd -- --maze=whirlpool --shot=test-output/pit_look.png
## --cam=close frames the ball up close instead of the whole board.

var view: PitBoardView
var sim: PitSim
var bot: PitBot
var cam: Camera3D
var t := 0.0
var shot := "test-output/pit_look.png"
var at := 6.0
var close := false

func _initialize() -> void:
	var maze_id := "maple_run"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--maze="):
			maze_id = a.substr(7)
		elif a.begins_with("--shot="):
			shot = a.substr(7)
		elif a.begins_with("--at="):
			at = a.substr(5).to_float()
		elif a == "--cam=close":
			close = true
	var root3 := Node3D.new()
	root.add_child(root3)
	PitStage.build(root3)
	var m := PitMazes.get_maze(maze_id)
	view = PitBoardView.new()
	root3.add_child(view)
	view.build(m, Color("#4aa8ff"))
	sim = PitSim.new(m, 4)
	sim.release()
	bot = PitBot.new(sim, 1, 5)
	cam = Camera3D.new()
	root3.add_child(cam)
	cam.fov = 34.0
	cam.look_at_from_position(Vector3(0.0, 0.47, 0.36), Vector3(0.0, -0.01, 0.015))
	cam.make_current()

func _process(delta: float) -> bool:
	if preload("res://tests/test_quit.gd").going():
		return false
	t += delta
	sim.input = bot.drive(delta)
	sim.advance(delta)
	view.sync(sim, delta, [[9, sim.maze.point_at(maxf(0.0, sim.path_s - 0.06)), PitSim.State.ROLL, Color("#ff5a4a"), PitSim.BALL_R]])
	if close:
		var b: Vector3 = view.board.global_transform * view.ball.position
		cam.look_at_from_position(b + Vector3(0.0, 0.09, 0.11), b)
	if t >= at:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://test-output"))
		root.get_viewport().get_texture().get_image().save_png(shot)
		print("[look] saved ", shot)
		preload("res://tests/test_quit.gd").now(self)
		return false
	return false
