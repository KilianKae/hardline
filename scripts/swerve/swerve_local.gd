class_name SwerveLocal
extends RefCounted
## One player at this machine and the keys or pad that steer them. Alone,
## every key pair and every pad steers; on a couch each player has their own:
##   keys_a  A / D          keys_b  ← / →
##   keys_c  J / L          keys_d  keypad 4 / 6 (or , / .)
##   pad:<n> left stick, d-pad, LB / RB or LT / RT

const DEAD := 0.2
## Stick deflection that turns fully.
const FULL := 0.7
const KEYS := {
	"keys_a": [[KEY_A], [KEY_D]],
	"keys_b": [[KEY_LEFT], [KEY_RIGHT]],
	"keys_c": [[KEY_J], [KEY_L]],
	"keys_d": [[KEY_KP_4, KEY_COMMA], [KEY_KP_6, KEY_PERIOD]],
}

## Tests: a virtual pad ({"lx": stick x}), read like a connected one.
static var test_pad := {}

var slot := 0
var device := ""
var id := 0

func _init(p_slot := 0, p_device := "") -> void:
	slot = p_slot
	device = p_device

func pad() -> int:
	return int(device.substr(4)) if device.begins_with("pad:") else -1

## -1 (left) .. 1 (right).
func turn() -> float:
	var v := 0.0
	if device == "":
		for k: String in ["keys_a", "keys_b"]:
			v += _keys(k)
		for p: int in Input.get_connected_joypads():
			v += _pad(p)
		if not test_pad.is_empty():
			v += _stick(float(test_pad.get("lx", 0.0)))
	elif device.begins_with("pad:"):
		v = _pad(pad())
	else:
		v = _keys(device)
	return clampf(v, -1.0, 1.0)

static func _keys(dev: String) -> float:
	var pair: Array = KEYS.get(dev, [[], []])
	var v := 0.0
	for k: int in pair[0]:
		if Input.is_physical_key_pressed(k):
			v -= 1.0
			break
	for k: int in pair[1]:
		if Input.is_physical_key_pressed(k):
			v += 1.0
			break
	return v

static func _stick(x: float) -> float:
	if absf(x) < DEAD:
		return 0.0
	# Full turn from 70 % of the way.
	return clampf((absf(x) - DEAD) / (FULL - DEAD), 0.0, 1.0) * signf(x)

static func _pad(p: int) -> float:
	if p < 0:
		return 0.0
	var v := _stick(Input.get_joy_axis(p, JOY_AXIS_LEFT_X))
	if Input.is_joy_button_pressed(p, JOY_BUTTON_DPAD_LEFT) or Input.is_joy_button_pressed(p, JOY_BUTTON_LEFT_SHOULDER) \
			or Input.get_joy_axis(p, JOY_AXIS_TRIGGER_LEFT) > 0.5:
		v -= 1.0
	if Input.is_joy_button_pressed(p, JOY_BUTTON_DPAD_RIGHT) or Input.is_joy_button_pressed(p, JOY_BUTTON_RIGHT_SHOULDER) \
			or Input.get_joy_axis(p, JOY_AXIS_TRIGGER_RIGHT) > 0.5:
		v += 1.0
	return clampf(v, -1.0, 1.0)

static func device_name(dev: String) -> String:
	if dev.begins_with("pad:"):
		return "PAD %d" % (int(dev.substr(4)) + 1)
	return {"keys_a": "KEYS  A · D", "keys_b": "KEYS  ← · →", "keys_c": "KEYS  J · L", "keys_d": "KEYS  NUM 4 · 6", "": "ANY"}.get(dev, dev)

static func device_help(dev: String) -> String:
	if dev.begins_with("pad:"):
		return "stick, d-pad or LB / RB"
	match dev:
		"keys_a": return "A left · D right"
		"keys_b": return "← left · → right"
		"keys_c": return "J left · L right"
		"keys_d": return "keypad 4 / 6 (or , / .)"
	return "A / D, ← / →, or a pad's stick or LB / RB"

## Couch devices for n players: two key pairs, then pads, then more keys.
static func couch_devices(n: int) -> PackedStringArray:
	var out := PackedStringArray(["keys_a", "keys_b"])
	for p: int in Input.get_connected_joypads():
		out.append("pad:%d" % p)
	for k: String in ["keys_c", "keys_d"]:
		out.append(k)
	return out.slice(0, clampi(n, 2, 4))
