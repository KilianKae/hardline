extends GamePreview
## Edgeline's start screen card picture (the `preview` of its Games.LIST
## entry), drawn from code: marbles shoving on a floating ring of stone tiles
## at dusk. Once a loop one marble dashes into another and knocks it off the
## rim; rim tiles glow ember red, shake and drop; then the ring and the lost
## marble come back, so the loop is seamless. GamePreview advances `_t`
## (faster when `hot`); this only draws.

## One loop, in `_t` units (about 7 s idle, 4 s when hot).
const PERIOD := 4.0
## Tiles across the ring's diameter.
const ACROSS := 12
const STONE_A := Color("#cf9c6c")
const STONE_B := Color("#8f5f3d")
const UNDERSIDE := Color("#2a1512")
const EMBER := Color("#ff4a1c")
const SKY_TOP := Color("#140c22")
const SKY_LOW := Color("#3a1626")
const MARBLES := [Color("#4aa8ff"), Color("#ff5a4a"), Color("#5ee06a"), Color("#ffc93a")]

# Event times within a loop (0..1).
const WIND := 0.34
const DASH := 0.40
const HIT := 0.45
const SLID := 0.58
const GONE := 0.70
const BACK := 0.86
const LANDED := 0.96

var _cached_size := Vector2.ZERO
var _c := Vector2.ZERO
var _r := 0.0
var _ts := 0.0
var _mr := 0.0
## Tile centres (relative to _c) and which are on the rim, by angle.
var _tiles: Array[Vector2] = []
var _rim: Array[int] = []
var _stars: Array[Vector3] = []

func _layout() -> void:
	_cached_size = size
	_r = minf(size.y * 0.45, size.x * 0.36)
	_c = size / 2.0 + Vector2(0, -2)
	_ts = _r * 2.0 / ACROSS
	_mr = _ts * 0.8
	_tiles.clear()
	_rim.clear()
	var half := ACROSS / 2.0
	for iy in range(ACROSS):
		for ix in range(ACROSS):
			var p := Vector2(ix - half + 0.5, iy - half + 0.5) * _ts
			if p.length() <= _r:
				_tiles.append(p)
	var rim_pairs: Array = []
	for i in range(_tiles.size()):
		if _tiles[i].length() > _r - _ts * 1.35:
			rim_pairs.append([_tiles[i].angle(), i])
	rim_pairs.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for pr: Array in rim_pairs:
		_rim.append(int(pr[1]))
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	_stars.clear()
	for i in range(16):
		_stars.append(Vector3(rng.randf() * size.x, rng.randf() * size.y, rng.randf() * TAU))

