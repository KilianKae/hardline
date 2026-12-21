class_name PresArt
extends RefCounted
## Crownline's generated art, drawn with CanvasItem calls (no image files):
## a four-colour deck (green clubs, blue diamonds, red hearts, ink spades)
## on cream stock, court cards with geometric busts, gold-framed twos (the
## top card), a violet lattice back with a crown, the felt table, the
## players' faces (their mood follows their rank) and the rank badges.

const W := 100.0
const H := 140.0
const STOCK := Color("#f7f0e1")
const STOCK_EDGE := Color("#c9bc9e")
const SUIT_COLORS := [Color("#2b8a4c"), Color("#2c6cd0"), Color("#d6334b"), Color("#232733")]
const GOLD := Color("#f2c14e")
const GOLD_DARK := Color("#a3741c")
const BACK := Color("#3b2466")
const BACK_LINE := Color("#8f6ad8")
const FELT := Color("#155844")
const FELT_DARK := Color("#0c3a2e")
const RIM := Color("#5a3418")
const ROLE_COLORS := [Color("#ffd24a"), Color("#c9d3e0"), Color("#8e97a8"), Color("#b58a63"), Color("#8f7a52")]
const ROLE_SHORT := ["PRESIDENT", "VICE", "CITIZEN", "VICE-SCUM", "SCUM"]

static func suit_color(c: int) -> Color:
	return SUIT_COLORS[PresCards.suit(c)]

# --- Suits --------------------------------------------------------------------------------

## A suit symbol of height `s` centred on `p`.
static func suit(ci: CanvasItem, kind: int, p: Vector2, s: float, col: Color) -> void:
	match kind:
		0:  # club: three lobes and a flared stem
			var r := s * 0.24
			ci.draw_circle(p + Vector2(0, -s * 0.22), r, col)
			ci.draw_circle(p + Vector2(-s * 0.24, s * 0.06), r, col)
			ci.draw_circle(p + Vector2(s * 0.24, s * 0.06), r, col)
			ci.draw_circle(p + Vector2(0, s * 0.02), r * 0.7, col)
			ci.draw_colored_polygon(PackedVector2Array([p + Vector2(-s * 0.06, 0), p + Vector2(s * 0.06, 0),
				p + Vector2(s * 0.2, s * 0.48), p + Vector2(-s * 0.2, s * 0.48)]), col)
		1:  # diamond
			ci.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -s * 0.5), p + Vector2(s * 0.36, 0),
				p + Vector2(0, s * 0.5), p + Vector2(-s * 0.36, 0)]), col)
		2:  # heart
			_heart(ci, p, s, col, false)
		3:  # spade: an upside-down heart on a stem
			_heart(ci, p + Vector2(0, -s * 0.06), s * 0.9, col, true)
			ci.draw_colored_polygon(PackedVector2Array([p + Vector2(-s * 0.05, s * 0.05), p + Vector2(s * 0.05, s * 0.05),
				p + Vector2(s * 0.2, s * 0.5), p + Vector2(-s * 0.2, s * 0.5)]), col)

static func _heart(ci: CanvasItem, p: Vector2, s: float, col: Color, flip: bool) -> void:
	var f := -1.0 if flip else 1.0
	var r := s * 0.26
	ci.draw_circle(p + Vector2(-s * 0.22, -s * 0.18 * f), r, col)
	ci.draw_circle(p + Vector2(s * 0.22, -s * 0.18 * f), r, col)
	ci.draw_colored_polygon(PackedVector2Array([p + Vector2(-s * 0.47, -s * 0.1 * f), p + Vector2(s * 0.47, -s * 0.1 * f),
		p + Vector2(0, s * 0.48 * f)]), col)

# --- Cards --------------------------------------------------------------------------------

## A card, centred on `pos`, turned `rot`, `scale` times W x H. `face`:
## false draws the back. `dim` greys it (cannot be played), `glow` rings it.
static func card(ci: CanvasItem, c: int, pos: Vector2, rot := 0.0, scale := 1.0, face := true, dim := 0.0,
		glow := Color.TRANSPARENT, lift_shadow := 0.0) -> void:
	ci.draw_set_transform(pos, rot, Vector2(scale, scale))
	var r := Rect2(-W * 0.5, -H * 0.5, W, H)
	# Shadow.
	var sh := 4.0 + lift_shadow * 10.0
	ci.draw_style_box(_box(Color(0, 0, 0, 0.28 + lift_shadow * 0.1), 9), Rect2(r.position + Vector2(sh * 0.5, sh), r.size))
	if glow.a > 0.0:
		ci.draw_style_box(_box(Color(glow, glow.a * 0.35), 14), r.grow(9.0))
		ci.draw_style_box(_box(glow, 12), r.grow(5.0))
	if not face:
		_back(ci, r, scale >= 0.4)
	else:
		_face(ci, c, r)
	if dim > 0.0:
		ci.draw_style_box(_box(Color(0.04, 0.05, 0.08, dim * 0.62), 9), r)
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)

