class_name DiceView
extends Node3D
## The Bluffline table in 3D: green felt in a polished wood rim under a
## warm lamp, a leather cup and a pile of dice at every seat. The viewer's
## own seat is always nearest the camera (the table turns when the pad is
## passed on). It animates:
##   - the roll: cups scoop their dice, rattle in the air and slam down one
##     after another; the viewer's dice tumble and settle, and its cup tips
##     back to let it peek
##   - the reveal: every cup lifts away, the dice that count are lit one by
##     one (gold, wild 1s blue), the rest dim, then the lost die flies off
##     the table (or a won one drops in) and a player out of dice topples
##     their cup
##   - a thinking player's cup rocking, a camera kick on every slam
## It knows nothing of the network: Bluffline's scene drives it.

signal event(kind: String, data: Dictionary)

const TABLE_R := 1.05
const SEAT_R := 0.7
const DIE := 0.052
const CUP_H := 0.2
const CUP_MOUTH := 0.108
const CUP_TOP := 0.086
const HOVER := 0.16
## Roll timeline (seconds at rate 1, from the start of the roll).
const SCOOP := 0.3
const SLAM := 1.3
const SLAM_GAP := 0.07
const TUMBLE := 0.95
const PEEK_AFTER := 0.3

class Die:
	var node: MeshInstance3D
	var value := 0
	var spot := Vector3.ZERO
	var rot := Basis.IDENTITY
	var mode := "rest"
	var t := 0.0
	var dur := 1.0
	var from := Vector3.ZERO
	var axis := Vector3.UP
	var angle := 0.0
	var hop := 0.0
	var vel := Vector3.ZERO
	var pop := 0.0
	var pop_target := 0.0
	var gone := false

class Seat:
	var id := 0
	var color := Color.WHITE
	var count := 0
	var out := false
	var index := 0
	var root: Node3D
	var cup: Node3D
	var band: MeshInstance3D
	var body: MeshInstance3D
	var dice: Array = []  # Die
	var hover := 0.0
	var shake := 0.0
	var peek := 0.0
	var lift := 0.0
	var topple := 0.0
	var wobble := 0.0
	var hover_to := 0.0
	var peek_to := 0.0
	var lift_to := 0.0
	var topple_to := 0.0
	var wobble_to := 0.0
	var slammed := true
	var slam_at := 0.0
	var angle := 0.0
	var angle_to := 0.0

var camera: Camera3D
var seats: Array = []  # Seat, in seat order
var viewer := 0
var _rng := RandomNumberGenerator.new()
var _table: Node3D
var _t := 0.0
var _roll_t := -1.0
var _rate := 1.0
var _viewer_dice := PackedInt32Array()
var _viewer_show := false
var _reveal := {}
var _reveal_t := -1.0
var _order: Array = []  # [seat_id, die index, wild] in counting order
var _schedule := PackedFloat32Array()
var counted := 0
var _verdict_sent := false
var _remove_sent := false
var _kick := 0.0
var _cam_base := Transform3D.IDENTITY
var _cam_push := 0.0
var _lamp: SpotLight3D
var _turn_spot: SpotLight3D
var _turn_ring: MeshInstance3D
var _turn_ring_mat: StandardMaterial3D
var _active_id := -1
var _spot_dir := Vector3(0.0, 0.0, SEAT_R)
var _puffs: Array = []

func _ready() -> void:
	_rng.randomize()
	_build()

# --- Building ----------------------------------------------------------------

