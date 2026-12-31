class_name FeudView
extends Node3D
## Draws a FeudSim as a small 3D valley. Every unit is one man, drawn between
## the last two steps. Call before_step() and after_step() around each FeudSim.step(), and
## frame() every frame with how far the next step is (0-1). x is x, the sim's y is z.

const D = preload("res://scripts/feud/feud_data.gd")
## Sides 0, 2, 4 (the west) wear cold colours, 1, 3, 5 (the east) warm ones; also in feud_figure.gdshader.
const SIDE_COLORS := [Color("#4d86ff"), Color("#ff5348"), Color("#35d0c0"), Color("#ffa23a"), Color("#a678ff"), Color("#ff6fc0")]
const HIGHEST := 18.0      # no hill reaches so high
const MAN := 1.42          # soldiers are drawn a little larger than life
const MAX_MEN := 400
const MAX_RINGS := 700
const MAX_PUFFS := 700
const MAX_ARROWS := 400
const MAX_ARMS := 500
const MAX_FALLEN := 220
const FIGURE := preload("res://assets/shaders/feud_figure.gdshader")
const FOG := preload("res://assets/shaders/feud_fog.gdshader")
const SOLID := preload("res://assets/shaders/feud_solid.gdshader")
const GRASS := preload("res://assets/shaders/feud_grass.gdshader")
const CROP := preload("res://assets/shaders/feud_crop.gdshader")
const MASONRY := preload("res://assets/shaders/feud_masonry.gdshader")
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
var _noise: Texture2D
var _bare_img: Image        # a metre each: ploughed or built on, no grass
var _bare_tex: ImageTexture
var _bare_t := 0.0
var _far := false           # high above the plainer soldiers do
var _lawn: Array[Node3D] = []
var _growth := {}           # tile -> [[multimesh, which, its place]] of its trees or stones
var _gone: Array = []       # [tile, what it was] cleared, but not seen yet
var _falling: Array = []    # [multimesh, which, its place, age, way it falls (ZERO: a stone)]
var _land_img: Image
var _land_tex: ImageTexture
var _soil_tex: ImageTexture
var _soil_img: Image
var _land_mat: ShaderMaterial
var _lift_tex: ImageTexture   # the height of each tile's corners, where there are hills
var _plain_woods := false
var _woods: Array[Array] = []   # [multimesh, kind of tree]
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
	mat.set_shader_parameter("noise", _noise)
	for type: int in D.UNITS:
		_men[type] = _multi(FeudMeshes.soldier(type), MAX_MEN if type >= D.Unit.SPEARS and not D.UNITS[type].has("great") else 120 * FeudMap.lands, mat)
	_fallen = _multi(FeudMeshes.model("fallen"), MAX_FALLEN, mat)
	_arms = _multi(FeudMeshes.model("arms"), MAX_ARMS, _paint(0.35, 0.6))
	_plots = _multi(FeudMeshes.model("plot"), 400 * FeudMap.lands, _solid(FeudMeshes.model("plot")))
	var wheat := ShaderMaterial.new()
	wheat.shader = CROP
	wheat.set_shader_parameter("noise", _noise)
	_crops = _multi(FeudMeshes.crop(), 400 * FeudMap.lands, wheat, false, true)
	var shaft := BoxMesh.new()
	shaft.size = Vector3(0.06, 0.06, 1.1)
	_arrows = _multi(shaft, MAX_ARROWS, _plain(Color("#e8dcc0")), false)
	_stones = _multi(FeudMeshes.model("stone"), 40, _paint(0.95))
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

func _enter_tree() -> void:
	get_viewport().size_changed.connect(_fit)
	_fit()

func _fit() -> void:
	FeudLook.dress(get_viewport())

## The preset was changed in the menu.
func redress() -> void:
	_fit()
	FeudLook.light(_env, sun)
	_plant()

