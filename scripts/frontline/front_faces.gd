class_name FrontFaces
extends RefCounted
## Card faces, board tokens and power gems, painted once by the GPU into mipmapped textures
## (`front_face.gdshader` for metal and parchment, plain text on top). Every place that
## shows a card uses these, so they all look the same and can be tilted and dissolved.

const SCALE := 3.0
const TOKEN := Vector2(96, 104)
const GEM := Vector2(48, 48)
const BACK := -1

static var cards := {}    # card id -> Texture2D; BACK - faction for the backs
static var tokens := {}   # card id -> Texture2D
static var gems := {}     # Color (html) -> Texture2D
static var _busy := false

static func ready() -> bool:
	return not gems.is_empty()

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
		m.set_shader_parameter("art", FrontArt.tex_card(id))
		r.material = m
		vp.add_child(r)
		if not d.is_empty():
			var text := Control.new()
			text.scale = r.scale
			text.position = r.position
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

static func _card_text(ci: Control, d: Dictionary) -> void:
	var w := FrontArt.CARD_W
	var bold := FrontArt.title_font()
	var ace := bool(d.ace)
	var ts := FrontArt.fit_size(bold, str(d.name), w - 18.0, 14)
	FrontArt.text(ci, bold, Vector2(3, 123.0), str(d.name), HORIZONTAL_ALIGNMENT_CENTER, w - 6, ts,
		FrontArt.GOLD_BRIGHT if ace else (FrontArt.SPECIAL_BRIGHT if FrontCards.is_special(int(d.id)) else Color("#fff6e2")), 3)
	if int(d.kind) == FrontCards.Kind.UNIT:
		FrontArt.text(ci, bold, Vector2(1, 30.0), str(int(d.power)), HORIZONTAL_ALIGNMENT_CENTER, 40, 26, Color.WHITE, 5)
	# Where it goes, as the same row mark the board uses.
	var spot := Vector2(w - 19.0, 20.0)
	ci.draw_circle(spot, 11.5, Color(0.05, 0.03, 0.02, 0.82), true, -1.0, true)
	ci.draw_circle(spot, 11.5, FrontArt.GOLD_DARK, false, 1.6, true)
	if int(d.kind) == FrontCards.Kind.UNIT:
		FrontArt.row_icon(ci, spot, 7.0, int(d.row), FrontArt.PAPER)
	else:
		FrontArt.icon(ci, "weather" if int(d.kind) == FrontCards.Kind.HEX else "spell", spot, 7.0, FrontArt.PAPER)
	var kws: Array = d.keywords
	var y := 145.0
	if not kws.is_empty():
		var kw := str(kws[0])
		var kc := FrontArt.keyword_color(kw)
		var kw_w := bold.get_string_size(kw, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		var ix := (w - kw_w - 17.0) * 0.5
		FrontArt.icon(ci, FrontArt.keyword_icon(kw), Vector2(ix + 6.0, y - 4.0), 6.5, kc.darkened(0.25))
		ci.draw_string(bold, Vector2(ix + 16.0, y), kw, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, kc.darkened(0.3))
		y += 14.0
	var reg := FrontArt.body_font()
	for line in FrontArt.wrap(reg, str(d.desc), w - 20.0, 12):
		ci.draw_string(reg, Vector2(10, y), line, HORIZONTAL_ALIGNMENT_CENTER, w - 20.0, 12, FrontArt.INK.darkened(0.35))
		y += 13.0

static func _token_text(ci: Control, id: int) -> void:
	var d := FrontCards.get_card(id)
	var s := FrontArt.board_label(id)
	var f := FrontArt.title_font()
	FrontArt.text(ci, f, Vector2(5, TOKEN.y - 9.5), s, HORIZONTAL_ALIGNMENT_CENTER, TOKEN.x - 10,
		FrontArt.fit_size(f, s, TOKEN.x - 16, 12), FrontArt.GOLD_BRIGHT if bool(d.ace) else Color("#fff6e2"), 3)
