class_name FrontMap
extends FrontScreen
## The war map: one act on painted parchment. Roads are inked dashes, stops are medallions,
## the way taken is gold and the ways ahead glow. Pointing at a stop lights every way it
## leads to and tells what waits there. The parchment, river, woods and hills are laid out
## once for each map and screen size (`_land`) and stay out of the way of the roads.

const S := FrontCampaign.Stop
const GROW := 1500           # microseconds a frame for planting woods and hills
const LAPS := [["high", 260, 1.0], ["mark", 90, 1.0], ["any", 420, 1.0], ["small", 220, 0.55]]
const PANEL := 324.0         # the side panel, with its edge
const RADIUS := {S.FIGHT: 25.0, S.ELITE: 33.0, S.BOSS: 50.0, S.CAMP: 24.0, S.FORGE: 24.0, S.SHRINE: 24.0, S.MERCHANT: 24.0, S.EVENT: 24.0}
const ENAMEL := {S.FIGHT: Color("#8a3a28"), S.ELITE: Color("#7a1626"), S.BOSS: Color("#3a1414"), S.CAMP: Color("#b8661c"), S.FORGE: Color("#56687c"),
	S.SHRINE: Color("#7550b8"), S.MERCHANT: Color("#2f7d58"), S.EVENT: Color("#9a3024")}
const TINT := {S.FIGHT: Color("#ffb39a"), S.ELITE: Color("#ff8f86"), S.BOSS: Color("#ffd27a"), S.CAMP: Color("#ffc58a"), S.FORGE: Color("#c4d8ec"),
	S.SHRINE: Color("#dcc8ff"), S.MERCHANT: Color("#a8e8c4"), S.EVENT: Color("#f0c0a8")}
## What a stop gives, beyond its own line of text: [icon, words].
const GIVES := {
	S.FIGHT: [["cards", "A new card or an upgrade"]], S.ELITE: [["cards", "A new card or an upgrade"], ["spell", "One of 2 relics"]],
	S.BOSS: [["spell", "One of 3 relics"], ["heart", "A life returns"], ["flag", "The next act opens"]],
	S.CAMP: [["heart", "Rest: a lost life returns"], ["up", "Train: upgrade a card"], ["cards", "Send a card home"]],
	S.FORGE: [["up", "Every hero upgrades a card"]], S.SHRINE: [["spell", "One of 3 relics, chosen together"]],
	S.MERCHANT: [["cards", "New cards and an upgrade"], ["spell", "A relic, or a lost life"], ["hand", "Remove a card"]],
	S.EVENT: [["eye", "A story, and a choice"], ["scales", "Good or bad: you decide together"]],
}

## Cells of stamps.webp, in the order of STAMPS in tools/gen_frontline_map.py.
const STAMPS := ["hills_a", "hills_b", "woods_a", "woods_b", "pines", "village", "mill", "watch", "fields", "mounts_a", "mounts_b", "ruin_tower",
	"ruin_arch", "burnt", "bare_wood", "rust_wood", "stones", "spikes_a", "spikes_b", "thorns", "graves", "crystals", "bones", "bridge", "tents", "compass"]
const CELL := 320.0
const COLS := 8
## What grows and stands in each act: high land, woods, open land, landmarks (one or two each), small things.
const LANDS := [
	{"high": ["mounts_a", "mounts_b", "hills_a"], "wood": ["woods_a", "pines", "woods_b"], "open": ["hills_a", "hills_b", "fields"], "mark": ["village", "mill", "watch", "village", "fields"], "small": ["woods_b", "pines"]},
	{"high": ["mounts_b", "mounts_a", "mounts_b"], "wood": ["rust_wood", "bare_wood", "rust_wood"], "open": ["stones", "rust_wood", "bare_wood"], "mark": ["ruin_tower", "ruin_arch", "burnt", "stones", "ruin_tower"], "small": ["bare_wood", "rust_wood"]},
	{"high": ["spikes_a", "spikes_b", "spikes_a"], "wood": ["thorns", "bare_wood", "thorns"], "open": ["graves", "thorns", "spikes_b"], "mark": ["bones", "crystals", "graves", "ruin_arch", "crystals"], "small": ["thorns", "crystals"]},
]
const SIZES := {"mounts_a": 142.0, "mounts_b": 128.0, "spikes_a": 140.0, "spikes_b": 124.0, "bones": 96.0, "fields": 92.0, "hills_a": 98.0, "hills_b": 98.0}
const INK := [Color("#3a2110"), Color("#371c10"), Color("#1d141c")]
const WATER := [[Color("#5f8a90"), Color("#a9cfcb")], [Color("#5e6a66"), Color("#97a49a")], [Color("#2a2036"), Color("#6d5aa8")]]
const GRADES := [Vector3(0.93, 0.86, 0.78), Vector3(0.86, 0.76, 0.68), Vector3(0.78, 0.72, 0.80)]
const TRAVEL := 1.25

var looking := false         # opened for a look from another screen: nothing to vote on
var travel_from := -2        # while the banner moves: where it left (-1: the act's first camp)
var travel_t := 0.0
var card_t := 0.0            # the act's title, while it shows
var _sheet := ColorRect.new()
var _land := Control.new()
var _key_now := []           # what the layout was made for
var _stops: Array = []
var _pos: Array[Vector2] = []
var _start := Vector2.ZERO
var _ways := {}              # Vector2i(from, to) -> PackedVector2Array
var _decor: Array = []       # [stamp, feet, size, flipped]
var _seeds: RandomNumberGenerator    # while the land is still being planted
var _noise := FastNoiseLite.new()
var _marks: Array = []
var _lap := 0
var _try := 0
var _left := 0
var _river := PackedVector2Array()
var _bridges: Array = []
var _lit := {}               # stop id -> 0..1, the glow of being pointed at

func _init() -> void:
	super()
	for c: Control in [_sheet, _land]:
		c.show_behind_parent = true
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(c)
		c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var m := ShaderMaterial.new()
	m.shader = preload("res://assets/shaders/front_map.gdshader")
	_sheet.material = m
	_land.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_land.draw.connect(_draw_land)

# --- Where everything lies ---------------------------------------------------------------------

func here() -> int:
	return int(war().get("here", -1))

func roads() -> Array:
	return [] if looking else war().get("roads", [])

func _bottom() -> float:
	return 92.0

