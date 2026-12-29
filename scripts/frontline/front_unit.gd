class_name FrontUnit
extends Node2D
## One unit on the table: its token, its power, and everything it is under (shield, ward,
## mark, frost, keep). It moves itself towards `home`; the view and FrontSpells push it.

const SZ := FrontFaces.TOKEN

var uid := 0
var cid := 0
var data := {}
var home := Vector2.ZERO
var fit := 1.0            # size of this lane's tokens
var mine := true
var flag := Color.TRANSPARENT  # the hero who played it, at a co-op table
var mouse := Vector2.INF  # over this unit, in table space
var hint := {}            # what the shown choice does: FrontSpells.hints
var lit := Color(1, 1, 1, 0)
var chilled := 0.0        # wanted frost
var threat := 0           # damage the Warlord's power will do to it, at a co-op table
var next_burn := false    # Wildfire will burn this one next
var dead := false

var quad := FrontQuad.new(SZ)
var _dome := ColorRect.new()
var _dome_mat := ShaderMaterial.new()
var _top := Node2D.new()
var _halo := Node2D.new()
var _t := randf() * 9.0
var _drop := 0.0          # falling onto the table, 1 to 0
var _squash := 0.0
var _hurt := 0.0
var _jolt := Vector2.ZERO
var _lunge := []          # [to, t, dur]
var _flash := Color(1, 1, 1, 0)
var _pop := 0.0
var _pop_col := Color.WHITE
var _shown := -1.0
var _shield := 0.0
var _hit := 0.0
var _shatter := 0.0
var _frost := 0.0
var _ward := 0.0
var _mark := 0.0
var _pulse := 0.0
var _gone := 0.0
var _burn := Color(4, 1.4, 0.3)
var _tilt := Vector2.ZERO
var _drag_v := Vector2.ZERO

func _init(u: Dictionary) -> void:
	uid = int(u.uid)
	cid = int(u.id)
	data = u
	quad.set_card(cid, true)
	var glow := CanvasItemMaterial.new()
	glow.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_halo.material = glow
	_dome_mat.shader = preload("res://assets/shaders/front_shield.gdshader")
	_dome.material = _dome_mat
	_dome.size = Vector2(150, 156)
	_dome.position = _dome.size * -0.5
	_dome.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for n: Node in [_halo, quad, _dome, _top]:
		add_child(n)
	_halo.draw.connect(_draw_halo)
	_top.draw.connect(_draw_top)

func label() -> String:
	return str(FrontCards.get_card(cid).get("name", "unit"))

## Turns into another card where it stands.
func become(id: int) -> void:
	cid = id
	quad.set_card(cid, true)
	lit_up(Color(1.2, 1.6, 2.6))

## Falls from above and lands `sec` from now.
func slam() -> void:
	_drop = 1.0

func landed() -> void:
	_drop = 0.0
	_squash = 1.0
	_flash = Color(1.5, 1.3, 1.0, 0.55)

func struck(from: Vector2, hard := 1.0) -> void:
	_hurt = 1.0
	_flash = Color(2.2, 1.7, 1.4, 0.75)
	_jolt = (home - from).normalized() * 15.0 * hard

func changed(col: Color) -> void:
	_pop = 1.0
	_pop_col = col

func lit_up(col: Color) -> void:
	_flash = Color(col, 0.35)
	_pulse = 1.0

func shield_hit() -> void:
	_hit = 1.0
	_shatter = 0.001
	_shield = 1.0
	data.shield = false

## Runs at `to`, strikes at the end of `sec`, and walks back.
func lunge(to: Vector2, sec: float) -> void:
	_lunge = [to, 0.0, maxf(0.05, sec)]
	z_index = 20

func die(burn: Color) -> void:
	dead = true
	_burn = burn
	_flash = Color(1.9, 1.1, 0.7, 0.7)

