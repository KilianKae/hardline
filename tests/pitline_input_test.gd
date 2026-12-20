extends SceneTree
## Pitline's controls end to end, headless: real key events through Godot's
## Input into PitLocal.read and a board.
##   $GODOT --headless --path . -s res://tests/pitline_input_test.gd
## - A tap is a small nudge, a held key leans gradually to full, a released
##   key springs back to level, LEVEL levels fast, the opposite key unwinds.
## - Couch halves: WASD drives only keys_a, the arrows only keys_b; solo
##   reads both.
## - Let go on a leaning board and the ball rolls to a stop soon after.
## Exit code 1 on any failure.

const DT := 1.0 / 60.0

var failures: Array[String] = []

func _initialize() -> void:
	_tap_and_hold()
	_couch_halves()
	_settles()
	if failures.is_empty():
		print("[pitline-input] all passed")
	else:
		for f in failures:
			print("[pitline-input] FAIL: ", f)
	preload("res://tests/test_quit.gd").now(self, 0 if failures.is_empty() else 1)

func check(ok: bool, what: String) -> void:
	if not ok:
		failures.append(what)

func _key(code: int, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = down
	Input.parse_input_event(e)
	Input.flush_buffered_events()

func _run(lv: PitLocal, secs: float) -> Vector2:
	var v := Vector2.ZERO
	for i in range(int(round(secs / DT))):
		v = lv.read(DT)
	return v

func _tap_and_hold() -> void:
	var lv := PitLocal.new(0, "")
	_key(KEY_D, true)
	var tap := _run(lv, 0.1)
	_key(KEY_D, false)
	print("[pitline-input] a 0.1 s tap leans the front knob to %.2f" % tap.x)
	check(tap.x > 0.03 and tap.x < 0.15, "tap leaned %.2f" % tap.x)
	var back := _run(lv, 0.2)
	check(back.x == 0.0, "after a tap the knob did not spring back (%.2f)" % back.x)
	_key(KEY_D, true)
	var half := _run(lv, 0.7)
	var full := _run(lv, 0.8)
	print("[pitline-input] holding D: %.2f after 0.7 s, %.2f after 1.5 s" % [half.x, full.x])
	check(half.x > 0.35 and half.x < 0.65, "0.7 s hold leaned %.2f" % half.x)
	check(full.x == 1.0, "1.5 s hold leaned %.2f, want full" % full.x)
	# The other key first unwinds at spring speed.
	_key(KEY_D, false)
	_key(KEY_A, true)
	var rev := _run(lv, 0.3)
	check(rev.x < 0.4, "reversing from full: still %.2f after 0.3 s" % rev.x)
	_key(KEY_A, false)
	var lvl := _run(lv, 0.6)
	check(lvl.x == 0.0, "released knob at %.2f after 0.6 s" % lvl.x)
	# LEVEL (Space) levels a held lean at once.
	_key(KEY_S, true)
	_run(lv, 1.0)
	_key(KEY_S, false)
	_key(KEY_SPACE, true)
	var sp := _run(lv, 0.1)
	_key(KEY_SPACE, false)
	check(absf(sp.y) < 0.05, "SPACE left the side knob at %.2f" % sp.y)

func _couch_halves() -> void:
	var a := PitLocal.new(0, "keys_a")
	var b := PitLocal.new(1, "keys_b")
	var solo := PitLocal.new(0, "")
	_key(KEY_W, true)
	_key(KEY_RIGHT, true)
	var va := Vector2.ZERO
	var vb := Vector2.ZERO
	var vs := Vector2.ZERO
	for i in range(30):
		va = a.read(DT)
		vb = b.read(DT)
		vs = solo.read(DT)
	_key(KEY_W, false)
	_key(KEY_RIGHT, false)
	check(va.y < -0.2 and va.x == 0.0, "keys_a read %s (want W only)" % va)
	check(vb.x > 0.2 and vb.y == 0.0, "keys_b read %s (want → only)" % vb)
	check(vs.x > 0.2 and vs.y < -0.2, "solo read %s (want both)" % vs)

func _settles() -> void:
	var m := PitMazes.get_maze("maple_run")
	var s := PitSim.new(m, 1)
	s.practice()
	s.step(PitSim.STEP)
	var lv := PitLocal.new(0, "")
	lv.sim = s
	# Lean right for 0.8 s along the open top lane, then let go.
	_key(KEY_D, true)
	for i in range(48):
		s.input = lv.read(DT)
		s.advance(DT)
	_key(KEY_D, false)
	var v0 := s.speed()
	var t := 0.0
	while s.speed() > 0.0 and t < 5.0:
		s.input = lv.read(DT)
		s.advance(DT)
		t += DT
	print("[pitline-input] lean 0.8 s: %.3f m/s, then let go: still in %.2f s" % [v0, t])
	check(v0 > 0.03, "a 0.8 s lean only reached %.3f m/s" % v0)
	check(t < 2.0, "let go, the ball rolled on for %.2f s" % t)
	check(s.state == PitSim.State.ROLL, "the ball fell in on the open lane")
