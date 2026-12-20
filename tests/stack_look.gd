extends SceneTree
## Teeterline's towers and look without the network: bots build side by
## side, screenshots at the given times.
##   $GODOT --path . -s res://tests/stack_look.gd -- --n=3 --mode=race --shot=test-output/stack_look.png --times=20,40
var _quitting := false
## Script and engine errors during the run fail the test.
var _watch = preload("res://tests/stack_error_watch.gd").new()
var vp: SubViewport
var towers: Array = []
var bots: Array = []
var views: Array = []
var t := 0.0
var shots := PackedFloat32Array([20.0, 40.0])
var shot_path := "test-output/stack_look.png"
var taken := 0
var speed := 1
var seed := 1234

func _initialize() -> void:
	OS.add_logger(_watch)
	var n := 3
	seed = 1234
	var mode := "race"
	for a in OS.get_cmdline_user_args():
		var v := a.get_slice("=", 1)
		match a.get_slice("=", 0):
			"--n": n = v.to_int()
			"--mode": mode = v
			"--seed": seed = v.to_int()
			"--shot": shot_path = v
			"--times":
				shots = PackedFloat32Array()
				for s in v.split(","):
					shots.append(s.to_float())
	vp = StackWorld.make()
	root.add_child(vp)
	var ui := Control.new()
	ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(ui)
	for i in range(n):
		var tw := StackTower.new(i)
		vp.add_child(tw)
		tw.reset(seed + i * 0, mode, 15.0)
		tw.start()
		towers.append(tw)
		bots.append(StackBot.new(tw, 2 - (i % 3), 99 + i))
		var v = load("res://scripts/stack/stack_view.gd").new()
		v.player_name = "Bot %d (skill %d)" % [i + 1, 2 - (i % 3)]
		v.mine = true
		v.color = [Color("#ff5a4a"), Color("#4aa8ff"), Color("#5ee06a"), Color("#ffc93a")][i % 4]
		v.mode = mode
		v.big = i == 0
		v.mine = true
		ui.add_child(v)
		views.append(v)
	physics_frame.connect(_tick)
	process_frame.connect(_frame)

func _tick() -> void:
	if _quitting:
		return
	var dt := 1.0 / Engine.physics_ticks_per_second
	t += dt
	for i in range(towers.size()):
		var tw: StackTower = towers[i]
		bots[i].drive(dt)
		tw.step(dt)
		var v = views[i]
		for e in tw.events:
			match e[0]:
				"drop":
					v.puff(tw.pieces[-1].body.position / Vector2(32, -32), 0.6)
					if OS.get_cmdline_user_args().has("--log"):
						print("[%5.1f] T%d drop n%d kind %d at %s rot %.2f plan x %.1f score %.2f" % [t, i, e[1], tw.pieces[-1].kind, tw.pieces[-1].body.position / Vector2(32, -32), tw.pieces[-1].body.rotation, bots[i]._target_x, bots[i].last_score])
				"lost":
					v.debris(e[2], Color.WHITE)
					if OS.get_cmdline_user_args().has("--log"):
						print("[%5.1f] T%d LOST n%d at %s" % [t, i, e[1], e[2]])
				"clean": v.sparkle(tw.pieces[-1].body.position / Vector2(32, -32), Color.WHITE, 6)
		tw.events.clear()

func _frame() -> void:
	if _quitting:
		return
	var sz := root.get_visible_rect().size
	var w := sz.x / views.size()
	for i in range(views.size()):
		var v = views[i]
		var tw: StackTower = towers[i]
		v.position = Vector2(i * w, 0)
		v.size = Vector2(w - 4, sz.y)
		v.rows = tw.rows()
		v.height = tw.height
		v.lives = tw.lives
		v.out = tw.out
		v.hold = tw.hold_t
		v.finished = tw.finished
		v.gust = tw.gust_left
	if taken < shots.size() and t >= shots[taken]:
		var path := shot_path.get_basename() + "_%d.png" % (taken + 1)
		root.get_texture().get_image().save_png(path)
		print("shot ", path, " at ", t)
		for i in range(towers.size()):
			var tw: StackTower = towers[i]
			print("  T%d height %.2f placed %d falls %d" % [i, tw.height, tw.placed, tw.falls])
		taken += 1
		if taken >= shots.size():
			_quit()


## Lets the mixer release every stream first (a fast fixed-fps run leaks
## playbacks otherwise), then quits.
func _quit(code := 0) -> void:
	_quitting = true
	var a := root.get_node_or_null("Audio")
	if a != null:
		await a.release_all()
	OS.remove_logger(_watch)
	if _watch.report("[stack-look]"):
		code = 1
	quit(code)