## Lays the map out ahead of time, a little each frame, so that opening it costs nothing.
func prepare() -> void:
	if war().has("seed") and size.x > PANEL * 2.0:
		_lay()

func _lay() -> void:
	var w := war()
	var now := [int(w.seed), int(w.act), size]
	if now == _key_now:
		if _seeds != null:
			_grow()
		return
	_key_now = now
	var act := int(w.act)
	_stops = FrontCampaign.act_map(int(w.seed), act)
	var area := Rect2(52, 112, size.x - PANEL - 52.0 - 46.0, size.y - 112.0 - _bottom() - 14.0)
	var x0 := area.position.x + 128.0
	var x1 := area.end.x - 34.0
	var step := (x1 - 48.0 - x0) / 6.0
	_pos.clear()
	for s: Dictionary in _stops:
		var room := area.size.y / int(s.of)
		var x := x1 if int(s.kind) == S.BOSS else x0 + int(s.layer) * step
		var j: Vector2 = s.jitter
		var at := Vector2(x + j.x * step * 0.13, area.position.y + (int(s.slot) + 0.5) * room + j.y * minf(24.0, room * 0.15))
		_pos.append(Vector2(x1, area.get_center().y + 24.0) if int(s.kind) == S.BOSS else at)
	_start = Vector2(area.position.x + 14.0, area.get_center().y + 20.0)
	_ways.clear()
	for s: Dictionary in _stops:
		if int(s.layer) == 0:
			_ways[Vector2i(-1, int(s.id))] = _way(_start + Vector2(22, 0), _pos[int(s.id)], 20.0, radius(int(s.id)) + 9.0, int(s.id) * 7)
		for n: int in s.next:
			_ways[Vector2i(int(s.id), n)] = _way(_pos[int(s.id)], _pos[n], radius(int(s.id)) + 8.0, radius(n) + 9.0, int(s.id) * 31 + n)
	_plant(area, act, hash([int(w.seed), act, "land"]))
	var m := _sheet.material as ShaderMaterial
	m.set_shader_parameter("sheet", art("sheet_%d" % act))
	m.set_shader_parameter("px", size)
	m.set_shader_parameter("grade", GRADES[act])
	m.set_shader_parameter("clouds", [0.24, 0.32, 0.45][act])
	m.set_shader_parameter("clear", Vector4(0, 0, (size.x - PANEL * 0.55) / size.x, (size.y - 34.0) / size.y))
	_land.queue_redraw()

func radius(id: int) -> float:
	return RADIUS[int(_stops[id].kind)]

## A road from edge to edge of two stops, swinging a little as roads do.
static func _way(a: Vector2, b: Vector2, ra: float, rb: float, salt: int) -> PackedVector2Array:
	var d := b - a
	var bend := (fposmod(sin(salt * 12.9898) * 43758.5, 1.0) - 0.5) * 0.30
	var side := d.orthogonal() * bend
	var c1 := a + Vector2(d.x * 0.42, d.y * 0.10) + side
	var c2 := b - Vector2(d.x * 0.42, d.y * 0.10) + side * 0.4
	var out := PackedVector2Array()
	for i in range(41):
		var p := a.bezier_interpolate(c1, c2, b, i / 40.0)
		if p.distance_to(a) >= ra and p.distance_to(b) >= rb:
			out.append(p)
	return out

