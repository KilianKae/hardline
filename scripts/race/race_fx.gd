class_name RaceFx
extends Node2D
## Racing effects (presentation only): tyre smoke and surface dust, wall
## sparks, drift sparks, boost flames' embers, item-box bursts, rocket trails
## and blasts, confetti at the finish; and skid marks that stay on the track
## for the whole race, painted once into a half-resolution render target
## that is never cleared (cheap however many marks there are).

const MAX_PARTICLES := 900
const SKID_SCALE := 0.5
const KIND_CIRCLE := 0
const KIND_SPARK := 1
const KIND_CONFETTI := 2

## Particle: [pos, vel, life, max_life, size, color, drag, grow, kind, rot, spin]
var _parts: Array = []
var _skid_vp: SubViewport
var _skid_painter: SkidPainter
var _skid_sprite: Sprite2D
var _origin := Vector2.ZERO

func setup_track(track: RaceTrack) -> void:
	_parts.clear()
	if _skid_sprite != null:
		_skid_sprite.queue_free()
		_skid_vp.queue_free()
	var b := track.bounds
	_origin = b.position
	_skid_vp = SubViewport.new()
	_skid_vp.size = Vector2i(int(b.size.x * SKID_SCALE) + 2, int(b.size.y * SKID_SCALE) + 2)
	_skid_vp.transparent_bg = true
	_skid_vp.disable_3d = true
	_skid_vp.render_target_clear_mode = SubViewport.CLEAR_MODE_ONCE
	_skid_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_skid_painter = SkidPainter.new()
	_skid_painter.origin = _origin
	_skid_painter.k = SKID_SCALE
	_skid_vp.add_child(_skid_painter)
	add_child(_skid_vp)
	_skid_sprite = Sprite2D.new()
	_skid_sprite.texture = _skid_vp.get_texture()
	_skid_sprite.centered = false
	_skid_sprite.position = _origin
	_skid_sprite.scale = Vector2.ONE / SKID_SCALE
	_skid_sprite.z_index = -28
	_skid_sprite.z_as_relative = false
	add_child(_skid_sprite)

func _ready() -> void:
	z_index = 8
	z_as_relative = false

func skid(a: Vector2, b: Vector2, alpha: float, surface: int) -> void:
	if _skid_painter == null or a.distance_squared_to(b) > 60.0 * 60.0:
		return
	var col := Color(0.05, 0.05, 0.06, alpha)
	match surface:
		CarPhysics.Surface.OFFROAD, CarPhysics.Surface.MUD:
			col = Color(0.22, 0.16, 0.1, alpha * 0.8)
		CarPhysics.Surface.ICE:
			col = Color(1, 1, 1, alpha * 0.6)
	_skid_painter.add(a, b, col)

func add(pos: Vector2, vel: Vector2, life: float, size: float, col: Color, drag := 2.0, grow := 1.0, kind := KIND_CIRCLE) -> void:
	if _parts.size() >= MAX_PARTICLES:
		_parts.pop_front()
	_parts.append([pos, vel, life, life, size, col, drag, grow, kind, randf() * TAU, randf_range(-11.0, 11.0)])

func burst(pos: Vector2, count: int, speed: float, life: float, size: float, col: Color, spread := TAU, dir := 0.0, drag := 3.0, kind := KIND_CIRCLE) -> void:
	for i in range(count):
		var a := dir + randf_range(-spread * 0.5, spread * 0.5)
		add(pos, Vector2.from_angle(a) * speed * randf_range(0.4, 1.0), life * randf_range(0.6, 1.0), size * randf_range(0.6, 1.2), col, drag, 1.0, kind)

func smoke(pos: Vector2, vel: Vector2, col: Color, size := 10.0, life := 0.7) -> void:
	add(pos + Vector2(randf_range(-4, 4), randf_range(-4, 4)), vel + Vector2(randf_range(-20, 20), randf_range(-20, 20)), life, size, col, 2.5, 2.2)

func explosion(pos: Vector2) -> void:
	burst(pos, 26, 420.0, 0.6, 8.0, Color(1.0, 0.6, 0.15, 1.0))
	burst(pos, 18, 220.0, 0.9, 16.0, Color(0.25, 0.22, 0.22, 0.8), TAU, 0.0, 2.0)
	add(pos, Vector2.ZERO, 0.25, 50.0, Color(1, 0.9, 0.6, 0.8), 0.0, 1.8)

func confetti(pos: Vector2) -> void:
	for i in range(60):
		var c := Color.from_hsv(randf(), 0.75, 1.0)
		add(pos, Vector2.from_angle(randf() * TAU) * randf_range(120, 520), randf_range(0.8, 1.6), randf_range(4.0, 7.5), c, 1.6, 1.0, KIND_CONFETTI)

func _process(delta: float) -> void:
	var i := 0
	while i < _parts.size():
		var p: Array = _parts[i]
		p[2] = float(p[2]) - delta
		if p[2] <= 0.0:
			_parts.remove_at(i)
			continue
		p[1] = (p[1] as Vector2) * exp(-float(p[6]) * delta)
		p[0] = (p[0] as Vector2) + (p[1] as Vector2) * delta
		if int(p[8]) == KIND_CONFETTI:
			p[9] = float(p[9]) + float(p[10]) * delta
		i += 1
	queue_redraw()

func _draw() -> void:
	for p: Array in _parts:
		var t: float = float(p[2]) / float(p[3])
		var pos: Vector2 = p[0]
		var vel: Vector2 = p[1]
		var col: Color = p[5]
		var sz: float = float(p[4]) * lerpf(float(p[7]), 1.0, t)
		var c := Color(col, col.a * t)
		match int(p[8]):
			KIND_SPARK:
				var spd := vel.length()
				if spd > 15.0:
					var dir := vel / spd
					var tail := pos - dir * maxf(sz * 2.6, spd * 0.045)
					draw_line(tail, pos, c, maxf(1.4, sz * 0.7), true)
					draw_line(pos.lerp(tail, 0.35), pos, Color(1.0, 1.0, 1.0, 0.75 * c.a), maxf(1.0, sz * 0.35), true)
				else:
					draw_circle(pos, sz * 0.65, c)
			KIND_CONFETTI:
				var rot := float(p[9])
				var f := Vector2.from_angle(rot)
				var r := Vector2(-f.y, f.x)
				var hw := sz * 0.95
				var hh := sz * (0.35 + 0.3 * absf(cos(rot * 1.7)))
				draw_colored_polygon(PackedVector2Array([
					pos - f * hw - r * hh,
					pos + f * hw - r * hh,
					pos + f * hw + r * hh,
					pos - f * hw + r * hh,
				]), c)
			_:
				draw_circle(pos, sz, c)

## Paints the queued skid segments into the never-cleared target, once each.
class SkidPainter extends Node2D:
	var origin := Vector2.ZERO
	var k := 0.5
	var _queue: Array = []

	func add(a: Vector2, b: Vector2, col: Color) -> void:
		_queue.append([(a - origin) * k, (b - origin) * k, col])
		queue_redraw()

	func _process(_delta: float) -> void:
		# Redraw every frame while there is anything, so each segment is
		# painted in exactly one frame (then the commands go away).
		if not _queue.is_empty() or _drawn:
			queue_redraw()

	var _drawn := false

	func _draw() -> void:
		_drawn = not _queue.is_empty()
		for s: Array in _queue:
			draw_line(s[0], s[1], s[2], 4.0 * k * 2.0)
		_queue.clear()
