class_name SumoBall
extends MarbleBall
## A Dropline marble (MarbleBall: the patterned glass sphere, name tag, the
## ring and marker over your own) with Edgeline's extras: the ring under a
## local marble shows the dash (dim while it recharges, a bright pulse when
## ready), a streak of after-images while ramming, and a player number on
## couch matches.

const TRAIL := 5

var _trail: Array[MeshInstance3D] = []
var _hist: Array[Vector3] = []
var _trail_mat: StandardMaterial3D
var _ready_flash := 0.0
var _was_ready := true
var _num: Label3D
var _blob: MeshInstance3D
## The marble's outline: colour and size (share of the radius).
const RIM_COLOR := Color("#14161c")
const RIM_SCALE := 1.12
var _rim: MeshInstance3D
## Labels sit this far above the marble's top on screen (share of the screen
## height), so they never cover a marble: the camera looks steeply down, and a
## tag lifted in world space alone would land on the marble.
const TAG_GAP := 0.022
const MARKER_GAP := 0.03
## Each marble's own materials (no statics: they would outlive the scene and
## show as render leaks at exit).
var _rim_mat: StandardMaterial3D
var _blob_mat: StandardMaterial3D
var _belt: MeshInstance3D
var _belt_mat: StandardMaterial3D

func setup_sumo(p_id: int, p_name: String, col: int, pat: int, slot: int, couch: bool) -> SumoBall:
	setup(p_id, p_name, col, pat, slot)
	# Smaller tags than Dropline's: eight marbles share one screen here
	# (about 22 px tall at 720 p, smaller than round 2's 27).
	_tag.font_size = 17
	_tag.pixel_size = 0.00112
	_tag.outline_size = 10
	_tag.position.y = 1.05 if _marker == null else 1.4
	if _marker != null:
		_marker.font_size = 24
	# A soft dark disc under the marble: it reads on every floor colour.
	_blob_mat = StandardMaterial3D.new()
	_blob_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_blob_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var g := Gradient.new()
	g.set_color(0, Color(0, 0, 0, 0.55))
	g.set_color(1, Color(0, 0, 0, 0.0))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	gt.width = 64
	gt.height = 64
	_blob_mat.albedo_texture = gt
	_blob = MeshInstance3D.new()
	var quad := PlaneMesh.new()
	quad.size = Vector2(1.5, 1.5)
	_blob.mesh = quad
	_blob.material_override = _blob_mat
	_blob.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_blob.top_level = true
	add_child(_blob)
	# A dark rim round the marble (an inverted hull): every marble colour
	# reads on every floor, a green marble on a green ring included.
	_rim_mat = StandardMaterial3D.new()
	_rim_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_rim_mat.cull_mode = BaseMaterial3D.CULL_FRONT
	_rim_mat.albedo_color = RIM_COLOR
	var rim_mesh := SphereMesh.new()
	rim_mesh.radius = MarblePhysics.RADIUS * RIM_SCALE
	rim_mesh.height = MarblePhysics.RADIUS * RIM_SCALE * 2.0
	rim_mesh.radial_segments = 24
	rim_mesh.rings = 12
	_rim = MeshInstance3D.new()
	_rim.mesh = rim_mesh
	_rim.material_override = _rim_mat
	_rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_rim)
	# Subtle metallic sumo-belt / equator band to distinguish Edgeline's fighters from Dropline's marbles.
	_belt_mat = StandardMaterial3D.new()
	_belt_mat.albedo_color = Color("#d8dde6")
	_belt_mat.metallic = 0.88
	_belt_mat.roughness = 0.24
	var belt_mesh := TorusMesh.new()
	belt_mesh.inner_radius = MarblePhysics.RADIUS * 0.94
	belt_mesh.outer_radius = MarblePhysics.RADIUS * 1.05
	belt_mesh.rings = 24
	belt_mesh.ring_segments = 12
	_belt = MeshInstance3D.new()
	_belt.mesh = belt_mesh
	_belt.scale = Vector3(1.0, 0.52, 1.0)
	_belt.material_override = _belt_mat
	_belt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_belt)
	_trail_mat = StandardMaterial3D.new()
	_trail_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_trail_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_trail_mat.albedo_color = Color(color.lightened(0.3), 0.35)
	var sphere := SphereMesh.new()
	sphere.radius = MarblePhysics.RADIUS * 0.92
	sphere.height = MarblePhysics.RADIUS * 1.84
	sphere.radial_segments = 12
	sphere.rings = 6
	for i in range(TRAIL):
		var mi := MeshInstance3D.new()
		mi.mesh = sphere
		mi.material_override = _trail_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.top_level = true
		mi.visible = false
		add_child(mi)
		_trail.append(mi)
	if couch and slot >= 0:
		_num = Label3D.new()
		_num.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_num.no_depth_test = true
		_num.fixed_size = true
		_num.pixel_size = 0.0016
		_num.font_size = 26
		_num.outline_size = 9
		_num.font = UiTheme.display_font()
		_num.text = "P%d" % (slot + 1)
		_num.modulate = color.lightened(0.45)
		_num.outline_modulate = Color(0, 0, 0, 0.85)
		_num.position = Vector3(0, 1.1, 0)
		add_child(_num)
		# On a couch the P number is the label: no name tag or arrow on top.
		_tag.visible = false
		if _marker != null:
			_marker.visible = false
	return self

