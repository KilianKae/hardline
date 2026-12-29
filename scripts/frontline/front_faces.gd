class_name FrontFaces
extends RefCounted
## Card faces, board tokens and power gems, painted once by the GPU into mipmapped textures
## (`front_face.gdshader` for metal and parchment, plain text on top). Every place that
## shows a card uses these, so they all look the same and can be tilted and dissolved.

const SCALE := 3.0
const TOKEN := Vector2(96, 104)
const GEM := Vector2(48, 48)
const BACK := -1

# What fills the socket at a card's top right: front, back and any row, then spells.
const ROW_FILLS: Array[Color] = [Color("#7a3a22"), Color("#2f5470"), Color("#4c4a58")]
const ROW_ICONS: Array[String] = ["blades", "bow", "any"]  # as FrontArt.row_icon
const SPELL_FILL := Color("#9a3cc4")
const KEYWORD_Y := 136.0
const KEYWORD_SIZE := 12
const PALE := Color("#fffaf0")
const TEXT_TOP := 148.0
const TEXT_BOTTOM := 185.5

static var cards := {}    # card id -> Texture2D; BACK - faction for the backs
static var tokens := {}   # card id -> Texture2D
static var gems := {}     # Color (html) -> Texture2D
static var _busy := false

static func ready() -> bool:
	return not cards.is_empty()

static func clear() -> void:
	cards.clear()
	tokens.clear()
	gems.clear()

static func back(faction: int) -> Texture2D:
	return cards.get(BACK - faction)

static func gem(col: Color) -> Texture2D:
	return gems.get(col.to_html())

## Paints everything; `host` only lends its tree, so leaving its scene halfway (a match
## started right from the menu) does not stop the painting. Harmless to call again.
static func bake(host: Node) -> void:
	if ready() or _busy or DisplayServer.get_name() == "headless":
		return
	_busy = true
	var root := host.get_tree().root
	var ids: Array[int] = FrontCards.all_ids()
	ids.append(FrontCards.C_TROOPER_TOKEN)
	var backs: Array[int] = [BACK, BACK - 1, BACK - 2, BACK - 3]
	var size := Vector2(FrontArt.CARD_W, FrontArt.CARD_H)
	var c := await _sheet(root, ids + backs, size, 0, 9)
	var t := await _sheet(root, ids, TOKEN, 1, 10)
	var cols: Array[Color] = [FrontArt.BUFF_COL, FrontArt.DMG_COL]
	for f in range(4):
		cols.append(FrontCards.faction_color(f))
	var g := await _sheet(root, range(cols.size()), GEM, 3, 6, cols)
	cards = c
	tokens = t
	for i: int in g:
		gems[cols[i].to_html()] = g[i]
	_busy = false

## Only the tokens and gems of a few units, for the start screen's picture.
static func sample(host: Node, ids: Array[int]) -> void:
	if ready() or DisplayServer.get_name() == "headless":
		return
	var root := host.get_tree().root  # as in bake()
	var cols: Array[Color] = []
	for id in ids:
		var c := FrontCards.faction_color(int(FrontCards.get_card(id).faction))
		if not cols.has(c):
			cols.append(c)
	var t := await _sheet(root, ids, TOKEN, 1, ids.size())
	var g := await _sheet(root, range(cols.size()), GEM, 3, cols.size(), cols)
	tokens.merge(t)
	for i: int in g:
		if not gems.has(cols[i].to_html()):
			gems[cols[i].to_html()] = g[i]

## Also paints cards that are not in the standard set (upgrades), when they are needed.
static func need(host: Node, ids: Array) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var root := host.get_tree().root  # as in bake()
	while not ready() or _busy:
		await root.get_tree().process_frame
		if not is_instance_valid(host) or not host.is_inside_tree():
			return
	var missing: Array[int] = []
	for id: int in ids:
		if not cards.has(id) and not missing.has(id):
			missing.append(id)
	if missing.is_empty():
		return
	_busy = true
	cards.merge(await _sheet(root, missing, Vector2(FrontArt.CARD_W, FrontArt.CARD_H), 0, 9))
	tokens.merge(await _sheet(root, missing, TOKEN, 1, 10))
	_busy = false