func _build() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.035, 0.025, 0.02)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.42, 0.33)
	env.ambient_light_energy = 0.32
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.0
	env.ssao_enabled = true
	env.ssao_radius = 0.06
	env.ssao_intensity = 1.8
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = 1.7
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.08
	env.adjustment_contrast = 1.06
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	_lamp = SpotLight3D.new()
	_lamp.light_color = Color(1.0, 0.84, 0.62)
	_lamp.light_energy = 7.5
	_lamp.spot_range = 5.0
	_lamp.spot_angle = 52.0
	_lamp.spot_attenuation = 0.6
	_lamp.spot_angle_attenuation = 1.6
	_lamp.shadow_enabled = true
	_lamp.shadow_blur = 1.5
	_lamp.shadow_bias = 0.02
	_lamp.position = Vector3(0.0, 2.4, 0.15)
	_lamp.rotation = Vector3(-PI * 0.5, 0.0, 0.0)
	add_child(_lamp)
	# Subtle warm parlor spotlight tracking the active bidder's seat.
	_turn_spot = SpotLight3D.new()
	_turn_spot.light_color = Color(1.0, 0.88, 0.65)
	_turn_spot.light_energy = 0.0
	_turn_spot.spot_range = 3.8
	_turn_spot.spot_angle = 22.0
	_turn_spot.spot_attenuation = 0.8
	_turn_spot.spot_angle_attenuation = 1.8
	_turn_spot.shadow_enabled = false
	_turn_spot.position = Vector3(0.0, 1.95, 0.0)
	add_child(_turn_spot)
	var fill := OmniLight3D.new()
	fill.light_color = Color(0.9, 0.55, 0.35)
	fill.light_energy = 0.35
	fill.omni_range = 4.0
	fill.position = Vector3(-1.4, 1.0, 1.6)
	add_child(fill)
	var rim := OmniLight3D.new()
	rim.light_color = Color(0.45, 0.55, 0.9)
	rim.light_energy = 0.25
	rim.omni_range = 4.0
	rim.position = Vector3(1.6, 0.8, -1.6)
	add_child(rim)
	_table = Node3D.new()
	add_child(_table)
	var top := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = TABLE_R
	cyl.bottom_radius = TABLE_R
	cyl.height = 0.06
	cyl.radial_segments = 96
	top.mesh = cyl
	top.position.y = -0.03
	top.material_override = DiceArt.felt()
	_table.add_child(top)
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = TABLE_R - 0.03
	torus.outer_radius = TABLE_R + 0.13
	torus.rings = 96
	torus.ring_segments = 16
	ring.mesh = torus
	ring.scale = Vector3(1.0, 0.55, 1.0)
	ring.position.y = 0.0
	ring.material_override = DiceArt.wood()
	_table.add_child(ring)
	var skirt := MeshInstance3D.new()
	var sk := CylinderMesh.new()
	sk.top_radius = TABLE_R + 0.1
	sk.bottom_radius = TABLE_R + 0.02
	sk.height = 0.16
	sk.radial_segments = 96
	skirt.mesh = sk
	skirt.position.y = -0.1
	skirt.material_override = DiceArt.wood()
	_table.add_child(skirt)
	# A thin brass inlay round the middle.
	var inlay := MeshInstance3D.new()
	var it := TorusMesh.new()
	it.inner_radius = 0.33
	it.outer_radius = 0.342
	it.rings = 96
	it.ring_segments = 6
	inlay.mesh = it
	inlay.scale = Vector3(1.0, 0.15, 1.0)
	inlay.position.y = 0.001
	inlay.material_override = DiceArt.brass()
	_table.add_child(inlay)
	# Pulsing highlight ring on the felt around the active bidder's cup.
	_turn_ring = MeshInstance3D.new()
	var trm := TorusMesh.new()
	trm.inner_radius = CUP_MOUTH * 1.18
	trm.outer_radius = CUP_MOUTH * 1.38
	trm.rings = 48
	trm.ring_segments = 8
	_turn_ring.mesh = trm
	_turn_ring.scale = Vector3(1.0, 0.12, 1.0)
	_turn_ring.position = Vector3(0.0, 0.003, SEAT_R)
	_turn_ring_mat = StandardMaterial3D.new()
	_turn_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_turn_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_turn_ring_mat.albedo_color = Color(1.0, 0.88, 0.58, 0.0)
	_turn_ring.material_override = _turn_ring_mat
	_turn_ring.visible = false
	_table.add_child(_turn_ring)
	# Dim warm parlor floor + radial vignette glow around the circular table.
	var floor := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(14, 14)
	floor.mesh = pm
	floor.position.y = -0.85
	var parlor_sh := Shader.new()
	parlor_sh.code = """
shader_type spatial;
render_mode unshaded;
varying vec3 wp;
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	float r = length(wp.xz);
	float lamp_pool = exp(-pow(max(0.0, r - 0.85) / 1.85, 2.0));
	float rim_glow = smoothstep(3.8, 1.05, r) * 0.45;
	float vig = smoothstep(5.4, 1.15, r);
	float planks = 0.94 + 0.06 * sin(wp.x * 9.0 + sin(wp.z * 1.7) * 0.4);
	vec3 warm = vec3(0.24, 0.14, 0.085);
	vec3 shadow = vec3(0.022, 0.015, 0.014);
	vec3 col = mix(shadow, warm * planks, clamp(lamp_pool * 0.65 + rim_glow, 0.0, 1.0)) * (0.25 + 0.75 * vig);
	ALBEDO = col;
}
"""
	var parlor_mat := ShaderMaterial.new()
	parlor_mat.shader = parlor_sh
	floor.material_override = parlor_mat
	add_child(floor)
	camera = Camera3D.new()
	camera.fov = 41.0
	var eye := Vector3(0.0, 2.15, 1.95)
	var at := Vector3(0.0, 0.0, 0.3)
	_cam_base = Transform3D(Basis.looking_at(at - eye), eye)
	camera.transform = _cam_base
	add_child(camera)
	camera.make_current()

