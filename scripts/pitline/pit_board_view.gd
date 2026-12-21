class_name PitBoardView
extends Node3D
## One Pitline board in 3D: the walnut box with its two brass knobs (front:
## roll, right side: pitch), and inside it the maple board that tilts, with
## its walls, real holes (cut by the wood shader, lined by short tubes over
## the felt catch tray), burnt-ink path and hole rings, enamel checkpoint
## badges, the brass goal cup, the steel ball and the rivals' ghost balls.
## Board coordinates are PitMaze's: metres from the centre of the floor's
## top face, x right, z toward the player.

const WOOD := preload("res://assets/pitline/wood.gdshader")
const FLOOR_T := 0.008
const GAP := 0.008
const FRAME := 0.02
const BOX_TOP := 0.022
const BOX_BOTTOM := -0.05
const TRAY_Y := -0.034
const INK_PX := 4000.0  # pixels per metre (4 per mm)
const ENAMEL := Color("#9e2b25")
const CREAM := Color("#f3e6c8")
const NEXT_COL := Color("#2ad4ff")
## Your own ball's marker: a white ring (no player colour is white, so it
## is never a rival's), a gold arrow and a gold "YOU" (UiTheme.ACCENT_2;
## this script stays free of the UI).
const ME_COL := Color("#ffc93a")
const ME_RING := Color("#ffffff")

static var _wall_meshes := {}
static var _ink := {}
static var _mats := {}

var maze: PitMaze
var color := Color.WHITE
var board: Node3D
var ball: MeshInstance3D
var _box: Node3D
var _knob_roll: Node3D
var _knob_pitch: Node3D
var _hold_ring: MeshInstance3D
var _next_ring: MeshInstance3D
var _ball_ao: MeshInstance3D
var _ball_ao_mat: StandardMaterial3D
## Active celebratory board bursts: {node, rings, sparks, t, life}.
var _bursts: Array = []
var _ghosts := {}  # id -> MeshInstance3D
## Size of the rivals' name tags (pitline.gd grows them on split screen).
var tag_scale := 1.0
## Text over your own ball ("YOU"; a couch pane shows the player's name),
## set before build. Empty: no marker (the menu's board).
var me_tag := ""
var _me: Node3D  # the ring, arrow and tag that follow your ball
var _me_ring: MeshInstance3D
var _me_arrow: MeshInstance3D
var _me_label: Label3D
var _spin := Basis.IDENTITY
var _rng := RandomNumberGenerator.new()
var _t := 0.0

func build(m: PitMaze, ball_color: Color) -> void:
	maze = m
	color = ball_color
	for c in get_children():
		c.queue_free()
	_ghosts.clear()
	_bursts.clear()
	_build_box()
	board = Node3D.new()
	board.name = "Board"
	add_child(board)
	_build_floor()
	var walls := MeshInstance3D.new()
	walls.mesh = _wall_mesh(m)
	walls.material_override = _wood(_theme() + "_wall")
	board.add_child(walls)
	_build_holes()
	_build_bumpers()
	_build_marks()
	_build_ball_ao()
	ball = MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = PitSim.BALL_R
	sphere.height = PitSim.BALL_R * 2.0
	sphere.radial_segments = 48
	sphere.rings = 24
	ball.mesh = sphere
	ball.material_override = _steel()
	board.add_child(ball)
	_hold_ring = MeshInstance3D.new()
	var tor := TorusMesh.new()
	tor.inner_radius = PitSim.BALL_R * 1.25
	tor.outer_radius = PitSim.BALL_R * 1.5
	tor.rings = 32
	tor.ring_segments = 8
	_hold_ring.mesh = tor
	var hm := StandardMaterial3D.new()
	hm.albedo_color = Color(ball_color, 0.8)
	hm.emission_enabled = true
	hm.emission = ball_color
	hm.emission_energy_multiplier = 1.5
	hm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_hold_ring.material_override = hm
	_hold_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	board.add_child(_hold_ring)
	# Where to go next: a bright ring pulsing over the next checkpoint's
	# badge, then over the cup.
	_next_ring = MeshInstance3D.new()
	var nt := TorusMesh.new()
	nt.inner_radius = 0.0093
	nt.outer_radius = 0.0125
	nt.rings = 40
	nt.ring_segments = 8
	_next_ring.mesh = nt
	var nm := StandardMaterial3D.new()
	nm.albedo_color = Color(NEXT_COL, 0.95)
	nm.emission_enabled = true
	nm.emission = NEXT_COL
	nm.emission_energy_multiplier = 2.2
	nm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	nm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_next_ring.material_override = nm
	_next_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_next_ring.visible = false
	board.add_child(_next_ring)
	_me = null
	if me_tag != "":
		_build_me()
	var probe := ReflectionProbe.new()
	probe.size = Vector3(PitMaze.W + 0.3, 0.3, PitMaze.H + 0.3)
	probe.origin_offset = Vector3(0, 0.05, 0)
	probe.box_projection = true
	probe.intensity = 1.0
	probe.max_distance = 2.0
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	probe.position = Vector3(0, 0.06, 0)
	add_child(probe)

# --- Building ----------------------------------------------------------------

