class_name FeudView
extends Node3D
## Draws a FeudSim as a small 3D valley. Every unit is one man, drawn between
## the last two steps. Call before_step() and after_step() around each FeudSim.step(), and
## frame() every frame with how far the next step is (0-1). x is x, the sim's y is z.

const D = preload("res://scripts/feud/feud_data.gd")
## Sides 0, 2, 4 (the west) wear cold colours, 1, 3, 5 (the east) warm ones; also in feud_figure.gdshader.
const SIDE_COLORS := [Color("#4d86ff"), Color("#ff5348"), Color("#35d0c0"), Color("#ffa23a"), Color("#a678ff"), Color("#ff6fc0")]
const MAN := 1.42          # soldiers are drawn a little larger than life
const MAX_MEN := 400
const MAX_RINGS := 700
const MAX_PUFFS := 700
const MAX_ARROWS := 400
const MAX_ARMS := 500
const MAX_FALLEN := 220
const FIGURE := preload("res://assets/shaders/feud_figure.gdshader")
const FOG := preload("res://assets/shaders/feud_fog.gdshader")
const PUFF := preload("res://assets/shaders/feud_puff.gdshader")

class Figure:
	var prev := Vector2.ZERO
	var now := Vector2.ZERO
	var dir := Vector2.RIGHT
	var walk := 0.0
	var phase := 0.0
	var strike := 0.0                 # 1 when the blow falls, then less
	var flash := 0.0
	var hp := 0.0
	var lost := false                 # out of sight

class Body:
	var root := Node3D.new()
	var model := MeshInstance3D.new()
	var scaffold: MeshInstance3D
	var sails: MeshInstance3D
	var mat: ShaderMaterial
	var level := 0
	var hp := 0.0

var sim: FeudSim
var land: MeshInstance3D
var selected := {}          # unit or building id -> true
var show_soil := 0.0
var eyes := -1             # the side whose sight counts, -1: everything is shown
var fog_tex: ImageTexture  # what that side sees, for the small map too
var _fog_was: ImageTexture
var _fog_mat: ShaderMaterial
var _fog_t := 0.0
var sun := DirectionalLight3D.new()
var _env := Environment.new()
var _figures := {}          # unit id -> Figure
var _bodies := {}           # building id -> Body
var _men := {}              # unit type -> MultiMesh
var _rings: MultiMesh
var _arrows: MultiMesh
var _stones: MultiMesh
var _puffs: MultiMesh
var _arms: MultiMesh
var _fallen: MultiMesh
var _plots: MultiMesh
var _crops: MultiMesh
var _volleys: Array = []    # [from, to, t, flight, seed, arc]
var _dust: Array = []       # [pos, vel, age, life, size, color, glow, grow]
var _dead: Array = []       # [pos, turn, age, side]
var _field_age := {}        # block -> seconds since ploughed
var _burning: Array = []    # [pos, seconds left]
var cleared: Array[Vector2i] = []   # tiles seen to be bare since the start, for the small map
var _growth := {}           # tile -> [[multimesh, which, its place]] of its trees or stones
var _gone: Array = []       # [tile, what it was] cleared, but not seen yet
var _falling: Array = []    # [multimesh, which, its place, age, way it falls (ZERO: a stone)]
var _land_img: Image
var _land_tex: ImageTexture
var _soil_tex: ImageTexture
var _soil_img: Image
var _land_mat: ShaderMaterial
var _ghost: MeshInstance3D
var _ghost_type := -1
var _ghost_plots: MultiMesh
var _t := 0.0
var _rng := RandomNumberGenerator.new()

func setup(s: FeudSim) -> void:
	sim = s
	_light()
	_ground()
	_nature()
	var mat := ShaderMaterial.new()
	mat.shader = FIGURE
	for type: int in D.UNITS:
		_men[type] = _multi(FeudMeshes.soldier(type), MAX_MEN if type >= D.Unit.SPEARS and not D.UNITS[type].has("great") else 120 * FeudMap.lands, mat)
	_fallen = _multi(FeudMeshes.fallen(), MAX_FALLEN, mat)
	_arms = _multi(FeudMeshes.arms(), MAX_ARMS, _paint(0.35, 0.6))
	_plots = _multi(FeudMeshes.soil_plot(), 400 * FeudMap.lands, _paint(0.95))
	_crops = _multi(FeudMeshes.crop(), 400 * FeudMap.lands, _paint(0.9), false, true)
	var shaft := BoxMesh.new()
	shaft.size = Vector3(0.06, 0.06, 1.1)
	_arrows = _multi(shaft, MAX_ARROWS, _plain(Color("#e8dcc0")), false)
	_stones = _multi(FeudMeshes.stone(), 40, _paint(0.95))
	var ring := TorusMesh.new()
	ring.inner_radius = 0.94
	ring.outer_radius = 1.0
	ring.rings = 40
	ring.ring_segments = 4
	var glow := _plain(Color.WHITE)
	glow.vertex_color_use_as_albedo = true
	glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_rings = _multi(ring, MAX_RINGS, glow, false, true)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var pm := ShaderMaterial.new()
	pm.shader = PUFF
	_puffs = _multi(quad, MAX_PUFFS, pm, false, true)
	_ghost = MeshInstance3D.new()
	_ghost.visible = false
	add_child(_ghost)
	var gp := _plain(Color(0.5, 1.0, 0.4, 0.35))
	gp.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gp.vertex_color_use_as_albedo = true
	var tile := BoxMesh.new()
	tile.size = Vector3(3.7, 0.12, 3.7)
	_ghost_plots = _multi(tile, 12, gp, false, true)
	for c: FeudSim.Unit in sim.units.values():
		_figure(c)
	for b: FeudSim.Building in sim.buildings.values():
		_body(b)

## Whether the player sees this unit.
func shows(c: FeudSim.Unit) -> bool:
	return eyes < 0 or sim.spots(eyes, c)

func shows_house(b: FeudSim.Building) -> bool:
	return eyes < 0 or sim.knows(eyes, b)

func shows_spot(p: Vector2) -> bool:
	return eyes < 0 or sim.sees(eyes, p)

