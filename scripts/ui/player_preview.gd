extends Control
## Live preview of the local player's look (body in the chosen colour, head,
## hat on the head), slowly turning and aiming like it is looking around.
## Colour -1 ("any") cycles through the palette.

const HAT_DIR := "res://assets/sprites/"

var color_index := -1:
	set(v):
		color_index = v
		queue_redraw()
var hat := 0:
	set(v):
		hat = v
		queue_redraw()
## A fixed body colour (a team shade on the results podium) instead of the
## palette's when its alpha is above 0.
var tint := Color(0, 0, 0, 0)
## Draw scale of the sprite (1 = in-game size).
var zoom := 3.0
var show_ring := true

var _t := 0.0
var _body: Texture2D
var _head: Texture2D
var _gun: Texture2D
var _shadow: Texture2D

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body = Fx.tex("player_body")
	_head = Fx.tex("player_head")
	_gun = Fx.tex("gun_pistol")
	_shadow = Fx.tex("soft_dot")
	_t = randf() * 10.0

## A hat sprite, or null while it is not drawn yet (hats 1..12).
static func hat_texture(index: int) -> Texture2D:
	if index <= 0 or not ResourceLoader.exists(HAT_DIR + "hat_%d.svg" % index):
		return null
	return Fx.tex("hat_%d" % index)

func current_color() -> Color:
	if tint.a > 0.0:
		return tint
	if color_index >= 0:
		return Player.COLORS[color_index % Player.COLORS.size()]
	var n := Player.COLORS.size()
	var f := fmod(_t * 0.6, float(n))
	var a: Color = Player.COLORS[int(f) % n]
	var b: Color = Player.COLORS[(int(f) + 1) % n]
	return a.lerp(b, smoothstep(0.7, 1.0, f - floorf(f)))

func _process(delta: float) -> void:
	_t += delta
	queue_redraw()

func _draw() -> void:
	var c := size / 2.0
	var col := current_color()
	if show_ring:
		var r := minf(size.x, size.y) * 0.44
		draw_circle(c, r, Color(col, 0.07))
		draw_arc(c, r, 0.0, TAU, 64, Color(col, 0.35), 2.0, true)
		# A slow sweeping tick on the ring, like a radar.
		var sweep := _t * 0.9
		draw_arc(c, r, sweep, sweep + 0.5, 16, Color(col, 0.9), 3.0, true)
	# Looking around: a slow turn with small aiming twitches.
	var aim := _t * 0.35 + sin(_t * 1.3) * 0.35 + sin(_t * 3.1) * 0.08
	draw_set_transform(c + Vector2(5, 7) * zoom * 0.5, 0.0, Vector2.ONE * zoom * 2.2)
	draw_texture(_shadow, -_shadow.get_size() / 2.0, Color(0, 0, 0, 0.45))
	draw_set_transform(c, aim, Vector2.ONE * zoom)
	draw_texture(_gun, Vector2(4, -_gun.get_height() / 2.0))
	draw_set_transform(c, aim, Vector2.ONE * zoom * 0.85)
	draw_texture(_body, -_body.get_size() / 2.0, col)
	var head_at := Vector2(3, 0) / 0.85
	draw_texture(_head, head_at - _head.get_size() / 2.0)
	var hat_tex := hat_texture(hat)
	if hat_tex != null:
		draw_texture(hat_tex, head_at - hat_tex.get_size() / 2.0)
	draw_set_transform_matrix(Transform2D.IDENTITY)