func _draw() -> void:
	if size != _cached_size:
		_layout()
	var s := size
	var glow := 1.6 if hot else 1.0
	var u := fmod(_t, PERIOD) / PERIOD
	var cycle := int(floor(_t / PERIOD))

	# Dusk sky, stars, the ring's warm glow.
	draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(s.x, 0), s, Vector2(0, s.y)]),
		PackedColorArray([SKY_TOP, SKY_TOP, SKY_LOW, SKY_LOW]))
	for st: Vector3 in _stars:
		var tw := 0.35 + 0.3 * sin(_t * 2.0 + st.z)
		draw_rect(Rect2(st.x, st.y, 1.5, 1.5), Color(1, 0.85, 0.75, tw * 0.6))
	# Soft glow under the ring: a fan of triangles, bright in the middle, clear at the edge.
	var gc := _c + Vector2(0, 3)
	var inner := Color(color, 0.3 * glow)
	var outer := Color(color, 0.0)
	for k in range(24):
		var p0 := gc + Vector2.from_angle(TAU * k / 24.0) * _r * 1.9
		var p1 := gc + Vector2.from_angle(TAU * (k + 1) / 24.0) * _r * 1.9
		draw_polygon(PackedVector2Array([gc, p0, p1]), PackedColorArray([inner, outer, outer]))

	var crumble := _crumble_plan(cycle)
	var balls := _marbles(u)

	# The knocked-off marble falls below the ring, so it is drawn under it.
	var lost: Dictionary = balls[1]
	if u >= SLID and u < GONE:
		_draw_marble(lost)

	# Ring: undersides (which also make the seams), then the stone tops.
	var tops: Array = []
	for i in range(_tiles.size()):
		var st := _tile_state(i, u, crumble)
		if st.a <= 0.0:
			continue
		tops.append([i, st])
		var p: Vector2 = _c + _tiles[i] + st.off
		var e: float = _ts * st.scale
		draw_rect(Rect2(p - Vector2(e, e) / 2.0, Vector2(e, e + 3.0)), Color(UNDERSIDE, st.a))
	for pr: Array in tops:
		var i: int = pr[0]
		var st: Dictionary = pr[1]
		var p: Vector2 = _c + _tiles[i] + st.off
		var e: float = _ts * st.scale - 1.0
		var idx := Vector2i(roundi(_tiles[i].x / _ts - 0.5), roundi(_tiles[i].y / _ts - 0.5))
		var base := STONE_A if (idx.x + idx.y) % 2 == 0 else STONE_B
		# A little light from the upper left.
		base = base.lightened(clampf(-(_tiles[i].x + _tiles[i].y) / (_r * 6.0), -0.1, 0.12))
		var col := base.lerp(EMBER.lightened(0.12 * glow), minf(st.heat * 1.2, 1.0))
		col.a = st.a
		draw_rect(Rect2(p - Vector2(e, e) / 2.0, Vector2(e, e)), col)
		if st.heat > 0.0:
			draw_rect(Rect2(p - Vector2(e, e) / 2.0 - Vector2(1.5, 1.5), Vector2(e + 3, e + 3)),
				Color(EMBER, 0.25 * st.heat * st.a * glow))
	# Sparks from dropping tiles.
	for cr: Array in crumble:
		var f: float = (u - float(cr[1]) - 0.16) / 0.18
		if f < 0.0 or f > 1.0:
			continue
		var tp: Vector2 = _c + _tiles[int(cr[0])]
		for k in range(3):
			var sp := tp + Vector2((k - 1) * 2.5 + sin(f * 9.0 + k) * 1.5, -f * (8.0 + k * 4.0))
			draw_rect(Rect2(sp, Vector2(1.5, 1.5)), Color(1, 0.65 + 0.1 * k, 0.3, (1.0 - f) * 0.9))

	# Dash streak behind the dasher.
	var dasher: Dictionary = balls[0]
	if u >= DASH and u < HIT + 0.03:
		var d: Vector2 = dasher.dir
		var f := clampf((u - DASH) / (HIT - DASH), 0.0, 1.0)
		var fade := 1.0 if u < HIT else 1.0 - (u - HIT) / 0.03
		for k in range(3):
			var side := Vector2(-d.y, d.x) * (k - 1) * _mr * 0.55
			var tail: Vector2 = dasher.pos - d * _mr * (2.0 + 3.5 * f)
			draw_line(dasher.pos + side - d * _mr, tail + side, Color(1, 0.85, 0.6, 0.55 * fade * glow), 1.5)
	for k in range(balls.size()):
		var b: Dictionary = balls[k]
		if k == 1 and u >= SLID and u < GONE:
			continue
		if b.a > 0.0:
			_draw_marble(b)
	# The hit: a quick ring of light at the contact point.
	if u >= HIT and u < HIT + 0.07:
		var f := (u - HIT) / 0.07
		var hp: Vector2 = dasher.hit
		draw_arc(hp, _mr * (0.6 + 1.6 * f), 0, TAU, 20, Color(1, 0.9, 0.7, (1.0 - f) * 0.9), 2.0)

	draw_rect(Rect2(0, s.y - 14, s.x, 14), Color(0, 0, 0, 0.18))
	draw_rect(Rect2(Vector2.ZERO, s), Color(0, 0, 0, 0.35), false, 2.0)

