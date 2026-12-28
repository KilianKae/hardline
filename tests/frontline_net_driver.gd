extends Node
## See frontline_net.gd. Runs in the host and in the client it starts.

const LIMIT := 80.0

var _client := false
var _child := -1
var _t := 0.0
var _fails := 0
var _rivals := {}   # round -> rival seat on this screen
var _done := false
var _joined := false  # host: the client sat at the table

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_client = "--net-client" in OS.get_cmdline_user_args()
	if not _client:
		var args := ["--headless", "--path", ProjectSettings.globalize_path("res://"), "-s", "res://tests/frontline_net.gd", "--"]
		args.append_array(OS.get_cmdline_user_args())
		args.append_array(["--net-client", "--join=127.0.0.1"])
		_child = OS.create_process(OS.get_executable_path(), args)

func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
		printerr("[frontline_net] %s FAIL: %s" % ["client" if _client else "host", what])

func _process(delta: float) -> void:
	if _done:
		return
	_t += delta
	var scene := get_tree().current_scene
	if _t > LIMIT:
		_check(false, "timed out")
		_finish()
	if scene == null or not scene.has_method("seat_state") or int(scene.my_seat) < 0:
		return
	if scene.server != null:
		_joined = _joined or scene.server.players.values().filter(func(r: FrontServer.Rec) -> bool: return not r.bot).size() == 2
	var rd := int(scene.state.get("round", 0))
	if rd > 0:
		var foe := int(scene.target_seat)
		_check(foe != int(scene.my_seat) and int(scene.seat_state(foe).get("foe", -1)) == int(scene.my_seat), "the rival on screen is not mine")
		_check(int(_rivals.get(rd, foe)) == foe, "the rival changed during round %d" % rd)
		_rivals[rd] = foe
	if int(scene.phase) == FrontServer.Phase.RESULTS and not scene.is_playing_back():
		_check(rd == 3 and _rivals.size() == 3, "three rounds expected, saw %s" % str(_rivals))
		var met := {}
		for f: int in _rivals.values():
			met[f] = true
		_check(met.size() == 3, "met a rival twice: %s" % str(_rivals))
		_check((scene.results as Array).size() == 4, "four results expected")
		var srv: FrontServer = scene.server
		if srv != null:
			_check(srv.stats.rejected == 0, "%d plays refused" % srv.stats.rejected)
			_check(srv.sim.check_invariants() == "", srv.sim.check_invariants())
			_check(_joined, "the client is not at the table")
		_finish()

func _finish() -> void:
	_done = true
	if not _client:
		# The client reports first: its exit code decides with ours.
		for _i in range(100):
			if not OS.is_process_running(_child):
				break
			await get_tree().create_timer(0.1, true).timeout
		if OS.is_process_running(_child):
			_check(false, "the client did not finish")
			OS.kill(_child)
		else:
			_check(OS.get_process_exit_code(_child) == 0, "the client failed")
	print("[frontline_net] %s %s, %.0f s" % ["client" if _client else "host", "ALL PASSED" if _fails == 0 else "%d FAILURES" % _fails, _t])
	get_tree().quit(1 if _fails > 0 else 0)