## Tells shadows and haze how far the camera is; feudline.gd and the menu move it.
func seen_from(dist: float, high := 0.0) -> void:
	FeudLook.see(_env, sun, dist, high)
	var plain := dist > (58.0 if _plain_woods else 64.0)   # forests are most of the picture: sooner than the men
	if plain != _plain_woods:
		_plain_woods = plain
		for e: Array in _woods:
			(e[0] as MultiMesh).mesh = FeudMeshes.tree(e[1], plain)
	var far := dist > (62.0 if _far else 68.0)
	if far != _far:
		_far = far
		for type: int in _men:
			(_men[type] as MultiMesh).mesh = FeudMeshes.soldier(type, far)
		_crops.mesh = FeudMeshes.crop(far)

func _exit_tree() -> void:
	get_viewport().size_changed.disconnect(_fit)
	FeudLook.give_back(get_viewport())
	FeudMeshes.clear_cache()

# --- The valley --------------------------------------------------------------------------

func _light() -> void:
	FeudLook.light(_env, sun)
	var we := WorldEnvironment.new()
	we.environment = _env
	add_child(we)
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
	_noise = _noise_tex()
	var noise := _noise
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
				FeudMap.BRIDGE: c.r = float(absf(x + 0.5 - sim.map.river_x(y + 0.5)) < float(sim.map.valley.river[0]))
			img.set_pixel(x, y, c)
	for y in FeudMap.BH:
		for x in FeudMap.BW:
			var s := sim.map.soil[y * FeudMap.BW + x]
			_soil_img.set_pixel(x, y, Color(1.0 if s == 2 else 0.0, 1.0 if s == 0 else 0.0, 0))
	# Trodden roads from each side's home to the fords.
	for f: Array in sim.map.valley.gates:
		for s in sim.sides.size():
			var row := int(f[0]) + s / 2 * FeudMap.LAND
			var ford := Vector2(sim.map.river_x(row), row)
			var from := Vector2(FeudMap.base(s))
			var legs := PackedVector2Array([from])
			if sim.map.hilly:   # up the ramps, not up the walls
				for p in sim.map.path(FeudMap.center(FeudMap.base(s)), FeudMap.center(Vector2i(ford)), true):
					legs.append(p / FeudMap.TILE)
			else:
				legs.append(ford)
			var n := 260
			for i in n * (legs.size() - 1):
				var t := float(i % n) / n
				from = legs[i / n]
				ford = legs[i / n + 1]
				var p := from.lerp(ford, t) + (ford - from).orthogonal() * 0.05 * sin(t * TAU)
				var q := Vector2i(p)
				if FeudMap.inside(q) and img.get_pixelv(q).b == 0.0 and img.get_pixelv(q).r < 0.5 and not sim.map.at(q) in [FeudMap.CLIFF, FeudMap.BRIDGE]:
					var c := img.get_pixelv(q)
					c.a = 1.0
					img.set_pixelv(q, c)
	for y in FeudMap.H:   # bridgeheads are trodden bare
		for x in range(1, FeudMap.W - 1):
			if sim.map.at(Vector2i(x, y)) == FeudMap.BRIDGE:
				for q: Vector2i in [Vector2i(x - 1, y), Vector2i(x, y), Vector2i(x + 1, y)]:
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
	_land_mat.set_shader_parameter("colour", preload("res://assets/feud/ground_colour.webp"))
	_land_mat.set_shader_parameter("relief", preload("res://assets/feud/ground_relief.webp"))
	_land_mat.set_shader_parameter("size", FeudMap.SIZE)
	if sim.map.hilly:
		var up := Image.create_from_data(FeudMap.W + 1, FeudMap.H + 1, false, Image.FORMAT_RF, sim.map.lift.to_byte_array())
		up.convert(Image.FORMAT_RH)
		_lift_tex = ImageTexture.create_from_image(up)
		_land_mat.set_shader_parameter("lift", _lift_tex)
		_land_mat.set_shader_parameter("hilly", true)
		_bridges()
	# In squares, so that only those in the picture are drawn.
	var whole := FeudMap.SIZE + Vector2(120, 120)
	var parts := Vector2i((whole / 40.0).ceil())
	var one := whole / Vector2(parts)
	for y in parts.y:
		for x in parts.x:
			var m := PlaneMesh.new()
			m.size = one
			m.subdivide_width = int(one.x * 0.87)
			m.subdivide_depth = int(one.y * 0.87)
			var c := (Vector2(x, y) + Vector2(0.5, 0.5)) * one - Vector2(60, 60)
			m.center_offset = Vector3(c.x, 0, c.y)
			m.custom_aabb = AABB(Vector3(c.x - one.x * 0.5, -2, c.y - one.y * 0.5), Vector3(one.x, 3 + (HIGHEST if sim.map.hilly else 0.0), one.y))
			var land := MeshInstance3D.new()
			land.mesh = m
			land.material_override = _land_mat
			if not sim.map.hilly:
				land.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(land)
	_bare_img = Image.create(int(FeudMap.SIZE.x), int(FeudMap.SIZE.y), false, Image.FORMAT_R8)
	_bare_tex = ImageTexture.create_from_image(_bare_img)
	_plant()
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
	mat.set_shader_parameter("land", _land_tex)
	mat.set_shader_parameter("size", FeudMap.SIZE)
	mat.render_priority = -101   # before the fog, which lies over it
	water.material_override = mat
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water)

