extends Node

var _fails := 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	await _run()
	if _fails > 0:
		print("[game_pause_check] FAIL (%d)" % _fails)
		Audio.quit_game(1)
	else:
		print("[game_pause_check] OK")
		Audio.quit_game(0)

func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		print("FAIL: %s" % msg)

func _run() -> void:
	# 1. Verify all 15 modified game HUD / scene scripts load cleanly.
	var scripts := [
		"res://scripts/ui/game_pause.gd",
		"res://scripts/ui/hud.gd",
		"res://scripts/race/race_hud.gd",
		"res://scripts/tilt/tilt_hud.gd",
		"res://scripts/keep/keep_hud.gd",
		"res://scripts/pitline/pit_hud.gd",
		"res://scripts/marble/marble_hud.gd",
		"res://scripts/stack/stack_hud.gd",
		"res://scripts/pull/pull_hud.gd",
		"res://scripts/dice/dice_hud.gd",
		"res://scripts/slap/slap_hud.gd",
		"res://scripts/president/president.gd",
		"res://scripts/sumo/sumo_hud.gd",
		"res://scripts/golf/golf_hud.gd",
		"res://scripts/artillery/arc_hud.gd",
		"res://scripts/swerve/swerve_hud.gd",
		"res://scripts/feud/feud_hud.gd",
		"res://scripts/belt/belt_hud.gd",
	]
	for path: String in scripts:
		var res := load(path)
		_check(res != null, "failed to load %s" % path)
		_check(res is GDScript and (res as GDScript).can_instantiate(), "cannot instantiate %s" % path)

	# 2. Proto.P_PAUSE schema validation.
	_check(Proto.valid([Proto.P_PAUSE, 1, "Alice"]), "P_PAUSE valid payload rejected")
	_check(not Proto.valid([Proto.P_PAUSE, "bad"]), "P_PAUSE invalid payload accepted")

	# 3. Local true-pause + Net.now() freeze + note switching.
	var host := Node.new()
	add_child(host)
	var panel := PanelContainer.new()
	host.add_child(panel)
	var note := Label.new()
	panel.add_child(note)
	var opened := [false]
	var gp_ref := [null]
	var toggle := func() -> void:
		opened[0] = not opened[0]
		gp_ref[0].sync(opened[0])
	var gp := GamePause.attach(host, panel, toggle, {
		"note": note,
		"online_note": "Online running",
		"countdown": false,
	})
	gp_ref[0] = gp
	await get_tree().process_frame

	_check(panel.process_mode == Node.PROCESS_MODE_ALWAYS, "pause panel should be PROCESS_MODE_ALWAYS")
	_check(GamePause.can_freeze(), "offline should allow freeze")
	_check(note.text == GamePause.LOCAL_NOTE, "local note expected, got '%s'" % note.text)

	var t_before := Net.now()
	toggle.call()
	_check(get_tree().paused, "tree should be paused locally")
	_check(gp.is_frozen(), "GamePause should report frozen")
	var t_paused := Net.now()
	await get_tree().create_timer(0.12, true).timeout
	var t_still_paused := Net.now()
	_check(is_equal_approx(t_paused, t_still_paused), "Net.now() must freeze while paused (%f vs %f)" % [t_paused, t_still_paused])

	# Unpause immediately (countdown: false).
	toggle.call()
	_check(not get_tree().paused, "tree should unpause immediately when countdown=false")
	_check(not gp.is_frozen(), "GamePause should not be frozen after resume")
	var t_after := Net.now()
	_check(t_after - t_before < 0.08, "Net.now() should not jump by pause duration (delta=%f)" % (t_after - t_before))

	# 4. Resume countdown simulation (force countdown directly).
	gp._use_countdown = true
	toggle.call()
	_check(get_tree().paused, "tree should freeze on second pause")
	gp._start_countdown()
	_check(gp.is_counting(), "countdown should be active")
	_check(get_tree().paused, "tree should stay paused during countdown")
	gp._process(GamePause.RESUME_STEP * 3.1)
	_check(not gp.is_counting(), "countdown should finish after 3 steps")
	_check(not get_tree().paused, "tree should unpause after countdown finishes")

	# 5. Late-join auto-unpause when a remote peer is accepted.
	opened[0] = false
	toggle.call()
	_check(get_tree().paused, "tree should be paused before remote peer joins")
	Net.role = Net.Role.HOST
	Net.local_id = 1
	Net.members[2] = true
	Net.accepted.emit(2)
	_check(not get_tree().paused, "tree must auto-unpause when remote peer joins")
	_check(note.text == "Online running", "note should switch to online_note, got '%s'" % note.text)

	# 6. Party host pause freezes even with remote members.
	var p := Party.get_party()
	p.hosting = true
	_check(Party.can_pause_party(), "party host with remote members should be able to party-pause")
	Party.set_party_paused(true)
	_check(get_tree().paused, "party pause should freeze tree")
	_check(Party.is_party_paused(), "Party.is_party_paused() should be true")
	Party.set_party_paused(false)
	_check(not Party.is_party_paused(), "Party.is_party_paused() should be false")
	_check(not get_tree().paused, "party unpause should unfreeze tree in headless")

	# 7. Cleanup on _exit_tree() always unfreezes.
	p.hosting = false
	Net.members.clear()
	Net.role = Net.Role.NONE
	opened[0] = false
	toggle.call()
	_check(get_tree().paused, "paused before scene exit")
	host.queue_free()
	await get_tree().process_frame
	_check(not get_tree().paused, "_exit_tree must always clear get_tree().paused")
