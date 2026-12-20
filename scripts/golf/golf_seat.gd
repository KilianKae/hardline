class_name GolfSeat
extends RefCounted
## A couch guest at the host's screen: their device, their ball, their aim
## and meter. Everyone shares the one view of the hole (no split screen):
## P1 has the mouse and W A S D, the guests have the arrows, I J K L or a
## gamepad each. The host's GolfServer treats a guest as a local player.

const DEADZONE := 0.45
## The keyboard sets: aim left / right, hold to putt, cancel, fine aim.
const KEYS := {
	"keys_b": [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_SLASH],
	"keys_c": [KEY_J, KEY_L, KEY_I, KEY_K, KEY_U],
}

var golf: Node
var id := 0
var slot := 1
var device := "keys_b"
var aim := 0.0
var power := 0.0
var charging := false
var charge_t := 0.0
var _was_rest := false
var _held := false
var _cancel_held := false
var _trig := false

func _init(g: Node, p_id: int, p_device: String, p_slot: int) -> void:
	golf = g
	id = p_id
	device = p_device
	slot = p_slot

static func device_name(dev: String) -> String:
	if dev.begins_with("pad:"):
		return "GAMEPAD %d" % (int(dev.substr(4)) + 1)
	return {"keys_a": "MOUSE + W A S D", "keys_b": "ARROW KEYS", "keys_c": "I J K L"}.get(dev, dev)

static func device_help(dev: String) -> String:
	if dev.begins_with("pad:"):
		return "stick: aim  ·  hold A (or RT): power, let go: putt  ·  B: cancel"
	match dev:
		"keys_a":
			return "mouse or A D: aim  ·  hold click / SPACE: power  ·  S: cancel"
		"keys_b":
			return "← →: aim (/ fine)  ·  hold ↑: power, let go: putt  ·  ↓: cancel"
		"keys_c":
			return "J L: aim (U fine)  ·  hold I: power, let go: putt  ·  K: cancel"
	return ""

## Keys and pads a guest owns, so P1's input leaves them alone.
static func owns_key(devices: PackedStringArray, code: Key) -> bool:
	for d: String in devices:
		if KEYS.has(d) and (KEYS[d] as Array).has(code):
			return true
	return false

func pad() -> int:
	return int(device.substr(4)) if device.begins_with("pad:") else -1

func my_row() -> Array:
	for r: Array in golf.rows:
		if int(r[0]) == id:
			return r
	return []

func can_putt() -> bool:
	if golf.paused or golf.hud.blocks_input() or golf.hole == null:
		return false
	if not (golf.phase == GolfServer.Phase.PLAY or golf.phase == GolfServer.Phase.WARMUP):
		return false
	var r := my_row()
	return not r.is_empty() and int(r[3]) == GolfPhysics.State.REST

func tick(delta: float) -> void:
	var ok := can_putt()
	var r := my_row()
	if ok and not _was_rest:
		charging = false
		power = 0.0
		var from: Vector2 = r[1]
		var q: Vector2 = golf.field.ahead_of(from, 140.0) if golf.field != null else golf.hole.cup
		aim = (q - from).angle() if q.distance_to(from) > 6.0 else (golf.hole.cup - from).angle()
	_was_rest = ok
	var down := _charge_down()
	var cancel := _cancel_down()
	if not ok:
		if charging and golf.server != null:
			golf.server.local_aim(id, aim, 0.0, false)  # others stop seeing a charging line
		charging = false
		power = 0.0
		_held = down
		_cancel_held = cancel
		return
	# Aim.
	var turn := 0.0
	var fine := false
	if KEYS.has(device):
		var k: Array = KEYS[device]
		if Input.is_physical_key_pressed(k[0]):
			turn -= 1.0
		if Input.is_physical_key_pressed(k[1]):
			turn += 1.0
		fine = Input.is_physical_key_pressed(k[4])
	elif pad() >= 0:
		var p := pad()
		var st := Vector2(Input.get_joy_axis(p, JOY_AXIS_LEFT_X), Input.get_joy_axis(p, JOY_AXIS_LEFT_Y))
		if st.length() > DEADZONE:
			aim = lerp_angle(aim, st.angle(), minf(1.0, delta * 10.0))
		var rx := Input.get_joy_axis(p, JOY_AXIS_RIGHT_X)
		if absf(rx) > 0.2:
			turn += rx * 0.3
		if Input.is_joy_button_pressed(p, JOY_BUTTON_DPAD_LEFT):
			turn -= 0.35
		if Input.is_joy_button_pressed(p, JOY_BUTTON_DPAD_RIGHT):
			turn += 0.35
	if turn != 0.0:
		aim = wrapf(aim + turn * golf.TURN_SPEED * (0.22 if fine else 1.0) * delta, -PI, PI)
	# Charge on press, putt on release, cancel.
	if cancel and not _cancel_held and charging:
		charging = false
		power = 0.0
		Audio.flat("ui_click", -10.0)
	elif down and not _held and not charging:
		charging = true
		charge_t = 0.0
		power = 0.0
		Audio.flat("golf_charge", -14.0)
	elif not down and _held and charging:
		charging = false
		if power >= 0.015 and golf.server != null:
			golf.server.shoot(id, aim, power)
		power = 0.0
		charge_t = 0.0
	_held = down
	_cancel_held = cancel
	if charging:
		charge_t += delta
		var ph := fmod(charge_t / golf.CHARGE_TIME, 2.0)
		power = ph if ph <= 1.0 else 2.0 - ph
	if golf.server != null:
		golf.server.local_aim(id, aim, power, charging)

func _charge_down() -> bool:
	if KEYS.has(device):
		return Input.is_physical_key_pressed((KEYS[device] as Array)[2])
	var p := pad()
	if p < 0:
		return false
	return Input.is_joy_button_pressed(p, JOY_BUTTON_A) or Input.get_joy_axis(p, JOY_AXIS_TRIGGER_RIGHT) > 0.5

func _cancel_down() -> bool:
	if KEYS.has(device):
		return Input.is_physical_key_pressed((KEYS[device] as Array)[3])
	var p := pad()
	return p >= 0 and Input.is_joy_button_pressed(p, JOY_BUTTON_B)
