extends Node2D
## Dev gallery (scenes/dev_gallery.tscn): every sprite in assets/sprites on a
## grid with its name, over a mid-grey (left half) and a dark (right half)
## background, at 1x pages then 2x pages, followed by gameplay-scale checks
## (tinted players with every hat and gun on each map theme, world tiles,
## pickups, projectiles and markers under the arena's ambient light).
##
## Keys: Right/Left, PgDn/PgUp, wheel = next/previous page; Home = first page.
## Command line (after `--`):
##   --page=<n>    open page n (0-based)
##   with --screenshot=<path> (Settings) the gallery shows one page per
##   screenshot time, starting at --page, so
##   `--screenshot=test-output/gallery.png --screenshot-times=2,3,4,...`
##   saves every page as gallery_1.png, gallery_2.png, ...
## Never part of the game; nothing here touches gameplay code.

const DIR := "res://assets/sprites/"
const BG := [Color("#6e737c"), Color("#16191e")]
const HEADER := 30
const GAP := 14
const LABEL := 15
const FONT_SIZE := 11
## Above 1x, sprites bigger than this show a centred crop of this size.
const CROP := Vector2(180, 150)
const AMBIENT := Color(0.46, 0.49, 0.6)  # arena.gd
const COLORS := [Color("#ff5a4a"), Color("#4aa8ff"), Color("#5ee06a"), Color("#ffc93a"),
	Color("#c46bff"), Color("#3ae0d8"), Color("#ff8fd0"), Color("#f2f2f2")]  # player.gd
const THEMES := ["foundry", "lab", "motel", "yard", "void"]
const GUNS := ["pistol", "smg", "shotgun", "rifle", "burst", "launcher", "rocket"]
const HATS := 12
## Gameplay view, as the game shows it (project.godot viewport).
const GAME_VIEW := Vector2i(1280, 720)

var pages: Array[Dictionary] = []
var page := 0
var _names: PackedStringArray
var _font: Font
var _elapsed := 0.0
var _auto := false
var _start_page := 0
var _view := Vector2(1600, 900)

func _ready() -> void:
	_font = ThemeDB.fallback_font
	_names = _sprite_names()
	_view = Vector2(get_tree().root.size)
	for zoom in [1.0, 2.0]:
		_paginate(zoom)
	pages.append({"title": "gameplay scale: players, hats, guns on each theme (ambient + lights)"})
	pages[-1].layer = _build_players(pages.size() - 1)
	pages.append({"title": "gameplay scale: world tiles, pads, pickups, projectiles, markers"})
	pages[-1].layer = _build_world(pages.size() - 1)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--page="):
			_start_page = clampi(arg.substr(7).to_int(), 0, pages.size() - 1)
	_auto = Settings.screenshot_path != ""
	_show(_start_page)
	print("[gallery] %d sprites, %d pages" % [_names.size(), pages.size()])

func _process(delta: float) -> void:
	if not _auto:
		return
	_elapsed += delta
	var shots := 0
	for t in Settings.screenshot_times:
		if _elapsed >= t:
			shots += 1
	var want := mini(_start_page + shots, pages.size() - 1)
	if want != page:
		_show(want)
	# Automated runs end once the last screenshot is saved (or at --quit-after).
	var times := Settings.screenshot_times
	var end := Settings.quit_after if Settings.quit_after > 0.0 else (times[times.size() - 1] + 0.5 if times.size() > 0 else 0.0)
	if end > 0.0 and _elapsed >= end:
		set_process(false)
		get_tree().quit()

func _unhandled_input(event: InputEvent) -> void:
	var step := 0
	if event is InputEventKey and event.pressed:
		match event.keycode:
			KEY_RIGHT, KEY_PAGEDOWN, KEY_SPACE: step = 1
			KEY_LEFT, KEY_PAGEUP: step = -1
			KEY_HOME: step = -page
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			step = 1
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			step = -1
	if step != 0:
		_show(clampi(page + step, 0, pages.size() - 1))

