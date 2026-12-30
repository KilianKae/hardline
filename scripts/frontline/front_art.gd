class_name FrontArt
extends RefCounted
## High-craft tavern fantasy card art for Frontline:
## - Warm cream parchment stock with metallic/gold Ace filigree & ribbon banners
## - 36 distinct multi-layered storybook illustrations (sky gradient, horizon,
##   aura, detailed shaded foreground silhouettes & highlights)
## - Sculpted Power shields, suit watermarks, and readable mini board cards.

const BG_OUTER := Color("#16101b")
const FELT := Color("#155844")
const FELT_DARK := Color("#0d3c2e")
const FELT_LANE := Color("#114b3a")
const WOOD := Color("#5a3418")
const WOOD_DARK := Color("#39200e")
const WOOD_TRIM := Color("#8a572c")

const PAPER := Color("#fdf7e8")
const PAPER_WARM := Color("#f2e6cb")
const PAPER_EDGE := Color("#cbbba0")
const INK := Color("#1d1830")
const INK_SOFT := Color("#463f57")

const GOLD := Color("#f5c542")
const GOLD_BRIGHT := Color("#ffe58a")
const GOLD_DARK := Color("#9c6d14")
const ENERGY := Color("#2577d8")
const ENERGY_LIGHT := Color("#66b2ff")
const SHIELD_COL := Color("#3898ff")
const MARK_COL := Color("#e0314b")
const BUFF_COL := Color("#1e9a52")
const DMG_COL := Color("#d93829")
const SPECIAL := Color("#b48cff")
const SPECIAL_BRIGHT := Color("#eadcff")

const CARD_W := 142.0
const CARD_H := 196.0
const TOKEN_W := 104.0
const TOKEN_H := 92.0

## Every name icon() knows. The order is the order in the icon sheets: after a change here,
## run tools/gen_frontline_icons.py again.
const ICONS: Array[String] = [
	"heart", "sword", "blades", "bow", "any", "shield", "up", "eye", "lock", "weather", "spell", "paw",
	"flame", "ankh", "moon", "hand", "bomb", "target", "skull", "cards", "drum", "bird", "wave", "mirror",
	"hook", "seed", "echo", "merge", "bell", "tower", "scales", "crown", "sun", "snow", "bloom", "temple",
	"hourglass", "leaf", "drop", "star", "arrow", "flag",
	"coin", "map", "anvil", "campfire", "tent", "unknown", "boot", "key", "cup", "lantern", "book", "horn", "helm", "potion", "feather"]
## The faction crests in the order of the factions, then the layers of a badge.
const PARTS: Array[String] = ["emblem_suns", "emblem_tides", "emblem_leaves", "emblem_stars", "disc", "disc_rim", "disc_light"]
const ROW_ICONS: Array[String] = ["blades", "bow", "any"]
const HEX_ICONS: Array[String] = ["weather", "flame", "snow", "bloom", "temple"]
const ICON_COLS := 12
const BOLD_SIZES: Array[int] = [16, 20, 24, 32, 48, 64]
const FINE_SIZES: Array[int] = [32, 48, 64, 96, 128, 192]

static var _icon_at := {}      # name -> its first cell
static var _icon_sheets := {}  # size, negative for the fine design -> Texture2D
static var _box_cache := {}
static var _tex_table: Texture2D
static var _tex_wood: Texture2D
static var _tex_parchment: Texture2D
static var _tex_cards: Dictionary = {}

static func tex_table() -> Texture2D:
	if _tex_table == null and ResourceLoader.exists("res://assets/frontline/table_bg.png"):
		_tex_table = load("res://assets/frontline/table_bg.png") as Texture2D
	return _tex_table

static func tex_wood() -> Texture2D:
	if _tex_wood == null and ResourceLoader.exists("res://assets/frontline/wood_tray.png"):
		_tex_wood = load("res://assets/frontline/wood_tray.png") as Texture2D
	return _tex_wood

static func tex_parchment() -> Texture2D:
	if _tex_parchment == null and ResourceLoader.exists("res://assets/frontline/card_parchment.png"):
		_tex_parchment = load("res://assets/frontline/card_parchment.png") as Texture2D
	return _tex_parchment

## A hero's colour in a warband: their faction's, never the enemy's red. `nth`: how many
## heroes before them serve the same faction.
static func hero_color(faction: int, nth := 0) -> Color:
	var c := [Color("#f5a63c"), Color("#4f9dff"), Color("#5cc56a"), Color("#c9b6ff")][clampi(faction, 0, 3)] as Color
	return c if nth == 0 else Color.from_hsv(fposmod(c.h + 0.09 * nth, 1.0), minf(1.0, c.s + 0.12 * nth), c.v * (1.0 - 0.12 * nth))

## Pictures of the campaign's people and places. Where a card's id picks a picture, FACE + an
## index into this list shows one of these instead.
const FACE := 1000
const FACES: Array[String] = ["people/king", "people/hero_suns", "people/hero_tides", "people/hero_leaves", "people/hero_stars",
	"people/corvane", "people/weaver", "people/crane", "people/finch", "people/rook", "people/hob", "people/wick", "people/brannoc",
	"people/toll", "people/orrin", "people/vane", "scenes/forge", "scenes/village", "scenes/yard", "scenes/auction", "scenes/letter",
	"scenes/inn", "scenes/ditch", "scenes/bridge"]

static func tex_card(card_id: int) -> Texture2D:
	if _tex_cards.has(card_id):
		return _tex_cards[card_id] as Texture2D
	var path := "res://assets/frontline/%s.webp" % FACES[card_id - FACE] if card_id >= FACE and card_id < FACE + FACES.size() \
		else "res://assets/frontline/cards/card_%d.png" % FrontCards.base(card_id)
	var t: Texture2D = load(path) as Texture2D if ResourceLoader.exists(path) else null
	_tex_cards[card_id] = t
	return t

static var _title: Font
static var _body: Font
static var _fx := {}

## Serif faces every desktop has; the game's own font where they are missing.
static func title_font() -> Font:
	if _title == null:
		_title = _serif(700)
	return _title

static func body_font() -> Font:
	if _body == null:
		_body = _serif(500)
	return _body

static func _serif(weight: int) -> Font:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Palatino", "Palatino Linotype", "Book Antiqua", "URW Palladio L", "Noto Serif", "DejaVu Serif"])
	f.font_weight = weight
	f.allow_system_fallback = true
	f.fallbacks = [ThemeDB.fallback_font]
	f.multichannel_signed_distance_field = false
	return f

## An effect sprite from assets/frontline/fx (tools/gen_frontline_fx.gd).
static func fx(what: String) -> Texture2D:
	if not _fx.has(what):
		_fx[what] = load("res://assets/frontline/fx/%s.png" % what)
	return _fx[what]

static func clear_cache() -> void:
	_title = null
	_body = null
	_fx.clear()
	_icon_sheets.clear()
	_box_cache.clear()
	_tex_cards.clear()
	_tex_table = null
	_tex_wood = null
	_tex_parchment = null
	FrontFaces.clear()
	FrontPlate.clear()

