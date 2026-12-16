class_name UiTheme
extends RefCounted
## The game's look for Controls, built in code (dark slate panels, warm
## accent), shared by the main menu and the HUD.

const ACCENT := Color("#ff5a4a")
const ACCENT_2 := Color("#ffc93a")
const TEXT := Color("#e9ecf2")
const MUTED := Color("#8e97a8")
const PANEL := Color(0.08, 0.09, 0.12, 0.88)
const PANEL_EDGE := Color("#2d3442")

static var _theme: Theme

static func box(bg: Color, edge: Color = Color.TRANSPARENT, radius := 8, border := 0, pad := 10) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = edge
	s.set_border_width_all(border)
	s.set_corner_radius_all(radius)
	s.content_margin_left = pad + 4
	s.content_margin_right = pad + 4
	s.content_margin_top = pad
	s.content_margin_bottom = pad
	s.anti_aliasing = true
	return s

static func get_theme() -> Theme:
	if _theme != null:
		return _theme
	var t := Theme.new()
	t.default_font_size = 18
	t.set_color("font_color", "Label", TEXT)
	t.set_stylebox("panel", "Panel", box(PANEL, PANEL_EDGE, 12, 1))
	t.set_stylebox("panel", "PanelContainer", box(PANEL, PANEL_EDGE, 12, 1, 18))
	# Buttons.
	t.set_stylebox("normal", "Button", box(Color("#1c212b"), Color("#353d4d"), 8, 1, 9))
	t.set_stylebox("hover", "Button", box(Color("#262d3a"), ACCENT, 8, 2, 9))
	t.set_stylebox("pressed", "Button", box(ACCENT.darkened(0.35), ACCENT, 8, 2, 9))
	t.set_stylebox("disabled", "Button", box(Color("#15181e"), Color("#22262e"), 8, 1, 9))
	t.set_stylebox("focus", "Button", box(Color.TRANSPARENT, ACCENT_2, 8, 2, 9))
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", Color("#545b68"))
	t.set_font_size("font_size", "Button", 18)
	# Toggle look for tab buttons (pressed state).
	t.set_stylebox("hover_pressed", "Button", box(ACCENT.darkened(0.25), ACCENT, 8, 2, 9))
	# Text fields.
	t.set_stylebox("normal", "LineEdit", box(Color("#11141a"), Color("#353d4d"), 8, 1, 8))
	t.set_stylebox("focus", "LineEdit", box(Color("#11141a"), ACCENT_2, 8, 2, 8))
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("caret_color", "LineEdit", ACCENT_2)
	t.set_color("selection_color", "LineEdit", ACCENT.darkened(0.3))
	# Sliders.
	var track := box(Color("#11141a"), Color("#353d4d"), 4, 1, 0)
	track.content_margin_top = 3
	track.content_margin_bottom = 3
	t.set_stylebox("slider", "HSlider", track)
	var fill := box(ACCENT, Color.TRANSPARENT, 4, 0, 0)
	fill.content_margin_top = 3
	fill.content_margin_bottom = 3
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill)
	t.set_stylebox("normal", "OptionButton", box(Color("#1c212b"), Color("#353d4d"), 8, 1, 9))
	t.set_stylebox("hover", "OptionButton", box(Color("#262d3a"), ACCENT, 8, 2, 9))
	t.set_stylebox("pressed", "OptionButton", box(Color("#262d3a"), ACCENT, 8, 2, 9))
	t.set_stylebox("focus", "OptionButton", box(Color.TRANSPARENT, ACCENT_2, 8, 2, 9))
	t.set_stylebox("panel", "PopupMenu", box(Color("#151920"), PANEL_EDGE, 8, 1, 6))
	t.set_stylebox("hover", "PopupMenu", box(ACCENT.darkened(0.3), Color.TRANSPARENT, 6, 0, 4))
	t.set_stylebox("panel", "ScrollContainer", StyleBoxEmpty.new())
	_theme = t
	return t

static func label(text: String, size := 18, color := TEXT, outline := 0) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if outline > 0:
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
		l.add_theme_constant_override("outline_size", outline)
	return l

static func button(text: String, callback: Callable, min_width := 0.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_width, 44)
	b.pressed.connect(func() -> void:
		Audio.flat("ui_click", -6.0)
		callback.call())
	b.mouse_entered.connect(func() -> void: Audio.flat("ui_hover", -18.0))
	return b