func _draw_marble(b: Dictionary) -> void:
	var r: float = _mr * b.scale
	var a: float = b.a
	var p: Vector2 = b.pos
	var col: Color = b.color
	draw_circle(p + Vector2(1.5, 2.5) * b.lift, r, Color(0, 0, 0, 0.4 * a))
	draw_circle(p, r, Color(col.darkened(0.35), a))
	draw_circle(p + Vector2(-0.12, -0.12) * r, r * 0.82, Color(col, a))
	draw_circle(p + Vector2(-0.35, -0.35) * r, r * 0.3, Color(1, 1, 1, 0.75 * a))
	if hot:
		draw_arc(p, r + 0.5, 0, TAU, 16, Color(1, 1, 1, 0.18 * a), 1.0)

## Which rim tiles crumble this loop: two short arcs on opposite sides,
## [tile index, warn time].
func _crumble_plan(cycle: int) -> Array:
	var out: Array = []
	if _rim.is_empty():
		return out
	var rng := RandomNumberGenerator.new()
	rng.seed = cycle * 7919 + 13
	var n := _rim.size()
	var start := rng.randi() % n
	for k in range(10):
		var arc := k % 2
		var step := k >> 1
		var idx := (start + arc * (n >> 1) + step) % n
		out.append([_rim[idx], 0.08 + k * 0.055])
	return out

## A tile's look at loop time u: offset, scale, alpha, heat (ember glow).
func _tile_state(i: int, u: float, plan: Array) -> Dictionary:
	var st := {"off": Vector2.ZERO, "scale": 1.0, "a": 1.0, "heat": 0.0}
	for cr: Array in plan:
		if int(cr[0]) != i:
			continue
		var warn: float = cr[1]
		var drop := warn + 0.16
		if u >= BACK:
			# Reset: the tile rises back into place.
			var f := clampf((u - BACK) / (LANDED - BACK), 0.0, 1.0)
			st.a = f
			st.scale = lerpf(0.6, 1.0, f)
		elif u >= drop:
			var f := clampf((u - drop) / 0.1, 0.0, 1.0)
			st.a = 1.0 - f
			st.scale = lerpf(1.0, 0.35, f)
			st.off = _tiles[i].normalized() * f * 3.0 + Vector2(0, f * 7.0)
			st.heat = 1.0 - f * 0.6
		elif u >= warn:
			var f := (u - warn) / 0.16
			st.heat = f * (0.8 + 0.2 * sin(_t * 30.0 + i))
			st.off = Vector2(sin(_t * 70.0 + i), cos(_t * 63.0 + i * 1.3)) * f * 1.3
	return st