func _show(n: int) -> void:
	page = n
	var p := pages[page]
	var root := get_tree().root
	if p.has("layer"):
		# Same presentation as the game: 1280x720 canvas stretched to the window.
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
		root.content_scale_size = GAME_VIEW
	else:
		# 1 sprite pixel = 1 screen pixel.
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	for q in pages:
		if q.has("layer"):
			(q.layer as CanvasLayer).visible = q == p
	queue_redraw()

# --- Sprite grid pages ---------------------------------------------------

func _sprite_names() -> PackedStringArray:
	var seen := {}
	for f in DirAccess.get_files_at(DIR):
		var n := f.trim_suffix(".import").trim_suffix(".remap")
		if n.ends_with(".svg"):
			seen[n.trim_suffix(".svg")] = true
	var out := PackedStringArray(seen.keys())
	out.sort()
	return out

## Shelf-packs every sprite at `zoom` into half-width columns, one page per
## screenful. Items wider than a half page are scaled down (label says so).
func _paginate(zoom: float) -> void:
	var half := _view.x / 2.0
	var x := GAP * 1.0
	var y := HEADER + GAP * 1.0
	var row_h := 0.0
	var items: Array = []
	# Small sprites first (alphabetical), then the big ones, so rows pack tight.
	var order: Array[String] = []
	for big in [false, true]:
		for n in _names:
			var t := _tex(n)
			if t != null and (maxf(t.get_width(), t.get_height()) > 100.0) == big:
				order.append(n)
	for n in order:
		var tex := _tex(n)
		# Above 1x, big sprites show a centred crop (CROP source pixels at most).
		var src := Rect2(Vector2.ZERO, tex.get_size())
		var crop := zoom > 1.0 and (src.size.x > CROP.x or src.size.y > CROP.y)
		if crop:
			var c := src.size.min(CROP)
			src = Rect2(((src.size - c) / 2.0).floor(), c)
		var s := src.size * zoom
		var fit := minf(1.0, minf((half - GAP * 2) / s.x, (_view.y - HEADER - GAP * 3 - LABEL) / s.y))
		s *= fit
		var label := n if fit >= 1.0 else "%s (%d%%)" % [n, roundi(zoom * fit * 100.0)]
		if crop:
			label += " (crop)"
		var w := maxf(s.x, _font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x)
		var h := s.y + LABEL
		if x + w > half - GAP and x > GAP:
			x = GAP
			y += row_h + GAP
			row_h = 0.0
		if y + h > _view.y - GAP and not items.is_empty():
			pages.append({"title": "sprites %dx" % int(zoom), "items": items})
			items = []
			x = GAP
			y = HEADER + GAP
			row_h = 0.0
		items.append([n, Rect2(Vector2(x + (w - s.x) / 2.0, y), s), label, Vector2(x, y + s.y + LABEL - 3), src])
		x += w + GAP
		row_h = maxf(row_h, h)
	if not items.is_empty():
		pages.append({"title": "sprites %dx" % int(zoom), "items": items})

func _draw() -> void:
	var p := pages[page]
	if p.has("layer"):
		return
	var half := _view.x / 2.0
	draw_rect(Rect2(0, 0, half, _view.y), BG[0])
	draw_rect(Rect2(half, 0, half, _view.y), BG[1])
	for side in 2:
		var off := Vector2(half * side, 0)
		for it in p.items:
			var r: Rect2 = it[1]
			draw_texture_rect_region(_tex(it[0]), Rect2(r.position + off, r.size), it[4])
			draw_string(_font, it[3] + off, it[2], HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE,
				Color(1, 1, 1, 0.92) if side == 1 else Color(0.05, 0.06, 0.08))
	_header(p, _view)

func _header(p: Dictionary, size: Vector2) -> void:
	draw_rect(Rect2(0, 0, size.x, HEADER - 6), Color(0, 0, 0, 0.75))
	draw_string(_font, Vector2(10, 17), _title(page), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color.WHITE)

func _title(n: int) -> String:
	return "HARDLINE sprite gallery  -  page %d/%d  -  %s  -  %d sprites  -  arrows/wheel: page" % [
		n + 1, pages.size(), pages[n].title, _names.size()]