func _make_seat(id: int, color: Color) -> Seat:
	var s := Seat.new()
	s.id = id
	s.color = color
	s.root = Node3D.new()
	_table.add_child(s.root)
	s.cup = Node3D.new()
	s.root.add_child(s.cup)
	s.body = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = CUP_TOP
	cm.bottom_radius = CUP_MOUTH
	cm.height = CUP_H
	cm.cap_bottom = false
	cm.radial_segments = 40
	s.body.mesh = cm
	s.body.position.y = CUP_H * 0.5
	s.body.material_override = DiceArt.leather(color)
	s.cup.add_child(s.body)
	s.band = MeshInstance3D.new()
	var bm := CylinderMesh.new()
	var k := 0.22
	bm.top_radius = lerpf(CUP_MOUTH, CUP_TOP, k + 0.08) + 0.004
	bm.bottom_radius = lerpf(CUP_MOUTH, CUP_TOP, k) + 0.004
	bm.height = CUP_H * 0.09
	bm.radial_segments = 40
	bm.cap_top = false
	bm.cap_bottom = false
	s.band.mesh = bm
	s.band.position.y = CUP_H * (k + 0.04)
	var band_mat := StandardMaterial3D.new()
	band_mat.albedo_color = color
	band_mat.metallic = 0.4
	band_mat.roughness = 0.35
	band_mat.emission_enabled = true
	band_mat.emission = color
	band_mat.emission_energy_multiplier = 0.25
	s.band.material_override = band_mat
	s.cup.add_child(s.band)
	var lip := MeshInstance3D.new()
	var lm := TorusMesh.new()
	lm.inner_radius = CUP_MOUTH - 0.006
	lm.outer_radius = CUP_MOUTH + 0.006
	lm.rings = 40
	lm.ring_segments = 8
	lip.mesh = lm
	lip.position.y = 0.004
	lip.material_override = DiceArt.brass()
	s.cup.add_child(lip)
	var knob := MeshInstance3D.new()
	var km := SphereMesh.new()
	km.radius = 0.026
	km.height = 0.03
	knob.mesh = km
	knob.position.y = CUP_H + 0.004
	knob.material_override = DiceArt.brass()
	s.cup.add_child(knob)
	return s

# --- Seats ---------------------------------------------------------------------

## rows: [{id, color, count, out}] in seat order. The viewer sits nearest.
func set_seats(rows: Array, viewer_id: int, snap := false) -> void:
	var keep := {}
	for s: Seat in seats:
		keep[s.id] = s
	var out: Array = []
	for row: Dictionary in rows:
		var id := int(row.id)
		var s: Seat = keep.get(id)
		if s == null:
			s = _make_seat(id, row.color)
			s.count = int(row.count)
			s.out = bool(row.out)
			s.topple = 1.0 if s.out else 0.0
			s.topple_to = s.topple
			snap = snap or seats.is_empty()
		else:
			keep.erase(id)
			if s.color != row.color:
				s.color = row.color
				s.body.material_override = DiceArt.leather(row.color)
				(s.band.material_override as StandardMaterial3D).albedo_color = row.color
				(s.band.material_override as StandardMaterial3D).emission = row.color
			s.count = int(row.count)
			if bool(row.out) != s.out:
				s.out = bool(row.out)
				s.topple_to = 1.0 if s.out else 0.0
		out.append(s)
	for s: Seat in keep.values():
		s.root.queue_free()
	seats = out
	set_viewer(viewer_id, snap)

func set_viewer(id: int, snap := false) -> void:
	viewer = id
	var n := seats.size()
	if n == 0:
		return
	var v := 0
	for i in range(n):
		if (seats[i] as Seat).id == id:
			v = i
	for i in range(n):
		var s: Seat = seats[i]
		s.index = i
		var a := PI * 0.5 + TAU * float(i - v) / n
		# Turn the short way round.
		s.angle_to = s.angle + wrapf(a - s.angle, -PI, PI)
		if snap:
			s.angle = s.angle_to