## Which ball is yours, at a glance on a busy start: a thick white ring on
## the floor round it, a gold arrow over it and "YOU" above that. The
## rivals' balls have thin rings in their colours and their names.
func _build_me() -> void:
	_me = Node3D.new()
	_me.name = "Me"
	board.add_child(_me)
	var glow := StandardMaterial3D.new()
	glow.albedo_color = ME_COL
	glow.emission_enabled = true
	glow.emission = ME_COL
	glow.emission_energy_multiplier = 2.0
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_me_ring = MeshInstance3D.new()
	var tor := TorusMesh.new()
	tor.inner_radius = PitSim.BALL_R * 1.35
	tor.outer_radius = PitSim.BALL_R * 2.0
	tor.rings = 40
	tor.ring_segments = 8
	_me_ring.mesh = tor
	var rm := glow.duplicate() as StandardMaterial3D
	rm.albedo_color = ME_RING
	rm.emission = ME_RING
	rm.emission_energy_multiplier = 1.4
	_me_ring.material_override = rm
	_me_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_me.add_child(_me_ring)
	_me_arrow = MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = PitSim.BALL_R * 0.75
	cone.bottom_radius = 0.0
	cone.height = PitSim.BALL_R * 1.3
	cone.radial_segments = 16
	cone.rings = 1
	_me_arrow.mesh = cone
	var am := glow.duplicate() as StandardMaterial3D
	am.no_depth_test = true
	am.render_priority = 9
	_me_arrow.material_override = am
	_me_arrow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_me.add_child(_me_arrow)
	_me_label = Label3D.new()
	_me_label.name = "Tag"
	_me_label.text = me_tag.left(12)
	var bold := FontVariation.new()
	bold.base_font = ThemeDB.fallback_font
	bold.variation_embolden = 0.9
	_me_label.font = bold
	_me_label.font_size = 48
	_me_label.outline_size = 18
	_me_label.pixel_size = 0.00019 * tag_scale
	_me_label.modulate = ME_COL
	_me_label.outline_modulate = Color(0, 0, 0, 0.9)
	_me_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_me_label.no_depth_test = true
	_me_label.render_priority = 11
	_me_label.alpha_cut = Label3D.ALPHA_CUT_OPAQUE_PREPASS
	_me_label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_me.add_child(_me_label)

func _build_box() -> void:
	_box = Node3D.new()
	_box.name = "Box"
	add_child(_box)
	var iw := PitMaze.W * 0.5 + GAP
	var ih := PitMaze.H * 0.5 + GAP
	var ow := iw + FRAME
	var oh := ih + FRAME
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Four walls and the bottom.
	_add_box(st, Vector3(-ow, BOX_BOTTOM, -oh), Vector3(ow, BOX_TOP, -ih))
	_add_box(st, Vector3(-ow, BOX_BOTTOM, ih), Vector3(ow, BOX_TOP, oh))
	_add_box(st, Vector3(-ow, BOX_BOTTOM, -ih), Vector3(-iw, BOX_TOP, ih))
	_add_box(st, Vector3(iw, BOX_BOTTOM, -ih), Vector3(ow, BOX_TOP, ih))
	st.generate_tangents()
	var frame := MeshInstance3D.new()
	frame.mesh = st.commit()
	frame.material_override = _wood(_theme() + "_frame")
	_box.add_child(frame)
	# Felt catch tray under the board (seen through the holes).
	var tray := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(iw * 2.0, ih * 2.0)
	tray.mesh = plane
	tray.position.y = TRAY_Y
	tray.material_override = _felt(_theme())
	_box.add_child(tray)
	# Knobs: front (roll, shaft along z) and right side (pitch, shaft along x).
	_knob_roll = _knob()
	_knob_roll.position = Vector3(0.0, -0.012, oh + 0.001)
	_knob_roll.rotation.x = PI * 0.5
	_box.add_child(_knob_roll)
	_knob_pitch = _knob()
	_knob_pitch.position = Vector3(ow + 0.001, -0.012, 0.0)
	_knob_pitch.rotation.z = -PI * 0.5
	_box.add_child(_knob_pitch)

## A brass knob whose shaft is its local y axis (the outer face at +y).
func _knob() -> Node3D:
	var root := Node3D.new()
	var spin := Node3D.new()
	spin.name = "Spin"
	root.add_child(spin)
	var body := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.017
	cyl.bottom_radius = 0.019
	cyl.height = 0.016
	cyl.radial_segments = 28
	body.mesh = cyl
	body.position.y = 0.012
	body.material_override = _brass()
	spin.add_child(body)
	var shaft := MeshInstance3D.new()
	var sc := CylinderMesh.new()
	sc.top_radius = 0.005
	sc.bottom_radius = 0.005
	sc.height = 0.008
	shaft.mesh = sc
	shaft.position.y = 0.003
	shaft.material_override = _brass()
	spin.add_child(shaft)
	# Knurl ridges and a pointer, so the turning shows.
	for i in range(14):
		var ridge := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.0022, 0.014, 0.003)
		ridge.mesh = bm
		var a := TAU * i / 14.0
		ridge.position = Vector3(cos(a) * 0.0183, 0.012, sin(a) * 0.0183)
		ridge.rotation.y = -a
		ridge.material_override = _brass()
		spin.add_child(ridge)
	var dot := MeshInstance3D.new()
	var dm := CylinderMesh.new()
	dm.top_radius = 0.0028
	dm.bottom_radius = 0.0028
	dm.height = 0.001
	dot.mesh = dm
	dot.position = Vector3(0.0, 0.0205, -0.011)
	var dmat := StandardMaterial3D.new()
	dmat.albedo_color = ENAMEL
	dmat.roughness = 0.35
	dot.material_override = dmat
	spin.add_child(dot)
	return root

