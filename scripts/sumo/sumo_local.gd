class_name SumoLocal
extends MarbleLocal
## One player at this machine (Dropline's MarbleLocal: device, stick, the
## couch key sets) plus Edgeline's dash button and this player's view of
## the round. Solo reads every key and pad; on a couch match each player
## has a device of their own ("keys_a" WASD + Space, "keys_b" arrows +
## right Shift / Enter, "pad:<n>" stick + A).

const DASH_A := [KEY_SPACE, KEY_SHIFT, KEY_J]
const DASH_B := [KEY_SHIFT, KEY_ENTER, KEY_KP_ENTER, KEY_SLASH, KEY_KP_0]
const DASH_PAD := [JOY_BUTTON_A, JOY_BUTTON_B, JOY_BUTTON_RIGHT_SHOULDER]

## Out this round (the host said so). `place` (MarbleLocal's) is where we went out.
var out := false

func dash_held() -> bool:
	var p := pad()
	if p >= 0:
		return _pad_down(p)
	if device == "":
		for jp: int in Input.get_connected_joypads():
			if _pad_down(jp):
				return true
		return _keys_down(DASH_A) or _keys_down(DASH_B)
	if device == "keys_a":
		return _keys_down([KEY_SPACE, KEY_C, KEY_J]) or _lshift
	return _keys_down([KEY_ENTER, KEY_KP_ENTER, KEY_SLASH, KEY_KP_0, KEY_PERIOD]) or _rshift

static func _pad_down(p: int) -> bool:
	for b: int in DASH_PAD:
		if Input.is_joy_button_pressed(p, b):
			return true
	return false

static var _lshift := false
static var _rshift := false

## The two Shift keys share a keycode; their events say which is which
## (sumo.gd passes every key event here).
static func note_key(e: InputEventKey) -> void:
	if e.physical_keycode != KEY_SHIFT:
		return
	if e.location == KEY_LOCATION_RIGHT:
		_rshift = e.pressed
	else:
		_lshift = e.pressed

static func device_help(dev: String) -> String:
	if dev.begins_with("pad:"):
		return "stick roll · A dash"
	if dev == "keys_a":
		return "W A S D roll · SPACE dash"
	if dev == "keys_b":
		return "arrows roll · ENTER / right SHIFT dash"
	return "WASD / arrows / stick roll · SPACE / pad A dash"