## Text with a dark outline, readable on any background.
static func text(ci: CanvasItem, font: Font, at: Vector2, s: String, align: HorizontalAlignment, width: float,
		size: int, col: Color, outline := 4) -> void:
	ci.draw_string_outline(font, at, s, align, width, size, outline, Color(0.04, 0.02, 0.02, 0.92 * col.a))
	ci.draw_string(font, at, s, align, width, size, col)

static func fit_size(font: Font, s: String, width: float, size: int) -> int:
	while size > 7 and font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > width:
		size -= 1
	return size

static func wrap(font: Font, s: String, width: float, size: int) -> Array[String]:
	var out: Array[String] = []
	var cur := ""
	for word in s.split(" "):
		var next := word if cur == "" else cur + " " + word
		if cur != "" and font.get_string_size(next, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > width:
			out.append(cur)
			cur = word
		else:
			cur = next
	if cur != "":
		out.append(cur)
	return out

const KEYWORD_ICONS := {"STRIKE": "sword", "SHIELD": "shield", "RALLY": "up", "SPY": "eye", "KEEP": "lock", "WEATHER": "weather",
		"SWARM": "paw", "GROWS": "up", "SCORCH": "flame", "REVIVE": "ankh", "BOOST": "up", "CLEAR": "moon",
		"STEAL": "hand", "DRAIN": "hand", "DRAW": "cards", "EXPLODE": "bomb", "TURRET": "target",
		"QUICK": "drum", "REBORN": "bird", "SACRIFICE": "flame", "DUEL": "blades", "TIDE": "wave", "COPY": "mirror", "THIEF": "hand",
		"SNARE": "hook", "HATCH": "seed", "REST": "paw", "ECHO": "echo", "MERGE": "merge", "BELL": "bell", "GUARD": "tower", "SWAP": "scales"}

static func keyword_icon(kw: String) -> String:
	return KEYWORD_ICONS.get(kw, "spell")

## Front row: crossed blades. Back row: a bow. Any row: both ways.
static func row_icon(ci: CanvasItem, c: Vector2, r: float, row: int, col: Color) -> void:
	icon(ci, ROW_ICONS[clampi(row, 0, 2)], c, r, col)

## The mark of a kind of weather (FrontCards.Hex); "weather" stands for any.
static func hex_icon(hex: int) -> String:
	return HEX_ICONS[clampi(hex, 0, 4)]

## A faction's crest: sun, tide, oak leaf, star.
static func emblem(ci: CanvasItem, faction: int, c: Vector2, r: float, col: Color) -> void:
	_sprite(ci, PARTS[clampi(faction, 0, 3)], c, r, col)

## A symbol on a small forged disc with a rim: rows, card types, marks on units.
static func badge(ci: CanvasItem, what: String, c: Vector2, r: float, rim := GOLD_DARK, col := PAPER, fill := Color(0.05, 0.03, 0.02, 0.9)) -> void:
	_cell(ci, "disc", 0, c, r, fill)
	# The metal is shaded darker than its tint, so the tint starts as bright as its hue allows.
	var k := minf(1.5, 1.0 / maxf(0.01, maxf(rim.r, maxf(rim.g, rim.b))))
	_cell(ci, "disc_rim", 0, c, r, Color(rim.r * k, rim.g * k, rim.b * k, rim.a))
	_cell(ci, "disc_light", 0, c, r, Color(1, 1, 1, rim.a))
	# A small badge gives its symbol more of the dish.
	icon(ci, what, c, r * (0.7 if r < 16.0 else 0.67), col)

## Engraved symbols (tools/gen_frontline_icons.py), so a mechanic always has the same mark.
## Light colours get a dark outline, dark ones (ink on parchment, shadows) do not.
static func icon(ci: CanvasItem, what: String, c: Vector2, r: float, col: Color) -> void:
	_sprite(ci, what, c, r, col)

static func _sprite(ci: CanvasItem, what: String, c: Vector2, r: float, col: Color) -> void:
	if col.get_luminance() < 0.45:
		_cell(ci, what, 1, c, r, col)
	else:
		_cell(ci, what, 0, c, r, col.lightened(0.12))

## One cell of the icon sheets. The sheets come in many sizes and the closest is drawn, so
## icons stay sharp without mipmaps, whatever filter the canvas item uses.
static func _cell(ci: CanvasItem, what: String, ink: int, c: Vector2, r: float, col: Color) -> void:
	if _icon_at.is_empty():
		for n in ICONS + PARTS:
			_icon_at[n] = _icon_at.size() * 2
	if not _icon_at.has(what) or col.a <= 0.0 or r <= 0.0:
		return
	var half := r * 1.28
	var px := half * 2.0 * ci.get_global_transform_with_canvas().get_scale().x * ci.get_viewport().get_final_transform().get_scale().x
	# Below about 34 pixels the fine lines of the bevelled design close up.
	var bold := r <= 10.0 or px < 34.0
	var sizes := BOLD_SIZES if bold else FINE_SIZES
	var i := 0
	while i < sizes.size() - 1 and sizes[i] < px * 0.96:
		i += 1
	var s := sizes[i]
	var key := s if bold else -s
	if not _icon_sheets.has(key):
		_icon_sheets[key] = load("res://assets/frontline/icons/%s_%d.png" % ["bold" if bold else "fine", s])
	var at := int(_icon_at[what]) + ink
	ci.draw_texture_rect_region(_icon_sheets[key], Rect2(c - Vector2(half, half), Vector2(half, half) * 2.0),
		Rect2(Vector2(at % ICON_COLS, floori(float(at) / ICON_COLS)) * s, Vector2(s, s)), col)

static func draw_round_rect(ci: CanvasItem, rect: Rect2, col: Color, radius: float = 8.0,
		border_col: Color = Color.TRANSPARENT, border_w: float = 0.0) -> void:
	var r := int(radius)
	var bw := int(border_w)
	var key := Vector4i(col.to_rgba32(), border_col.to_rgba32(), r, bw)
	var sb: StyleBoxFlat = _box_cache.get(key)
	if sb == null:
		if _box_cache.size() > 768:
			_box_cache.clear()
		sb = StyleBoxFlat.new()
		sb.bg_color = col
		sb.set_corner_radius_all(r)
		sb.anti_aliasing = true
		if bw > 0 and border_col.a > 0.0:
			sb.border_color = border_col
			sb.set_border_width_all(bw)
		_box_cache[key] = sb
	ci.draw_style_box(sb, rect)

static func keyword_color(kw: String) -> Color:
	if kw in ["STRIKE", "SCORCH", "EXPLODE", "TURRET", "DRAIN", "SACRIFICE", "DUEL"]:
		return DMG_COL
	if kw in ["SHIELD", "CLEAR", "TIDE", "SNARE"]:
		return ENERGY
	if kw in ["RALLY", "SWARM", "GROWS", "BOOST", "HATCH", "REST", "ECHO", "MERGE"]:
		return BUFF_COL
	if kw in ["KEEP", "REVIVE", "QUICK", "REBORN", "GUARD", "BELL", "SWAP"]:
		return Color("#b57600")
	return Color("#5b4299")

## Compact, always-distinguishable board label (never truncates two cards to "Flame"!).
static func board_label(card_id: int) -> String:
	if card_id >= FrontCards.UP:
		return board_label(FrontCards.base(card_id)) + "+"
	match card_id:
		FrontCards.C_BREACHER: return "F. Squire"
		FrontCards.C_BARREL: return "Fire Imp"
		FrontCards.C_SHOTGUNNER: return "Sun Knight"
		FrontCards.C_FLAK_TURRET: return "F. Tower"
		FrontCards.C_DEMOLITIONIST: return "Pyro"
		FrontCards.C_ROCKET_TROOPER: return "Sun Dragon"
		FrontCards.C_RECON_DRONE: return "Raven Spy"
		FrontCards.C_JAMMER: return "Rune Guard"
		FrontCards.C_LASER_SNIPER: return "Frost Mage"
		FrontCards.C_HOLO_DECOY: return "Ice Decoy"
		FrontCards.C_SPOTTER: return "Hexer"
		FrontCards.C_GHOST_OP: return "Phantom"
		FrontCards.C_SMG_RUNNER: return "Wolf Pup"
		FrontCards.C_JUMP_SQUAD: return "Twin Scout"
		FrontCards.C_FIELD_MEDIC: return "Healer"
		FrontCards.C_SUPPLY_CRATE: return "Acorns"
		FrontCards.C_BURST_TROOPER: return "Briar Ent"
		FrontCards.C_SQUAD_CAPTAIN: return "Pack Alpha"
		FrontCards.C_HILL_COMMANDER: return "Archdruid"
		FrontCards.C_RIOT_GUARD: return "Shielder"
		FrontCards.C_BUNKER_WALL: return "Stone Keep"
		FrontCards.C_ARMOR_TECH: return "Armorer"
		FrontCards.C_HEAVY_GUNNER: return "R. Guard"
		FrontCards.C_JUGGERNAUT: return "Star Titan"
		FrontCards.C_AEGIS_CORE: return "Crown Relic"
		FrontCards.C_DRUMMER: return "Drummer"
		FrontCards.C_PRIEST: return "E. Priest"
		FrontCards.C_MIRROR: return "Mirror"
		FrontCards.C_THIEF: return "T. Thief"
		FrontCards.C_COLOSSUS: return "Colossus"
		FrontCards.C_SENTINEL: return "Sentinel"
		FrontCards.C_KEEPER: return "F. Keeper"
		FrontCards.C_TROOPER_TOKEN: return "Sprout"
	return str(FrontCards.get_card(card_id).get("name", "?")).left(10)

## Draws a collectible illustrated parchment card centered at `center`.
static func draw_card(ci: CanvasItem, card_id: int, center: Vector2, sc: float = 1.0,
		selected: bool = false, affordable: bool = true, glow: bool = false) -> void:
	var d := FrontCards.get_card(card_id)
	if d.is_empty():
		return
	var w := CARD_W * sc
	var h := CARD_H * sc
	var rect := Rect2(center - Vector2(w * 0.5, h * 0.5), Vector2(w, h))
	var f := int(d.faction)
	var fcol := FrontCards.faction_color(f)
	var flight := FrontCards.faction_light(f)
	var fdark := FrontCards.faction_dark(f)
	var is_ace := bool(d.ace)
	var face: Texture2D = FrontFaces.cards.get(card_id)
	if face != null:
		draw_round_rect(ci, Rect2(rect.position + Vector2(3, 8) * sc, rect.size), Color(0, 0, 0, 0.45), 11 * sc)
		if selected or glow:
			draw_round_rect(ci, rect.grow(4.0 * sc), Color(GOLD_BRIGHT, 0.45 if selected else 0.18), 13 * sc)
		ci.draw_texture_rect(face, rect, false)
		return

	# Outer luminous aura for hovered / selected / Ace cards
	if selected or glow or is_ace:
		var gcol := GOLD_BRIGHT if (selected or is_ace) else Color("#ffe082")
		var ga := 0.45 if selected else (0.28 if is_ace else 0.14)
		draw_round_rect(ci, rect.grow(6.0 * sc), Color(gcol.r, gcol.g, gcol.b, ga), 13 * sc)

	# Deep tabletop drop shadow
	draw_round_rect(ci, Rect2(rect.position + Vector2(3 * sc, 8 * sc), rect.size), Color(0, 0, 0, 0.52), 11 * sc)

	# Forged metallic / carved outer border frame
	var outer_fill := Color("#785212") if is_ace else fdark.darkened(0.45)
	var outer_edge := GOLD_BRIGHT if (selected or is_ace) else fcol.lerp(GOLD, 0.32)
	draw_round_rect(ci, rect, outer_fill, 10 * sc, outer_edge, (2.8 if selected or is_ace else 1.8) * sc)

	# Antique parchment card face texture
	var inner := rect.grow(-4.0 * sc)
	var ptex := tex_parchment()
	if ptex != null:
		ci.draw_texture_rect(ptex, inner, false, Color(1.0, 0.96, 0.86) if is_ace else Color.WHITE)
	else:
		draw_round_rect(ci, inner, PAPER, 7 * sc)
	# Subtle gilded inner trim
	draw_round_rect(ci, inner, Color.TRANSPARENT, 6 * sc,
		GOLD if is_ace else Color(fdark.r, fdark.g, fdark.b, 0.45), (1.6 if is_ace else 1.0) * sc)

	# Painted fantasy card artwork portrait (large, recessed antique gold/iron frame!)
	var art_r := Rect2(rect.position + Vector2(8.5 * sc, 9.5 * sc), Vector2(w - 17.0 * sc, 96.0 * sc))
	draw_round_rect(ci, art_r.grow(1.8 * sc), Color("#26170b"), 4 * sc, GOLD if is_ace else fdark.lerp(GOLD_DARK, 0.4), 1.6 * sc)
	var ctex := tex_card(card_id)
	if ctex != null:
		ci.draw_texture_rect(ctex, art_r, false)
		# Crisp inner bevel shadow around artwork edges
		ci.draw_rect(art_r, Color(0, 0, 0, 0.35), false, maxf(1.0, 1.5 * sc))
	else:
		_draw_illustration(ci, art_r, card_id, f, fcol, flight, fdark, is_ace, sc)

	var font := UiTheme.bold_font()
	var reg := ThemeDB.fallback_font

	# Ornate title ribbon overlapping the bottom of the painting
	var rib_r := Rect2(rect.position + Vector2(5.5 * sc, 97.0 * sc), Vector2(w - 11.0 * sc, 21.5 * sc))
	draw_round_rect(ci, Rect2(rib_r.position + Vector2(0, 2 * sc), rib_r.size), Color(0, 0, 0, 0.35), 5 * sc)
	draw_round_rect(ci, rib_r, Color("#3a2208") if is_ace else fdark.darkened(0.22), 5 * sc,
		GOLD_BRIGHT if is_ace else GOLD.lerp(fcol, 0.4), (1.8 if is_ace else 1.3) * sc)
	ci.draw_string(font, rib_r.position + Vector2(1 * sc, 15.5 * sc), str(d.name),
		HORIZONTAL_ALIGNMENT_CENTER, rib_r.size.x, int(11.6 * sc), Color(0, 0, 0, 0.55))
	ci.draw_string(font, rib_r.position + Vector2(0, 14.5 * sc), str(d.name),
		HORIZONTAL_ALIGNMENT_CENTER, rib_r.size.x, int(11.6 * sc), GOLD_BRIGHT if is_ace else Color.WHITE)

	# Top-left: Sculpted 3D Power Shield OR SPELL / WEATHER crest overlapping artwork corner
	if int(d.kind) == FrontCards.Kind.UNIT:
		var p_pos := rect.position + Vector2(20.0 * sc, 21.0 * sc)
		_draw_shield_badge(ci, p_pos + Vector2(1.5 * sc, 3.0 * sc), 17.5 * sc, Color(0, 0, 0, 0.55), Color.TRANSPARENT, 0.0)
		_draw_shield_badge(ci, p_pos, 17.5 * sc, fcol.darkened(0.08), GOLD_BRIGHT if is_ace else Color("#f7ecd0"), 2.2 * sc)
		ci.draw_string(font, p_pos + Vector2(-13 * sc, 7.2 * sc), str(int(d.power)),
			HORIZONTAL_ALIGNMENT_CENTER, 28 * sc, int(18.0 * sc), Color(0, 0, 0, 0.55))
		ci.draw_string(font, p_pos + Vector2(-14 * sc, 6.2 * sc), str(int(d.power)),
			HORIZONTAL_ALIGNMENT_CENTER, 28 * sc, int(18.0 * sc), Color.WHITE)
	else:
		var tag := "WEATHER" if int(d.kind) == FrontCards.Kind.HEX else "SPELL"
		var pr := Rect2(rect.position + Vector2(7 * sc, 7 * sc), Vector2(56 * sc, 19 * sc))
		draw_round_rect(ci, pr, fdark.darkened(0.1), 5 * sc, GOLD_BRIGHT if is_ace else GOLD, 1.5 * sc)
		ci.draw_string(font, pr.position + Vector2(0, 13.5 * sc), tag,
			HORIZONTAL_ALIGNMENT_CENTER, pr.size.x, int(9.2 * sc), Color.WHITE)

	# Top-right: Compact dark medallion with Row tag + faction suit emblem
	var row_s := "FRONT" if int(d.row) == FrontCards.Row.FRONT else ("BACK" if int(d.row) == FrontCards.Row.BACK else "ANY")
	var top_tag := ("★ " + row_s) if is_ace else row_s
	var tag_w := (58.0 if is_ace else 50.0) * sc
	var tr := Rect2(rect.end.x - tag_w - 7.0 * sc, rect.position.y + 7.5 * sc, tag_w, 17.5 * sc)
	draw_round_rect(ci, tr, Color(0.10, 0.06, 0.04, 0.84), 5 * sc, GOLD if is_ace else Color(0.9, 0.78, 0.5, 0.55), 1.1 * sc)
	ci.draw_string(font, tr.position + Vector2(4 * sc, 12.2 * sc), top_tag,
		HORIZONTAL_ALIGNMENT_LEFT, tr.size.x - 18 * sc, int(8.5 * sc), GOLD_BRIGHT if is_ace else PAPER)
	emblem(ci, f, Vector2(tr.end.x - 9.5 * sc, tr.get_center().y), 5.0 * sc, fcol.lightened(0.15))

	# Color-coded Keyword Pill on lower parchment
	var kws: Array = d.get("keywords", [])
	if not kws.is_empty():
		var kw_s := str(kws[0])
		var kcol := keyword_color(kw_s)
		var pill_w := minf(w - 22 * sc, maxf(58 * sc, float(kw_s.length()) * 7.0 * sc + 14 * sc))
		var pr := Rect2(center.x - pill_w * 0.5, rect.position.y + 123.5 * sc, pill_w, 16 * sc)
		draw_round_rect(ci, pr, kcol, 4 * sc, Color(1, 1, 1, 0.25), 0.8 * sc)
		ci.draw_string(font, pr.position + Vector2(0, 11.8 * sc), kw_s,
			HORIZONTAL_ALIGNMENT_CENTER, pr.size.x, int(9.0 * sc), Color.WHITE)

	# Crisp dark-ink rule text on aged parchment
	var lines := _wrap_text(str(d.desc), 19 if sc >= 0.85 else 16)
	for i in range(mini(3, lines.size())):
		ci.draw_string(reg, rect.position + Vector2(9 * sc, (152.5 + i * 12.6) * sc), lines[i],
			HORIZONTAL_ALIGNMENT_CENTER, w - 18 * sc, int(10.4 * sc), INK)

	if not affordable:
		draw_round_rect(ci, rect, Color(0.08, 0.06, 0.12, 0.36), 10 * sc)

# --- Bespoke Multi-Layered Storybook Card Illustrations ----------------------------------

static func _draw_illustration(ci: CanvasItem, r: Rect2, card_id: int, f: int,
		fcol: Color, flight: Color, fdark: Color, is_ace: bool, sc: float) -> void:
	# 1. Atmospheric 2-band sky & horizon ground tailored per faction
	var sky := flight.lerp(Color.WHITE, 0.25)
	var ground := fcol.lerp(flight, 0.62)
	if is_ace:
		sky = Color("#241736")  # Dramatic twilight sky for Ace cards!
		ground = fdark.darkened(0.15)
	draw_round_rect(ci, r, sky, 6 * sc, GOLD if is_ace else fcol, 1.6 * sc)
	var g_y := r.position.y + r.size.y * 0.66
	ci.draw_rect(Rect2(r.position.x + 2, g_y, r.size.x - 4, r.end.y - g_y - 2), ground)
	# Distant rolling hills / mountains silhouette
	var m_col := fdark.lerp(sky, 0.55) if not is_ace else fcol.darkened(0.45)
	var m_pts := PackedVector2Array([
		Vector2(r.position.x + 2, g_y),
		Vector2(r.position.x + r.size.x * 0.24, g_y - r.size.y * 0.22),
		Vector2(r.position.x + r.size.x * 0.48, g_y - r.size.y * 0.08),
		Vector2(r.position.x + r.size.x * 0.76, g_y - r.size.y * 0.26),
		Vector2(r.end.x - 2, g_y),
	])
	ci.draw_colored_polygon(m_pts, m_col)
	# Soft celestial sun/moon halo behind the foreground subject
	var c := r.get_center()
	var rad := minf(r.size.x, r.size.y) * 0.42
	ci.draw_circle(c + Vector2(0, -rad * 0.12), rad * 0.85, Color(1, 0.96, 0.82, 0.38 if is_ace else 0.55))

	# 2. Unique foreground illustration per card_id!
	var hi := Color.WHITE
	match FrontCards.base(card_id):
		FrontCards.C_BREACHER:  # Flame Squire: squire helmet + angled flame shortsword
			ci.draw_circle(c + Vector2(-rad * 0.35, -rad * 0.12), rad * 0.34, fdark)
			ci.draw_rect(Rect2(c + Vector2(-rad * 0.55, -rad * 0.2), Vector2(rad * 0.4, rad * 0.12)), GOLD)
			_draw_angled_sword(ci, c + Vector2(rad * 0.22, rad * 0.08), rad * 0.95, 0.35, fcol, GOLD)
		FrontCards.C_BARREL:  # Fire Imp: mischievous horned flame goblin with glowing eyes
			var body := PackedVector2Array([
				c + Vector2(0, -rad * 0.85), c + Vector2(rad * 0.55, 0),
				c + Vector2(rad * 0.45, rad * 0.72), c + Vector2(-rad * 0.45, rad * 0.72), c + Vector2(-rad * 0.55, 0),
			])
			ci.draw_colored_polygon(body, fcol)
			# Imp horns
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-rad * 0.32, -rad * 0.35), c + Vector2(-rad * 0.65, -rad * 0.82), c + Vector2(-rad * 0.1, -rad * 0.5)]), fdark)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(rad * 0.32, -rad * 0.35), c + Vector2(rad * 0.65, -rad * 0.82), c + Vector2(rad * 0.1, -rad * 0.5)]), fdark)
			ci.draw_circle(c + Vector2(-rad * 0.18, -rad * 0.05), rad * 0.13, GOLD_BRIGHT)
			ci.draw_circle(c + Vector2(rad * 0.18, -rad * 0.05), rad * 0.13, GOLD_BRIGHT)
		FrontCards.C_SHOTGUNNER:  # Sun Knight: plumed greathelm + twin sun-crest shield & greatsword
			_draw_shield_badge(ci, c + Vector2(-rad * 0.32, rad * 0.18), rad * 0.58, fcol, GOLD, 2.0 * sc)
			ci.draw_circle(c + Vector2(0, -rad * 0.36), rad * 0.35, fdark)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -rad * 0.7), c + Vector2(rad * 0.35, -rad * 0.95), c + Vector2(rad * 0.15, -rad * 0.55)]), GOLD)
			_draw_angled_sword(ci, c + Vector2(rad * 0.42, 0), rad * 1.0, 0.22, hi, GOLD)
		FrontCards.C_FRAG:  # Fireball: blazing meteor comet streaking diagonally with sparks
			ci.draw_colored_polygon(PackedVector2Array([
				c + Vector2(-rad * 1.0, -rad * 0.65), c + Vector2(rad * 0.35, -rad * 0.15),
				c + Vector2(rad * 0.1, rad * 0.45),
			]), GOLD)
			ci.draw_circle(c + Vector2(rad * 0.22, rad * 0.12), rad * 0.55, fcol)
			ci.draw_circle(c + Vector2(rad * 0.25, rad * 0.12), rad * 0.32, GOLD_BRIGHT)
			ci.draw_circle(c + Vector2(rad * 0.25, rad * 0.12), rad * 0.16, hi)
		FrontCards.C_FLAK_TURRET:  # Flame Tower: crenellated stone brazier tower with burning cauldron
			ci.draw_rect(Rect2(c + Vector2(-rad * 0.46, -rad * 0.22), Vector2(rad * 0.92, rad * 1.05)), fdark)
			ci.draw_rect(Rect2(c + Vector2(-rad * 0.58, -rad * 0.38), Vector2(rad * 1.16, rad * 0.22)), fcol)
			_draw_flame(ci, c + Vector2(0, -rad * 0.58), rad * 0.48, fcol, GOLD_BRIGHT)
			ci.draw_rect(Rect2(c + Vector2(-rad * 0.14, rad * 0.28), Vector2(rad * 0.28, rad * 0.54)), INK)
		FrontCards.C_NAPALM:  # Wildfire: wall of three roaring flames across the horizon
			_draw_flame(ci, c + Vector2(-rad * 0.62, rad * 0.15), rad * 0.58, fcol, GOLD)
			_draw_flame(ci, c + Vector2(0, -rad * 0.05), rad * 0.8, fcol, GOLD_BRIGHT)
			_draw_flame(ci, c + Vector2(rad * 0.62, rad * 0.18), rad * 0.54, fcol, GOLD)
		FrontCards.C_DEMOLITIONIST:  # Pyromancer: pointed wizard hat + glowing fire orb on staff
			var hat := PackedVector2Array([c + Vector2(-rad * 0.1, -rad * 0.95), c + Vector2(rad * 0.45, rad * 0.25), c + Vector2(-rad * 0.65, rad * 0.25)])
			ci.draw_colored_polygon(hat, fdark)
			ci.draw_rect(Rect2(c + Vector2(-rad * 0.8, rad * 0.2), Vector2(rad * 1.4, rad * 0.18)), fcol)
			ci.draw_line(c + Vector2(rad * 0.58, -rad * 0.5), c + Vector2(rad * 0.58, rad * 0.8), WOOD, 3.0 * sc)
			ci.draw_circle(c + Vector2(rad * 0.58, -rad * 0.55), rad * 0.3, GOLD_BRIGHT)
			ci.draw_circle(c + Vector2(rad * 0.58, -rad * 0.55), rad * 0.16, fcol)
		FrontCards.C_ROCKET_TROOPER:  # Sun Dragon (Ace): spread scarlet dragon wings, horned head & fire breath
			var wings := PackedVector2Array([
				c + Vector2(-rad * 1.15, -rad * 0.55), c + Vector2(-rad * 0.32, -rad * 0.12),
				c + Vector2(0, -rad * 0.82), c + Vector2(rad * 0.32, -rad * 0.12),
				c + Vector2(rad * 1.15, -rad * 0.55), c + Vector2(rad * 0.78, rad * 0.45),
				c + Vector2(0, rad * 0.82), c + Vector2(-rad * 0.78, rad * 0.45),
			])
			ci.draw_colored_polygon(wings, fcol)
			ci.draw_polyline(wings, GOLD, 1.8 * sc)
			ci.draw_circle(c + Vector2(0, -rad * 0.18), rad * 0.24, GOLD_BRIGHT)
			ci.draw_circle(c + Vector2(0, -rad * 0.18), rad * 0.1, fdark)
		FrontCards.C_OVERCHARGE:  # Solar Fury (Ace): blazing sun burst + golden lightning bolt
			for i in range(8):
				var a := float(i) * TAU / 8.0
				ci.draw_line(c, c + Vector2(cos(a), sin(a)) * rad * 0.98, GOLD, 2.4 * sc)
			_draw_bolt(ci, c, rad * 0.88, GOLD_BRIGHT, fcol)

		FrontCards.C_RECON_DRONE:  # Raven Spy: swooping dark sapphire raven with golden scroll & eye
			var bird := PackedVector2Array([
				c + Vector2(-rad * 1.1, -rad * 0.35), c + Vector2(-rad * 0.28, -rad * 0.58),
				c + Vector2(0, -rad * 0.18), c + Vector2(rad * 0.28, -rad * 0.58),
				c + Vector2(rad * 1.1, -rad * 0.35), c + Vector2(rad * 0.4, rad * 0.38),
				c + Vector2(0, rad * 0.78), c + Vector2(-rad * 0.4, rad * 0.38),
			])
			ci.draw_colored_polygon(bird, fdark)
			ci.draw_circle(c + Vector2(0, -rad * 0.1), rad * 0.16, GOLD_BRIGHT)
		FrontCards.C_JAMMER:  # Rune Guard: glowing concentric rune barrier + crystal core
			ci.draw_arc(c, rad * 0.82, 0, TAU, 24, fcol, 3.0 * sc)
			ci.draw_arc(c, rad * 0.52, 0, TAU, 18, ENERGY_LIGHT, 2.2 * sc)
			_draw_gem(ci, c, rad * 0.36, ENERGY_LIGHT, hi, 1.6 * sc)
		FrontCards.C_LASER_SNIPER:  # Frost Mage: hooded ice mage + spinning snowflake spell
			var cloak := PackedVector2Array([c + Vector2(0, -rad * 0.85), c + Vector2(rad * 0.55, rad * 0.78), c + Vector2(-rad * 0.55, rad * 0.78)])
			ci.draw_colored_polygon(cloak, fdark)
			ci.draw_circle(c + Vector2(0, -rad * 0.32), rad * 0.26, ENERGY_LIGHT)
			_draw_snowflake(ci, c + Vector2(rad * 0.58, -rad * 0.28), rad * 0.36, hi, fcol)
		FrontCards.C_TELEPORTER:  # Frostbolt: razor ice lance streaking across icy rings
			var lance := PackedVector2Array([
				c + Vector2(-rad * 0.95, rad * 0.55), c + Vector2(rad * 0.95, -rad * 0.65),
				c + Vector2(rad * 0.25, rad * 0.2), c + Vector2(-rad * 0.55, rad * 0.72),
			])
			ci.draw_colored_polygon(lance, ENERGY_LIGHT)
			ci.draw_polyline(lance, hi, 1.8 * sc)
			ci.draw_circle(c + Vector2(rad * 0.72, -rad * 0.48), rad * 0.22, hi)
		FrontCards.C_EMP_PULSE:  # Blizzard: big crystalline snowflake + swirling frost dots
			_draw_snowflake(ci, c, rad * 0.85, fcol, hi)
			for off in [Vector2(-rad * 0.8, -rad * 0.5), Vector2(rad * 0.82, -rad * 0.4), Vector2(-rad * 0.7, rad * 0.55), Vector2(rad * 0.75, rad * 0.5)]:
				ci.draw_circle(c + off, 2.8 * sc, hi)
		FrontCards.C_HOLO_DECOY:  # Ice Decoy: crystalline ice golem figure
			_draw_gem(ci, c + Vector2(0, rad * 0.18), rad * 0.62, ENERGY_LIGHT, fcol, 2.0 * sc)
			_draw_gem(ci, c + Vector2(0, -rad * 0.52), rad * 0.32, hi, fcol, 1.8 * sc)
		FrontCards.C_SPOTTER:  # Hexer: glowing mystic third eye with crimson iris
			var eye := PackedVector2Array([
				c + Vector2(-rad * 0.95, 0), c + Vector2(0, -rad * 0.58),
				c + Vector2(rad * 0.95, 0), c + Vector2(0, rad * 0.58),
			])
			ci.draw_colored_polygon(eye, hi)
			ci.draw_polyline(eye, fdark, 2.2 * sc)
			ci.draw_circle(c, rad * 0.34, fcol)
			ci.draw_circle(c, rad * 0.16, MARK_COL)
		FrontCards.C_BLACKOUT:  # Eclipse (Ace): golden solar corona behind obsidian moon
			ci.draw_circle(c, rad * 0.82, GOLD)
			ci.draw_circle(c + Vector2(rad * 0.12, -rad * 0.06), rad * 0.66, Color("#151026"))
			ci.draw_arc(c, rad * 0.86, 0, TAU, 24, GOLD_BRIGHT, 2.0 * sc)
		FrontCards.C_GHOST_OP:  # Phantom (Ace): spectral hooded cloak & glowing cyan eyes
			var ghost := PackedVector2Array([
				c + Vector2(0, -rad * 0.92), c + Vector2(rad * 0.65, -rad * 0.1),
				c + Vector2(rad * 0.55, rad * 0.82), c + Vector2(rad * 0.2, rad * 0.55),
				c + Vector2(0, rad * 0.88), c + Vector2(-rad * 0.2, rad * 0.55),
				c + Vector2(-rad * 0.55, rad * 0.82), c + Vector2(-rad * 0.65, -rad * 0.1),
			])
			ci.draw_colored_polygon(ghost, ENERGY_LIGHT)
			ci.draw_circle(c + Vector2(-rad * 0.2, -rad * 0.22), rad * 0.12, INK)
			ci.draw_circle(c + Vector2(rad * 0.2, -rad * 0.22), rad * 0.12, INK)

		FrontCards.C_SMG_RUNNER:  # Wolf Pup: alert emerald forest wolf head with bright gold eyes
			_draw_wolf(ci, c, rad * 0.88, fcol, fdark, GOLD_BRIGHT)
		FrontCards.C_JUMP_SQUAD:  # Twin Scouts: two paired wolf/fox silhouettes side by side
			_draw_wolf(ci, c + Vector2(-rad * 0.45, rad * 0.08), rad * 0.56, fcol, fdark, GOLD_BRIGHT)
			_draw_wolf(ci, c + Vector2(rad * 0.45, -rad * 0.06), rad * 0.56, fdark, INK, GOLD_BRIGHT)
		FrontCards.C_FIELD_MEDIC:  # Grove Healer: glowing chalice/leaf cross aura
			ci.draw_circle(c, rad * 0.72, fcol)
			ci.draw_rect(Rect2(c + Vector2(-rad * 0.18, -rad * 0.52), Vector2(rad * 0.36, rad * 1.04)), hi)
			ci.draw_rect(Rect2(c + Vector2(-rad * 0.52, -rad * 0.18), Vector2(rad * 1.04, rad * 0.36)), hi)
		FrontCards.C_SUPPLY_CRATE:  # Acorn Cache: golden acorn with leafy cap
			ci.draw_circle(c + Vector2(0, rad * 0.18), rad * 0.54, Color("#c98a2c"))
			ci.draw_arc(c + Vector2(0, -rad * 0.12), rad * 0.58, PI, TAU, 16, WOOD, 8.0 * sc)
			ci.draw_line(c + Vector2(0, -rad * 0.55), c + Vector2(rad * 0.15, -rad * 0.88), WOOD, 3.0 * sc)
		FrontCards.C_BURST_TROOPER:  # Briar Ent: ancient treant trunk with leafy crown & glowing eyes
			ci.draw_rect(Rect2(c + Vector2(-rad * 0.28, -rad * 0.1), Vector2(rad * 0.56, rad * 0.92)), WOOD)
			ci.draw_circle(c + Vector2(0, -rad * 0.38), rad * 0.56, fcol)
			ci.draw_circle(c + Vector2(-rad * 0.38, -rad * 0.18), rad * 0.36, fdark)
			ci.draw_circle(c + Vector2(rad * 0.38, -rad * 0.18), rad * 0.36, fdark)
			ci.draw_circle(c + Vector2(-rad * 0.12, rad * 0.18), rad * 0.09, GOLD_BRIGHT)
			ci.draw_circle(c + Vector2(rad * 0.12, rad * 0.18), rad * 0.09, GOLD_BRIGHT)
		FrontCards.C_HASTE_PAD:  # Wild Bloom: blossoming emerald petals & golden center
			for i in range(6):
				var a := float(i) * TAU / 6.0
				ci.draw_circle(c + Vector2(cos(a), sin(a)) * rad * 0.42, rad * 0.32, fcol)
			ci.draw_circle(c, rad * 0.28, GOLD_BRIGHT)
		FrontCards.C_SQUAD_CAPTAIN:  # Pack Alpha: crowned dire wolf
			_draw_wolf(ci, c + Vector2(0, rad * 0.12), rad * 0.78, fdark, INK, GOLD_BRIGHT)
			_draw_crown(ci, c + Vector2(0, -rad * 0.55), rad * 0.45, GOLD, GOLD_DARK)
		FrontCards.C_DROP_POD:  # Stampede (Ace): three charging silhouettes in a V formation
			_draw_wolf(ci, c + Vector2(-rad * 0.65, rad * 0.2), rad * 0.46, fcol, fdark, GOLD)
			_draw_wolf(ci, c + Vector2(rad * 0.65, rad * 0.2), rad * 0.46, fcol, fdark, GOLD)
			_draw_wolf(ci, c + Vector2(0, -rad * 0.12), rad * 0.58, GOLD_BRIGHT, fdark, INK)
		FrontCards.C_HILL_COMMANDER:  # Archdruid (Ace): antlered hooded druid with golden sun staff
			var cloak := PackedVector2Array([c + Vector2(0, -rad * 0.65), c + Vector2(rad * 0.52, rad * 0.82), c + Vector2(-rad * 0.52, rad * 0.82)])
			ci.draw_colored_polygon(cloak, fcol)
			# Antlers
			ci.draw_line(c + Vector2(-rad * 0.18, -rad * 0.55), c + Vector2(-rad * 0.62, -rad * 0.98), GOLD, 2.6 * sc)
			ci.draw_line(c + Vector2(rad * 0.18, -rad * 0.55), c + Vector2(rad * 0.62, -rad * 0.98), GOLD, 2.6 * sc)
			ci.draw_circle(c + Vector2(0, -rad * 0.35), rad * 0.22, GOLD_BRIGHT)

		FrontCards.C_RIOT_GUARD:  # Shieldbearer: gleaming kite shield with golden cross
			_draw_shield_badge(ci, c, rad * 0.9, fcol, GOLD_BRIGHT, 2.4 * sc)
			ci.draw_line(c + Vector2(0, -rad * 0.52), c + Vector2(0, rad * 0.58), hi, 3.0 * sc)
			ci.draw_line(c + Vector2(-rad * 0.42, -rad * 0.08), c + Vector2(rad * 0.42, -rad * 0.08), hi, 3.0 * sc)
		FrontCards.C_BUNKER_WALL:  # Stone Keep: twin-turret castle fortress with banners
			ci.draw_rect(Rect2(c + Vector2(-rad * 0.72, -rad * 0.15), Vector2(rad * 1.44, rad * 0.98)), fdark)
			ci.draw_rect(Rect2(c + Vector2(-rad * 0.78, -rad * 0.62), Vector2(rad * 0.42, rad * 1.45)), fcol)
			ci.draw_rect(Rect2(c + Vector2(rad * 0.36, -rad * 0.62), Vector2(rad * 0.42, rad * 1.45)), fcol)
			ci.draw_rect(Rect2(c + Vector2(-rad * 0.2, rad * 0.22), Vector2(rad * 0.4, rad * 0.6)), INK)
		FrontCards.C_ARMOR_TECH:  # Armorer: anvil & forged hammer + spark star
			ci.draw_rect(Rect2(c + Vector2(-rad * 0.68, rad * 0.15), Vector2(rad * 1.36, rad * 0.36)), INK)
			ci.draw_rect(Rect2(c + Vector2(-rad * 0.32, rad * 0.48), Vector2(rad * 0.64, rad * 0.32)), INK)
			ci.draw_line(c + Vector2(-rad * 0.2, -rad * 0.6), c + Vector2(rad * 0.45, rad * 0.05), WOOD, 3.2 * sc)
			ci.draw_rect(Rect2(c + Vector2(-rad * 0.42, -rad * 0.75), Vector2(rad * 0.5, rad * 0.3)), fcol)
			_draw_star(ci, c + Vector2(-rad * 0.35, -rad * 0.1), rad * 0.26, GOLD_BRIGHT, fdark)
		FrontCards.C_BOUNTY:  # Royal Scorch: blazing golden crown engulfed in crimson fire
			_draw_flame(ci, c, rad * 0.9, DMG_COL, GOLD_BRIGHT)
			_draw_crown(ci, c + Vector2(0, rad * 0.18), rad * 0.55, GOLD_BRIGHT, fdark)
		FrontCards.C_REPAIR_BAY:  # Resurrect: radiant golden starbeam rising from the ground
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-rad * 0.4, rad * 0.85), c + Vector2(0, -rad * 0.95), c + Vector2(rad * 0.4, rad * 0.85)]), GOLD_BRIGHT)
			_draw_star(ci, c + Vector2(0, -rad * 0.15), rad * 0.62, hi, fcol)
		FrontCards.C_HEAVY_GUNNER:  # Royal Guard: halberd + golden tower shield
			_draw_shield_badge(ci, c + Vector2(-rad * 0.22, rad * 0.08), rad * 0.75, fcol, hi, 2.0 * sc)
			_draw_angled_sword(ci, c + Vector2(rad * 0.42, -rad * 0.06), rad * 1.0, 0.15, hi, GOLD)
		FrontCards.C_FORTIFY:  # Sanctuary: glowing golden archway & star
			ci.draw_arc(c + Vector2(0, rad * 0.25), rad * 0.78, PI, TAU, 20, GOLD, 4.0 * sc)
			_draw_star(ci, c + Vector2(0, -rad * 0.05), rad * 0.52, GOLD_BRIGHT, fdark)
		FrontCards.C_JUGGERNAUT:  # Star Titan (Ace): colossal armored golden knight + star halo
			_draw_star(ci, c + Vector2(0, -rad * 0.25), rad * 0.92, GOLD, fdark)
			_draw_shield_badge(ci, c + Vector2(0, rad * 0.14), rad * 0.68, fcol, hi, 2.4 * sc)
			ci.draw_circle(c + Vector2(0, -rad * 0.42), rad * 0.26, hi)
		FrontCards.C_AEGIS_CORE:  # Crown Relic (Ace): floating jeweled royal crown on glowing pedestal
			_draw_crown(ci, c + Vector2(0, -rad * 0.1), rad * 0.82, GOLD_BRIGHT, fdark)
			ci.draw_circle(c + Vector2(0, -rad * 0.02), rad * 0.14, DMG_COL)
			ci.draw_circle(c + Vector2(-rad * 0.36, rad * 0.06), rad * 0.1, ENERGY_LIGHT)
			ci.draw_circle(c + Vector2(rad * 0.36, rad * 0.06), rad * 0.1, BUFF_COL)
		_:  # Sprout token
			var lf := PackedVector2Array([
				c + Vector2(0, -rad * 0.82), c + Vector2(rad * 0.58, -rad * 0.12),
				c + Vector2(rad * 0.38, rad * 0.5), c + Vector2(0, rad * 0.72),
				c + Vector2(-rad * 0.38, rad * 0.5), c + Vector2(-rad * 0.58, -rad * 0.12),
			])
			ci.draw_colored_polygon(lf, fcol)
			ci.draw_line(c + Vector2(0, -rad * 0.45), c + Vector2(0, rad * 0.85), fdark, 2.2 * sc)

