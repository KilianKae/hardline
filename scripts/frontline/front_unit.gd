class_name FrontUnit
extends Node2D
## One unit on the table: its token, its power, and everything it is under (shield, ward,
## mark, frost, keep). It moves itself towards `home`; the view and FrontSpells push it.

const SZ := FrontFaces.TOKEN
const HARM := Color("#ff7a45")   # rims of marks: it hurts someone, it grows, it lasts, it is tricky
const GROW := Color("#5fd66a")
const LAST := Color("#f0b93a")
const TRICK := Color("#6cb8ff")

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
	_dome.size = Vector2(136, 142)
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
	var col := Color.WHITE if eff == base else (Color("#b0ff9c") if eff > base else Color("#ffb3a6"))
	if eff != base:
		# Changed Power stands on a dark stone of its own colour: bright green on a green gem
		# or red on a red one would drown.
		_top.draw_circle(at, 13.8 * k, Color(0.02, 0.17, 0.06) if eff > base else Color(0.24, 0.02, 0.03), true, -1.0, true)
		_top.draw_circle(at, 13.2 * k, Color("#6df06a") if eff > base else Color("#ff6f58"), false, 1.6, true)
	if _pop > 0.0:
		col = col.lerp(_pop_col, _pop)
	var fs := int((24.0 if eff < 10 else 21.0) * k)
	FrontArt.text(_top, f, at + Vector2(-30, fs * 0.325), str(eff), HORIZONTAL_ALIGNMENT_CENTER, 60, fs, col, 7)

	# What it keeps doing while it stands: always the same corner.
	var marks: Array = []
	if bool(data.get("carry", false)):
		marks.append(["lock", LAST])
	match FrontCards.base(cid):
		FrontCards.C_FLAK_TURRET: marks.append(["target", HARM])
		FrontCards.C_BURST_TROOPER: marks.append(["up", GROW])
		FrontCards.C_HILL_COMMANDER:
			var left := FrontSim.DRUID_TOTAL - int(data.get("given", 0))
			if left > 0:
				marks.append(["up", GROW, str(left)])
		FrontCards.C_BARREL: marks.append(["bomb", HARM])
		FrontCards.C_HOLO_DECOY: marks.append(["cards", TRICK])
		FrontCards.C_PHOENIX: marks.append(["bird", LAST])
		FrontCards.C_BEAR: marks.append(["paw", GROW])
		FrontCards.C_SENTINEL: marks.append(["tower", LAST])
		FrontCards.C_SEED:
			if int(data.get("timer", 0)) > 0:
				marks.append(["seed", GROW, str(int(data.timer))])
	# They sit on the corner like the Power on the other side: same middle, same overhang.
	var m := Vector2(SZ.x * 0.5 - 12.0, -SZ.y * 0.5 + 13.0)
	for e: Array in marks:
		var rim: Color = e[1]
		var count := str(e[2]) if e.size() > 2 else ""
		var r := 14.0 * (1.0 + _pulse * 0.6)
		_top.draw_circle(m + Vector2(0.6, 1.4), r + 0.6, Color(0, 0, 0, 0.5), true, -1.0, true)
		# A count stands before its own symbol, which steps back.
		FrontArt.badge(_top, e[0], m, r, rim, Color(rim.lightened(0.62), 0.30 if count != "" else 1.0), Color(rim.darkened(0.84), 0.96))
		if count != "":
			FrontArt.text(_top, f, m + Vector2(-14, 6.2), count, HORIZONTAL_ALIGNMENT_CENTER, 28, 18, rim.lightened(0.62), 5)
		m.y += 28.0

	if flag.a > 0.0:
		_draw_pennant(Vector2(-SZ.x * 0.5 + 5.0, -SZ.y * 0.5 + 35.0))

	# What will happen to it, stacked upwards from just above the name.
	var low := 17.0
	if next_burn and not dead:
		_plate(Vector2(0, low + 2.0 * sin(_t * 5.0) * 0.3), "-%d" % FrontSim.WILDFIRE_DMG, Color("#ff8a3c"), 13, "flame")
		low -= 21.0
	if _mark > 0.0:
		# A reticle over the portrait, clear of the name and the Power.
		var r := lerpf(110.0, 27.0, _mark)
		var c := Color(1.0, 0.22, 0.24, _mark)
		var mid := Vector2(2, -6)
		_top.draw_arc(mid, r, 0, TAU, 40, Color(0, 0, 0, 0.55 * _mark), 5.0, true)
		_top.draw_arc(mid, r, 0, TAU, 40, c, 2.6, true)
		for i in range(4):
			var v := Vector2.from_angle(_t * 0.8 + PI * 0.5 * i)
			_top.draw_line(mid + v * (r - 8.0), mid + v * (r + 5.0), Color(0, 0, 0, 0.55 * _mark), 6.0, true)
			_top.draw_line(mid + v * (r - 7.0), mid + v * (r + 4.0), c, 3.6, true)
		if hint.is_empty():
			_plate(Vector2(0, low), "+2 DMG", c, 12, "target")
			low -= 21.0
	if threat > 0 and hint.is_empty() and not dead:
		var safe := bool(data.get("shield", false))
		var c := Color("#8fd0ff") if safe else Color("#ff6a4d")
		var mid := Vector2(0, minf(low, 2.0))
		var r := 27.0 + 2.0 * sin(_t * 4.0)
		if _mark <= 0.0:
			for i in range(4):
				var a := PI * 0.25 + PI * 0.5 * i
				_top.draw_arc(mid, r, a - 0.42, a + 0.42, 10, Color(0, 0, 0, 0.6), 6.0, true)
				_top.draw_arc(mid, r, a - 0.42, a + 0.42, 10, c, 3.0, true)
		_plate(mid, "Safe" if safe else "-%d" % threat, c, 15, "shield" if safe else "sword")
	if not hint.is_empty() and not dead:
		_draw_hint(f)