static var _box_cache := {}
static var _edge_cache := {}

static func _box(col: Color, radius: int) -> StyleBoxFlat:
	var key := "%d:%d" % [col.to_rgba32(), radius]
	var cached: StyleBoxFlat = _box_cache.get(key)
	if cached != null:
		return cached
	if _box_cache.size() > 512:
		_box_cache.clear()
	var b := StyleBoxFlat.new()
	b.bg_color = col
	b.set_corner_radius_all(radius)
	b.anti_aliasing = true
	_box_cache[key] = b
	return b

static func _edge_box(col: Color, edge: Color, radius: int, width: int) -> StyleBoxFlat:
	var key := "%d:%d:%d:%d" % [col.to_rgba32(), edge.to_rgba32(), radius, width]
	var cached: StyleBoxFlat = _edge_cache.get(key)
	if cached != null:
		return cached
	if _edge_cache.size() > 512:
		_edge_cache.clear()
	var b := StyleBoxFlat.new()
	b.bg_color = col
	b.border_color = edge
	b.set_border_width_all(width)
	b.set_corner_radius_all(radius)
	b.anti_aliasing = true
	_edge_cache[key] = b
	return b

static func _face(ci: CanvasItem, c: int, r: Rect2) -> void:
	var rk := PresCards.rank(c)
	var su := PresCards.suit(c)
	var col := suit_color(c)
	var top := rk == PresCards.TWO
	ci.draw_style_box(_edge_box(STOCK, GOLD_DARK if top else STOCK_EDGE, 9, 3 if top else 1), r)
	if top:
		ci.draw_style_box(_edge_box(Color(1, 0.9, 0.6, 0.35), GOLD, 6, 2), r.grow(-6.0))
	var font := UiTheme.display_font()
	var label: String = PresCards.RANK_NAMES[rk]
	var fs := 30 if label.length() == 1 else 26
	# Corner index (top left), and turned in the bottom right.
	ci.draw_string(font, r.position + Vector2(8, 32), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
	suit(ci, su, r.position + Vector2(20, 48), 18.0, col)
	var center := r.get_center()
	if rk >= 8 and rk <= 10:
		_court(ci, rk, su, center + Vector2(8, 10), col)
	elif rk == PresCards.ACE:
		suit(ci, su, center + Vector2(6, 8), 64.0, col)
		ci.draw_arc(center + Vector2(6, 8), 44.0, 0.0, TAU, 40, Color(col, 0.25), 2.0, true)
	elif top:
		_crown(ci, center + Vector2(6, -14), 48.0, GOLD, GOLD_DARK)
		suit(ci, su, center + Vector2(6, 30), 34.0, col)
	else:
		_pips(ci, rk + 3, su, Rect2(r.position + Vector2(36, 16), Vector2(56, 112)), col)

## Number cards: their pips in two or three columns.
static func _pips(ci: CanvasItem, count: int, su: int, area: Rect2, col: Color) -> void:
	var layouts := {
		3: [[0.5, 0.15], [0.5, 0.5], [0.5, 0.85]],
		4: [[0.25, 0.18], [0.75, 0.18], [0.25, 0.82], [0.75, 0.82]],
		5: [[0.25, 0.18], [0.75, 0.18], [0.5, 0.5], [0.25, 0.82], [0.75, 0.82]],
		6: [[0.25, 0.15], [0.75, 0.15], [0.25, 0.5], [0.75, 0.5], [0.25, 0.85], [0.75, 0.85]],
		7: [[0.25, 0.15], [0.75, 0.15], [0.5, 0.33], [0.25, 0.5], [0.75, 0.5], [0.25, 0.85], [0.75, 0.85]],
		8: [[0.25, 0.13], [0.75, 0.13], [0.25, 0.38], [0.75, 0.38], [0.25, 0.62], [0.75, 0.62], [0.25, 0.87], [0.75, 0.87]],
		9: [[0.25, 0.12], [0.75, 0.12], [0.25, 0.37], [0.75, 0.37], [0.5, 0.5], [0.25, 0.63], [0.75, 0.63], [0.25, 0.88], [0.75, 0.88]],
		10: [[0.25, 0.1], [0.75, 0.1], [0.5, 0.25], [0.25, 0.38], [0.75, 0.38], [0.25, 0.62], [0.75, 0.62], [0.5, 0.75], [0.25, 0.9], [0.75, 0.9]],
	}
	var s := 22.0 if count <= 6 else 19.0
	for xy: Array in layouts.get(count, []):
		suit(ci, su, area.position + Vector2(float(xy[0]) * area.size.x, float(xy[1]) * area.size.y), s, col)

## Jack, queen, king: a geometric bust in the suit's colour.
static func _court(ci: CanvasItem, rk: int, su: int, p: Vector2, col: Color) -> void:
	var dark := col.darkened(0.35)
	var light := col.lightened(0.55)
	# Frame.
	ci.draw_style_box(_edge_box(Color(col, 0.1), Color(col, 0.5), 6, 2), Rect2(p - Vector2(30, 52), Vector2(60, 104)))
	# Shoulders (robe).
	ci.draw_colored_polygon(PackedVector2Array([p + Vector2(-26, 50), p + Vector2(26, 50), p + Vector2(20, 18),
		p + Vector2(0, 10), p + Vector2(-20, 18)]), col)
	ci.draw_colored_polygon(PackedVector2Array([p + Vector2(-6, 14), p + Vector2(6, 14), p + Vector2(0, 46)]), light)
	# Head.
	var skin := Color("#f1cfa6")
	ci.draw_circle(p + Vector2(0, -6), 15.0, skin)
	ci.draw_circle(p + Vector2(-5, -8), 1.8, Color("#2a2320"))
	ci.draw_circle(p + Vector2(5, -8), 1.8, Color("#2a2320"))
	ci.draw_arc(p + Vector2(0, -3), 5.0, 0.3, PI - 0.3, 8, Color("#8a3a30"), 1.6, true)
	match rk:
		8:  # jack: a feathered cap
			ci.draw_colored_polygon(PackedVector2Array([p + Vector2(-16, -14), p + Vector2(16, -14), p + Vector2(10, -28),
				p + Vector2(-14, -24)]), dark)
			ci.draw_line(p + Vector2(8, -26), p + Vector2(22, -44), light, 3.0, true)
			ci.draw_line(p + Vector2(10, -26), p + Vector2(26, -38), Color(light, 0.7), 2.0, true)
		9:  # queen: long hair and a tiara
			ci.draw_arc(p + Vector2(0, -6), 17.0, PI * 0.95, PI * 2.05, 16, dark, 6.0, true)
			ci.draw_colored_polygon(PackedVector2Array([p + Vector2(-13, -18), p + Vector2(-7, -28), p + Vector2(0, -20),
				p + Vector2(7, -28), p + Vector2(13, -18)]), GOLD)
			ci.draw_circle(p + Vector2(0, -24), 2.5, light)
		10:  # king: crown and beard
			_crown(ci, p + Vector2(0, -27), 30.0, GOLD, GOLD_DARK)
			ci.draw_colored_polygon(PackedVector2Array([p + Vector2(-12, 0), p + Vector2(12, 0), p + Vector2(0, 14)]), dark)
	suit(ci, su, p + Vector2(0, 32), 14.0, Color.WHITE)

static func _crown(ci: CanvasItem, p: Vector2, w: float, col: Color, edge: Color) -> void:
	var h := w * 0.62
	var pts := PackedVector2Array([
		p + Vector2(-w * 0.5, h * 0.45), p + Vector2(-w * 0.5, -h * 0.2), p + Vector2(-w * 0.25, h * 0.08),
		p + Vector2(0, -h * 0.5), p + Vector2(w * 0.25, h * 0.08), p + Vector2(w * 0.5, -h * 0.2), p + Vector2(w * 0.5, h * 0.45)])
	ci.draw_colored_polygon(pts, col)
	pts.append(pts[0])
	ci.draw_polyline(pts, edge, maxf(1.0, w * 0.05), true)
	for x in [-0.5, 0.0, 0.5]:
		ci.draw_circle(p + Vector2(w * x, -h * (0.5 if x == 0.0 else 0.2)), w * 0.07, Color.WHITE)

static func _back(ci: CanvasItem, r: Rect2, detail := true) -> void:
	ci.draw_style_box(_edge_box(BACK, Color("#1b1030"), 9, 2), r)
	var inner := r.grow(-7.0)
	ci.draw_style_box(_edge_box(Color("#4a2d80"), Color(BACK_LINE, 0.8), 5, 1), inner)
	var c := r.get_center()
	if detail:
		# A lattice of small diamonds.
		var step := 14.0
		var cols := int(inner.size.x / step)
		var rows := int(inner.size.y / step)
		var o := inner.position + (inner.size - Vector2(cols - 1, rows - 1) * step) * 0.5
		for i in range(cols):
			for j in range(rows):
				var p := o + Vector2(i, j) * step
				if p.distance_to(c) < 34.0:
					continue
				var d := 3.2 if (i + j) % 2 == 0 else 2.0
				ci.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -d), p + Vector2(d, 0), p + Vector2(0, d), p + Vector2(-d, 0)]), Color(BACK_LINE, 0.45))
	ci.draw_circle(c, 26.0, Color("#2a1650"))
	ci.draw_arc(c, 26.0, 0.0, TAU, 32, GOLD, 2.0, true)
	_crown(ci, c + Vector2(0, -2), 30.0, GOLD, GOLD_DARK)

