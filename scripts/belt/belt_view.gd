class_name BeltView
extends Node2D
## Draws a BeltSim: the ground (baked once into a texture), belts (a shader
## moves them), what rides on them, machines, bots, drones, scrap and shots.
## Only reads the sim; bots and drones glide between their last two ticks.
## World units are pixels, TILE to a tile.

const D = preload("res://scripts/belt/belt_data.gd")
const K = D.K
const TILE := 64.0
const PX := TILE / D.U
const W := BeltMap.W
const H := BeltMap.H
const SIZE := Vector2(W * TILE, H * TILE)
## Ground pixels per tile in the baked texture.
const BAKE := 40.0

static var _tex := {}
static func tex(id: String) -> Texture2D:
	if not _tex.has(id):
		_tex[id] = load("res://assets/belt/%s.svg" % id)
	return _tex[id]

static func team_tex(team: int, id: String) -> Texture2D:
	return tex(("b_" if team == 0 else "r_") + id)

const KIND_TEX := ["core", "", "", "", "miner", "smelter", "press", "factory", "turret", "tesla", "wall", "magnet"]
const BOT_TEX := ["runner", "gunner", "crusher"]

static func kind_tex(team: int, kind: int) -> Texture2D:
	match kind:
		K.SPLITTER: return tex("splitter")
		K.JUNCTION: return tex("junction")
		K.BELT: return null
	return team_tex(team, KIND_TEX[kind])

## A layer that asks the view to draw it.
class Layer extends Node2D:
	var cb: Callable
	func _draw() -> void:
		cb.call(self)

var sim: BeltSim
var alpha := 1.0
var my_pid := 0
## Your drone as you fly it (world pixels), INF: where the sim has it.
var my_pos := Vector2(INF, INF)
var names := {}
## What the player is about to do: {kind, x, y, ok, note} / {path, ok}, reach.
var ghost := {}
var hover: BeltSim.Building = null
var selected := 0
var show_reach := false
var view_rect := Rect2(Vector2.ZERO, SIZE)
var _t := 0.0
var _rev := -1
var _ground: Sprite2D
var _bake: SubViewport
var _belts: Layer
var _items: Layer
var _machines: Layer
var _live: Layer
var _over: Layer
var _white: ImageTexture
var _shots: Array = []   # [kind, from, to, born, team, extra]
var _bits: Array = []    # [pos, vel, born, life, color, size]
var _rings: Array = []   # [pos, born, life, color, radius]
var _pops: Array = []    # [pos, text, born, color]
var _drops: Array = []   # [from, to, born] scrap flying to whoever took it
var _aim := {}           # tower id -> angle
var _face := {}          # bot id -> angle
var _hit := {}           # core hits: team -> time
var _font: Font

func _ready() -> void:
	_font = UiTheme.bold_font()
	var img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	_white = ImageTexture.create_from_image(img)
	_ground = Sprite2D.new()
	_ground.centered = false
	_ground.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(_ground)
	_belts = _layer(_draw_belts)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://assets/shaders/belt_belt.gdshader")
	mat.set_shader_parameter("speed", float(D.BELT_SPEED * D.TPS) / D.U)
	_belts.material = mat
	_items = _layer(_draw_items)
	_machines = _layer(_draw_machines)
	_live = _layer(_draw_live)
	_over = _layer(_draw_over)
	for l: Layer in [_belts, _items, _machines, _live, _over]:
		l.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

func _layer(cb: Callable) -> Layer:
	var l := Layer.new()
	l.cb = cb
	add_child(l)
	return l

func set_sim(s: BeltSim) -> void:
	var new_map := sim == null or sim.map.seed != s.map.seed
	sim = s
	_rev = -1
	_shots.clear()
	_face.clear()
	_aim.clear()
	if new_map and is_inside_tree():
		_bake_ground()

static func world(x: int, y: int) -> Vector2:
	return Vector2(x, y) * PX

func bot_pos(b: BeltSim.Bot) -> Vector2:
	return Vector2(b.px, b.py).lerp(Vector2(b.x, b.y), alpha) * PX

func drone_pos(d: BeltSim.Drone) -> Vector2:
	if d.pid == my_pid and my_pos.x != INF and d.down == 0:
		return my_pos
	return Vector2(d.px, d.py).lerp(Vector2(d.x, d.y), alpha) * PX

# --- Ground ------------------------------------------------------------------------------------------

func _bake_ground() -> void:
	if DisplayServer.get_name() == "headless":
		return
	if _bake != null:
		_bake.queue_free()
	_bake = SubViewport.new()
	_bake.size = Vector2i(int(W * BAKE), int(H * BAKE))
	_bake.render_target_update_mode = SubViewport.UPDATE_ONCE
	_bake.disable_3d = true
	var l := Layer.new()
	l.cb = _draw_ground.bind(sim.map)
	l.scale = Vector2.ONE * BAKE / TILE
	_bake.add_child(l)
	add_child(_bake)
	_ground.texture = _bake.get_texture()
	_ground.scale = Vector2.ONE * TILE / BAKE