## A stone bridge of three arches over the gorge at each gate.
func _bridges() -> void:
	if not sim.map.valley.has("gorge"):
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var stone := Color("#a39a88")
	var top := float(sim.map.valley.base) + 0.1
	for k in FeudMap.lands:
		for g: Array in sim.map.valley.gates:
			var row := int(g[0]) + k * FeudMap.LAND
			var z0 := INF
			var z1 := -INF
			var x0 := INF
			var x1 := -INF
			for y in range(row - int(g[1]) - 1, row + int(g[1]) + 1):
				for x in FeudMap.W:
					if sim.map.at(Vector2i(x, y)) == FeudMap.BRIDGE:
						x0 = minf(x0, x * FeudMap.TILE)
						x1 = maxf(x1, (x + 1) * FeudMap.TILE)
						z0 = minf(z0, y * FeudMap.TILE)
						z1 = maxf(z1, (y + 1) * FeudMap.TILE)
			x0 -= 1.0
			x1 += 1.0
			z0 -= 0.7   # the low walls stand outside of where men walk
			z1 += 0.7
			var steps := 48
			var under := func(i: int) -> float:   # the arches, from pier to pier
				var u := absf(fposmod(float(i) / steps * 3.0, 1.0) * 2.0 - 1.0)
				return -1.5 if u > 0.8 else top - 5.4 + 4.4 * sqrt(1.0 - pow(u / 0.8, 2.0))
			for i in steps:
				var a := lerpf(x0, x1, float(i) / steps)
				var b := lerpf(x0, x1, float(i + 1) / steps)
				var la: float = under.call(i)
				var lb: float = under.call(i + 1)
				for z: Array in [[z0, -1.0], [z1, 1.0]]:
					_quad(st, [Vector3(a, la, z[0]), Vector3(b, lb, z[0]), Vector3(b, top, z[0]), Vector3(a, top, z[0])], Vector3(0, 0, z[1]), stone)
				var down := Vector3(lb - la, a - b, 0).normalized()
				_quad(st, [Vector3(a, la, z0), Vector3(b, lb, z0), Vector3(b, lb, z1), Vector3(a, la, z1)], down, stone.darkened(0.25))
			_quad(st, [Vector3(x0, top, z0), Vector3(x1, top, z0), Vector3(x1, top, z1), Vector3(x0, top, z1)], Vector3.UP, Color("#8d8270"))
			for z: float in [z0, z1 - 0.5]:   # low walls, a post at each pier
				_block(st, Vector3(x0, top - 0.3, z), Vector3(x1 - x0, 1.0, 0.5), stone)
				for i in 4:
					_block(st, Vector3(lerpf(x0, x1 - 0.9, i / 3.0), top - 0.5, z - 0.2), Vector3(0.9, 1.7, 0.9), stone.lightened(0.12))
	var node := MeshInstance3D.new()
	node.mesh = st.commit()
	var mat := ShaderMaterial.new()
	mat.shader = MASONRY
	mat.set_shader_parameter("noise", _noise)
	node.material_override = mat
	add_child(node)

