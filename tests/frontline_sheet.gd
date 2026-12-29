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
	for shot: String in ["icons", "badges", "cards", "tokens", "rows"]:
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

func _draw(ci: Control) -> void:
	ci.draw_rect(Rect2(Vector2.ZERO, ci.size), Color("#2a1c14"))
	if _mode == 0:
		_draw_icons(ci)
		return
	if _mode == 1:
		_draw_badges(ci)
		return
	if _mode == 4:
		_draw_rows(ci)
		return
	var ids: Array = [0, 1, 4, 5, 8, 12, 14, 17, 22, 26, 27, 30, 36, 38, 40, 43, 45, 49, 51, 54]
	var per := 7 if _mode == 2 else 10
	for i in range(ids.size()):
		var tex: Texture2D = (_faces.cards if _mode == 2 else _faces.tokens).get(ids[i])
		if tex == null:
			continue
		var sz := Vector2(170, 235) if _mode == 2 else Vector2(118, 128)
		ci.draw_texture_rect(tex, Rect2(Vector2(10 + (i % per) * (sz.x + 8), 6 + floori(float(i) / per) * (sz.y + 4)), sz), false)

## Per icon: on dark (three sizes), on parchment as ink, on something bright and busy.
func _draw_icons(ci: Control) -> void:
	var names: Array = _art.ICONS
	for i in range(names.size() + 4):
		var at := Vector2(4 + (i % 7) * 182, 2 + floori(i / 7.0) * 102)
		var one := func(p: Vector2, r: float, col: Color) -> void:
			if i < names.size():
				_art.icon(ci, names[i], at + p, r, col)
			else:
				_art.emblem(ci, i - names.size(), at + p, r, col)
		ci.draw_rect(Rect2(at + Vector2(94, 0), Vector2(40, 86)), Color("#f2e6cb"))
		_busy_ground(ci, Rect2(at + Vector2(135, 0), Vector2(40, 86)))
		one.call(Vector2(34, 44), 28.0, _art.PAPER if i < names.size() else _cards.faction_light(i - names.size()))
		one.call(Vector2(78, 16), 12.0, _art.GOLD_BRIGHT)
		one.call(Vector2(78, 44), 8.0, _art.PAPER)
		one.call(Vector2(78, 70), 6.5, _art.PAPER)
		one.call(Vector2(114, 19), 14.0, _art.DMG_COL.darkened(0.25))
		one.call(Vector2(114, 48), 8.0, _art.ENERGY.darkened(0.25))
		one.call(Vector2(114, 72), 6.5, _art.BUFF_COL.darkened(0.25))
		one.call(Vector2(155, 19), 14.0, _art.PAPER)
		one.call(Vector2(155, 48), 8.0, Color("#8fd0ff"))
		one.call(Vector2(155, 72), 6.5, _art.GOLD_BRIGHT)
		ci.draw_string(ThemeDB.fallback_font, at + Vector2(0, 98), names[i] if i < names.size() else _cards.faction_name(i - names.size()), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)

## Badges and crests on all three grounds, from big to the size of a mark on a unit.
func _draw_badges(ci: Control) -> void:
	ci.draw_rect(Rect2(0, 240, ci.size.x, 240), Color("#f2e6cb"))
	_busy_ground(ci, Rect2(0, 480, ci.size.x, 240))
	for g in range(3):
		var y := 240.0 * g
		var x := 20.0
		for m: Array in [["blades", 60.0, _art.GOLD_DARK], ["bow", 40.0, _art.GOLD_DARK], ["shield", 26.0, _art.SHIELD_COL], ["spell", 18.0, _art.SPECIAL],
				["any", 14.0, _art.GOLD_DARK], ["blades", 11.5, _art.GOLD_DARK], ["bow", 11.5, _art.GOLD_DARK], ["any", 11.5, _art.GOLD_DARK],
				["weather", 11.5, _art.GOLD_DARK], ["spell", 11.5, _art.GOLD_DARK], ["lock", 9.5, _art.GOLD], ["paw", 9.5, _art.BUFF_COL], ["skull", 9.5, _art.DMG_COL]]:
			var r: float = m[1]
			_art.badge(ci, m[0], Vector2(x + r, y + 70), r, m[2])
			x += r * 2.0 + 12.0
		x = 20.0
		for r: float in [40.0, 20.0, 13.0, 8.0]:
			for f in range(4):
				_art.emblem(ci, f, Vector2(x + r, y + 186), r, _cards.faction_dark(f) if g == 1 else _cards.faction_light(f))
				x += r * 2.0 + 14.0

## All icons side by side at one size after the other: none may look smaller or fainter.
func _draw_rows(ci: Control) -> void:
	var names: Array = _art.ICONS + _art.PARTS.slice(0, 4)
	ci.draw_rect(Rect2(0, 262, ci.size.x, 262), Color("#f2e6cb"))
	_busy_ground(ci, Rect2(0, 524, ci.size.x, 196))
	for g in range(3):
		var y := 262.0 * g + 4.0
		for r: float in [24.0, 14.0, 10.0, 8.0, 6.5]:
			if g == 2 and r == 24.0:
				continue
			var per := 23 if r > 10.0 else names.size()
			for i in range(names.size()):
				var at := Vector2((i % per + 0.5) * ci.size.x / per, y + r * 1.15 + floori(float(i) / per) * r * 2.35)
				if i < _art.ICONS.size():
					_art.icon(ci, names[i], at, r, _art.INK if g == 1 else _art.PAPER)
				else:
					_art.emblem(ci, i - _art.ICONS.size(), at, r, _art.INK if g == 1 else _art.PAPER)
			y += ceilf(float(names.size()) / per) * r * 2.35 + 3.0

func _busy_ground(ci: Control, r: Rect2) -> void:
	ci.draw_rect(r, Color("#ff9a3c"))
	for i in range(int(r.size.x / 8.0)):
		var x := r.position.x + i * 8.0
		ci.draw_line(Vector2(x, r.position.y), Vector2(minf(x + 10.0, r.end.x), r.end.y), Color("#fff2c0") if i % 2 == 0 else Color("#c8401c"), 3.0, true)
