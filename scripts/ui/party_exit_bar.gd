class_name PartyExitBar
extends CanvasLayer
## The way back to the party view on a game's results / rematch screen.
## One line in the game (scene or HUD `_ready`):
##
##     PartyExitBar.attach(self, func() -> bool: return phase == Phase.RESULTS)
##
## The callable says when the results / podium / vote screen is up. Outside a
## party the bar never shows. In a party it shows at the bottom of the screen
## while the callable is true: the party host gets a BACK TO THE PARTY button
## (also Backspace, or the pad's View / Select button) that takes everyone to
## the party view; a member sees who picks what's next. The game's own
## REMATCH / NEXT / countdown stay as they are.

const LAYER := 90

var _showing: Callable
var _panel: PanelContainer
var _button: Button
var _note: Label

## Adds the bar under `parent` (any node in the game scene).
static func attach(parent: Node, showing: Callable) -> PartyExitBar:
	var bar := PartyExitBar.new()
	bar._showing = showing
	parent.add_child(bar)
	return bar

func _ready() -> void:
	layer = LAYER
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", UiTheme.box(Color(0.03, 0.035, 0.05, 0.88), Color(1, 1, 1, 0.18), 10, 1, 10))
	_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_panel.offset_bottom = -18
	root.add_child(_panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	_panel.add_child(row)
	_button = UiTheme.button("◂  " + Party.BACK_LABEL, _back, 300)
	_button.focus_mode = Control.FOCUS_CLICK  # Enter stays the game's (rematch)
	row.add_child(_button)
	_note = UiTheme.label("", 15, UiTheme.MUTED)
	_note.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_note)
	visible = false

func _process(_delta: float) -> void:
	var on := Party.active() and _showing.is_valid() and bool(_showing.call())
	if on != visible:
		visible = on
	if not on:
		return
	var host := Party.can_end_game()
	_button.visible = host
	_note.text = "Backspace / View" if host else "%s  ·  Esc: leave the party" % Party.wait_note()

func _input(event: InputEvent) -> void:
	if not visible or not Party.can_end_game():
		return
	var key: bool = event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).keycode == KEY_BACKSPACE
	var pad: bool = event is InputEventJoypadButton and event.pressed and (event as InputEventJoypadButton).button_index == JOY_BUTTON_BACK
	if key or pad:
		get_viewport().set_input_as_handled()
		_back()

func _back() -> void:
	Party.end_game()