func _fog_image() -> Image:
	var data := PackedByteArray()
	data.resize(FeudMap.BW * FeudMap.BH)
	var grid := sim.seen[maxi(eyes, 0) & 1]
	for i in data.size():
		data[i] = [0, 128, 255][grid[i]]
	return Image.create_from_data(FeudMap.BW, FeudMap.BH, false, Image.FORMAT_R8, data)

func cover(side: int) -> void:
	eyes = side
	fog_tex = ImageTexture.create_from_image(_fog_image())
	_fog_was = ImageTexture.create_from_image(_fog_image())
	_fog_mat = ShaderMaterial.new()
	_fog_mat.shader = FOG
	_fog_mat.render_priority = -100
	_fog_mat.set_shader_parameter("was", _fog_was)
	_fog_mat.set_shader_parameter("is_now", fog_tex)
	_fog_mat.set_shader_parameter("size", FeudMap.SIZE)
	_fog_mat.set_shader_parameter("texel", Vector2(1.0 / FeudMap.BW, 1.0 / FeudMap.BH))
	var quad := QuadMesh.new()
	quad.size = Vector2(2, 2)
	var sheet := MeshInstance3D.new()
	sheet.mesh = quad
	sheet.material_override = _fog_mat
	sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sheet.custom_aabb = AABB(Vector3(-1000, -1000, -1000), Vector3(3000, 2000, 3000))
	add_child(sheet)

## The war is over: nothing is hidden any more.
func uncover() -> void:
	eyes = -1

func _draw_fog(delta: float) -> void:
	if _fog_mat == null:
		return
	if eyes < 0:
		_fog_mat.set_shader_parameter("strength", move_toward(float(_fog_mat.get_shader_parameter("strength")) if _fog_mat.get_shader_parameter("strength") != null else 1.0, 0.0, delta))
		return
	_fog_t += delta / 0.5
	if _fog_t >= 1.0:
		_fog_t = 0.0
		_fog_was.update(fog_tex.get_image())
		fog_tex.update(_fog_image())
	_fog_mat.set_shader_parameter("blend", _fog_t)

func _exit_tree() -> void:
	FeudMeshes.clear_cache()

# --- The valley --------------------------------------------------------------------------

func _light() -> void:
	_env.background_mode = Environment.BG_COLOR
	_env.background_color = Color("#8fa6b0")
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color("#9fb4d8")
	_env.ambient_light_energy = 0.55
	_env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_env.tonemap_exposure = 0.92
	_env.ssao_enabled = true
	_env.ssao_radius = 1.6
	_env.ssao_intensity = 1.6
	_env.glow_enabled = true
	_env.glow_intensity = 0.35
	_env.glow_hdr_threshold = 1.2
	_env.adjustment_enabled = true
	_env.adjustment_saturation = 0.96
	_env.adjustment_contrast = 1.04
	var we := WorldEnvironment.new()
	we.environment = _env
	add_child(we)
	sun.rotation_degrees = Vector3(-46, -128, 0)
	sun.light_color = Color("#ffe3b8")
	sun.light_energy = 1.3
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 170.0
	sun.shadow_blur = 1.2
	add_child(sun)

func _noise_tex() -> Texture2D:
	# Made here, not by a NoiseTexture2D: that one fills in on a thread, some frames later.
	var n := FastNoiseLite.new()
	n.seed = 3
	n.frequency = 0.02
	n.fractal_octaves = 4
	var img := n.get_seamless_image(256, 256)
	img.convert(Image.FORMAT_RGB8)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

func _ground() -> void:
	var noise := _noise_tex()
	var img := Image.create(FeudMap.W, FeudMap.H, false, Image.FORMAT_RGBA8)
	_soil_img = Image.create(FeudMap.BW, FeudMap.BH, false, Image.FORMAT_RGB8)
	for y in FeudMap.H:
		for x in FeudMap.W:
			var c := Color(0, 0, 0, 0)
			match sim.map.at(Vector2i(x, y)):
				FeudMap.WATER: c.r = 1.0
				FeudMap.FORD: c = Color(0.42, 0, 0, 0.6)
				FeudMap.WOODS: c.g = 1.0
				FeudMap.ROCK: c.b = 1.0
			img.set_pixel(x, y, c)
	for y in FeudMap.BH:
		for x in FeudMap.BW:
			var s := sim.map.soil[y * FeudMap.BW + x]
			_soil_img.set_pixel(x, y, Color(1.0 if s == 2 else 0.0, 1.0 if s == 0 else 0.0, 0))
	# Trodden roads from each Keep to the fords.
	for f: Array in sim.map.valley.gates:
		for s in sim.sides.size():
			var row := int(f[0]) + s / 2 * FeudMap.LAND
			var ford := Vector2(sim.map.river_x(row), row)
			var from := Vector2(FeudMap.base(s))
			var n := 260
			for i in n:
				var t := float(i) / n
				var p := from.lerp(ford, t) + (ford - from).orthogonal() * 0.05 * sin(t * TAU)
				var q := Vector2i(p)
				if FeudMap.inside(q) and img.get_pixelv(q).b == 0.0 and img.get_pixelv(q).r < 0.5:
					var c := img.get_pixelv(q)
					c.a = 1.0
					img.set_pixelv(q, c)
	# The river's edge without its 2 m steps.
	var soft := img.duplicate() as Image
	soft.resize(FeudMap.W / 2, FeudMap.H / 2, Image.INTERPOLATE_BILINEAR)
	soft.resize(FeudMap.W * 2, FeudMap.H * 2, Image.INTERPOLATE_CUBIC)
	img.resize(FeudMap.W * 2, FeudMap.H * 2, Image.INTERPOLATE_BILINEAR)
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			c.r = soft.get_pixel(x, y).r
			img.set_pixel(x, y, c)
	_soil_tex = ImageTexture.create_from_image(_soil_img)
	_land_mat = ShaderMaterial.new()
	_land_mat.shader = preload("res://assets/shaders/feud_ground.gdshader")
	_land_img = img
	_land_tex = ImageTexture.create_from_image(img)
	_land_mat.set_shader_parameter("land", _land_tex)
	_land_mat.set_shader_parameter("soil", _soil_tex)
	_land_mat.set_shader_parameter("noise", noise)
	_land_mat.set_shader_parameter("size", FeudMap.SIZE)
	var m := PlaneMesh.new()
	m.size = FeudMap.SIZE + Vector2(120, 120)
	m.subdivide_width = 300
	m.subdivide_depth = int(m.size.y * 0.87)
	m.center_offset = Vector3(FeudMap.SIZE.x, 0, FeudMap.SIZE.y) * 0.5
	land = MeshInstance3D.new()
	land.mesh = m
	land.material_override = _land_mat
	land.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(land)
	if sim.map.valley.river.is_empty():
		return
	var water := MeshInstance3D.new()
	var wm := PlaneMesh.new()
	wm.size = Vector2(60, FeudMap.SIZE.y + 120)
	water.mesh = wm
	water.position = Vector3(FeudMap.SIZE.x * 0.5, -0.42, FeudMap.SIZE.y * 0.5)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://assets/shaders/feud_water.gdshader")
	mat.set_shader_parameter("noise", noise)
	water.material_override = mat
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water)