func seat(id: int) -> Seat:
	for s: Seat in seats:
		if s.id == id:
			return s
	return null

## Where a seat is on screen: "plate" (out at the rim), "cup" (the top of
## its cup), "cup_base" (low on the cup, also when it lies on its side) or
## "dice" (its pile).
func screen_pos(id: int, where := "plate") -> Vector2:
	var s := seat(id)
	if s == null or camera == null:
		return Vector2(-1000, -1000)
	var dir := Vector3(cos(s.angle), 0.0, sin(s.angle))
	var p := dir * SEAT_R
	match where:
		"plate": p = dir * (TABLE_R + 0.16) + Vector3(0, 0.02, 0)
		"cup": p = s.cup.global_position + Vector3(0, CUP_H + 0.05, 0)
		"cup_base": p = s.cup.global_position + Vector3(0, CUP_H * 0.3, 0)
		"dice": p = dir * SEAT_R + Vector3(0, DIE, 0)
	return camera.unproject_position(p)

func die_screen(id: int, i: int) -> Vector2:
	var s := seat(id)
	if s == null or i < 0 or i >= s.dice.size():
		return Vector2(-1000, -1000)
	return camera.unproject_position((s.dice[i] as Die).node.global_position + Vector3(0, DIE * 0.9, 0))

# --- Dice ---------------------------------------------------------------------

static func spots(n: int) -> Array:
	var out: Array = []
	match n:
		0: pass
		1: out.append(Vector3.ZERO)
		2:
			out.append(Vector3(-0.031, 0, 0.004))
			out.append(Vector3(0.031, 0, -0.004))
		_:
			var r: float = [0.0, 0.0, 0.0, 0.037, 0.047, 0.058][clampi(n, 0, 5)]
			for i in range(n):
				var a := -PI * 0.5 + TAU * i / n + 0.3
				out.append(Vector3(cos(a) * r, 0, sin(a) * r))
	return out

func _clear_dice(s: Seat) -> void:
	for d: Die in s.dice:
		d.node.queue_free()
	s.dice.clear()

## Puts dice with these faces under a seat's cup, at rest or tumbling in.
func _place_dice(s: Seat, faces: PackedInt32Array, tumble: bool) -> void:
	_clear_dice(s)
	var sp := spots(faces.size())
	for i in range(faces.size()):
		var d := Die.new()
		d.value = faces[i]
		d.spot = sp[i]
		d.rot = DiceArt.face_up(d.value, _rng.randf() * TAU)
		d.node = MeshInstance3D.new()
		d.node.mesh = DiceArt.die_mesh()
		d.node.scale = Vector3.ONE * DIE
		d.node.material_override = DiceArt.die_material(s.color)
		s.root.add_child(d.node)
		if tumble:
			d.mode = "tumble"
			d.t = -_rng.randf() * 0.08
			d.dur = TUMBLE * _rng.randf_range(0.85, 1.15)
			d.from = Vector3(_rng.randf_range(-0.03, 0.03), 0.0, _rng.randf_range(-0.03, 0.03))
			d.axis = Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-0.4, 0.4), _rng.randf_range(-1, 1)).normalized()
			d.angle = TAU * _rng.randf_range(1.4, 2.6)
			d.hop = _rng.randf_range(0.05, 0.08)
		s.dice.append(d)
		_pose_die(d)

