class_name PitLocal
extends RefCounted
## One player at this machine and their board. Solo there is one, reading
## every keyboard and pad; a couch game has 2-4, each on its own device:
## the left keyboard half (WASD), the right half (arrows) or one gamepad.
##
## Two knobs, one per hand. On a gamepad the left stick's x turns the front
## knob (roll) and the right stick's y the side knob (pitch): the stick says
## how far the board should lean. On a keyboard a key turns its knob while
## held, slowly, so a tap is a small nudge and holding leans further; let go
## and the knob springs back to level. LEVEL (Space / Enter) levels at once.

## Knob travel per second while a key is held (full lean after ~1.4 s).
## Static vars, not consts, so tests/pitline_feel_test.gd can try others.
static var KNOB_SPEED := 0.7
## How fast a released knob springs back to level.
static var KNOB_RETURN := 2.6
const DEAD := 0.12
const KEYS_A := {"left": [KEY_A], "right": [KEY_D], "up": [KEY_W], "down": [KEY_S], "level": [KEY_SPACE]}
const KEYS_B := {"left": [KEY_LEFT], "right": [KEY_RIGHT], "up": [KEY_UP], "down": [KEY_DOWN],
	"level": [KEY_ENTER, KEY_KP_ENTER, KEY_KP_0]}

var slot := 0
## "" (solo: every device), "keys_a", "keys_b" or "pad:<device>".
var device := ""
var id := 0
var sim: PitSim
var view: PitBoardView
var camera: Camera3D
## Drives this board itself (--bot test runs).
var autopilot: PitBot
# Keyboard knob positions (-1..1).
var _knob := Vector2.ZERO
# HUD state.
var bigs: Array = []
var cp_flash := 0.0
var fall_flash := 0.0
## The last jolt on this board: when (HUD clock) and whose checkpoint did it.
var jolt_at := -10.0
var jolt_by := ""
## When this player last won something (HUD clock): the gold burst.
var cheer_at := -10.0
var finish_text := ""
var new_best := false
## Race place (1 = in front) as the HUD shows it, and the place it is
## turning into (held PLACE_HOLD before it counts, so two balls side by
## side don't flicker).
var place := 0
var place_next := 0
var place_since := 0.0
var place_said := -10.0

func _init(p_slot := 0, p_device := "") -> void:
	slot = p_slot
	device = p_device

func pad() -> int:
	return int(device.substr(4)) if device.begins_with("pad:") else -1

## The knob inputs for this frame.
func read(dt: float) -> Vector2:
	if autopilot != null:
		return autopilot.drive(dt)
	var stick := Vector2.ZERO
	var p := pad()
	if p >= 0:
		stick = _stick(p)
	elif device == "":
		for joy in Input.get_connected_joypads():
			var s := _stick(joy)
			if s.length() > stick.length():
				stick = s
	if device == "" or device.begins_with("keys"):
		_knob = key_knobs(_knob, Vector2(_axis("left", "right"), _axis("up", "down")), _down("level"), dt)
	if stick != Vector2.ZERO:
		_knob = stick
		return stick
	return _knob

## The keyboard knobs after `dt` with keys `dir` held (-1, 0, 1 per axis):
## a held key turns its knob, a released one springs back to level, LEVEL
## levels both fast. Static so the headless difficulty tests drive the same.
static func key_knobs(knob: Vector2, dir: Vector2, level: bool, dt: float) -> Vector2:
	for k in range(2):
		if level:
			knob[k] = move_toward(knob[k], 0.0, KNOB_RETURN * 3.0 * dt)
		elif dir[k] != 0.0:
			# Turning against the lean first unwinds it at spring speed.
			var rate := KNOB_RETURN if signf(knob[k]) == -dir[k] else KNOB_SPEED
			knob[k] = clampf(knob[k] + dir[k] * rate * dt, -1.0, 1.0)
		else:
			knob[k] = move_toward(knob[k], 0.0, KNOB_RETURN * dt)
	return knob

## Board was reset (new round, put back): the knobs go back to level.
func level_knobs() -> void:
	_knob = Vector2.ZERO

func _stick(joy: int) -> Vector2:
	var x := _shape(Input.get_joy_axis(joy, JOY_AXIS_LEFT_X))
	var y := _shape(Input.get_joy_axis(joy, JOY_AXIS_RIGHT_Y))
	if Input.is_joy_button_pressed(joy, JOY_BUTTON_DPAD_LEFT):
		x = -1.0
	elif Input.is_joy_button_pressed(joy, JOY_BUTTON_DPAD_RIGHT):
		x = 1.0
	if Input.is_joy_button_pressed(joy, JOY_BUTTON_DPAD_UP):
		y = -1.0
	elif Input.is_joy_button_pressed(joy, JOY_BUTTON_DPAD_DOWN):
		y = 1.0
	return Vector2(x, y)

## Dead zone, then a curve: small stick moves make small leans.
static func _shape(v: float) -> float:
	if absf(v) < DEAD:
		return 0.0
	var k := (absf(v) - DEAD) / (1.0 - DEAD)
	return signf(v) * pow(k, 1.8)

func _axis(neg: String, pos: String) -> float:
	return (1.0 if _down(pos) else 0.0) - (1.0 if _down(neg) else 0.0)

func _down(btn: String) -> bool:
	if device == "":
		return _keys_down(KEYS_A, btn) or _keys_down(KEYS_B, btn)
	return _keys_down(KEYS_A if device == "keys_a" else KEYS_B, btn)

static func _keys_down(keys: Dictionary, btn: String) -> bool:
	for k: int in keys.get(btn, []):
		if Input.is_physical_key_pressed(k):
			return true
	return false

static func device_name(dev: String) -> String:
	if dev.begins_with("pad:"):
		return "PAD %d" % (int(dev.substr(4)) + 1)
	return {"keys_a": "KEYBOARD  W A S D", "keys_b": "KEYBOARD  ARROWS", "": "ANY"}.get(dev, dev)

static func device_help(dev: String) -> String:
	if dev.begins_with("pad:"):
		return "LEFT STICK ↔ tilt left-right  ·  RIGHT STICK ↕ tilt toward-away"
	if dev == "keys_a":
		return "A D tilt left-right  ·  W S toward-away  ·  SPACE level"
	if dev == "keys_b":
		return "← → tilt left-right  ·  ↑ ↓ toward-away  ·  ENTER level"
	return "A D / ← → tilt left-right  ·  W S / ↑ ↓ toward-away  ·  SPACE level  ·  pad: left stick ↔, right stick ↕"

func big(text: String, col: Color, t: float, life := 1.6) -> void:
	bigs.append([text, col, t, life])
	# At most two at once: the newest pushes the oldest out.
	if bigs.size() > 2:
		bigs.pop_front()
