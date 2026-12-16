class_name UiTheme
extends RefCounted
## The game's look for Controls, built in code (dark slate panels, warm
## accent), shared by the main menu and the HUD: colours, the two type
## styles (bold, and the heavy slanted display face of the logo, titles,
## callouts and big numbers), panels, buttons, sliders and keycaps.

const ACCENT := Color("#ff5a4a")
const ACCENT_2 := Color("#ffc93a")
const TEXT := Color("#e9ecf2")
const MUTED := Color("#8e97a8")
## Secondary info text (row notes, hints under fields).
const DIM := Color("#7d8696")
const PANEL := Color(0.08, 0.09, 0.12, 0.88)
const PANEL_EDGE := Color("#2d3442")
## HUD panels over the arena (a little lighter on the eye than menu panels).
const HUD_PANEL := Color(0.05, 0.06, 0.085, 0.74)
const HUD_EDGE := Color(1, 1, 1, 0.09)
## Vitals.
const HP_GOOD := Color("#5ee06a")
const HP_WARN := Color("#ffc93a")
const HP_LOW := Color("#ff5a4a")
const ARMOR := Color("#4aa8ff")
const DASH := Color("#3ae0d8")
## The menu background (also the boot splash).
const BG := Color("#0c0f15")

static var _theme: Theme
static var _bold: FontVariation
static var _display: FontVariation
static var _icon_mat: ShaderMaterial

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

## Bold text (buttons, names, numbers).
static func bold_font() -> Font:
	if _bold == null:
		_bold = FontVariation.new()
		_bold.base_font = ThemeDB.fallback_font
		_bold.variation_embolden = 0.7
	return _bold

## The heavy slanted display face: titles, callouts, the clock, big numbers.
static func display_font() -> Font:
	if _display == null:
		_display = FontVariation.new()
		_display.base_font = ThemeDB.fallback_font
		_display.variation_embolden = 1.25
		_display.spacing_glyph = 2
		# Transform2D(1, slant, 0, 1, 0, 0): the docs' italic slant.
		_display.variation_transform = Transform2D(Vector2(1, 0.16), Vector2(0, 1), Vector2.ZERO)
	return _display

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
	t.set_color("font_focus_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", Color("#545b68"))
	t.set_font_size("font_size", "Button", 18)
	t.set_font("font", "Button", bold_font())
	# Toggle look for tab buttons (pressed state).
	t.set_stylebox("hover_pressed", "Button", box(ACCENT.darkened(0.25), ACCENT, 8, 2, 9))
	# Text fields.
	t.set_stylebox("normal", "LineEdit", box(Color("#11141a"), Color("#353d4d"), 8, 1, 8))
	t.set_stylebox("hover", "LineEdit", box(Color("#11141a"), Color("#4a5468"), 8, 1, 8))
	t.set_stylebox("focus", "LineEdit", box(Color("#11141a"), ACCENT_2, 8, 2, 8))
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("font_placeholder_color", "LineEdit", Color("#5b6372"))
	t.set_color("caret_color", "LineEdit", ACCENT_2)
	t.set_color("selection_color", "LineEdit", ACCENT.darkened(0.3))
	# Sliders: a dark track, an accent fill, a white knob (yellow when focused).
	var track := box(Color("#0b0d12"), Color("#353d4d"), 4, 1, 0)
	track.content_margin_top = 4
	track.content_margin_bottom = 4
	t.set_stylebox("slider", "HSlider", track)
	var fill := box(ACCENT, Color.TRANSPARENT, 4, 0, 0)
	fill.content_margin_top = 4
	fill.content_margin_bottom = 4
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill)
	t.set_icon("grabber", "HSlider", dot_texture(9, Color.WHITE, ACCENT))
	t.set_icon("grabber_highlight", "HSlider", dot_texture(10, Color.WHITE, ACCENT_2))
	t.set_stylebox("focus", "HSlider", box(Color.TRANSPARENT, ACCENT_2, 6, 2, 2))
	t.set_stylebox("normal", "OptionButton", box(Color("#1c212b"), Color("#353d4d"), 8, 1, 9))
	t.set_stylebox("hover", "OptionButton", box(Color("#262d3a"), ACCENT, 8, 2, 9))
	t.set_stylebox("pressed", "OptionButton", box(Color("#262d3a"), ACCENT, 8, 2, 9))
	t.set_stylebox("focus", "OptionButton", box(Color.TRANSPARENT, ACCENT_2, 8, 2, 9))
	t.set_stylebox("panel", "PopupMenu", box(Color("#151920"), PANEL_EDGE, 8, 1, 6))
	t.set_stylebox("hover", "PopupMenu", box(ACCENT.darkened(0.3), Color.TRANSPARENT, 6, 0, 4))
	t.set_stylebox("panel", "ScrollContainer", StyleBoxEmpty.new())
	t.set_stylebox("scroll", "VScrollBar", box(Color(1, 1, 1, 0.03), Color.TRANSPARENT, 4, 0, 2))
	t.set_stylebox("grabber", "VScrollBar", box(Color(1, 1, 1, 0.18), Color.TRANSPARENT, 4, 0, 2))
	t.set_stylebox("grabber_highlight", "VScrollBar", box(Color(1, 1, 1, 0.3), Color.TRANSPARENT, 4, 0, 2))
	t.set_stylebox("grabber_pressed", "VScrollBar", box(ACCENT, Color.TRANSPARENT, 4, 0, 2))
	# Tooltips.
	t.set_stylebox("panel", "TooltipPanel", box(Color("#151920"), PANEL_EDGE, 6, 1, 4))
	t.set_color("font_color", "TooltipLabel", TEXT)
	_theme = t
	return t

