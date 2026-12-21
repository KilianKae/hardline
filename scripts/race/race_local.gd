class_name RaceLocal
extends RefCounted
## One player at this machine. Solo there is one, reading every keyboard and
## pad through the input map. In a couch race (split screen) there are 2-4,
## each on its own device: the left keyboard half (WASD), the right half
## (arrows) or one gamepad. Holds that player's camera, HUD state and race
## stats, so the HUD and race code treat every local player the same way.

const KEYS_A := {
	"gas": [KEY_W], "brake": [KEY_S], "left": [KEY_A], "right": [KEY_D],
	"drift": [KEY_SPACE, KEY_C], "item": [KEY_E, KEY_Q], "reset": [KEY_R], "horn": [KEY_H],
}
const KEYS_B := {
	"gas": [KEY_UP], "brake": [KEY_DOWN], "left": [KEY_LEFT], "right": [KEY_RIGHT],
	"drift": [KEY_SLASH, KEY_KP_0], "item": [KEY_PERIOD, KEY_ENTER, KEY_KP_ENTER], "reset": [KEY_COMMA, KEY_BACKSPACE],
	"horn": [KEY_SEMICOLON, KEY_APOSTROPHE],
}
const PAD_BUTTONS := {
	"gas": [JOY_BUTTON_A], "brake": [JOY_BUTTON_X], "drift": [JOY_BUTTON_RIGHT_SHOULDER, JOY_BUTTON_B],
	"item": [JOY_BUTTON_LEFT_SHOULDER], "reset": [JOY_BUTTON_Y], "horn": [JOY_BUTTON_LEFT_STICK],
	"left": [JOY_BUTTON_DPAD_LEFT], "right": [JOY_BUTTON_DPAD_RIGHT],
}
const EDGE := ["item", "reset", "horn"]
## Right Shift also drifts on the arrow keys; polling cannot tell the two
## Shift keys apart, so the race scene feeds this from key events.
static var right_shift := false

var slot := 0
## "" (solo: every device), "keys_a", "keys_b" or "pad:<device>".
var device := ""
var id := 0
var car: RaceCar
var camera: RaceCamera
var spectate_id := -1
# Race stats (this player's own view of the race).
var laps: Array = []
var best := 0.0
var finish := 0.0
var place := 0
var laps_seen := 0
var lap_clock := 0.0
var wrong_way := 0.0
var wrong_shown := false
var final_lap_shown := false
# HUD state: callouts [text, color, born, life], item roulette, splits.
var bigs: Array = []
var roll_until := 0.0
var roll_tick := 0.0
var item_flash := 0.0
var split := 0.0
var split_until := 0.0
var last_lap := 0.0
var finished_text := ""
var medal_got := -1
var rocket_beep := 0.0
## Countdown grid start-boost state: 0 idle, 1 primed in window, -1 pressed too early.
var start_boost := 0
var _held := {}

func _init(p_slot := 0, p_device := "") -> void:
	slot = p_slot
	device = p_device

func reset_race() -> void:
	laps.clear()
	best = 0.0
	finish = 0.0
	laps_seen = 0
	lap_clock = 0.0
	final_lap_shown = false
	split_until = 0.0
	last_lap = 0.0
	finished_text = ""
	medal_got = -1
	start_boost = 0

func pad() -> int:
	return int(device.substr(4)) if device.begins_with("pad:") else -1

## Every device's input, or this player's own.
func read(inp: CarPhysics.CarInput) -> void:
	if device == "":
		inp.throttle = Input.get_action_strength("race_gas")
		inp.brake = Input.get_action_strength("race_brake")
		inp.steer = Input.get_action_strength("race_right") - Input.get_action_strength("race_left")
		inp.analog = Pad.using_pad
		inp.drift = Input.is_action_pressed("race_drift")
		return
	var p := pad()
	if p >= 0:
		var rt := Input.get_joy_axis(p, JOY_AXIS_TRIGGER_RIGHT)
		var lt := Input.get_joy_axis(p, JOY_AXIS_TRIGGER_LEFT)
		inp.throttle = maxf(rt if rt > 0.08 else 0.0, 1.0 if _down("gas") else 0.0)
		inp.brake = maxf(lt if lt > 0.08 else 0.0, 1.0 if _down("brake") else 0.0)
		var x := Input.get_joy_axis(p, JOY_AXIS_LEFT_X)
		x = 0.0 if absf(x) < 0.15 else (x - signf(x) * 0.15) / 0.85
		if _down("left"):
			x = -1.0
		elif _down("right"):
			x = 1.0
		inp.steer = clampf(x, -1.0, 1.0)
		inp.analog = true
		inp.drift = _down("drift")
		return
	inp.throttle = 1.0 if _down("gas") else 0.0
	inp.brake = 1.0 if _down("brake") else 0.0
	inp.steer = (1.0 if _down("right") else 0.0) - (1.0 if _down("left") else 0.0)
	inp.analog = false
	inp.drift = _down("drift")

## Edge-triggered buttons (item, reset, horn): true once per press. Call
## once per physics frame per button.
func pressed(btn: String) -> bool:
	var now := _down(btn)
	var was := bool(_held.get(btn, false))
	_held[btn] = now
	return now and not was

func _down(btn: String) -> bool:
	var p := pad()
	if p >= 0:
		for b: int in PAD_BUTTONS.get(btn, []):
			if Input.is_joy_button_pressed(p, b):
				return true
		return false
	var keys: Dictionary = KEYS_A if device == "keys_a" else KEYS_B
	for k: int in keys.get(btn, []):
		if Input.is_physical_key_pressed(k):
			return true
	return device == "keys_b" and btn == "drift" and right_shift

## The key or button shown on the HUD for an action.
func label(btn: String) -> String:
	if device == "":
		match btn:
			"item": return "LB" if Pad.using_pad else "E"
			"reset": return "Y" if Pad.using_pad else "R"
		return ""
	if pad() >= 0:
		return {"item": "LB", "reset": "Y", "drift": "RB", "horn": "L3"}.get(btn, "")
	if device == "keys_a":
		return {"item": "E", "reset": "R", "drift": "SPACE", "horn": "H"}.get(btn, "")
	return {"item": ".", "reset": ",", "drift": "/", "horn": ";"}.get(btn, "")

static func device_name(dev: String) -> String:
	if dev.begins_with("pad:"):
		return "PAD %d" % (int(dev.substr(4)) + 1)
	return {"keys_a": "KEYBOARD  W A S D", "keys_b": "KEYBOARD  ARROWS", "": "ANY"}.get(dev, dev)

## Two lines: driving, then the buttons (HUD joins them with " · ").
static func device_help(dev: String) -> String:
	if dev.begins_with("pad:"):
		return "RT gas · LT brake · stick steer\nRB drift · LB item · Y reset"
	if dev == "keys_a":
		return "W S gas/brake · A D steer\nSPACE drift · E item · R reset"
	return "↑ ↓ gas/brake · ← → steer\n/ drift · . item · , reset"

## `small`: a sub-line under the callout above it, at half the size.
func big(text: String, col: Color, t: float, life := 1.6, small := false) -> void:
	bigs.append([text, col, t, life, small])
	if bigs.size() > 3:
		bigs.pop_front()