# --- Players --------------------------------------------------------------------------------

## A round face in the player's colour. Mood -2 (miserable) .. 2 (smug)
## follows the rank; `blink` 0..1 closes the eyes; `talk` opens the mouth.
static func face(ci: CanvasItem, p: Vector2, r: float, col: Color, mood: int, role: int, blink := 0.0, talk := 0.0) -> void:
	ci.draw_circle(p + Vector2(0, r * 0.08), r * 1.02, Color(0, 0, 0, 0.35))
	ci.draw_circle(p, r, col)
	ci.draw_circle(p + Vector2(-r * 0.3, -r * 0.32), r * 0.35, Color(1, 1, 1, 0.12))
	var ink := Color("#14161c")
	var ey := p + Vector2(0, -r * 0.12)
	var eh := r * 0.14 * (1.0 - blink)
	for sx in [-1.0, 1.0]:
		var e := ey + Vector2(sx * r * 0.34, 0)
		if mood >= 2:
			# Smug: half-lidded.
			ci.draw_line(e + Vector2(-r * 0.13, 0), e + Vector2(r * 0.13, 0), ink, r * 0.09, true)
			ci.draw_circle(e + Vector2(0, r * 0.05), r * 0.07, ink)
		elif eh < r * 0.04:
			ci.draw_line(e + Vector2(-r * 0.12, 0), e + Vector2(r * 0.12, 0), ink, r * 0.07, true)
		else:
			ci.draw_circle(e, r * 0.13, Color.WHITE)
			ci.draw_circle(e + Vector2(0, r * 0.02), r * 0.075, ink)
		if mood <= -1:
			# Worried brows.
			ci.draw_line(e + Vector2(-r * 0.16, -r * 0.2 + sx * r * 0.0), e + Vector2(r * 0.14, -r * 0.27 + (r * 0.1 if sx < 0 else -r * 0.1) * -1.0), ink, r * 0.06, true)
	var m := p + Vector2(0, r * 0.4)
	if talk > 0.0:
		ci.draw_circle(m, r * (0.12 + 0.1 * talk), ink)
	elif mood >= 1:
		ci.draw_arc(m + Vector2(0, -r * 0.12), r * 0.3, 0.35, PI - 0.35, 12, ink, r * 0.08, true)
	elif mood == 0:
		ci.draw_line(m + Vector2(-r * 0.2, 0), m + Vector2(r * 0.2, 0), ink, r * 0.08, true)
	else:
		ci.draw_arc(m + Vector2(0, r * 0.16), r * 0.26, PI + 0.4, TAU - 0.4, 12, ink, r * 0.08, true)
		if mood <= -2:
			# A bead of sweat.
			ci.draw_circle(p + Vector2(r * 0.72, -r * 0.2), r * 0.11, Color("#8fd3ff"))
			ci.draw_colored_polygon(PackedVector2Array([p + Vector2(r * 0.62, -r * 0.24), p + Vector2(r * 0.82, -r * 0.24),
				p + Vector2(r * 0.72, -r * 0.42)]), Color("#8fd3ff"))
	hat(ci, p, r, role)