## The floor is built with its top face at y = 0 in its own object space,
## which the wood shader uses for the grain, the holes and the ink.
func _build_floor() -> void:
	var floor := MeshInstance3D.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_box(st, Vector3(-PitMaze.W * 0.5, -FLOOR_T, -PitMaze.H * 0.5), Vector3(PitMaze.W * 0.5, 0.0, PitMaze.H * 0.5), true)
	st.generate_tangents()
	floor.mesh = st.commit()
	var mat := ShaderMaterial.new()
	mat.shader = WOOD
	_wood_params(mat, _theme())
	var pts := PackedVector2Array()
	for h in maze.holes:
		pts.append(h)
	mat.set_shader_parameter("hole_count", mini(pts.size(), 40))
	mat.set_shader_parameter("holes", pts)
	mat.set_shader_parameter("hole_r", PitMaze.HOLE_R)
	mat.set_shader_parameter("use_ink", true)
	mat.set_shader_parameter("ink", _ink_texture(maze))
	mat.set_shader_parameter("ink_size", Vector2(PitMaze.W, PitMaze.H))
	floor.material_override = mat
	board.add_child(floor)

func _build_holes() -> void:
	var tube := CylinderMesh.new()
	tube.top_radius = PitMaze.HOLE_R
	tube.bottom_radius = PitMaze.HOLE_R
	tube.height = FLOOR_T
	tube.cap_top = false
	tube.cap_bottom = false
	tube.radial_segments = 32
	var inner := StandardMaterial3D.new()
	inner.albedo_color = Color("#5a3a20")
	inner.roughness = 0.8
	inner.cull_mode = BaseMaterial3D.CULL_DISABLED
	for i in range(maze.holes.size()):
		var t := MeshInstance3D.new()
		t.mesh = tube
		t.material_override = inner
		var h := maze.holes[i]
		t.position = Vector3(h.x, -FLOOR_T * 0.5, h.y)
		board.add_child(t)
	# The goal cup: a brass ring round the hole and a felt-lined cup.
	var ring := MeshInstance3D.new()
	var tor := TorusMesh.new()
	tor.inner_radius = PitMaze.HOLE_R
	tor.outer_radius = PitMaze.HOLE_R + 0.0026
	tor.rings = 48
	tor.ring_segments = 10
	ring.mesh = tor
	ring.scale = Vector3(1.0, 0.35, 1.0)
	ring.position = Vector3(maze.goal.x, 0.0002, maze.goal.y)
	ring.material_override = _brass()
	board.add_child(ring)
	var cup := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = PitMaze.HOLE_R
	cm.bottom_radius = PitMaze.HOLE_R * 0.8
	cm.height = 0.012
	cm.cap_top = false
	cm.radial_segments = 32
	cup.mesh = cm
	cup.position = Vector3(maze.goal.x, -FLOOR_T - 0.006, maze.goal.y)
	var cmat := StandardMaterial3D.new()
	cmat.albedo_color = Color("#1f4a33")
	cmat.roughness = 1.0
	cmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	cup.material_override = cmat
	board.add_child(cup)

func _build_bumpers() -> void:
	if maze.bumpers.is_empty():
		return
	var cyl := CylinderMesh.new()
	cyl.top_radius = PitMaze.BUMPER_R * 0.88
	cyl.bottom_radius = PitMaze.BUMPER_R
	cyl.height = 0.0085
	cyl.radial_segments = 24
	var collar := TorusMesh.new()
	collar.inner_radius = PitMaze.BUMPER_R * 0.85
	collar.outer_radius = PitMaze.BUMPER_R * 1.15
	collar.rings = 24
	collar.ring_segments = 8
	var cmat := StandardMaterial3D.new()
	cmat.albedo_color = Color("#1e1814")
	cmat.roughness = 0.65
	for bp in maze.bumpers:
		var peg := MeshInstance3D.new()
		peg.mesh = cyl
		peg.position = Vector3(bp.x, 0.00425, bp.y)
		peg.material_override = _brass()
		board.add_child(peg)
		var ring := MeshInstance3D.new()
		ring.mesh = collar
		ring.scale = Vector3(1.0, 0.35, 1.0)
		ring.position = Vector3(bp.x, 0.0008, bp.y)
		ring.material_override = cmat
		board.add_child(ring)

func _build_ball_ao() -> void:
	_ball_ao_mat = StandardMaterial3D.new()
	_ball_ao_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ball_ao_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ball_ao_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	var g := Gradient.new()
	g.set_color(0, Color(0.02, 0.01, 0.0, 0.58))
	g.add_point(0.55, Color(0.02, 0.01, 0.0, 0.32))
	g.set_color(1, Color(0.02, 0.01, 0.0, 0.0))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	gt.width = 64
	gt.height = 64
	_ball_ao_mat.albedo_texture = gt
	_ball_ao = MeshInstance3D.new()
	var quad := PlaneMesh.new()
	var sz := PitSim.BALL_R * 2.55
	quad.size = Vector2(sz, sz)
	_ball_ao.mesh = quad
	_ball_ao.material_override = _ball_ao_mat
	_ball_ao.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	board.add_child(_ball_ao)

