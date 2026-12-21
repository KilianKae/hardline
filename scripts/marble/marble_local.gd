class_name MarbleLocal
extends RefCounted
## One player at this machine: their device, marble id, camera and HUD
## state. Solo there is one, reading every keyboard key and pad; on a couch
## race (split screen) each player has a device of their own, named as
## Skidline's RaceLocal names them ("keys_a" WASD, "keys_b" arrows,
## "pad:<n>"), with the same key sets.

const DEADZONE := 0.18

var slot := 0
var device := ""
var id := 0
var camera: MarbleCamera
var spectate_id := -1
# This player's own view of the course.
var cp := 0
var place := 0
var finish := 0.0
var finish_place := 0
var best_new := false
var bigs: Array = []
## Teetering at an edge and saved (the "CLOSE ONE!" callout).
var close := MarbleCloseCall.new()
var _held := {}

func _init(p_slot := 0, p_device := "") -> void:
	slot = p_slot
	device = p_device

func reset_course() -> void:
	close = MarbleCloseCall.new()
	cp = 0
	finish = 0.0
	finish_place = 0
	best_new = false

func pad() -> int:
	return int(device.substr(4)) if device.begins_with("pad:") else -1

## The stick: x right, y up the screen, length <= 1.
func stick() -> Vector2:
	var v := Vector2.ZERO
	if device == "" or device.begins_with("keys"):
		var keys: Dictionary = RaceLocal.KEYS_A if device != "keys_b" else RaceLocal.KEYS_B
		var sets: Array = [RaceLocal.KEYS_A, RaceLocal.KEYS_B] if device == "" else [keys]
		for ks: Dictionary in sets:
			if _keys_down(ks.right):
				v.x += 1.0
			if _keys_down(ks.left):
				v.x -= 1.0
			if _keys_down(ks.gas):
				v.y += 1.0
			if _keys_down(ks.brake):
				v.y -= 1.0
		v = v.clamp(Vector2(-1, -1), Vector2(1, 1))
	var pads: Array = Input.get_connected_joypads() if device == "" else ([pad()] if pad() >= 0 else [])
	for p: int in pads:
		var a := Vector2(Input.get_joy_axis(p, JOY_AXIS_LEFT_X), -Input.get_joy_axis(p, JOY_AXIS_LEFT_Y))
		if a.length() > DEADZONE:
			v += a.normalized() * ((a.length() - DEADZONE) / (1.0 - DEADZONE))
		if Input.is_joy_button_pressed(p, JOY_BUTTON_DPAD_RIGHT): v.x += 1.0
		if Input.is_joy_button_pressed(p, JOY_BUTTON_DPAD_LEFT): v.x -= 1.0
		if Input.is_joy_button_pressed(p, JOY_BUTTON_DPAD_UP): v.y += 1.0
		if Input.is_joy_button_pressed(p, JOY_BUTTON_DPAD_DOWN): v.y -= 1.0
	return v.limit_length(1.0)

## Give up and respawn (R / comma / pad Y): held.
func reset_held() -> bool:
	var p := pad()
	if p >= 0:
		return Input.is_joy_button_pressed(p, JOY_BUTTON_Y)
	if device == "":
		for jp: int in Input.get_connected_joypads():
			if Input.is_joy_button_pressed(jp, JOY_BUTTON_Y):
				return true
		return _keys_down(RaceLocal.KEYS_A.reset) or _keys_down(RaceLocal.KEYS_B.reset)
	return _keys_down((RaceLocal.KEYS_A if device == "keys_a" else RaceLocal.KEYS_B).reset)

## Short-cooldown hop (Space / Right Shift / pad A): held.
func hop_held() -> bool:
	var p := pad()
	if p >= 0:
		return Input.is_joy_button_pressed(p, JOY_BUTTON_A)
	if device == "":
		for jp: int in Input.get_connected_joypads():
			if Input.is_joy_button_pressed(jp, JOY_BUTTON_A):
				return true
		return Input.is_physical_key_pressed(KEY_SPACE)
	if device == "keys_a":
		return Input.is_physical_key_pressed(KEY_SPACE)
	return Input.is_physical_key_pressed(KEY_SLASH) or Input.is_physical_key_pressed(KEY_ENTER)

func pressed(btn: String, now: bool) -> bool:
	var was := bool(_held.get(btn, false))
	_held[btn] = now
	return now and not was

static func _keys_down(keys: Array) -> bool:
	for k: int in keys:
		if Input.is_physical_key_pressed(k):
			return true
	return false

static func device_help(dev: String) -> String:
	if dev.begins_with("pad:"):
		return "stick or d-pad roll · A hop · Y respawn"
	if dev == "keys_a":
		return "W A S D roll · SPACE hop · R respawn"
	if dev == "keys_b":
		return "arrows roll · / hop · , respawn"
	return "WASD / arrows / stick roll · SPACE / A hop · R respawn"

func big(text: String, col: Color, t: float, life := 1.6, scale := 1.0) -> void:
	bigs.append([text, col, t, life, scale])
	# At most two at once: the newest replaces the oldest.
	if bigs.size() > 2:
		bigs.pop_front()
