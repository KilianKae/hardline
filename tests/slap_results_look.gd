extends SceneTree
## The win moment, caught: plays a quick game against bots (--bot: you are
## on autopilot), then ends it on the host. --win knocks the bots out (YOU
## WIN!); without it you are cut and the game ends 6 s later (the podium's
## line about how close you came). Screenshots the podium as it rises and
## once it has settled.
##   $GODOT --path . --resolution 1600x900 --disable-vsync --max-fps 60 -s res://tests/slap_results_look.gd -- --bot --slap-bots=3 --port=24847 [--win]
## Saves test-output/slap_results_<win|loss>_<a|b>.png and prints the podium's line.

var _win := false
var _t := 0.0
var _stage := 0
var _shots := 0
var _cut_at := -1.0

func _initialize() -> void:
	_win = "--win" in OS.get_cmdline_user_args()
	change_scene_to_file("res://scenes/slap.tscn")

func _process(delta: float) -> bool:
	if preload("res://tests/test_quit.gd").going():
		return false
	var sc := current_scene
	if sc == null or sc.get("server") == null:
		return false
	var s: SlapServer = sc.get("server")
	if s.phase == SlapServer.Phase.PLAY or s.phase == SlapServer.Phase.SUDDEN or s.phase == SlapServer.Phase.RESULTS:
		_t += delta
	if _t > 80.0:
		print("[slap-results] FAIL: stuck at stage %d" % _stage)
		preload("res://tests/test_quit.gd").now(self, 1)
		return false
	var me: int = sc.get("locals")[0].id
	var my_seat := (s.players[me] as SlapServer.Rec).seat
	match _stage:
		0:
			if _t >= 9.0:
				if _win:
					for seat in range(s.seats.size()):
						if seat != my_seat:
							s._knock(seat, SlapServer.Out.CUT)
					s._check_end()
					_stage = 2
				else:
					s._knock(my_seat, SlapServer.Out.CUT)
					_cut_at = _t
					_stage = 1
		1:
			if _t >= _cut_at + 6.0:
				s._finish()
				_stage = 2
		2:
			if s.phase == SlapServer.Phase.RESULTS:
				_stage = 3
				_t = 0.0
		3:
			var hud: Node = sc.get("hud")
			var rt := float(hud.get("_results_t"))
			if _shots == 0 and rt >= 0.25:
				_shot("a")
			elif _shots == 1 and rt >= 1.6:
				_shot("b")
				print("[slap-results] %s: title for %s, line: \"%s\"" % ["win" if _win else "loss", sc.call("who", int((sc.get("results") as Array)[0][0])), sc.get("close_line")])
				preload("res://tests/test_quit.gd").now(self, 0)
				return false
	return false

func _shot(tag: String) -> void:
	_shots += 1
	var img := root.get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://test-output"))
	var path := "res://test-output/slap_results_%s_%s.png" % ["win" if _win else "loss", tag]
	img.save_png(path)
	print("[slap-results] saved ", path)