static func _noise(i: int, k: int) -> float:
	return float(hash(i * 733 + k * 7919) & 0xffff) / 65535.0

static func _draw_ground(c: Layer, map: BeltMap) -> void:
	c.draw_rect(Rect2(Vector2.ZERO, SIZE), Color("#4a4137"))
	# Patches of lighter and darker dirt, then scratches and pebbles.
	for i in range(420):
		var p := Vector2(_noise(i, 1) * SIZE.x, _noise(i, 2) * SIZE.y)
		c.draw_circle(p, 50.0 + _noise(i, 3) * 130.0, Color("#564c3f", 0.16) if i % 2 == 0 else Color("#3d362e", 0.18))
	for i in range(1500):
		var p := Vector2(_noise(i, 4) * SIZE.x, _noise(i, 5) * SIZE.y)
		c.draw_circle(p, 1.5 + _noise(i, 6) * 3.0, Color("#6b5f50", 0.55) if i % 3 > 0 else Color("#2f2923", 0.6))
	for x in range(W + 1):
		c.draw_line(Vector2(x * TILE, 0), Vector2(x * TILE, SIZE.y), Color(0, 0, 0, 0.09), 2.0)
	for y in range(H + 1):
		c.draw_line(Vector2(0, y * TILE), Vector2(SIZE.x, y * TILE), Color(0, 0, 0, 0.09), 2.0)
	# Each side's ground takes a breath of its colour; the shared strip between.
	c.draw_rect(Rect2(0, 0, (W / 2 - BeltMap.OVERLAP) * TILE, SIZE.y), Color(D.TEAM_COLORS[0], 0.05))
	c.draw_rect(Rect2((W / 2 + BeltMap.OVERLAP) * TILE, 0, (W / 2 - BeltMap.OVERLAP) * TILE, SIZE.y), Color(D.TEAM_COLORS[1], 0.05))
	for t in range(2):
		var x := (W / 2 + BeltMap.OVERLAP * (1 if t == 0 else -1)) * TILE
		var y := 0.0
		while y < SIZE.y:
			c.draw_rect(Rect2(x - 2, y, 4, 26), Color(D.TEAM_COLORS[t], 0.3))
			y += 52.0
	for y in range(H):
		for x in range(W):
			var o := Vector2(x, y) * TILE
			var i := y * W + x
			match map.at(x, y):
				BeltMap.T.IRON, BeltMap.T.COPPER:
					var iron := map.at(x, y) == BeltMap.T.IRON
					c.draw_circle(o + Vector2(32, 32), 44, Color("#2c3540", 0.5) if iron else Color("#4a2a17", 0.5))
					for k in range(5):
						var p := o + Vector2(10 + _noise(i, k) * 44, 10 + _noise(i, k + 9) * 44)
						var r := 6.0 + _noise(i, k + 20) * 7.0
						var col := Color("#6f8aa5") if iron else Color("#c06f36")
						c.draw_circle(p + Vector2(1.5, 2.5), r + 1.5, Color(0, 0, 0, 0.4))
						c.draw_circle(p, r, col.darkened(_noise(i, k + 30) * 0.3))
						c.draw_circle(p - Vector2(r, r) * 0.3, r * 0.4, col.lightened(0.45))
	for pass_ in range(3):
		for y in range(-1, H + 1):
			for x in range(-1, W + 1):
				if map.at(x, y) != BeltMap.T.ROCK:
					continue
				var o := Vector2(x, y) * TILE
				var i := (y + 1) * (W + 2) + x + 1
				var j := Vector2(_noise(i, 50) - 0.5, _noise(i, 51) - 0.5) * 14.0
				match pass_:
					0: c.draw_circle(o + Vector2(36, 42) + j, 44, Color(0, 0, 0, 0.42))
					1:
						c.draw_circle(o + Vector2(32, 32) + j, 40, Color("#2a2724"))
						c.draw_rect(Rect2(o, Vector2(TILE, TILE)), Color("#2a2724"))
					2:
						var deep := map.at(x - 1, y) == BeltMap.T.ROCK and map.at(x + 1, y) == BeltMap.T.ROCK and map.at(x, y - 1) == BeltMap.T.ROCK and map.at(x, y + 1) == BeltMap.T.ROCK
						var col := Color("#5f5850") if not deep else Color("#6d655b")
						c.draw_circle(o + Vector2(30, 28) + j, 31, col.darkened(_noise(i, 53) * 0.16))
						c.draw_circle(o + Vector2(24, 20) + j, 14 + _noise(i, 54) * 6, col.lightened(0.13))
						c.draw_circle(o + Vector2(46, 44) - j, 9 + _noise(i, 55) * 6, col.darkened(0.12))

