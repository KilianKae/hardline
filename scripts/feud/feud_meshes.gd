class_name FeudMeshes
extends RefCounted
## Feudline's models, built from boxes, cones and roofs: soldiers, buildings, trees, spoils. The paint
## is the vertex colour; `CLOTH` takes the side's colour (assets/shaders/feud_figure.gdshader).
## Models face +z.

const D = preload("res://scripts/feud/feud_data.gd")

const CLOTH := Color(0.5, 0.5, 0.5, 0.0)
const CLOTH_DARK := Color(0.2, 0.2, 0.2, 0.0)
const SKIN := Color("#d9a57c")
const STEEL := Color("#aab2ba")
const IRON := Color("#6d747c")
const WOOD := Color("#7a5330")
const WOOD_DARK := Color("#523620")
const WOOD_PALE := Color("#a67c4c")
const LEATHER := Color("#5b3d27")
const STONE := Color("#a39c8f")
const STONE_DARK := Color("#7b756b")
const THATCH := Color("#c09a4d")
const TILE_ROOF := Color("#8a4632")
const PLASTER := Color("#d8c8a6")
const HORSE := Color("#6b4528")

var _v := PackedVector3Array()
var _n := PackedVector3Array()
var _c := PackedColorArray()
var _u := PackedVector2Array()
var part := 0.0   # UV.x of what is added next
var at := Transform3D.IDENTITY

static var _cache := {}

func tri(a: Vector3, b: Vector3, c: Vector3, color: Color, ua := 0.0, ub := 0.0, uc := 0.0) -> void:
	a = at * a
	b = at * b
	c = at * c
	var n := (c - a).cross(b - a).normalized()
	for p: Array in [[a, ua], [b, ub], [c, uc]]:
		_v.append(p[0])
		_n.append(n)
		_c.append(color)
		_u.append(Vector2(part, p[1]))

func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color) -> void:
	tri(a, b, c, color)
	tri(a, c, d, color)

## A box standing on y; `top` narrows its upper end.
func box(pos: Vector3, size: Vector3, color: Color, top := 1.0) -> void:
	var h := size * 0.5
	var lo: Array[Vector3] = []
	var hi: Array[Vector3] = []
	for s: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		lo.append(pos + Vector3(s.x * h.x, 0, s.y * h.z))
		hi.append(pos + Vector3(s.x * h.x * top, size.y, s.y * h.z * top))
	quad(hi[0], hi[1], hi[2], hi[3], color)
	for i in 4:
		var j := (i + 1) % 4
		quad(lo[i], lo[j], hi[j], hi[i], color.darkened(0.06 * (i % 2)) if color.a > 0.5 else color)

func tube(pos: Vector3, r0: float, r1: float, h: float, color: Color, sides := 7) -> void:
	for i in sides:
		var a := TAU * i / sides
		var b := TAU * (i + 1) / sides
		var p := Vector3(cos(a), 0, sin(a))
		var q := Vector3(cos(b), 0, sin(b))
		quad(pos + p * r0, pos + q * r0, pos + q * r1 + Vector3.UP * h, pos + p * r1 + Vector3.UP * h, color)
		if r1 > 0.0:
			tri(pos + Vector3.UP * h, pos + p * r1 + Vector3.UP * h, pos + q * r1 + Vector3.UP * h, color)

## A gable roof, its ridge along x.
func roof(pos: Vector3, size: Vector3, color: Color, wall := PLASTER) -> void:
	var x := size.x * 0.5
	var z := size.z * 0.5
	var a := pos + Vector3(-x, 0, -z)
	var b := pos + Vector3(x, 0, -z)
	var c := pos + Vector3(x, 0, z)
	var d := pos + Vector3(-x, 0, z)
	var e := pos + Vector3(-x, size.y, 0)
	var f := pos + Vector3(x, size.y, 0)
	quad(a, b, f, e, color)
	quad(c, d, e, f, color.darkened(0.1))
	tri(b, c, f, wall)
	tri(d, a, e, wall)

func flag(pos: Vector3, size: Vector2) -> void:
	part = 4.0
	for i in 3:
		var y0 := pos + Vector3(size.x * i / 3.0, 0, 0)
		var y1 := pos + Vector3(size.x * (i + 1) / 3.0, 0, 0)
		var u0 := i / 3.0
		var u1 := (i + 1) / 3.0
		var up := Vector3.UP * size.y
		tri(y0, y1, y1 + up, CLOTH, u0, u1, u1)
		tri(y0, y1 + up, y0 + up, CLOTH, u0, u1, u0)
	part = 0.0

func mesh() -> ArrayMesh:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = _v
	a[Mesh.ARRAY_NORMAL] = _n
	a[Mesh.ARRAY_COLOR] = _c
	a[Mesh.ARRAY_TEX_UV] = _u
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	return m

static func _made(key: String, make: Callable) -> ArrayMesh:
	if not _cache.has(key):
		var k := FeudMeshes.new()
		make.call(k)
		_cache[key] = k.mesh()
	return _cache[key]

static func clear_cache() -> void:
	_cache.clear()

# --- Soldiers ----------------------------------------------------------------------------

static func _man(k: FeudMeshes, y: float, tunic: Color, legs := true, sleeves := IRON) -> void:
	if legs:
		k.part = 1.0
		k.box(Vector3(-0.13, y, 0), Vector3(0.17, 0.75, 0.2), LEATHER)
		k.part = 2.0
		k.box(Vector3(0.13, y, 0), Vector3(0.17, 0.75, 0.2), LEATHER)
	k.part = 0.0
	k.box(Vector3(0, y + 0.55, 0), Vector3(0.56, 0.3, 0.38), tunic)
	k.box(Vector3(0, y + 0.8, 0), Vector3(0.5, 0.6, 0.32), tunic, 1.1)
	k.box(Vector3(0, y + 0.78, 0), Vector3(0.54, 0.09, 0.36), LEATHER)
	for x: float in [-0.32, 0.32]:
		k.box(Vector3(x, y + 0.78, 0.04), Vector3(0.16, 0.62, 0.2), sleeves, 1.15)
		k.box(Vector3(x, y + 0.7, 0.08), Vector3(0.13, 0.12, 0.14), SKIN)
	k.box(Vector3(0, y + 1.4, 0), Vector3(0.27, 0.3, 0.27), SKIN)

static func _spear(k: FeudMeshes, pos: Vector3, length: float, tilt: float) -> void:
	k.part = 3.0
	k.at = Transform3D(Basis(Vector3.RIGHT, tilt), pos)
	k.tube(Vector3(0, -length * 0.4, 0), 0.035, 0.035, length, WOOD_PALE, 4)
	k.tube(Vector3(0, length * 0.6, 0), 0.08, 0.0, 0.34, STEEL, 4)
	k.at = Transform3D.IDENTITY
	k.part = 0.0