# --- Reusable Illustration Primitives ----------------------------------------------------

static func _draw_angled_sword(ci: CanvasItem, c: Vector2, r: float, ang: float, blade_col: Color, hilt_col: Color) -> void:
	var up := Vector2(sin(ang), -cos(ang))
	var right := Vector2(cos(ang), sin(ang))
	var pts := PackedVector2Array([
		c - up * r * 0.35 - right * r * 0.13,
		c + up * r * 0.75 - right * r * 0.11,
		c + up * r * 1.0,
		c + up * r * 0.75 + right * r * 0.11,
		c - up * r * 0.35 + right * r * 0.13,
	])
	ci.draw_colored_polygon(pts, blade_col)
	ci.draw_line(c - up * r * 0.35 - right * r * 0.42, c - up * r * 0.35 + right * r * 0.42, hilt_col, 3.2)
	ci.draw_line(c - up * r * 0.35, c - up * r * 0.72, WOOD, 3.0)
	ci.draw_circle(c - up * r * 0.75, r * 0.14, hilt_col)

static func _draw_flame(ci: CanvasItem, c: Vector2, r: float, outer_col: Color, inner_col: Color) -> void:
	var outer := PackedVector2Array([
		c + Vector2(0, -r), c + Vector2(r * 0.62, -r * 0.08),
		c + Vector2(r * 0.5, r * 0.68), c + Vector2(0, r * 0.88),
		c + Vector2(-r * 0.5, r * 0.68), c + Vector2(-r * 0.62, -r * 0.08),
	])
	ci.draw_colored_polygon(outer, outer_col)
	var inner := PackedVector2Array([
		c + Vector2(0, -r * 0.45), c + Vector2(r * 0.32, r * 0.2),
		c + Vector2(0, r * 0.68), c + Vector2(-r * 0.32, r * 0.2),
	])
	ci.draw_colored_polygon(inner, inner_col)

