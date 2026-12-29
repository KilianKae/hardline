extends SceneTree
## Frontline's icons and card faces on one page each, to judge the drawing at the sizes
## the game uses. Needs a real renderer:
##   tools/godot_quiet.sh --path . --resolution 1600x900 -s res://tests/frontline_sheet.gd -- --out=/abs/dir

var _art: GDScript
var _faces: GDScript
var _cards: GDScript
var _out := "/tmp"
var _mode := 0

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
	_run.call_deferred()

func _run() -> void:
	await process_frame
	# Loaded here, not by name: the autoloads they use do not exist when this file compiles.
	_art = load("res://scripts/frontline/front_art.gd")
	_faces = load("res://scripts/frontline/front_faces.gd")
	_cards = load("res://scripts/frontline/front_cards.gd")
	var page := Control.new()
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	page.draw.connect(_draw.bind(page))
	root.add_child(page)
	_faces.bake(page)
	for _i in range(600):
		if _faces.ready():
			break
		_draw_now()
		await process_frame
	for shot: String in ["icons", "cards", "tokens"]:
		page.queue_redraw()
		for _i in range(4):
			await process_frame
			RenderingServer.force_draw(false)
		var img := root.get_texture().get_image()
		if root.use_hdr_2d:
			img.linear_to_srgb()
		img.convert(Image.FORMAT_RGB8)
		img.save_png("%s/sheet_%s.png" % [_out, shot])
		_mode += 1
	quit()

## macOS stops drawing covered windows; draw anyway.
func _draw_now() -> void:
	RenderingServer.force_draw(false)

## Every icon name FrontArt.icon knows, read from its source so none is forgotten.
func _icon_names() -> Array[String]:
	var out: Array[String] = []
	var src: String = _art.source_code
	var from := src.find("static func icon(")
	var re := RegEx.create_from_string("\\n\\t\\t((?:\"[a-z0-9_]+\"(?:, )?)+):")
	for m in re.search_all(src.substr(from, src.find("\nstatic func", from + 10) - from)):
		for part in m.get_string(1).split(", "):
			out.append(part.trim_prefix("\"").trim_suffix("\""))
	return out

func _draw(ci: Control) -> void:
	ci.draw_rect(Rect2(Vector2.ZERO, ci.size), Color("#2a1c14"))
	if _mode == 0:
		var names := _icon_names()
		for i in range(names.size()):
			var at := Vector2(20 + (i % 8) * 156, 16 + floori(i / 8.0) * 100)
			ci.draw_rect(Rect2(at + Vector2(98, 0), Vector2(48, 78)), Color("#f2e6cb"))
			_art.icon(ci, names[i], at + Vector2(34, 38), 28.0, _art.PAPER)
			_art.icon(ci, names[i], at + Vector2(82, 20), 10.0, _art.PAPER)
			_art.icon(ci, names[i], at + Vector2(82, 54), 6.5, _art.PAPER)
			_art.icon(ci, names[i], at + Vector2(122, 22), 12.0, _art.DMG_COL)
			_art.icon(ci, names[i], at + Vector2(122, 56), 6.5, _art.ENERGY)
			ci.draw_string(ThemeDB.fallback_font, at + Vector2(0, 92), names[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)
		return
	var ids: Array = [0, 1, 4, 5, 8, 12, 14, 17, 22, 26, 27, 30, 36, 38, 40, 43, 45, 49, 51, 54]
	var per := 7 if _mode == 1 else 10
	for i in range(ids.size()):
		var tex: Texture2D = (_faces.cards if _mode == 1 else _faces.tokens).get(ids[i])
		if tex == null:
			continue
		var sz := Vector2(170, 235) if _mode == 1 else Vector2(118, 128)
		ci.draw_texture_rect(tex, Rect2(Vector2(10 + (i % per) * (sz.x + 8), 6 + floori(float(i) / per) * (sz.y + 4)), sz), false)