static func _horse(k: FeudMeshes, coat: Color, cloth: bool) -> void:
	for i in 4:
		k.part = 5.0 if i % 3 == 0 else 6.0
		k.box(Vector3(-0.2 if i % 2 == 0 else 0.2, 0, -0.62 if i < 2 else 0.62), Vector3(0.17, 1.05, 0.19), coat.darkened(0.2), 1.2)
	k.part = 0.0
	k.box(Vector3(0, 0.95, 0), Vector3(0.58, 0.6, 1.75), coat, 0.88)
	if cloth:
		k.box(Vector3(0, 0.75, -0.1), Vector3(0.66, 0.84, 1.0), CLOTH, 0.88)
	k.at = Transform3D(Basis(Vector3.RIGHT, 0.55), Vector3(0, 1.3, 0.7))
	k.box(Vector3.ZERO, Vector3(0.3, 0.85, 0.42), coat, 0.75)
	k.at = Transform3D(Basis(Vector3.RIGHT, 1.9), Vector3(0, 2.0, 0.98))
	k.box(Vector3.ZERO, Vector3(0.24, 0.62, 0.27), coat, 0.7)
	k.at = Transform3D(Basis(Vector3.RIGHT, -2.6), Vector3(0, 1.5, -0.85))
	k.box(Vector3.ZERO, Vector3(0.13, 0.85, 0.13), coat.darkened(0.5), 0.6)
	k.at = Transform3D.IDENTITY

static func soldier(type: int) -> ArrayMesh:
	return _made("soldier%d" % type, _soldier.bind(type))

