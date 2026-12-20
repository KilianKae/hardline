class_name KeepLocal
extends RefCounted
## One player at this machine. Solo there is one, reading every keyboard and
## pad. On the couch there are 2-4 on one screen, each on their own device:
## the left keyboard half (WASD + Space), the right half (arrows + Enter /
## right Shift) or one gamepad (stick or D-pad + A / RB / RT).
##
## Input is a screen-space direction; the scene projects it on the keep's
## track as drawn, so the ward follows the key you press: left and right
## for the keep at the bottom, up and down for the keeps at the sides.

const KEYS_A := {"up": [KEY_W], "down": [KEY_S], "left": [KEY_A], "right": [KEY_D], "catch": [KEY_SPACE, KEY_C]}
const KEYS_B := {"up": [KEY_UP], "down": [KEY_DOWN], "left": [KEY_LEFT], "right": [KEY_RIGHT],
	"catch": [KEY_ENTER, KEY_KP_ENTER, KEY_SLASH, KEY_KP_0]}
const PAD_CATCH := [JOY_BUTTON_A, JOY_BUTTON_RIGHT_SHOULDER, JOY_BUTTON_B]
const DEAD := 0.2
## Right Shift also catches on the arrow keys (set from key events: polling
## cannot tell the two Shift keys apart).
static var right_shift := false

var slot := 0
## "" (solo: every device), "keys_a", "keys_b" or "pad:<device>".
var device := ""
var id := 0
var seat := -1
var name := ""

func _init(p_slot := 0, p_device := "") -> void:
	slot = p_slot
	device = p_device

func pad() -> int:
	return int(device.substr(4)) if device.begins_with("pad:") else -1

## Screen-space direction (length up to 1).
func direction() -> Vector2:
	var v := Vector2.ZERO
	if device == "":
		v = _keys(KEYS_A) + _keys(KEYS_B)
		for p in Input.get_connected_joypads():
			v += _stick(p)
	elif pad() >= 0:
		v = _stick(pad())
	else:
		v = _keys(KEYS_A if device == "keys_a" else KEYS_B)
	return v.limit_length(1.0)

func catching() -> bool:
	if device == "":
		return _down(KEYS_A, "catch") or _down(KEYS_B, "catch") or right_shift or Input.is_physical_key_pressed(KEY_SHIFT) or _any_pad_catch()
	if pad() >= 0:
		return _pad_catch(pad())
	if device == "keys_a":
		return _down(KEYS_A, "catch")
	return _down(KEYS_B, "catch") or right_shift

func _any_pad_catch() -> bool:
	for p in Input.get_connected_joypads():
		if _pad_catch(p):
			return true
	return false

func _pad_catch(p: int) -> bool:
	for b: int in PAD_CATCH:
		if Input.is_joy_button_pressed(p, b):
			return true
	return Input.get_joy_axis(p, JOY_AXIS_TRIGGER_RIGHT) > 0.4 or Input.get_joy_axis(p, JOY_AXIS_TRIGGER_LEFT) > 0.4

func _stick(p: int) -> Vector2:
	var v := Vector2(Input.get_joy_axis(p, JOY_AXIS_LEFT_X), Input.get_joy_axis(p, JOY_AXIS_LEFT_Y))
	if v.length() < DEAD:
		v = Vector2.ZERO
	else:
		v = v.normalized() * (v.length() - DEAD) / (1.0 - DEAD)
	if Input.is_joy_button_pressed(p, JOY_BUTTON_DPAD_LEFT):
		v.x = -1.0
	elif Input.is_joy_button_pressed(p, JOY_BUTTON_DPAD_RIGHT):
		v.x = 1.0
	if Input.is_joy_button_pressed(p, JOY_BUTTON_DPAD_UP):
		v.y = -1.0
	elif Input.is_joy_button_pressed(p, JOY_BUTTON_DPAD_DOWN):
		v.y = 1.0
	return v

func _keys(map: Dictionary) -> Vector2:
	return Vector2(
		(1.0 if _down(map, "right") else 0.0) - (1.0 if _down(map, "left") else 0.0),
		(1.0 if _down(map, "down") else 0.0) - (1.0 if _down(map, "up") else 0.0))

func _down(map: Dictionary, btn: String) -> bool:
	for k: int in map.get(btn, []):
		if Input.is_physical_key_pressed(k):
			return true
	return false

static func device_name(dev: String) -> String:
	if dev.begins_with("pad:"):
		return "PAD %d" % (int(dev.substr(4)) + 1)
	return {"keys_a": "KEYBOARD  W A S D", "keys_b": "KEYBOARD  ARROWS", "": "ANY"}.get(dev, dev)

static func device_help(dev: String) -> String:
	if dev.begins_with("pad:"):
		return "Stick or D-pad: slide your ward · hold A / RB: catch"
	if dev == "keys_a":
		return "W A S D: slide your ward · hold SPACE: catch"
	return "Arrow keys: slide your ward · hold ENTER: catch"

## A screen-space direction as a move along `seat`'s track, with the view
## turned by `rot` (keep.gd rot_for): the ward follows the key you press.
static func track_move(dir: Vector2, rot: float, seat: int) -> float:
	return clampf(dir.rotated(-rot).dot(KeepSim.chord(seat)) * 1.45, -1.0, 1.0)

## The catch button's name for hints.
func catch_label() -> String:
	if device == "":
		return "A" if Pad.using_pad else "SPACE"
	if pad() >= 0:
		return "A"
	return "SPACE" if device == "keys_a" else "ENTER"
