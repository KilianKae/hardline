class_name FeudMeshes
extends RefCounted
## Feudline's models. They come from Blender (tools/gen_feud_models.py writes assets/feud); only the
## wheat is made here. The paint is the vertex colour, and cloth takes the side's colour
## (assets/shaders/feud_figure.gdshader). Models face +z.

const D = preload("res://scripts/feud/feud_data.gd")

const SOLDIERS := {D.Unit.LORD: "lord", D.Unit.MASONS: "mason", D.Unit.SPEARS: "spearman", D.Unit.ARCHERS: "archer", D.Unit.RIDERS: "rider",
	D.Unit.ARMS: "man_at_arms", D.Unit.CROSSBOWS: "crossbow", D.Unit.KNIGHTS: "knight", D.Unit.AXES: "axeman", D.Unit.MONKS: "monk",
	D.Unit.TREBUCHET: "trebuchet", D.Unit.WARWOLF: "warwolf", D.Unit.BASTION: "bastion", D.Unit.ELEPHANTS: "elephant"}
const FEW := [D.Unit.LORD, D.Unit.TREBUCHET, D.Unit.WARWOLF, D.Unit.BASTION, D.Unit.ELEPHANTS]   # never so many that they need a plain one
const BUILDINGS := {D.Build.MINE: "mine", D.Build.YARD: "yard", D.Build.TOWER: "tower", D.Build.CASTLE: "castle", D.Build.DEEP: "deep",
	D.Build.SMITHY: "smithy", D.Build.MANOR: "manor", D.Build.WORKS: "works", D.Build.MARKET: "market"}

static var _cache := {}

static func model(name: String) -> Mesh:
	if not _cache.has(name):
		var root := (load("res://assets/feud/%s.glb" % name) as PackedScene).instantiate()
		_cache[name] = (root.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh
		root.free()
	return _cache[name]

static func clear_cache() -> void:
	_cache.clear()

## `far`: a plainer one for the view from high above.
static func soldier(type: int, far := false) -> Mesh:
	return model(SOLDIERS[type] + ("_far" if far and not type in FEW else ""))

## `level`: farms grow a barn and then a windmill's body (its sails turn: model("sails")).
static func building(type: int, level := 0) -> Mesh:
	return model("farm%d" % level if type == D.Build.FARM else BUILDINGS[type])

static func tree(kind: int, far := false) -> Mesh:
	return model("tree%d%s" % [kind, "_far" if far else ""])

## Five rows of single stalks. `far`: fewer and broader ones.
static func crop(far := false) -> Mesh:
	var key := "crop_far" if far else "crop"
	if _cache.has(key):
		return _cache[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var luck := RandomNumberGenerator.new()
	luck.seed = 7
	for i in 5:
		for j in (14 if far else 60):
			var at := Vector3(luck.randf_range(-1.72, 1.72), 0, i * 0.72 - 1.44 + luck.randf_range(-0.19, 0.19))
			var turn := luck.randf() * TAU
			var side := Vector3(cos(turn), 0, sin(turn)) * (0.21 if far else 0.085)
			var top := at + Vector3(luck.randf_range(-0.1, 0.1), luck.randf_range(0.7, 1.08), luck.randf_range(-0.1, 0.1))
			var ear := at.lerp(top, 0.62)
			st.set_color(Color.WHITE.darkened(luck.randf() * 0.25))
			_leaf(st, [at - side * 0.4, at + side * 0.4, ear + side], [0.0, 0.0, 0.62])
			_leaf(st, [at - side * 0.4, ear + side, ear - side], [0.0, 0.62, 0.62])
			_leaf(st, [ear - side, ear + side, top], [0.62, 0.62, 1.0])
	_cache[key] = st.commit()
	return _cache[key]

## A triangle; UV.y says how high up the stalk each corner is.
static func _leaf(st: SurfaceTool, p: Array, high: Array) -> void:
	st.set_normal(((p[2] as Vector3) - p[0]).cross((p[1] as Vector3) - p[0]).normalized())
	for i in 3:
		st.set_uv(Vector2(0, high[i]))
		st.add_vertex(p[i])
