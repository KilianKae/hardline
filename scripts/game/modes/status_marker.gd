class_name StatusMarker
extends Node2D
## Above a player's name: the leader's crown (Proto.FLAG_LEADER) and the
## flaming bounty marker of a 3+ kill streak (Proto.FLAG_BOUNTY), from the
## snapshot flags ModeView keeps. A child of the Player, so it hides and
## fades with it (bounty players stay visible through fog anyway).

const HEIGHT := -76.0
const FLAME := [Color("#ff3a1a"), Color("#ff8a2a"), Color("#ffd34a")]

var player: Player
var view: ModeView
var _t := 0.0
var _crown: Texture2D
var _bounty: Texture2D
var _glow: Texture2D

func setup(p: Player, v: ModeView) -> void:
	player = p
	view = v
	name = "StatusMarker"
	z_index = 41  # over the name and health bars (Player._overlay is 40)
	position = Vector2(0, HEIGHT)
	_t = Fx.rng.randf() * 10.0
	var mat := CanvasItemMaterial.new()
	mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	material = mat
	_crown = Fx.tex("crown")
	_bounty = Fx.tex("bounty")
	_glow = Fx.tex("soft_dot")

func _process(delta: float) -> void:
	_t += delta
	var f := view.flags_of(player.id) if view != null else 0
	visible = f != 0 and player.alive
	if visible:
		queue_redraw()

func _draw() -> void:
	var f := view.flags_of(player.id)
	var crown := (f & Proto.FLAG_LEADER) != 0
	var bounty := (f & Proto.FLAG_BOUNTY) != 0
	var x := 0.0
	if crown and bounty:
		x = -17.0
	if crown:
		_draw_crown(Vector2(x, 0))
	if bounty:
		_draw_bounty(Vector2(-x, 0))

func _draw_crown(at: Vector2) -> void:
	var bob := sin(_t * 2.5) * 2.0
	var size := _crown.get_size()
	draw_texture_rect(_glow, Rect2(at - Vector2(26, 22), Vector2(52, 44)), false, Color(1.0, 0.85, 0.3, 0.35))
	draw_texture_rect(_crown, Rect2(at - size / 2.0 + Vector2(0, bob), size), false)

## The bounty icon over flickering flame tongues.
func _draw_bounty(at: Vector2) -> void:
	for i in range(7):
		var k := float(i) / 6.0
		var phase := _t * (7.0 + i * 1.3) + i * 2.1
		var h := 18.0 + 8.0 * sin(phase) + 6.0 * sin(phase * 1.7)
		var w := 7.0 + 2.0 * sin(phase * 0.6)
		var base := at + Vector2(lerpf(-12.0, 12.0, k), 10.0)
		var tip := base + Vector2(3.0 * sin(phase * 0.9), -h - 10.0 * (1.0 - absf(k - 0.5) * 2.0))
		var c: Color = FLAME[i % 3]
		draw_colored_polygon(PackedVector2Array([base + Vector2(-w, 0), tip, base + Vector2(w, 0)]), Color(c, 0.75))
	var size := _bounty.get_size()
	var pop := 1.0 + 0.08 * sin(_t * 9.0)
	draw_texture_rect(_bounty, Rect2(at - size * pop / 2.0, size * pop), false)