static func _soldier(k: FeudMeshes, type: int) -> void:
	match type:
		D.Unit.SPEARS:
			_man(k, 0.0, CLOTH)
			k.tube(Vector3(0, 1.6, 0), 0.22, 0.05, 0.22, STEEL, 7)
			k.tube(Vector3(0, 1.58, 0), 0.31, 0.24, 0.05, IRON, 7)
			_spear(k, Vector3(0.38, 1.05, 0.12), 2.7, 0.3)
			k.at = Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(-0.26, 1.02, 0.24))
			k.tube(Vector3.ZERO, 0.4, 0.36, 0.08, CLOTH, 8)
			k.tube(Vector3(0, 0.07, 0), 0.12, 0.03, 0.09, STEEL, 6)
			k.at = Transform3D.IDENTITY
		D.Unit.ARCHERS:
			_man(k, 0.0, Color("#7a6242"), true, Color("#8f7a55"))
			k.tube(Vector3(0, 1.56, -0.03), 0.23, 0.02, 0.32, CLOTH, 6)   # hood
			k.box(Vector3(0.12, 0.95, -0.24), Vector3(0.17, 0.6, 0.14), LEATHER)
			k.box(Vector3(0.12, 1.5, -0.24), Vector3(0.13, 0.14, 0.1), Color("#e8e0cc"))
			k.part = 3.0
			for i in 6:   # the bow, a bent stave
				var a := -0.9 + i * 0.36
				k.box(Vector3(-0.3, 1.1 + sin(a) * 0.78, 0.18 + cos(a) * 0.4), Vector3(0.06, 0.3, 0.07), WOOD_PALE)
			k.part = 0.0
		D.Unit.AXES:
			_man(k, 0.0, CLOTH, true, SKIN)   # bare arms
			k.box(Vector3(0, 1.28, -0.05), Vector3(0.74, 0.24, 0.46), Color("#4a3a2c"), 0.8)   # a fur on his shoulders
			k.box(Vector3(0, 1.38, 0.14), Vector3(0.2, 0.2, 0.08), Color("#8a5a2c"))           # beard
			k.box(Vector3(0, 1.66, -0.02), Vector3(0.31, 0.1, 0.31), Color("#8a5a2c"), 0.7)
			k.part = 3.0
			k.at = Transform3D(Basis(Vector3.RIGHT, 0.55), Vector3(0.38, 0.85, 0.12))
			k.box(Vector3.ZERO, Vector3(0.07, 1.5, 0.07), WOOD_PALE)
			k.box(Vector3(0, 1.1, 0.2), Vector3(0.07, 0.5, 0.42), STEEL.lightened(0.15), 0.8)
			k.box(Vector3(0, 1.2, -0.14), Vector3(0.07, 0.28, 0.22), STEEL, 0.8)
			k.at = Transform3D.IDENTITY
			k.part = 0.0
		D.Unit.MONKS:
			k.tube(Vector3(0, 0.05, 0), 0.4, 0.26, 1.35, Color("#efe7d2"), 8)   # a white habit
			k.box(Vector3(0, 0.3, 0.33), Vector3(0.24, 0.95, 0.05), CLOTH, 0.8)
			for x: float in [-0.3, 0.3]:
				k.box(Vector3(x, 0.8, 0.1), Vector3(0.19, 0.55, 0.26), Color("#e2d8c0"))
			k.box(Vector3(0, 1.4, 0.02), Vector3(0.27, 0.3, 0.27), SKIN)
			k.tube(Vector3(0, 1.45, -0.07), 0.24, 0.12, 0.3, CLOTH, 7)
			k.part = 3.0
			k.box(Vector3(0.42, 0.1, 0.2), Vector3(0.07, 2.2, 0.07), WOOD_PALE)
			k.box(Vector3(0.42, 1.95, 0.2), Vector3(0.44, 0.09, 0.08), Color("#f2c53d"))
			k.box(Vector3(0.42, 1.75, 0.2), Vector3(0.09, 0.6, 0.09), Color("#f2c53d"))
			k.part = 0.0
		D.Unit.RIDERS:
			_horse(k, HORSE, true)
			_man(k, 0.85, CLOTH, false)
			k.box(Vector3(-0.32, 0.9, 0.1), Vector3(0.16, 0.65, 0.2), LEATHER)
			k.box(Vector3(0.32, 0.9, 0.1), Vector3(0.16, 0.65, 0.2), LEATHER)
			k.tube(Vector3(0, 2.45, 0), 0.22, 0.04, 0.27, STEEL, 7)
			_spear(k, Vector3(0.42, 1.95, 0.4), 3.0, 1.15)
		D.Unit.ARMS:
			_man(k, 0.0, STEEL, true, STEEL)
			k.box(Vector3(0, 0.5, 0), Vector3(0.6, 0.85, 0.42), CLOTH, 0.95)   # surcoat
			k.box(Vector3(0, 1.4, 0), Vector3(0.36, 0.42, 0.36), STEEL)         # great helm
			k.box(Vector3(0, 1.62, 0.185), Vector3(0.3, 0.05, 0.02), Color("#1b1b1e"))
			k.box(Vector3(-0.32, 0.62, 0.3), Vector3(0.52, 0.8, 0.07), CLOTH, 1.0)
			k.box(Vector3(-0.32, 0.62, 0.34), Vector3(0.1, 0.8, 0.03), STEEL)
			k.part = 3.0
			k.at = Transform3D(Basis(Vector3.RIGHT, 0.5), Vector3(0.36, 0.85, 0.15))
			k.box(Vector3.ZERO, Vector3(0.1, 1.25, 0.05), STEEL.lightened(0.2), 0.6)
			k.box(Vector3(0, 0.08, 0), Vector3(0.34, 0.07, 0.09), Color("#c9a24a"))
			k.at = Transform3D.IDENTITY
			k.part = 0.0
		D.Unit.CROSSBOWS:
			_man(k, 0.0, CLOTH, true, IRON)
			k.box(Vector3(0, 0.8, 0.17), Vector3(0.44, 0.55, 0.05), LEATHER)
			k.tube(Vector3(0, 1.62, 0), 0.4, 0.34, 0.06, STEEL, 8)
			k.tube(Vector3(0, 1.66, 0), 0.24, 0.08, 0.2, STEEL, 7)
			k.box(Vector3(0, 0.55, -0.24), Vector3(0.7, 1.0, 0.08), WOOD)   # the big shield on his back
			k.part = 3.0
			k.box(Vector3(0.12, 1.12, 0.55), Vector3(0.1, 0.1, 0.95), WOOD_DARK)
			k.box(Vector3(0.12, 1.14, 0.95), Vector3(1.05, 0.08, 0.1), STEEL)
			k.part = 0.0
		D.Unit.KNIGHTS:
			_horse(k, Color("#3a3230"), true)
			k.box(Vector3(0, 0.35, 0.05), Vector3(0.7, 1.1, 1.75), CLOTH, 0.85)   # caparison
			_man(k, 0.85, STEEL, false, STEEL)
			k.box(Vector3(0, 1.4, 0), Vector3(0.6, 0.75, 0.4), CLOTH_DARK, 0.95)
			k.box(Vector3(0, 2.26, 0), Vector3(0.36, 0.44, 0.36), STEEL)
			k.tube(Vector3(0, 2.7, -0.05), 0.07, 0.16, 0.42, CLOTH, 5)   # plume
			k.box(Vector3(-0.42, 1.35, 0.2), Vector3(0.08, 0.75, 0.55), CLOTH)
			_spear(k, Vector3(0.42, 1.95, 0.5), 3.9, 1.4)
		D.Unit.TREBUCHET, D.Unit.WARWOLF:
			for x: float in [-1.0, 1.0]:
				k.box(Vector3(x, 0.25, 0), Vector3(0.3, 0.3, 4.6), WOOD)
				for z: float in [-1.0, 1.0]:
					k.at = Transform3D(Basis(Vector3.RIGHT, -z * 0.5), Vector3(x, 0.4, z * 1.7))
					k.box(Vector3.ZERO, Vector3(0.24, 3.5, 0.24), WOOD_DARK)
					k.at = Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3(x * 1.35, 0.5, z * 1.8))
					k.tube(Vector3(0, -0.1, 0), 0.5, 0.5, 0.2, WOOD_PALE, 8)
			k.at = Transform3D.IDENTITY
			for z: float in [-1.8, 0.0, 1.8]:
				k.box(Vector3(0, 0.25, z), Vector3(2.2, 0.22, 0.24), WOOD)
			k.at = Transform3D(Basis(Vector3.RIGHT, -0.85), Vector3(0, 3.35, 0))
			k.box(Vector3(0, -1.3, 0), Vector3(0.28, 5.6, 0.28), WOOD_PALE, 0.6)
			k.at = Transform3D.IDENTITY
			k.box(Vector3(0, 1.3, 1.0), Vector3(1.3, 1.1, 1.0), IRON)
			k.box(Vector3(0, 1.6, 1.0), Vector3(1.36, 0.3, 1.06), CLOTH)
			for p: Vector3 in [Vector3(-1.9, 0, -0.8), Vector3(1.9, 0, 0.4), Vector3(1.8, 0, -1.6)]:
				k.at = Transform3D(Basis.IDENTITY, p)
				k.box(Vector3.ZERO, Vector3(0.4, 0.75, 0.25), LEATHER)
				k.box(Vector3(0, 0.7, 0), Vector3(0.55, 0.7, 0.35), CLOTH)
				k.box(Vector3(0, 1.4, 0), Vector3(0.27, 0.3, 0.27), SKIN)
			k.at = Transform3D.IDENTITY
			k.tube(Vector3(-1.0, 0.5, -2.2), 0.05, 0.04, 3.2, WOOD_DARK, 4)
			k.flag(Vector3(-1.0, 2.9, -2.2), Vector2(1.1, 0.75))
		D.Unit.BASTION:
			for x: float in [-1.0, 1.0]:
				for z: float in [-2.2, 0.0, 2.2]:
					k.at = Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3(x * 2.75, 0.85, z))
					k.tube(Vector3(0, -0.2, 0), 0.9, 0.9, 0.4, WOOD_DARK, 10)
					k.tube(Vector3(0, -0.26, 0), 0.3, 0.3, 0.52, IRON, 7)
			k.at = Transform3D.IDENTITY
			k.box(Vector3(0, 0.8, 0), Vector3(5.2, 0.5, 6.8), WOOD_DARK)
			k.box(Vector3(0, 1.3, 0), Vector3(5.0, 2.8, 6.2), WOOD, 0.95)
			for z: float in [-2.6, -1.3, 0.0, 1.3, 2.6]:   # iron bands
				for x: float in [-2.48, 2.48]:
					k.box(Vector3(x, 1.3, z), Vector3(0.12, 2.8, 0.3), IRON)
			for x: float in [-1.5, 0.0, 1.5]:
				k.box(Vector3(x, 1.7, 3.12), Vector3(0.9, 2.0, 0.08), CLOTH)
			k.box(Vector3(0, 4.1, 0), Vector3(5.6, 0.3, 6.8), WOOD_DARK)
			_crown(k, Vector3(0, 4.4, 0), 2.6, 7, WOOD_PALE)
			k.box(Vector3(0, 4.2, -0.8), Vector3(3.2, 2.9, 3.4), WOOD_PALE, 0.96)
			for z: float in [-2.0, 0.4]:
				for x: float in [-1.62, 1.62]:
					k.box(Vector3(x, 5.3, z), Vector3(0.06, 0.9, 0.4), Color("#1d1712"))
			k.box(Vector3(0, 7.1, -0.8), Vector3(3.8, 0.25, 4.0), WOOD_DARK)
			_crown(k, Vector3(0, 7.3, -0.8), 1.7, 5, WOOD_PALE)
			for p: Vector3 in [Vector3(-1.9, 4.4, 2.2), Vector3(1.9, 4.4, 2.2), Vector3(0, 4.4, 2.4), Vector3(-0.8, 7.35, -0.2), Vector3(0.8, 7.35, -0.4)]:
				k.box(p + Vector3(0, 0.0, 0), Vector3(0.5, 0.9, 0.34), CLOTH)
				k.box(p + Vector3(0, 0.9, 0), Vector3(0.28, 0.34, 0.28), STEEL)
			k.at = Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 2.0, 3.0))   # the ram
			k.tube(Vector3.ZERO, 0.3, 0.3, 1.9, WOOD_DARK, 7)
			k.tube(Vector3(0, 1.9, 0), 0.42, 0.1, 0.6, IRON, 7)
			k.at = Transform3D.IDENTITY
			k.tube(Vector3(0, 7.3, -1.6), 0.09, 0.06, 3.8, WOOD_DARK, 5)
			k.flag(Vector3(0, 9.5, -1.6), Vector2(2.6, 1.5))
		D.Unit.ELEPHANTS:
			var hide := Color("#8b8580")
			for i in 4:
				k.part = 5.0 if i % 3 == 0 else 6.0
				k.box(Vector3(-0.62 if i % 2 == 0 else 0.62, 0, -1.05 if i < 2 else 1.05), Vector3(0.55, 1.5, 0.6), hide.darkened(0.15), 1.1)
			k.part = 0.0
			k.box(Vector3(0, 1.35, 0), Vector3(1.9, 1.75, 3.1), hide, 0.82)
			k.box(Vector3(0, 1.2, -0.1), Vector3(2.0, 1.75, 1.9), CLOTH, 0.84)
			k.box(Vector3(0, 1.75, 1.95), Vector3(1.15, 1.25, 1.1), hide, 0.85)   # head
			k.box(Vector3(0, 2.35, 2.52), Vector3(0.75, 0.5, 0.08), CLOTH)
			for x: float in [-0.95, 0.95]:
				k.box(Vector3(x, 1.75, 1.6), Vector3(0.62, 1.1, 0.12), hide.lightened(0.08), 1.15)   # ears
				k.at = Transform3D(Basis(Vector3.RIGHT, 1.15), Vector3(x * 0.42, 1.75, 2.45))
				k.tube(Vector3.ZERO, 0.11, 0.02, 1.35, Color("#efe6cf"), 5)
			k.at = Transform3D.IDENTITY
			k.part = 3.0
			for i in 4:   # trunk
				k.box(Vector3(0, 1.65 - i * 0.42, 2.6 + i * 0.1), Vector3(0.4 - i * 0.06, 0.46, 0.38 - i * 0.05), hide.darkened(0.06))
			k.part = 0.0
			k.box(Vector3(0, 3.0, -0.15), Vector3(1.6, 0.16, 1.8), WOOD_DARK)   # howdah
			for x: float in [-0.75, 0.75]:
				k.box(Vector3(x, 3.1, -0.15), Vector3(0.12, 0.6, 1.8), WOOD_PALE)
			for z: float in [-1.0, 0.7]:
				k.box(Vector3(0, 3.1, z), Vector3(1.6, 0.6, 0.12), WOOD_PALE)
			for p: Vector3 in [Vector3(-0.35, 3.1, 0.2), Vector3(0.35, 3.1, -0.5)]:
				k.box(p, Vector3(0.45, 0.95, 0.32), CLOTH)
				k.box(p + Vector3(0, 0.95, 0), Vector3(0.27, 0.32, 0.27), STEEL)
			_spear(k, Vector3(0.6, 4.0, 0.2), 2.6, 0.7)
			k.tube(Vector3(-0.6, 3.1, -0.9), 0.05, 0.04, 2.6, WOOD_PALE, 4)
			k.flag(Vector3(-0.6, 4.7, -0.9), Vector2(1.2, 0.9))
		D.Unit.MASONS:
			_man(k, 0.0, Color("#c9b68d"), true, Color("#b8a47a"))
			k.box(Vector3(0, 0.62, 0.18), Vector3(0.4, 0.62, 0.06), CLOTH)
			k.tube(Vector3(0, 1.62, 0), 0.36, 0.1, 0.16, THATCH, 8)
			k.part = 3.0
			k.at = Transform3D(Basis(Vector3.RIGHT, 0.5), Vector3(0.36, 0.85, 0.1))
			k.box(Vector3.ZERO, Vector3(0.06, 0.85, 0.06), WOOD_PALE)
			k.box(Vector3(0, 0.8, 0), Vector3(0.17, 0.18, 0.4), IRON)
			k.at = Transform3D.IDENTITY
			k.part = 0.0
		D.Unit.LORD:
			_horse(k, Color("#e6e0d4"), true)
			_man(k, 0.85, STEEL, false)
			k.box(Vector3(-0.32, 0.9, 0.1), Vector3(0.17, 0.65, 0.22), STEEL)
			k.box(Vector3(0.32, 0.9, 0.1), Vector3(0.17, 0.65, 0.22), STEEL)
			k.box(Vector3(0, 1.05, -0.36), Vector3(0.72, 1.15, 0.09), CLOTH, 0.7)   # cloak
			k.tube(Vector3(0, 2.44, 0), 0.23, 0.2, 0.2, Color("#f2c53d"), 6)
			for i in 6:
				var a := TAU * i / 6.0
				k.tube(Vector3(cos(a) * 0.2, 2.62, sin(a) * 0.2), 0.06, 0.0, 0.18, Color("#f2c53d"), 4)
			k.part = 3.0
			k.at = Transform3D(Basis(Vector3.RIGHT, 0.35), Vector3(0.45, 1.75, 0.25))
			k.box(Vector3.ZERO, Vector3(0.09, 1.35, 0.05), STEEL, 0.6)
			k.box(Vector3(0, 0.05, 0), Vector3(0.36, 0.08, 0.1), Color("#f2c53d"))
			k.at = Transform3D.IDENTITY
			k.part = 0.0
			k.tube(Vector3(-0.36, 0.9, -0.55), 0.045, 0.045, 3.4, WOOD_PALE, 5)
			k.flag(Vector3(-0.36, 3.1, -0.55), Vector2(1.3, 1.05))