## Celebratory ring and spark burst on the board (checkpoint, goal cup, or bumper).
func celebrate(at: Vector2, col: Color, big := false) -> void:
	if board == null:
		return
	var root := Node3D.new()
	root.position = Vector3(at.x, 0.0012, at.y)
	board.add_child(root)
	var rings: Array = []
	var ring_count := 2 if big else 1
	for k in range(ring_count):
		var mi := MeshInstance3D.new()
		var tor := TorusMesh.new()
		tor.inner_radius = 0.0085
		tor.outer_radius = 0.011
		tor.rings = 32
		tor.ring_segments = 6
		mi.mesh = tor
		var rm := StandardMaterial3D.new()
		rm.albedo_color = col
		rm.emission_enabled = true
		rm.emission = col
		rm.emission_energy_multiplier = 2.6 if big else 2.0
		rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mi.material_override = rm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.scale = Vector3(0.6, 0.25, 0.6)
		root.add_child(mi)
		rings.append([mi, rm, float(k) * 0.14])
	var sparks: Array = []
	var n := 18 if big else 10
	var smesh := BoxMesh.new()
	var ssz := 0.0022 if big else 0.0017
	smesh.size = Vector3(ssz, ssz, ssz)
	for i in range(n):
		var sp := MeshInstance3D.new()
		sp.mesh = smesh
		var sm := StandardMaterial3D.new()
		var sc := col.lightened(0.35) if i % 2 == 0 else CREAM
		sm.albedo_color = sc
		sm.emission_enabled = true
		sm.emission = sc
		sm.emission_energy_multiplier = 2.4
		sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sp.material_override = sm
		sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(sp)
		var a := TAU * float(i) / float(n) + _rng.randf_range(-0.18, 0.18)
		var spd := _rng.randf_range(0.055, 0.115) * (1.35 if big else 1.0)
		var vy := _rng.randf_range(0.05, 0.11) * (1.3 if big else 1.0)
		sparks.append([sp, sm, Vector3(cos(a) * spd, vy, sin(a) * spd)])
	_bursts.append({"node": root, "rings": rings, "sparks": sparks, "t": 0.0, "life": 0.85 if big else 0.55, "big": big})

## Checkpoint numbers (on their enamel badges, painted in the ink) and the
## start mark.
func _build_marks() -> void:
	for i in range(maze.checkpoints.size()):
		var c := maze.checkpoints[i]
		var l := _flat_label(str(i + 1), 120, CREAM)
		l.position = Vector3(c.x, 0.00025, c.y + 0.0006)
		board.add_child(l)
	var s := _flat_label("S", 84, Color("#3b1d0c"))
	s.position = Vector3(maze.start.x, 0.00025, maze.start.y + 0.0005)
	board.add_child(s)

func _flat_label(text: String, size: int, col: Color) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = _badge_font()
	l.font_size = size
	l.pixel_size = 0.0001
	l.modulate = col
	l.outline_size = 0
	l.rotation.x = -PI * 0.5
	l.shaded = true
	l.double_sided = false
	l.alpha_cut = Label3D.ALPHA_CUT_OPAQUE_PREPASS
	return l

# --- Per frame -----------------------------------------------------------------

## Draws `sim` (null: just the board) and the rivals: rows of
## [id, pos:Vector2, state:int, color:Color, y:float].
func sync(sim: PitSim, delta: float, rivals: Array) -> void:
	_t += delta
	if sim != null:
		board.basis = PitSim.board_basis(sim.tilt)
		_knob_roll.get_node("Spin").rotation.y = -sim.tilt.x / PitSim.MAX_TILT * PI * 0.8
		_knob_pitch.get_node("Spin").rotation.y = sim.tilt.y / PitSim.MAX_TILT * PI * 0.8
		var shake := sim.shake / PitSim.JOLT_TIME
		if shake > 0.0:
			var k := shake * shake * 0.0025
			position = _base_pos + Vector3(_rng.randf_range(-k, k), _rng.randf_range(-k, k) * 0.4, _rng.randf_range(-k, k))
		else:
			position = _base_pos
		var away := sim.state == PitSim.State.AWAY
		ball.visible = not away
		ball.position = Vector3(sim.pos.x, sim.y, sim.pos.y)
		if _ball_ao != null:
			var ao_a := clampf(1.0 - sim.rim_depth * 0.85, 0.0, 1.0)
			_ball_ao.visible = not away and sim.state != PitSim.State.SINK and sim.state != PitSim.State.DONE and ao_a > 0.05
			_ball_ao.position = Vector3(sim.pos.x, 0.00035, sim.pos.y)
			var s_ao := 1.0 - sim.rim_depth * 0.25
			_ball_ao.scale = Vector3(s_ao, 1.0, s_ao)
			_ball_ao_mat.albedo_color = Color(1, 1, 1, ao_a)
		var v := Vector3(sim.vel.x, 0.0, sim.vel.y)
		if v.length() > 1e-5:
			var axis := Vector3(v.z, 0.0, -v.x).normalized()
			_spin = Basis(axis, v.length() / PitSim.BALL_R * delta) * _spin
			_spin = _spin.orthonormalized()
		ball.basis = _spin
		if _me != null:
			_me.visible = not away and sim.state != PitSim.State.SINK and sim.state != PitSim.State.DONE
			_me.position = Vector3(sim.pos.x, 0.0, sim.pos.y)
			var bob := 0.5 + 0.5 * sin(_t * 6.0)
			var q := 1.0 + 0.1 * bob
			_me_ring.position = Vector3(0.0, 0.0005, 0.0)
			_me_ring.scale = Vector3(q, 0.22, q)
			_me_arrow.position = Vector3(0.0, sim.y + PitSim.BALL_R * (2.1 + 0.4 * bob), -TAG_BACK * 0.5 * tag_scale)
		_next_ring.visible = sim.state != PitSim.State.DONE
		if _next_ring.visible:
			var cup := sim.cp >= maze.checkpoints.size()
			var at := maze.goal if cup else maze.checkpoints[sim.cp]
			var q := (1.35 if cup else 1.0) * (1.0 + 0.12 * sin(_t * 5.0))
			_next_ring.position = Vector3(at.x, 0.0007, at.y)
			_next_ring.scale = Vector3(q, 0.25, q)
		_hold_ring.visible = sim.state == PitSim.State.HOLD and sim.hold_left > 0.0
		if _hold_ring.visible:
			var p := 1.0 + 0.15 * sin(_t * 12.0)
			_hold_ring.position = Vector3(sim.pos.x, 0.0006, sim.pos.y)
			_hold_ring.scale = Vector3(p, 0.3, p)
	var seen := {}
	for row: Array in rivals:
		var id: int = row[0]
		seen[id] = true
		var g: MeshInstance3D = _ghosts.get(id)
		if g == null:
			g = _make_ghost(row[3], str(row[5]) if row.size() > 5 else "")
			_ghosts[id] = g
		var st: int = row[2]
		g.visible = st != PitSim.State.AWAY and st != PitSim.State.DONE
		var target := Vector3((row[1] as Vector2).x, float(row[4]), (row[1] as Vector2).y)
		g.position = target if g.position.distance_to(target) > 0.05 else g.position.lerp(target, minf(1.0, delta * 18.0))
	for id: int in _ghosts.keys():
		if not seen.has(id):
			(_ghosts[id] as Node).queue_free()
			_ghosts.erase(id)
	_spread_tags()
	_tick_bursts(delta)