# --- Every frame ----------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	_t += delta
	if sim == null:
		return
	if _rev != sim.rev:
		_rev = sim.rev
		_belts.queue_redraw()
		_machines.queue_redraw()
	_items.queue_redraw()
	_live.queue_redraw()
	_over.queue_redraw()

func _seen(p: Vector2, r := 100.0) -> bool:
	return view_rect.grow(r).has_point(p)

## Where a belt is fed from: 0 from behind, 1 a curve from its right-hand
## side (moving up into a belt going right), -1 the other curve.
static func bend(s: BeltSim, b: BeltSim.Building) -> int:
	var fed := [false, false, false]
	var ds := [b.dir, (b.dir + 3) & 3, (b.dir + 1) & 3]
	for k in range(3):
		var d: int = ds[k]
		var p := s.at(b.x - int(D.DX[d]), b.y - int(D.DY[d]))
		if p == null or p.team != b.team:
			continue
		if p.kind == K.BELT:
			fed[k] = p.dir == d
		elif p.kind == K.JUNCTION or p.kind == K.SPLITTER:
			fed[k] = true
		else:
			fed[k] = k == 0 and p.kind != K.MINER
	if fed[0] or fed[1] == fed[2]:
		return 0
	return 1 if fed[1] else -1

func _draw_belts(c: Layer) -> void:
	if sim == null:
		return
	for b in sim.list:
		if b.kind != K.BELT:
			continue
		var turn := bend(sim, b)
		c.draw_set_transform(Vector2(b.x + 0.5, b.y + 0.5) * TILE, b.dir * PI / 2.0)
		c.draw_texture_rect(_white, Rect2(-TILE / 2, -TILE / 2, TILE, TILE), false, Color(1.0 if turn != 0 else 0.0, float(b.team), 1.0 if turn < 0 else 0.0))
	c.draw_set_transform(Vector2.ZERO)

## Half-way points: a belt item enters at its entry edge, passes the middle.
static func on_belt(cell: Vector2, enter: int, exit: int, f: float) -> Vector2:
	var mid := cell + Vector2(TILE, TILE) * 0.5
	if enter == exit:
		return mid + Vector2(D.DX[exit], D.DY[exit]) * (f - 0.5) * TILE
	var a := mid - Vector2(D.DX[enter], D.DY[enter]) * TILE * 0.5
	var z := mid + Vector2(D.DX[exit], D.DY[exit]) * TILE * 0.5
	# A quarter circle, near enough.
	return a.lerp(mid, f).lerp(mid.lerp(z, f), f)

func _draw_items(c: Layer) -> void:
	if sim == null:
		return
	var box := view_rect.grow(TILE)
	var half := Vector2(13, 13)
	var ts: Array = [tex("item_0"), tex("item_1"), tex("item_2"), tex("item_3"), tex("item_4")]
	var creep := alpha * D.BELT_SPEED / float(D.U)
	for b in sim.list:
		if b.kind > K.JUNCTION or b.kind == K.CORE:
			continue
		var cell := Vector2(b.x, b.y) * TILE
		if not box.has_point(cell):
			continue
		if b.kind == K.BELT:
			var n := b.pos.size()
			for i in range(n):
				var f := b.pos[i] / float(D.U)
				# Moving ones glide on towards where the next tick puts them.
				var top := (1.0 if i == 0 else b.pos[i - 1] / float(D.U) - 0.25)
				f = minf(f + creep, maxf(f, top)) if i > 0 or f < 1.0 else f
				var item := b.it[i]
				var p := on_belt(cell, item >> 4, b.dir, f)
				c.draw_texture_rect(ts[item & 15], Rect2(p - half, half * 2), false)
		elif b.kind == K.JUNCTION:
			for d in range(4):
				if b.it[d] >= 0:
					c.draw_texture_rect(ts[b.it[d]], Rect2(on_belt(cell, d, d, b.pos[d] / 256.0) - half, half * 2), false)

func _draw_machines(c: Layer) -> void:
	if sim == null:
		return
	for b in sim.list:
		if b.kind == K.BELT:
			continue
		var s := float(D.SIZE[b.kind]) * TILE
		var r := Rect2(Vector2(b.x, b.y) * TILE, Vector2(s, s))
		if b.kind != K.JUNCTION and b.kind != K.SPLITTER:
			c.draw_style_box(_shadow(), r.grow(-3))
		c.draw_texture_rect(kind_tex(b.team, b.kind), r, false)

static var _shadow_box: StyleBoxFlat
static func _shadow() -> StyleBoxFlat:
	if _shadow_box == null:
		_shadow_box = StyleBoxFlat.new()
		_shadow_box.bg_color = Color(0, 0, 0, 0.35)
		_shadow_box.set_corner_radius_all(12)
		_shadow_box.shadow_color = Color(0, 0, 0, 0.35)
		_shadow_box.shadow_size = 7
		_shadow_box.shadow_offset = Vector2(5, 7)
	return _shadow_box