# --- Buildings ---------------------------------------------------------------------------

static func _crown(k: FeudMeshes, pos: Vector3, half: float, n: int, color: Color) -> void:
	for i in n:
		var t := -half + (i + 0.5) * 2.0 * half / n
		if i % 2 == 0:
			for s: Vector3 in [Vector3(t, 0, half), Vector3(t, 0, -half), Vector3(half, 0, t), Vector3(-half, 0, t)]:
				k.box(pos + s, Vector3(0.55, 0.6, 0.55), color)

static func _cottage(k: FeudMeshes, pos: Vector3, size: Vector3, turn: float, thatch: Color) -> void:
	k.at = Transform3D(Basis(Vector3.UP, turn), pos)
	k.box(Vector3.ZERO, size, PLASTER)
	for sx: float in [-0.5, 0.0, 0.5]:
		k.box(Vector3(sx * size.x, 0, size.z * 0.5), Vector3(0.16, size.y, 0.12), WOOD_DARK)
	k.box(Vector3(size.x * 0.25, 0, size.z * 0.5 + 0.03), Vector3(0.6, 1.2, 0.1), WOOD_DARK)
	k.roof(Vector3(0, size.y - 0.05, 0), Vector3(size.x + 0.7, size.y * 0.95, size.z + 0.9), thatch)
	k.at = Transform3D.IDENTITY