func _tex(n: String) -> Texture2D:
	var path := DIR + n + ".svg"
	if not ResourceLoader.exists(path):
		return null
	return Fx.tex(n)

# --- Gameplay-scale pages ------------------------------------------------

func _layer() -> CanvasLayer:
	var layer := CanvasLayer.new()
	layer.visible = false
	add_child(layer)
	var mod := CanvasModulate.new()
	mod.color = AMBIENT
	layer.add_child(mod)
	return layer

## Labels live on their own unlit layer so the ambient does not dim them.
func _label_layer(parent: CanvasLayer, n: int) -> CanvasLayer:
	var l := CanvasLayer.new()
	l.layer = 2
	l.visible = false
	add_child(l)
	parent.visibility_changed.connect(func() -> void: l.visible = parent.visible)
	var bar := ColorRect.new()
	bar.color = Color(0, 0, 0, 0.75)
	bar.size = Vector2(GAME_VIEW.x, 18)
	l.add_child(bar)
	var lb := Label.new()
	lb.add_theme_font_size_override("font_size", 11)
	lb.position = Vector2(8, 0)
	l.add_child(lb)
	# The page count is only known once every page exists.
	(func() -> void: lb.text = _title(n)).call_deferred()
	return l

func _text(layer: CanvasLayer, pos: Vector2, text: String, size := 10) -> void:
	var lb := Label.new()
	lb.text = text
	lb.add_theme_font_size_override("font_size", size)
	lb.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	lb.add_theme_constant_override("outline_size", 3)
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lb.size = Vector2(120, 14)
	lb.position = pos - Vector2(60, 0)
	layer.add_child(lb)

func _sprite(parent: Node, n: String, pos := Vector2.ZERO, scale := 1.0, rot := 0.0,
		modulate := Color.WHITE) -> Sprite2D:
	var s := Sprite2D.new()
	s.texture = _tex(n)
	s.position = pos
	s.scale = Vector2.ONE * scale
	s.rotation = rot
	s.modulate = modulate
	parent.add_child(s)
	return s

func _additive(s: CanvasItem) -> void:
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	s.material = mat

func _floor(parent: Node, theme: String, rect: Rect2) -> void:
	var f := Sprite2D.new()
	f.texture = _tex("floor" if theme == "foundry" else "floor_" + theme)
	f.centered = false
	f.position = rect.position
	f.region_enabled = true
	f.region_rect = Rect2(Vector2.ZERO, rect.size)
	f.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	parent.add_child(f)

## A wall block drawn like arena.gd does (shadow, textured top, edge line).
func _wall(parent: Node, theme: String, r: Rect2) -> void:
	var pts := PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
	var shadow := Polygon2D.new()
	shadow.polygon = pts
	shadow.position = Vector2(7, 9)
	shadow.color = Color(0, 0, 0, 0.4)
	parent.add_child(shadow)
	var top := Polygon2D.new()
	top.polygon = pts
	top.texture = _tex("wall" if theme == "foundry" else "wall_" + theme)
	top.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	parent.add_child(top)
	var edge := Line2D.new()
	edge.points = pts
	edge.closed = true
	edge.width = 2.0
	edge.default_color = Color("#79839a")
	parent.add_child(edge)

## A player built like player.gd `_build_visuals`, plus a hat on the head.
func _player(parent: Node, pos: Vector2, color: Color, gun: String, hat: int, aim: float) -> Node2D:
	var root := Node2D.new()
	root.position = pos
	parent.add_child(root)
	var shadow := _sprite(root, "soft_dot", Vector2(4, 6), 2.2, 0.0, Color(0, 0, 0, 0.45))
	shadow.name = "Shadow"
	var visual := Node2D.new()
	visual.rotation = aim
	root.add_child(visual)
	var g := Sprite2D.new()
	g.texture = _tex("gun_" + gun)
	g.centered = false
	if g.texture:
		g.offset = Vector2(4, -g.texture.get_height() / 2.0)
	visual.add_child(g)
	_sprite(visual, "player_body", Vector2.ZERO, 0.85, 0.0, color)
	_sprite(visual, "player_head", Vector2(3, 0), 0.85)
	if hat > 0:
		_sprite(visual, "hat_%d" % hat, Vector2(3, 0), 0.85)
	var light := PointLight2D.new()
	light.texture = _tex("light")
	light.texture_scale = 1.6
	light.energy = 0.45
	light.color = color.lerp(Color.WHITE, 0.65)
	root.add_child(light)
	return root