## A round knob: white fill with a coloured rim.
static func dot_texture(radius: int, fill: Color, ring: Color) -> ImageTexture:
	var d := radius * 2 + 2
	var img := Image.create(d, d, false, Image.FORMAT_RGBA8)
	var c := Vector2(d, d) / 2.0
	for y in range(d):
		for x in range(d):
			var dist := Vector2(x + 0.5, y + 0.5).distance_to(c)
			var a := clampf(radius - dist + 0.5, 0.0, 1.0)
			var col := ring if dist > radius - 3.0 else fill
			img.set_pixel(x, y, Color(col, a))
	return ImageTexture.create_from_image(img)

static func label(text: String, size := 18, color := TEXT, outline := 0) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if outline > 0:
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
		l.add_theme_constant_override("outline_size", outline)
	return l

## A label in the bold face.
static func bold(text: String, size := 18, color := TEXT, outline := 0) -> Label:
	var l := label(text, size, color, outline)
	l.add_theme_font_override("font", bold_font())
	return l

## A label in the heavy slanted display face.
static func display(text: String, size := 28, color := TEXT, outline := 0) -> Label:
	var l := label(text, size, color, outline)
	l.add_theme_font_override("font", display_font())
	return l

## Small caps-style section heading in the second accent.
static func section(text: String, size := 13) -> Label:
	return bold(text, size, ACCENT_2)

## A key or button name in a small rounded cap ("WASD", "RT").
static func keycap(text: String, size := 13, color := TEXT) -> PanelContainer:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var s := box(Color(1, 1, 1, 0.08), Color(1, 1, 1, 0.24), 5, 1, 2)
	s.border_width_bottom = 2
	p.add_theme_stylebox_override("panel", s)
	var l := bold(text, size, color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p.add_child(l)
	return p

static func button(text: String, callback: Callable, min_width := 0.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_width, 44)
	b.pressed.connect(func() -> void:
		Audio.flat("ui_click", -6.0)
		callback.call())
	b.mouse_entered.connect(func() -> void: Audio.flat("ui_hover", -18.0))
	return b

## Material that turns the dark pickup sprites into light HUD silhouettes
## (assets/shaders/hud_icon.gdshader); the draw colour tints them.
static func icon_material() -> ShaderMaterial:
	if _icon_mat == null:
		_icon_mat = ShaderMaterial.new()
		_icon_mat.shader = load("res://assets/shaders/hud_icon.gdshader")
	return _icon_mat

## A weapon's HUD icon (its pickup sprite, no hands).
static func weapon_icon(id: int) -> Texture2D:
	if Weapons.valid_id(id):
		return Fx.tex(str(Weapons.def(id).item))
	match id:
		Weapons.GRENADE: return Fx.tex("grenade")
		Weapons.BARREL: return Fx.tex("barrel")
	return null
