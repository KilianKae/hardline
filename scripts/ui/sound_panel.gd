class_name SoundPanel
extends ColorRect
## The start screen's SOUND panel: the volume sliders over a dimmed screen.
## Opened by the SOUND button, V or Start; Esc / B or DONE closes it.

signal closed

var _first: Control
var _inside: Control

func _init() -> void:
	color = Color(0.02, 0.025, 0.04, 0.82)
	z_index = 10  # over the cards' chips (z 2)
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# While open, focus never leaves the panel for the cards underneath.
	get_viewport().gui_focus_changed.connect(_on_focus_changed)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme.box(Color(0.05, 0.06, 0.09, 0.98), UiTheme.ACCENT_2, 14, 2, 22))
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.custom_minimum_size.x = 420
	v.add_theme_constant_override("separation", 14)
	panel.add_child(v)
	v.add_child(UiTheme.display("SOUND", 28, Color.WHITE))
	v.add_child(UiTheme.label("For every game. Also in each game's pause menu.", 14, UiTheme.MUTED))
	var sliders := SoundSliders.new()
	sliders.add_theme_constant_override("separation", 10)
	v.add_child(sliders)
	_first = sliders.rows["master"][0]
	v.add_child(UiTheme.button("DONE", close))

func _on_focus_changed(c: Control) -> void:
	if not visible:
		return
	if is_ancestor_of(c):
		_inside = c
	elif _inside != null:
		_inside.grab_focus.call_deferred()

func open() -> void:
	visible = true
	_first.grab_focus()

func close() -> void:
	visible = false
	closed.emit()