static func _draw_snowflake(ci: CanvasItem, c: Vector2, r: float, col: Color, hi: Color) -> void:
	for i in range(3):
		var a := float(i) * PI / 3.0
		var v := Vector2(cos(a), sin(a)) * r
		ci.draw_line(c - v, c + v, col, 3.0)
	ci.draw_circle(c, r * 0.28, hi)

static func _draw_wolf(ci: CanvasItem, c: Vector2, r: float, col: Color, dark: Color, eye_col: Color) -> void:
	var head := PackedVector2Array([
		c + Vector2(-r * 0.72, -r * 0.82), c + Vector2(-r * 0.2, -r * 0.38),
		c + Vector2(r * 0.2, -r * 0.38), c + Vector2(r * 0.72, -r * 0.82),
		c + Vector2(r * 0.66, r * 0.22), c + Vector2(0, r * 0.88), c + Vector2(-r * 0.66, r * 0.22),
	])
	ci.draw_colored_polygon(head, col)
	ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 0.25, r * 0.22), c + Vector2(r * 0.25, r * 0.22), c + Vector2(0, r * 0.72)]), dark)
	ci.draw_circle(c + Vector2(-r * 0.25, -r * 0.04), r * 0.13, eye_col)
	ci.draw_circle(c + Vector2(r * 0.25, -r * 0.04), r * 0.13, eye_col)