func _quad(st: SurfaceTool, c: Array, normal: Vector3, color: Color) -> void:
	for i: int in [0, 1, 2, 0, 2, 3]:
		st.set_color(color)
		st.set_normal(normal)
		st.add_vertex(c[i])

func _block(st: SurfaceTool, o: Vector3, s: Vector3, color: Color) -> void:
	var x := Vector3(s.x, 0, 0)
	var y := Vector3(0, s.y, 0)
	var z := Vector3(0, 0, s.z)
	for f: Array in [[o, x, y, Vector3.FORWARD], [o + z, x, y, Vector3.BACK], [o, z, y, Vector3.LEFT], [o + x, z, y, Vector3.RIGHT], [o + y, x, z, Vector3.UP]]:
		_quad(st, [f[0], f[0] + f[1], f[0] + f[1] + f[2], f[0] + f[2]], f[3], color)

## Grass over the whole valley, in blocks the camera leaves out when it does not see them.
func _plant() -> void:
	for n in _lawn:
		n.queue_free()
	_lawn.clear()
	var many: int = FeudLook.level().grass
	if many == 0:
		return
	var mat := ShaderMaterial.new()
	mat.shader = GRASS
	for k: Array in [["lift", _lift_tex], ["hilly", sim.map.hilly], ["noise", _noise], ["land", _land_tex], ["soil", _soil_tex], ["bare", _bare_tex], ["size", FeudMap.SIZE], ["seen", FeudLook.GRASS_SEEN]]:
		mat.set_shader_parameter(k[0], k[1])
	var tuft := FeudLook.tuft()
	# Four different patches, each laid out again and again, turned.
	var luck := RandomNumberGenerator.new()
	luck.seed = 4
	var patches: Array[MultiMesh] = []
	for i in 4:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = tuft
		mm.instance_count = many
		for k in many:
			var p := Vector2(luck.randf() - 0.5, luck.randf() - 0.5) * FeudLook.BLOCK
			var s := luck.randf_range(0.7, 1.35)
			mm.set_instance_transform(k, Transform3D(Basis(Vector3.UP, luck.randf() * TAU).scaled(Vector3(s, s, s)), Vector3(p.x, -0.08, p.y)))
		patches.append(mm)
	for y in int(ceilf(FeudMap.SIZE.y / FeudLook.BLOCK)):
		for x in int(ceilf(FeudMap.SIZE.x / FeudLook.BLOCK)):
			var node := MultiMeshInstance3D.new()
			node.multimesh = patches[luck.randi() % 4]
			node.material_override = mat
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var mid := (Vector2(x, y) + Vector2(0.5, 0.5)) * FeudLook.BLOCK
			node.position = Vector3(mid.x, 0, mid.y)   # the shader lifts each tuft
			if sim.map.hilly:
				node.custom_aabb = AABB(Vector3(-9, -1, -9), Vector3(18, HIGHEST, 18))
			node.rotation.y = PI * 0.5 * (luck.randi() % 4)
			node.visibility_range_end = FeudLook.GRASS_SEEN + FeudLook.BLOCK
			add_child(node)
			_lawn.append(node)

