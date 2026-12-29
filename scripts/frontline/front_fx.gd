class_name FrontFx
extends Node2D
## Frontline's effects: sprites that fly, bolts that carry a hit, light on the ground,
## shockwaves and floating numbers. Colours above 1 bloom. `FrontSpells` decides what each
## game event looks like; this only draws.

const MAX_BITS := 900
const FIRE := Color(3.4, 1.15, 0.22)
const ICE := Color(0.7, 1.7, 3.0)
const LIFE := Color(0.55, 2.3, 0.55)
const HOLY := Color(3.0, 2.0, 0.65)
const VOID := Color(1.7, 0.6, 2.9)
const BLOOD := Color(3.2, 0.35, 0.30)

class Bit:
	var tex: Texture2D
	var pos := Vector2.ZERO
	var vel := Vector2.ZERO
	var acc := Vector2.ZERO
	var drag := 0.0
	var rot := 0.0
	var spin := 0.0
	var aim := false       # turn along the flight
	var size0 := Vector2.ONE
	var size1 := Vector2.ONE
	var col0 := Color.WHITE
	var col1 := Color.TRANSPARENT
	var t := 0.0           # below zero: not yet
	var life := 0.5
	var fade_in := 0.0

class Bolt:
	var look := ""
	var from := Vector2.ZERO
	var ctl := Vector2.ZERO
	var to := Vector2.ZERO
	var t := 0.0
	var dur := 0.3
	var size := 1.0
	var col := Color.WHITE
	var trail := 0.0
	var done := Callable()
	func at(u: float) -> Vector2:
		return from.lerp(ctl, u).lerp(ctl.lerp(to, u), u)

class Layer extends Node2D:
	var bits := {}  # Texture2D -> Array of Bit, so each sprite sheet is one batch
	var count := 0
	func _draw() -> void:
		for tex: Texture2D in bits:
			var half := tex.get_size() * 0.5
			for b: Bit in bits[tex]:
				if b.t < 0.0:
					continue
				var u := b.t / b.life
				var c := b.col0.lerp(b.col1, u)
				if b.fade_in > 0.0:
					c.a *= minf(1.0, b.t / b.fade_in)
				draw_set_transform(b.pos, b.vel.angle() if b.aim and b.vel.length_squared() > 1.0 else b.rot, b.size0.lerp(b.size1, 1.0 - (1.0 - u) * (1.0 - u)) / tex.get_size())
				draw_texture(tex, -half, c)

var under := Layer.new()    # on the ground, below units
var under_add := Layer.new()
var mix := Layer.new()
var add := Layer.new()
var numbers := Node2D.new()
var bolts: Array[Bolt] = []
var lights: Array = []      # [pos, radius, colour, strength, t, life]
var shocks: Array = []      # [pos, strength, t, life]
var flash := Color(1, 1, 1, 0)
var split := 0.0
var shake := 0.0
var punch := 0.0
var _texts: Array = []      # {pos, rise, rect, text, col, size, t, dur, icon, seen}: rect is where it comes to rest
var hushed: Array[Rect2] = []  # units that show an outcome: no words over them
var _links: Array = []      # {from: Callable, to: Callable, col, t, dur, width}
var _later: Array = []

func _init() -> void:
	var glow := CanvasItemMaterial.new()
	glow.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	under_add.material = glow
	add.material = glow
	for l: Node2D in [mix, add, numbers]:
		add_child(l)
	numbers.draw.connect(_draw_numbers)
	add.draw.connect(_draw_links)

## Runs `cb` in `sec` seconds of table time.
func later(sec: float, cb: Callable) -> void:
	if sec <= 0.0:
		cb.call()
	else:
		_later.append([sec, cb])