## The rank's headwear: a crown, a silver coronet, nothing, a sticking
## plaster, a paper dunce cap.
static func hat(ci: CanvasItem, p: Vector2, r: float, role: int) -> void:
	match role:
		0:
			_crown(ci, p + Vector2(0, -r * 1.05), r * 1.15, GOLD, GOLD_DARK)
		1:
			var pts := PackedVector2Array([p + Vector2(-r * 0.55, -r * 0.82), p + Vector2(-r * 0.4, -r * 1.18),
				p + Vector2(-r * 0.15, -r * 0.95), p + Vector2(0, -r * 1.25), p + Vector2(r * 0.15, -r * 0.95),
				p + Vector2(r * 0.4, -r * 1.18), p + Vector2(r * 0.55, -r * 0.82)])
			ci.draw_colored_polygon(pts, Color("#dfe6ef"))
			ci.draw_polyline(pts, Color("#8892a3"), 1.5, true)
		3:
			var c := p + Vector2(r * 0.45, -r * 0.55)
			ci.draw_set_transform(c, 0.7, Vector2.ONE)
			ci.draw_rect(Rect2(-r * 0.36, -r * 0.12, r * 0.72, r * 0.24), Color("#e9c9a0"))
			ci.draw_rect(Rect2(-r * 0.1, -r * 0.12, r * 0.2, r * 0.24), Color("#d4ad80"))
			ci.draw_set_transform_matrix(Transform2D.IDENTITY)
		4:
			var tip := p + Vector2(r * 0.25, -r * 2.0)
			ci.draw_colored_polygon(PackedVector2Array([p + Vector2(-r * 0.6, -r * 0.7), p + Vector2(r * 0.6, -r * 0.7), tip]), Color("#f4f1e8"))
			ci.draw_polyline(PackedVector2Array([p + Vector2(-r * 0.6, -r * 0.7), tip, p + Vector2(r * 0.6, -r * 0.7)]), Color("#9c9584"), 1.5, true)
			ci.draw_string(UiTheme.display_font(), p + Vector2(-r * 0.12, -r * 0.86), "S", HORIZONTAL_ALIGNMENT_LEFT, -1, int(r * 0.5), Color("#7a3326"))