## The four marbles at loop time u. 0 dashes into 1 and knocks it off;
## 2 and 3 jostle. Orbits make whole turns per loop, so u=0 matches u=1.
func _marbles(u: float) -> Array:
	var turn := TAU * u
	# The target is hit on the left, where the card has the most open sky.
	var b0 := PI - 0.3 + TAU * HIT
	var b_ang := b0 - turn
	var hit_b := _c + Vector2.from_angle(b0 - TAU * HIT) * _r * 0.6
	# The dasher is opposite the target at dash time, on a small orbit.
	var a_base := (b0 - TAU * HIT) + PI - TAU * 2.0 * DASH
	var a_orbit := func(t: float) -> Vector2:
		return _c + Vector2.from_angle(a_base + TAU * 2.0 * t) * _r * 0.22
	var dash_from: Vector2 = a_orbit.call(DASH)
	var dir := (hit_b - dash_from).normalized()
	var contact := hit_b - dir * _mr * 2.0

	var a_pos: Vector2 = a_orbit.call(u)
	if u >= WIND and u < DASH:
		var f := smoothstep(0.0, 1.0, (u - WIND) / (DASH - WIND))
		a_pos = a_orbit.call(u) - dir * 3.0 * f
	elif u >= DASH and u < HIT:
		var f := (u - DASH) / (HIT - DASH)
		a_pos = (dash_from - dir * 3.0).lerp(contact, f * f)
	elif u >= HIT and u < 0.62:
		var f := smoothstep(0.0, 1.0, (u - HIT) / (0.62 - HIT))
		a_pos = contact.lerp(a_orbit.call(u), f)

	var b_pos := _c + Vector2.from_angle(b_ang) * _r * 0.6
	var b_scale := 1.0
	var b_a := 1.0
	var b_lift := 1.0
	# How far the hit one slides before it leaves the ring.
	var h := hit_b - _c
	var hd := h.dot(dir)
	var out_r := _r + _mr * 0.3
	var slide := -hd + sqrt(maxf(hd * hd - (h.length_squared() - out_r * out_r), 0.0))
	if u >= HIT and u < SLID:
		var f := (u - HIT) / (SLID - HIT)
		b_pos = hit_b + dir * slide * (1.0 - (1.0 - f) * (1.0 - f))
	elif u >= SLID and u < GONE:
		var f := (u - SLID) / (GONE - SLID)
		b_pos = hit_b + dir * (slide + f * _mr * 1.5) + Vector2(0, f * f * 10.0)
		b_scale = lerpf(1.0, 0.3, f)
		b_a = 1.0 - f
		b_lift = 1.0 - f
	elif u >= GONE and u < BACK:
		b_a = 0.0
	elif u >= BACK and u < LANDED:
		# Dropped back in from above.
		var f := (u - BACK) / (LANDED - BACK)
		b_scale = lerpf(1.7, 1.0, f * f)
		b_a = f
		b_lift = lerpf(3.0, 1.0, f)

	var c_ang := 2.6 + turn
	var d_ang := 2.6 + 0.62 + turn + 0.32 * sin(turn * 3.0)
	var c_pos := _c + Vector2.from_angle(c_ang) * _r * (0.5 + 0.06 * sin(turn * 2.0))
	var d_pos := _c + Vector2.from_angle(d_ang) * _r * 0.52
	# Shoves: overlapping free marbles push each other apart.
	var event := u >= WIND and u < LANDED
	var loose: Array[Vector2] = [c_pos, d_pos]
	var pinned: Array[Vector2] = []
	if event:
		pinned = [a_pos, b_pos]
	else:
		loose = [a_pos, b_pos, c_pos, d_pos]
	for _it in range(2):
		for i in range(loose.size()):
			for j in range(i + 1, loose.size()):
				var dv := loose[j] - loose[i]
				var dist := dv.length()
				if dist < _mr * 2.0 and dist > 0.01:
					var push := dv / dist * (_mr * 2.0 - dist) * 0.5
					loose[i] -= push
					loose[j] += push
			for q: Vector2 in pinned:
				var dv := loose[i] - q
				var dist := dv.length()
				if dist < _mr * 2.0 and dist > 0.01:
					loose[i] += dv / dist * (_mr * 2.0 - dist)
	if not event:
		a_pos = loose[0]
		b_pos = loose[1]
		c_pos = loose[2]
		d_pos = loose[3]
	else:
		c_pos = loose[0]
		d_pos = loose[1]
	return [
		{"pos": a_pos, "color": MARBLES[0], "scale": 1.0, "a": 1.0, "lift": 1.0, "dir": dir, "hit": hit_b - dir * _mr},
		{"pos": b_pos, "color": MARBLES[1], "scale": b_scale, "a": b_a, "lift": b_lift},
		{"pos": c_pos, "color": MARBLES[2], "scale": 1.0, "a": 1.0, "lift": 1.0},
		{"pos": d_pos, "color": MARBLES[3], "scale": 1.0, "a": 1.0, "lift": 1.0},
	]
