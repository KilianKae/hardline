class_name GolfHands
extends RefCounted
## A human model that plays the real game through input events (playtests:
## `--golf-human=casual|good`, `--golf-hands=keys|mouse`), instead of
## handing the putt straight to the host like a bot.
##
## It sees like a person (GolfJudge.Model picks the line, with a person's
## misjudgement), then its hands do what a player's do:
## - a reaction beat once the ball rests, then a look at the hole;
## - keys: hold A or D to swing the aim round at the game's turn speed, Shift
##   for the last bit, let go when it looks right (to within a hand's
##   precision); mouse: move the pointer out along the line, with lag and
##   wobble;
## - hold Space (or the mouse button) and watch the meter swing; let go when
##   it reaches the power wanted, give or take a reaction's jitter.
## Everything goes through Input.parse_input_event, so it exercises the same
## code a person's keys do: can_putt, the meter, cancels, the pending lock.

const STYLES := {
	# [line model, reaction s, aim tolerance rad, release jitter s]
	"casual": [GolfJudge.CASUAL, [0.5, 1.1], 0.05, 0.045],
	"good": [GolfJudge.GOOD, [0.35, 0.8], 0.025, 0.025],
}

enum Step { IDLE, LOOK, TURN, CHARGE }

var golf: Node
## Whose hands: P1 (golf itself) or a couch guest (a GolfSeat), and their keys
## [left, right, hold to putt, cancel, fine].
var seat: GolfSeat
var me: Object
var keys: Array = [KEY_A, KEY_D, KEY_SPACE, KEY_S, KEY_SHIFT]
var style := "casual"
var device := "keys"
var model: GolfJudge.Model
var step := Step.IDLE
var rng := RandomNumberGenerator.new()
var _wait := 0.0
var _want_angle := 0.0
var _want_power := 0.0
var _release_at := 0.0
var _turn_key := 0
var _shift := false
var _held := false
var _mouse := Vector2.ZERO
var _sim_seen := -1.0
## A couch guest on a gamepad: its device, driven with joypad events.
var pad_dev := -1
## Totals for the summary line.
var putts := 0
var aim_err := 0.0
var power_err := 0.0
var cancels := 0
var holes := {}

func _init(g: Node, p_style: String, p_device: String, p_seat: GolfSeat = null) -> void:
	golf = g
	seat = p_seat
	me = g if seat == null else seat
	style = p_style if STYLES.has(p_style) else "casual"
	device = p_device if p_device in ["keys", "mouse"] and seat == null else "keys"
	if seat != null and seat.pad() >= 0:
		device = "pad"
		pad_dev = seat.pad()
	elif seat != null:
		keys = GolfSeat.KEYS[seat.device]
	rng.seed = hash(style + device) + 11 + (seat.slot * 7 if seat != null else 0)

func _id() -> int:
	return Net.local_id if seat == null else seat.id

func tick(delta: float) -> void:
	if model == null or model.id != _id():
		var line: Array = (STYLES[style] as Array)[0]
		# The hands add their own error, so the eye is a little better than the model's.
		model = GolfJudge.Model.new(_id(), [float(line[0]) * 0.6, float(line[1]) * 0.6, int(line[2])], rng.randi())
	var can: bool = me.can_putt()
	if not can:
		if step != Step.IDLE:
			_let_go_all()
			step = Step.IDLE
		return
	var sp: Array = STYLES[style]
	match step:
		Step.IDLE:
			var rr: Array = sp[1]
			_wait = rng.randf_range(float(rr[0]), float(rr[1]))
			model.phase = GolfBot.Phase.WAIT
			step = Step.LOOK
		Step.LOOK:
			_wait -= delta
			var sim: GolfSim = golf._mirror_sim()
			var shot := model.think(sim, golf.field, delta, 6000)
			if not shot.is_empty() and _wait <= 0.0:
				_want_angle = float(shot[0])
				_want_power = float(shot[1])
				step = Step.TURN
				_mouse = golf.get_viewport().get_mouse_position()
		Step.TURN:
			if device == "keys":
				_turn_keys()
			elif device == "pad":
				_turn_pad()
			else:
				_turn_mouse(delta)
			var err := absf(angle_difference(float(me.aim), _want_angle))
			if err <= float(sp[2]) * 0.6 or (device != "keys" and err <= float(sp[2])):
				if device != "pad":
					_key(keys[0], false)
					_key(keys[1], false)
					_key(keys[4], false)
				_turn_key = 0
				# Press and start watching the meter.
				_charge(true)
				var jitter := rng.randfn(0.0, float(sp[3]))
				_release_at = _want_power * float(golf.CHARGE_TIME) + jitter
				_wait = 0.0
				step = Step.CHARGE
		Step.CHARGE:
			_wait += delta
			if not bool(me.charging):
				if _wait > 0.15:
					# The press did not take (the hole changed under us): start over.
					_let_go_all()
					step = Step.IDLE
				return  # the meter has not started yet: watch it from when it does
			if device == "mouse":
				_turn_mouse(delta)
			if float(me.charge_t) >= maxf(0.02, _release_at):
				var got: float = me.power
				_charge(false)
				putts += 1
				aim_err += absf(angle_difference(float(me.aim), _want_angle))
				power_err += absf(got - _want_power)
				var hk := "%d" % int(golf.hole_no)
				holes[hk] = int(holes.get(hk, 0)) + 1
				step = Step.IDLE