func step(delta: float) -> bool:
	_t += delta
	var ease_k := 1.0 - exp(-delta * 11.0)
	var was := position
	position = position.lerp(home, ease_k)
	_drag_v = _drag_v.lerp((position - was) / maxf(delta, 0.001), minf(1.0, delta * 12.0))
	_drop = maxf(0.0, _drop - delta / 0.18)
	_squash = maxf(0.0, _squash - delta * 4.2)
	_hurt = maxf(0.0, _hurt - delta * 2.6)
	_pop = maxf(0.0, _pop - delta * 2.2)
	_pulse = maxf(0.0, _pulse - delta * 1.7)
	_hit = maxf(0.0, _hit - delta * 1.9)
	_flash.a = maxf(0.0, _flash.a - delta * 6.0)
	_jolt = _jolt.lerp(Vector2.ZERO, minf(1.0, delta * 9.0))
	var on := bool(data.get("shield", false))
	if on:
		_shatter = 0.0
	elif _shatter > 0.0:
		_shatter += delta * 2.4
	_shield = move_toward(_shield, 1.0 if on or (_shatter > 0.0 and _shatter < 1.0) else 0.0, delta * (2.4 if on else 9.0))
	_ward = move_toward(_ward, 1.0 if bool(data.get("ward", false)) else 0.0, delta * 2.6)
	_mark = move_toward(_mark, 1.0 if bool(data.get("marked", false)) else 0.0, delta * 3.4)
	_frost = move_toward(_frost, chilled, delta * 1.5)
	var eff := float(data.get("eff", data.get("power", 0)))
	_shown = eff if _shown < 0.0 else move_toward(_shown, eff, delta * maxf(8.0, absf(eff - _shown) * 7.0))
	if dead:
		_gone += delta * 1.45

	var over := mouse != Vector2.INF
	var want := Vector2(sin(_t * 0.9) * 0.045, cos(_t * 0.7) * 0.05) + Vector2(_drag_v.y, -_drag_v.x) * 0.0007
	if over:
		want = Vector2(-(mouse.y - home.y), mouse.x - home.x) / 52.0 * 0.38
	if _lunge.size() > 0:
		_lunge[1] += delta
	_tilt = _tilt.lerp(want, minf(1.0, delta * 10.0))
	var shake := Vector2(sin(_t * 83.0), cos(_t * 71.0)) * _hurt * 3.6
	var pos := _jolt + shake
	var big := fit * (1.07 if over else 1.0) + _pulse * 0.10 * sin(_pulse * PI)
	var high := 5.0 + _drop * 120.0 + (8.0 if over else 0.0) + _pulse * 14.0
	if _lunge.size() > 0:
		var u: float = _lunge[1] / _lunge[2]
		if u >= 2.3:
			_lunge = []
			z_index = 0
		else:
			# Draws back, leaps, returns.
			var k := -0.16 * sin(clampf(u / 0.35, 0.0, 1.0) * PI * 0.5) if u < 0.35 else (lerpf(-0.16, 0.80, pow((u - 0.35) / 0.65, 2.2)) if u < 1.0 else 0.80 * pow(1.0 - (u - 1.0) / 1.3, 2.0))
			var way: Vector2 = _lunge[0] - home
			pos += way * k
			big *= 1.0 + 0.16 * clampf(k, 0.0, 1.0)
			high += 34.0 * clampf(k, 0.0, 1.0)
			_tilt = _tilt.lerp(Vector2(-signf(way.y) * -0.5 * k, clampf(way.x / 400.0, -0.5, 0.5) * k), 0.5)
	pos.y -= _drop * 150.0
	big *= 1.0 + _drop * 0.55
	quad.position = pos
	quad.scale = Vector2(big * (1.0 + 0.11 * _squash * cos(_squash * 9.0)), big * (1.0 - 0.13 * _squash * cos(_squash * 9.0)))
	quad.rot = _tilt
	quad.lift = high
	quad.put("flash", _flash)
	quad.put("frost", _frost)
	quad.put("dissolve", _gone)
	quad.put("burn", _burn)
	var kill := str(hint.get("kind", "")) == "kill"
	quad.put("doom", 1.0 if kill else 0.0)
	var g := lit
	if over and g.a < 0.6:
		g = Color(1.5, 1.2, 0.6, 0.6)
	if _pulse > 0.0:
		g = Color(_flash.r, _flash.g, _flash.b, maxf(g.a, _pulse * 0.8))
	quad.put("glow", g)
	_dome.scale = Vector2.ONE * big
	_dome.position = pos - _dome.size * 0.5 * big
	_dome.visible = _shield > 0.0 and not dead and _shatter < 1.0
	_dome_mat.set_shader_parameter("amount", _shield)
	_dome_mat.set_shader_parameter("hit", _hit)
	_dome_mat.set_shader_parameter("shatter", clampf(_shatter, 0.0, 1.0))
	_top.position = pos
	_top.scale = Vector2.ONE * big
	_top.visible = _gone < 0.25
	_halo.position = pos
	_halo.scale = Vector2.ONE * big
	_halo.visible = _gone < 0.1 and (_ward > 0.0 or _drop > 0.0)
	_top.queue_redraw()
	if _halo.visible:
		_halo.queue_redraw()
	return _gone < 1.0