static func _draw_crown(ci: CanvasItem, c: Vector2, r: float, fill: Color, stroke: Color) -> void:
	var pts := PackedVector2Array([
		c + Vector2(-r * 0.85, r * 0.55), c + Vector2(-r * 0.85, -r * 0.35),
		c + Vector2(-r * 0.32, r * 0.12), c + Vector2(0, -r * 0.82),
		c + Vector2(r * 0.32, r * 0.12), c + Vector2(r * 0.85, -r * 0.35),
		c + Vector2(r * 0.85, r * 0.55),
	])
	ci.draw_colored_polygon(pts, fill)
	pts.append(pts[0])
	ci.draw_polyline(pts, stroke, 2.0)

static func _draw_star(ci: CanvasItem, c: Vector2, r: float, fill: Color, stroke: Color) -> void:
	var pts := PackedVector2Array()
	for i in range(10):
		var a := -PI * 0.5 + float(i) * PI / 5.0
		var rad := r * (1.0 if i % 2 == 0 else 0.44)
		pts.append(c + Vector2(cos(a), sin(a)) * rad)
	ci.draw_colored_polygon(pts, fill)
	pts.append(pts[0])
	ci.draw_polyline(pts, stroke, 1.5)

static func _draw_bolt(ci: CanvasItem, c: Vector2, r: float, fill: Color, stroke: Color) -> void:
	var pts := PackedVector2Array([
		c + Vector2(r * 0.22, -r), c + Vector2(-r * 0.52, r * 0.08),
		c + Vector2(r * 0.08, r * 0.08), c + Vector2(-r * 0.22, r),
		c + Vector2(r * 0.52, -r * 0.08), c + Vector2(-r * 0.08, -r * 0.08),
	])
	ci.draw_colored_polygon(pts, fill)
	pts.append(pts[0])
	ci.draw_polyline(pts, stroke, 2.0)