func step(delta: float) -> void:
	for i in range(_later.size() - 1, -1, -1):
		_later[i][0] -= delta
		if _later[i][0] <= 0.0:
			var cb: Callable = _later[i][1]
			_later.remove_at(i)
			cb.call()
	for l: Layer in [under, under_add, mix, add]:
		l.count = 0
		for tex: Texture2D in l.bits:
			var list: Array = l.bits[tex]
			var keep := 0
			for b: Bit in list:
				b.t += delta
				if b.t >= b.life:
					continue
				if b.t > 0.0:
					b.vel = (b.vel + b.acc * delta) * maxf(0.0, 1.0 - b.drag * delta)
					b.pos += b.vel * delta
					b.rot += b.spin * delta
				list[keep] = b
				keep += 1
			list.resize(keep)
			l.count += keep
		l.queue_redraw()
	for i in range(bolts.size() - 1, -1, -1):
		var b := bolts[i]
		var was := clampf(b.t / b.dur, 0.0, 1.0)
		b.t += delta
		var u := clampf(b.t / b.dur, 0.0, 1.0)
		if b.t > 0.0:
			_trail(b, was, u, delta)
		if b.t >= b.dur:
			bolts.remove_at(i)
			if b.done.is_valid():
				b.done.call()
	_age(lights, 4, 5, delta)
	_age(shocks, 2, 3, delta)
	for list: Array in [_texts, _links]:
		for i in range(list.size() - 1, -1, -1):
			list[i].t = float(list[i].t) + delta
			if float(list[i].t) >= float(list[i].dur):
				list.remove_at(i)
	for t: Dictionary in _texts:
		var hush := false
		for r in hushed:
			hush = hush or r.intersects(t.rect)
		t.seen = move_toward(float(t.seen), 0.0 if hush else 1.0, delta * 8.0)
	flash.a = maxf(0.0, flash.a - delta * 1.6)
	split = maxf(0.0, split - delta * 3.2)
	shake = maxf(0.0, shake - delta * (12.0 + shake * 5.0))
	punch = lerpf(punch, 0.0, minf(1.0, delta * 7.0))
	numbers.queue_redraw()

func _age(list: Array, t: int, life: int, delta: float) -> void:
	for i in range(list.size() - 1, -1, -1):
		list[i][t] += delta
		if list[i][t] >= list[i][life]:
			list.remove_at(i)

func bit(l: Layer, tex: String, pos: Vector2, size: Vector2, col: Color, life: float, o := {}) -> Bit:
	var b := Bit.new()
	if l.count > MAX_BITS or DisplayServer.get_name() == "headless":
		return b
	b.tex = FrontArt.fx(tex)
	b.pos = pos
	b.size0 = size
	b.size1 = o.get("to", size)
	b.col0 = col
	b.col1 = o.get("fade", Color(col, 0.0))
	b.life = life
	b.vel = o.get("vel", Vector2.ZERO)
	b.acc = o.get("acc", Vector2.ZERO)
	b.drag = o.get("drag", 0.0)
	b.rot = o.get("rot", 0.0)
	b.spin = o.get("spin", 0.0)
	b.aim = o.get("aim", false)
	b.t = -float(o.get("wait", 0.0))
	b.fade_in = o.get("in", 0.0)
	if not l.bits.has(b.tex):
		l.bits[b.tex] = []
	(l.bits[b.tex] as Array).append(b)
	l.count += 1
	return b

func light(pos: Vector2, col: Color, radius := 230.0, strength := 1.0, life := 0.5) -> void:
	lights.append([pos, radius, col, strength, 0.0, life])

func shock(pos: Vector2, strength := 0.7, life := 0.5) -> void:
	shocks.append([pos, strength, 0.0, life])

func kick(amount: float) -> void:
	if Settings.screen_shake:
		shake = maxf(shake, amount)
		punch = maxf(punch, amount * 0.0016)

func glow(pos: Vector2, col: Color, size: float, life := 0.35) -> void:
	bit(add, "glow", pos, Vector2.ONE * size, col, life, {"to": Vector2.ONE * size * 0.35})

func ring(pos: Vector2, col: Color, size: float, life := 0.45, on_ground := false) -> void:
	bit(under_add if on_ground else add, "ring", pos, Vector2(size, size * (0.62 if on_ground else 1.0)) * 0.2, col, life, {"to": Vector2(size, size * (0.62 if on_ground else 1.0))})