## River, then hills, woods and houses wherever neither road nor stop needs the room.
func _plant(area: Rect2, act: int, p_seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = p_seed
	var lx := func(l: int) -> float:
		var sum := 0.0
		var n := 0
		for i in range(_stops.size()):
			if int(_stops[i].layer) == l:
				sum += _pos[i].x
				n += 1
		return sum / n
	# Of a few rivers the first that keeps clear of every stop, or else the one that comes closest to it.
	var best := -INF
	for i in range(9):
		var gap := 1 + (rng.randi() + i) % 3
		var flow := _flow((float(lx.call(gap)) + float(lx.call(gap + 1))) * 0.5, rng.randf_range(0.0, TAU))
		var clear := _clearance(flow)
		if clear > best:
			best = clear
			_river = flow
		if best > 34.0:
			break
	_bridges.clear()
	for k: Vector2i in _ways:
		# The whole road, also where a medallion lies on it.
		var way := _way(_pos[k.x] if k.x >= 0 else _start, _pos[k.y], 0.0, 0.0, k.x * 31 + k.y if k.x >= 0 else k.y * 7)
		for i in range(way.size() - 1):
			if absf(way[i].x - _river[30].x) > 220.0:
				continue
			for j in _beside((way[i] + way[i + 1]) * 0.5, absf(way[i].y - way[i + 1].y) * 0.5 + 14.0):
				if j + 1 >= _river.size():
					break
				var hit: Variant = Geometry2D.segment_intersects_segment(way[i], way[i + 1], _river[j], _river[j + 1])
				if hit != null and _bridges.all(func(b: Array) -> bool: return (b[0] as Vector2).distance_to(hit) > 40.0):
					_bridges.append([hit, way[i + 1] - way[i]])
	_decor.clear()
	_noise.seed = p_seed
	_noise.frequency = 0.0052
	_marks = (LANDS[act].mark as Array).duplicate()
	FrontSim.shuffle_array(_marks, rng)
	_seeds = rng
	_lap = 0
	_try = 0
	_left = 99

## Tries places for woods, hills and houses until this frame's share of time is used up. A map
## looks the same however many frames it took.
func _grow() -> void:
	var land: Dictionary = LANDS[int(_key_now[1])]
	var end := Time.get_ticks_usec() + GROW
	while _lap < LAPS.size():
		var lap: Array = LAPS[_lap]
		if _try >= int(lap[1]) or _left <= 0:
			_lap += 1
			_try = 0
			_left = 4 if _lap < LAPS.size() and LAPS[_lap][0] == "mark" else 99
			continue
		if Time.get_ticks_usec() > end:
			return
		_try += 1
		var p := Vector2(_seeds.randf_range(14.0, size.x - PANEL - 34.0), _seeds.randf_range(104.0, size.y - 66.0))
		var h := _noise.get_noise_2dv(p)
		var kind := str(lap[0])
		if kind == "high" and h < 0.10:
			continue
		if kind == "any":
			kind = "wood" if h < 0.02 else "open"
		var what: String = _marks[_left % _marks.size()] if kind == "mark" else land[kind][_seeds.randi_range(0, 2 if kind != "small" else 1)]
		var big := float(SIZES.get(what, 88.0)) * float(lap[2]) * _seeds.randf_range(0.86, 1.10)
		if _free(p, big):
			_decor.append([STAMPS.find(what), p, big, _seeds.randf() < 0.5 and kind != "mark"])
			_left -= 1
	_seeds = null
	_decor.sort_custom(func(a: Array, b: Array) -> bool: return (a[1] as Vector2).y < (b[1] as Vector2).y)
	_land.queue_redraw()

## A river down the map around x = `mid`, bent round the stops on both banks.
func _flow(mid: float, swing: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(61):
		var y := -30.0 + (size.y + 60.0) * i / 60.0
		out.append(Vector2(mid + sin(y * 0.011 + swing) * 20.0 + sin(y * 0.027 + swing * 2.0) * 9.0 + (y - size.y * 0.5) * 0.05, y))
	var plain := out.duplicate()
	for c in _pos:
		if absf(c.x - mid) > 150.0:
			continue
		for i in _beside(c, 120.0):
			var d := plain[i] - c
			var room := 74.0 * (0.5 + 0.5 * cos(PI * minf(1.0, absf(d.y) / 120.0)))
			out[i].x += maxf(0.0, room - absf(d.x)) * (1.0 if d.x >= 0.0 else -1.0)
	# Water does not turn on the spot.
	for _lap_ in range(3):
		var was := out.duplicate()
		for i in range(1, out.size() - 1):
			out[i].x = (was[i - 1].x + was[i].x * 2.0 + was[i + 1].x) * 0.25
	return out

## The points of a river no more than `far` above or below `c`.
func _beside(c: Vector2, far: float) -> Array:
	var step := (size.y + 60.0) / 60.0
	return range(maxi(0, ceili((c.y - far + 30.0) / step)), mini(60, floori((c.y + far + 30.0) / step)) + 1)

## How far a river stays from the edge of the nearest stop; tight bends count against it.
func _clearance(river: PackedVector2Array) -> float:
	var out := INF
	for k in range(_pos.size()):
		if absf(_pos[k].x - river[30].x) < 200.0:
			for i in _beside(_pos[k], 60.0):
				out = minf(out, river[i].distance_to(_pos[k]) - radius(k))
	for i in range(1, river.size()):
		out = minf(out, 34.0 + 3.0 * (9.0 - absf(river[i].x - river[i - 1].x)))
	return out

func _free(p: Vector2, big: float) -> bool:
	# A stamp stands about four tenths of its cell wide to each side, and lower than wide.
	var r := big * 0.40
	var c := p - Vector2(0, big * 0.06)
	var flat := Vector2(1.0, 1.45)
	for i in range(_pos.size()):
		var clear := r + radius(i) + (12.0 if int(_stops[i].kind) != S.BOSS else 46.0)
		if ((_pos[i] - c) * flat).length() < clear or absf(_pos[i].x - c.x) < r + 20.0 and _pos[i].y < c.y and c.y - _pos[i].y < radius(i) + 26.0 + big * 0.28:
			return false
	var keep := _pos[_pos.size() - 1]
	if absf(p.x - keep.x) < 84.0 + r and p.y > keep.y - 205.0 and p.y - big * 0.5 < keep.y + 60.0 or p.distance_to(Vector2(56, size.y - 74.0)) < 40.0 + r:
		return false
	if ((_start - c) * flat).length() < r + 50.0:
		return false
	for way: PackedVector2Array in _ways.values():
		for i in range(0, way.size(), 2):
			if ((way[i] - c) * flat).length() < r + 7.0:
				return false
	for q in _river:
		if ((q - c) * flat).length() < r + 12.0:
			return false
	for d: Array in _decor:
		if (((d[1] as Vector2) - p) * Vector2(1.0, 1.7)).length() < (float(d[2]) + big) * 0.34:
			return false
	return true

# --- The land, drawn once --------------------------------------------------------------------------

func _stamp(on: CanvasItem, i: int, p: Vector2, big: float, flip := false, tone := Color.WHITE) -> void:
	var src := Rect2(i % COLS * CELL, floorf(float(i) / COLS) * CELL, CELL, CELL)
	var r := Rect2(p - Vector2(big * 0.5, big * 0.58), Vector2(big, big))
	if flip:
		r.size.x = -big
	on.draw_texture_rect_region(art("stamps"), r, src, tone)

func _draw_land() -> void:
	if _stops.is_empty():
		return
	var act := int(_key_now[1])
	var ink: Color = INK[act]
	_draw_river(act, ink)
	# The keep the act is fought for, behind its Warlord.
	var boss := _pos[_pos.size() - 1]
	var keep := 214.0
	_land.draw_texture_rect_region(art("keeps"), Rect2(boss + Vector2(-keep * 0.5, -keep * 0.98), Vector2.ONE * keep), Rect2(act * CELL * 2.0, 0, CELL * 2.0, CELL * 2.0), Color(0.96, 0.92, 0.88))
	# Worn ground under every road, so that woods on both sides seem to give way to it.
	for way: PackedVector2Array in _ways.values():
		if way.size() > 2:
			_land.draw_polyline(way, Color(1.0, 0.94, 0.80, 0.10 if act < 2 else 0.07), 15.0, true)
			_land.draw_polyline(way, Color(1.0, 0.94, 0.80, 0.16 if act < 2 else 0.10), 8.0, true)
	for d: Array in _decor if _seeds == null else []:
		_stamp(_land, int(d[0]), d[1], float(d[2]), bool(d[3]), Color(0.97, 0.94, 0.90, 0.94))
	_stamp(_land, STAMPS.find("tents"), _start + Vector2(-6, -8), 100.0)
	for b: Array in _bridges:
		_stamp(_land, STAMPS.find("bridge"), (b[0] as Vector2) + Vector2(0, 4), 62.0)
	for k: Vector2i in _ways:
		_dashes(_land, _cut(_ways[k], 9.0, 7.0), Color(ink, 0.72), 3.0)
	_stamp(_land, STAMPS.find("compass"), Vector2(56, size.y - 74.0), 78.0, false, Color(1, 1, 1, 0.85))

func _draw_river(act: int, ink: Color) -> void:
	for layer: Array in [[7.0, Color(ink, 0.34)], [3.0, WATER[act][0]], [-3.5, (WATER[act][0] as Color).lerp(WATER[act][1], 0.45)], [-8.0, Color(WATER[act][1], 0.55 if act < 2 else 0.6)]]:
		var left := PackedVector2Array()
		var right := PackedVector2Array()
		for i in range(_river.size()):
			var wide := maxf(0.6, 9.0 + 3.0 * sin(i * 0.7) + 2.0 * sin(i * 1.9 + 1.0) + i * 0.06 + float(layer[0]) * 0.5 + (0.0 if float(layer[0]) > -8.0 else 1.5 * sin(i * 2.7)))
			var t := (_river[mini(i + 1, _river.size() - 1)] - _river[maxi(i - 1, 0)]).normalized().orthogonal()
			left.append(_river[i] + t * wide)
			right.append(_river[i] - t * wide)
		# As a strip: where the bends are tight an outline would cross itself, and not be drawn at all.
		var points := PackedVector2Array()
		var colors := PackedColorArray()
		var corners := PackedInt32Array()
		for i in range(left.size()):
			points.append_array([left[i], right[i]])
			colors.append_array([layer[1], layer[1]])
			if i > 0:
				corners.append_array([i * 2 - 2, i * 2 - 1, i * 2, i * 2, i * 2 - 1, i * 2 + 1])
		RenderingServer.canvas_item_add_triangle_array(_land.get_canvas_item(), corners, points, colors)

## Dashes along a way, as pairs of ends; `phase` moves them along.
static func _cut(way: PackedVector2Array, dash: float, gap: float, phase := 0.0) -> PackedVector2Array:
	var out := PackedVector2Array()
	var run := 0.0
	var from := fposmod(phase, dash + gap) - dash - gap       # where the next dash starts
	for i in range(way.size() - 1):
		var a := way[i]
		var b := way[i + 1]
		var l := maxf(a.distance_to(b), 0.001)
		var here_ := maxf(from, run)
		while here_ < run + l:
			var to := minf(from + dash, run + l)
			if to > here_ + 0.2:
				out.append(a.lerp(b, (here_ - run) / l))
				out.append(a.lerp(b, (to - run) / l))
			if from + dash > run + l:
				break
			from += dash + gap
			here_ = maxf(from, run)
		run += l
	return out

static func _dashes(on: CanvasItem, cuts: PackedVector2Array, col: Color, w: float) -> void:
	if not cuts.is_empty():
		on.draw_multiline(cuts, col, w, true)

# --- Every frame -------------------------------------------------------------------------------------

func opened() -> void:
	_t = 0.0

func open_act() -> void:
	card_t = 3.4
	FrontSound.play("act")

func set_off(from: int) -> void:
	travel_from = from
	travel_t = 0.0
	FrontSound.play("travel")

func travelling() -> bool:
	return travel_from > -2

func step(delta: float) -> void:
	_tick(delta)
	card_t = maxf(0.0, card_t - delta)
	if travelling():
		travel_t += delta / TRAVEL
		if travel_t >= 1.35:
			travel_from = -2
	for i in range(_stops.size()):
		_lit[i] = lerpf(float(_lit.get(i, 0.0)), 1.0 if i == shown() else 0.0, 1.0 - exp(-delta * 14.0))

## The stop the side panel is about: the one pointed at, else my vote, else the first ahead.
func shown() -> int:
	if travelling():
		return here()
	var id := _stop_of(_focus)
	if id >= 0:
		return id
	var r := roads()
	if my_vote() >= 0 and my_vote() < r.size():
		return int(r[my_vote()])
	if not r.is_empty():
		return int(r[0])
	return here() if here() >= 0 else _stops.size() - 1

func _stop_of(spot: String) -> int:
	if spot.begins_with("vote"):
		var i := spot.trim_prefix("vote").to_int()
		return int(roads()[i]) if i < roads().size() else -1
	return spot.trim_prefix("stop").to_int() if spot.begins_with("stop") else -1

func _pressed(id: String) -> void:
	if travelling():
		return
	if id.begins_with("vote"):
		FrontSound.play("pick")
		game.ask(FrontWarServer.Ask.VOTE, id.trim_prefix("vote").to_int(), game.phase)
	elif id == "march":
		press("vote%d" % maxi(0, roads().find(shown())))
	elif id.begins_with("stop"):
		FrontSound.play("tick")

func _gui_input(event: InputEvent) -> void:
	if card_t > 0.3 and event is InputEventMouseButton and event.pressed:
		card_t = 0.3
	else:
		super._gui_input(event)

func _first_spot() -> String:
	var i := roads().find(shown())
	return "vote%d" % i if _spots.has("vote%d" % i) else super()

func _key(event: InputEvent) -> bool:
	if card_t > 0.3 and (event.is_action_pressed("ui_accept") or is_key(event, KEY_SPACE)):
		card_t = 0.3
		return true
	return false

## Every stop that can still be reached from `from`.
func _ahead(from: Array) -> Dictionary:
	var seen := {}
	var todo := from.duplicate()
	while not todo.is_empty():
		var id: int = todo.pop_back()
		if seen.has(id):
			continue
		seen[id] = true
		todo.append_array(_stops[id].next)
	return seen

func _first() -> Array:
	return _stops.filter(func(s: Dictionary) -> bool: return int(s.layer) == 0).map(func(s: Dictionary) -> int: return int(s.id))

func _draw() -> void:
	_spots.clear()
	if not war().has("seed"):
		return
	_lay()
	var trail: Array = war().get("trail", [])
	var open: Array = _stops[here()].next if here() >= 0 else _first()
	var still := _ahead([here()] if here() >= 0 else _first())
	var look := shown()
	var lit := _ahead([look]) if look >= 0 and not travelling() else {}
	for k: Vector2i in _ways:
		var way: PackedVector2Array = _ways[k]
		var i := trail.find(k.y)
		var gone := i >= 0 and k.x == (int(trail[i - 1]) if i > 0 else -1)
		if gone:
			if travelling() and k.y == here():
				continue
			_gold_way(way, 1.0)
		elif k.x == here() and not travelling() and not looking:
			# Ways I may take now: a warm track and dashes that walk.
			var hot := k.y == look
			_track(way, Color(1.0, 0.72, 0.25, 0.34 if hot else 0.20 + 0.06 * sin(_t * 3.0)), 17.0)
			var cuts := _cut(way, 10.0, 7.0, _t * 16.0)
			_dashes(self, cuts, Color(0.16, 0.07, 0.02, 0.85), 6.4)
			_dashes(self, cuts, FrontArt.GOLD_BRIGHT if hot else Color("#ffc95a"), 3.6)
		elif lit.has(k.x) and still.has(k.x):
			_track(way, Color(1.0, 0.80, 0.45, 0.20), 13.0)
			var cuts := _cut(way, 9.0, 7.0)
			_dashes(self, cuts, Color(0.16, 0.07, 0.02, 0.8), 5.6)
			_dashes(self, cuts, Color("#ffd98c"), 3.0)
	if travelling() and here() >= 0:
		var way: PackedVector2Array = _ways.get(Vector2i(travel_from, here()), PackedVector2Array())
		_gold_way(_part(way, clampf(travel_t, 0.0, 1.0)), 1.0)
	for i in range(_stops.size()):
		var ahead := open.has(i) and not looking and not travelling()
		_draw_stop(i, ahead, trail.has(i), still.has(i) and i != here(), lit.has(i) and i != look)
	_draw_standard()
	_draw_labels(open)
	var act := int(war().act)
	var acts := FrontCampaign.ACTS[act] as Dictionary
	_shade(Rect2(0, size.y - 120.0, size.x, 120), Color(0.02, 0.012, 0.015, 0.0), Color(0.02, 0.012, 0.015, 0.86))
	_header("Act %d: %s" % [act + 1, acts.name], _task(), ["deck", "back"] if looking else ["deck"])
	_draw_panel(look, Rect2(size.x - PANEL, 84, PANEL - 16.0, size.y - 84.0 - 20.0))
	_draw_foot()
	_draw_tip()
	if card_t > 0.0:
		_draw_card(act, acts)
		if card_t > 0.3:
			_spots.clear()

func _task() -> String:
	if looking:
		return "Where you are, and what lies ahead"
	if travelling():
		return "On the road"
	if people().size() > 1:
		return "Vote for the way. Chance settles a tie."
	return "Choose your way" if roads().size() > 1 else "One road leads on"

func _track(way: PackedVector2Array, col: Color, w: float) -> void:
	if way.size() > 1:
		draw_polyline(way, Color(col, col.a * 0.5), w, true)
		draw_polyline(way, col, w * 0.55, true)

func _gold_way(way: PackedVector2Array, a: float) -> void:
	if way.size() < 2:
		return
	draw_polyline(way, Color(0.13, 0.06, 0.02, 0.9 * a), 8.0, true)
	draw_polyline(way, Color(FrontArt.GOLD.darkened(0.22), a), 5.2, true)
	draw_polyline(way, Color(1.0, 0.88, 0.52, 0.9 * a), 1.8, true)

static func _part(way: PackedVector2Array, k: float) -> PackedVector2Array:
	if way.is_empty():
		return way
	var f := k * (way.size() - 1)
	var out := way.slice(0, int(f) + 1)
	if int(f) + 1 < way.size():
		out.append(way[int(f)].lerp(way[int(f) + 1], f - int(f)))
	return out

func _draw_stop(i: int, ahead: bool, done: bool, still: bool, onward: bool) -> void:
	var s: Dictionary = _stops[i]
	var kind := int(s.kind)
	var hot := float(_lit.get(i, 0.0))
	var pulse := 0.5 + 0.5 * sin(_t * 3.2 + i)
	var r := radius(i) * (1.0 + 0.10 * hot + (0.03 * pulse if ahead else 0.0))
	var c := _pos[i]
	var mine := ahead and my_vote() >= 0 and my_vote() < roads().size() and int(roads()[my_vote()]) == i
	# Stops no longer on any way fade into the parchment.
	var a := 1.0 if still or done or i == here() else 0.42
	var tone := Color(1, 1, 1, a) if ahead or done or onward or hot > 0.3 else Color(0.80, 0.77, 0.74, a)
	draw_texture_rect(FrontArt.fx("glow"), Rect2(c + Vector2(3, 6) - Vector2.ONE * r * 1.7, Vector2.ONE * r * 3.4), false, Color(0.08, 0.03, 0.01, 0.75 * a))
	if ahead:
		_glow(Rect2(c - Vector2.ONE * r * 3.0, Vector2.ONE * r * 6.0), Color(1.0, 0.70, 0.22, 0.50 + 0.22 * pulse + 0.2 * hot))
		var w := r * 1.36 + 2.0 * pulse
		draw_arc(c, w, 0, TAU, 56, Color(1.0, 0.84, 0.42, 0.55 + 0.35 * pulse), 2.4, true)
	elif hot > 0.02 or onward:
		_glow(Rect2(c - Vector2.ONE * r * 2.3, Vector2.ONE * r * 4.6), Color(1.0, 0.86, 0.55, maxf(0.42 * hot, 0.26 if onward else 0.0)))
	var icon := str(FrontCampaign.STOPS[kind].icon)
	match kind:
		S.BOSS:
			var foe := FrontCampaign.foe_info(kind, int(s.foe))
			draw_circle(c, r * 0.95, Color(0.05, 0.02, 0.02, a), true, -1.0, true)
			portrait(self, c, r * 0.90, int(foe.face), tone.lightened(0.1) if still else tone)
			_medallion("ring_boss", c - Vector2(0, r * 0.1), r * 3.5, tone.lightened(0.15))
		S.EVENT:
			_medallion("wax", c, r * 2.9, tone.darkened(0.1) if not ahead else tone)
			FrontArt.icon(self, icon, c + Vector2(0, 1.2), r * 0.58, Color(1.0, 0.62, 0.48, 0.55 * a))
			FrontArt.icon(self, icon, c, r * 0.58, Color(0.26, 0.03, 0.02, 0.95 * a))
		_:
			_medallion("dish", c, r * 2.9, (ENAMEL[kind] as Color).lightened(0.10 if ahead or hot > 0.3 else 0.0) * tone)
			_medallion("ring_elite" if kind == S.ELITE else ("ring_foe" if kind == S.FIGHT else "ring_stop"), c, r * (3.2 if kind == S.ELITE else 2.9), tone)
			FrontArt.icon(self, icon, c + Vector2(0, 1.5), r * 0.62, Color(0.05, 0.02, 0.02, 0.6 * a))
			FrontArt.icon(self, icon, c, r * 0.62, Color(1.0, 0.95, 0.82, a) if ahead or done or hot > 0.3 else Color(0.93, 0.86, 0.74, a))
	if done and i != here():
		# Our mark on what lies behind us.
		draw_arc(c, r * 1.16, 0, TAU, 56, FrontArt.GOLD, 2.4, true)
		if FrontCampaign.is_battle(kind):
			FrontArt.badge(self, "flag", c + Vector2(r * 0.85, -r * 0.80), 10.5, FrontArt.GOLD, FrontArt.GOLD_BRIGHT)
	if mine:
		draw_arc(c, r * 1.36, 0, TAU, 56, FrontArt.GOLD_BRIGHT, 3.6, true)
	var spot := Rect2(c - Vector2.ONE * r * 1.3, Vector2.ONE * r * 2.6)
	if ahead:
		_spots["vote%d" % maxi(0, roads().find(i))] = spot
	else:
		_spots["stop%d" % i] = spot

func _medallion(what: String, c: Vector2, side: float, tone: Color) -> void:
	draw_texture_rect(art(what), Rect2(c - Vector2.ONE * side * 0.5, Vector2.ONE * side), false, tone)

## Names of the stops I can go to, who wants to go there, and the Warlord's ribbon.
func _draw_labels(open: Array) -> void:
	var boss := _stops.size() - 1
	var foe := FrontCampaign.foe_info(S.BOSS, int(_stops[boss].foe))
	var half := FrontArt.title_font().get_string_size(str(foe.name), HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x * 0.5 + 24.0
	_ribbon(Vector2(minf(_pos[boss].x, size.x - PANEL - half - 8.0), _pos[boss].y + radius(boss) * 1.55 + 6.0), str(foe.name), 17, Color("#ffd9a0"), Color("#4a1712"))
	if looking or travelling():
		return
	for i: int in open:
		var c := _pos[i]
		var k := roads().find(i)
		var under := c + Vector2(0, radius(i) * (1.55 if int(_stops[i].kind) != S.ELITE else 1.62) + 7.0)
		if int(_stops[i].kind) != S.BOSS:
			_ribbon(under, str(FrontCampaign.STOPS[int(_stops[i].kind)].name), 14, FrontArt.GOLD_BRIGHT if i == shown() else FrontArt.PAPER, Color("#38210f"))
		if k >= 0 and open.size() > 1:
			var q := c + Vector2(-radius(i) * 1.15, -radius(i) * 1.05)
			FrontPlate.medal(self, q, 9.5, Color("#2a1a10"))
			_text(q + Vector2(-12, 5), str(k + 1), 24, 13, FrontArt.GOLD_BRIGHT, HORIZONTAL_ALIGNMENT_CENTER, 2)
		if k >= 0:
			var list := fans(k) if not alone() else []
			for n in range(list.size()):
				face(self, list[n], c + Vector2((n - (list.size() - 1) * 0.5) * 27.0, -radius(i) * 1.42 - 15.0), 13.0)

func _ribbon(c: Vector2, s: String, px: int, col: Color, cloth: Color) -> void:
	var w := FrontArt.title_font().get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x + 26.0
	var h := px + 9.0
	var r := Rect2(c.x - w * 0.5, c.y - h * 0.5, w, h)
	for x: float in [-1.0, 1.0]:
		var e := r.get_center().x + x * w * 0.5
		draw_colored_polygon(PackedVector2Array([Vector2(e - x * 4, r.position.y + 3), Vector2(e + x * 11, r.position.y + 3), Vector2(e + x * 5, c.y + 1.5), Vector2(e + x * 11, r.end.y + 3), Vector2(e - x * 4, r.end.y + 3)]), cloth.darkened(0.45))
	draw_rect(r, cloth)
	draw_line(r.position + Vector2(0, 1.5), Vector2(r.end.x, r.position.y + 1.5), Color(1.0, 0.85, 0.5, 0.45), 1.0)
	draw_line(Vector2(r.position.x, r.end.y - 1.5), r.end - Vector2(0, 1.5), Color(1.0, 0.85, 0.5, 0.45), 1.0)
	_text(Vector2(r.position.x, c.y + px * 0.35), s, w, px, col, HORIZONTAL_ALIGNMENT_CENTER, 3)

## The warband's banner: where it stands, or on its way.
func _draw_standard() -> void:
	var at := _start + Vector2(22, 2)
	if here() >= 0:
		at = _pos[here()] + Vector2(-radius(here()) * 0.95, radius(here()) * 0.35)
	var hop := 0.0
	if travelling() and here() >= 0:
		var way: PackedVector2Array = _ways.get(Vector2i(travel_from, here()), PackedVector2Array())
		var k := smoothstep(0.0, 1.0, clampf(travel_t, 0.0, 1.0))
		if not way.is_empty():
			var p := _part(way, k)
			at = p[-1].lerp(at, smoothstep(0.86, 1.0, k))
			hop = absf(sin(k * 16.0)) * 5.0 * (1.0 - smoothstep(0.9, 1.0, k))
	var h := 94.0
	_glow(Rect2(at - Vector2(26, 9), Vector2(52, 18)), Color(0.05, 0.02, 0.01, 0.8))
	at.y -= hop
	var mine := me()
	var f := int(mine.get("faction", 0))
	var col := FrontCards.faction_color(f)
	var r := Rect2(at - Vector2(h * 0.5, h * 0.90), Vector2(h, h))
	draw_texture_rect(art("standard"), r, false, Color(1, 1, 1))
	draw_texture_rect(art("standard_cloth"), r, false, col.lightened(0.12))
	FrontArt.emblem(self, f, at + Vector2(0, -h * 0.56), h * 0.115, Color("#fff0c4"))

# --- What waits there ----------------------------------------------------------------------------------

func _draw_panel(id: int, r: Rect2) -> void:
	if id < 0:
		return
	var s: Dictionary = _stops[id]
	var kind := int(s.kind)
	var info: Dictionary = FrontCampaign.STOPS[kind]
	var tint: Color = TINT[kind]
	_glass(r, (ENAMEL[kind] as Color).lightened(0.25), FrontPlate.Rim.STUDS)
	var x := r.position.x + 18.0
	var w := r.size.x - 36.0
	var pic := Rect2(r.position + Vector2(11, 11), Vector2(r.size.x - 22, 150.0 if FrontCampaign.is_battle(kind) else 220.0))
	var foe := FrontCampaign.foe_info(kind, int(s.foe))
	var y := pic.end.y
	if foe.is_empty():
		var pics := {S.CAMP: ["camp", 0.40], S.MERCHANT: ["merchant", 0.38], S.SHRINE: ["shrine", 0.40], S.FORGE: ["", 0.0], S.EVENT: ["", 0.0]}
		if str(pics[kind][0]) != "":
			var t := art(pics[kind][0])
			var ts := t.get_size()
			var cw := ts.x * 0.62
			var ch := cw * pic.size.y / pic.size.x
			draw_texture_rect_region(t, pic, Rect2((ts.x - cw) * 0.5, ts.y * float(pics[kind][1]) - ch * 0.42, cw, ch), Color(1.1, 1.1, 1.1))
		else:
			_picture(pic, FrontCards.C_ARMOR_TECH if kind == S.FORGE else FrontCards.C_BLACKOUT, Color.WHITE, 0.3)
	else:
		_picture(pic, int(foe.face), Color.WHITE, 0.16)
	_shade(Rect2(pic.position.x, pic.end.y - 84, pic.size.x, 84), Color(0, 0, 0, 0), Color(0.03, 0.01, 0.01, 0.92))
	FrontPlate.frame(self, pic.grow(1.0), FrontPlate.Rim.IRON, FrontPlate.BRONZE)
	FrontArt.badge(self, str(info.icon), pic.position + Vector2(22, 22), 17.0, tint.darkened(0.15), tint.lightened(0.2))
	var tag := str(info.name)
	if foe.is_empty():
		_line(Vector2(x, pic.end.y - 14), tag, w, 25, FrontArt.PAPER, HORIZONTAL_ALIGNMENT_LEFT, 6)
	else:
		FrontPlate.crest(self, int(foe.faction), Vector2(pic.end.x - 21, pic.position.y + 21), 15.0)
		_line(Vector2(x, pic.end.y - 38), "%s of the %s" % [tag, FrontCards.faction_name(int(foe.faction)).capitalize()], w, 14, tint, HORIZONTAL_ALIGNMENT_LEFT, 4)
		_line(Vector2(x, pic.end.y - 12), FrontRun.full_name(foe), w, 22, FrontArt.PAPER, HORIZONTAL_ALIGNMENT_LEFT, 6)
	y = _body(Vector2(x, y + 27), str(info.text) if foe.is_empty() else str(foe.line), w, 15, FrontArt.PAPER_WARM, HORIZONTAL_ALIGNMENT_LEFT, 4)
	var foot := r.end.y - 72.0
	if not foe.is_empty():
		y = _draw_strength(id, kind, x, y + 2.0, w, tint)
	# What it pays.
	var gives: Array = (GIVES[kind] as Array).duplicate()
	if FrontCampaign.is_battle(kind):
		gives.push_front(["coin", "%d gold for every hero" % FrontWar.PAY[kind] if not alone() else "%d gold" % FrontWar.PAY[kind]])
	if kind == S.BOSS and int(war().act) == FrontCampaign.ACTS.size() - 1:
		gives = [["crown", "The crown, and the end of the war"]]
	if y + 24.0 + gives.size() * 23.0 < foot + 6.0:
		y += 9.0
		FrontPlate.rule(self, Vector2(x + 4, y - 4), Vector2(x + w, y - 4), 0.7)
		_line(Vector2(x, y + 17), "If you win" if FrontCampaign.is_battle(kind) else "What it offers", w, 14, FrontArt.GOLD_BRIGHT)
		y += 38.0
		for g: Array in gives.map(_words):
			if y > foot + 4.0:
				break
			FrontArt.icon(self, g[0], Vector2(x + 9, y - 5), 8.0, tint)
			_line(Vector2(x + 26, y), g[1], w - 26, 15, FrontArt.PAPER)
			y += 23.0
	if y + 74.0 < foot + 6.0:
		_draw_next(id, x, foot - 58.0, w)
	_draw_go(id, Rect2(r.position.x + 14, r.end.y - 64, r.size.x - 28, 50))

## What the ways on from here lead to, by their medallions.
func _draw_next(id: int, x: float, y: float, w: float) -> void:
	var list: Array = _stops[id].next
	if list.is_empty():
		return
	FrontPlate.rule(self, Vector2(x + 4, y - 14), Vector2(x + w, y - 14), 0.7)
	_line(Vector2(x, y + 7), "Leads to", w, 14, FrontArt.GOLD_BRIGHT)
	var cw := w / list.size()
	for i in range(list.size()):
		var kind := int(_stops[list[i]].kind)
		var c := Vector2(x + 17.0 + i * cw, y + 34.0)
		_medallion("dish", c, 13.0 * 2.9, ENAMEL[kind])
		_medallion("ring_stop", c, 13.0 * 2.9, Color.WHITE)
		FrontArt.icon(self, str(FrontCampaign.STOPS[kind].icon), c, 8.0, Color("#fff2d2"))
		_line(c + Vector2(22, 5), str(FrontCampaign.STOPS[kind].name), cw - 42.0, 14, FrontArt.PAPER_WARM)

func _words(g: Array) -> Array:
	if not alone():
		return g
	return [g[0], {"Every hero upgrades a card": "Upgrade a card", "One of 3 relics, chosen together": "One of 3 relics", "Good or bad: you decide together": "Good or bad"}.get(g[1], g[1])]

func _draw_strength(id: int, kind: int, x: float, y: float, w: float, tint: Color) -> float:
	var n := maxi(1, who().size())
	var foe := FrontWar.size_up(kind, int(_stops[id].foe), int(war().act), n, int(war().grade), bool(war().warpath) and roads().has(id))
	var p := int(foe.power)
	if p >= 0:
		var what := FrontWarband.power_text(p, n) if p != FrontWarband.Power.CROWN else "Borrows the other Warlords' powers in turn"
		var need := FrontWarband.needed(FrontWar.need_for(int(foe.need), who().map(func(h: Dictionary) -> int: return int(h.faction))), war().relics)
		what += ". %d damage breaks it." % need
		var lines := FrontArt.wrap(FrontArt.body_font(), what, w - 54.0, 14)
		var box := Rect2(x - 7, y - 8, w + 14, 32.0 + lines.size() * 18.0)
		FrontPlate.plate(self, box, Color("#5e1f16"), FrontPlate.Rim.IRON, Color("#e0573c"))
		FrontArt.badge(self, FrontWarband.POWER_ICONS[p], box.position + Vector2(25, box.size.y * 0.5), 17.0, Color("#e0573c"), Color("#ffc4ae"))
		_line(box.position + Vector2(50, 21), "%s, every %d turns" % [FrontWarband.POWER_NAMES[p], FrontWarband.POWER_EVERY], w - 50, 15, Color("#ffb39a"))
		_body(box.position + Vector2(50, 39), what, w - 54.0, 14, FrontArt.PAPER)
		y = box.end.y + 20.0
		var last := int(foe.last)
		if last >= 0:
			_line(Vector2(x, y), "Last stand: %s" % (FrontWarband.POWER_NAMES[last] if last != FrontWarband.Power.CROWN else "all of their last powers"), w, 14, Color("#ffb39a"))
			y += 21.0
	var line := "%d cards, %d a turn" % [int(foe.hand), int(foe.plays)]
	if int(foe.edge) != 0:
		line += ", units %+d Power" % int(foe.edge)
	_line(Vector2(x, y), line, w, 14, tint)
	return y + 10.0

func _draw_go(id: int, r: Rect2) -> void:
	var k := roads().find(id)
	if k >= 0 and not travelling():
		var picked := my_vote() == k
		var many := people().size() > 1
		if picked:
			_glass(r, FrontArt.GOLD, FrontPlate.Rim.GOLD)
			var wait := waiting_for(voted)
			_line(r.position + Vector2(8, 31), wait if wait != "" else "This way", r.size.x - 16, 17, FrontArt.GOLD_BRIGHT, HORIZONTAL_ALIGNMENT_CENTER)
		else:
			_press_spot("march", r, "Vote for this way" if many else "Go this way", "", FrontPlate.BURNISHED, true, 20)
		return
	var s: Dictionary = _stops[id]
	var note := ""
	if (war().get("trail", []) as Array).has(id):
		note = "You are here" if id == here() else "Behind you"
	elif not _ahead([here()] if here() >= 0 else _first()).has(id):
		note = "No road leads there any more"
	else:
		var steps := int(s.layer) - (int(_stops[here()].layer) if here() >= 0 else -1)
		note = "The next stop" if steps == 1 else "%d stops ahead" % steps
	_line(r.position + Vector2(8, 31), note, r.size.x - 16, 16, DIM, HORIZONTAL_ALIGNMENT_CENTER)

func _draw_foot() -> void:
	var y := size.y - 40.0
	var room := size.x - PANEL
	if int(war().get("gold", -1)) >= 0 and not (war().get("deck", []) as Array).is_empty():
		_gold(Vector2(112, y + 4), int(war().gold), 22)
	if int(war().get("drops", 0)) > 0 and not looking:
		_press_spot("part", Rect2(room - 252, y - 20, 236, 40), "Send a card home", "", Color("#6b3f16"), true, 16)
	if not alone():
		var cw := minf(178.0, (room - 250.0 - (260.0 if int(war().get("drops", 0)) > 0 else 0.0)) / who().size())
		for i in range(who().size()):
			var h: Dictionary = who()[i]
			var at := Vector2(240.0 + i * cw, y)
			face(self, h, at, 17.0)
			_line(at + Vector2(24, -2), "You" if int(h.id) == Net.local_id else str(h.name), cw - 50, 14, FrontArt.PAPER)
			var line := "Follows you" if bool(h.bot) else ("Decided" if voted(h) else "Choosing" + ".".repeat(1 + int(_t * 2.0) % 3))
			if not looking:
				_line(at + Vector2(24, 14), line, cw - 50, 12, GOOD if voted(h) and not bool(h.bot) else DIM, HORIZONTAL_ALIGNMENT_LEFT, 2)
	elif not looking and roads().size() > 1 and _t > 1.0:
		_line(Vector2(240, y + 8), "Point at any stop to see where it leads", room - 260, 15, DIM)

## An act opens: its name over the darkened map, then it lifts.
func _draw_card(act: int, acts: Dictionary) -> void:
	var u := clampf((3.4 - card_t) / 0.5, 0.0, 1.0) * clampf(card_t / 0.6, 0.0, 1.0)
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.01, 0.015, 0.96 * u))
	var c := size * 0.5
	# Whoever rules this act looks out of the dark behind its name.
	var lords: Array = FrontCampaign.BOSSES[act]
	var side := minf(size.y * 0.92, size.x / lords.size())
	for i in range(lords.size()):
		var t := FrontArt.tex_card(int(FrontRun.RIVALS[lords[i]].face))
		if t != null:
			var r := Rect2(c.x + (i - (lords.size() - 1) * 0.5) * side - side * 0.5, c.y - side * 0.5, side, side)
			draw_texture_rect(t, r, false, Color(0.62, 0.56, 0.60, 0.50 * u))
			for k in range(2):
				var half := Rect2(r.position + Vector2(side * 0.5 * k, 0), Vector2(side * 0.5, side))
				_shade(half, Color(0.02, 0.01, 0.015, u * (1 - k)), Color(0.02, 0.01, 0.015, u * k), true)
	_shade(Rect2(0, c.y - side * 0.5, size.x, side * 0.25), Color(0.02, 0.01, 0.015, u), Color(0.02, 0.01, 0.015, 0.0))
	_shade(Rect2(0, c.y - side * 0.1, size.x, side * 0.6), Color(0.02, 0.01, 0.015, 0.0), Color(0.02, 0.01, 0.015, u))
	_glow(Rect2(c - Vector2(700, 260), Vector2(1400, 520)), Color(FrontArt.GOLD.darkened(0.35), 0.45 * u))
	var y := c.y - 40.0
	_text(Vector2(0, y - 62), "Act %d" % (act + 1), size.x, 28, Color(FrontArt.PAPER_WARM, u), HORIZONTAL_ALIGNMENT_CENTER, 6)
	_text(Vector2(0, y + 14), str(acts.name), size.x, 68, Color(FrontArt.GOLD_BRIGHT, u), HORIZONTAL_ALIGNMENT_CENTER, 14)
	FrontPlate.rule(self, Vector2(c.x + 16, y + 44), Vector2(c.x + 330 * u, y + 44), u)
	FrontPlate.rule(self, Vector2(c.x - 16, y + 44), Vector2(c.x - 330 * u, y + 44), u)
	var ly := y + 82.0
	for l in FrontArt.wrap(FrontArt.body_font(), str(acts.text), 640, 21):
		FrontArt.text(self, FrontArt.body_font(), Vector2(0, ly), l, HORIZONTAL_ALIGNMENT_CENTER, size.x, 21, Color(FrontArt.PAPER, u), 5)
		ly += 28.0