func _draw_halo() -> void:
	if _ward > 0.0:
		var tex := FrontArt.fx("rune")
		_halo.draw_set_transform(Vector2.ZERO, _t * 0.5, Vector2.ONE * 158.0 * _ward / tex.get_width())
		_halo.draw_texture(tex, tex.get_size() * -0.5, Color(0.35, 0.95, 2.4, 0.9 * _ward))
		_halo.draw_set_transform(Vector2.ZERO)

func _draw_top() -> void:
	var f := FrontArt.title_font()
	var eff := int(roundf(_shown))
	var base := int(data.get("base", eff))
	var at := Vector2(-SZ.x * 0.5 + 15.0, -SZ.y * 0.5 + 15.0)
	var k := 1.0 + 0.75 * _pop * _pop
	var tex := FrontFaces.gem(FrontCards.faction_color(int(FrontCards.get_card(cid).get("faction", 0))))
	if tex != null:
		var s := 41.0 * k
		_top.draw_texture_rect(tex, Rect2(at - Vector2.ONE * s * 0.5, Vector2.ONE * s), false)
	var col := Color.WHITE if eff == base else (Color("#9dff8f") if eff > base else Color("#ff9c8c"))
	if _pop > 0.0:
		col = col.lerp(_pop_col, _pop)
	var fs := int(24.0 * k)
	FrontArt.text(_top, f, at + Vector2(-30, fs * 0.33), str(eff), HORIZONTAL_ALIGNMENT_CENTER, 60, fs, col, 7)

	# What it keeps doing while it stands: always the same corner.
	var marks: Array = []
	if bool(data.get("carry", false)):
		marks.append(["lock", FrontArt.GOLD_BRIGHT])
	match FrontCards.base(cid):
		FrontCards.C_FLAK_TURRET: marks.append(["target", Color("#ffb27a")])
		FrontCards.C_BURST_TROOPER: marks.append(["up", Color("#9dff8f")])
		FrontCards.C_HILL_COMMANDER: marks.append(["up", Color("#ffe58a")])
		FrontCards.C_BARREL: marks.append(["bomb", Color("#ffb27a")])
		FrontCards.C_HOLO_DECOY: marks.append(["cards", Color("#a9dcff")])
		FrontCards.C_PHOENIX: marks.append(["bird", Color("#ffb27a")])
		FrontCards.C_BEAR: marks.append(["paw", Color("#9dff8f")])
		FrontCards.C_SENTINEL: marks.append(["tower", FrontArt.GOLD_BRIGHT])
		FrontCards.C_SEED:
			if int(data.get("timer", 0)) > 0:
				marks.append([str(int(data.timer)), Color("#9dff8f")])
	var m := Vector2(SZ.x * 0.5 - 13.0, -SZ.y * 0.5 + 13.0)
	for e: Array in marks:
		var big := 1.0 + _pulse * 0.6
		_top.draw_circle(m, 10.5 * big, Color(0.05, 0.03, 0.03, 0.88), true, -1.0, true)
		_top.draw_circle(m, 10.5 * big, FrontArt.GOLD_DARK, false, 1.4, true)
		if str(e[0]).is_valid_int():
			_top.draw_string(f, m + Vector2(-12, 5.5), e[0], HORIZONTAL_ALIGNMENT_CENTER, 24, 16, e[1])
		else:
			FrontArt.icon(_top, e[0], m, 6.3 * big, e[1])
		m.y += 23.0

	if flag.a > 0.0:
		# A pennant in its hero's colour.
		var p := Vector2(-SZ.x * 0.5 + 6.0, -SZ.y * 0.5 + 34.0)
		_top.draw_colored_polygon(PackedVector2Array([p, p + Vector2(17, 0), p + Vector2(17, 22), p + Vector2(8.5, 15), p + Vector2(0, 22)]), flag.darkened(0.1))
		_top.draw_polyline(PackedVector2Array([p, p + Vector2(17, 0), p + Vector2(17, 22), p + Vector2(8.5, 15), p + Vector2(0, 22), p]), Color(0.05, 0.03, 0.03, 0.95), 1.6, true)

	if _mark > 0.0:
		var r := lerpf(120.0, 45.0, _mark)
		var c := Color(1.0, 0.16, 0.20, _mark)
		var a := _t * 0.8
		_top.draw_arc(Vector2.ZERO, r, 0, TAU, 40, c, 2.4, true)
		for i in range(4):
			var v := Vector2.from_angle(a + PI * 0.5 * i)
			_top.draw_line(v * (r - 11.0), v * (r + 8.0), c, 4.0, true)
		_plate(Vector2(0, 26), "+2 DMG", c, 11)
	if next_burn and not dead:
		var bob := sin(_t * 5.0) * 2.0
		_plate(Vector2(0, SZ.y * 0.5 - 25.0 + bob * 0.3), "-%d" % FrontSim.WILDFIRE_DMG, Color("#ff8a3c"), 13, "flame")
	if threat > 0 and hint.is_empty() and not dead:
		var c := Color("#ff6a4d")
		var r := 27.0 + 2.0 * sin(_t * 4.0)
		for i in range(4):
			var v := Vector2.from_angle(PI * 0.25 + PI * 0.5 * i)
			_top.draw_arc(Vector2(0, 2), r, v.angle() - 0.42, v.angle() + 0.42, 10, Color(0, 0, 0, 0.6), 6.0, true)
			_top.draw_arc(Vector2(0, 2), r, v.angle() - 0.42, v.angle() + 0.42, 10, c, 3.0, true)
		_plate(Vector2(0, 2), "Safe" if bool(data.get("shield", false)) else "-%d" % threat, Color("#8fd0ff") if bool(data.get("shield", false)) else c, 14)
	if not hint.is_empty() and not dead:
		_draw_hint(f)