func _spin(c: Layer, t: Texture2D, at: Vector2, ang: float, size := Vector2.ZERO, col := Color.WHITE) -> void:
	var s := size if size != Vector2.ZERO else t.get_size()
	c.draw_set_transform(at, ang)
	c.draw_texture_rect(t, Rect2(-s * 0.5, s), false, col)
	c.draw_set_transform(Vector2.ZERO)

func _bar(c: Layer, at: Vector2, w: float, f: float, col: Color) -> void:
	c.draw_rect(Rect2(at.x - w * 0.5 - 2, at.y - 2, w + 4, 9), Color(0, 0, 0, 0.75))
	c.draw_rect(Rect2(at.x - w * 0.5, at.y, w * clampf(f, 0.0, 1.0), 5), col)

func _draw_live(c: Layer) -> void:
	if sim == null:
		return
	var dt := get_process_delta_time()
	# What moves in the machines, and what they lack.
	for b in sim.list:
		if b.kind == K.BELT or b.kind == K.JUNCTION or b.kind == K.WALL:
			continue
		var mid := world(b.cx(), b.cy())
		if not _seen(mid, 200.0):
			continue
		match b.kind:
			K.SPLITTER:
				if b.it[0] >= 0:
					c.draw_texture_rect(tex("item_%d" % (b.it[0] & 15)), Rect2(mid - Vector2(11, 11), Vector2(22, 22)), false)
			K.MINER:
				var busy := b.out[b.recipe] < D.OUT_CAP
				_spin(c, tex("drill"), mid, _t * (3.2 if busy else 0.0) + b.id, Vector2(72, 72))
				_chip(c, mid + Vector2(40, 40), b.recipe)
			K.SMELTER:
				if b.inv[0] + b.inv[1] > 0:
					c.draw_circle(mid + Vector2(0, 5), 26, Color(1.0, 0.65, 0.2, 0.16 + 0.1 * sin(_t * 9.0 + b.id)))
					if Engine.get_process_frames() % 14 == b.id % 14:
						_bits.append([mid + Vector2(-22 if b.id % 2 == 0 else 22, -38), Vector2(randf_range(4, 14), randf_range(-26, -14)), _t, 1.6, Color(0.75, 0.75, 0.75, 0.3), 9.0])
				elif not _recent_out(b):
					_want(c, b, mid, "ORE")
			K.PRESS:
				var k := absf(sin(b.prog * PI / D.PRESS_TICKS))
				c.draw_rect(Rect2(mid + Vector2(-30, -32 + k * 12), Vector2(60, 5)), Color("#cfd8e4"))
				if b.inv[D.Item.IRON] == 0 and not _recent_out(b):
					_want(c, b, mid, "IRON")
			K.FACTORY:
				_draw_factory(c, b, mid)
			K.TURRET:
				var want := _aim_at(b, mid)
				_aim[b.id] = lerp_angle(float(_aim.get(b.id, 0.0 if b.team == 0 else PI)), want, minf(1.0, dt * 14.0))
				_spin(c, team_tex(b.team, "gun"), mid + Vector2.from_angle(_aim[b.id]) * 6.0, _aim[b.id])
				_ammo(c, mid + Vector2(0, 27), b.n / float(D.TURRET_SHOTS))
				if b.n == 0:
					_want(c, b, mid, "AMMO")
			K.TESLA:
				if b.n > 0:
					c.draw_circle(mid, 13 + 3 * sin(_t * 6.0 + b.id), Color(0.7, 0.93, 1.0, 0.35))
				else:
					_want(c, b, mid, "COPPER")
				_ammo(c, mid + Vector2(0, 54), b.n / float(D.TESLA_CAP))
			K.MAGNET:
				var k := fmod(_t * 0.7 + b.id * 0.13, 1.0)
				c.draw_arc(mid, 30 + 40 * (1.0 - k), 0, TAU, 28, Color(D.TEAM_COLORS[b.team], 0.35 * k), 2.5, true)
			K.CORE:
				var hit := _t - float(_hit.get(b.team, -9.0))
				_spin(c, _white, mid, _t * 0.5, Vector2(18, 18), Color(1, 1, 1, 0.35))
				if hit < 0.25:
					c.draw_circle(mid, 96, Color(1, 0.3, 0.2, 0.3 * (1.0 - hit * 4.0)))
		if b.hp < int(D.HP[b.kind]) and b.kind != K.CORE:
			_bar(c, mid + Vector2(0, -float(D.SIZE[b.kind]) * 32.0 - 10), 24.0 + 20.0 * D.SIZE[b.kind], b.hp / float(D.HP[b.kind]), UiTheme.HP_GOOD if b.hp * 2 > int(D.HP[b.kind]) else UiTheme.HP_LOW)
	# Scrap.
	for s in sim.scraps:
		var p := world(s.x, s.y)
		if not _seen(p):
			continue
		var k := 1.0 + clampf(s.amount / 90.0, 0.0, 0.8)
		c.draw_circle(p + Vector2(3, 5), 17 * k, Color(0, 0, 0, 0.3))
		c.draw_arc(p, 24 * k + 2.0 * sin(_t * 5.0 + s.id), 0, TAU, 24, Color(1.0, 0.85, 0.25, 0.55), 2.5, true)
		if s.ttl > 200 or fmod(_t, 0.4) < 0.2:
			_spin(c, tex("scrap"), p, s.id * 1.7, Vector2(40, 40) * k)
	_draw_bots(c, dt)
	_draw_drones(c)
	_draw_fx(c)