func _pose_die(d: Die) -> void:
	var pos := d.spot
	var b := d.rot
	match d.mode:
		"tumble":
			var k := clampf(d.t / d.dur, 0.0, 1.0)
			var e := 1.0 - pow(1.0 - k, 3.0)
			pos = d.from.lerp(d.spot, e)
			# Bounces that die away.
			pos.y = d.hop * absf(sin(k * PI * 3.2)) * pow(1.0 - k, 1.6)
			b = Basis(Quaternion(d.axis, d.angle * (1.0 - e))) * d.rot
			if d.t >= d.dur:
				d.mode = "rest"
		"fly":
			pos = d.from + d.vel * d.t + Vector3(0, -2.4 * d.t * d.t, 0)
			b = Basis(Quaternion(d.axis, d.angle * d.t)) * d.rot
		"drop":
			var k := clampf(d.t / d.dur, 0.0, 1.0)
			pos = d.spot + Vector3(0, 0.5 * (1.0 - k) * (1.0 - k) + 0.03 * absf(sin(k * PI * 2.0)) * (1.0 - k), 0)
			b = Basis(Quaternion(d.axis, d.angle * (1.0 - k))) * d.rot
			if d.t >= d.dur:
				d.mode = "rest"
		"scoop":
			var k := clampf(d.t / d.dur, 0.0, 1.0)
			pos = d.spot.lerp(Vector3(0, 0.05, 0), k)
	pos.y += DIE * 0.5 + d.pop * 0.035
	d.node.position = pos
	var sc := DIE * (1.0 + 0.22 * d.pop)
	if d.mode == "scoop":
		sc *= 1.0 - clampf(d.t / d.dur, 0.0, 1.0) * 0.6
	if d.mode == "fly":
		sc *= clampf(1.2 - d.t, 0.0, 1.0)
	d.node.basis = b.scaled(Vector3.ONE * sc)

# --- Rolls ---------------------------------------------------------------------

## A new round: every cup scoops, rattles and slams. `mine`: the viewer's
## dice (shown tumbling under its cup), or empty.
func start_roll(rate: float) -> void:
	_rate = maxf(0.1, rate)
	_roll_t = 0.0
	_reveal = {}
	_reveal_t = -1.0
	counted = 0
	_cam_push = 0.0
	var order := 0
	for s: Seat in seats:
		s.lift_to = 0.0
		s.peek_to = 0.0
		s.wobble_to = 0.0
		if s.out:
			_clear_dice(s)
			continue
		s.hover_to = 1.0
		s.slammed = false
		s.slam_at = SLAM + SLAM_GAP * order
		order += 1
		for d: Die in s.dice:
			d.mode = "scoop"
			d.t = 0.0
			d.dur = SCOOP
			d.pop = 0.0
			d.pop_target = 0.0
			d.node.material_override = DiceArt.die_material(s.color)

## The viewer's dice for this round (shown once its cup slams, if `show`).
func set_viewer_dice(faces: PackedInt32Array, show: bool) -> void:
	_viewer_dice = faces
	_viewer_show = show
	var s := seat(viewer)
	if s == null:
		return
	if _roll_t >= 0.0 and not s.slammed:
		return  # placed at the slam
	if s.dice.size() != faces.size() or _faces(s) != faces:
		_place_dice(s, faces, false)
	s.peek_to = 1.0 if show and not faces.is_empty() and _reveal.is_empty() else 0.0

func _faces(s: Seat) -> PackedInt32Array:
	var out := PackedInt32Array()
	for d: Die in s.dice:
		out.append(d.value)
	return out

## The viewer's cup tips back (peek) or comes down.
func show_viewer_dice(on: bool) -> void:
	_viewer_show = on
	var s := seat(viewer)
	if s != null and _reveal.is_empty():
		s.peek_to = 1.0 if on and not s.dice.is_empty() else 0.0
	for o: Seat in seats:
		if o != s and _reveal.is_empty():
			o.peek_to = 0.0

func set_thinking(id: int) -> void:
	_active_id = id if _reveal.is_empty() else -1
	for s: Seat in seats:
		s.wobble_to = 1.0 if s.id == id and _reveal.is_empty() else 0.0

# --- Reveal ---------------------------------------------------------------------

func reveal(rv: Dictionary, rate: float) -> void:
	_reveal = rv
	_active_id = -1
	_reveal_t = 0.0
	_roll_t = -1.0
	_rate = maxf(0.1, rate)
	counted = 0
	_verdict_sent = false
	_remove_sent = false
	var faces_by := {}
	for row: Array in rv.dice:
		faces_by[int(row[0])] = row[1]
	for s: Seat in seats:
		s.wobble_to = 0.0
		s.peek_to = 0.0
		s.hover_to = 0.0
		if faces_by.has(s.id):
			var f: PackedInt32Array = faces_by[s.id]
			if _faces(s) != f:
				_place_dice(s, f, false)
	# Counting order: round the table from the bidder.
	_order.clear()
	var start := 0
	for i in range(seats.size()):
		if (seats[i] as Seat).id == int(rv.bidder):
			start = i
	var face := int(rv.f)
	var wild := bool(rv.get("wild", false))
	for k in range(seats.size()):
		var s: Seat = seats[(start + k) % seats.size()]
		if not faces_by.has(s.id):
			continue
		# Real faces first, then the wild 1s, so the count reads naturally.
		for pass_wild in [false, true]:
			for i in range(s.dice.size()):
				var d: Die = s.dice[i]
				var is_wild := wild and d.value == 1 and face != 1
				if (d.value == face and not pass_wild) or (is_wild and pass_wild):
					_order.append([s.id, i, is_wild])
	_schedule = DiceRules.count_schedule(_order.size(), int(rv.q))

