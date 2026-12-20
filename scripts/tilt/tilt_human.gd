class_name TiltHuman
extends RefCounted
## A model of a person at a Tiltline machine, to check that boards are fair
## for hands, not only for bots: what it would like the sticks to do comes
## from a normal TiltBot's plan, but it sees the machine late (a human
## reaction time) and with some error, ten looks a second, and between them
## it plays on a picture in its head that it moves along with its own hands
## (as people do: an internal model, not a camera). It works real controls:
## - KEYS: four keys, each up or down, re-decided at most every TAP seconds
##   (a finger tap), pressed only for a clear wish (no half presses).
## - PAD: two sticks, read like Godot reads an axis action (deadzone 0.12),
##   with a little hand tremor, at 60 Hz.
## In the game (--tilt-human=keys|pad) it sends these as real InputEvents
## (W / S / Up / Down, or the left and right stick Y axes), so the machine
## reads them through the input map like anyone's hands; tests read
## update() straight.

enum Kind { KEYS, PAD }

## Seconds from the machine moving to the hand reacting.
static var REACT := [0.22, 0.2]
## How often the person takes a fresh look (intermittent control).
static var LOOK := 0.1
## A finger tap: the shortest a key stays pressed or released.
static var TAP := 0.08
## A wish this strong presses the key.
static var PRESS := 0.35
const DEADZONE := 0.12
const TREMOR := 0.05

var kind := Kind.KEYS
var sim: TiltSim
## The machine as the person sees it: late, guessed forward.
var seen: TiltSim
var bot: TiltBot
var _rng := RandomNumberGenerator.new()
var _t := 0.0
var _hist: Array = []
## The moves made lately: [time, dt, left, right].
var _moves: Array = []
var _look_in := 0.0
## Keys: the drive the machine gave last frame, the drive still owed.
var _last_drive := Vector2.ZERO
var _owe := Vector2.ZERO
var _dt := 1.0 / 60.0
var _keys := Vector2.ZERO
var _key_age := Vector2(1.0, 1.0)
var _tremor := Vector2.ZERO
var _tremor_t := 0.0
## Events sent last (real input mode): key states and axis values.
var _sent_keys := Vector2.ZERO
var _sent_axes := Vector2.ZERO

func _init(machine: TiltSim, hands := Kind.KEYS, rng_seed := 1) -> void:
	sim = machine
	kind = hands
	_rng.seed = rng_seed
	seen = TiltSim.new(machine.seed, machine.gen)
	seen.practice = true
	bot = TiltBot.new(seen, 1, rng_seed * 7 + 3)

## Stick strengths for this frame, Vector2(left, right), each -1..1: what
## Input.get_action_strength gives for these hands.
func update(dt: float) -> Vector2:
	_t += dt
	_dt = dt
	# Every LOOK seconds the person takes a fresh look, but what they see is
	# REACT old (with a little error); they carry it forward in their head
	# with the moves they made since (an internal model of their own hands).
	# Between looks that picture runs on with the moves they make.
	_hist.append([_t, _snap(sim)])
	var lag: float = REACT[kind]
	while _hist.size() > 2 and float(_hist[1][0]) <= _t - lag:
		_hist.pop_front()
	_look_in -= dt
	if _look_in <= 0.0:
		_look_in = LOOK
		var h: Array = _hist[0]
		_restore(seen, h[1])
		seen.u = clampf(seen.u + _rng.randf_range(-0.0015, 0.0015), TiltSim.BALL_R, TiltSim.W - TiltSim.BALL_R)
		seen.vs *= _rng.randf_range(0.85, 1.15)
		var from_t := float(h[0])
		for m: Array in _moves:
			if float(m[0]) > from_t:
				seen.step(float(m[1]), float(m[2]), float(m[3]))
		seen.events.clear()
	while _moves.size() > 0 and float(_moves[0][0]) < _t - lag - 0.1:
		_moves.pop_front()
	var wish := bot.update(dt)
	if seen.ball != TiltSim.Ball.ON_BAR:
		wish = Vector2.ZERO
	var out := Vector2.ZERO
	match kind:
		Kind.KEYS:
			_key_age += Vector2(dt, dt)
			_keys.x = _key(wish.x, _keys.x, 0)
			_keys.y = _key(wish.y, _keys.y, 1)
			out = _keys
		_:
			_tremor_t -= dt
			if _tremor_t <= 0.0:
				_tremor_t = _rng.randf_range(0.08, 0.2)
				_tremor = Vector2(_rng.randf_range(-TREMOR, TREMOR), _rng.randf_range(-TREMOR, TREMOR))
			var axis := (wish + _tremor).clamp(Vector2(-1, -1), Vector2(1, 1))
			_sent_axes = axis
			out = Vector2(_strength(axis.x), _strength(axis.y))
	# The picture in their head moves with their hands (keys: at the
	# machine's key drive).
	var drive := out
	if kind == Kind.KEYS:
		drive = TiltSim.keys_drive(out, _key_age, seen.left - seen.right, seen.vs)
		_last_drive = drive
	_moves.append([_t, dt, drive.x, drive.y])
	seen.step(dt, drive.x, drive.y)
	seen.events.clear()
	return out