func _build_players(page_index: int) -> CanvasLayer:
	var layer := _layer()
	var labels := _label_layer(layer, page_index)
	var strip_h := 144.0
	var aims := [0.0, -0.45, 0.35, PI, 2.3, -1.9, 0.8, -1.2, 2.9, 1.6, -2.6]
	var n := 0
	for t in THEMES.size():
		var top := 18 + t * strip_h
		_floor(layer, THEMES[t], Rect2(0, top, 1280, strip_h))
		_wall(layer, THEMES[t], Rect2(0, top, 64, strip_h))
		_text(labels, Vector2(32, top + 4), THEMES[t], 11)
		for i in 11:
			var pos := Vector2(130 + i * 104, top + strip_h * 0.5 - 4)
			var hat := n % (HATS + 1)
			var gun: String = GUNS[(i + t * 3) % GUNS.size()]
			_player(layer, pos, COLORS[(i + t) % COLORS.size()], gun, hat, aims[(i + t * 2) % aims.size()])
			_text(labels, pos + Vector2(0, 40), ("hat %d  " % hat if hat > 0 else "") + gun)
			n += 1
	return layer

func _pickup(parent: Node, pos: Vector2, pad: String, item: String, color: Color, item_scale := 1.25) -> void:
	var p := _sprite(parent, pad, pos, 1.0, 0.0, Color(color, 0.8))
	if pad == "pad":
		_additive(p)
	if item != "":
		_sprite(parent, item, pos + Vector2(0, -3), item_scale, 0.5)
	var light := PointLight2D.new()
	light.texture = _tex("light")
	light.texture_scale = 0.9
	light.color = color
	light.energy = 0.7
	light.position = pos
	parent.add_child(light)

