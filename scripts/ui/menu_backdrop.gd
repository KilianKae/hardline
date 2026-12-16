extends Control
## Animated main menu background: the arena floor drifting under a dimmed
## "attract mode" of little players that wander, aim and trade tracers,
## with a vignette and a dark band on the left that keeps the menu readable.

const AGENTS := 7
const SCALE := 0.9

var _t := 0.0
var _agents: Array = []   # {pos, vel, aim, target, color, cool, wander}
var _tracers: Array = []  # {from, to, color, life}
var _rng := RandomNumberGenerator.new()
var _floor: Texture2D
var _body: Texture2D
var _head: Texture2D
var _gun: Texture2D
var _shadow: Texture2D
var _left_band: GradientTexture2D
var _vignette: GradientTexture2D

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rng.randomize()
	_floor = Fx.tex("floor")
	_body = Fx.tex("player_body")
	_head = Fx.tex("player_head")
	_gun = Fx.tex("gun_smg")
	_shadow = Fx.tex("soft_dot")
	_left_band = _gradient(GradientTexture2D.FILL_LINEAR, Vector2(0, 0.5), Vector2(1, 0.5),
		[Color(0.035, 0.04, 0.055, 0.9), Color(0.035, 0.04, 0.055, 0.7), Color(0.035, 0.04, 0.055, 0.0)], [0.0, 0.55, 1.0])
	_vignette = _gradient(GradientTexture2D.FILL_RADIAL, Vector2(0.5, 0.5), Vector2(1.05, 1.05),
		[Color(0, 0, 0, 0), Color(0, 0, 0, 0.75)], [0.45, 1.0])
	for i in range(AGENTS):
		_agents.append({
			"pos": Vector2(_rng.randf_range(300, 1200), _rng.randf_range(80, 660)),
			"vel": Vector2.ZERO,
			"aim": _rng.randf() * TAU,
			"target": (i + 1) % AGENTS,
			"color": Player.COLORS[i % Player.COLORS.size()],
			"cool": _rng.randf_range(0.5, 2.5),
			"wander": Vector2.from_angle(_rng.randf() * TAU),
		})

func _gradient(fill: int, from: Vector2, to: Vector2, colors: Array, offsets: Array) -> GradientTexture2D:
	var g := Gradient.new()
	g.colors = PackedColorArray(colors)
	g.offsets = PackedFloat32Array(offsets)
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = fill as GradientTexture2D.Fill
	tex.fill_from = from
	tex.fill_to = to
	tex.width = 256
	tex.height = 256
	return tex

func _process(delta: float) -> void:
	_t += delta
	var area := Rect2(Vector2(40, 40), size - Vector2(80, 80))
	for i in range(_agents.size()):
		var a: Dictionary = _agents[i]
		# Wander: a slowly turning heading, pushed back from the edges.
		var w: Vector2 = a.wander
		a.wander = w.rotated(_rng.randf_range(-1.6, 1.6) * delta).normalized()
		var want: Vector2 = a.wander * 120.0
		var pos: Vector2 = a.pos
		if pos.x < area.position.x + 60: want.x += 160
		if pos.x > area.end.x - 60: want.x -= 160
		if pos.y < area.position.y + 60: want.y += 160
		if pos.y > area.end.y - 60: want.y -= 160
		a.vel = (a.vel as Vector2).move_toward(want, 500.0 * delta)
		a.pos = pos + (a.vel as Vector2) * delta
		var other: Dictionary = _agents[int(a.target)]
		var to: Vector2 = (other.pos as Vector2) - (a.pos as Vector2)
		a.aim = rotate_toward(float(a.aim), to.angle(), 5.0 * delta)
		a.cool = float(a.cool) - delta
		if float(a.cool) <= 0.0:
			a.cool = _rng.randf_range(0.9, 2.8)
			if absf(angle_difference(float(a.aim), to.angle())) < 0.3 and to.length() < 700.0:
				var muzzle: Vector2 = (a.pos as Vector2) + Vector2.from_angle(float(a.aim)) * 34.0 * SCALE
				var miss := Vector2.from_angle(_rng.randf() * TAU) * _rng.randf_range(0.0, 26.0)
				_tracers.append({"from": muzzle, "to": (other.pos as Vector2) + miss, "color": a.color, "life": 0.16})
			if _rng.randf() < 0.35:
				a.target = (int(a.target) + 1 + _rng.randi() % (AGENTS - 1)) % AGENTS
				if int(a.target) == i:
					a.target = (i + 1) % AGENTS
	for tr: Dictionary in _tracers:
		tr.life = float(tr.life) - delta
	_tracers = _tracers.filter(func(tr: Dictionary) -> bool: return float(tr.life) > 0.0)
	queue_redraw()

func _draw() -> void:
	var full := Rect2(Vector2.ZERO, size)
	draw_rect(full, Color("#0c0f15"))
	# Drifting floor.
	var tile := _floor.get_size()
	var drift := Vector2(fmod(_t * 12.0, tile.x), fmod(_t * 7.0, tile.y))
	draw_texture_rect(_floor, Rect2(-tile + drift, size + tile * 2.0), true, Color(0.42, 0.45, 0.55, 0.55))
	# Tracers under the players.
	for tr: Dictionary in _tracers:
		var k := float(tr.life) / 0.16
		var c: Color = (tr.color as Color).lerp(Color(1.0, 0.95, 0.75), 0.6)
		draw_line(tr.from, tr.to, Color(c, 0.55 * k), 3.0, true)
		draw_circle(tr.from, 7.0 * k, Color(1.0, 0.85, 0.5, 0.5 * k))
	for a: Dictionary in _agents:
		_draw_agent(a)
	# Readability: vignette, then the dark band behind the menu column.
	draw_texture_rect(_vignette, full, false)
	draw_texture_rect(_left_band, Rect2(0, 0, minf(size.x, 820.0), size.y), false)
	# A thin accent stripe along the left edge.
	draw_rect(Rect2(0, 0, 4, size.y), Color(UiTheme.ACCENT, 0.85))

func _draw_agent(a: Dictionary) -> void:
	var pos: Vector2 = a.pos
	var aim: float = a.aim
	var col: Color = a.color
	draw_set_transform(pos + Vector2(4, 6), 0.0, Vector2.ONE * 2.0 * SCALE)
	var sh := _shadow.get_size()
	draw_texture(_shadow, -sh / 2.0, Color(0, 0, 0, 0.35))
	draw_set_transform(pos, aim, Vector2.ONE * 0.85 * SCALE)
	var dim := 0.85
	draw_texture(_gun, Vector2(4, -_gun.get_height() / 2.0), Color(dim, dim, dim))
	draw_texture(_body, -_body.get_size() / 2.0, Color(col.r * dim, col.g * dim, col.b * dim))
	draw_texture(_head, Vector2(3, 0) / 0.85 - _head.get_size() / 2.0, Color(dim, dim, dim))
	draw_set_transform_matrix(Transform2D.IDENTITY)