## `level`: farms grow a barn and then a windmill's body (its sails turn: sails()).
static func building(type: int, level := 0) -> ArrayMesh:
	return _made("building%d_%d" % [type, level], _building.bind(type, level))

static func _building(k: FeudMeshes, type: int, level: int) -> void:
	match type:
		D.Build.KEEP:
			k.box(Vector3(0, -0.5, 0), Vector3(9.4, 1.1, 9.4), STONE_DARK, 0.97)
			k.box(Vector3(0, 0.5, 0), Vector3(8.4, 3.0, 8.4), STONE)
			_crown(k, Vector3(0, 3.5, 0), 3.95, 9, STONE)
			for x: float in [-1.0, 1.0]:
				for z: float in [-1.0, 1.0]:
					k.tube(Vector3(x * 4.0, 0, z * 4.0), 1.35, 1.2, 4.9, STONE.lightened(0.05), 9)
					k.tube(Vector3(x * 4.0, 4.9, z * 4.0), 1.65, 0.0, 1.9, TILE_ROOF, 9)
			k.box(Vector3(0, 3.0, 0), Vector3(4.4, 5.2, 4.4), STONE.lightened(0.08), 0.96)
			_crown(k, Vector3(0, 8.2, 0), 2.0, 5, STONE.lightened(0.08))
			k.box(Vector3(0, 0.5, 4.25), Vector3(1.7, 2.3, 0.25), WOOD_DARK)
			for x: float in [-2.4, 2.4]:
				k.box(Vector3(x, 1.1, 4.27), Vector3(0.9, 2.0, 0.08), CLOTH)
			for x: float in [-0.9, 0.9]:
				k.box(Vector3(x, 5.6, 2.16), Vector3(0.35, 1.0, 0.12), Color("#2b2620"))
			k.tube(Vector3(0, 8.2, 0), 0.09, 0.06, 4.2, WOOD_DARK, 5)
			k.flag(Vector3(0, 10.9, 0), Vector2(2.6, 1.4))
		D.Build.MINE:
			k.tube(Vector3(0, 0, 0), 1.7, 1.4, 0.35, STONE_DARK, 9)
			k.tube(Vector3(0, 0.36, 0), 1.0, 1.0, 0.02, Color("#14100d"), 9)
			for x: float in [-1.0, 1.0]:
				for z: float in [-0.9, 0.9]:
					k.at = Transform3D(Basis(Vector3.BACK, x * 0.2) * Basis(Vector3.RIGHT, -z * 0.17), Vector3(x * 1.3, 0, z * 1.2))
					k.box(Vector3.ZERO, Vector3(0.2, 3.6, 0.2), WOOD)
			k.at = Transform3D.IDENTITY
			k.box(Vector3(0, 3.35, 0), Vector3(1.7, 0.2, 1.7), WOOD_DARK)
			k.roof(Vector3(0, 3.5, 0), Vector3(2.4, 0.9, 2.3), WOOD_PALE, WOOD)
			k.box(Vector3(1.45, 0, 1.5), Vector3(0.9, 0.5, 0.9), Color("#7d4f3c"), 0.6)
			k.box(Vector3(-1.5, 0, 1.5), Vector3(0.8, 0.42, 0.7), IRON, 0.6)
			k.tube(Vector3(-1.6, 0, -1.5), 0.06, 0.05, 3.0, WOOD_DARK, 4)
			k.flag(Vector3(-1.6, 2.2, -1.5), Vector2(1.0, 0.7))
		D.Build.DEEP:
			k.tube(Vector3(0, 0, 0), 2.0, 1.7, 0.4, STONE_DARK, 10)
			k.tube(Vector3(0, 0.41, 0), 1.1, 1.1, 0.02, Color("#14100d"), 9)
			for x: float in [-1.0, 1.0]:
				for z: float in [-1.0, 1.0]:
					k.at = Transform3D(Basis(Vector3.BACK, x * 0.16) * Basis(Vector3.RIGHT, -z * 0.12), Vector3(x * 1.45, 0, z * 1.3))
					k.box(Vector3.ZERO, Vector3(0.26, 5.6, 0.26), WOOD_DARK)
			k.at = Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3(0.15, 5.6, 0))   # the great wheel
			k.tube(Vector3.ZERO, 1.25, 1.25, 0.3, WOOD_PALE, 12)
			k.tube(Vector3(0, 0.31, 0), 0.9, 0.9, 0.02, WOOD_DARK, 12)
			k.at = Transform3D.IDENTITY
			k.box(Vector3(0, 5.3, 0), Vector3(1.6, 0.25, 1.6), WOOD)
			k.box(Vector3(1.6, 0, -1.2), Vector3(1.5, 1.7, 1.7), PLASTER)
			k.roof(Vector3(1.6, 1.65, -1.2), Vector3(1.9, 0.9, 2.1), TILE_ROOF)
			for p: Vector3 in [Vector3(1.7, 0, 1.7), Vector3(-1.7, 0, 1.6), Vector3(0.4, 0, 2.0)]:
				k.box(p, Vector3(1.0, 0.65, 0.9), Color("#7d4f3c"), 0.6)
			k.tube(Vector3(-1.8, 0, -1.7), 0.07, 0.05, 4.4, WOOD_DARK, 4)
			k.flag(Vector3(-1.8, 3.4, -1.7), Vector2(1.3, 0.9))
		D.Build.SMITHY:
			k.box(Vector3(0, -0.4, 0), Vector3(5.8, 0.46, 5.8), Color("#77705f"))
			k.box(Vector3(0, 0, -1.2), Vector3(4.6, 2.2, 2.8), STONE)
			k.roof(Vector3(0, 2.15, -1.2), Vector3(5.2, 1.7, 3.4), Color("#4f4a46"), STONE_DARK)
			k.box(Vector3(-1.6, 0, -1.4), Vector3(1.0, 5.0, 1.0), STONE_DARK, 0.85)
			for x: float in [-2.1, 2.1]:
				k.box(Vector3(x, 0, 2.2), Vector3(0.22, 2.0, 0.22), WOOD_DARK)
			k.at = Transform3D(Basis(Vector3.RIGHT, 0.32), Vector3(0, 2.2, 1.1))
			k.box(Vector3.ZERO, Vector3(4.9, 0.14, 2.7), WOOD)
			k.at = Transform3D.IDENTITY
			k.box(Vector3(-1.0, 0, 1.1), Vector3(1.3, 0.85, 1.0), STONE_DARK)
			k.box(Vector3(-1.0, 0.86, 1.1), Vector3(0.9, 0.08, 0.6), Color("#ff8a2a"))
			k.box(Vector3(0.7, 0, 1.7), Vector3(0.4, 0.55, 0.4), WOOD_DARK)
			k.box(Vector3(0.7, 0.55, 1.7), Vector3(0.95, 0.28, 0.4), IRON.darkened(0.3))
			for i in 3:
				k.at = Transform3D(Basis(Vector3.RIGHT, -0.25), Vector3(1.6 + i * 0.35, 0.0, 0.5))
				k.box(Vector3.ZERO, Vector3(0.1, 1.5, 0.06), STEEL, 0.6)
			k.at = Transform3D.IDENTITY
			k.tube(Vector3(2.6, 0, -2.6), 0.06, 0.05, 3.9, WOOD_DARK, 4)
			k.flag(Vector3(2.6, 3.0, -2.6), Vector2(1.1, 0.8))
		D.Build.MANOR:
			k.box(Vector3(0, -0.4, 0), Vector3(5.9, 0.46, 5.9), Color("#8d7b52"))
			k.box(Vector3(0.9, 0, 0.6), Vector3(3.6, 3.0, 2.6), PLASTER)
			for x: float in [-0.8, 0.3, 1.5, 2.6]:
				k.box(Vector3(x, 0, 1.93), Vector3(0.16, 3.0, 0.1), WOOD_DARK)
			k.box(Vector3(0.9, 1.45, 1.93), Vector3(3.6, 0.16, 0.1), WOOD_DARK)
			k.roof(Vector3(0.9, 2.95, 0.6), Vector3(4.3, 2.0, 3.4), TILE_ROOF)
			k.box(Vector3(2.2, 3.4, 0.0), Vector3(0.5, 1.9, 0.5), STONE_DARK)
			_cottage(k, Vector3(1.5, 0, -1.9), Vector3(2.6, 1.7, 1.6), 0.0, Color("#9c6b3a"))
			k.tube(Vector3(-2.0, 0, -1.9), 1.15, 0.8, 4.4, PLASTER, 8)
			k.tube(Vector3(-2.0, 4.4, -1.9), 1.1, 0.0, 1.3, TILE_ROOF, 8)
			for p: Vector3 in [Vector3(-2.2, 0, 1.0), Vector3(-1.5, 0, 2.2)]:
				k.tube(p, 0.65, 0.1, 1.1, Color("#d2ae58"), 7)
			k.tube(Vector3(2.75, 0, 2.6), 0.07, 0.05, 3.8, WOOD_DARK, 4)
			k.flag(Vector3(2.75, 2.8, 2.6), Vector2(1.2, 0.85))
		D.Build.MARKET:
			k.box(Vector3(0, -0.4, 0), Vector3(5.9, 0.46, 5.9), Color("#a08a5e"))
			var stripes := [CLOTH, Color("#e8dcc0")]
			for q: Array in [[Vector3(-1.6, 0, -1.5), 0.0], [Vector3(1.6, 0, -1.5), 0.0], [Vector3(-1.6, 0, 1.6), PI], [Vector3(1.7, 0, 1.5), PI]]:   # four stalls
				k.at = Transform3D(Basis(Vector3.UP, q[1]), q[0])
				k.box(Vector3(0, 0, 0.3), Vector3(2.1, 0.85, 0.8), WOOD)
				for x: float in [-1.05, 1.05]:
					for z: float in [-0.7, 0.75]:
						k.tube(Vector3(x, 0, z), 0.07, 0.06, 2.0 if z > 0.0 else 2.5, WOOD_DARK, 4)
				for i in 5:
					k.at = Transform3D(Basis(Vector3.UP, q[1]), q[0]) * Transform3D(Basis(Vector3.RIGHT, 0.32), Vector3(-0.96 + i * 0.48, 2.2, 0.02))
					k.box(Vector3.ZERO, Vector3(0.48, 0.08, 1.9), stripes[i % 2])
				k.at = Transform3D(Basis(Vector3.UP, q[1]), q[0])
				for i in 4:   # sacks and iron on the board
					k.box(Vector3(-0.75 + i * 0.5, 0.85, 0.3), Vector3(0.32, 0.26, 0.4), IRON if i % 2 == 0 else Color("#d2ae58"))
			k.at = Transform3D.IDENTITY
			k.tube(Vector3(0, 0, 0), 0.7, 0.62, 0.7, STONE, 8)   # the scales
			k.tube(Vector3(0, 0.7, 0), 0.09, 0.07, 2.7, WOOD_DARK, 5)
			k.box(Vector3(0, 3.2, 0), Vector3(2.0, 0.12, 0.12), WOOD_DARK)
			for x: float in [-0.92, 0.92]:
				k.box(Vector3(x, 2.35, 0), Vector3(0.04, 0.85, 0.04), LEATHER)
				k.tube(Vector3(x, 2.2, 0), 0.15, 0.42, 0.18, Color("#d9a441"), 8)
			k.flag(Vector3(0, 3.35, 0), Vector2(1.1, 0.7))
		D.Build.WORKS:
			k.box(Vector3(0, -0.4, 0), Vector3(11.8, 0.48, 11.8), Color("#86704c"))
			for x: float in [-5.2, 5.2]:   # two sheds and a crane over the slip
				k.box(Vector3(x * 0.86, 0, 0), Vector3(2.2, 3.2, 9.6), WOOD)
				k.at = Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(x * 0.86, 3.15, 0))
				k.roof(Vector3.ZERO, Vector3(10.4, 1.7, 3.0), TILE_ROOF, WOOD_DARK)
				k.at = Transform3D.IDENTITY
			for z: float in [-3.6, 0.0, 3.6]:
				k.box(Vector3(0, 0.05, z), Vector3(5.6, 0.25, 0.5), WOOD_DARK)
			for x: float in [-1.7, 1.7]:
				k.box(Vector3(x, 0, -4.4), Vector3(0.45, 9.0, 0.45), WOOD_DARK)
			k.box(Vector3(0, 8.6, -4.4), Vector3(4.4, 0.5, 0.6), WOOD)
			k.at = Transform3D(Basis(Vector3.RIGHT, 1.25), Vector3(0, 8.8, -4.8))
			k.box(Vector3.ZERO, Vector3(0.4, 7.2, 0.4), WOOD_PALE)
			k.at = Transform3D.IDENTITY
			k.box(Vector3(0, 5.2, 2.0), Vector3(0.07, 5.6, 0.07), LEATHER)
			k.box(Vector3(0, 4.4, 2.0), Vector3(1.0, 0.9, 1.0), IRON)
			k.box(Vector3(0, 0, -5.4), Vector3(1.5, 6.4, 1.2), STONE)   # the bell
			k.tube(Vector3(0, 6.4, -5.4), 1.15, 0.0, 1.3, TILE_ROOF, 4)
			k.tube(Vector3(0, 5.0, -4.65), 0.55, 0.3, 0.8, Color("#d9a441"), 8)
			for x: float in [-5.0, 5.0]:
				k.tube(Vector3(x, 0, 5.3), 0.09, 0.07, 6.6, WOOD_DARK, 5)
				k.flag(Vector3(x, 5.0, 5.3), Vector2(2.0, 1.4))
		D.Build.CASTLE:
			k.box(Vector3(0, -0.5, 0), Vector3(11.4, 0.9, 11.4), STONE_DARK, 0.97)
			for s: float in [-1.0, 1.0]:   # the outer wall
				k.box(Vector3(s * 5.0, 0.3, 0), Vector3(0.9, 2.9, 10.0), STONE)
				k.box(Vector3(0, 0.3, s * 5.0), Vector3(10.0, 2.9, 0.9), STONE)
			_crown(k, Vector3(0, 3.2, 0), 5.0, 13, STONE)
			for x: float in [-1.0, 1.0]:
				for z: float in [-1.0, 1.0]:
					k.box(Vector3(x * 5.0, 0, z * 5.0), Vector3(2.1, 4.8, 2.1), STONE.lightened(0.04), 0.94)
					k.tube(Vector3(x * 5.0, 4.8, z * 5.0), 1.65, 0.0, 2.2, CLOTH, 4)
			k.box(Vector3(0, 0, -1.2), Vector3(5.6, 6.4, 4.4), STONE.lightened(0.07), 0.96)
			k.roof(Vector3(0, 6.4, -1.2), Vector3(5.9, 2.4, 4.9), TILE_ROOF, STONE)
			k.box(Vector3(2.6, 0, 1.2), Vector3(2.3, 9.6, 2.3), STONE.lightened(0.1), 0.95)
			_crown(k, Vector3(2.6, 9.6, 1.2), 1.1, 3, STONE.lightened(0.1))
			for x: float in [-1.5, 1.5]:   # the gate
				k.tube(Vector3(x, 0, 5.2), 0.95, 0.85, 4.4, STONE.lightened(0.05), 8)
				k.tube(Vector3(x, 4.4, 5.2), 1.15, 0.0, 1.5, TILE_ROOF, 8)
			k.box(Vector3(0, 0.3, 5.4), Vector3(1.9, 2.3, 0.3), WOOD_DARK)
			for x: float in [-3.4, 3.4]:
				k.box(Vector3(x, 0.9, 5.48), Vector3(0.95, 1.9, 0.06), CLOTH)
			k.tube(Vector3(2.6, 9.6, 1.2), 0.09, 0.06, 4.0, WOOD_DARK, 5)
			k.flag(Vector3(2.6, 12.0, 1.2), Vector2(2.6, 1.5))
		D.Build.FARM:
			_cottage(k, Vector3(-0.9, 0, 0.9), Vector3(3.2, 1.7, 2.3), 0.0, THATCH)
			k.box(Vector3(-2.0, 2.0, 0.7), Vector3(0.45, 1.6, 0.45), STONE_DARK)
			k.tube(Vector3(2.2, 0, 2.2), 0.7, 0.1, 1.2, Color("#d2ae58"), 7)
			if level >= 1:
				_cottage(k, Vector3(1.3, 0, -1.3), Vector3(3.0, 1.9, 2.2), PI * 0.5, Color("#9c6b3a"))
			if level >= 2:
				k.tube(Vector3(-2.0, 0, -1.9), 1.0, 0.7, 3.5, PLASTER, 8)
				k.tube(Vector3(-2.0, 3.5, -1.9), 0.95, 0.0, 1.1, TILE_ROOF, 8)
			k.tube(Vector3(2.7, 0, 0.6), 0.06, 0.05, 2.7, WOOD_DARK, 4)
			k.flag(Vector3(2.7, 1.9, 0.6), Vector2(0.95, 0.7))
		D.Build.YARD:
			k.box(Vector3(0, -0.4, 0), Vector3(7.9, 0.48, 7.9), Color("#8d7146"))
			_cottage(k, Vector3(0, 0, -2.3), Vector3(6.6, 2.4, 2.8), 0.0, TILE_ROOF)
			for i in 9:
				for s: Vector3 in [Vector3(-3.85, 0, i * 0.95 - 3.8), Vector3(3.85, 0, i * 0.95 - 3.8)]:
					k.box(s, Vector3(0.24, 1.5, 0.24), WOOD, 0.6)
				if absi(i - 4) > 1:
					k.box(Vector3(i * 0.95 - 3.8, 0, 3.85), Vector3(0.24, 1.5, 0.24), WOOD, 0.6)
			for x: float in [-2.2, 2.2]:
				k.tube(Vector3(x, 0, 1.6), 1.15, 0.05, 1.8, CLOTH, 6)
			k.box(Vector3(0, 0, 1.2), Vector3(0.15, 1.7, 0.15), WOOD_DARK)   # the straw man
			k.box(Vector3(0, 0.75, 1.2), Vector3(0.5, 0.75, 0.32), THATCH)
			k.box(Vector3(0, 1.15, 1.2), Vector3(1.2, 0.13, 0.13), WOOD)
			k.tube(Vector3(3.3, 0, -3.3), 0.08, 0.06, 5.6, WOOD_DARK, 5)
			k.flag(Vector3(3.3, 4.2, -3.3), Vector2(1.8, 1.2))
		D.Build.TOWER:
			for x: float in [-1.0, 1.0]:
				for z: float in [-1.0, 1.0]:
					k.at = Transform3D(Basis(Vector3.BACK, x * 0.07) * Basis(Vector3.RIGHT, -z * 0.07), Vector3(x * 1.35, 0, z * 1.35))
					k.box(Vector3.ZERO, Vector3(0.27, 5.0, 0.27), WOOD)
			k.at = Transform3D.IDENTITY
			k.box(Vector3(0, 2.2, 0), Vector3(2.4, 0.16, 2.4), WOOD_DARK)
			k.box(Vector3(0, 4.4, 0), Vector3(3.2, 0.25, 3.2), WOOD_DARK)
			for s: Vector3 in [Vector3(0, 0, 1.5), Vector3(0, 0, -1.5)]:
				k.box(Vector3(0, 4.6, 0) + s, Vector3(3.2, 0.85, 0.16), WOOD_PALE)
				k.box(Vector3(s.z, 4.6, 0), Vector3(0.16, 0.85, 3.2), WOOD_PALE)
			for x: float in [-1.4, 1.4]:
				for z: float in [-1.4, 1.4]:
					k.box(Vector3(x, 5.4, z), Vector3(0.15, 1.5, 0.15), WOOD)
			k.tube(Vector3(0, 6.8, 0), 2.35, 0.0, 1.5, CLOTH, 4)
			k.box(Vector3(1.6, 0, 0), Vector3(0.12, 4.5, 0.6), WOOD_PALE)

