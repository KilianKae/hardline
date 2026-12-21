class_name TiltCabinet
extends Node3D
## One Tiltline arcade machine in 3D, built from primitives in code: the
## cabinet (laminate sides with a T-molding in the player's colour, a lit
## marquee, coin door, control panel with two joysticks), the playfield
## behind glass (TiltBoard holes cut out of the enamel by the board shader,
## each hole a short steel tube into a dark cavity), the chrome rod on its
## two carriages and lead screws, the steel ball, the return tray, and an
## amber LED display for score, bonus, star and balls.
##
## The machine of the player at this screen is `detail`: its lamp casts
## shadows and the lit target glows from inside its hole. The chrome (ball,
## rod, rails) mirrors the room's soft sky (tilt.gd).
##
## Coordinates: the cabinet stands on the floor at its origin facing +z.
## `field` is the playfield's frame: x right, y up the (leaning) board,
## z out of it, origin at the board's bottom-left corner, in metres, the
## same units and axes as TiltSim.

const SHADER := preload("res://assets/shaders/tilt_board.gdshader")
const BALL_SHADER := preload("res://assets/shaders/tilt_ball.gdshader")
const PF_Y := 1.05
const PF_Z := -0.06
const OUTER_W := 0.68
const HEIGHT := 2.24
const TRAY_Y := -0.03
const BOARD_T := 0.01

var detail := false
var color := Color.WHITE
var player_name := ""
var board: TiltBoard
var field: Node3D
var target := 1

var _board_mat: ShaderMaterial
var _holes: MultiMeshInstance3D
var _ball: MeshInstance3D
var _ball_mat: ShaderMaterial
## Your own machine rings your ball in your colour: a 26 mm steel ball is a
## small thing to find on a busy board (first-time players lost it).
var _halo: MeshInstance3D
var _halo_mat: StandardMaterial3D
var _halo_t := 0.0
var _rod: MeshInstance3D
var _car_l: MeshInstance3D
var _car_r: MeshInstance3D
var _screw_mats: Array[StandardMaterial3D] = []
var _numbers: Array[Label3D] = []
var _target_light: OmniLight3D
var _target_glow: MeshInstance3D
var _glow_mat: StandardMaterial3D
var _lcd_score: Label3D
var _lcd_bonus: Label3D
var _lcd_star: Label3D
var _lcd_balls: Label3D
var _name_label: Label3D
var _stick_l: Node3D
var _stick_r: Node3D
var _start_mat: StandardMaterial3D
var _spot: SpotLight3D
var _t := 0.0
var _bonus_ran := 0.0

# What is drawn (remote machines ease toward the latest snapshot).
var _left := TiltSim.BAR_MIN
var _right := TiltSim.BAR_MIN
var _ball_xy := Vector2(TiltSim.BALL_R, TiltSim.BAR_MIN + 0.017)
var _goal_left := TiltSim.BAR_MIN
var _goal_right := TiltSim.BAR_MIN
var _goal_ball := Vector2.ZERO
var _state := TiltSim.Ball.ON_BAR
var _state_t := 0.0
var _from := Vector2.ZERO
var _rim := 0.0
var _spin := 0.0
var _speed := 0.0
var _in_l := 0.0
var _in_r := 0.0
var _smooth := false
## A jolt (TiltServer's JOLTS): seconds since, and which way it kicked.
var _jolt_t := 9.0
var _jolt_dir := 0.0
var _frenzy := false
var _field_home := Vector3.ZERO

static var _mats := {}

func _init(is_detail := false, player_color := Color.WHITE, pname := "") -> void:
	detail = is_detail
	color = player_color
	player_name = pname

func _ready() -> void:
	_build_cabinet()
	_build_field()
	_build_controls()

# --- Materials ----------------------------------------------------------------------