func _build_world(page_index: int) -> CanvasLayer:
	var layer := _layer()
	var labels := _label_layer(layer, page_index)
	var band := 256.0
	for t in THEMES.size():
		var left := t * band
		var theme: String = THEMES[t]
		_floor(layer, theme, Rect2(left, 0, band, 720))
		_wall(layer, theme, Rect2(left, 0, band, 64))
		_wall(layer, theme, Rect2(left + 192, 64, 64, 128))
		_text(labels, Vector2(left + 96, 22), theme, 12)
		# A 2x2 pit (edge strips face the floor above and below) and low cover.
		var pit := Rect2(left + 32, 448, 128, 128)
		var fill := ColorRect.new()
		fill.position = pit.position
		fill.size = pit.size
		fill.color = Color("#050608")
		layer.add_child(fill)
		for i in 2:
			_sprite(layer, "pit_edge", pit.position + Vector2(32 + i * 64, 32))
			_sprite(layer, "pit_edge", pit.position + Vector2(32 + i * 64, 96), 1.0, PI)
		for i in 3:
			_sprite(layer, "low_wall", Vector2(left + 32 + i * 64, 640))
		_text(labels, Vector2(left + 96, 430), "pit (pit_edge)", 10)
		_text(labels, Vector2(left + 96, 674), "low_wall", 10)
	# Exhibits, one column per band (all above the pit row at y=430).
	# Foundry band: normal weapon pads.
	_pickup(layer, Vector2(70, 130), "pad", "item_burst", Color(1.0, 0.6, 0.85))
	_pickup(layer, Vector2(70, 240), "pad", "item_launcher", Color(0.7, 1.0, 0.4))
	_pickup(layer, Vector2(70, 350), "pad", "item_rifle", Color(0.55, 0.85, 1.0))
	_pickup(layer, Vector2(180, 240), "pad", "item_smg", Color(1.0, 0.75, 0.3))
	_pickup(layer, Vector2(180, 350), "pad", "item_shotgun", Color(1.0, 0.5, 0.3))
	# Lab band: power weapon pad, a teleporter pair.
	_pickup(layer, Vector2(256 + 80, 132), "power_pad", "item_rocket", Color(1.0, 0.45, 0.25))
	_sprite(layer, "teleporter", Vector2(256 + 70, 254), 1.0, 0.0, Color(0.45, 0.9, 1.0))
	_sprite(layer, "teleporter", Vector2(256 + 150, 372), 1.0, 1.0, Color(1.0, 0.55, 0.95))
	# Motel band: power-up pads with their icons.
	var pu := [["pu_damage", Color(1.0, 0.3, 0.3)], ["pu_speed", Color(1.0, 0.85, 0.2)], ["pu_shield", Color(0.3, 0.9, 1.0)]]
	for i in 3:
		_pickup(layer, Vector2(512 + 80, 134 + i * 112), "powerup_pad", pu[i][0], pu[i][1], 1.0)
	# Yard band: jump pad and landing, hill zone with its flag, an aura.
	_sprite(layer, "jump_pad", Vector2(768 + 56, 124), 1.0, 0.0, Color(0.6, 1.0, 0.5))
	_sprite(layer, "jump_landing", Vector2(768 + 170, 124), 1.0, 0.0, Color(0.6, 1.0, 0.5))
	var hill := ColorRect.new()
	hill.position = Vector2(768 + 16, 180)
	hill.size = Vector2(192, 128)
	hill.color = Color(1.0, 0.85, 0.3, 0.16)
	layer.add_child(hill)
	_sprite(layer, "hill_flag", Vector2(768 + 150, 222), 1.0, 0.0, Color(1.0, 0.85, 0.3))
	_player(layer, Vector2(768 + 70, 262), COLORS[3], "burst", 3, 0.4)
	_sprite(layer, "aura", Vector2(768 + 150, 368), 1.0, 0.0, Color(1.0, 0.3, 0.3, 0.8))
	_player(layer, Vector2(768 + 150, 368), COLORS[1], "rocket", 6, 2.6)
	# Void band: markers over players, spawn shield, projectiles.
	var lead := _player(layer, Vector2(1024 + 70, 150), COLORS[4], "rifle", 7, 0.2)
	_sprite(lead, "crown", Vector2(0, -44))
	var hunted := _player(layer, Vector2(1024 + 180, 150), COLORS[0], "smg", 2, 2.8)
	_sprite(hunted, "bounty", Vector2(0, -44))
	var fresh := _player(layer, Vector2(1024 + 70, 262), COLORS[5], "pistol", 10, -0.6)
	_sprite(fresh, "spawn_shield", Vector2.ZERO, 1.0, 0.0, Color(COLORS[5], 0.9))
	var lvl := _player(layer, Vector2(1024 + 180, 262), COLORS[6], "launcher", 9, 1.2)
	_sprite(lvl, "star", Vector2(0, -44))
	_sprite(lvl, "emote_2", Vector2(30, -40))
	# Projectiles in flight (bullets tinted by the shooter's colour).
	for i in 4:
		var b := _sprite(layer, "bullet", Vector2(1024 + 40 + i * 50, 330 + i * 5), 1.0, 0.1, COLORS[i])
		_additive(b)
	_sprite(layer, "rocket", Vector2(1024 + 80, 372), 1.0, -0.2)
	_sprite(layer, "launcher_grenade", Vector2(1024 + 170, 372))
	var laser := Line2D.new()
	laser.points = PackedVector2Array([Vector2(1024 + 30, 412), Vector2(1024 + 200, 398)])
	laser.width = 1.5
	laser.default_color = Color(1.0, 0.2, 0.2, 0.7)
	_additive(laser)
	layer.add_child(laser)
	var dot := _sprite(layer, "sniper_dot", Vector2(1024 + 200, 398))
	_additive(dot)
	return layer