## A smelter or press that is merely between two items is not starving.
var _busy_at := {}
func _recent_out(b: BeltSim.Building) -> bool:
	if b.inv[0] + b.inv[1] + b.inv[2] > 0 or b.out[2] + b.out[3] + b.out[4] > 0:
		_busy_at[b.id] = _t
	return _t - float(_busy_at.get(b.id, -9.0)) < 3.0

func _want(c: Layer, b: BeltSim.Building, mid: Vector2, what: String) -> void:
	if b.team != _my_team() or fmod(_t + b.id * 0.37, 1.6) > 1.1:
		return
	var w := _font.get_string_size(what, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x + 34.0
	var r := Rect2(mid + Vector2(-w * 0.5, -float(D.SIZE[b.kind]) * 32.0 - 34), Vector2(w, 25))
	c.draw_style_box(UiTheme.box(Color(0.12, 0.05, 0.03, 0.92), Color("#ff8a3c"), 6, 2, 0), r)
	c.draw_string(_font, r.position + Vector2(8, 18.5), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color("#ffd23f"))
	c.draw_string(_font, r.position + Vector2(22, 18.5), what, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color.WHITE)

func _my_team() -> int:
	var d := sim.drone(my_pid)
	return d.team if d != null else 0

func _chip(c: Layer, at: Vector2, item: int) -> void:
	c.draw_circle(at, 13, Color(0, 0, 0, 0.7))
	c.draw_texture_rect(tex("item_%d" % item), Rect2(at - Vector2(9, 9), Vector2(18, 18)), false)

func _ammo(c: Layer, at: Vector2, f: float) -> void:
	c.draw_rect(Rect2(at - Vector2(18, 3), Vector2(36, 6)), Color(0, 0, 0, 0.7))
	c.draw_rect(Rect2(at - Vector2(17, 2), Vector2(34 * f, 4)), Color("#ffe14d") if f > 0.25 else Color("#ff6a3c"))

func _draw_factory(c: Layer, b: BeltSim.Building, mid: Vector2) -> void:
	var t := team_tex(b.team, BOT_TEX[b.recipe])
	var need := int(D.BOT_TICKS[b.recipe])
	var f := (b.prog + (alpha if b.prog > 0 else 0.0)) / float(need)
	var s := t.get_size() * (1.0 if b.recipe < 2 else 0.72)
	_spin(c, t, mid, 0.0 if b.team == 0 else PI, s, Color(1, 1, 1, 0.3 + 0.7 * f))
	if b.prog > 0:
		c.draw_arc(mid, 46, -PI / 2, -PI / 2 + TAU * f, 40, Color("#ffd23f"), 5.0, true)
	# What it still waits for.
	var y := 0
	for item: int in [D.Item.IRON, D.Item.COPPER]:
		var n := int(D.BOT_IRON[b.recipe]) if item == D.Item.IRON else int(D.BOT_COPPER[b.recipe])
		if n == 0:
			continue
		var at := mid + Vector2(-78, 66 + (24 if y > 0 else 0))
		y += 1
		c.draw_rect(Rect2(at, Vector2(62, 21)), Color(0, 0, 0, 0.72))
		c.draw_texture_rect(tex("item_%d" % item), Rect2(at + Vector2(3, 2), Vector2(17, 17)), false)
		c.draw_string(_font, at + Vector2(23, 16), "%d/%d" % [mini(b.inv[item], n), n], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color.WHITE if b.inv[item] >= n else Color("#ffb08a"))
	if b.prog == 0 and sim.army(b.team) >= D.TEAM_CAP:
		_want(c, b, mid, "ARMY FULL")

func _aim_at(b: BeltSim.Building, mid: Vector2) -> float:
	if b.aim >= 0:
		var u := sim.bot_by_id(b.aim)
		if u != null:
			return (bot_pos(u) - mid).angle()
	return float(_aim.get(b.id, 0.0 if b.team == 0 else PI))

func _draw_bots(c: Layer, dt: float) -> void:
	for u in sim.bots:
		var p := bot_pos(u)
		if not _seen(p):
			continue
		var want := Vector2(u.fx, u.fy).angle()
		var a := lerp_angle(float(_face.get(u.id, want)), want, minf(1.0, dt * 10.0))
		_face[u.id] = a
		var t := team_tex(u.team, BOT_TEX[u.kind])
		var s: Vector2 = t.get_size() * [0.86, 0.86, 0.9][u.kind]
		_spin(c, t, p + Vector2(4, 6), a, s, Color(0, 0, 0, 0.32))
		_spin(c, t, p, a, s)
		var full := int(D.BOT_HP[u.kind])
		if u.hp < full:
			_bar(c, p + Vector2(0, -s.y * 0.5 - 12), 30.0 + 14.0 * u.kind, u.hp / float(full), D.TEAM_COLORS[u.team])
	if _face.size() > 400:
		_face.clear()

func _draw_drones(c: Layer) -> void:
	for d in sim.drones:
		if d.down > 0:
			continue
		var p := drone_pos(d)
		if not _seen(p):
			continue
		var t := team_tex(d.team, "drone")
		_spin(c, t, p + Vector2(14, 20), 0.0, Vector2.ZERO, Color(0, 0, 0, 0.28))
		if d.pid == my_pid:
			c.draw_arc(p, 38, 0, TAU, 36, Color(1, 1, 1, 0.55), 2.0, true)
		_spin(c, t, p, 0.0)
		for k in range(4):
			var r := p + Vector2(-19 if k % 2 == 0 else 19, -19 if k < 2 else 19)
			var a := _t * 30.0 + k
			c.draw_line(r - Vector2.from_angle(a) * 9, r + Vector2.from_angle(a) * 9, Color(1, 1, 1, 0.65), 2.5, true)
		var nm := str(names.get(d.pid, "BOT" if d.pid < 0 else ""))
		if nm != "" and d.pid != my_pid:
			var w := _font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
			c.draw_string_outline(_font, p + Vector2(-w * 0.5, -38), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, 6, Color(0, 0, 0, 0.8))
			c.draw_string(_font, p + Vector2(-w * 0.5, -38), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, (D.TEAM_COLORS[d.team] as Color).lightened(0.4))
		if d.hp < D.DRONE_HP:
			_bar(c, p + Vector2(0, 34), 44, d.hp / float(D.DRONE_HP), UiTheme.HP_GOOD)

# --- Shots and sparks ---------------------------------------------------------------------------------------

## One tick's events (BeltSim.Ev) turned into things to look at.
func take(events: Array) -> void:
	for e: Array in events:
		match int(e[0]):
			BeltSim.Ev.SHOT:
				_shots.append([0, world(e[2], e[3]), world(e[4], e[5]), _t, e[1], e[6]])
			BeltSim.Ev.BOOM:
				_shots.append([1, world(e[2], e[3]), world(e[4], e[5]), _t, e[1], e[6]])
				_burst(world(e[4], e[5]), 6, Color("#ffb13d"), 150.0)
				_rings.append([world(e[4], e[5]), _t, 0.22, Color("#ffb13d"), 46.0])
			BeltSim.Ev.ZAP:
				var pts := PackedVector2Array()
				for i in range(2, e.size() - 1, 2):
					pts.append(world(e[i], e[i + 1]))
				_shots.append([2, pts[0], pts[pts.size() - 1], _t, e[1], pts])
			BeltSim.Ev.HIT_CORE:
				_hit[int(e[1])] = _t
			BeltSim.Ev.DIED:
				var p := world(e[2], e[3])
				_burst(p, 10 + 8 * int(e[4]), D.TEAM_COLORS[e[1]], 170.0 + 60.0 * int(e[4]))
				_rings.append([p, _t, 0.35, Color("#ffd98a"), 40.0 + 34.0 * int(e[4])])
			BeltSim.Ev.WRECK:
				var p := world(e[2], e[3])
				var big := float(D.SIZE[e[4]])
				_burst(p, int(10 * big), Color("#ffb13d"), 220.0)
				_burst(p, int(8 * big), Color("#59626e"), 160.0)
				_rings.append([p, _t, 0.4, Color("#ff8a3c"), 60.0 * big])
			BeltSim.Ev.SPAWN:
				_rings.append([world(e[2], e[3]), _t, 0.4, D.TEAM_COLORS[e[1]], 74.0])
			BeltSim.Ev.SCRAP:
				_drops.append([world(e[2], e[3]), world(e[4], e[5]), _t])
				_pops.append([world(e[4], e[5]) + Vector2(0, -44), "+%d" % int(e[6]), _t, Color("#ffe27a") if int(e[1]) == _my_team() else D.TEAM_COLORS[e[1]]])
			BeltSim.Ev.PLACED:
				_rings.append([world(e[2], e[3]), _t, 0.25, Color(1, 1, 1, 0.7), 26.0 + 30.0 * D.SIZE[e[4]]])
			BeltSim.Ev.REMOVED:
				_burst(world(e[2], e[3]), 6, Color("#8b98ab"), 110.0)
				if int(e[5]) > 0 and int(e[1]) == _my_team():
					_pops.append([world(e[2], e[3]), "+%d" % int(e[5]), _t, Color("#cfd8e4")])
			BeltSim.Ev.DRONE_DOWN:
				_burst(world(e[2], e[3]), 16, Color.WHITE, 200.0)
			BeltSim.Ev.OVER:
				if int(e[1]) < 2 and sim.core(1 - int(e[1])).hp <= 0:
					var p := world(sim.core(1 - int(e[1])).cx(), sim.core(1 - int(e[1])).cy())
					for k in range(5):
						_burst(p + Vector2(randf_range(-90, 90), randf_range(-90, 90)), 26, [Color("#ffb13d"), Color.WHITE, D.TEAM_COLORS[1 - int(e[1])]][k % 3], 420.0)
						_rings.append([p, _t + k * 0.12, 0.9, Color("#ffd98a"), 200.0 + 90.0 * k])
	if _bits.size() > 700:
		_bits = _bits.slice(_bits.size() - 700)
	if _shots.size() > 400:
		_shots = _shots.slice(_shots.size() - 400)

func _burst(p: Vector2, n: int, col: Color, speed: float) -> void:
	if not _seen(p, 300.0):
		return
	for i in range(n):
		_bits.append([p, Vector2.from_angle(randf() * TAU) * randf_range(0.2, 1.0) * speed, _t, randf_range(0.25, 0.7), col.lightened(randf() * 0.3), randf_range(3.0, 7.0)])

func _draw_fx(c: Layer) -> void:
	_shots = _shots.filter(func(s: Array) -> bool: return _t - float(s[3]) < 0.16)
	for s: Array in _shots:
		var k := (_t - float(s[3])) / 0.16
		var a: Vector2 = s[1]
		var b: Vector2 = s[2]
		if not _seen(a, 500.0):
			continue
		var col: Color = (D.TEAM_COLORS[s[4]] as Color).lightened(0.45)
		match int(s[0]):
			0:
				var p := a.lerp(b, minf(1.0, k * 1.5))
				var q := a.lerp(b, maxf(0.0, k * 1.5 - 0.35))
				c.draw_line(q, p, Color(col, 0.35), 8.0, true)
				c.draw_line(q, p, Color(1, 1, 0.9, 1.0 - k * 0.5), 3.0, true)
				if k > 0.5:
					c.draw_circle(b, 8.0 * (1.0 - k) + 2.0, Color(1, 0.95, 0.7, 1.0 - k))
			1:
				c.draw_line(a, b, Color(1.0, 0.75, 0.3, (1.0 - k) * 0.8), 14.0 * (1.0 - k), true)
			2:
				var pts: PackedVector2Array = s[5]
				for i in range(1, pts.size()):
					var line := PackedVector2Array([pts[0]])
					for m in range(1, 6):
						line.append(pts[0].lerp(pts[i], m / 6.0) + Vector2(randf_range(-15, 15), randf_range(-15, 15)))
					line.append(pts[i])
					c.draw_polyline(line, Color(0.45, 0.8, 1.0, 0.5 * (1.0 - k)), 10.0, true)
					c.draw_polyline(line, Color(0.92, 0.98, 1.0, 1.0 - k), 3.0, true)
	_rings = _rings.filter(func(r: Array) -> bool: return _t - float(r[1]) < float(r[2]))
	for r: Array in _rings:
		var k := (_t - float(r[1])) / float(r[2])
		if k >= 0.0:
			c.draw_arc(r[0], float(r[4]) * (0.3 + 0.7 * sqrt(k)), 0, TAU, 36, Color(r[3] as Color, (r[3] as Color).a * (1.0 - k)), 5.0 * (1.0 - k) + 1.0, true)
	_bits = _bits.filter(func(b: Array) -> bool: return _t - float(b[2]) < float(b[3]))
	for b: Array in _bits:
		var age := _t - float(b[2])
		var k := age / float(b[3])
		var p: Vector2 = (b[0] as Vector2) + (b[1] as Vector2) * (age - age * k * 0.4)
		c.draw_circle(p, float(b[5]) * (1.0 - k * 0.7), Color(b[4] as Color, (b[4] as Color).a * (1.0 - k)))
	_drops = _drops.filter(func(d: Array) -> bool: return _t - float(d[2]) < 0.25)
	for d: Array in _drops:
		var k := (_t - float(d[2])) / 0.25
		_spin(c, tex("scrap"), (d[0] as Vector2).lerp(d[1], k * k), k * 5.0, Vector2(34, 34) * (1.0 - k * 0.6))
	_pops = _pops.filter(func(p: Array) -> bool: return _t - float(p[2]) < 1.1)
	for p: Array in _pops:
		var k := (_t - float(p[2])) / 1.1
		var at: Vector2 = (p[0] as Vector2) + Vector2(-14, -46 * k)
		c.draw_string_outline(_font, at, p[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 26, 8, Color(0, 0, 0, 0.8 * (1.0 - k)))
		c.draw_string(_font, at, p[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 26, Color(p[3] as Color, 1.0 - k * k))

# --- The player's hands: flags, ranges, what is about to be built ----------------------------------------------

func _draw_over(c: Layer) -> void:
	if sim == null:
		return
	var team := _my_team()
	var flag := (Vector2(sim.rally[team]) + Vector2(0.5, 0.5)) * TILE
	var col: Color = D.TEAM_COLORS[team]
	c.draw_arc(flag, 22, 0, TAU, 24, Color(col, 0.6), 3.0, true)
	c.draw_line(flag, flag + Vector2(0, -58), Color("#e8edf4"), 4.0, true)
	c.draw_colored_polygon(PackedVector2Array([flag + Vector2(2, -58), flag + Vector2(40, -47 + 3 * sin(_t * 5.0)), flag + Vector2(2, -34)]), col)
	var sel: BeltSim.Building = sim.buildings.get(selected)
	for b: BeltSim.Building in [hover, sel]:
		if b == null:
			continue
		var s := float(D.SIZE[b.kind]) * TILE
		c.draw_rect(Rect2(Vector2(b.x, b.y) * TILE, Vector2(s, s)).grow(3), Color(1, 1, 1, 0.8) if b == sel else Color(1, 1, 1, 0.4), false, 3.0)
		_range(c, b.kind, world(b.cx(), b.cy()), b.team)
	if ghost.is_empty():
		return
	if show_reach:
		var me := sim.drone(my_pid)
		if me != null:
			c.draw_arc(drone_pos(me), D.REACH * TILE, 0, TAU, 96, Color(1, 1, 1, 0.16), 3.0, true)
	var ok: bool = ghost.get("ok", true)
	var tint := Color(0.55, 1.0, 0.6, 0.75) if ok else Color(1.0, 0.35, 0.3, 0.75)
	if ghost.has("path"):
		for p: Array in ghost.path:
			var cell := Vector2(p[0], p[1]) * TILE
			c.draw_rect(Rect2(cell + Vector2(6, 6), Vector2(TILE - 12, TILE - 12)), Color(tint, 0.3))
			if int(p[3]) == K.BELT:
				var mid := cell + Vector2(32, 32)
				var f := Vector2(D.DX[p[2]], D.DY[p[2]])
				var g := Vector2(-f.y, f.x)
				c.draw_polyline(PackedVector2Array([mid - f * 10 + g * 14, mid + f * 10, mid - f * 10 - g * 14]), tint.lightened(0.3), 5.0, true)
			else:
				c.draw_texture_rect(kind_tex(0, p[3]), Rect2(cell, Vector2(TILE, TILE)), false, Color(1, 1, 1, 0.75))
	elif ghost.has("kind"):
		var kind := int(ghost.kind)
		var s := float(D.SIZE[kind]) * TILE
		var r := Rect2(Vector2(ghost.x, ghost.y) * TILE, Vector2(s, s))
		if kind == K.BELT:
			var mid := r.get_center()
			var f := Vector2(D.DX[ghost.dir], D.DY[ghost.dir])
			var g := Vector2(-f.y, f.x)
			c.draw_rect(r.grow(-6), Color(tint, 0.3))
			c.draw_polyline(PackedVector2Array([mid - f * 10 + g * 14, mid + f * 10, mid - f * 10 - g * 14]), tint, 5.0, true)
		elif kind >= 0:
			c.draw_texture_rect(kind_tex(team, kind), r, false, Color(1, 1, 1, 0.7))
			if kind == K.FACTORY:
				var t := team_tex(team, BOT_TEX[int(ghost.dir) % 3])
				_spin(c, t, r.get_center(), 0.0 if team == 0 else PI)
			c.draw_rect(r, Color(tint, 0.22))
			c.draw_rect(r, tint, false, 3.0)
			_range(c, kind, r.get_center(), team)
	var note := str(ghost.get("note", ""))
	if note != "":
		var at: Vector2 = ghost.get("at", Vector2.ZERO)
		var w := _font.get_string_size(note, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x
		c.draw_string_outline(_font, at + Vector2(-w * 0.5, -14), note, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, 8, Color(0, 0, 0, 0.85))
		c.draw_string(_font, at + Vector2(-w * 0.5, -14), note, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color.WHITE if ok else Color("#ffb0a0"))

func _range(c: Layer, kind: int, mid: Vector2, team: int) -> void:
	var r := 0.0
	match kind:
		K.TURRET: r = D.TURRET_RANGE * PX
		K.TESLA: r = D.TESLA_RANGE * PX
		K.CORE: r = D.CORE_RANGE * PX
		K.MAGNET: r = D.MAGNET_R * PX
	if r > 0.0:
		c.draw_circle(mid, r, Color(D.TEAM_COLORS[team], 0.07))
		c.draw_arc(mid, r, 0, TAU, 80, Color(D.TEAM_COLORS[team], 0.5), 2.5, true)