static func _sheet(host: Node, ids: Array, size: Vector2, kind: int, per_row: int, cols: Array[Color] = []) -> Dictionary:
	var cell := Vector2i(size * SCALE)
	var vp := SubViewport.new()
	vp.size = Vector2i(cell.x * mini(per_row, ids.size()), cell.y * ceili(float(ids.size()) / per_row))
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var texts: Array[Control] = []
	for i in range(ids.size()):
		var id := int(ids[i])
		var d := FrontCards.get_card(id) if kind < 3 else {}
		var f := int(d.get("faction", -id - 1 if id < 0 else 0))
		var r := ColorRect.new()
		r.size = size
		r.scale = Vector2.ONE * SCALE
		r.position = Vector2(cell * Vector2i(i % per_row, floori(float(i) / per_row)))
		var m := ShaderMaterial.new()
		m.shader = preload("res://assets/shaders/front_face.gdshader")
		m.set_shader_parameter("kind", 2 if kind == 0 and id < 0 else kind)
		m.set_shader_parameter("px", size)
		m.set_shader_parameter("col", cols[i] if kind == 3 else FrontCards.faction_color(f))
		m.set_shader_parameter("dark", FrontCards.faction_dark(f))
		m.set_shader_parameter("ace", 1.0 if bool(d.get("ace", false)) else 0.0)
		m.set_shader_parameter("special", 1.0 if FrontCards.is_special(id) else 0.0)
		m.set_shader_parameter("has_power", 1.0 if int(d.get("kind", 0)) == FrontCards.Kind.UNIT else 0.0)
		m.set_shader_parameter("faction", f)
		m.set_shader_parameter("sort", clampi(int(d.get("kind", 0)), 0, 2))
		m.set_shader_parameter("sock", _sock_fill(d))
		if kind == 0 and not (d.get("keywords", []) as Array).is_empty():
			m.set_shader_parameter("seal", _seal_color(str(d.keywords[0])))
			m.set_shader_parameter("ribbon", _ribbon_w(str(d.keywords[0])))
		m.set_shader_parameter("art", FrontArt.tex_card(id))
		r.material = m
		vp.add_child(r)
		if kind < 2:
			var text := Control.new()
			text.scale = r.scale
			text.position = r.position
			if d.is_empty():
				text.draw.connect(_back_text.bind(text, f))
			else:
				text.draw.connect(_card_text.bind(text, d) if kind == 0 else _token_text.bind(text, id))
			vp.add_child(text)
			texts.append(text)
	host.add_child.call_deferred(vp)  # the root takes no children while a scene is entering
	await RenderingServer.frame_post_draw
	# The first draw only fills the font's glyph sheet; the letters show from the second on.
	if is_instance_valid(vp):
		for t in texts:
			t.queue_redraw()
	for i in range(2):
		await RenderingServer.frame_post_draw
	var out := {}
	if not is_instance_valid(vp):
		return out
	var img := vp.get_texture().get_image()
	vp.queue_free()
	for i in range(ids.size()):
		var part := img.get_region(Rect2i(cell * Vector2i(i % per_row, floori(float(i) / per_row)), cell))
		part.fix_alpha_edges()
		part.generate_mipmaps()
		out[int(ids[i])] = ImageTexture.create_from_image(part)
	return out

## The weather a card sets (FrontCards.Hex), 0 for none.
static func _hex(d: Dictionary) -> int:
	for op: Dictionary in d.get("ops", []):
		if op.has("hex"):
			return int(op.hex)
	return 0

static func _sock_fill(d: Dictionary) -> Color:
	match int(d.get("kind", FrontCards.Kind.UNIT)):
		FrontCards.Kind.SPELL: return SPELL_FILL
		FrontCards.Kind.HEX: return FrontCards.HEX_COLORS[_hex(d)]
	return ROW_FILLS[clampi(int(d.get("row", 0)), 0, 2)]

## Dark enough for pale letters.
static func _seal_color(kw: String) -> Color:
	var c := FrontArt.keyword_color(kw)
	return c.darkened(0.22 + 0.55 * maxf(0.0, c.get_luminance() - 0.12))

static func _ribbon_w(kw: String) -> float:
	return FrontArt.title_font().get_string_size(kw, HORIZONTAL_ALIGNMENT_LEFT, -1, KEYWORD_SIZE).x + 38.0

## A pale symbol in its bold cut, which FrontArt only picks for small sizes: hand cards are
## painted large and shown small.
static func _inlay(ci: CanvasItem, what: String, c: Vector2, r: float, col := PALE) -> void:
	var k := maxf(1.0, r / 10.0)
	ci.draw_set_transform(c, 0.0, Vector2.ONE * k)
	FrontArt.icon(ci, what, Vector2.ZERO, r / k, col)
	ci.draw_set_transform(Vector2.ZERO)

## The rule text in as few lines as fit, broken so that they are about equally long.
static func _rule_lines(font: Font, s: String, width: float, size: int) -> Array[String]:
	return _even(font, s.split(" "), FrontArt.wrap(font, s, width, size).size(), width, size)[1]

