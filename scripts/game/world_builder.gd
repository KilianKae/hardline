class_name WorldBuilder
extends RefCounted
## Builds a map's world into the arena's layers: themed floor and walls (with
## collision, shadows and light occluders), low cover and pits (collision on
## layer 8 only: they stop walking, not shots or sight), teleporters, jump
## pads and landings, power weapon and power-up pads, hill zones (shown in
## King of the Hill), props, pickups, lamps and the fog of war.
## Visuals only plus static bodies; the rules live in Traversal and
## MatchServer.

## Per-theme colours. Tints apply only while a theme has no `floor_<theme>` /
## `wall_<theme>` sprite yet (the shared `floor` / `wall` stand in).
const THEMES := {
	"foundry": {"edge": "#79839a", "low": "#3c4351", "rim": "#76809a", "pit": "#ff8a3a",
		"floor_tint": "#ffffff", "wall_tint": "#ffffff"},
	"lab": {"edge": "#9cbcd0", "low": "#334250", "rim": "#88b0c8", "pit": "#46d6ff",
		"floor_tint": "#d2e2ee", "wall_tint": "#c0d6e8"},
	"motel": {"edge": "#a8897a", "low": "#4a3934", "rim": "#a88470", "pit": "#ff5f8f",
		"floor_tint": "#f0d6c6", "wall_tint": "#e6c4b0"},
	"yard": {"edge": "#9a956e", "low": "#4a4634", "rim": "#a29a6a", "pit": "#ffc24a",
		"floor_tint": "#e8e0c0", "wall_tint": "#d6cea4"},
	"void": {"edge": "#8f87cc", "low": "#2f2b47", "rim": "#8a80d0", "pit": "#9d7dff",
		"floor_tint": "#cac6e6", "wall_tint": "#b4aee0"},
}
## Teleporter pair colours, in pair order.
const TELEPORT_COLORS := [Color("#3ae0d8"), Color("#ff6bd5"), Color("#ffd23a"), Color("#7dff6b")]
const LOW_INSET := 4.0
## Floor chunk size in tiles (lights per canvas item are limited).
const FLOOR_CHUNK := 6
const VOID := Color(0.012, 0.014, 0.026)

## Builds everything; returns the feature nodes other systems drive:
## {"power_pads": [MapFeature], "powerup_pads": [...], "hills": [...],
##  "teleporters": [...], "jump_pads": [...]}.
static func build(arena: Node2D, map: MapData) -> Dictionary:
	var theme: Dictionary = THEMES.get(map.theme, THEMES["foundry"])
	_floor(arena.floor_layer, map, theme)
	_walls(arena.wall_layer, map, theme)
	_pits(arena.floor_layer, map, theme)
	_low_cover(arena.prop_layer, map, theme)
	var features := _features(arena.floor_layer, map, str(arena.mode))
	var fog := Fog.new()
	fog.setup(map)
	arena.add_child(fog)
	arena.fog = fog
	for i in range(map.props.size()):
		var p := Prop.new()
		p.setup(i, map.props[i][0], map.props[i][1])
		arena.prop_layer.add_child(p)
		arena.props.append(p)
	for row: Array in map.pickups:
		var kind: String = row[0]
		if not Pickup.SPRITES.has(kind):
			continue  # a kind this build does not know
		var k := Pickup.new()
		k.setup(arena.pickups.size(), kind, row[1])
		arena.pickup_layer.add_child(k)
		arena.pickups.append(k)
	for pos: Vector2 in map.lamps:
		_lamp(arena, pos, map.lamp_color_at(pos))
	return features

## Themed sprite name, or the shared one while the theme has none.
static func _themed(base: String, theme_id: String) -> String:
	var sprite := "%s_%s" % [base, theme_id]
	if theme_id != "foundry" and ResourceLoader.exists("res://assets/sprites/%s.svg" % sprite):
		return sprite
	return base

## The floor in chunks: a canvas item takes at most 16 lights, so one
## map-sized sprite would drop lamps once pickups and players add theirs.
static func _floor(layer: Node2D, map: MapData, theme: Dictionary) -> void:
	var tex_name := _themed("floor", map.theme)
	var tex := Fx.tex(tex_name)
	var size := map.pixel_size()
	var step := FLOOR_CHUNK * MapData.TILE
	var y := 0.0
	while y < size.y:
		var x := 0.0
		while x < size.x:
			var s := Sprite2D.new()
			s.texture = tex
			s.centered = false
			s.position = Vector2(x, y)
			s.region_enabled = true
			s.region_rect = Rect2(Vector2(x, y), Vector2(minf(step, size.x - x), minf(step, size.y - y)))
			s.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
			if tex_name == "floor":
				s.modulate = Color.html(theme.floor_tint)
			layer.add_child(s)
			var accents := FloorAccents.new()
			accents.position = Vector2(x, y)
			accents.populate(map, Rect2(Vector2(x, y), s.region_rect.size))
			layer.add_child(accents)
			x += step
		y += step