static func sails() -> ArrayMesh:
	return _made("sails", func(k: FeudMeshes) -> void:
		for i in 4:
			k.at = Transform3D(Basis(Vector3.BACK, TAU * i / 4.0), Vector3.ZERO)
			k.box(Vector3(0, 0.1, 0), Vector3(0.1, 2.3, 0.08), WOOD_DARK)
			k.box(Vector3(0.24, 0.5, 0), Vector3(0.45, 1.75, 0.04), Color("#e9dfc6")))

static func scaffold(size: float, h: float) -> ArrayMesh:
	return _made("scaffold%.1f" % size, func(k: FeudMeshes) -> void:
		var r := size * 0.5
		for x: float in [-r, 0.0, r]:
			for z: float in [-r, 0.0, r]:
				if x != 0.0 or z != 0.0:
					k.box(Vector3(x, 0, z), Vector3(0.13, h, 0.13), WOOD_PALE)
		for y: float in [h * 0.35, h * 0.75]:
			for s: float in [-r, r]:
				k.box(Vector3(0, y, s), Vector3(size, 0.12, 0.3), WOOD)
				k.box(Vector3(s, y, 0), Vector3(0.3, 0.12, size), WOOD))

# --- The land ----------------------------------------------------------------------------

static func tree(kind: int) -> ArrayMesh:
	return _made("tree%d" % kind, func(k: FeudMeshes) -> void:
		k.tube(Vector3.ZERO, 0.24, 0.15, 1.4, WOOD_DARK, 5)
		if kind == 0:
			for i in 3:
				k.tube(Vector3(0, 1.0 + i * 1.15, 0), 1.5 - i * 0.36, 0.12, 1.75, Color("#35542b").lightened(i * 0.05), 7)
		else:
			k.tube(Vector3(0, 1.2, 0), 0.7, 1.55, 0.9, Color("#4c6b2c"), 7)
			k.tube(Vector3(0, 2.1, 0), 1.55, 1.25, 0.9, Color("#587a33"), 7)
			k.tube(Vector3(0, 3.0, 0), 1.25, 0.25, 0.85, Color("#648739"), 7))