## [unevenness, lines] of the best way to set `words` in `count` lines.
static func _even(font: Font, words: PackedStringArray, count: int, width: float, size: int) -> Array:
	var best: Array = [INF, [] as Array[String]]
	var from := 1 if count > 1 else words.size()
	for n in range(from, words.size() - count + 2):
		var line := " ".join(words.slice(0, n))
		var gap := width - font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		if gap < 0.0 and n > 1:
			break
		var rest: Array = _even(font, words.slice(n), count - 1, width, size) if count > 1 else [0.0, [] as Array[String]]
		var cost := gap * gap + float(rest[0])
		if line.count("(") > line.count(")"):
			cost += 2500.0  # "(max 4)" stays together
		if cost < float(best[0]):
			var lines: Array[String] = [line]
			lines.append_array(rest[1])
			best = [cost, lines]
	return best

static func _card_text(ci: Control, d: Dictionary) -> void:
	var w := FrontArt.CARD_W
	var bold := FrontArt.title_font()
	var ts := FrontArt.fit_size(bold, str(d.name), w - 18.0, 14)
	FrontArt.text(ci, bold, Vector2(3, 114.5 + ts * 0.34), str(d.name), HORIZONTAL_ALIGNMENT_CENTER, w - 6, ts,
		FrontArt.GOLD_BRIGHT if bool(d.ace) else (FrontArt.SPECIAL_BRIGHT if FrontCards.is_special(int(d.id)) else Color("#fff6e2")), 3)
	# Top right: where it goes, or what kind of magic it is.
	var spot := Vector2(w - 21.5, 21.0)
	match int(d.kind):
		FrontCards.Kind.UNIT:
			var power := str(int(d.power))
			var ps := 27 if power.length() < 2 else 22
			FrontArt.text(ci, bold, Vector2(1, 21.5 + ps * 0.345), power, HORIZONTAL_ALIGNMENT_CENTER, 40, ps, Color.WHITE, 6)
			_inlay(ci, ROW_ICONS[clampi(int(d.row), 0, 2)], spot + Vector2(0, 0.2), 11.0)
		FrontCards.Kind.HEX: _inlay(ci, FrontArt.hex_icon(_hex(d)), spot, 11.4)
		_: _inlay(ci, "spell", spot, 10.6)
	var kws: Array = d.keywords
	var top := TEXT_TOP
	if kws.is_empty():
		top -= 14.0
	else:
		var kw := str(kws[0])
		var left := (w - _ribbon_w(kw)) * 0.5
		var hex := _hex(d)
		_inlay(ci, FrontArt.hex_icon(hex) if hex > 0 else FrontArt.keyword_icon(kw), Vector2(left + 6.0, KEYWORD_Y), 7.4)
		FrontArt.text(ci, bold, Vector2(left + 20.0, KEYWORD_Y + 4.2), kw, HORIZONTAL_ALIGNMENT_LEFT, -1, KEYWORD_SIZE, PALE, 3)
	# The rule, in the middle of the parchment that is left.
	var reg := FrontArt.body_font()
	var size := 12
	var lines := _rule_lines(reg, str(d.desc), w - 22.0, size)
	if lines.size() > 3:
		size = 11
		lines = _rule_lines(reg, str(d.desc), w - 20.0, size)
	var gap := minf(13.0, (TEXT_BOTTOM - top) / lines.size())
	var y := (top + TEXT_BOTTOM - gap * lines.size()) * 0.5 + gap * 0.5 + size * 0.30
	for line in lines:
		ci.draw_string(reg, Vector2(8, y), line, HORIZONTAL_ALIGNMENT_CENTER, w - 16.0, size, FrontArt.INK.darkened(0.45))
		y += gap

## The crest in the middle of a card back.
static func _back_text(ci: Control, faction: int) -> void:
	var c := Vector2(FrontArt.CARD_W, FrontArt.CARD_H) * 0.5
	FrontArt.emblem(ci, faction, c, 24.0, FrontArt.GOLD_BRIGHT)

static func _token_text(ci: Control, id: int) -> void:
	var d := FrontCards.get_card(id)
	var s := FrontArt.board_label(id)
	var f := FrontArt.title_font()
	FrontArt.text(ci, f, Vector2(5, TOKEN.y - 10.5), s, HORIZONTAL_ALIGNMENT_CENTER, TOKEN.x - 10,
		FrontArt.fit_size(f, s, TOKEN.x - 17, 12), FrontArt.GOLD_BRIGHT if bool(d.ace) else Color("#fff6e2"), 3)