static func _walls(layer: Node2D, map: MapData, theme: Dictionary) -> void:
	var tex_name := _themed("wall", map.theme)
	var wall_tex := Fx.tex(tex_name)
	var tint: Color = Color.html(theme.wall_tint) if tex_name == "wall" else Color.WHITE
	var edge_color := Color.html(theme.edge)
	for r: Rect2 in map.wall_rects():
		layer.add_child(_body(r, 1))
		var pts := _corners(r)
		var shadow := Polygon2D.new()
		shadow.polygon = pts
		shadow.position = Vector2(7, 9)
		shadow.color = Color(0, 0, 0, 0.4)
		shadow.z_index = -1
		shadow.light_mask = 2
		layer.add_child(shadow)
		var top := Polygon2D.new()
		top.polygon = pts
		top.texture = wall_tex
		top.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
		top.color = tint
		top.light_mask = 2  # lit, but never shadowed by its own occluder
		layer.add_child(top)
		var edge := Line2D.new()
		edge.points = pts
		edge.closed = true
		edge.width = 2.0
		edge.default_color = edge_color
		edge.light_mask = 2
		layer.add_child(edge)
		var occ := LightOccluder2D.new()
		var poly := OccluderPolygon2D.new()
		poly.polygon = pts
		occ.occluder = poly
		layer.add_child(occ)

## Low cover: a squat barrier you shoot over. Darker and lower than a wall
## (short shadow, no light occluder), with a pale top ridge and hazard ends.
static func _low_cover(layer: Node2D, map: MapData, theme: Dictionary) -> void:
	var base := Color.html(theme.low)
	var rim := Color.html(theme.rim)
	for r: Rect2 in map.rects_of(MapData.LOW):
		var body_rect := r.grow(-LOW_INSET)
		layer.add_child(_body(body_rect, 8))
		var shadow := Polygon2D.new()
		shadow.polygon = _corners(body_rect)
		shadow.position = Vector2(3, 4)
		shadow.color = Color(0, 0, 0, 0.38)
		layer.add_child(shadow)
		var block := Polygon2D.new()
		block.polygon = _corners(body_rect)
		block.color = base
		layer.add_child(block)
		var top := Polygon2D.new()
		top.polygon = _corners(body_rect.grow(-9.0))
		top.color = base.lerp(rim, 0.45)
		layer.add_child(top)
		var ridge := Line2D.new()
		var horizontal := body_rect.size.x >= body_rect.size.y
		var c := body_rect.get_center()
		if horizontal:
			ridge.points = PackedVector2Array([Vector2(body_rect.position.x + 12, c.y), Vector2(body_rect.end.x - 12, c.y)])
		else:
			ridge.points = PackedVector2Array([Vector2(c.x, body_rect.position.y + 12), Vector2(c.x, body_rect.end.y - 12)])
		ridge.width = 2.0
		ridge.default_color = rim.lightened(0.15)
		layer.add_child(ridge)
		var outline := Line2D.new()
		outline.points = _corners(body_rect)
		outline.closed = true
		outline.width = 2.0
		outline.default_color = rim.darkened(0.2)
		layer.add_child(outline)
		# Hazard stripes on both ends of the long axis.
		for end_rect in _end_caps(body_rect, horizontal):
			_hazard(layer, end_rect)

static func _end_caps(r: Rect2, horizontal: bool) -> Array[Rect2]:
	var cap := 9.0
	if horizontal:
		return [Rect2(r.position, Vector2(cap, r.size.y)), Rect2(Vector2(r.end.x - cap, r.position.y), Vector2(cap, r.size.y))]
	return [Rect2(r.position, Vector2(r.size.x, cap)), Rect2(Vector2(r.position.x, r.end.y - cap), Vector2(r.size.x, cap))]

## Amber and dark blocks across a barrier's end.
static func _hazard(layer: Node2D, r: Rect2) -> void:
	var across := r.size.x < r.size.y  # cap is thin along x: split it along y
	var n := 4
	for i in range(n):
		var block := Polygon2D.new()
		var piece := Rect2(r.position + Vector2(0, r.size.y * i / n), Vector2(r.size.x, r.size.y / n)) if across \
			else Rect2(r.position + Vector2(r.size.x * i / n, 0), Vector2(r.size.x / n, r.size.y))
		block.polygon = _corners(piece)
		block.color = Color(0.86, 0.66, 0.2) if i % 2 == 0 else Color(0.12, 0.12, 0.14)
		layer.add_child(block)

