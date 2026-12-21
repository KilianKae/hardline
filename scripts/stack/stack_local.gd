class_name StackLocal
extends RefCounted
## One player at this machine and their tower. Solo there is one, reading
## every keyboard and pad; a couch game has 2-4, each on its own device:
## the left keyboard half, the right half, or one gamepad each.
##
## Left / right step the piece half a cell (held, it repeats after a short
## delay), TURN gives it a quarter turn clockwise (TURN BACK the other way),
## DROP holds a fast fall, HEX sends a ready curse at the leading rival.

const REPEAT_DELAY := 0.2
const REPEAT := 0.09
const DEAD := 0.5
const KEYS_A := {"left": [KEY_A], "right": [KEY_D], "turn": [KEY_W], "back": [KEY_Q], "drop": [KEY_S],
	"hex": [KEY_E], "micro": [KEY_SHIFT]}
const KEYS_B := {"left": [KEY_LEFT], "right": [KEY_RIGHT], "turn": [KEY_UP], "back": [KEY_PERIOD, KEY_KP_0],
	"drop": [KEY_DOWN], "hex": [KEY_ENTER, KEY_KP_ENTER, KEY_SLASH], "micro": [KEY_SHIFT]}

var slot := 0
## "" (solo: every device), "keys_a", "keys_b" or "pad:<device>".
var device := ""
var id := 0
var tower: StackTower
## Drives this tower itself (--bot runs).
var autopilot: StackBot
var _held := 0
var _repeat_in := 0.0
var _prev := {}
# HUD state.
var bigs: Array = []  # [text, colour, born, life, sub, tag]
const MAX_CALLOUTS := 2
## The callout column beside the tower: which side (-1 left, 1 right, 0 not
## chosen yet) and the tower's smoothed screen span it keeps clear of.
var col_side := 0
var col_lo := INF
var col_hi := -INF
var col_t := 0.0
## Key hint: shown until this player has moved twice and turned once, and
## never after the first round has started.
var moves := 0
var turns := 0
var hint_done := false
## The last hex that hit this tower (for "why did it fall") and which hexes
## this player has been told about, got and sent (explained once each).
var hex_kind := -1
var hex_t := -100.0
var hex_blamed := true
var told_got := false
var told_kinds := {}
var hex_flash := 0.0

func _init(p_slot := 0, p_device := "") -> void:
	slot = p_slot
	device = p_device

func pad() -> int:
	return int(device.substr(4)) if device.begins_with("pad:") else -1

## Sets the tower's inputs for this tick; returns true when HEX was pressed.
func read(dt: float) -> bool:
	var dir := int(_down("right")) - int(_down("left"))
	tower.in_move = 0
	if dir != 0:
		if dir != _held:
			_held = dir
			_repeat_in = REPEAT_DELAY
			tower.in_move = dir
		else:
			_repeat_in -= dt
			if _repeat_in <= 0.0:
				_repeat_in += REPEAT
				tower.in_move = dir
	else:
		_held = 0
	tower.in_turn = 0
	if _edge("turn"):
		tower.in_turn = 1
	elif _edge("back"):
		tower.in_turn = -1
	tower.in_drop = _down("drop")
	tower.in_micro = _down("micro")
	return _edge("hex")

func _edge(btn: String) -> bool:
	var now := _down(btn)
	var was := bool(_prev.get(btn, false))
	_prev[btn] = now
	return now and not was

func _down(btn: String) -> bool:
	var p := pad()
	if p >= 0:
		return _pad_down(p, btn)
	if device == "":
		if _keys_down(KEYS_A, btn) or _keys_down(KEYS_B, btn):
			return true
		for joy in Input.get_connected_joypads():
			if _pad_down(joy, btn):
				return true
		return false
	return _keys_down(KEYS_A if device == "keys_a" else KEYS_B, btn)

static func _keys_down(keys: Dictionary, btn: String) -> bool:
	for k: int in keys.get(btn, []):
		if Input.is_physical_key_pressed(k):
			return true
	return false

static func _pad_down(joy: int, btn: String) -> bool:
	var x := Input.get_joy_axis(joy, JOY_AXIS_LEFT_X)
	var y := Input.get_joy_axis(joy, JOY_AXIS_LEFT_Y)
	match btn:
		"left": return x < -DEAD or Input.is_joy_button_pressed(joy, JOY_BUTTON_DPAD_LEFT)
		"right": return x > DEAD or Input.is_joy_button_pressed(joy, JOY_BUTTON_DPAD_RIGHT)
		"drop": return y > DEAD or Input.is_joy_button_pressed(joy, JOY_BUTTON_DPAD_DOWN)
		"turn": return Input.is_joy_button_pressed(joy, JOY_BUTTON_A) or Input.is_joy_button_pressed(joy, JOY_BUTTON_DPAD_UP)
		"back": return Input.is_joy_button_pressed(joy, JOY_BUTTON_X) or Input.is_joy_button_pressed(joy, JOY_BUTTON_B)
		"hex": return Input.is_joy_button_pressed(joy, JOY_BUTTON_Y) or Input.is_joy_button_pressed(joy, JOY_BUTTON_RIGHT_SHOULDER) \
			or Input.get_joy_axis(joy, JOY_AXIS_TRIGGER_RIGHT) > 0.5
		"micro": return Input.is_joy_button_pressed(joy, JOY_BUTTON_LEFT_SHOULDER) or Input.get_joy_axis(joy, JOY_AXIS_TRIGGER_LEFT) > 0.5
	return false

static func device_name(dev: String) -> String:
	if dev.begins_with("pad:"):
		return "PAD %d" % (int(dev.substr(4)) + 1)
	return {"keys_a": "KEYBOARD  W A S D", "keys_b": "KEYBOARD  ARROWS", "": "ANY"}.get(dev, dev)

## The key (or button) that sends a hex on this device.
static func hex_key(dev: String) -> String:
	if dev == "keys_a":
		return "E"
	if dev == "keys_b":
		return "ENTER"
	if dev.begins_with("pad"):
		return "Y"
	return "E / ENTER / Y"

static func device_help(dev: String) -> String:
	if dev.begins_with("pad:"):
		return "STICK/D-PAD move · L1 fine · A turn · X back · ↓ drop · Y hex"
	if dev == "keys_a":
		return "A D move · SHIFT fine · W turn · Q back · S drop · E hex"
	if dev == "keys_b":
		return "← → move · SHIFT fine · ↑ turn · . back · ↓ drop · ENTER hex"
	return "A D / ← → move · SHIFT fine · W / ↑ turn · Q / . back · S / ↓ drop · E / ENTER hex"

## A callout: `text` on a plate, with `sub` (what it means, smaller) under
## it on the same plate. At most MAX_CALLOUTS show: the newest replaces the
## oldest, and a callout with a `tag` replaces one with the same tag.
func big(text: String, col: Color, t: float, life := 1.6, sub := "", tag := "") -> void:
	if tag != "":
		drop_big(tag)
	bigs.append([text, col, t, life, sub, tag])
	while bigs.size() > MAX_CALLOUTS:
		bigs.pop_front()

## Takes down the callout with this tag (HEX READY once the hex is sent).
func drop_big(tag: String) -> void:
	for i in range(bigs.size() - 1, -1, -1):
		if str(bigs[i][5]) == tag:
			bigs.remove_at(i)