## Marks where houses and fields stand, as far as the player knows.
func _draw_bare(delta: float) -> void:
	_bare_t -= delta
	if _bare_t > 0.0 or _lawn.is_empty():
		return
	_bare_t = 0.5
	var was := _bare_img.get_data()
	_bare_img.fill(Color.BLACK)
	for b: FeudSim.Building in sim.buildings.values():
		if shows_house(b):
			var half := Vector2(b.size) * FeudMap.TILE * 0.5
			_bare_img.fill_rect(Rect2i(Vector2i(b.pos - half), Vector2i(half * 2.0)), Color.WHITE)
	for f: Vector2i in sim.fields:
		if sim.buildings.has(sim.fields[f]) and shows_house(sim.buildings[sim.fields[f]]):
			_bare_img.fill_rect(Rect2i(Vector2i(FeudMap.block_center(f)) - Vector2i(2, 2), Vector2i(4, 4)), Color.WHITE)
	if _bare_img.get_data() != was:
		_bare_tex.update(_bare_img)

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
			if out and not sim.map.valley.river.is_empty() and absf(x - sim.map.river_x(clampf(y, 0, FeudMap.H))) < 5.0 + (5.0 if sim.map.valley.has("gorge") else 0.0):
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
			elif kind == FeudMap.CLIFF:   # nobody gets there: boulders on the walls, pines on the tops
				var wall := sim.map.steepness(t) > FeudMap.TOO_STEEP
				if _rng.randf() < (0.1 if wall else 0.3):
					var at := p + Vector2(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1))
					var s := _rng.randf_range(0.4, 0.9) if wall else _rng.randf_range(0.7, 1.2)
					var b := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s, s))
					if wall:
						rocks.append(Transform3D(b, _at(at, -0.3)))
					elif sim.map.height(at) > 3.0:
						trees[0].append(Transform3D(b, _at(at, -0.1)))
			elif kind == FeudMap.ROCK:
				var s := _rng.randf_range(0.9, 1.9)
				on[t] = [[2, rocks.size()]]
				rocks.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s * _rng.randf_range(0.7, 1.4), s)), _at(p, 0.2)))
	var lists := [trees[0], trees[1], rocks]
	var drawn := [_still(FeudMeshes.tree(0), trees[0], _solid(FeudMeshes.tree(0), true)), _still(FeudMeshes.tree(1), trees[1], _solid(FeudMeshes.tree(1), true)),
		_still(FeudMeshes.model("rock"), rocks, _solid(FeudMeshes.model("rock"), false, 1.0))]
	for kind in 2:
		var woods := {}
		for e: Array in drawn[kind]:
			woods[e[0]] = true
		for mm: MultiMesh in woods:
			_woods.append([mm, kind])
	for t: Vector2i in on:
		_growth[t] = (on[t] as Array).map(func(e: Array) -> Array: return drawn[e[0]][e[1]] + [lists[e[0]][e[1]]])
	var ores: Array[Transform3D] = []
	for v in sim.map.veins:
		ores.append(Transform3D(Basis.IDENTITY, _at((Vector2(v) + Vector2.ONE) * FeudMap.TILE)))
	_still(FeudMeshes.model("ore"), ores, _solid(FeudMeshes.model("ore")))

## Things that stay where they are, in squares of 32 m so that only those in the picture are drawn.
## Says for each which multimesh it is in, and where in it.
func _still(mesh: Mesh, list: Array, mat: Material) -> Array:
	var squares := {}
	for i in list.size():
		var o: Vector3 = (list[i] as Transform3D).origin
		(squares.get_or_add(Vector2i(floori(o.x / 32.0), floori(o.z / 32.0)), []) as Array).append(i)
	var places := []
	places.resize(list.size())
	for q: Vector2i in squares:
		var here: Array = squares[q]
		var mm := _multi(mesh, here.size(), mat)
		mm.custom_aabb = AABB(Vector3(q.x * 32.0 - 6.0, -4, q.y * 32.0 - 6.0), Vector3(44, 14 + (HIGHEST if sim.map.hilly else 0.0), 44))
		for k in here.size():
			mm.set_instance_transform(k, list[here[k]])
			places[here[k]] = [mm, k]
		mm.visible_instance_count = here.size()
	return places