## Pits: a dark void (unshaded, lamps do not light it), a cliff face below
## the near rims, faint motes for depth and glowing rims in the theme's colour.
static func _pits(layer: Node2D, map: MapData, theme: Dictionary) -> void:
	var rects := map.rects_of(MapData.PIT)
	if rects.is_empty():
		return
	var glow_color := Color.html(theme.pit)
	var unshaded := CanvasItemMaterial.new()
	unshaded.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	var glow_mat := CanvasItemMaterial.new()
	glow_mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	glow_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	var root := Node2D.new()
	layer.add_child(root)
	for r: Rect2 in rects:
		root.add_child(_body(r, 8))
		var fill := Polygon2D.new()
		fill.polygon = _corners(r)
		fill.color = VOID
		fill.material = unshaded
		root.add_child(fill)
	var t := MapData.TILE
	var specks := PitSpecks.new()
	specks.material = glow_mat
	specks.tint = glow_color
	root.add_child(specks)
	# Rim segments keyed by line, merged into runs: "h<y>" / "v<x>" -> [start tiles].
	var rims := {}
	for y in range(map.height):
		for x in range(map.width):
			if map.tile_code(x, y) != MapData.PIT:
				continue
			var o := Vector2(x, y) * t
			specks.add_tile(Rect2(o, Vector2(t, t)))
			if map.tile_code(x, y - 1) != MapData.PIT:
				_cliff(root, Rect2(o, Vector2(t, 18)), true)
				if map.tile_code(x, y - 1) != MapData.WALL:
					rims.get_or_add("h%d" % y, []).append(x)
			if map.tile_code(x, y + 1) != MapData.PIT and map.tile_code(x, y + 1) != MapData.WALL:
				rims.get_or_add("h%d" % (y + 1), []).append(x)
			if map.tile_code(x - 1, y) != MapData.PIT:
				_cliff(root, Rect2(o, Vector2(10, t)), false)
				if map.tile_code(x - 1, y) != MapData.WALL:
					rims.get_or_add("v%d" % x, []).append(y)
			if map.tile_code(x + 1, y) != MapData.PIT and map.tile_code(x + 1, y) != MapData.WALL:
				rims.get_or_add("v%d" % (x + 1), []).append(y)
	for key: String in rims:
		var line_at := key.substr(1).to_int()
		var cells: Array = rims[key]
		cells.sort()
		var run_start: int = cells[0]
		for i in range(cells.size()):
			var last: bool = i == cells.size() - 1 or int(cells[i + 1]) != int(cells[i]) + 1
			if not last:
				continue
			var a := float(run_start) * t
			var b := float(int(cells[i]) + 1) * t
			var from := Vector2(a, line_at * t) if key[0] == "h" else Vector2(line_at * t, a)
			var to := Vector2(b, line_at * t) if key[0] == "h" else Vector2(line_at * t, b)
			for spec: Array in [[10.0, 0.16], [3.0, 0.85]]:
				var line := Line2D.new()
				line.points = PackedVector2Array([from, to])
				line.width = spec[0]
				line.default_color = Color(glow_color, spec[1])
				line.material = glow_mat
				root.add_child(line)
			if i < cells.size() - 1:
				run_start = cells[i + 1]

## The pit's far wall below a north rim (or right of a west rim), fading into the void.
static func _cliff(parent: Node2D, r: Rect2, north: bool) -> void:
	var band := Polygon2D.new()
	band.polygon = _corners(r)
	var near := Color(0.2, 0.21, 0.26)
	var far := VOID
	band.vertex_colors = PackedColorArray([near, near, far, far]) if north else PackedColorArray([near, far, far, near])
	parent.add_child(band)

static func _features(layer: Node2D, map: MapData, mode: String) -> Dictionary:
	var out := {"power_pads": [], "powerup_pads": [], "hills": [], "teleporters": [], "jump_pads": []}
	for h: Dictionary in map.hills:
		var f := MapFeature.new().setup(MapFeature.Kind.HILL, h.center, MapFeature.HILL_COLOR)
		f.size = (h.rect as Rect2).size
		f.visible = mode == "koth"
		layer.add_child(f)
		out.hills.append(f)
	for i in range(map.teleporters.size()):
		var tint: Color = TELEPORT_COLORS[(i / 2) % TELEPORT_COLORS.size()]
		var f := MapFeature.new().setup(MapFeature.Kind.TELEPORTER, map.teleporters[i], tint)
		layer.add_child(f)
		out.teleporters.append(f)
	for pos: Vector2 in map.landings:
		layer.add_child(MapFeature.new().setup(MapFeature.Kind.LANDING, pos, MapFeature.JUMP_COLOR))
	for jump: Array in map.jumps:
		var f := MapFeature.new().setup(MapFeature.Kind.JUMP_PAD, jump[0], MapFeature.JUMP_COLOR)
		f.angle = ((jump[1] as Vector2) - (jump[0] as Vector2)).angle()
		layer.add_child(f)
		out.jump_pads.append(f)
	for pos: Vector2 in map.power_pads:
		var f := MapFeature.new().setup(MapFeature.Kind.POWER_PAD, pos, MapFeature.POWER_COLOR)
		layer.add_child(f)
		out.power_pads.append(f)
	for pos: Vector2 in map.powerup_pads:
		var f := MapFeature.new().setup(MapFeature.Kind.POWERUP_PAD, pos, MapFeature.POWERUP_COLOR)
		layer.add_child(f)
		out.powerup_pads.append(f)
	return out

