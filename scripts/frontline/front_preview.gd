extends Control
## Frontline's start-screen vignette: two lands meeting at a burning front line, and a
## strike that breaks a shield, then brings a unit down.

const LOOP := 4.2

var _t := 0.0
var _ground := ColorRect.new()
var _mat := ShaderMaterial.new()
var _on := Control.new()

func _ready() -> void:
	clip_contents = true
	_mat.shader = preload("res://assets/shaders/front_ground.gdshader")
	_ground.material = _mat
	FrontView.dress(_mat, 0, 0)
	FrontView.dress(_mat, 1, 1)
	_on.draw.connect(_draw_units)
	for c: Control in [_ground, _on]:
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(c)

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	var hot: bool = get_parent() != null and bool(get_parent().get("hot"))
	_t += delta * (1.0 if hot else 0.55)
	# The shader's rims and hand shade are sized for a full table.
	_mat.set_shader_parameter("px", size * 2.4)
	_mat.set_shader_parameter("line_y", size.y * 2.4 * 0.5)
	_on.queue_redraw()

func _draw_units() -> void:
	var s := size
	var sc := clampf(s.y / 250.0, 0.45, 0.9)
	var k := fmod(_t, LOOP)
	var foe := Vector2(s.x * 0.64, s.y * 0.25)
	var me := Vector2(s.x * 0.64, s.y * 0.75)
	_token(FrontCards.C_JAMMER, 4, Vector2(s.x * 0.36, s.y * 0.25), sc, 1.0)
	_token(FrontCards.C_BREACHER, 5, Vector2(s.x * 0.36, s.y * 0.75), sc, 1.0)
	_token(FrontCards.C_ROCKET_TROOPER, 6, me, sc, 1.0)
	var alive := 1.0 if k < 2.5 else (0.0 if k < 3.7 else (k - 3.7) / 0.5)
	_token(FrontCards.C_LASER_SNIPER, 3, foe, sc, alive)
	if k < 1.0 or k > 3.7:
		_on.draw_arc(foe, 50.0 * sc, 0, TAU, 40, Color(0.55, 0.85, 1.0, 0.9 * alive), 3.0 * sc, true)
	for at: float in [0.6, 2.1]:
		var u := (k - at) / 0.4
		if u >= 0.0 and u < 1.0:
			for i in range(7):
				var q := me.lerp(foe, maxf(0.0, u - i * 0.05))
				_blob(q, (30.0 - i * 3.0) * sc, Color(1.0, 0.62 - i * 0.06, 0.15, 0.9 - i * 0.11))
		var v := (k - at - 0.4) / 0.5
		if v >= 0.0 and v < 1.0:
			var col := Color(0.6, 0.88, 1.0) if at < 1.0 else Color(1.0, 0.6, 0.2)
			_blob(foe, (80.0 + 60.0 * v) * sc, Color(col, 1.0 - v))
			_on.draw_arc(foe, (30.0 + 60.0 * v) * sc, 0, TAU, 40, Color(col, 1.0 - v), 4.0 * sc * (1.0 - v), true)

func _blob(at: Vector2, r: float, col: Color) -> void:
	_on.draw_texture_rect(FrontArt.fx("glow"), Rect2(at - Vector2.ONE * r, Vector2.ONE * r * 2.0), false, col)

func _token(id: int, power: int, at: Vector2, sc: float, a: float) -> void:
	if a <= 0.0:
		return
	var r := Rect2(at - FrontFaces.TOKEN * sc * 0.4, FrontFaces.TOKEN * sc * 0.8)
	var col := FrontCards.faction_color(int(FrontCards.get_card(id).faction))
	FrontArt.draw_round_rect(_on, Rect2(r.position + Vector2(2, 5) * sc, r.size), Color(0, 0, 0, 0.5 * a), 8 * sc)
	FrontArt.draw_round_rect(_on, r.grow(2.5 * sc), Color(FrontArt.GOLD_DARK, a), 8 * sc)
	_on.draw_texture_rect(FrontArt.tex_card(id), r, false, Color(1, 1, 1, a))
	var g := r.position + Vector2.ONE * 9.0 * sc
	_on.draw_circle(g + Vector2(0.5, 2.0) * sc, 15.5 * sc, Color(0, 0, 0, 0.5 * a), true, -1.0, true)
	_on.draw_circle(g, 15.0 * sc, Color(FrontArt.GOLD_DARK, a), true, -1.0, true)
	_on.draw_circle(g, 14.0 * sc, Color(FrontArt.GOLD, a), true, -1.0, true)
	_on.draw_circle(g, 11.6 * sc, Color(col.darkened(0.35), a), true, -1.0, true)
	_on.draw_circle(g - Vector2(1.0, 1.6) * sc, 9.4 * sc, Color(col, a), true, -1.0, true)
	_on.draw_arc(g, 13.0 * sc, PI * 1.05, PI * 1.6, 10, Color(FrontArt.GOLD_BRIGHT, a), 1.6 * sc, true)
	if a >= 1.0:
		var fs := int(20 * sc)
		FrontArt.text(_on, FrontArt.title_font(), g + Vector2(-20, fs * 0.345), str(power), HORIZONTAL_ALIGNMENT_CENTER, 40, fs, Color.WHITE, 4)