func sparks(pos: Vector2, col: Color, n: int, speed := 330.0, dir := Vector2.ZERO, spread := TAU) -> void:
	for i in range(n):
		var v := Vector2.from_angle((dir.angle() if dir != Vector2.ZERO else 0.0) + randf_range(-0.5, 0.5) * spread) * speed * randf_range(0.35, 1.0)
		bit(add, "streak", pos, Vector2(randf_range(20, 44), 5.0), col, randf_range(0.22, 0.55), {"vel": v, "drag": 3.4, "acc": Vector2(0, 260), "aim": true, "to": Vector2(5, 2.5)})

func motes(pos: Vector2, col: Color, n: int, reach := 40.0, rise := 46.0) -> void:
	for i in range(n):
		var s := randf_range(5, 13)
		bit(add, "glow", pos + Vector2(randf_range(-reach, reach), randf_range(-reach, reach) * 0.8), Vector2.ONE * s, col, randf_range(0.5, 1.05),
			{"vel": Vector2(randf_range(-10, 10), -rise * randf_range(0.5, 1.4)), "wait": randf() * 0.22, "in": 0.1, "to": Vector2.ONE * s * 0.3})

func smoke(pos: Vector2, col: Color, n: int, size := 70.0, spread := 60.0) -> void:
	for i in range(n):
		var v := Vector2.from_angle(randf() * TAU) * spread * randf_range(0.3, 1.0)
		var s := size * randf_range(0.6, 1.1)
		bit(mix, "smoke", pos + v * 0.12, Vector2.ONE * s * 0.55, col, randf_range(0.6, 1.15), {"vel": v + Vector2(0, -22), "drag": 1.9, "rot": randf() * TAU, "spin": randf_range(-0.9, 0.9), "to": Vector2.ONE * s * 1.5, "in": 0.05})

func scraps(tex: String, pos: Vector2, col: Color, n: int, speed := 190.0, size := 15.0, on_add := false) -> void:
	for i in range(n):
		var v := Vector2.from_angle(randf() * TAU) * speed * randf_range(0.35, 1.0)
		var asp := Vector2(1.0, 1.9) if tex in ["shard", "feather"] else Vector2.ONE
		bit(add if on_add else mix, tex, pos, asp * size * randf_range(0.55, 1.15), col, randf_range(0.55, 1.05),
			{"vel": v + Vector2(0, -70), "drag": 1.5, "acc": Vector2(0, 300 if tex == "shard" else 90), "rot": randf() * TAU, "spin": randf_range(-7, 7)})

func scar(pos: Vector2, tex: String, col: Color, size: float, life := 5.0) -> void:
	bit(under, tex, pos, Vector2(size, size * 0.72), col, life, {"rot": randf_range(-0.4, 0.4) if tex == "scorch" else 0.0, "in": 0.03})

## Sends something from one place to another; `done` runs as it arrives.
func bolt(look: String, from: Vector2, to: Vector2, dur: float, size := 1.0, arc := -46.0, done := Callable(), wait := 0.0) -> void:
	var b := Bolt.new()
	b.look = look
	b.from = from
	b.to = to
	b.ctl = (from + to) * 0.5 + Vector2(0, arc)
	b.dur = maxf(0.05, dur)
	b.size = size
	b.t = -wait
	b.done = done
	b.col = {"fire": FIRE, "ice": ICE, "life": LIFE, "holy": HOLY, "void": VOID, "feather": ICE, "good": Color(1.0, 2.2, 0.7), "bad": BLOOD}.get(look, HOLY)
	bolts.append(b)