func _nature() -> void:
	var trees := [[], []]
	var rocks: Array[Transform3D] = []
	var on := {}   # tile -> [[0 or 1: a tree, 2: a stone, which]]
	_rng.seed = 11
	for y in range(-14, FeudMap.H + 14):
		for x in range(-14, FeudMap.W + 14):
			var t := Vector2i(x, y)
			var p := FeudMap.center(t)
			var out := not FeudMap.inside(t)
			if out and not sim.map.valley.river.is_empty() and absf(x - sim.map.river_x(clampf(y, 0, FeudMap.H))) < 5.0:
				continue
			var kind := FeudMap.WOODS if out else sim.map.at(t)
			if kind == FeudMap.WOODS:
				for i in 2 if not out else 1:
					if _rng.randf() < (0.62 if not out else 0.5) or i == 1 and not on.has(t):   # what can be felled is there to see
						var at := p + Vector2(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1))
						var s := _rng.randf_range(0.75, 1.25)
						var b := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s * _rng.randf_range(0.9, 1.25), s))
						var k := 0 if _rng.randf() < 0.6 else 1
						if not out:
							on.get_or_add(t, []).append([k, trees[k].size()])
						trees[k].append(Transform3D(b, _at(at)))
			elif kind == FeudMap.ROCK:
				var s := _rng.randf_range(0.9, 1.9)
				on[t] = [[2, rocks.size()]]
				rocks.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s * _rng.randf_range(0.7, 1.4), s)), _at(p, 0.2)))
	var lists := [trees[0], trees[1], rocks]
	var drawn := [_still(FeudMeshes.tree(0), trees[0]), _still(FeudMeshes.tree(1), trees[1]), _still(FeudMeshes.rock(), rocks)]
	for t: Vector2i in on:
		_growth[t] = (on[t] as Array).map(func(e: Array) -> Array: return [drawn[e[0]], e[1], lists[e[0]][e[1]]])
	var ores: Array[Transform3D] = []
	for v in sim.map.veins:
		ores.append(Transform3D(Basis.IDENTITY, _at((Vector2(v) + Vector2.ONE) * FeudMap.TILE)))
	_still(FeudMeshes.ore(), ores)

func _still(mesh: Mesh, list: Array) -> MultiMesh:
	var mm := _multi(mesh, list.size(), _paint(0.95))
	for i in list.size():
		mm.set_instance_transform(i, list[i])
	mm.visible_instance_count = list.size()
	return mm

## A tile's trees fall, or its stones break up, and the ground there is grass.
func _uproot(t: Vector2i, was: int) -> void:
	var p := FeudMap.center(t)
	var way := Vector2.from_angle(_rng.randf() * TAU)
	for e: Array in _growth.get(t, []):
		_falling.append([e[0], e[1], e[2], 0.0, way.rotated(_rng.randf_range(-0.5, 0.5)) if was == FeudMap.WOODS else Vector2.ZERO])
	_growth.erase(t)
	puff(p, 6, Color(0.5, 0.42, 0.3, 0.5) if was == FeudMap.WOODS else Color(0.62, 0.6, 0.56, 0.65), 1.3, 1.0)
	cleared.append(t)
	for y in 2:
		for x in 2:
			var c := _land_img.get_pixel(t.x * 2 + x, t.y * 2 + y)
			_land_img.set_pixel(t.x * 2 + x, t.y * 2 + y, Color(c.r, 0, 0, c.a))

func _draw_falling(delta: float) -> void:
	for i in range(_falling.size() - 1, -1, -1):
		var f: Array = _falling[i]
		f[3] += delta
		var age: float = f[3]
		var place: Transform3D = f[2]
		var way: Vector2 = f[4]
		if way == Vector2.ZERO:
			var s := maxf(0.0, 1.0 - age / 0.5)
			place.basis = place.basis.scaled(Vector3(s, s, s))
		else:   # over it goes, lies a moment, and sinks
			var lean := minf(1.0, age / 0.9)
			place.basis = Basis(Vector3(way.y, 0, -way.x), -lean * lean * 1.5) * place.basis
			place.origin.y -= maxf(0.0, age - 1.8) * 1.2
		var over := age > (0.5 if way == Vector2.ZERO else 3.2)
		(f[0] as MultiMesh).set_instance_transform(f[1], Transform3D(Basis.from_scale(Vector3.ZERO), place.origin) if over else place)
		if over:
			_falling.remove_at(i)

func _multi(mesh: Mesh, count: int, mat: Material, shadow := true, colors := false) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = colors
	mm.use_custom_data = mat is ShaderMaterial
	mm.mesh = mesh
	mm.instance_count = count
	mm.visible_instance_count = 0
	mm.custom_aabb = AABB(Vector3(-40, -5, -40), Vector3(FeudMap.SIZE.x + 80, 30, FeudMap.SIZE.y + 80))
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.material_override = mat
	if not shadow:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return mm

