extends Control
## Frontline's start-screen vignette: two lands meeting at a burning front line, and a
## strike that breaks a shield, then brings a unit down. The units are the table's own; the
## table lies on its side, because the picture is wide and low.

const LOOP := 4.2
const STRIKES: Array[float] = [0.6, 2.1]
const FLIGHT := 0.4
const RISE := 3.7   # the fallen one stands up again
const CAST: Array[int] = [FrontCards.C_JAMMER, FrontCards.C_LASER_SNIPER, FrontCards.C_BREACHER, FrontCards.C_ROCKET_TROOPER]
const FOE := 1
const ME := 3

var _t := 0.0
var _was := 0.0
var _ground := ColorRect.new()
var _mat := ShaderMaterial.new()
var _table := Node2D.new()
var _on := Control.new()
var _units: Array[FrontUnit] = []

func _ready() -> void:
	clip_contents = true
	_mat.shader = preload("res://assets/shaders/front_ground.gdshader")
	_ground.material = _mat
	FrontView.dress(_mat, 0, 0)
	FrontView.dress(_mat, 1, 1)
	_on.draw.connect(_draw_strikes)
	_ground.rotation = PI * 0.5
	for c: Control in [_ground, _on]:
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_on.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for n: Node in [_ground, _table, _on]:
		add_child(n)
	await FrontFaces.sample(self, CAST)
	# Without a renderer nothing is painted, and the picture stays an empty field.
	if not is_inside_tree() or not CAST.all(func(id: int) -> bool: return FrontFaces.tokens.has(id)):
		return
	for i in range(CAST.size()):
		_units.append(null)
		_place(i)

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	var hot: bool = get_parent() != null and get_parent().get("hot") == true
	var d := delta * (1.0 if hot else 0.55)
	_t += d
	# The shader's rims and hand shade are sized for a full table.
	_ground.position = Vector2(size.x, 0)
	_ground.size = Vector2(size.y, size.x)
	_mat.set_shader_parameter("px", _ground.size * 2.4)
	_mat.set_shader_parameter("line_y", size.x * 2.4 * 0.5)
	if not _units.is_empty():
		_step_units(d)
	_on.queue_redraw()

func _scale() -> float:
	return clampf(minf(size.x / 460.0, size.y / 134.0), 0.3, 1.2)

func _spot(i: int) -> Vector2:
	# Theirs on the right, ours on the left; the two who fight stand at the front.
	var out := (68.0 if i % 2 == 1 else 176.0) * _scale()
	return Vector2(size.x * 0.5 + (out if i < 2 else -out), size.y * 0.51)

func _place(i: int) -> void:
	var power := int(FrontCards.get_card(CAST[i]).power)
	var u := FrontUnit.new({"uid": i, "id": CAST[i], "power": power, "base": power, "eff": power, "shield": i == FOE})
	u.home = _spot(i)
	u.position = u.home
	_units[i] = u
	_table.add_child(u)

func _step_units(d: float) -> void:
	var k := fmod(_t, LOOP)
	for i in range(_units.size()):
		var u := _units[i]
		if u == null:
			if k >= RISE or k < STRIKES[0]:
				_place(i)
				_units[i].slam()
			continue
		u.home = _spot(i)
		u.fit = _scale()
		if i == FOE and not u.dead:
			if _passed(STRIKES[0] + FLIGHT, k):
				u.shield_hit()
				u.struck(_spot(ME), 0.4)
				u.lit_up(Color(0.7, 1.1, 1.6))  # softer than on the table: nothing blooms here
			elif _passed(STRIKES[1] + FLIGHT, k):
				u.struck(_spot(ME))
				u.die(FrontFx.FIRE)
		if not u.step(d):
			u.queue_free()
			_units[i] = null
	_was = k

func _passed(at: float, k: float) -> bool:
	return _was < at and k >= at

func _draw_strikes() -> void:
	if _units.is_empty():
		return
	var sc := _scale()
	var k := fmod(_t, LOOP)
	var foe := _spot(FOE)
	var me := _spot(ME)
	for at in STRIKES:
		var u := (k - at) / FLIGHT
		if u >= 0.0 and u < 1.0:
			for i in range(7):
				var q := me.lerp(foe, maxf(0.0, u - i * 0.05))
				_blob(q, (30.0 - i * 3.0) * sc, Color(1.0, 0.62 - i * 0.06, 0.15, 0.9 - i * 0.11))
		var v := (k - at - FLIGHT) / 0.5
		if v >= 0.0 and v < 1.0:
			var col := Color(0.6, 0.88, 1.0) if at < 1.0 else Color(1.0, 0.6, 0.2)
			_blob(foe, (80.0 + 60.0 * v) * sc, Color(col, 1.0 - v))

func _blob(at: Vector2, r: float, col: Color) -> void:
	_on.draw_texture_rect(FrontArt.fx("glow"), Rect2(at - Vector2.ONE * r, Vector2.ONE * r * 2.0), false, col)