func _trail(b: Bolt, was: float, u: float, delta: float) -> void:
	var p := b.at(u)
	var d := (b.at(minf(1.0, u + 0.02)) - b.at(maxf(0.0, u - 0.02))).normalized()
	var s := b.size
	b.trail += delta
	bit(add, "glow", p, Vector2.ONE * 52.0 * s, Color(b.col, 0.85), 0.07)
	bit(add, "glow", p, Vector2.ONE * 19.0 * s, Color(3.4, 3.2, 2.8), 0.06)
	bit(add, "streak", p - d * 26.0 * s, Vector2(112, 26) * s, Color(b.col, 0.8), 0.10, {"rot": d.angle()})
	if lights.size() < 7 and s > 0.5:
		light(p, b.col, 150.0 * s, 0.5, 0.05)
	var steps := clampi(int(b.from.distance_to(b.to) * (u - was) / 11.0), 1, 7)
	for i in range(steps):
		var q := b.at(lerpf(was, u, float(i) / steps)) + Vector2(randf_range(-6, 6), randf_range(-6, 6)) * s
		match b.look:
			"fire":
				bit(add, "flame", q, Vector2(24, 36) * s * randf_range(0.7, 1.2), Color(b.col * 0.6, 0.9), randf_range(0.16, 0.34), {"rot": d.angle() - PI * 0.5 + randf_range(-0.5, 0.5), "vel": -d * 40.0, "to": Vector2(6, 9) * s})
				if i == 0:
					bit(mix, "smoke", q, Vector2.ONE * 18.0 * s, Color(0.12, 0.08, 0.07, 0.5), 0.55, {"to": Vector2.ONE * 46.0 * s, "rot": randf() * TAU, "vel": Vector2(0, -18)})
			"ice":
				bit(mix, "snow", q, Vector2.ONE * randf_range(7, 13) * s, Color(0.85, 0.97, 1.0, 0.95), randf_range(0.25, 0.55), {"vel": Vector2(randf_range(-26, 26), randf_range(4, 44)), "spin": randf_range(-4, 4)})
			"feather":
				if randf() < 0.35:
					bit(mix, "feather", q, Vector2(9, 18) * s, Color(0.16, 0.2, 0.32), randf_range(0.5, 1.0), {"vel": Vector2(randf_range(-40, 40), randf_range(8, 50)), "rot": randf() * TAU, "spin": randf_range(-3, 3)})
			"life":
				if randf() < 0.6:
					bit(mix, "leaf", q, Vector2.ONE * randf_range(8, 14) * s, Color(0.45, 0.85, 0.32), randf_range(0.35, 0.7), {"vel": Vector2(randf_range(-34, 34), randf_range(-14, 40)), "rot": randf() * TAU, "spin": randf_range(-5, 5)})
			_:
				bit(add, "glow", q, Vector2.ONE * randf_range(5, 12) * s, Color(b.col * 0.6, 1.0), randf_range(0.2, 0.42), {"vel": Vector2(randf_range(-16, 16), randf_range(-16, 16)), "to": Vector2.ONE * 2.0})
	if b.look == "ice":
		bit(mix, "shard", p, Vector2(20, 52) * s, Color(0.75, 0.94, 1.0), 0.05, {"rot": d.angle() + PI * 0.5})
	elif b.look == "holy" and s > 0.8:
		bit(add, "glint", p, Vector2.ONE * 74.0 * s, Color(b.col, 0.8), 0.06)

## A crackling link between two moving points.
func link(from: Callable, to: Callable, col: Color, dur: float, width := 26.0) -> void:
	_links.append({"from": from, "to": to, "col": col, "t": 0.0, "dur": dur, "width": width})

func _draw_links() -> void:
	add.draw_set_transform(Vector2.ZERO)
	for l: Dictionary in _links:
		var a: Vector2 = l.from.call()
		var b: Vector2 = l.to.call()
		var fade := sin(PI * clampf(float(l.t) / float(l.dur), 0.0, 1.0) * 0.96 + 0.06)
		var n := (b - a).orthogonal().normalized()
		for strand in range(3):
			var pts := PackedVector2Array()
			for i in range(15):
				var u := i / 14.0
				var w := sin(u * PI) * (sin(u * 9.0 + float(l.t) * 17.0 + strand * 2.1) * 11.0 + randf_range(-3, 3))
				pts.append(a.lerp(b, u) + n * w)
			add.draw_polyline(pts, Color(l.col, 0.20 * fade), float(l.width) * 0.6, true)
			add.draw_polyline(pts, Color(l.col, 0.85 * fade), 2.6, true)