static func mat(key: String) -> StandardMaterial3D:
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	match key:
		"laminate":
			m.albedo_color = Color(0.035, 0.036, 0.042)
			m.roughness = 0.42
			m.metallic_specular = 0.45
		"wood":
			m.albedo_color = Color(0.12, 0.075, 0.045)
			m.roughness = 0.7
		"chrome":
			m.albedo_color = Color(0.9, 0.91, 0.93)
			m.metallic = 1.0
			m.roughness = 0.08
		"steel":
			m.albedo_color = Color(0.97, 0.97, 0.98)
			m.metallic = 1.0
			m.roughness = 0.07
			m.metallic_specular = 1.0
		"brass":
			m.albedo_color = Color(0.78, 0.6, 0.3)
			m.metallic = 1.0
			m.roughness = 0.3
		"dark_metal":
			m.albedo_color = Color(0.08, 0.08, 0.09)
			m.metallic = 0.8
			m.roughness = 0.45
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		"tube":
			# Inside a hole: blackened steel, lit only near the rim.
			m.albedo_color = Color(0.03, 0.03, 0.035)
			m.metallic = 0.0
			m.roughness = 0.85
			m.metallic_specular = 0.1
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		"cavity":
			m.albedo_color = Color(0.004, 0.004, 0.006)
			m.roughness = 1.0
			m.metallic_specular = 0.0
		"black_plastic":
			m.albedo_color = Color(0.02, 0.02, 0.025)
			m.roughness = 0.35
		"glass":
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.albedo_color = Color(0.85, 0.92, 1.0, 0.04)
			m.roughness = 0.04
			m.metallic_specular = 0.3
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		"lcd":
			m.albedo_color = Color(0.03, 0.012, 0.01)
			m.roughness = 0.1
			m.metallic_specular = 0.8
		"tray":
			m.albedo_color = Color(0.1, 0.1, 0.11)
			m.metallic = 0.9
			m.roughness = 0.3
		"carpet":
			m.albedo_color = Color(0.06, 0.045, 0.09)
			m.roughness = 0.95
			var n2 := NoiseTexture2D.new()
			n2.width = 512
			n2.height = 512
			n2.seamless = true
			var fn2 := FastNoiseLite.new()
			fn2.frequency = 0.05
			fn2.fractal_octaves = 3
			n2.noise = fn2
			var g := Gradient.new()
			g.set_color(0, Color(0.035, 0.025, 0.06))
			g.set_color(1, Color(0.11, 0.07, 0.16))
			n2.color_ramp = g
			m.albedo_texture = n2
			m.albedo_color = Color.WHITE
			m.uv1_scale = Vector3(6, 6, 6)
	_mats[key] = m
	return m