## Keys: what the machine's motors get from the keys held now, as the game
## turns keys into drive (TiltSim.keys_drive). Tests step the machine with it.
func machine_drive(m: TiltSim) -> Vector2:
	return TiltSim.keys_drive(_keys, _key_age, m.left - m.right, m.vs if m.ball == TiltSim.Ball.ON_BAR else 0.0)

static func _snap(m: TiltSim) -> Array:
	return [m.left, m.right, m.v_left, m.v_right, m._a_left, m._a_right, m.u, m.vs, m.ball, m.sink_hole,
		m.sink_t, m.return_t, m.return_from, m.rim_depth, m.rim_hole, m.target, m.board, m._acc, m.bonus, m.balls]

static func _restore(m: TiltSim, a: Array) -> void:
	m.left = a[0]
	m.right = a[1]
	m.v_left = a[2]
	m.v_right = a[3]
	m._a_left = a[4]
	m._a_right = a[5]
	m.u = a[6]
	m.vs = a[7]
	m.ball = a[8]
	m.sink_hole = a[9]
	m.sink_t = a[10]
	m.return_t = a[11]
	m.return_from = a[12]
	m.rim_depth = a[13]
	m.rim_hole = a[14]
	m.target = a[15]
	m.board = a[16]
	m._acc = a[17]
	m.bonus = a[18]
	m.balls = maxi(int(a[19]), 9)

## A person gets a gentle push out of an on/off key by tapping it more or
## less often: the presses add up to about what they want (a running
## balance of wanted minus given drive), a tap at a time.
func _key(w: float, now: float, side: int) -> float:
	var age := _key_age.x if side == 0 else _key_age.y
	var given := _last_drive.x if side == 0 else _last_drive.y
	var owe := (_owe.x if side == 0 else _owe.y) + (w - given) * _dt
	owe = clampf(owe, -0.15, 0.15)
	if side == 0:
		_owe.x = owe
	else:
		_owe.y = owe
	if age < TAP:
		return now
	var v := w + owe * 6.0
	var want := 0.0
	if v > PRESS:
		want = 1.0
	elif v < -PRESS:
		want = -1.0
	if want != now:
		if side == 0:
			_key_age.x = 0.0
		else:
			_key_age.y = 0.0
	return want

## Godot's action strength for an axis at `a` with the tilt deadzone.
static func _strength(a: float) -> float:
	var m := absf(a)
	if m < DEADZONE:
		return 0.0
	return signf(a) * minf(1.0, (m - DEADZONE) / (1.0 - DEADZONE))

## Real input mode: turn this frame's hands into InputEvents (key presses
## and releases, stick motion), so the game reads them through the input map.
func emit(dt: float) -> void:
	var s := update(dt)
	if kind == Kind.KEYS:
		_send_key(KEY_W, KEY_S, s.x, _sent_keys.x)
		_send_key(KEY_UP, KEY_DOWN, s.y, _sent_keys.y)
		_sent_keys = s
	else:
		for side in range(2):
			var e := InputEventJoypadMotion.new()
			e.device = 0
			e.axis = JOY_AXIS_LEFT_Y if side == 0 else JOY_AXIS_RIGHT_Y
			# Stick up is negative Y.
			e.axis_value = -(_sent_axes.x if side == 0 else _sent_axes.y)
			Input.parse_input_event(e)

static func _send_key(up: Key, down: Key, want: float, was: float) -> void:
	if want == was:
		return
	if was > 0.0:
		_press(up, false)
	elif was < 0.0:
		_press(down, false)
	if want > 0.0:
		_press(up, true)
	elif want < 0.0:
		_press(down, true)

static func _press(k: Key, on: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = k
	e.physical_keycode = k
	e.pressed = on
	Input.parse_input_event(e)