static func rock() -> ArrayMesh:
	return _made("rock", func(k: FeudMeshes) -> void:
		k.tube(Vector3(0, -0.4, 0), 1.35, 1.05, 1.2, STONE_DARK, 6)
		k.tube(Vector3(0.1, 0.8, 0.05), 1.05, 0.4, 0.7, STONE, 6))

static func ore() -> ArrayMesh:
	return _made("ore", func(k: FeudMeshes) -> void:
		for i in 7:
			var a := i * 2.4
			var r := 0.35 + 0.2 * i
			k.at = Transform3D(Basis(Vector3.UP, a) * Basis(Vector3.RIGHT, 0.25), Vector3(cos(a) * r, -0.15, sin(a) * r))
			k.box(Vector3.ZERO, Vector3(0.85, 0.75 + 0.18 * (i % 3), 0.7), Color("#8c4a35") if i % 2 == 0 else Color("#59616b"), 0.55))

static func stone() -> ArrayMesh:
	return _made("stone", func(k: FeudMeshes) -> void:
		k.tube(Vector3(0, -0.5, 0), 0.35, 0.62, 0.5, STONE_DARK, 7)
		k.tube(Vector3.ZERO, 0.62, 0.3, 0.45, STONE, 7))

## One dropped shield and blade, lying flat.
static func arms() -> ArrayMesh:
	return _made("arms", func(k: FeudMeshes) -> void:
		k.at = Transform3D(Basis(Vector3.RIGHT, 0.25), Vector3(0, 0.05, 0))
		k.tube(Vector3.ZERO, 0.54, 0.5, 0.07, IRON, 8)
		k.tube(Vector3(0, 0.05, 0), 0.44, 0.42, 0.05, Color("#7d5230"), 8)
		k.tube(Vector3(0, 0.1, 0), 0.15, 0.05, 0.1, STEEL, 6)
		k.at = Transform3D(Basis(Vector3.UP, 0.7), Vector3(0.5, 0.06, 0.1))
		k.box(Vector3.ZERO, Vector3(0.12, 0.07, 1.5), STEEL.lightened(0.2))
		k.box(Vector3(0, 0, -0.5), Vector3(0.5, 0.08, 0.1), Color("#f2c53d")))