## The counting order of the reveal: [seat id, die index, wild].
func count_order() -> Array:
	return _order

func reveal_time() -> float:
	return _reveal_t

func _reveal_tick(dt: float) -> void:
	var t0 := _reveal_t
	_reveal_t += dt
	var t := _reveal_t
	var i := 0
	for s: Seat in seats:
		if not s.out or s.lift > 0.0:
			if t0 < 0.35 + 0.05 * i and t >= 0.35 + 0.05 * i and not s.dice.is_empty():
				s.lift_to = 1.0
				if i == 0:
					event.emit("lift", {})
			i += 1
	var face := int(_reveal.f)
	var wild := bool(_reveal.get("wild", false))
	if t0 < DiceRules.LIFT and t >= DiceRules.LIFT:
		for s: Seat in seats:
			for d: Die in s.dice:
				if not DiceRules.matches(d.value, face, wild):
					d.node.material_override = DiceArt.die_material(s.color, "dim")
		_cam_push = 1.0
	var ct := t - DiceRules.LIFT
	while counted < _order.size() and ct >= _schedule[counted]:
		var o: Array = _order[counted]
		var s := seat(int(o[0]))
		counted += 1
		if s != null and int(o[1]) < s.dice.size():
			var d: Die = s.dice[int(o[1])]
			d.pop_target = 1.0
			d.pop = 1.6
			d.node.material_override = DiceArt.die_material(s.color, "wild" if bool(o[2]) else "gold")
		event.emit("count", {"n": counted, "q": int(_reveal.q), "id": int(o[0]), "die": int(o[1]), "wild": bool(o[2])})
	var vt := DiceRules.LIFT + DiceRules.count_time(_order.size(), int(_reveal.q))
	if not _verdict_sent and t >= vt:
		_verdict_sent = true
		_cam_push = 0.4
		event.emit("verdict", _reveal)
	if not _remove_sent and t >= vt + DiceRules.VERDICT:
		_remove_sent = true
		_cam_push = 0.0
		_apply_change()

func _apply_change() -> void:
	var s := seat(int(_reveal.loser))
	if s == null:
		return
	var change := int(_reveal.change)
	if change < 0 and not s.dice.is_empty():
		# The lost die: the one that counted least for the bid, flung away.
		var pick := s.dice.size() - 1
		for i in range(s.dice.size()):
			if not DiceRules.matches((s.dice[i] as Die).value, int(_reveal.f), bool(_reveal.get("wild", false))):
				pick = i
		var d: Die = s.dice[pick]
		d.mode = "fly"
		d.t = 0.0
		d.from = d.spot
		var out_dir := s.root.basis.z
		d.vel = (s.root.basis.inverse() * out_dir) * 0.9 + Vector3(_rng.randf_range(-0.3, 0.3), 1.1, 0)
		d.axis = Vector3(_rng.randf_range(-1, 1), 0.2, _rng.randf_range(-1, 1)).normalized()
		d.angle = 14.0
		d.gone = true
		d.node.material_override = DiceArt.die_material(s.color)
		event.emit("lose", {"id": s.id, "out": bool(_reveal.out)})
		if bool(_reveal.out):
			s.out = true
			s.topple_to = 1.0
	elif change > 0:
		var d := Die.new()
		d.value = _rng.randi_range(1, 6)
		d.rot = DiceArt.face_up(d.value, _rng.randf() * TAU)
		d.node = MeshInstance3D.new()
		d.node.mesh = DiceArt.die_mesh()
		d.node.material_override = DiceArt.die_material(s.color)
		s.root.add_child(d.node)
		s.dice.append(d)
		var sp := spots(s.dice.size())
		for i in range(s.dice.size()):
			(s.dice[i] as Die).spot = sp[i]
		d.mode = "drop"
		d.t = 0.0
		d.dur = 0.7
		d.axis = Vector3.RIGHT
		d.angle = 9.0
		event.emit("gain", {"id": s.id})
	else:
		event.emit("keep", {"id": s.id})

# --- Frame ------------------------------------------------------------------------