func _tick_bursts(delta: float) -> void:
	if _bursts.is_empty():
		return
	var alive: Array = []
	for b: Dictionary in _bursts:
		b.t = float(b.t) + delta
		var life := float(b.life)
		if float(b.t) >= life:
			(b.node as Node).queue_free()
			continue
		var t := float(b.t)
		var big := bool(b.big)
		for r: Array in b.rings:
			var mi: MeshInstance3D = r[0]
			var rm: StandardMaterial3D = r[1]
			var delay := float(r[2])
			var rt := t - delay
			mi.visible = rt >= 0.0
			if rt >= 0.0:
				var u := clampf(rt / maxf(0.1, life - delay), 0.0, 1.0)
				var sc := lerpf(0.65, 3.6 if big else 2.5, 1.0 - pow(1.0 - u, 2.0))
				mi.scale = Vector3(sc, 0.22 * (1.0 - u * 0.7), sc)
				rm.albedo_color.a = (1.0 - u) * 0.9
		for sp: Array in b.sparks:
			var mi: MeshInstance3D = sp[0]
			var sm: StandardMaterial3D = sp[1]
			var v: Vector3 = sp[2]
			v.y -= 0.28 * delta
			sp[2] = v
			mi.position += v * delta
			mi.position.y = maxf(0.0008, mi.position.y)
			mi.rotation += Vector3(6.0, 9.0, 4.0) * delta
			var u := clampf(t / life, 0.0, 1.0)
			var sc := maxf(0.05, 1.0 - u)
			mi.scale = Vector3(sc, sc, sc)
			sm.albedo_color.a = 1.0 - u
		alive.append(b)
	_bursts = alive

const TAG_UP := PitSim.BALL_R * 2.6
const TAG_BACK := PitSim.BALL_R * 0.6
## How much room a name takes on the board (x) and one line (z).
const TAG_W := 0.036
const TAG_H := 0.0125
## Balls this close (m, each axis) are a pack under one tag.
const PACK := 0.022

## Rivals close together would print their names on top of each other
## (a block of names at the start): a pack shows one tag, the first name
## and how many more ("Dowel +2"); a tag that still lands on another
## moves up a line.
func _spread_tags() -> void:
	var leaders: Array = []  # [ghost, tag, extra]
	var ids := _ghosts.keys()
	ids.sort()
	for id: int in ids:
		var g: MeshInstance3D = _ghosts[id]
		var tag := g.get_node_or_null("Tag") as Label3D
		if tag == null:
			continue
		tag.visible = false
		if not g.visible:
			continue
		var joined := false
		for l: Array in leaders:
			var lg: MeshInstance3D = l[0]
			if absf(g.position.x - lg.position.x) < PACK * tag_scale and absf(g.position.z - lg.position.z) < PACK * tag_scale:
				l[2] = int(l[2]) + 1
				joined = true
				break
		if not joined:
			leaders.append([g, tag, 0])
	var placed: Array[Vector3] = []
	# Yours first: the rivals' tags make room for it.
	if _me != null and _me.visible:
		var mp := ball.position + Vector3(0.0, TAG_UP + PitSim.BALL_R * 2.6, -TAG_BACK * tag_scale)
		_me_label.position = mp - _me.position
		# It floats higher than a rival's tag: keep two lines clear.
		placed.append(ball.position + Vector3(0.0, TAG_UP, -TAG_BACK * tag_scale))
		placed.append(ball.position + Vector3(0.0, TAG_UP, -TAG_BACK * tag_scale - TAG_H * tag_scale))
	for l: Array in leaders:
		var g: MeshInstance3D = l[0]
		var tag: Label3D = l[1]
		var who := str(tag.get_meta("who", ""))
		tag.text = who if int(l[2]) == 0 else "%s +%d" % [who, int(l[2])]
		# A pack on top of your ball (the start, everyone on the S): no tag
		# till they roll apart, so "YOU" is the one name there (the
		# standings say who is in the race).
		if _me != null and _me.visible and absf(g.position.x - ball.position.x) < PACK * tag_scale and absf(g.position.z - ball.position.z) < PACK * tag_scale:
			continue
		tag.visible = true
		var p := g.position + Vector3(0.0, TAG_UP, -TAG_BACK * tag_scale)
		for _pass in range(placed.size()):
			var moved := false
			for q: Vector3 in placed:
				if absf(p.x - q.x) < TAG_W * tag_scale and absf(p.z - q.z) < TAG_H * tag_scale:
					p.z = q.z + TAG_H * tag_scale * 1.05 if p.z > ball.position.z and _me != null else q.z - TAG_H * tag_scale * 1.05
					moved = true
			if not moved:
				break
		placed.append(p)
		tag.position = p - g.position

