extends Node
## Drives the active Frontline scene solely through real InputEventKey events
## (R swap, Enter play / aim-fire, P pass, Space ready) until RESULTS.

var _t := 0.0
var _cd := 0.25
var _swapped := false
var _plays := 0
var _passes := 0
var _drafts := 0
var _done := false

func _process(delta: float) -> void:
	if _done:
		return
	_t += delta
	var scene := get_tree().current_scene
	if scene == null:
		return
	if _t > 45.0:
		_done = true
		printerr("[frontline_human] TIMEOUT (phase=%s plays=%d passes=%d)" % [str(scene.get("phase")), _plays, _passes])
		get_tree().quit(1)
		return
	_cd -= delta
	if _cd > 0.0:
		return
	_cd = 0.14
	var ph: int = int(scene.get("phase"))
	if ph == FrontServer.Phase.RESULTS:
		_done = true
		var srv: FrontServer = scene.get("server")
		var rejected: int = srv.stats.rejected if srv != null else 0
		var inv: String = srv.sim.check_invariants() if srv != null and srv.sim != null else ""
		print("[frontline_human] COMPLETE! seats=%d plays=%d passes=%d drafts=%d swapped=%s rejected=%d inv='%s'" % [
			FrontConfig.seats, _plays, _passes, _drafts, str(_swapped), rejected, inv])
		if rejected != 0 or inv != "" or _plays < 3 or _drafts != int(srv.sim.round_no) - 1:
			printerr("[frontline_human] FAILED checks!")
			get_tree().quit(1)
		else:
			print("[frontline_human] ALL PASSED")
			get_tree().quit(0)
		return
	elif scene.choice.is_open():
		_tap_key(KEY_RIGHT)
		_tap_key(KEY_ENTER)
		_drafts += 1
	elif ph == FrontServer.Phase.WARMUP or ph == FrontServer.Phase.ROUND_END:
		_tap_key(KEY_SPACE)
	elif ph == FrontServer.Phase.PLAY and bool(scene.call("can_act")):
		var st: Dictionary = scene.get("state")
		if not _swapped and int(st.get("round", 0)) == 1:
			_swapped = true
			_tap_key(KEY_R)
			return
		if bool(scene.get("aiming")):
			_tap_key(KEY_ENTER)
			_plays += 1
		elif bool(scene.call("has_any_playable_card")):
			var my_sd: Dictionary = scene.call("seat_state", int(scene.get("my_seat")))
			var rv_sd: Dictionary = scene.call("seat_state", int(scene.get("target_seat")))
			if bool(rv_sd.get("passed", false)) and int(my_sd.get("power", 0)) > int(rv_sd.get("power", 0)):
				_tap_key(KEY_P)
				_passes += 1
			else:
				_tap_key(KEY_ENTER)
				if not bool(scene.get("aiming")):
					_plays += 1
		else:
			_tap_key(KEY_P)
			_passes += 1

func _tap_key(keycode: Key) -> void:
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.pressed = true
	Input.parse_input_event(ev)
	var up := InputEventKey.new()
	up.keycode = keycode
	up.pressed = false
	Input.parse_input_event(up)
