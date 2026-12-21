extends SceneTree
## The FINAL SLAP box, caught: plays against bots (--bot), then puts the
## host's game in the final slap (as if two were left) and screenshots the
## box ("NEXT PILE WINS" must fit) and the table a second later.
##   tools/godot_quiet.sh --path . --resolution 1280x720 --disable-vsync --max-fps 60 -s res://tests/slap_final_look.gd -- --bot --slap-bots=3 --port=24846 [--shot=test-output/slap_final]
## Saves <shot>_a.png / _b.png (default test-output/slap_final_<width>_a.png);
## exits 1 if play never starts.

var _t := 0.0
var _stage := 0
var _shot := ""

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			_shot = a.get_slice("=", 1)
	change_scene_to_file("res://scenes/slap.tscn")

func _process(delta: float) -> bool:
	if preload("res://tests/test_quit.gd").going():
		return false
	var sc := current_scene
	if sc == null or sc.get("server") == null:
		return false
	var s: SlapServer = sc.get("server")
	if s.phase == SlapServer.Phase.PLAY or SlapServer.sudden(s.phase):
		_t += delta
	if _shot == "":
		_shot = "test-output/slap_final_%d" % root.size.x
	match _stage:
		0:
			if _t >= 6.0:
				s.phase = SlapServer.Phase.FINAL
				s.left = 0.0
				s._send_flow()
				_stage = 1
				_t = 6.0
		1:
			if _t >= 6.6:
				_save("a")
				_stage = 2
		2:
			if _t >= 7.6:
				_save("b")
				preload("res://tests/test_quit.gd").now(self, 0)
				_stage = 3
	if _t > 60.0:
		preload("res://tests/test_quit.gd").now(self, 1)
	return false

func _save(tag: String) -> void:
	var path := ProjectSettings.globalize_path("res://%s_%s.png" % [_shot, tag]) if not _shot.begins_with("/") else "%s_%s.png" % [_shot, tag]
	root.get_texture().get_image().save_png(path)
	print("[slap-final] saved ", path)
