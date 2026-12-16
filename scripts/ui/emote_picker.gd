class_name EmotePicker
extends Control
## The local player's emote key (action `emote`: T, gamepad D-pad down).
## A tap plays the selected emote at once; holding it shows the four
## bubbles above the player and steps through them, and letting go plays
## the highlighted one. Cooldown Emotes.COOLDOWN (the host checks it too).
## Sends EMOTE; nothing shows until the host's EMOTED comes back.

## Holding longer than this opens the picker; then it steps every STEP.
const HOLD := 0.28
const STEP := 0.5
const ICON := 44.0
const GAP := 10.0

var arena: Node
## The emote a tap plays (starts on GG); the last one played.
var selected := 2
var _held := false
var _held_time := 0.0
var _last_sent := -100.0
var _open := 0.0
var _steps := 0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func cooldown_left() -> float:
	return maxf(0.0, Emotes.COOLDOWN - (Net.now() - _last_sent))

## May the local player emote now? In a match only while alive; between
## matches always (it shows on the results screen).
func _allowed() -> bool:
	var me: Player = arena.get("local_player")
	if me == null:
		return false
	return me.alive or not bool(arena.call("match_running"))

func press(is_pad: bool) -> void:
	# During the vote the D-pad picks a map.
	if is_pad and int(arena.get("phase")) == MatchServer.Phase.VOTE:
		return
	_held = true
	_held_time = 0.0
	_steps = 0

func release() -> void:
	if not _held:
		return
	_held = false
	play(selected)

func play(emote: int) -> void:
	selected = clampi(emote, 1, Emotes.COUNT)
	if not _allowed():
		return
	if cooldown_left() > 0.0:
		Audio.flat("denied", -12.0)
		return
	_last_sent = Net.now()
	Net.send_to_host([Proto.EMOTE, selected])

func _unhandled_input(event: InputEvent) -> void:
	if event.is_echo() or not event.is_action("emote"):
		return
	if bool(arena.call("input_blocked")):
		return
	if event.is_pressed():
		press(event is InputEventJoypadButton)
	else:
		release()

func _process(delta: float) -> void:
	if _held:
		_held_time += delta
		if not Input.is_action_pressed("emote"):
			release()
		elif _held_time >= HOLD:
			var steps := int((_held_time - HOLD) / STEP)
			if steps != _steps:
				_steps = steps
				selected = selected % Emotes.COUNT + 1
				Audio.flat("ui_hover", -14.0)
	var want := 1.0 if _held and _held_time >= HOLD else 0.0
	_open = move_toward(_open, want, delta * 9.0)
	visible = _open > 0.0
	if visible:
		queue_redraw()

func _draw() -> void:
	var me: Player = arena.get("local_player")
	var center := size / 2.0
	if me != null and me.alive:
		center = me.get_global_transform_with_canvas().origin
	var total := Emotes.COUNT * ICON + (Emotes.COUNT - 1) * GAP
	var y := center.y - 120.0 - (1.0 - _open) * 12.0
	var x0 := center.x - total / 2.0
	var a := _open
	draw_rect(Rect2(x0 - 10, y - ICON / 2 - 10, total + 20, ICON + 32), Color(0.05, 0.06, 0.08, 0.72 * a))
	var cool := cooldown_left()
	for i in range(Emotes.COUNT):
		var n := i + 1
		var c := Vector2(x0 + i * (ICON + GAP) + ICON / 2.0, y)
		var on := n == selected
		var k := 1.18 if on else 0.9
		if on:
			draw_rect(Rect2(c - Vector2(ICON, ICON) * 0.62, Vector2(ICON, ICON) * 1.24), Color(UiTheme.ACCENT_2, 0.25 * a))
			draw_rect(Rect2(c - Vector2(ICON, ICON) * 0.62, Vector2(ICON, ICON) * 1.24), Color(UiTheme.ACCENT_2, a), false, 2.0)
		var tex := Emotes.texture(n)
		var s := Vector2(ICON, ICON) * k
		draw_texture_rect(tex, Rect2(c - s / 2.0, s), false, Color(1, 1, 1, a * (1.0 if on else 0.6) * (0.5 if cool > 0.0 else 1.0)))
	var font := get_theme_default_font()
	var text := Emotes.label(selected) if cool <= 0.0 else "%.1f" % cool
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	draw_string(font, Vector2(center.x - w / 2.0, y + ICON / 2.0 + 16.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14,
		Color(UiTheme.TEXT, a))