## The outcome of the shown choice, on the unit it happens to.
func _draw_hint(f: Font) -> void:
	var beat := 1.0 + 0.05 * sin(_t * 7.0)
	var kind := str(hint.kind)
	var col: Color = hint.col
	# The palette's red and green are too dark to read over the art.
	if col == FrontArt.BUFF_COL:
		col = Color("#6df06a")
	elif col == FrontArt.DMG_COL:
		col = Color("#ff6f58")
	if kind == "kill" or kind == "block":
		var kill := kind == "kill"
		var r := 25.0 * beat
		var rim := Color("#ff4a35") if kill else Color("#6cb8ff")
		_top.draw_circle(Vector2(0, 3), r + 3.0, Color(0, 0, 0, 0.55), true, -1.0, true)
		FrontArt.badge(_top, "skull" if kill else "shield", Vector2(0, 1), r, rim, Color("#fff0e4") if kill else Color("#cfeaff"),
			Color(rim.darkened(0.80), 0.90))
	elif str(hint.tag) != "":
		FrontArt.text(_top, f, Vector2(-60, 14), str(hint.tag), HORIZONTAL_ALIGNMENT_CENTER, 120, int(36 * beat), col.lightened(0.22), 11)
	var line := str(hint.get("line", ""))
	if line != "":
		var mark: String = {"block": "shield", "shield": "shield", "steal": "hand", "mark": "target"}.get(kind, "")
		if line.begins_with("Keeps"):
			mark = "lock"
		elif line.begins_with("To "):
			mark = "any"
		elif line == "Merges":
			mark = "merge"
		_plate(Vector2(0, SZ.y * 0.5 - 11.0), line, col.lightened(0.12), 14, mark, SZ.x - 14.0)  # covers the name