var _base_pos := Vector3.ZERO

func place(at: Vector3) -> void:
	_base_pos = at
	position = at

## A rival's ball: their colour, nearly solid, a glowing ring on the floor
## and their name floating over it, so the race reads head to head.
func _make_ghost(col: Color, who := "") -> MeshInstance3D:
	var g := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = PitSim.BALL_R
	sm.height = PitSim.BALL_R * 2.0
	sm.radial_segments = 24
	sm.rings = 12
	g.mesh = sm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(col, 0.85)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = 0.6
	m.metallic = 0.4
	m.roughness = 0.25
	m.rim_enabled = true
	m.rim = 0.8
	m.render_priority = -1
	g.material_override = m
	g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# A glowing ring on the floor round it, so a rival reads at a glance.
	var ring := MeshInstance3D.new()
	var tor := TorusMesh.new()
	tor.inner_radius = PitSim.BALL_R * 1.25
	tor.outer_radius = PitSim.BALL_R * 1.6
	tor.rings = 32
	tor.ring_segments = 6
	ring.mesh = tor
	ring.scale = Vector3(1.0, 0.2, 1.0)
	ring.position.y = -PitSim.BALL_R + 0.0004
	var rm := StandardMaterial3D.new()
	rm.albedo_color = col
	rm.emission_enabled = true
	rm.emission = col
	rm.emission_energy_multiplier = 1.6
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring.material_override = rm
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	g.add_child(ring)
	if who != "":
		var tag := Label3D.new()
		tag.name = "Tag"
		tag.text = who.left(12)
		tag.set_meta("who", who.left(12))
		# UiTheme's bold face, made here: this script stays free of the UI
		# (headless tests load it without the autoloads).
		var bold := FontVariation.new()
		bold.base_font = ThemeDB.fallback_font
		bold.variation_embolden = 0.7
		tag.font = bold
		tag.font_size = 40
		tag.outline_size = 14
		tag.pixel_size = 0.00018 * tag_scale
		tag.modulate = col.lightened(0.35)
		tag.outline_modulate = Color(0, 0, 0, 0.75)
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		tag.no_depth_test = true
		tag.render_priority = 10
		tag.position = Vector3(0.0, TAG_UP, -TAG_BACK * tag_scale)
		tag.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		g.add_child(tag)
	board.add_child(g)
	return g

# --- Materials and meshes ---------------------------------------------------------

## Wood finishes: early and late grain colour, ring frequency, warp,
## seed, clear coat, base roughness, streaks. "<theme>" is a fresh maze's
## floor, "<theme>_wall" its walls, "<theme>_frame" its box (PitGen.THEMES;
## the classic mazes are maple). Floors stay light so the holes read dark,
## and the walls differ from the floor in tone so the corridors read at a
## glance.
const WOODS := {
	"maple": ["#e6c99a", "#c99a62", 170.0, 1.4, 0.3, 0.7, 0.38, 0.0],
	"maple_wall": ["#b98650", "#8a5a2e", 260.0, 1.0, 2.7, 0.5, 0.45, 0.0],
	"maple_frame": ["#5e3a22", "#2e1a0e", 120.0, 2.2, 5.1, 0.8, 0.34, 0.0],
	"birch": ["#f0e4c8", "#d6bf94", 210.0, 0.9, 1.3, 0.6, 0.4, 0.0],
	"birch_wall": ["#9a6a3c", "#6a4424", 240.0, 1.2, 3.3, 0.5, 0.45, 0.0],
	"birch_frame": ["#3c4652", "#232a33", 110.0, 1.8, 6.2, 0.7, 0.36, 0.0],
	"cherry": ["#e2ae86", "#bd7d55", 150.0, 1.7, 0.9, 0.75, 0.36, 0.0],
	"cherry_wall": ["#f0d3a4", "#c99d68", 260.0, 1.0, 4.1, 0.5, 0.45, 0.0],
	"cherry_frame": ["#4a2218", "#26100a", 120.0, 2.0, 7.3, 0.8, 0.32, 0.0],
	"oak": ["#e0c48c", "#b58a4f", 95.0, 2.4, 2.2, 0.6, 0.42, 0.08],
	"oak_wall": ["#7c5534", "#4c311c", 200.0, 1.4, 5.5, 0.5, 0.45, 0.04],
	"oak_frame": ["#2f3a2a", "#182016", 110.0, 2.2, 8.8, 0.7, 0.36, 0.0],
	"ash": ["#e8e0cf", "#c3b597", 130.0, 1.2, 3.8, 0.55, 0.42, 0.05],
	"ash_wall": ["#5c5450", "#37302c", 220.0, 1.1, 6.6, 0.5, 0.45, 0.0],
	"ash_frame": ["#6a4a30", "#3a2616", 120.0, 2.2, 9.9, 0.8, 0.34, 0.0],
	"table": ["#4d3420", "#2b1b10", 45.0, 2.6, 8.4, 0.3, 0.55, 0.14],
}
## The felt under each theme's board (seen through the holes).
const FELTS := {"maple": "#1c3a2a", "birch": "#1c2a3a", "cherry": "#2e1a24", "oak": "#2a2a1c", "ash": "#1f2a33"}