static func _draw_gem(ci: CanvasItem, c: Vector2, r: float, fill: Color, stroke: Color, bw: float) -> void:
	var pts := PackedVector2Array([
		c + Vector2(0, -r), c + Vector2(r * 0.82, -r * 0.35),
		c + Vector2(r * 0.82, r * 0.35), c + Vector2(0, r),
		c + Vector2(-r * 0.82, r * 0.35), c + Vector2(-r * 0.82, -r * 0.35),
	])
	ci.draw_colored_polygon(pts, fill)
	pts.append(pts[0])
	ci.draw_polyline(pts, stroke, bw)

static func _draw_shield_badge(ci: CanvasItem, c: Vector2, r: float, fill: Color, stroke: Color, bw: float) -> void:
	var pts := PackedVector2Array([
		c + Vector2(-r * 0.82, -r * 0.72),
		c + Vector2(r * 0.82, -r * 0.72),
		c + Vector2(r * 0.78, r * 0.25),
		c + Vector2(0, r * 0.95),
		c + Vector2(-r * 0.78, r * 0.25),
	])
	ci.draw_colored_polygon(pts, fill)
	if bw > 0.0 and stroke.a > 0.0:
		pts.append(pts[0])
		ci.draw_polyline(pts, stroke, bw)

static func _wrap_text(text: String, max_chars: int) -> Array[String]:
	var words := text.split(" ")
	var out: Array[String] = []
	var cur := ""
	for w in words:
		if cur.is_empty():
			cur = w
		elif cur.length() + 1 + w.length() <= max_chars:
			cur += " " + w
		else:
			out.append(cur)
			cur = w
	if not cur.is_empty():
		out.append(cur)
	return out
