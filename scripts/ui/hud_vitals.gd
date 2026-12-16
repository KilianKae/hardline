class_name HudVitals
extends Control
## Health and armor, bottom left: big numbers beside segmented bars (a tick
## every 25), the health bar green → yellow → red, a light trail that shows
## what the last hit took, and a pulse while health is low. Drawn in code;
## hud.gd feeds it the local player every frame.

const SIZE := Vector2(292, 74)
const BAR_X := 112.0
const BAR_W := 166.0

var hp := 100
var armor := 0
var max_hp := 100
var max_armor := 100
var _hp_trail := 100.0
var _armor_trail := 0.0
var _hold := 0.0
var _t := 0.0
var _medkit: Texture2D
var _shield: Texture2D

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = SIZE
	size = SIZE
	_medkit = Fx.tex("medkit")
	_shield = Fx.tex("armor")

func set_values(new_hp: int, new_armor: int) -> void:
	new_hp = maxi(0, new_hp)
	if new_hp < hp or new_armor < armor:
		_hold = 0.35  # the trail waits a moment, then slides down
	if new_hp > _hp_trail:
		_hp_trail = new_hp
	if new_armor > _armor_trail:
		_armor_trail = new_armor
	hp = new_hp
	armor = new_armor

func _process(delta: float) -> void:
	_t += delta
	_hold = maxf(0.0, _hold - delta)
	if _hold <= 0.0:
		_hp_trail = move_toward(_hp_trail, hp, delta * 120.0)
		_armor_trail = move_toward(_armor_trail, armor, delta * 120.0)
	queue_redraw()

func hp_color() -> Color:
	var share := hp / float(max_hp)
	if share > 0.5:
		return UiTheme.HP_GOOD
	return UiTheme.HP_WARN if share > 0.25 else UiTheme.HP_LOW

func _draw() -> void:
	draw_style_box(UiTheme.box(UiTheme.HUD_PANEL, UiTheme.HUD_EDGE, 10, 1, 0), Rect2(Vector2.ZERO, size))
	var display := UiTheme.display_font()
	var low := hp > 0 and hp / float(max_hp) <= 0.25
	var pulse := 0.5 + 0.5 * sin(_t * 9.0) if low else 0.0
	# Health row.
	var col := hp_color()
	draw_texture_rect(_medkit, Rect2(12, 11, 27, 24), false, Color(1, 1, 1, 0.95))
	var num_col := col.lerp(Color.WHITE, 0.55 - 0.45 * pulse) if low else Color.WHITE
	draw_string_outline(display, Vector2(46, 34), str(hp), HORIZONTAL_ALIGNMENT_LEFT, 62, 28, 4, Color(0, 0, 0, 0.6))
	draw_string(display, Vector2(46, 34), str(hp), HORIZONTAL_ALIGNMENT_LEFT, 62, 28, num_col)
	_bar(Rect2(BAR_X, 15, BAR_W, 14), hp / float(max_hp), _hp_trail / float(max_hp), col, 4)
	# Armor row (dim while empty).
	var a := 1.0 if armor > 0 else 0.4
	draw_texture_rect(_shield, Rect2(15, 44, 20, 22), false, Color(1, 1, 1, a))
	draw_string(display, Vector2(46, 63), str(armor), HORIZONTAL_ALIGNMENT_LEFT, 62, 20, Color(UiTheme.TEXT, a))
	_bar(Rect2(BAR_X, 50, BAR_W, 9), armor / float(max_armor), _armor_trail / float(max_armor), UiTheme.ARMOR, 4)
	if low:
		draw_style_box(UiTheme.box(Color.TRANSPARENT, Color(UiTheme.HP_LOW, 0.35 + 0.45 * pulse), 10, 2, 0), Rect2(Vector2.ZERO, size))

## A segmented bar: dark track, light trail (recent loss), fill, ticks.
func _bar(r: Rect2, share: float, trail: float, fill: Color, segments: int) -> void:
	draw_style_box(UiTheme.box(Color(0, 0, 0, 0.55), Color(1, 1, 1, 0.1), 3, 1, 0), r.grow(1.0))
	var inner := r
	if trail > share:
		draw_rect(Rect2(inner.position, Vector2(inner.size.x * clampf(trail, 0.0, 1.0), inner.size.y)), Color(1, 1, 1, 0.55))
	if share > 0.0:
		var w := inner.size.x * clampf(share, 0.0, 1.0)
		draw_rect(Rect2(inner.position, Vector2(w, inner.size.y)), fill)
		draw_rect(Rect2(inner.position, Vector2(w, maxf(2.0, inner.size.y * 0.3))), Color(1, 1, 1, 0.22))
	for i in range(1, segments):
		var x := inner.position.x + inner.size.x * i / float(segments)
		draw_line(Vector2(x, inner.position.y), Vector2(x, inner.end.y), Color(0, 0, 0, 0.55), 2.0)