static func _wood_params(mat: ShaderMaterial, kind: String) -> void:
	var w: Array = WOODS.get(kind, WOODS.maple)
	mat.set_shader_parameter("early_color", Color(str(w[0])))
	mat.set_shader_parameter("late_color", Color(str(w[1])))
	mat.set_shader_parameter("ring_freq", float(w[2]))
	mat.set_shader_parameter("warp", float(w[3]))
	mat.set_shader_parameter("seed", float(w[4]))
	mat.set_shader_parameter("coat", float(w[5]))
	mat.set_shader_parameter("roughness_base", float(w[6]))
	if float(w[7]) > 0.0:
		mat.set_shader_parameter("streak", float(w[7]))

## This board's theme (PitGen.THEMES), maple for anything unknown.
func _theme() -> String:
	return maze.theme if maze != null and FELTS.has(maze.theme) else "maple"

static func _wood(kind: String) -> ShaderMaterial:
	if not _mats.has(kind):
		var mat := ShaderMaterial.new()
		mat.shader = WOOD
		_wood_params(mat, kind)
		_mats[kind] = mat
	return _mats[kind]

static var _font: FontVariation

## Bold upright numbers for the badges (no UiTheme here: tests run this
## without autoloads).
static func _badge_font() -> Font:
	if _font == null:
		_font = FontVariation.new()
		_font.base_font = ThemeDB.fallback_font
		_font.variation_embolden = 1.1
	return _font

static func table_material() -> ShaderMaterial:
	return _wood("table")

static func _steel() -> StandardMaterial3D:
	if not _mats.has("steel"):
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.86, 0.87, 0.9)
		m.metallic = 1.0
		m.roughness = 0.07
		m.metallic_specular = 0.6
		_mats["steel"] = m
	return _mats["steel"]

static func _brass() -> StandardMaterial3D:
	if not _mats.has("brass"):
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.8, 0.6, 0.3)
		m.metallic = 1.0
		m.roughness = 0.3
		_mats["brass"] = m
	return _mats["brass"]

static func _felt(theme := "maple") -> StandardMaterial3D:
	var key := "felt_" + theme
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(str(FELTS.get(theme, FELTS.maple)))
		m.roughness = 1.0
		_mats[key] = m
	return _mats[key]

## Wall cells merged into rectangles (runs along rows, stacked down while
## the same run repeats), each a box WALL_H tall. Cached per maze.
static func _wall_mesh(m: PitMaze) -> ArrayMesh:
	if _wall_meshes.has(m.id):
		return _wall_meshes[m.id]
	if _wall_meshes.size() > 8:
		_wall_meshes.clear()
	var rects: Array = []  # [c0, c1, r0, r1]
	var open := {}
	for r in range(PitMaze.ROWS):
		var runs := {}
		var c := 0
		while c < PitMaze.COLS:
			if m.is_wall(c, r):
				var c0 := c
				while c < PitMaze.COLS and m.is_wall(c, r):
					c += 1
				runs[Vector2i(c0, c - 1)] = true
			else:
				c += 1
		var next_open := {}
		for key: Vector2i in runs:
			if open.has(key):
				var rect: Array = open[key]
				rect[3] = r
				next_open[key] = rect
			else:
				var rect := [key.x, key.y, r, r]
				rects.append(rect)
				next_open[key] = rect
		open = next_open
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for rect: Array in rects:
		var lo := Vector3(int(rect[0]) * PitMaze.CELL - PitMaze.W * 0.5, 0.0, int(rect[2]) * PitMaze.CELL - PitMaze.H * 0.5)
		var hi := Vector3((int(rect[1]) + 1) * PitMaze.CELL - PitMaze.W * 0.5, PitMaze.WALL_H, (int(rect[3]) + 1) * PitMaze.CELL - PitMaze.H * 0.5)
		_add_box(st, lo, hi)
	st.generate_tangents()
	var mesh := st.commit()
	_wall_meshes[m.id] = mesh
	return mesh

## An axis-aligned box (no bottom face unless asked) with UVs from x/z.
static func _add_box(st: SurfaceTool, lo: Vector3, hi: Vector3, bottom := false) -> void:
	var faces: Array = [
		[Vector3.UP, [Vector3(lo.x, hi.y, lo.z), Vector3(hi.x, hi.y, lo.z), Vector3(hi.x, hi.y, hi.z), Vector3(lo.x, hi.y, hi.z)]],
		[Vector3.BACK, [Vector3(lo.x, lo.y, hi.z), Vector3(lo.x, hi.y, hi.z), Vector3(hi.x, hi.y, hi.z), Vector3(hi.x, lo.y, hi.z)]],
		[Vector3.FORWARD, [Vector3(hi.x, lo.y, lo.z), Vector3(hi.x, hi.y, lo.z), Vector3(lo.x, hi.y, lo.z), Vector3(lo.x, lo.y, lo.z)]],
		[Vector3.RIGHT, [Vector3(hi.x, lo.y, hi.z), Vector3(hi.x, hi.y, hi.z), Vector3(hi.x, hi.y, lo.z), Vector3(hi.x, lo.y, lo.z)]],
		[Vector3.LEFT, [Vector3(lo.x, lo.y, lo.z), Vector3(lo.x, hi.y, lo.z), Vector3(lo.x, hi.y, hi.z), Vector3(lo.x, lo.y, hi.z)]],
	]
	if bottom:
		faces.append([Vector3.DOWN, [Vector3(lo.x, lo.y, hi.z), Vector3(hi.x, lo.y, hi.z), Vector3(hi.x, lo.y, lo.z), Vector3(lo.x, lo.y, lo.z)]])
	for f: Array in faces:
		var nrm: Vector3 = f[0]
		var q: Array = f[1]
		for idx: int in [0, 1, 2, 0, 2, 3]:
			var v: Vector3 = q[idx]
			st.set_normal(nrm)
			st.set_uv(Vector2(v.x + v.y, v.z + v.y) * 8.0)
			st.add_vertex(v)