## A swallow-tailed banner in its hero's colour, hung from a gold rod.
func _draw_pennant(p: Vector2) -> void:
	var cloth := PackedVector2Array([p, p + Vector2(18, 0), p + Vector2(18, 25), p + Vector2(9, 18), p + Vector2(0, 25)])
	var edge := cloth.duplicate()
	edge.append(p)
	_top.draw_polyline(edge, Color(0.05, 0.03, 0.03, 0.95), 4.0, true)
	_top.draw_colored_polygon(cloth, flag)
	_top.draw_colored_polygon(PackedVector2Array([p + Vector2(9, 0), p + Vector2(18, 0), p + Vector2(18, 25), p + Vector2(9, 18)]), flag.darkened(0.14))
	_top.draw_line(p + Vector2(3, 1), p + Vector2(3, 20), flag.lightened(0.45), 1.6, true)
	_top.draw_line(p + Vector2(-3, 0), p + Vector2(21, 0), Color(0.05, 0.03, 0.03, 0.95), 6.0, true)
	_top.draw_line(p + Vector2(-2, 0), p + Vector2(20, 0), FrontArt.GOLD, 3.2, true)
	_top.draw_line(p + Vector2(-1.5, -0.8), p + Vector2(19.5, -0.8), FrontArt.GOLD_BRIGHT, 1.0, true)

## A small forged label: dark field, rim in its colour, its symbol on the left.
func _plate(at: Vector2, s: String, col: Color, size: int, icon := "", least := 0.0) -> void:
	var f := FrontArt.title_font()
	var h := size * 1.5
	var side := size * 1.15 if icon != "" else 0.0
	# "5 > 8": an arrow stands between the numbers.
	var cut := s.split(" > ")
	var first := f.get_string_size(cut[0], HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var gap := size * 1.5 if cut.size() == 2 else 0.0
	var inner := first + side + gap
	if cut.size() == 2:
		inner += f.get_string_size(cut[1], HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var w := maxf(least, inner + 14.0)
	var r := Rect2(at - Vector2(w, h) * 0.5, Vector2(w, h))
	FrontArt.draw_round_rect(_top, Rect2(r.position + Vector2(-1.5, 0), r.size + Vector2(3, 3)), Color(0, 0, 0, 0.55), 8)
	FrontArt.draw_round_rect(_top, r, Color(col.darkened(0.86), 0.97), 6, col.darkened(0.12), 2.0)
	_top.draw_line(r.position + Vector2(6, 0.8), r.position + Vector2(w - 6, 0.8), Color(col.lightened(0.6), col.a * 0.85), 1.0, true)
	var x := at.x - inner * 0.5
	if icon != "":
		FrontArt.icon(_top, icon, Vector2(x + size * 0.42, at.y), size * 0.50, col.lightened(0.25))
		x += side
	var pale := col.lightened(0.62)
	FrontArt.text(_top, f, Vector2(x, at.y + size * 0.35), cut[0], HORIZONTAL_ALIGNMENT_LEFT, -1, size, pale, 3)
	if cut.size() == 2:
		_arrow(Vector2(x + first + gap * 0.5, at.y), size * 0.46, col.lightened(0.25))
		FrontArt.text(_top, f, Vector2(x + first + gap, at.y + size * 0.35), cut[1], HORIZONTAL_ALIGNMENT_LEFT, -1, size, pale, 3)

func _arrow(c: Vector2, r: float, col: Color) -> void:
	if FrontArt.ICONS.has("arrow"):
		FrontArt.icon(_top, "arrow", c, r, col)
		return
	var pts := PackedVector2Array([Vector2(-1, -0.3), Vector2(0.05, -0.3), Vector2(0.05, -0.85), Vector2(1, 0),
		Vector2(0.05, 0.85), Vector2(0.05, 0.3), Vector2(-1, 0.3)])
	for i in range(pts.size()):
		pts[i] = c + pts[i] * r
	_top.draw_colored_polygon(pts, col)