static func _lamp(arena: Node2D, pos: Vector2, color: Color) -> void:
	var lamp := Sprite2D.new()
	lamp.texture = Fx.tex("lamp")
	lamp.position = pos
	lamp.z_index = 11
	lamp.light_mask = 2
	lamp.modulate = Color.WHITE.lerp(color, 0.35)
	arena.add_child(lamp)
	var light := PointLight2D.new()
	light.texture = Fx.tex("light")
	light.texture_scale = 3.2
	light.color = color
	light.energy = 0.85
	light.shadow_enabled = true
	light.shadow_filter = PointLight2D.SHADOW_FILTER_PCF5
	light.shadow_filter_smooth = 4.0
	light.position = pos
	arena.add_child(light)

static func _body(r: Rect2, layer_bit: int) -> StaticBody2D:
	var body := StaticBody2D.new()
	body.collision_layer = layer_bit
	body.collision_mask = 0
	body.position = r.get_center()
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = r.size
	shape.shape = rect
	body.add_child(shape)
	return body

static func _corners(r: Rect2) -> PackedVector2Array:
	return PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])

## Subtle grime blotches, scuffs and worn-plate accents per floor chunk
## so large open floors read with surface breakup instead of flat repetition.
class FloorAccents extends Node2D:
	var _blotches: Array = []  # [pos, rx, ry, alpha]
	var _scuffs: Array = []    # [a, b, width, color]

	func populate(map: MapData, chunk: Rect2) -> void:
		var t := MapData.TILE
		var x0 := int(floorf(chunk.position.x / t))
		var y0 := int(floorf(chunk.position.y / t))
		var x1 := mini(map.width, int(ceilf(chunk.end.x / t)))
		var y1 := mini(map.height, int(ceilf(chunk.end.y / t)))
		var rng := RandomNumberGenerator.new()
		for ty in range(y0, y1):
			for tx in range(x0, x1):
				var code := map.tile_code(tx, ty)
				if code == MapData.WALL or code == MapData.PIT:
					continue
				rng.seed = hash(Vector3i(tx, ty, map.name.hash()))
				var roll := rng.randf()
				var base := Vector2(tx * t, ty * t) - chunk.position
				if roll < 0.22:
					var pos := base + Vector2(rng.randf_range(10.0, t - 10.0), rng.randf_range(10.0, t - 10.0))
					var rx := rng.randf_range(9.0, 22.0)
					var ry := rng.randf_range(6.0, 16.0)
					_blotches.append([pos, rx, ry, rng.randf_range(0.05, 0.11)])
				elif roll < 0.36:
					var p := base + Vector2(rng.randf_range(8.0, t - 8.0), rng.randf_range(8.0, t - 8.0))
					var dir := Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(10.0, 24.0)
					var light := rng.randf() < 0.28
					var col := Color(1, 1, 1, rng.randf_range(0.025, 0.045)) if light else Color(0, 0, 0, rng.randf_range(0.07, 0.13))
					_scuffs.append([p - dir * 0.5, p + dir * 0.5, rng.randf_range(1.2, 2.8), col])

	func _draw() -> void:
		for b: Array in _blotches:
			var p: Vector2 = b[0]
			var rx: float = b[1]
			var ry: float = b[2]
			var a: float = b[3]
			draw_set_transform(p, 0.0, Vector2(1.0, ry / maxf(rx, 0.01)))
			draw_circle(Vector2.ZERO, rx, Color(0, 0, 0, a))
		if not _blotches.is_empty():
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		for sc: Array in _scuffs:
			draw_line(sc[0], sc[1], sc[3], sc[2], true)

## Faint motes deep in the pits (fixed, seeded per tile) so the void reads as depth.
class PitSpecks extends Node2D:
	var tint := Color.WHITE
	var _dots: Array = []  # [pos, radius, alpha]

	func add_tile(r: Rect2) -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(r.position)
		for i in range(3):
			_dots.append([r.position + Vector2(rng.randf_range(8, r.size.x - 8), rng.randf_range(20, r.size.y - 8)),
				rng.randf_range(0.8, 2.0), rng.randf_range(0.08, 0.3)])

	func _draw() -> void:
		for d: Array in _dots:
			draw_circle(d[0], d[1], Color(tint, d[2]))