func _process(delta: float) -> void:
	_t += delta
	var dt := delta * _rate
	if _roll_t >= 0.0:
		_roll_tick(dt)
	if _reveal_t >= 0.0 and not _reveal.is_empty():
		_reveal_tick(dt)
	for s: Seat in seats:
		_animate_seat(s, delta, dt)
	_update_active_highlight(delta)
	_kick = maxf(0.0, _kick - delta * 3.5)
	var shake := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), 0) * 0.012 * _kick * _kick
	var push := _cam_push_amount(delta)
	var xf := _cam_base
	xf.origin = xf.origin.lerp(Vector3(0, 0.0, 0.1), push * 0.07) + xf.basis * shake
	camera.transform = xf
	for p: Array in _puffs.duplicate():
		if not is_instance_valid(p[0]):
			_puffs.erase(p)  # its seat was rebuilt (a takeover)
			continue
		var node: MeshInstance3D = p[0]
		p[1] = float(p[1]) + delta
		var k := float(p[1]) / 0.55
		if k >= 1.0:
			node.queue_free()
			_puffs.erase(p)
			continue
		node.scale = Vector3.ONE * (1.0 + k * 1.6)
		(node.material_override as StandardMaterial3D).albedo_color.a = 0.32 * (1.0 - k)

var _push := 0.0
func _cam_push_amount(delta: float) -> float:
	_push = lerpf(_push, _cam_push, 1.0 - exp(-delta * 2.2))
	return _push

func _update_active_highlight(delta: float) -> void:
	var active_seat := seat(_active_id) if _active_id >= 0 and _reveal.is_empty() and _roll_t < 0.0 else null
	var k := 1.0 - exp(-delta * 7.0)
	if active_seat != null and not active_seat.out:
		var target_pos := active_seat.root.position
		_spot_dir = _spot_dir.lerp(target_pos, k)
		var pulse := 0.5 + 0.5 * sin(_t * 4.2)
		var tint := Color(1.0, 0.88, 0.62).lerp(active_seat.color, 0.35)
		_turn_spot.light_color = tint
		_turn_spot.light_energy = lerpf(_turn_spot.light_energy, 1.65 + 0.45 * pulse, k)
		if _turn_spot.position.distance_to(_spot_dir) > 0.01:
			_turn_spot.look_at(_spot_dir, Vector3.UP)
		_turn_ring.visible = true
		_turn_ring.position = Vector3(_spot_dir.x, 0.003, _spot_dir.z)
		var rs := 1.0 + 0.06 * pulse
		_turn_ring.scale = Vector3(rs, 0.12, rs)
		_turn_ring_mat.albedo_color = Color(tint.r, tint.g, tint.b, 0.32 + 0.24 * pulse)
	else:
		_turn_spot.light_energy = lerpf(_turn_spot.light_energy, 0.0, k)
		_turn_ring_mat.albedo_color.a = lerpf(_turn_ring_mat.albedo_color.a, 0.0, k)
		if _turn_ring_mat.albedo_color.a < 0.01:
			_turn_ring.visible = false

func _roll_tick(dt: float) -> void:
	var t0 := _roll_t
	_roll_t += dt
	var t := _roll_t
	if t0 < SCOOP * 0.6 and t >= SCOOP * 0.6:
		event.emit("rattle", {})
	for s: Seat in seats:
		if s.out:
			continue
		if t >= SCOOP and not s.slammed:
			for d: Die in s.dice:
				d.node.queue_free()
			s.dice.clear()
		if not s.slammed and t >= s.slam_at:
			s.slammed = true
			s.hover_to = 0.0
			s.hover = minf(s.hover, 0.6)
			_kick = minf(1.0, _kick + 0.5)
			_puff(s)
			event.emit("slam", {"id": s.id, "viewer": s.id == viewer})
			if s.id == viewer and not _viewer_dice.is_empty():
				_place_dice(s, _viewer_dice, true)
		if s.id == viewer and s.slammed and t >= s.slam_at + PEEK_AFTER:
			s.peek_to = 1.0 if _viewer_show and not s.dice.is_empty() else 0.0
	var last := SLAM + SLAM_GAP * seats.size() + TUMBLE + 0.5
	if t > last:
		_roll_t = -1.0