func _turn_keys() -> void:
	var d := angle_difference(float(me.aim), _want_angle)
	var want := 1 if d > 0.0 else -1
	var fine := absf(d) < 0.3
	if fine != _shift:
		_key(keys[4], fine)
		_shift = fine
	if want != _turn_key:
		_key(keys[1] if _turn_key > 0 else keys[0], false)
		_key(keys[1] if want > 0 else keys[0], true)
		_turn_key = want

func _turn_mouse(delta: float) -> void:
	var r: Array = me.my_row()
	if r.is_empty():
		return
	var ball: Vector2 = r[1]
	var goal: Vector2 = golf.to_screen(ball + Vector2.from_angle(_want_angle) * 160.0)
	_mouse = _mouse.lerp(goal, minf(1.0, delta * 7.0)) + Vector2(rng.randfn(0.0, 0.6), rng.randfn(0.0, 0.6))
	var ev := InputEventMouseMotion.new()
	ev.position = _mouse
	ev.global_position = _mouse
	ev.relative = Vector2(1, 0)
	Input.parse_input_event(ev)
	golf.get_viewport().warp_mouse(_mouse)

## The left stick held toward the line, a thumb's wobble off it.
func _turn_pad() -> void:
	var a := _want_angle + rng.randfn(0.0, 0.015)
	_axis(JOY_AXIS_LEFT_X, cos(a) * 0.9)
	_axis(JOY_AXIS_LEFT_Y, sin(a) * 0.9)

func _axis(axis: JoyAxis, v: float) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.device = pad_dev
	ev.axis = axis
	ev.axis_value = v
	Input.parse_input_event(ev)

func _charge(down: bool) -> void:
	_held = down
	if device == "pad":
		var jb := InputEventJoypadButton.new()
		jb.device = pad_dev
		jb.button_index = JOY_BUTTON_A
		jb.pressed = down
		Input.parse_input_event(jb)
		if not down:
			_axis(JOY_AXIS_LEFT_X, 0.0)
			_axis(JOY_AXIS_LEFT_Y, 0.0)
	elif device == "mouse":
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = down
		ev.position = _mouse
		ev.global_position = _mouse
		Input.parse_input_event(ev)
	else:
		_key(keys[2], down)

func _let_go_all() -> void:
	if _held:
		cancels += 1
		_charge(false)
	if device == "pad":
		_axis(JOY_AXIS_LEFT_X, 0.0)
		_axis(JOY_AXIS_LEFT_Y, 0.0)
	else:
		for k in [keys[0], keys[1], keys[4]]:
			_key(k, false)
	_turn_key = 0
	_shift = false

func _key(code: Key, down: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	ev.keycode = code
	ev.pressed = down
	Input.parse_input_event(ev)

func summary() -> String:
	var n := maxi(1, putts)
	return "%sstyle %s hands %s putts %d aim_err %.3f rad power_err %.3f cancels %d" % ["P%d " % (seat.slot + 1) if seat != null else "", style, device, putts, aim_err / n, power_err / n, cancels]