## The outcome of the shown choice, on the unit it happens to.
func _draw_hint(f: Font) -> void:
	var beat := 1.0 + 0.05 * sin(_t * 7.0)
	var kind := str(hint.kind)
	var col: Color = hint.col
	if kind == "kill":
		FrontArt.icon(_top, "skull", Vector2(1, 6), 25.0 * beat, Color(0, 0, 0, 0.8))
		FrontArt.icon(_top, "skull", Vector2(0, 3), 23.0 * beat, Color("#ffe9dc"))
	elif kind == "block":
		FrontArt.icon(_top, "shield", Vector2(0, 2), 24.0 * beat, Color(0, 0, 0, 0.75))
		FrontArt.icon(_top, "shield", Vector2(0, 0), 20.0 * beat, Color("#8fd0ff"))
	elif str(hint.tag) != "":
		FrontArt.text(_top, f, Vector2(-60, 14), str(hint.tag), HORIZONTAL_ALIGNMENT_CENTER, 120, int(34 * beat), col.lightened(0.45), 10)
	var line := str(hint.get("line", ""))
	if line != "":
		_plate(Vector2(0, SZ.y * 0.5 - 6.0), line, col.lightened(0.25), 14)

func _plate(at: Vector2, s: String, col: Color, size: int, icon := "") -> void:
	var f := FrontArt.title_font()
	var w := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x + 14.0 + (size if icon != "" else 0)
	var r := Rect2(at - Vector2(w * 0.5, size * 0.72), Vector2(w, size * 1.44))
	FrontArt.draw_round_rect(_top, r, Color(0.06, 0.03, 0.03, 0.92), 6, col, 1.0)
	var x := r.position.x + 7.0
	if icon != "":
		FrontArt.icon(_top, icon, Vector2(x + size * 0.32, at.y), size * 0.44, col)
		x += size
	_top.draw_string(f, Vector2(x, at.y + size * 0.36), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col.lightened(0.35))
