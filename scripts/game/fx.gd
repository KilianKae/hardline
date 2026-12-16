class_name Fx
extends RefCounted
## Cosmetic effects. Never touches gameplay state; uses its own randomness.

const MAX_DECALS := 260

static var _tex := {}
static var rng := RandomNumberGenerator.new()

static func tex(name: String) -> Texture2D:
	if not _tex.has(name):
		_tex[name] = load("res://assets/sprites/%s.svg" % name)
	return _tex[name]

static func _free_after(node: Node, seconds: float) -> void:
	node.get_tree().create_timer(seconds, false).timeout.connect(node.queue_free)

# --- Shots -----------------------------------------------------------------

static func tracer(layer: Node2D, from: Vector2, to: Vector2, color: Color, width := 3.0, life := 0.12) -> void:
	var line := Line2D.new()
	line.points = PackedVector2Array([from, to])
	line.width = width
	line.default_color = color
	line.begin_cap_mode = Line2D.LINE_CAP_ROUND
	line.end_cap_mode = Line2D.LINE_CAP_ROUND
	var g := Gradient.new()
	g.set_color(0, Color(color, 0.0))
	g.set_color(1, color)
	line.gradient = g
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	line.material = mat
	layer.add_child(line)
	var tw := line.create_tween()
	tw.tween_property(line, "modulate:a", 0.0, life)
	tw.parallel().tween_property(line, "width", width * 0.3, life)
	tw.tween_callback(line.queue_free)

static func muzzle(layer: Node2D, pos: Vector2, angle: float, big := false) -> void:
	var s := Sprite2D.new()
	s.texture = tex("muzzle")
	s.centered = false
	s.offset = Vector2(-2, -16)
	s.position = pos
	s.rotation = angle + rng.randf_range(-0.12, 0.12)
	s.scale = Vector2.ONE * (1.4 if big else 0.9) * rng.randf_range(0.85, 1.15)
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	s.material = mat
	layer.add_child(s)
	var light := PointLight2D.new()
	light.texture = tex("light")
	light.texture_scale = 1.6 if big else 1.1
	light.color = Color(1.0, 0.78, 0.4)
	light.energy = 1.6
	light.position = pos + Vector2.RIGHT.rotated(angle) * 14.0
	layer.add_child(light)
	var tw := s.create_tween()
	tw.tween_property(s, "modulate:a", 0.0, 0.06)
	tw.parallel().tween_property(light, "energy", 0.0, 0.08)
	tw.tween_callback(s.queue_free)
	tw.tween_callback(light.queue_free)

static func _burst(layer: Node2D, pos: Vector2, texture: Texture2D, amount: int, color: Color, speed: Vector2,
		angle: float, spread_deg: float, life: float, scale_range: Vector2, additive := false, gravity := Vector2.ZERO,
		damping := 400.0) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.position = pos
	p.texture = texture
	p.emitting = false
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = amount
	p.lifetime = life
	p.direction = Vector2.RIGHT.rotated(angle)
	p.spread = spread_deg
	p.initial_velocity_min = speed.x
	p.initial_velocity_max = speed.y
	p.gravity = gravity
	p.damping_min = damping * 0.6
	p.damping_max = damping
	p.scale_amount_min = scale_range.x
	p.scale_amount_max = scale_range.y
	p.angle_min = 0.0
	p.angle_max = 360.0
	p.particle_flag_align_y = false
	p.color = color
	var ramp := Gradient.new()
	ramp.set_color(0, color)
	ramp.set_color(1, Color(color, 0.0))
	p.color_ramp = ramp
	p.local_coords = false
	if additive:
		var mat := CanvasItemMaterial.new()
		mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
		p.material = mat
	layer.add_child(p)
	p.emitting = true
	_free_after(p, life + 0.2)
	return p

static func sparks(layer: Node2D, pos: Vector2, normal_angle: float) -> void:
	var p := _burst(layer, pos, tex("spark"), 7, Color(1.0, 0.85, 0.5), Vector2(180, 420), normal_angle, 50.0, 0.22,
		Vector2(0.4, 0.8), true)
	p.particle_flag_align_y = true
	_burst(layer, pos, tex("smoke"), 2, Color(0.7, 0.72, 0.78, 0.35), Vector2(10, 40), normal_angle, 40.0, 0.5,
		Vector2(0.25, 0.4))

