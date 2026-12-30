class_name FrontPlate
extends StyleBox
## The forged leather plates, metal rims and medals of Frontline's screens around the
## table. Use the static calls to draw one by hand, or an instance as a button's style.
## The pieces are painted once by tools/gen_frontline_plates.gd.

enum Rim { NONE, IRON, GOLD, STUDS }

const PAD := 12.0        # the empty edge around each piece, for shadow and glow
const CORNER := 14.0
const SCALE := 2.0       # texture pixels per drawing unit

const LEATHER := Color("#54331c")
const LEATHER_HOT := Color("#85552c")
const LEATHER_DEEP := Color("#321d10")
const BURNISHED := Color("#a5581a")
const DARK := Color("#2a1f20")
const BRONZE := Color("#b98a4e")

static var _tex := {}

var tint := LEATHER
var rim := Rim.IRON
var rim_col := BRONZE
var halo := Color.TRANSPARENT
var bare := false          # only rim and halo, over another plate

static func style(p_tint: Color, p_rim: Rim, p_rim_col := BRONZE, p_halo := Color.TRANSPARENT, pad_x := 16.0, pad_y := 8.0) -> FrontPlate:
	var s := FrontPlate.new()
	s.tint = p_tint
	s.rim = p_rim
	s.rim_col = p_rim_col
	s.halo = p_halo
	s.content_margin_left = pad_x
	s.content_margin_right = pad_x
	s.content_margin_top = pad_y
	s.content_margin_bottom = pad_y
	return s

func _draw(ci: RID, rect: Rect2) -> void:
	if halo.a > 0.0:
		_nine(ci, "halo", rect, halo)
	if not bare:
		_nine(ci, "slab" if rect.size.y > 120.0 else "plate", rect, tint)
	_rim(ci, rect, rim, rim_col)

static func tex(piece: String) -> Texture2D:
	if not _tex.has(piece):
		_tex[piece] = load("res://assets/frontline/ui/%s.png" % piece)
	return _tex[piece]

static func clear() -> void:
	_tex.clear()

static func _nine(ci: RID, piece: String, rect: Rect2, col: Color) -> void:
	var t := tex(piece)
	if t == null:
		return
	var m := Vector2.ONE * (PAD + minf(CORNER, minf(rect.size.x, rect.size.y) * 0.5)) * SCALE
	var r := rect.grow(PAD)
	RenderingServer.canvas_item_add_set_transform(ci, Transform2D(0.0, Vector2.ONE / SCALE, 0.0, r.position))
	RenderingServer.canvas_item_add_nine_patch(ci, Rect2(Vector2.ZERO, r.size * SCALE), Rect2(Vector2.ZERO, t.get_size()), t.get_rid(), m, m,
		RenderingServer.NINE_PATCH_STRETCH, RenderingServer.NINE_PATCH_STRETCH, true, col)
	RenderingServer.canvas_item_add_set_transform(ci, Transform2D.IDENTITY)

static func _rim(ci: RID, rect: Rect2, kind: Rim, col: Color) -> void:
	match kind:
		Rim.IRON: _nine(ci, "rim", rect, col)
		Rim.GOLD: _nine(ci, "rim_gold", rect, Color(1, 1, 1, col.a))
		Rim.STUDS: _nine(ci, "rim_studs", rect, Color(1, 1, 1, col.a))

# --- By hand -------------------------------------------------------------------------------

static func plate(on: CanvasItem, rect: Rect2, p_tint: Color, p_rim := Rim.IRON, p_rim_col := BRONZE) -> void:
	_nine(on.get_canvas_item(), "slab" if rect.size.y > 120.0 else "plate", rect, p_tint)
	_rim(on.get_canvas_item(), rect, p_rim, p_rim_col)

static func frame(on: CanvasItem, rect: Rect2, p_rim: Rim, p_rim_col := BRONZE) -> void:
	_rim(on.get_canvas_item(), rect, p_rim, p_rim_col)

static func glow(on: CanvasItem, rect: Rect2, col: Color) -> void:
	_nine(on.get_canvas_item(), "halo", rect, col)

## A gold ring around a disc of enamel; put an emblem, a letter or a number on it.
static func medal(on: CanvasItem, c: Vector2, r: float, enamel: Color, ring := Color.WHITE) -> void:
	var half := Vector2.ONE * r * 38.0 / 32.0
	var box := Rect2(c - half, half * 2.0)
	on.draw_texture_rect(tex("medal"), box, false, enamel)
	on.draw_texture_rect(tex("medal_ring"), box, false, ring)

## A faction's crest: its emblem struck on its enamel.
static func crest(on: CanvasItem, faction: int, c: Vector2, r: float, lit := 1.0) -> void:
	var tone := lerpf(0.55, 1.0, lit)
	medal(on, c, r, _tone(FrontCards.faction_color(faction), tone), _tone(Color.WHITE, tone))
	FrontArt.emblem(on, faction, c + Vector2(0, r * 0.04), r * 0.60, Color(0.05, 0.02, 0.02, 0.55))
	FrontArt.emblem(on, faction, c, r * 0.56, _tone(Color("#fff0c4"), tone))