static func mood_for(role: int) -> int:
	return [2, 1, 0, -1, -2][role] if role >= 0 and role <= 4 else 0

## A rank badge: a rounded pill with the role's name.
static func badge(ci: CanvasItem, center: Vector2, role: int, scale := 1.0, alpha := 1.0) -> void:
	if role < 0:
		return
	var font := UiTheme.bold_font()
	var text: String = ROLE_SHORT[role]
	var fs := int(12 * scale)
	var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var r := Rect2(center - Vector2(tw * 0.5 + 9 * scale, 9 * scale), Vector2(tw + 18 * scale, 18 * scale))
	var col: Color = ROLE_COLORS[role]
	ci.draw_style_box(_edge_box(Color(col.darkened(0.6), 0.92 * alpha), Color(col, alpha), int(9 * scale), 1), r)
	ci.draw_string(font, Vector2(r.position.x + 9 * scale, center.y + 4.5 * scale), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(col.lightened(0.2), alpha))

## The felt table: an oval with a wooden rim.
static func table(ci: CanvasItem, c: Vector2, radii: Vector2, t: float) -> void:
	_oval(ci, c + Vector2(0, 14), radii + Vector2(30, 30), Color(0, 0, 0, 0.35))
	_oval(ci, c, radii + Vector2(26, 26), RIM)
	_oval(ci, c, radii + Vector2(20, 20), RIM.lightened(0.12))
	_oval(ci, c, radii + Vector2(8, 8), RIM.darkened(0.3))
	_oval(ci, c, radii, FELT_DARK)
	_oval(ci, c, radii - Vector2(6, 6), FELT)
	# A soft lamp glow in the middle and a faint inlaid ring.
	for k in range(8):
		_oval(ci, c, radii * (0.75 - k * 0.08), Color(1, 1, 0.85, 0.018))
	var pts := PackedVector2Array()
	for i in range(73):
		var a := TAU * i / 72.0
		pts.append(c + Vector2(cos(a) * radii.x * 0.62, sin(a) * radii.y * 0.62))
	ci.draw_polyline(pts, Color(GOLD, 0.12 + 0.03 * sin(t * 0.8)), 2.0, true)

static func _oval(ci: CanvasItem, c: Vector2, radii: Vector2, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in range(64):
		var a := TAU * i / 64.0
		pts.append(c + Vector2(cos(a) * radii.x, sin(a) * radii.y))
	ci.draw_colored_polygon(pts, col)