func _puff(s: Seat) -> void:
	var m := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = CUP_MOUTH * 0.9
	tm.outer_radius = CUP_MOUTH * 1.25
	tm.rings = 24
	tm.ring_segments = 6
	m.mesh = tm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.75, 0.85, 0.7, 0.32)
	m.material_override = mat
	m.position = Vector3(0, 0.005, 0)
	s.root.add_child(m)
	m.scale = Vector3(1, 0.2, 1)
	_puffs.append([m, 0.0])

func _animate_seat(s: Seat, delta: float, dt: float) -> void:
	s.angle = lerpf(s.angle, s.angle_to, 1.0 - exp(-delta * 5.0))
	var dir := Vector3(cos(s.angle), 0.0, sin(s.angle))
	s.root.position = dir * SEAT_R
	s.root.basis = Basis.looking_at(-dir)
	# Slams come down hard; everything else eases.
	var hover_rate := 26.0 if s.hover_to < s.hover and s.slammed else 9.0
	s.hover = move_toward(s.hover, s.hover_to, dt * hover_rate * maxf(0.15, absf(s.hover_to - s.hover) + 0.1))
	s.shake = 1.0 if _roll_t >= SCOOP and not s.slammed and not s.out else 0.0
	s.peek = lerpf(s.peek, s.peek_to, 1.0 - exp(-dt * 9.0))
	s.lift = lerpf(s.lift, s.lift_to, 1.0 - exp(-dt * 6.0))
	s.topple = lerpf(s.topple, s.topple_to, 1.0 - exp(-dt * 4.0))
	s.wobble = lerpf(s.wobble, s.wobble_to, 1.0 - exp(-delta * 4.0))
	var xf := Transform3D.IDENTITY
	# Peek: hinge on the far edge (local -Z), the near edge lifts.
	if s.peek > 0.001:
		var pivot := Vector3(0, 0, -CUP_MOUTH)
		xf = Transform3D(Basis(Vector3.RIGHT, -1.3 * s.peek), Vector3.ZERO).translated_local(-pivot)
		xf = Transform3D(Basis.IDENTITY, pivot) * xf
	# Reveal: lifted off in an arc and laid on its side behind the pile (as
	# the camera sees it), so it never hides the dice.
	if s.lift > 0.001:
		var k := s.lift
		var away := s.root.basis.inverse() * Vector3(0.35, 0, -1).normalized()
		away.y = 0.0
		away = away.normalized()
		var axis := Vector3.UP.cross(away).normalized()
		xf = Transform3D(Basis(axis, PI * 0.5 * k), away * 0.15 * k + Vector3(0, CUP_MOUTH * 0.92 * k + 0.2 * sin(PI * k), 0)) * xf
	# Out: knocked over, lying on its side with the mouth away from the camera
	# (the same way a revealed cup lies), a little back from the seat.
	if s.topple > 0.001:
		var k := s.topple
		var away := s.root.basis.inverse() * Vector3(0.25, 0, -1).normalized()
		away.y = 0.0
		away = away.normalized()
		var axis := Vector3.UP.cross(away).normalized()
		xf = Transform3D(Basis(axis, PI * 0.5 * k), away * 0.11 * k + Vector3(0, CUP_MOUTH * 0.92 * k, 0)) * xf
	var y := HOVER * s.hover
	var off := Vector3.ZERO
	var rot := Vector3.ZERO
	if s.shake > 0.0:
		off = Vector3(sin(_t * 47.0 + s.index), sin(_t * 61.0 + s.index * 2.0) * 0.5, cos(_t * 53.0 + s.index)) * 0.014
		rot = Vector3(sin(_t * 39.0 + s.index) * 0.16, 0, cos(_t * 43.0 + s.index) * 0.16)
	if s.wobble > 0.01:
		rot.z += sin(_t * 7.0) * 0.06 * s.wobble
		rot.x += sin(_t * 5.3 + 1.0) * 0.04 * s.wobble
	xf = Transform3D(Basis.from_euler(rot), Vector3(0, y, 0) + off) * xf
	s.cup.transform = xf
	s.cup.visible = true
	# An out player's band goes dark.
	(s.band.material_override as StandardMaterial3D).emission_energy_multiplier = 0.0 if s.out and s.lift < 0.01 else 0.25
	for d: Die in s.dice.duplicate():
		d.t += dt
		d.pop = lerpf(d.pop, d.pop_target, 1.0 - exp(-dt * 10.0))
		if d.mode == "scoop" and d.t >= d.dur:
			d.node.visible = false
		_pose_die(d)
		if d.gone and d.t > 1.2:
			d.node.queue_free()
			s.dice.erase(d)