## A life: full, or the dark place where one was.
static func heart(on: CanvasItem, c: Vector2, r: float, full: bool) -> void:
	if full:
		FrontArt.icon(on, "heart", c, r * 1.1, Color("#ff4f3d"))
		return
	# An empty socket: a dull rim around a dark hole.
	FrontArt.icon(on, "heart", c, r * 1.16, Color("#8d6a4a"))
	FrontArt.icon(on, "heart", c, r * 0.86, Color("#1c100e"))

## A gold rule that fades out, with a lozenge at its strong end.
static func rule(on: CanvasItem, from: Vector2, to: Vector2, a := 1.0) -> void:
	var g := FrontArt.GOLD
	on.draw_polygon(PackedVector2Array([from + Vector2(0, -0.8), to + Vector2(0, -0.8), to + Vector2(0, 0.8), from + Vector2(0, 0.8)]),
		PackedColorArray([Color(g, 0.8 * a), Color(g, 0.0), Color(g, 0.0), Color(g, 0.8 * a)]))
	on.draw_colored_polygon(PackedVector2Array([from + Vector2(-4, 0), from + Vector2(0, -4), from + Vector2(4, 0), from + Vector2(0, 4)]), Color(FrontArt.GOLD_BRIGHT, a))

static func _tone(c: Color, k: float) -> Color:
	return Color(c.r * k, c.g * k, c.b * k, c.a)

# --- For controls ------------------------------------------------------------------------------

## The app's theme with Frontline's plates and letters; other games keep theirs.
static func make_theme() -> Theme:
	var t := Theme.new()
	t.merge_with(UiTheme.get_theme())
	t.default_font = FrontArt.title_font()
	t.default_font_size = 16
	t.set_color("font_outline_color", "Label", Color(0.04, 0.02, 0.02, 0.9))
	t.set_constant("outline_size", "Label", 4)
	t.set_font("font", "Button", FrontArt.title_font())
	t.set_font_size("font_size", "Button", 17)
	t.set_color("font_outline_color", "Button", Color(0.04, 0.02, 0.02, 0.9))
	t.set_constant("outline_size", "Button", 4)
	t.set_color("font_color", "Button", FrontArt.PAPER_WARM)
	for st in ["font_hover_color", "font_focus_color", "font_hover_pressed_color"]:
		t.set_color(st, "Button", FrontArt.GOLD_BRIGHT)
	t.set_color("font_pressed_color", "Button", FrontArt.GOLD)
	t.set_color("font_disabled_color", "Button", Color("#8f836f"))
	button_styles(t, LEATHER, LEATHER_HOT, LEATHER_DEEP, Rim.IRON, Rim.GOLD, 16.0)
	var field := style(Color("#1d1516"), Rim.IRON, BRONZE.darkened(0.25), Color.TRANSPARENT, 14, 6)
	t.set_stylebox("normal", "LineEdit", field)
	t.set_stylebox("read_only", "LineEdit", field)
	t.set_stylebox("focus", "LineEdit", focus_style())
	t.set_color("font_color", "LineEdit", FrontArt.PAPER)
	t.set_color("font_placeholder_color", "LineEdit", Color("#8f836f"))
	t.set_color("caret_color", "LineEdit", FrontArt.GOLD_BRIGHT)
	t.set_color("selection_color", "LineEdit", FrontArt.GOLD_DARK)
	t.set_stylebox("panel", "PanelContainer", style(DARK, Rim.IRON, BRONZE, Color.TRANSPARENT, 16, 12))
	return t

static func focus_style() -> FrontPlate:
	var s := style(Color.WHITE, Rim.GOLD, Color.WHITE, Color(1.0, 0.82, 0.42, 0.85))
	s.bare = true
	return s

## Normal, hover, pressed (sunk by a pixel) and focus, for one button or a whole theme.
static func button_styles(to: Object, normal: Color, hot: Color, down: Color, rim_normal: Rim, rim_hot: Rim, pad_left: float) -> void:
	var all := {"normal": style(normal, rim_normal), "hover": style(hot, rim_hot), "pressed": style(down, rim_hot), "hover_pressed": style(down, rim_hot),
		"disabled": style(down, Rim.IRON, BRONZE.darkened(0.5)), "focus": focus_style()}
	for k: String in all:
		var s: FrontPlate = all[k]
		s.content_margin_left = pad_left
		if pad_left > 16.0:
			s.content_margin_right = 10.0
		if k in ["pressed", "hover_pressed"]:
			s.content_margin_top += 2.0
			s.content_margin_bottom -= 2.0
		if to is Theme:
			(to as Theme).set_stylebox(k, "Button", s)
		else:
			(to as Control).add_theme_stylebox_override(k, s)