static func fallen() -> ArrayMesh:
	return _made("fallen", func(k: FeudMeshes) -> void:
		k.at = Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0.2, -0.8))
		k.box(Vector3(0, 0, 0), Vector3(0.4, 0.75, 0.2), LEATHER)
		k.box(Vector3(0, 0.7, 0), Vector3(0.52, 0.7, 0.3), CLOTH)
		k.box(Vector3(0, 1.42, 0), Vector3(0.27, 0.3, 0.27), SKIN))

static func crop() -> ArrayMesh:
	return _made("crop", func(k: FeudMeshes) -> void:
		for i in 5:
			for j in 7:   # sheaves, not walls
				var up := 0.78 + 0.22 * sin(i * 5.1 + j * 2.7)
				k.box(Vector3((j - 3) * 0.49 + 0.08 * sin(i + j * 3.0), 0, i * 0.72 - 1.44), Vector3(0.36, up, 0.36), Color.WHITE.darkened(0.16 * ((i + j * 2) % 3)), 1.35))

static func soil_plot() -> ArrayMesh:
	return _made("plot", func(k: FeudMeshes) -> void:
		k.box(Vector3(0, -0.3, 0), Vector3(3.8, 0.38, 3.8), Color("#5a3d24"), 0.97)
		for i in 5:
			k.box(Vector3(0, 0.05, i * 0.72 - 1.44), Vector3(3.5, 0.1, 0.4), Color("#6e4c2d"), 0.8))