static func blood(layer: Node2D, decals: Node2D, pos: Vector2, angle: float, amount := 8) -> void:
	_burst(layer, pos, tex("soft_dot"), amount, Color(0.62, 0.05, 0.08), Vector2(90, 320), angle, 35.0, 0.35,
		Vector2(0.25, 0.55))
	if rng.randf() < 0.6:
		decal(decals, "blood", pos + Vector2.RIGHT.rotated(angle) * rng.randf_range(14, 40), rng.randf_range(0.45, 0.9))

static func debris(layer: Node2D, pos: Vector2) -> void:
	_burst(layer, pos, tex("splinter"), 16, Color(0.85, 0.62, 0.35), Vector2(120, 420), 0.0, 180.0, 0.7,
		Vector2(0.6, 1.2), false, Vector2.ZERO, 500.0)
	_burst(layer, pos, tex("smoke"), 5, Color(0.55, 0.45, 0.35, 0.5), Vector2(20, 80), 0.0, 180.0, 0.8,
		Vector2(0.5, 0.9))

static func explosion(layer: Node2D, decals: Node2D, pos: Vector2, radius: float) -> void:
	var k := radius / 160.0
	var light := PointLight2D.new()
	light.texture = tex("light")
	light.texture_scale = 5.0 * k
	light.color = Color(1.0, 0.6, 0.25)
	light.energy = 2.6
	light.position = pos
	light.shadow_enabled = true
	layer.add_child(light)
	var ring := Sprite2D.new()
	ring.texture = tex("ring")
	ring.position = pos
	ring.scale = Vector2.ONE * 0.2
	ring.modulate = Color(1.0, 0.85, 0.6, 0.9)
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	ring.material = mat
	layer.add_child(ring)
	var tw := ring.create_tween()
	tw.tween_property(ring, "scale", Vector2.ONE * (radius * 2.2 / 128.0), 0.28).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.parallel().tween_property(ring, "modulate:a", 0.0, 0.3)
	tw.parallel().tween_property(light, "energy", 0.0, 0.55)
	tw.tween_callback(ring.queue_free)
	tw.tween_callback(light.queue_free)
	_burst(layer, pos, tex("soft_dot"), 26, Color(1.0, 0.75, 0.3), Vector2(200, 700) * k, 0.0, 180.0, 0.45,
		Vector2(0.6, 1.4), true)
	_burst(layer, pos, tex("spark"), 18, Color(1.0, 0.9, 0.6), Vector2(400, 900) * k, 0.0, 180.0, 0.35,
		Vector2(0.6, 1.0), true).particle_flag_align_y = true
	_burst(layer, pos, tex("smoke"), 14, Color(0.25, 0.24, 0.24, 0.75), Vector2(40, 200) * k, 0.0, 180.0, 1.4,
		Vector2(0.8, 1.8), false, Vector2.ZERO, 150.0)
	decal(decals, "scorch", pos, k * rng.randf_range(1.1, 1.4))

static func decal(decals: Node2D, name: String, pos: Vector2, scale: float) -> void:
	var s := Sprite2D.new()
	s.texture = tex(name)
	s.position = pos
	s.rotation = rng.randf() * TAU
	s.scale = Vector2.ONE * scale
	decals.add_child(s)
	while decals.get_child_count() > MAX_DECALS:
		var old := decals.get_child(0)
		decals.remove_child(old)
		old.queue_free()

static func number(layer: Node2D, pos: Vector2, amount: int, color: Color) -> void:
	var l := Label.new()
	l.text = str(amount)
	l.add_theme_font_size_override("font_size", 20 if amount < 40 else 28)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 5)
	l.position = pos + Vector2(rng.randf_range(-14, 6), -46)
	l.z_index = 50
	var mat := CanvasItemMaterial.new()
	mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	l.material = mat
	layer.add_child(l)
	var tw := l.create_tween()
	tw.tween_property(l, "position:y", l.position.y - 36, 0.6).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(l, "modulate:a", 0.0, 0.6).set_delay(0.25)
	tw.tween_callback(l.queue_free)

static func dash_ghost(layer: Node2D, body: Sprite2D, pos: Vector2, rotation: float, color: Color) -> void:
	var s := Sprite2D.new()
	s.texture = body.texture
	s.position = pos
	s.rotation = rotation
	s.modulate = Color(color, 0.45)
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	s.material = mat
	layer.add_child(s)
	var tw := s.create_tween()
	tw.tween_property(s, "modulate:a", 0.0, 0.25)
	tw.tween_callback(s.queue_free)