# --- Ink: the burnt path line, hole rings, badges ---------------------------------

static func _ink_texture(m: PitMaze) -> ImageTexture:
	if _ink.has(m.id):
		return _ink[m.id]
	if _ink.size() > 8:
		_ink.clear()
	var w := int(PitMaze.W * INK_PX)
	var h := int(PitMaze.H * INK_PX)
	var img := Image.create(w, h, true, Image.FORMAT_RGBA8)
	img.fill(Color(0.16, 0.08, 0.04, 0.0))
	var burnt := Color(0.2, 0.09, 0.03)
	# The path: a thin burnt line with small dots every 6 mm.
	for i in range(m.path.size() - 1):
		_line(img, m.path[i], m.path[i + 1], 0.00045, burnt, 0.55)
	var s := 0.0
	while s < m.length:
		_disc(img, m.point_at(s), 0.0009, burnt, 0.6)
		s += 0.006
	# Scorched rims and a fine ring round every hole.
	for i in range(m.holes.size() - 1):
		_ring(img, m.holes[i], PitMaze.HOLE_R, PitMaze.HOLE_R + 0.0016, burnt, 0.75, true)
		_ring(img, m.holes[i], PitMaze.HOLE_R + 0.0026, PitMaze.HOLE_R + 0.0032, burnt, 0.7)
	# The goal: a target of rings.
	for k in range(4):
		var r0 := PitMaze.HOLE_R + 0.004 + k * 0.0032
		_ring(img, m.goal, r0, r0 + 0.0012, Color("#1f4a33") if k % 2 == 0 else burnt, 0.75)
	# Checkpoint badges: enamel discs with a cream ring.
	for c in m.checkpoints:
		_disc(img, c, 0.0072, ENAMEL, 0.95)
		_ring(img, c, 0.0072, 0.0082, CREAM, 0.95)
		_ring(img, c, 0.0082, 0.0089, burnt, 0.8)
	# Start: a burnt ring.
	_ring(img, m.start, 0.0068, 0.0078, burnt, 0.8)
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_ink[m.id] = tex
	return tex

static func _px(p: Vector2) -> Vector2:
	return Vector2((p.x + PitMaze.W * 0.5) * INK_PX, (p.y + PitMaze.H * 0.5) * INK_PX)

static func _blend(img: Image, x: int, y: int, col: Color, a: float) -> void:
	if x < 0 or y < 0 or x >= img.get_width() or y >= img.get_height() or a <= 0.0:
		return
	var d := img.get_pixel(x, y)
	var out_a := a + d.a * (1.0 - a)
	var rgb := (Color(col.r, col.g, col.b) * a + Color(d.r, d.g, d.b) * d.a * (1.0 - a)) * (1.0 / maxf(out_a, 1e-4))
	img.set_pixel(x, y, Color(rgb.r, rgb.g, rgb.b, out_a))

static func _line(img: Image, a: Vector2, b: Vector2, half_w: float, col: Color, alpha: float) -> void:
	var pa := _px(a)
	var pb := _px(b)
	var hw := half_w * INK_PX
	var lo := pa.min(pb) - Vector2(hw + 2, hw + 2)
	var hi := pa.max(pb) + Vector2(hw + 2, hw + 2)
	var ab := pb - pa
	var len2 := maxf(ab.length_squared(), 1e-6)
	for y in range(int(lo.y), int(hi.y) + 1):
		for x in range(int(lo.x), int(hi.x) + 1):
			var p := Vector2(x + 0.5, y + 0.5)
			var t := clampf((p - pa).dot(ab) / len2, 0.0, 1.0)
			var d := p.distance_to(pa + ab * t)
			var k := clampf(hw + 0.5 - d, 0.0, 1.0)
			if k > 0.0:
				_blend(img, x, y, col, alpha * k)

static func _disc(img: Image, c: Vector2, r: float, col: Color, alpha: float) -> void:
	_ring(img, c, 0.0, r, col, alpha)

## A ring from r0 to r1 (metres); `fade` fades it out toward r1 (scorch).
static func _ring(img: Image, c: Vector2, r0: float, r1: float, col: Color, alpha: float, fade := false) -> void:
	var pc := _px(c)
	var a := r0 * INK_PX
	var b := r1 * INK_PX
	for y in range(int(pc.y - b - 2), int(pc.y + b + 3)):
		for x in range(int(pc.x - b - 2), int(pc.x + b + 3)):
			var d := Vector2(x + 0.5, y + 0.5).distance_to(pc)
			var k := clampf(d - a + 0.5, 0.0, 1.0) * clampf(b + 0.5 - d, 0.0, 1.0)
			if fade and b > a:
				k *= 1.0 - clampf((d - a) / (b - a), 0.0, 1.0)
			if k > 0.0:
				_blend(img, x, y, col, alpha * k)