func set_look(col: int, pat: int) -> void:
	super.set_look(col, pat)
	if _trail_mat != null:
		_trail_mat.albedo_color = Color(color.lightened(0.3), 0.35)
	if _num != null:
		_num.modulate = color.lightened(0.45)

## Puts the name tag (and your marker, or the couch P number) just above the
## marble as the camera sees it: along the camera's up, a fixed share of the
## screen above the marble's top.
func place_labels(cam: Camera3D) -> void:
	var up := cam.global_basis.y
	var d := maxf(1.0, (global_position - cam.global_position).dot(-cam.global_basis.z))
	var screen := 2.0 * d * tan(deg_to_rad(cam.fov) * 0.5)
	var top := MarblePhysics.RADIUS * RIM_SCALE
	var above := top + screen * MARKER_GAP
	if _marker != null and _marker.visible:
		_marker.position = up * above
		above += screen * 0.05
	else:
		above = top + screen * TAG_GAP
	_tag.position = up * above
	if _num != null:
		_num.position = up * (top + screen * 0.03)

## Name tag opacity (full in the warm-up and between rounds, gone mid-fight).
func tag_alpha(a: float) -> void:
	_tag.modulate.a = a
	_tag.outline_modulate = Color(0.02, 0.025, 0.04, a)

## Draws the marble: MarbleBall's roll, plus the dash ring, sumo belt and ram streak.
func show_sumo(pos: Vector3, vel: Vector3, ghost: float, falling: bool, dash_cd: float, ram: float, dt: float, iron := 0.0) -> void:
	show_state(pos, vel, ghost, falling, dt)
	# No outline while blinking in (ghost) or falling away.
	_rim.visible = ghost <= 0.0 and not falling
	if _belt != null:
		_belt.visible = ghost <= 0.0 and not falling
		var heavy := iron > 0.0
		_belt_mat.albedo_color = Color("#ffcf54") if heavy else Color("#d8dde6")
		_belt_mat.emission_enabled = heavy
		if heavy:
			_belt_mat.emission = Color("#ffaa22") * 0.65
		var bs_belt := 1.08 if heavy else 1.0
		_belt.scale = Vector3(bs_belt, 0.72 if heavy else 0.52, bs_belt)
	var ready := dash_cd <= 0.0
	if ready and not _was_ready:
		_ready_flash = 1.0
	_was_ready = ready
	_ready_flash = maxf(0.0, _ready_flash - dt * 3.0)
	if _ring != null:
		var rm := _ring.mesh.surface_get_material(0) as StandardMaterial3D
		var k := 1.0 - clampf(dash_cd / SumoPhysics.DASH_COOLDOWN, 0.0, 1.0)
		rm.albedo_color = Color(color.lightened(0.4 + 0.5 * _ready_flash), 0.25 + 0.65 * (1.0 if ready else k * 0.5))
		var s := (1.0 + _ready_flash * 0.5) * (1.0 if ready else 0.75 + 0.25 * k)
		_ring.scale = Vector3(s, 1.0, s)
	# After-images while ramming or flying fast.
	var fast := ram > 0.0 or Vector2(vel.x, vel.z).length() > 11.5
	_hist.push_front(pos)
	if _hist.size() > TRAIL * 2:
		_hist.pop_back()
	for i in range(_trail.size()):
		var mi := _trail[i]
		var at := (i + 1) * 2 - 1
		mi.visible = fast and not falling and at < _hist.size()
		if mi.visible:
			mi.global_position = _hist[at]
			var s := 1.0 - float(i) / TRAIL * 0.6
			mi.scale = Vector3(s, s, s)
	if _num != null:
		_num.visible = not falling
	# The blob sits on the floor under the marble (fades as it leaves the ground).
	var h := pos.y - MarblePhysics.RADIUS
	_blob.visible = not falling and h < 3.0
	_blob.global_position = Vector3(pos.x, pos.y - MarblePhysics.RADIUS - clampf(h, 0.0, 3.0) + 0.03, pos.z)
	var bs := 1.0 - clampf(h / 3.0, 0.0, 0.7)
	_blob.scale = Vector3(bs, 1.0, bs)