static func emissive(c: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c.darkened(0.4)
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = energy
	m.roughness = 0.4
	return m

func _box(parent: Node3D, size: Vector3, pos: Vector3, m: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = m
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi

func _cyl(parent: Node3D, r: float, h: float, pos: Vector3, m: Material, rot := Vector3.ZERO, segs := 16) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = segs
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = m
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi

func _label(parent: Node3D, text: String, size: int, px: float, pos: Vector3, c: Color, shaded := false) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.pixel_size = px
	l.position = pos
	l.modulate = c
	l.shaded = shaded
	l.double_sided = false
	l.outline_size = 0
	l.font = UiTheme.display_font()
	parent.add_child(l)
	return l

# --- Cabinet ------------------------------------------------------------------------

func _build_cabinet() -> void:
	var lam := mat("laminate")
	var half := OUTER_W * 0.5
	# Sides, back, kick panel, header.
	for sx: float in [-1.0, 1.0]:
		_box(self, Vector3(0.025, HEIGHT, 0.78), Vector3(sx * (half - 0.0125), HEIGHT * 0.5, -0.2), lam)
		# T-molding in the player's colour down the front edge.
		_box(self, Vector3(0.027, HEIGHT, 0.008), Vector3(sx * (half - 0.0125), HEIGHT * 0.5, 0.19), emissive(color.darkened(0.4), 0.05))
	_box(self, Vector3(OUTER_W - 0.05, HEIGHT, 0.025), Vector3(0, HEIGHT * 0.5, -0.58), lam)
	_box(self, Vector3(OUTER_W - 0.05, 0.84, 0.04), Vector3(0, 0.42, 0.12), lam)
	# Coin door with two lit slots.
	_box(self, Vector3(0.26, 0.3, 0.012), Vector3(0, 0.5, 0.145), mat("dark_metal"))
	for sx: float in [-0.055, 0.055]:
		_box(self, Vector3(0.03, 0.05, 0.006), Vector3(sx, 0.56, 0.153), emissive(Color(1.0, 0.45, 0.1), 2.0))
	# Header and marquee.
	_box(self, Vector3(OUTER_W - 0.05, 0.26, 0.46), Vector3(0, HEIGHT - 0.13, -0.08), lam)
	var face := _box(self, Vector3(OUTER_W - 0.07, 0.2, 0.01), Vector3(0, HEIGHT - 0.13, 0.155), emissive(Color(0.09, 0.13, 0.32), 1.2))
	face.name = "Marquee"
	_label(self, "TILTLINE", 96, 0.00125, Vector3(0, HEIGHT - 0.11, 0.162), Color(1.6, 1.2, 0.5))
	_name_label = _label(self, player_name.to_upper(), 48, 0.0009, Vector3(0, HEIGHT - 0.195, 0.162), Color(color.r * 1.5, color.g * 1.5, color.b * 1.5))
	# Under the header: the lamp that lights the playfield.
	_spot = SpotLight3D.new()
	_spot.position = Vector3(0, HEIGHT - 0.27, 0.1)
	_spot.light_color = Color(1.0, 0.95, 0.86)
	_spot.light_energy = 2.4
	# A spot's highlight is a hot point, and from where you stand it lands
	# right on the glossy board's upper holes as a glare blob that hides them.
	# The tube's mirror image is drawn on the ball (tilt_ball.gdshader).
	_spot.light_specular = 0.0
	_spot.spot_range = 1.9
	_spot.spot_angle = 52.0
	_spot.spot_attenuation = 0.6
	_spot.shadow_enabled = detail
	_spot.shadow_blur = 1.5
	add_child(_spot)
	_spot.look_at_from_position(_spot.position, Vector3(0, PF_Y + 0.42, PF_Z - 0.12), Vector3.UP)
	# Lamp housing lip that hides the tube.
	_box(self, Vector3(OUTER_W - 0.05, 0.03, 0.07), Vector3(0, HEIGHT - 0.275, 0.13), lam)
	var tube := _cyl(self, 0.008, OUTER_W - 0.12, Vector3(0, HEIGHT - 0.282, 0.1), emissive(Color(1, 0.96, 0.9), 4.0), Vector3(0, 0, PI / 2))
	tube.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# A soft fill from the room.
	var fill := OmniLight3D.new()
	fill.position = Vector3(0, 1.4, 0.6)
	fill.light_energy = 0.3
	fill.light_specular = 0.0
	fill.omni_range = 1.4
	fill.light_color = Color(0.7, 0.75, 1.0)
	add_child(fill)

func _build_field() -> void:
	field = Node3D.new()
	field.position = Vector3(-TiltSim.W * 0.5, PF_Y, PF_Z)
	field.rotation.x = -TiltSim.LEAN
	_field_home = field.position
	add_child(field)
	var W := TiltSim.W
	var H := TiltSim.H
	# The playfield: one quad, holes cut by the shader.
	_board_mat = ShaderMaterial.new()
	_board_mat.shader = SHADER
	_board_mat.set_shader_parameter("size", Vector2(W, H))
	var quad := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(W, H)
	quad.mesh = qm
	quad.material_override = _board_mat
	quad.position = Vector3(W * 0.5, H * 0.5, 0.0)
	field.add_child(quad)
	# The dark cavity behind (seen through the holes).
	_box(field, Vector3(W + 0.04, H + 0.04, 0.03), Vector3(W * 0.5, H * 0.5, -BOARD_T - 0.016), mat("cavity"))
	# Hole tubes.
	_holes = MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var tube := CylinderMesh.new()
	tube.top_radius = TiltSim.HOLE_R
	tube.bottom_radius = TiltSim.HOLE_R
	tube.height = BOARD_T
	tube.radial_segments = 20
	tube.rings = 1
	tube.cap_top = false
	tube.cap_bottom = false
	mm.mesh = tube
	_holes.multimesh = mm
	_holes.material_override = mat("tube")
	_holes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	field.add_child(_holes)
	# Frame: side walls the ball bounces off, top and bottom trim.
	var trim := mat("chrome")
	for x: float in [-0.006, W + 0.006]:
		_box(field, Vector3(0.012, H + 0.09, 0.032), Vector3(x, H * 0.5 - 0.045, 0.016), mat("brass"))
	_box(field, Vector3(W + 0.024, 0.016, 0.032), Vector3(W * 0.5, H + 0.008, 0.016), mat("brass"))
	# The return tray under the playfield, and the feeder on the left.
	_box(field, Vector3(W + 0.01, 0.004, 0.034), Vector3(W * 0.5, TRAY_Y - TiltSim.BALL_R - 0.002, 0.016), mat("tray"))
	_box(field, Vector3(W + 0.01, 0.003, 0.03), Vector3(W * 0.5, TRAY_Y + TiltSim.BALL_R + 0.006, 0.03), trim)
	# LED display under the tray.
	var panel_y := -0.085
	_box(field, Vector3(W + 0.024, 0.07, 0.008), Vector3(W * 0.5, panel_y, 0.004), mat("lcd"))
	var amber := Color(2.2, 0.75, 0.2)
	var dim := Color(0.9, 0.5, 0.3)
	_label(field, "SCORE", 22, 0.0006, Vector3(0.075, panel_y + 0.024, 0.0095), dim)
	_label(field, "BONUS", 22, 0.0006, Vector3(0.205, panel_y + 0.024, 0.0095), dim)
	_label(field, "STAR", 22, 0.0006, Vector3(0.3, panel_y + 0.024, 0.0095), dim)
	_label(field, "BALLS", 22, 0.0006, Vector3(0.395, panel_y + 0.024, 0.0095), dim)
	_lcd_score = _label(field, "0", 56, 0.00062, Vector3(0.075, panel_y - 0.006, 0.0095), amber)
	_lcd_bonus = _label(field, str(int(TiltSim.bonus_start(1))), 56, 0.00062, Vector3(0.205, panel_y - 0.006, 0.0095), amber)
	_lcd_star = _label(field, "1", 56, 0.00062, Vector3(0.3, panel_y - 0.006, 0.0095), amber)
	_lcd_balls = _label(field, "3", 56, 0.00062, Vector3(0.395, panel_y - 0.006, 0.0095), amber)
	# Guide rails, carriages, lead screws, motor housings.
	for x: float in [-0.017, W + 0.017]:
		_cyl(field, 0.0045, H + 0.04, Vector3(x, H * 0.5, 0.02), trim)
		var screw := _cyl(field, 0.0035, H + 0.04, Vector3(x + (-0.012 if x < 0 else 0.012), H * 0.5, 0.012), _screw_material())
		screw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_box(field, Vector3(0.04, 0.05, 0.04), Vector3(x + (-0.006 if x < 0 else 0.006), -0.045, 0.012), mat("black_plastic"))
	_car_l = _box(field, Vector3(0.026, 0.018, 0.026), Vector3(-0.017, 0, 0.02), mat("black_plastic"))
	_car_r = _box(field, Vector3(0.026, 0.018, 0.026), Vector3(W + 0.017, 0, 0.02), mat("black_plastic"))
	# The rod.
	_rod = MeshInstance3D.new()
	var rm := CylinderMesh.new()
	rm.top_radius = TiltSim.ROD_R
	rm.bottom_radius = TiltSim.ROD_R
	rm.height = 1.0
	rm.radial_segments = 12
	rm.rings = 1
	_rod.mesh = rm
	var rod_mat := mat("chrome").duplicate() as StandardMaterial3D
	rod_mat.roughness = 0.2
	_rod.material_override = rod_mat
	field.add_child(_rod)
	# The ball.
	_ball = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = TiltSim.BALL_R
	sm.height = TiltSim.BALL_R * 2.0
	sm.radial_segments = 32
	sm.rings = 16
	_ball.mesh = sm
	_ball_mat = ShaderMaterial.new()
	_ball_mat.shader = BALL_SHADER
	_ball.material_override = _ball_mat
	field.add_child(_ball)
	if detail:
		_halo = MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = TiltSim.BALL_R * 1.5
		tm.outer_radius = TiltSim.BALL_R * 2.15
		tm.rings = 40
		tm.ring_segments = 6
		_halo.mesh = tm
		_halo.rotation.x = PI / 2
		_halo_mat = emissive(color.lightened(0.15), 3.0)
		_halo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_halo_mat.albedo_color = color
		_halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_halo.material_override = _halo_mat
		_halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		field.add_child(_halo)
	# Target numbers, the glow cup and light inside the lit target.
	for k in range(TiltBoard.TARGETS):
		var l := _label(field, str(k + 1), 64, 0.00021, Vector3.ZERO, Color(0.95, 0.88, 0.7), true)
		l.name = "Star%d" % (k + 1)
		_numbers.append(l)
	_target_glow = MeshInstance3D.new()
	var gm := CylinderMesh.new()
	gm.top_radius = TiltSim.HOLE_R
	gm.bottom_radius = TiltSim.HOLE_R * 0.7
	gm.height = 0.004
	gm.radial_segments = 20
	_target_glow.mesh = gm
	_target_glow.rotation.x = PI / 2
	# A warm lamp deep in the hole: it lights the hole, it does not fill it
	# (a solid bright disc read as a second ball).
	# Emission only: the target's own lamp sits right in front of it.
	_glow_mat = emissive(Color(1.0, 0.62, 0.2), 0.4)
	_glow_mat.albedo_color = Color.BLACK
	_glow_mat.metallic_specular = 0.0
	_target_glow.material_override = _glow_mat
	field.add_child(_target_glow)
	if detail:
		_target_light = OmniLight3D.new()
		_target_light.light_color = Color(1.0, 0.72, 0.3)
		_target_light.light_energy = 0.5
		_target_light.omni_range = 0.12
		field.add_child(_target_light)
	# The glass in front of it all.
	var glass := MeshInstance3D.new()
	var gq := QuadMesh.new()
	gq.size = Vector2(W + 0.06, H + 0.2)
	glass.mesh = gq
	glass.material_override = mat("glass")
	glass.position = Vector3(W * 0.5, H * 0.5 - 0.06, 0.048)
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	field.add_child(glass)

func _screw_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	var g := Gradient.new()
	g.set_color(0, Color(0.35, 0.36, 0.38))
	g.set_color(1, Color(0.85, 0.86, 0.88))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.width = 4
	gt.height = 16
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(0, 1)
	gt.repeat = GradientTexture2D.REPEAT
	m.albedo_texture = gt
	m.metallic = 1.0
	m.roughness = 0.25
	m.uv1_scale = Vector3(1, 240, 1)
	_screw_mats.append(m)
	return m

func _build_controls() -> void:
	# The control panel slopes toward the player.
	var cp := Node3D.new()
	cp.position = Vector3(0, 0.9, 0.13)
	cp.rotation.x = deg_to_rad(12.0)
	add_child(cp)
	_box(cp, Vector3(OUTER_W - 0.04, 0.05, 0.27), Vector3.ZERO, mat("laminate"))
	_box(cp, Vector3(OUTER_W - 0.06, 0.004, 0.25), Vector3(0, 0.026, 0), emissive(color.darkened(0.72), 0.12))
	for side: int in [0, 1]:
		var base := Node3D.new()
		base.position = Vector3(-0.17 if side == 0 else 0.17, 0.028, 0.02)
		cp.add_child(base)
		_cyl(base, 0.03, 0.006, Vector3.ZERO, mat("black_plastic"), Vector3.ZERO, 24)
		var stick := Node3D.new()
		base.add_child(stick)
		_cyl(stick, 0.006, 0.07, Vector3(0, 0.035, 0), mat("chrome"))
		var knob := MeshInstance3D.new()
		var km := SphereMesh.new()
		km.radius = 0.019
		km.height = 0.038
		knob.mesh = km
		var kmat := StandardMaterial3D.new()
		kmat.albedo_color = color
		kmat.roughness = 0.18
		kmat.clearcoat_enabled = true
		knob.material_override = kmat
		knob.position = Vector3(0, 0.075, 0)
		stick.add_child(knob)
		if side == 0:
			_stick_l = stick
		else:
			_stick_r = stick
	# Start button between them.
	_start_mat = emissive(Color(1.0, 0.25, 0.15), 1.0)
	_cyl(cp, 0.016, 0.014, Vector3(0, 0.032, 0.0), _start_mat, Vector3.ZERO, 24)
	_label(cp, "START", 24, 0.0006, Vector3(0, 0.0272, 0.035), Color(0.8, 0.8, 0.8), true).rotation.x = -PI / 2

# --- Board --------------------------------------------------------------------------

## The playfield's art per TiltBoard style (enamel low, high, paint), drawn
## by tilt_board.gdshader: STARFIELD navy, RACEWAY teal lanes, TERRACES wood
## planks, LAGOON water, HERRINGBONE wine chevrons, ARCHIPELAGO sea chart.
## Classic boards are always STARFIELD.
const THEMES := [
	[Color(0.012, 0.022, 0.06), Color(0.03, 0.06, 0.16), Color(0.9, 0.92, 1.0)],
	[Color(0.008, 0.08, 0.08), Color(0.025, 0.19, 0.18), Color(0.95, 0.93, 0.82)],
	[Color(0.15, 0.065, 0.025), Color(0.29, 0.14, 0.055), Color(1.0, 0.8, 0.42)],
	[Color(0.0, 0.04, 0.07), Color(0.015, 0.15, 0.17), Color(0.45, 1.0, 0.95)],
	[Color(0.1, 0.008, 0.028), Color(0.23, 0.025, 0.065), Color(1.0, 0.55, 0.5)],
	[Color(0.02, 0.06, 0.1), Color(0.04, 0.1, 0.15), Color(0.9, 0.75, 0.48)],
]

func set_board(b: TiltBoard) -> void:
	board = b
	var arr := PackedVector4Array()
	for i in range(b.holes.size()):
		var h := b.holes[i]
		arr.append(Vector4(h.x, h.y, float(b.kinds[i]), b.radii[i]))
	_board_mat.set_shader_parameter("holes", arr)
	_board_mat.set_shader_parameter("hole_count", arr.size())
	_board_mat.set_shader_parameter("board_tint", clampf(float(b.number - 1) * 0.25, 0.0, 1.0))
	# Each layout style has its own enamel, so a new board reads as new.
	var style := b.style if b.gen >= 2 else 0
	var theme: Array = THEMES[style]
	_board_mat.set_shader_parameter("enamel_lo", theme[0])
	_board_mat.set_shader_parameter("enamel_hi", theme[1])
	_board_mat.set_shader_parameter("art", theme[2])
	_board_mat.set_shader_parameter("theme", style)
	var mm := _holes.multimesh
	mm.instance_count = b.holes.size()
	for i in range(b.holes.size()):
		var h := b.holes[i]
		var sc := b.radii[i] / TiltSim.HOLE_R
		var basis := Basis(Vector3.RIGHT, PI / 2) * Basis.from_scale(Vector3(sc, 1.0, sc))
		mm.set_instance_transform(i, Transform3D(basis, Vector3(h.x, h.y, -BOARD_T * 0.5)))
	for k in range(TiltBoard.TARGETS):
		var p := b.target_pos(k + 1)
		var right_side := p.x < TiltSim.W - 0.05
		_numbers[k].position = Vector3(p.x + (0.03 if right_side else -0.03), p.y + 0.012, 0.0006)
	set_target(target)

## Someone else's machine: the bonus is not in the snapshot, so it is
## counted down here while their ball is on the rod, from when their star
## last changed.
func estimated_bonus() -> int:
	return int(maxf(TiltSim.BONUS_FLOOR, TiltSim.bonus_start(target) - TiltSim.BONUS_DRAIN * _bonus_ran))

func set_target(t: int) -> void:
	if t != target:
		_bonus_ran = 0.0
	target = t
	_board_mat.set_shader_parameter("target", t)
	if board == null:
		return
	for k in range(TiltBoard.TARGETS):
		var l := _numbers[k]
		if k + 1 == t:
			l.modulate = Color(1.9, 1.35, 0.55)
			l.shaded = false
		elif k + 1 < t:
			l.modulate = Color(0.45, 1.1, 0.85)
			l.shaded = false
		else:
			l.modulate = Color(0.85, 0.8, 0.66)
			l.shaded = true
	var p := board.target_pos(t)
	_target_glow.position = Vector3(p.x, p.y, -BOARD_T - 0.0005)
	if _target_light != null:
		_target_light.position = Vector3(p.x, p.y, -0.004)

func set_display(score: int, bonus: int, star: int, balls: int) -> void:
	_lcd_score.text = str(score)
	_lcd_bonus.text = str(bonus)
	_lcd_star.text = str(star)
	_lcd_balls.text = str(maxi(0, balls))

func set_player(pname: String, c: Color) -> void:
	player_name = pname
	if _name_label != null:
		_name_label.text = pname.to_upper()

# --- State --------------------------------------------------------------------------

## The machine at this screen (or a host bot): drawn exactly as simulated.
func show_sim(sim: TiltSim, in_l: float, in_r: float) -> void:
	_smooth = false
	_in_l = in_l
	_in_r = in_r
	_set_state(sim.ball, sim.ball_pos())
	_left = sim.left
	_right = sim.right
	_goal_left = sim.left
	_goal_right = sim.right
	_rim = sim.rim_depth
	_spin = sim.spin
	_speed = sim.vs
	if sim.ball == TiltSim.Ball.RETURNING:
		_from = sim.return_from
	_ball_xy = sim.ball_pos()
	_goal_ball = _ball_xy
	if sim.target != target or sim.board != board:
		if sim.board != board:
			set_board(sim.board)
		set_target(sim.target)
	set_display(sim.score, int(sim.bonus), sim.target, sim.balls)

## Someone else's machine, from a snapshot row: eased toward it.
func show_row(bar: Vector2, ball_xy: Vector2, state: int, speed: float) -> void:
	_smooth = true
	_goal_left = bar.x
	_goal_right = bar.y
	_goal_ball = ball_xy
	_speed = speed
	_in_l = clampf((bar.x - _left) * 40.0, -1.0, 1.0)
	_in_r = clampf((bar.y - _right) * 40.0, -1.0, 1.0)
	_set_state(state, ball_xy)

func _set_state(s: int, at: Vector2) -> void:
	if s == _state:
		return
	if s == TiltSim.Ball.SINKING:
		_from = _ball_xy
	elif s == TiltSim.Ball.RETURNING and _state == TiltSim.Ball.SINKING:
		_from = at
	elif s == TiltSim.Ball.ON_BAR:
		_ball_xy = at
	_state = s as TiltSim.Ball
	_state_t = 0.0

## A rival's star bumped this machine: shake the playfield, flash the rails.
func jolt(dir: float) -> void:
	_jolt_t = 0.0
	_jolt_dir = dir
	_board_mat.set_shader_parameter("jolt_at", _ball_xy)

## FRENZY (TiltServer.FRENZY): gold lights chase up the rails.
func frenzy(on: bool) -> void:
	_frenzy = on
	_board_mat.set_shader_parameter("frenzy", 1.0 if on else 0.0)

func _process(delta: float) -> void:
	_t += delta
	_state_t += delta
	if _jolt_t < 0.8:
		_jolt_t += delta
		var k := exp(-_jolt_t * 7.0)
		field.position = _field_home + Vector3(_jolt_dir * 0.006 * k * cos(_jolt_t * 55.0), 0.003 * k * sin(_jolt_t * 70.0), 0.0)
		_board_mat.set_shader_parameter("jolt", exp(-_jolt_t * 4.0) if _jolt_t < 0.8 else 0.0)
		_board_mat.set_shader_parameter("jolt_ring", 0.02 + 0.3 * _jolt_t)
		if _jolt_t >= 0.8:
			field.position = _field_home
			_board_mat.set_shader_parameter("jolt", 0.0)
	if _state == TiltSim.Ball.ON_BAR:
		_bonus_ran += delta
	_board_mat.set_shader_parameter("pulse", 0.5 + 0.5 * sin(_t * 7.0))
	if _frenzy:
		_board_mat.set_shader_parameter("frenzy_t", _t)
	var beat := 0.5 + 0.5 * sin(_t * 7.0)
	_glow_mat.emission_energy_multiplier = 0.22 + 0.3 * beat
	if _target_light != null:
		_target_light.light_energy = 0.3 + 0.25 * beat
	_start_mat.emission_energy_multiplier = 0.6 + 0.8 * (0.5 + 0.5 * sin(_t * 3.0))
	if _smooth:
		var k := 1.0 - exp(-delta * 18.0)
		_left = lerpf(_left, _goal_left, k)
		_right = lerpf(_right, _goal_right, k)
		if _state == TiltSim.Ball.ON_BAR:
			_ball_xy = _ball_xy.lerp(_goal_ball, k)
		_spin += _speed * delta / TiltSim.BALL_R
	_draw_machine(delta)

func _draw_machine(delta: float) -> void:
	var W := TiltSim.W
	var R := TiltSim.BALL_R
	var pl := Vector3(-0.017, _left, R)
	var pr := Vector3(W + 0.017, _right, R)
	var axis := pr - pl
	var y := axis.normalized()
	var z := Vector3(0, 0, 1)
	var x := y.cross(z).normalized()
	z = x.cross(y)
	_rod.transform = Transform3D(Basis(x, y * axis.length(), z), (pl + pr) * 0.5)
	_car_l.position.y = _left
	_car_r.position.y = _right
	# The lead screws turn as the carriages move: scroll the thread.
	if _screw_mats.size() == 2:
		_screw_mats[0].uv1_offset.y = -_left * 240.0 / (TiltSim.H + 0.04) * 4.0
		_screw_mats[1].uv1_offset.y = -_right * 240.0 / (TiltSim.H + 0.04) * 4.0
	if _stick_l != null:
		_stick_l.rotation.x = lerpf(_stick_l.rotation.x, -_in_l * 0.38, 1.0 - exp(-delta * 25.0))
		_stick_r.rotation.x = lerpf(_stick_r.rotation.x, -_in_r * 0.38, 1.0 - exp(-delta * 25.0))
	_ball.visible = true
	var shade := 1.0
	match _state:
		TiltSim.Ball.ON_BAR:
			_ball.position = Vector3(_ball_xy.x, _ball_xy.y, R - _rim * R * 0.28)
			shade = 1.0 - _rim * 0.3
			_ball.rotation = Vector3(0, 0, -_spin)
		TiltSim.Ball.SINKING:
			var f := clampf(_state_t / TiltSim.SINK_TIME, 0.0, 1.0)
			var hole := _goal_ball if _smooth else _ball_xy
			var xy := _from.lerp(hole, minf(1.0, f * 3.0))
			_ball.position = Vector3(xy.x, xy.y - f * 0.004, R - f * f * R * 3.2)
			shade = 0.7 - 0.6 * f
		TiltSim.Ball.RETURNING:
			# Behind the board, then along the tray to the feeder.
			var rt := _state_t / TiltSim.RETURN_TIME
			if rt < 0.35:
				_ball.visible = false
			else:
				var k2 := clampf((rt - 0.35) / 0.65, 0.0, 1.0)
				var tx := lerpf(_from.x, 0.012, k2 * k2 * (3.0 - 2.0 * k2))
				_ball.position = Vector3(tx, TRAY_Y, R + 0.004)
				_ball.rotation = Vector3(0, 0, (_from.x - tx) / R)
			shade = 0.7
		TiltSim.Ball.OVER:
			_ball.position = Vector3(0.012, TRAY_Y, R + 0.004)
			shade = 0.55
	_ball_mat.set_shader_parameter("shade", shade)
	if _halo != null:
		_halo_t += delta
		_halo.visible = _state == TiltSim.Ball.ON_BAR
		# Around the ball's middle, so the camera's angle can't shift it off.
		_halo.position = _ball.position
		var boost := clampf(absf(_speed) / 0.25, 0.0, 1.0)
		if board != null and _halo.visible:
			for i in range(board.holes.size()):
				if board.kinds[i] != 0:
					continue
				var gap := _ball_xy.distance_to(board.holes[i]) - board.radii[i]
				if gap < 0.045:
					boost = maxf(boost, clampf(1.0 - gap / 0.045, 0.0, 1.0))
		var rim_col := color.lightened(lerpf(0.15, 0.42, boost))
		_halo_mat.albedo_color = Color(rim_col.r, rim_col.g, rim_col.b, clampf(0.76 + 0.16 * boost + 0.22 * sin(_halo_t * (5.0 + 3.5 * boost)), 0.0, 1.0))
		_halo_mat.emission = rim_col
		_halo_mat.emission_energy_multiplier = 3.0 + 1.4 * boost

## Where the playfield point (board metres) is in the world.
func world_point(p: Vector2, z := 0.0) -> Vector3:
	return field.global_transform * Vector3(p.x, p.y, z)