func _solid(mesh: Mesh, leafy := false, moss := 0.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SOLID
	m.set_shader_parameter("noise", _noise)
	m.set_shader_parameter("leafy", 1.0 if leafy else 0.0)
	m.set_shader_parameter("moss", moss)
	m.set_shader_parameter("tall", maxf(0.5, mesh.get_aabb().end.y))
	return m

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

## `y` metres above the ground at p.
func _at(p: Vector2, y := 0.0) -> Vector3:
	return Vector3(p.x, height(p) + y, p.y)

## Where feet stand. Fords lie lower.
func height(p: Vector2) -> float:
	return sim.map.height(p) - (0.45 if sim.map.at(FeudMap.tile(p)) == FeudMap.FORD else 0.0)

## Leans what lies flat on the ground with it.
func _lean(p: Vector2) -> Basis:
	if not sim.map.hilly or sim.map.at(FeudMap.tile(p)) != FeudMap.SLOPE:
		return Basis.IDENTITY
	var up := Vector3(height(p - Vector2(1, 0)) - height(p + Vector2(1, 0)), 2.0, height(p - Vector2(0, 1)) - height(p + Vector2(0, 1))).normalized()
	return Basis(Quaternion(Vector3.UP, up))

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
	k.mat.set_shader_parameter("noise", _noise)
	k.mat.set_shader_parameter("side", b.side)
	k.model.mesh = FeudMeshes.building(b.type)
	k.model.material_override = k.mat
	k.root.add_child(k.model)
	k.scaffold = MeshInstance3D.new()
	k.scaffold.mesh = FeudMeshes.model("scaffold%d" % b.size.x)
	k.scaffold.material_override = _paint(0.9)
	k.root.add_child(k.scaffold)
	k.hp = b.hp
	k.root.position = _at(b.pos)
	# The gate faces the middle of the valley, a little towards the camera.
	k.model.rotation.y = 0.35 if b.side & 1 == 0 else -0.35
	if b.type in [D.Build.YARD, D.Build.CASTLE, D.Build.WORKS]:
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
		m.set_shader_parameter("noise", _noise)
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
	_draw_bare(delta)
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
		_rings.set_instance_transform(n, Transform3D((_lean(at) if sim.map.hilly else Basis.IDENTITY) * Basis.from_scale(Vector3(r, 0.4, r)), _at(at, y)))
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
		if w == null:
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
		var y := 0.0
		var turn := Basis(Vector3.UP, atan2(w.dir.x, w.dir.y))
		var lean := _lean(p)
		if horse or c.heavy:   # four feet or wheels stand along the slope
			turn = lean * turn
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
			rings = _ring(rings, r, p, 0.12, Color(0.75, 1.0, 0.7, 1.0))
		elif c.buff <= 0.0:
			rings = _ring(rings, r, p, 0.1, Color(SIDE_COLORS[c.side], 0.42))
		if c.buff > 0.0:
			rings = _ring(rings, r * (1.25 if on else 1.05), p, 0.14, Color(1.0, 0.82, 0.3, 1.0))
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
		var b := _lean(f[0]) * Basis(Vector3.UP, -float(f[1])) * Basis(Vector3.RIGHT, -(1.0 - fall) * 1.4)
		_fallen.set_instance_transform(n, Transform3D(b.scaled(Vector3.ONE * MAN), _at(f[0], -maxf(0.0, f[2] - 22.0) * 0.12)))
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
			k.sails.mesh = FeudMeshes.model("sails")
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
					k.sails.mesh = FeudMeshes.model("sails")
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
			_arms.set_instance_transform(n, Transform3D(Basis(Vector3.UP, a * 3.0).scaled(Vector3.ONE * 1.25), _at(at, 0.08 + 0.03 * (i % 3))))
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
				_stones.set_instance_transform(stones, Transform3D(Basis(Vector3(1, 0.4, 0).normalized(), t * 9.0).scaled(Vector3.ONE * float(a[5])), _between(from, to, t, up)))
				stones += 1
			continue
		var arc := from.distance_to(to) * 0.22 * (float(a[6]) if a.size() > 6 else 1.0)
		var p := _between(from, to, t, 1.6 + 4.0 * arc * t * (1.0 - t) - 1.2 * t)
		var v := Vector3(to.x - from.x, 4.0 * arc * (1.0 - 2.0 * t) - 1.2 + height(to) - height(from), to.y - from.y)
		if v.length_squared() > 0.001:
			_arrows.set_instance_transform(n, Transform3D(Basis.looking_at(v.normalized(), Vector3.UP if absf(v.normalized().y) < 0.99 else Vector3.RIGHT), p))
			n += 1
	_arrows.visible_instance_count = n
	_stones.visible_instance_count = stones

## On the way through the air, over whatever lies below.
func _between(from: Vector2, to: Vector2, t: float, y: float) -> Vector3:
	var p := from.lerp(to, t)
	return Vector3(p.x, lerpf(height(from), height(to), t) + y, p.y)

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