## A number or word that jumps out of a unit. `icon` is a FrontArt.icon name. It comes to rest
## `rise` above `pos`, but always below the top bar and clear of the words already there.
func say(pos: Vector2, text: String, col: Color, size := 30, icon := "", dur := 1.15, rise := 34.0) -> void:
	var w := FrontArt.title_font().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	if icon != "":
		w += _badge_r(size) * 2.0 + 6.0
	var h := size * 0.92
	var top := FrontView.TOP + 4.0
	var want := Rect2(pos.x - w * 0.5, maxf(top, pos.y - rise - size * 0.74), w, h)
	var r := want
	var way := -1.0
	for _i in range(8):
		var other := Rect2()
		for t: Dictionary in _texts:
			if float(t.dur) - float(t.t) > 0.25 and (t.rect as Rect2).intersects(r):
				other = t.rect
				break
		if other.size.x <= 0.0:
			break
		if way < 0.0:
			r.position.y = other.position.y - h - 2.0
			if r.position.y < top:
				way = 1.0
				r.position.y = want.position.y
		else:
			r.position.y = other.end.y + 2.0
	if r != want:
		rise = minf(rise, 10.0)  # no jumping through its neighbour
	_texts.append({"pos": Vector2(pos.x, r.position.y + size * 0.74 + rise), "rise": rise, "rect": r, "text": text, "col": col, "size": size, "t": 0.0, "dur": dur, "icon": icon, "seen": 1.0})

## A word that stays in its place, beside a score. A new one takes the place of the last.
func note(pos: Vector2, text: String, col: Color, icon: String) -> void:
	for i in range(_texts.size() - 1, -1, -1):
		if float(_texts[i].rise) == 0.0 and (_texts[i].pos as Vector2).distance_to(pos) < 40.0:
			_texts.remove_at(i)
	say(pos, text, col, 18, icon, 1.7, 0.0)

func _badge_r(size: int) -> float:
	return maxf(11.0, size * 0.52)

func _draw_numbers() -> void:
	var f := FrontArt.title_font()
	for t: Dictionary in _texts:
		var u := float(t.t) / float(t.dur)
		var pop := 1.0 + 0.95 * pow(maxf(0.0, 1.0 - u * 6.5), 2.0) - 0.10 * sin(clampf(u * 7.0, 0.0, 1.0) * PI)
		var fade := clampf((1.0 - u) * 3.6, 0.0, 1.0) * float(t.seen)
		if fade <= 0.0:
			continue
		var at: Vector2 = t.pos + Vector2(0, -float(t.rise) * (1.0 - pow(1.0 - u, 2.4)))
		numbers.draw_set_transform(at, 0.0, Vector2.ONE * pop)
		var size := int(t.size)
		var w := f.get_string_size(str(t.text), HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		var col := Color(t.col as Color, fade)
		var x := -w * 0.5
		if str(t.icon) != "":
			# The symbol sits on a small medallion, and both together are centred.
			var r := _badge_r(size)
			x += r + 3.0
			var c := Vector2(x - r - 6.0, -size * 0.34)
			numbers.draw_circle(c + Vector2(0, 2), r + 2.0, Color(0, 0, 0, 0.5 * fade), true, -1.0, true)
			FrontArt.badge(numbers, t.icon, c, r, col, Color(col.lightened(0.35), fade), Color(col.darkened(0.85), 0.94 * fade))
		FrontArt.text(numbers, f, Vector2(x, 0), str(t.text), HORIZONTAL_ALIGNMENT_LEFT, -1, size, col, 9)
	numbers.draw_set_transform(Vector2.ZERO)
