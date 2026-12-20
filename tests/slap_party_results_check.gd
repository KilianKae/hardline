extends Node
## The work of tests/slap_party_results.gd (see there).

const START := "res://scenes/games_hub.tscn"
var _fails: Array = []

func _ready() -> void:
	_run()

func _scene() -> Node:
	return get_tree().current_scene

func _wait_for(cond: Callable, limit: float, what: String) -> bool:
	var t := 0.0
	while not cond.call():
		await get_tree().process_frame
		t += get_process_delta_time()
		if t > limit:
			_fails.append("timed out: " + what)
			return false
	return true

func _run() -> void:
	await get_tree().create_timer(0.5).timeout
	var party := Party.get_party()
	if party.host(false) != OK:
		_done(["could not host a LAN party"])
		return
	party.start("slap")
	if not await _wait_for(func() -> bool: return _scene() != null and _scene().scene_file_path.ends_with("slap.tscn") \
			and _scene().get("server") != null, 20.0, "Slapline opens for the party"):
		return _done(_fails)
	var game := _scene()
	var server: SlapServer = game.get("server")
	# A party of one (automated runs have no bots): add one so the table deals.
	server.bot_target = 1
	server.fill_bots()
	server.skip_lobby()
	if not await _wait_for(func() -> bool: return server._running(), 20.0, "the game deals"):
		return _done(_fails)
	server._finish()
	if not await _wait_for(func() -> bool: return int(game.get("phase")) == SlapServer.Phase.RESULTS and game.hud._results_t >= 0.2, 20.0, "the podium shows"):
		return _done(_fails)
	var btn: Button = game.hud._party_btn
	if btn == null or not btn.visible or not btn.text.begins_with("BACK TO THE PARTY"):
		_fails.append("the results screen shows BACK TO THE PARTY (%s)" % ("none" if btn == null else "'%s', visible %s" % [btn.text, btn.visible]))
	if btn != null and btn.focus_mode != Control.FOCUS_NONE:
		_fails.append("the party button must not take focus (Space slaps)")
	var e := InputEventKey.new()
	e.keycode = KEY_ESCAPE
	e.physical_keycode = KEY_ESCAPE
	e.pressed = true
	Input.parse_input_event(e)
	var r := e.duplicate() as InputEventKey
	r.pressed = false
	Input.parse_input_event(r)
	await _wait_for(func() -> bool: return _scene() != null and _scene().scene_file_path == START, 10.0, "Esc on the results goes back to the party view")
	if not party.in_party():
		_fails.append("the party is still up after going back")
	_done(_fails)

func _done(fails: Array) -> void:
	for f: String in fails:
		print("[slap-party] FAIL: " + f)
	print("[slap-party] results -> party view: %s" % ("passed" if fails.is_empty() else "FAILED"))
	preload("res://tests/test_quit.gd").now(get_tree(), 0 if fails.is_empty() else 1)