func _paint(rough: float, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = rough
	m.metallic = metal
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

func _plain(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	return m

static func _at(p: Vector2, y := 0.0) -> Vector3:
	return Vector3(p.x, y, p.y)

## Fords and river beds lie lower.
func height(p: Vector2) -> float:
	return -0.45 if sim.map.at(FeudMap.tile(p)) == FeudMap.FORD else 0.0

# --- Steps -------------------------------------------------------------------------------

func before_step() -> void:
	for id: int in _figures:
		if sim.units.has(id):
			(_figures[id] as Figure).prev = (sim.units[id] as FeudSim.Unit).pos

func after_step() -> void:
	for c: FeudSim.Unit in sim.units.values():
		if not _figures.has(c.id):
			_figure(c)
		var k: Figure = _figures[c.id]
		k.now = c.pos
		if c.hp < k.hp - 0.5 - c.hp_max * 0.02:   # a scratch hardly shows, a heavy blow does
			k.flash = maxf(k.flash, clampf((k.hp - c.hp) / c.hp_max * 1.6, 0.12, 0.6))
		k.hp = c.hp
	for id: int in _figures.keys():
		if not sim.units.has(id):
			_figures.erase(id)
	for b: FeudSim.Building in sim.buildings.values():
		if not _bodies.has(b.id):
			_body(b)
	for id: int in _bodies.keys():
		if not sim.buildings.has(id):
			(_bodies[id] as Body).root.queue_free()
			_bodies.erase(id)
	for e: Array in sim.events:
		if int(e[0]) == FeudSim.Ev.CLEARED:
			_gone.append([e[3], e[4]])
		if eyes >= 0 and e[1] is Vector2 and not shows_spot(e[1]) and not (int(e[0]) == FeudSim.Ev.VOLLEY and shows_spot(e[2])):
			if int(e[0]) in [FeudSim.Ev.BURNT, FeudSim.Ev.FIELD]:   # the soil changes, unseen
				_soil(e[3], 1.0 if int(e[0]) == FeudSim.Ev.BURNT else 0.0)
				_field_age[e[3]] = 0.0
			continue
		_event(e)
	var bare := cleared.size()
	for i in range(_gone.size() - 1, -1, -1):   # out of sight they stand until somebody looks
		if shows_spot(FeudMap.center(_gone[i][0])):
			_uproot(_gone[i][0], _gone[i][1])
			_gone.remove_at(i)
	if cleared.size() > bare:
		_land_tex.update(_land_img)

func _event(e: Array) -> void:
	match int(e[0]):
		FeudSim.Ev.FALL:
			_dead.append([e[1], (e[4] as Vector2).angle() + _rng.randf_range(-1.2, 1.2), 0.0, e[2]])
			if _dead.size() > MAX_FALLEN:
				_dead.pop_front()
			puff(e[1], 3, Color(0.4, 0.33, 0.24, 0.5), 0.7, 0.8)
		FeudSim.Ev.STRIKE:
			_swing(e[2])
		FeudSim.Ev.TOSS:
			puff(e[1], 4, Color(0.6, 0.5, 0.36, 0.5), 1.0, 0.7)
		FeudSim.Ev.HEAL:
			for i in 2:
				_dust.append([_at((e[1] as Vector2) + _scatter(0.7), 1.0), Vector3(0, 1.6, 0), 0.0, 0.8, 0.3, Color(0.6, 1.0, 0.5, 0.95), 1.0, 0.0])
		FeudSim.Ev.CAST:
			var gold := Color(1.0, 0.85, 0.4, 0.95)
			for i in 8:
				var out := Vector2.from_angle(i * TAU / 8.0)
				_dust.append([_at((e[1] as Vector2) + out * 0.5, 0.6), Vector3(out.x * 2.6, 1.4, out.y * 2.6), 0.0, 0.5, 0.28, gold, 1.0, 0.0])
		FeudSim.Ev.RAIN:
			for i in 5:   # high up, and down into the circle
				_volleys.append([(e[2] as Vector2) + _scatter(0.4), (e[1] as Vector2) + _scatter(float(e[4])), -_rng.randf() * 0.5 - i * 0.48, 1.0, false, 1.0, 2.6])
		FeudSim.Ev.VOLLEY:
			_swing(e[7])
			if D.UNITS[int(e[6])].has("splash"):
				_volleys.append([e[1], e[2], 0.0, e[3], true, float(D.UNITS[int(e[6])].get("scale", 1.0))])
			else:
				for i in mini(int(e[4]), 10):
					_volleys.append([(e[1] as Vector2) + (_scatter(1.8) if int(e[4]) > 1 else Vector2.ZERO), (e[2] as Vector2) + _scatter(0.35), 0.0, e[3], false])
		FeudSim.Ev.SHOT:
			puff(e[1], int(3.0 * e[3]), Color(0.5, 0.42, 0.3, 0.7), 0.7 * e[3], 1.3)
			for i in 10:
				_dust.append([_at(e[1], 0.6), Vector3(_rng.randf_range(-6, 6), _rng.randf_range(4, 9), _rng.randf_range(-6, 6)), 0.0, 0.7, 0.45, Color(0.35, 0.3, 0.24, 1.0), 0.0, 0.0])
		FeudSim.Ev.CLASH:
			for i in 2:
				_dust.append([_at((e[1] as Vector2) + _scatter(0.4), 1.5), Vector3(_rng.randf_range(-2, 2), _rng.randf_range(1, 3), _rng.randf_range(-2, 2)), 0.0, 0.22, 0.16, Color(1.0, 0.85, 0.5, 1.0), 1.0, 0.0])
		FeudSim.Ev.RAISE:
			for i in 10:
				_dust.append([_at((e[1] as Vector2) + Vector2.from_angle(i * TAU / 10.0) * D.BLOW_RADIUS, 0.3), Vector3(0, 2.2, 0), 0.0, 0.7, 0.5, Color(1.0, 0.8, 0.3, 0.9), 1.0, 0.0])
		FeudSim.Ev.BLOW:
			_dust.append([_at(e[1], 1.0), Vector3.ZERO, 0.0, 0.22, 4.5, Color(1.0, 0.8, 0.45, 0.5), 0.6, 0.6])
			for i in 26:
				var out := Vector2.from_angle(i * TAU / 26.0)
				_dust.append([_at((e[1] as Vector2) + out * 1.2, 0.5), Vector3(out.x * 11.0, 1.6, out.y * 11.0), 0.0, 0.8, 1.7, Color(0.66, 0.55, 0.38, 0.75), 0.0, 1.0])
			for i in 14:
				_dust.append([_at((e[1] as Vector2) + _scatter(3.0), 0.8), Vector3(_rng.randf_range(-5, 5), _rng.randf_range(5, 10), _rng.randf_range(-5, 5)), 0.0, 0.6, 0.25, Color(1.0, 0.8, 0.4, 1.0), 1.0, 0.0])
		FeudSim.Ev.CHARGE:
			puff(e[1], 5, Color(0.62, 0.52, 0.37, 0.6), 1.3, 0.9)
		FeudSim.Ev.RANK:
			for i in 12:
				_dust.append([_at((e[1] as Vector2) + _scatter(2.0), 1.8), Vector3(0, 2.0, 0), 0.0, 0.9, 0.4, Color(1.0, 0.86, 0.4, 1.0), 1.0, 0.0])
		FeudSim.Ev.WILD:
			puff(e[1], 14, Color(0.6, 0.45, 0.3, 0.7), 3.0, 1.4)
		FeudSim.Ev.WRECK:
			var r := (e[4] as Vector2i).x
			for i in 6 * r:
				puff((e[1] as Vector2) + _scatter(r * 1.1), 1, Color(0.5, 0.45, 0.38, 0.75), 2.6, 1.8)
			_burning.append([e[1], 6.0])
		FeudSim.Ev.BURNT:
			_burning.append([e[1], 9.0])
			_soil(e[3], 1.0)
		FeudSim.Ev.FIELD:
			_field_age[e[3]] = 0.0
			_soil(e[3], 0.0)
			puff(e[1], 4, Color(0.42, 0.3, 0.18, 0.5), 1.6, 0.9)
		FeudSim.Ev.CRAFT:
			for c: FeudSim.Unit in sim.side_units(e[2]):
				if D.is_soldier(c.type) and shows(c):
					for i in 3:
						_dust.append([_at(c.pos + _scatter(1.6), 1.6), Vector3(0, 1.2, 0), 0.0, 0.7, 0.35, Color(1.0, 0.88, 0.5, 0.9), 1.0, 0.0])
		FeudSim.Ev.BUILT, FeudSim.Ev.PLACED:
			puff(e[1], 8, Color(0.7, 0.62, 0.48, 0.55), 2.4, 1.1)

func _soil(b: Vector2i, burnt: float) -> void:
	var c := _soil_img.get_pixelv(b)
	c.b = burnt
	_soil_img.set_pixelv(b, c)
	_soil_tex.update(_soil_img)

func _scatter(r: float) -> Vector2:
	return Vector2.from_angle(_rng.randf() * TAU) * sqrt(_rng.randf()) * r

func puff(at: Vector2, n: int, color: Color, size: float, life: float) -> void:
	for i in n:
		_dust.append([_at(at + _scatter(size * 0.6), 0.4), Vector3(_rng.randf_range(-0.8, 0.8), _rng.randf_range(0.4, 1.4), _rng.randf_range(-0.8, 0.8)),
			0.0, life * _rng.randf_range(0.7, 1.3), size * _rng.randf_range(0.6, 1.1), color, 0.0, 0.8])

# --- Making things -----------------------------------------------------------------------

func _figure(c: FeudSim.Unit) -> void:
	var k := Figure.new()
	k.prev = c.pos
	k.now = c.pos
	k.dir = c.dir
	k.hp = c.hp
	k.phase = _rng.randf() * TAU
	_figures[c.id] = k

func _swing(id: int) -> void:
	if _figures.has(id):
		(_figures[id] as Figure).strike = 1.0

func _body(b: FeudSim.Building) -> void:
	var k := Body.new()
	k.mat = ShaderMaterial.new()
	k.mat.shader = FIGURE
	k.mat.set_shader_parameter("crowd", false)
	k.mat.set_shader_parameter("side", b.side)
	k.model.mesh = FeudMeshes.building(b.type)
	k.model.material_override = k.mat
	k.root.add_child(k.model)
	if b.type != D.Build.KEEP:
		k.scaffold = MeshInstance3D.new()
		k.scaffold.mesh = FeudMeshes.scaffold(b.size.x * FeudMap.TILE * 0.95, 3.4)
		k.scaffold.material_override = _paint(0.9)
		k.root.add_child(k.scaffold)
	k.hp = b.hp
	k.root.position = _at(b.pos)
	# The gate faces the middle of the valley, a little towards the camera.
	k.model.rotation.y = 0.35 if b.side & 1 == 0 else -0.35
	if b.type in [D.Build.YARD, D.Build.KEEP, D.Build.CASTLE, D.Build.WORKS]:
		k.model.rotation.y = 0.0
	add_child(k.root)
	_bodies[b.id] = k

## Shows where a building would go (type -1: nothing).
func ghost(type: int, tile: Vector2i, ok: bool) -> void:
	_ghost.visible = type >= 0
	show_soil = 1.0 if type == D.Build.FARM else 0.0
	_ghost_plots.visible_instance_count = 0
	if type < 0:
		_ghost_type = -1
		return
	if type != _ghost_type:
		_ghost_type = type
		_ghost.mesh = FeudMeshes.building(type)
		var m := ShaderMaterial.new()
		m.shader = FIGURE
		m.set_shader_parameter("crowd", false)
		m.set_shader_parameter("ghost", 1.0)
		_ghost.material_override = m
	(_ghost.material_override as ShaderMaterial).set_shader_parameter("ghost_color", Color(0.35, 1.0, 0.45) if ok else Color(1.0, 0.25, 0.2))
	_ghost.position = _at(FeudSim.build_center(type, tile))
	if type == D.Build.FARM and ok:
		var plan := sim.farm_plan(tile)
		for i in plan.size():
			_ghost_plots.set_instance_transform(i, Transform3D(Basis.IDENTITY, _at(FeudMap.block_center(plan[i]), 0.2)))
			_ghost_plots.set_instance_color(i, Color(0.4, 1.0, 0.3, 0.5) if sim.field_yield(plan[i]) > 1.0 else Color(1.0, 0.8, 0.3, 0.4))
		_ghost_plots.visible_instance_count = plan.size()

# --- Frames ------------------------------------------------------------------------------

func unit_pos(id: int, k: float) -> Vector2:
	var c: Figure = _figures.get(id)
	return c.prev.lerp(c.now, k) if c != null else Vector2.ZERO

func frame(delta: float, k: float) -> void:
	_t += delta
	var soil_now := float(_land_mat.get_shader_parameter("show_soil")) if _land_mat.get_shader_parameter("show_soil") != null else 0.0
	if not is_equal_approx(soil_now, show_soil):
		_land_mat.set_shader_parameter("show_soil", move_toward(soil_now, show_soil, delta * 5.0))
	_draw_units(delta, k)
	_draw_zones(delta)
	_draw_buildings(delta)
	_draw_fields(delta)
	_draw_spoils()
	_draw_falling(delta)
	_draw_arrows(delta)
	_draw_puffs(delta)
	_draw_fog(delta)

## Fire, falling arrows and a monk's light.
func _draw_zones(delta: float) -> void:
	for z: Dictionary in sim.zones:
		if not shows_spot(z.pos) or float(z.from) > sim.time:
			continue
		var at := (z.pos as Vector2) + _scatter(float(z.r))
		match int(z.kind):
			D.Unit.TREBUCHET:
				for i in 2:
					if _rng.randf() < delta * 30.0:
						_flame((z.pos as Vector2) + _scatter(float(z.r)), 0.4)
				if _rng.randf() < delta * 7.0:
					_dust.append([_at(at, 1.2), Vector3(0.7, 2.6, 0.2), 0.0, 2.0, 1.5, Color(0.14, 0.12, 0.11, 0.5), 0.0, 1.6])
			D.Unit.ARCHERS:
				if _rng.randf() < delta * 14.0:
					puff(at, 1, Color(0.55, 0.46, 0.33, 0.45), 0.7, 0.5)
			D.Unit.MONKS:
				if _rng.randf() < delta * 26.0:
					_dust.append([_at(at, 0.2), Vector3(0, 1.8, 0), 0.0, 1.0, 0.3, Color(1.0, 0.95, 0.65, 0.9), 1.0, 0.0])

func _ring(n: int, r: float, at: Vector2, y: float, col: Color) -> int:
	if n < MAX_RINGS:
		_rings.set_instance_transform(n, Transform3D(Basis.from_scale(Vector3(r, 0.4, r)), _at(at, y)))
		_rings.set_instance_color(n, col)
		return n + 1
	return n

func _draw_units(delta: float, k: float) -> void:
	var count := {}
	for type: int in _men:
		count[type] = 0
	var rings := 0
	var ease_turn := 1.0 - exp(-delta * 12.0)
	for c: FeudSim.Unit in sim.units.values():
		var w: Figure = _figures.get(c.id)
		if w == null or c.inside != 0:
			continue
		if not shows(c):
			w.lost = true
			continue
		var p := w.prev.lerp(w.now, k)
		if w.lost:
			w.lost = false
			w.dir = c.dir
		w.dir = w.dir.slerp(c.dir, ease_turn).normalized() if absf(w.dir.angle_to(c.dir)) < 3.1 else c.dir
		w.flash = maxf(0.0, w.flash - delta * 3.5)
		w.strike = maxf(0.0, w.strike - delta * 3.2)
		var speed := w.prev.distance_to(w.now) / FeudSim.DT
		w.walk = lerpf(w.walk, clampf(speed / 3.2, 0.0, 1.0) if c.air <= 0.0 else 0.0, minf(1.0, delta * 9.0))
		var horse: bool = c.horse or c.type == D.Unit.LORD
		w.phase += delta * (maxf(6.0, speed * 1.7) if horse else maxf(6.0, speed * 2.4))
		var hit := w.strike * w.strike * 1.3
		if c.working and c.type != D.Unit.MONKS or c.burn.x >= 0 and not c.moving:
			hit = maxf(0.0, sin(_t * 6.5 + c.id))
			hit *= hit
		var y := height(p)
		var turn := Basis(Vector3.UP, atan2(w.dir.x, w.dir.y))
		if c.air > 0.0:   # through the air, on his back, and up again
			var u := 1.0 - clampf((c.air + FeudSim.DT * (1.0 - k)) / D.TOSS, 0.0, 1.0)
			var lie := smoothstep(0.0, 0.5, u) * (1.0 - smoothstep(0.78, 1.0, u))
			y += sin(minf(1.0, u / 0.55) * PI) * 1.9 + lie * 0.25
			turn = turn * Basis(Vector3.RIGHT, -lie * 1.45)
		elif w.strike > 0.0 and not horse:   # he puts his weight into it
			p += w.dir * sin(w.strike * PI) * 0.28
			turn = turn * Basis(Vector3.RIGHT, sin(w.strike * PI) * 0.16)
		elif c.type == D.Unit.SPEARS and c.buff > 0.0:
			turn = turn * Basis(Vector3.RIGHT, 0.14)
		var mm: MultiMesh = _men[c.type]
		var n: int = count[c.type]
		if n < mm.instance_count:
			count[c.type] = n + 1
			var s := MAN * float(c.data().get("scale", 1.12 if c.type == D.Unit.LORD else 1.0))
			if c.data().has("heavy") and c.type != D.Unit.LORD:
				s /= 1.18   # engines stay as large as they were
			mm.set_instance_transform(n, Transform3D(turn.scaled(Vector3(s, s, s)), _at(p, y)))
			mm.set_instance_custom_data(n, Color(w.phase, w.walk, hit, c.side + 0.49 * w.flash))
		if horse and w.walk > 0.6 and _rng.randf() < delta * (2.0 if c.act.is_empty() else 14.0):
			puff(p, 1, Color(0.6, 0.5, 0.36, 0.35), 0.8, 0.7)
		if c.working and c.chop.x >= 0 and _rng.randf() < delta * 7.0:   # chips fly
			var chip := Color(0.75, 0.58, 0.34, 1.0) if sim.map.at(c.chop) == FeudMap.WOODS else Color(0.72, 0.7, 0.66, 1.0)
			_dust.append([_at(p.lerp(c.work_at, 0.6), 1.0), Vector3(_rng.randf_range(-2, 2), _rng.randf_range(1.5, 3.5), _rng.randf_range(-2, 2)), 0.0, 0.5, 0.22, chip, 0.0, 0.0])
		if c.mending and _rng.randf() < delta * 2.0:
			_dust.append([_at(p + _scatter(0.6), 1.6), Vector3(0, 1.3, 0), 0.0, 0.8, 0.3, Color(0.6, 1.0, 0.5, 0.9), 1.0, 0.0])
		var on := selected.has(c.id)
		var r := c.radius * (1.3 if c.radius < 1.4 else 1.1)
		if on:
			rings = _ring(rings, r, p, height(p) + 0.12, Color(0.75, 1.0, 0.7, 1.0))
		elif c.buff <= 0.0:
			rings = _ring(rings, r, p, height(p) + 0.1, Color(SIDE_COLORS[c.side], 0.42))
		if c.buff > 0.0:
			rings = _ring(rings, r * (1.25 if on else 1.05), p, height(p) + 0.14, Color(1.0, 0.82, 0.3, 1.0))
	for id: int in selected:
		var b: FeudSim.Building = sim.buildings.get(id)
		if b != null and rings < MAX_RINGS:
			var r := b.size.x * FeudMap.TILE * 0.72
			_rings.set_instance_transform(rings, Transform3D(Basis.from_scale(Vector3(r, 0.4, r)), _at(b.pos, 0.15)))
			_rings.set_instance_color(rings, Color(0.75, 1.0, 0.7, 1.0))
			rings += 1
	_rings.visible_instance_count = rings
	for type: int in _men:
		(_men[type] as MultiMesh).visible_instance_count = count[type]
	# The fallen lie a while, then sink.
	var n := 0
	for i in range(_dead.size() - 1, -1, -1):
		var f: Array = _dead[i]
		f[2] += delta
		if f[2] > 26.0:
			_dead.remove_at(i)
			continue
		var fall := minf(1.0, f[2] * 4.0)
		var b := Basis(Vector3.UP, -float(f[1])) * Basis(Vector3.RIGHT, -(1.0 - fall) * 1.4)
		_fallen.set_instance_transform(n, Transform3D(b.scaled(Vector3.ONE * MAN), _at(f[0], height(f[0]) - maxf(0.0, f[2] - 22.0) * 0.12)))
		_fallen.set_instance_custom_data(n, Color(0, 0, 0, float(f[3])))
		n += 1
	_fallen.visible_instance_count = n

func _draw_buildings(delta: float) -> void:
	for b: FeudSim.Building in sim.buildings.values():
		var k: Body = _bodies.get(b.id)
		if k == null:
			continue
		k.root.visible = shows_house(b)
		if not k.root.visible:
			continue
		if b.hp < k.hp - 0.5:
			k.mat.set_shader_parameter("flash", 0.35)
		elif k.mat.get_shader_parameter("flash") != null:
			k.mat.set_shader_parameter("flash", maxf(0.0, float(k.mat.get_shader_parameter("flash")) - delta * 3.0))
		k.hp = b.hp
		if k.scaffold != null and b.done():
			k.scaffold.queue_free()
			k.scaffold = null
		k.model.scale = Vector3(1, clampf(b.progress, 0.04, 1.0), 1)
		if b.type == D.Build.MANOR and b.done() and k.sails == null:
			k.sails = MeshInstance3D.new()
			k.sails.mesh = FeudMeshes.sails()
			k.sails.material_override = _paint(0.9)
			k.sails.position = Vector3(-2.0, 4.6, -0.8)
			k.sails.scale = Vector3.ONE * 1.25
			k.model.add_child(k.sails)
		if b.type == D.Build.MANOR and k.sails != null:
			k.sails.rotation.z += delta * 1.3
		if b.type == D.Build.SMITHY and b.done() and not b.queue.is_empty() and _rng.randf() < delta * 9.0:
			_dust.append([_at(b.pos + Vector2(0.6, 1.7) + _scatter(0.3), 1.1), Vector3(_rng.randf_range(-1.5, 1.5), _rng.randf_range(1.5, 3.5), _rng.randf_range(0, 1.5)), 0.0, 0.45, 0.16, Color(1.0, 0.7, 0.25, 1.0), 1.0, 0.0])
		if b.type == D.Build.FARM:
			var level := 0 if b.fields.size() < 4 else (1 if b.fields.size() < 8 else 2)
			if level > k.level:   # a farm never shrinks again
				k.level = level
				k.model.mesh = FeudMeshes.building(b.type, level)
				puff(b.pos, 10, Color(0.8, 0.7, 0.5, 0.55), 2.4, 1.1)
			if k.level == 2:
				if k.sails == null:
					k.sails = MeshInstance3D.new()
					k.sails.mesh = FeudMeshes.sails()
					k.sails.material_override = _paint(0.9)
					k.sails.position = Vector3(-2.0, 3.6, -0.9)
					k.model.add_child(k.sails)
				k.sails.rotation.z += delta * 1.1
		# Smoke from a hurt building, and from hearths.
		var hurt := 1.0 - b.hp / b.hp_max
		if b.done() and hurt > 0.4 and _rng.randf() < delta * (4.0 + hurt * 8.0):
			var at := b.pos + _scatter(b.size.x * 0.7)
			_dust.append([_at(at, 2.0), Vector3(0.6, 2.2, 0.2), 0.0, 1.8, 1.5, Color(0.16, 0.14, 0.13, 0.6), 0.0, 1.4])
			if hurt > 0.6:
				_flame(at, 1.6)
		elif b.done() and b.type in [D.Build.FARM, D.Build.YARD, D.Build.MANOR, D.Build.SMITHY] and _rng.randf() < delta * 1.4:
			_dust.append([_at(b.pos + Vector2(-1.8, 0.8), 3.7), Vector3(0.5, 1.2, 0.1), 0.0, 2.4, 0.7, Color(0.85, 0.85, 0.85, 0.28), 0.0, 1.5])

func _flame(at: Vector2, y: float) -> void:
	_dust.append([_at(at, y), Vector3(0.2, 2.4, 0.0), 0.0, 0.6, 1.1, Color(1.0, 0.5, 0.12, 0.85), 1.0, -0.8])

func _draw_fields(delta: float) -> void:
	var n := 0
	for f: Vector2i in sim.fields:
		if n >= _plots.instance_count:
			break
		if eyes >= 0 and not shows_house(sim.buildings[sim.fields[f]]):
			continue
		var age := float(_field_age.get(f, 30.0)) + delta
		_field_age[f] = age
		var p := FeudMap.block_center(f)
		var rich := sim.field_yield(f) > 1.0
		var turn := Basis(Vector3.UP, PI * 0.5 * ((f.x * 7 + f.y * 3) % 2))
		_plots.set_instance_transform(n, Transform3D(turn, _at(p, 0.1)))
		var grown := clampf(age / 45.0, 0.0, 1.0)
		var h := grown * (0.95 if rich else 0.5)
		_crops.set_instance_transform(n, Transform3D(turn.scaled(Vector3(1, maxf(0.02, h), 1)), _at(p, 0.2)))
		var gold := Color("#c9983a") if rich else Color("#948453")
		_crops.set_instance_color(n, Color("#5f8f35").lerp(gold, smoothstep(0.45, 1.0, grown)))
		n += 1
	_plots.visible_instance_count = n
	_crops.visible_instance_count = n
	for i in range(_burning.size() - 1, -1, -1):
		var b: Array = _burning[i]
		b[1] -= delta
		if b[1] <= 0.0:
			_burning.remove_at(i)
		elif _rng.randf() < delta * 14.0 * minf(1.0, b[1] * 0.4):
			var at: Vector2 = b[0] + _scatter(2.0)
			_flame(at, 0.4)
			if _rng.randf() < 0.5:
				_dust.append([_at(at, 1.2), Vector3(0.7, 2.6, 0.2), 0.0, 2.2, 1.5, Color(0.14, 0.12, 0.11, 0.5), 0.0, 1.6])

func _draw_spoils() -> void:
	var n := 0
	for p: Dictionary in sim.spoils:
		if eyes >= 0 and not sim.been(eyes, p.pos):
			continue
		var pieces := clampi(int(ceil(float(p.iron) / 5.0)), 1, 9)
		for i in pieces:
			if n >= MAX_ARMS:
				break
			var a := i * 2.4 + float(p.seed)
			var at: Vector2 = (p.pos as Vector2) + Vector2.from_angle(a) * (0.32 * sqrt(i) * 1.8)
			_arms.set_instance_transform(n, Transform3D(Basis(Vector3.UP, a * 3.0).scaled(Vector3.ONE * 1.25), _at(at, height(at) + 0.08 + 0.03 * (i % 3))))
			n += 1
		if _rng.randf() < 0.006 * pieces:   # a glint
			_dust.append([_at((p.pos as Vector2) + _scatter(1.0), 0.6), Vector3(0, 0.6, 0), 0.0, 0.45, 0.4, Color(1.0, 0.95, 0.7, 0.95), 1.0, 0.0])
	_arms.visible_instance_count = n

func _draw_arrows(delta: float) -> void:
	var n := 0
	var stones := 0
	for i in range(_volleys.size() - 1, -1, -1):
		var a: Array = _volleys[i]
		a[2] += delta
		var t: float = a[2] / a[3]
		if t >= 1.0:
			_volleys.remove_at(i)
			continue
		if t < 0.0 or n >= MAX_ARROWS:
			continue
		var from: Vector2 = a[0]
		var to: Vector2 = a[1]
		if a[4]:
			if stones < 40:
				var up := from.distance_to(to) * 1.1 * t * (1.0 - t) + 6.0 * (1.0 - t)
				_stones.set_instance_transform(stones, Transform3D(Basis(Vector3(1, 0.4, 0).normalized(), t * 9.0).scaled(Vector3.ONE * float(a[5])), _at(from.lerp(to, t), up)))
				stones += 1
			continue
		var arc := from.distance_to(to) * 0.22 * (float(a[6]) if a.size() > 6 else 1.0)
		var p := _at(from.lerp(to, t), 1.6 + 4.0 * arc * t * (1.0 - t) - 1.2 * t)
		var v := _at(to - from, 4.0 * arc * (1.0 - 2.0 * t) - 1.2)
		if v.length_squared() > 0.001:
			_arrows.set_instance_transform(n, Transform3D(Basis.looking_at(v.normalized(), Vector3.UP if absf(v.normalized().y) < 0.99 else Vector3.RIGHT), p))
			n += 1
	_arrows.visible_instance_count = n
	_stones.visible_instance_count = stones

func _draw_puffs(delta: float) -> void:
	if _dust.size() > MAX_PUFFS:
		_dust = _dust.slice(_dust.size() - MAX_PUFFS)
	var n := 0
	var live := []
	for q: Array in _dust:
		q[2] += delta
		var t: float = q[2] / q[3]
		if t >= 1.0:
			continue
		live.append(q)
		q[0] += (q[1] as Vector3) * delta
		q[1] *= 1.0 - minf(1.0, delta * 1.2)
		var s: float = q[4] * (1.0 + float(q[7]) * t)
		_puffs.set_instance_transform(n, Transform3D(Basis.from_scale(Vector3(s, s, s)), q[0]))
		var c: Color = q[5]
		c.a *= (1.0 - t) * minf(1.0, t * 8.0 + 0.3)
		_puffs.set_instance_color(n, c)
		_puffs.set_instance_custom_data(n, Color(q[6], 0, 0, 0))
		n += 1
	_dust = live
	_puffs.visible_instance_count = n
