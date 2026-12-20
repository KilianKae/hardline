class_name RaceTrackView
extends Node2D
## Draws a RaceTrack: ground, run-off, road, kerbs on the corners, edge
## lines, start line and grid, barriers, surface patches, boost pads and
## ramps, then scenery scattered outside the barriers (seeded by the track,
## so every peer sees the same circuit). Static layers are drawn once.
## The bridge of a figure eight sits on its own layer above the cars that
## pass underneath (`bridge_layer`); `deco_layer` (trees, roofs) above all.

const PALETTES := {
	"meadow": {"ground": "#5c9b46", "ground2": "#4e8a3b", "runoff": "#6eaa52", "runoff2": "#64a04a",
		"road": "#4d5058", "line": "#f2f2f2", "kerb_a": "#d8392b", "kerb_b": "#f5f5f5",
		"barrier": "#26282e", "barrier_b": "#e24a3a", "deco": "trees"},
	"desert": {"ground": "#d6ad66", "ground2": "#c99d58", "runoff": "#e3c184", "runoff2": "#dcb878",
		"road": "#6f6257", "line": "#f6e8c8", "kerb_a": "#c0392b", "kerb_b": "#f4e4c1",
		"barrier": "#9c6b34", "barrier_b": "#d9a74e", "deco": "cacti"},
	"snow": {"ground": "#e6eef6", "ground2": "#d6e2ee", "runoff": "#f6faff", "runoff2": "#eaf2fb",
		"road": "#646e7d", "line": "#ffffff", "kerb_a": "#2e7bd6", "kerb_b": "#ffffff",
		"barrier": "#ffffff", "barrier_b": "#9fc3e6", "deco": "pines"},
	"night": {"ground": "#1b1e28", "ground2": "#222634", "runoff": "#2c303d", "runoff2": "#30354a",
		"road": "#30333d", "line": "#ffd23a", "kerb_a": "#ff3fa4", "kerb_b": "#27e0ff",
		"barrier": "#4b4f5c", "barrier_b": "#27e0ff", "deco": "city"},
	"harbor": {"ground": "#2a76a6", "ground2": "#2f80b2", "runoff": "#c9b58a", "runoff2": "#bfa97c",
		"road": "#55585f", "line": "#f2f2f2", "kerb_a": "#f2c230", "kerb_b": "#2b2b2b",
		"barrier": "#8a5a32", "barrier_b": "#e8e0cc", "deco": "harbor"},
	"volcano": {"ground": "#2a201d", "ground2": "#33261f", "runoff": "#4b2c20", "runoff2": "#5a3222",
		"road": "#3b383e", "line": "#ff8a2a", "kerb_a": "#ff6a00", "kerb_b": "#2a2a2a",
		"barrier": "#1a1414", "barrier_b": "#ff6a00", "deco": "lava"},
}

const NOISE_SHADER := """
shader_type canvas_item;
uniform float amount = 0.07;
uniform float scale = 0.035;
varying vec2 world;
float h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float n(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), u.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), u.x), u.y);
}
void vertex() { world = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy; }
void fragment() {
	float v = n(world * scale) * 0.6 + n(world * scale * 4.0) * 0.3 + h(floor(world / 3.0)) * 0.1;
	COLOR.rgb *= 1.0 - amount + v * amount * 2.0;
}
"""

var track: RaceTrack
var pal: Dictionary
var ground_layer: Node2D
var road_layer: Node2D
var feature_layer: Node2D
var bridge_layer: Node2D
var deco_layer: Node2D
## Where scenery stands (other code keeps clear of it): [pos, radius].
var deco: Array = []
var _t := 0.0
var _anim: Node2D

static func color(p: Dictionary, key: String) -> Color:
	return Color(str(p.get(key, "#ff00ff")))

func setup(t: RaceTrack) -> RaceTrackView:
	track = t
	pal = PALETTES.get(t.theme, PALETTES.meadow)
	var mat := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = NOISE_SHADER
	mat.shader = sh
	ground_layer = _layer(-40, _draw_ground)
	ground_layer.material = mat
	road_layer = _layer(-35, _draw_road)
	road_layer.material = mat
	feature_layer = _layer(-30, _draw_features)
	_anim = _layer(-29, _draw_anim)
	bridge_layer = _layer(12, _draw_bridge)
	bridge_layer.material = mat
	_scatter()
	deco_layer = _layer(30, _draw_deco)
	return self

func _layer(z: int, drawer: Callable) -> Node2D:
	var n := Node2D.new()
	n.z_index = z
	n.z_as_relative = false
	n.draw.connect(drawer.bind(n))
	add_child(n)
	return n

func _process(delta: float) -> void:
	_t += delta
	if _anim != null:
		_anim.queue_redraw()

# --- Geometry helpers -------------------------------------------------------------

## Quad strip between lateral offsets d0 and d1 over samples [i0, i1).
func _band(n: Node2D, d0: float, d1: float, col: Color, i0 := 0, i1 := -1) -> void:
	var c := track.count
	if i1 < 0:
		i1 = c
	for i in range(i0, i1):
		var a := i % c
		var b := (i + 1) % c
		var pa := track.pts[a]
		var pb := track.pts[b]
		var ra := track.rights[a]
		var rb := track.rights[b]
		# A primitive quad is drawn as two triangles with no triangulation, so
		# a quad that folds over on the inside of a tight corner still draws.
		n.draw_primitive(PackedVector2Array([pa + ra * d0, pb + rb * d0, pb + rb * d1, pa + ra * d1]), PackedColorArray([col]), PackedVector2Array())

## A quad as two triangles: no triangulation, so one that folds over on
## the inside of a tight corner still draws (and draws no error).
func _quad(n: Node2D, pts: PackedVector2Array, col: Color) -> void:
	n.draw_primitive(pts, PackedColorArray([col]), PackedVector2Array())

func _edge(i: int, d: float) -> Vector2:
	var k := i % track.count
	return track.pts[k] + track.rights[k] * d

# --- Layers -------------------------------------------------------------------------

func _draw_ground(n: Node2D) -> void:
	var b := track.bounds.grow(2400.0)
	n.draw_rect(b, color(pal, "ground"))
	# Mown stripes / dunes / drifts: broad soft bands for scale and speed.
	var g2 := color(pal, "ground2")
	var x := b.position.x
	var k := 0
	while x < b.end.x:
		if k % 2 == 0:
			n.draw_rect(Rect2(x, b.position.y, 180.0, b.size.y), Color(g2, 0.45))
		x += 180.0
		k += 1
	var wall := track.hw + track.runoff
	var r2 := color(pal, "runoff2")
	_band(n, -wall - 10.0, wall + 10.0, color(pal, "runoff"))
	# Run-off stripes across the band every few samples (speed cue).
	for i in range(0, track.count, 4):
		if (i / 4) % 2 == 0:
			_band(n, track.hw, wall, r2, i, i + 2)
			_band(n, -wall, -track.hw, r2, i, i + 2)

func _draw_road(n: Node2D) -> void:
	var hw := track.hw
	var road := color(pal, "road")
	_band(n, -hw - 4.0, hw + 4.0, road.darkened(0.25))
	_band(n, -hw, hw, road)
	# Darker racing groove along the racing line.
	if not track.line.is_empty():
		for i in range(track.count):
			var a := i
			var b := (i + 1) % track.count
			var pa := track.pts[a] + track.rights[a] * track.line[a]
			var pb := track.pts[b] + track.rights[b] * track.line[b]
			n.draw_line(pa, pb, Color(0, 0, 0, 0.07), 46.0)
	# Edge lines, centre dashes on street themes.
	var line := color(pal, "line")
	var edge_w := 5.0
	for i in range(track.count):
		n.draw_line(_edge(i, -hw + 9.0), _edge(i + 1, -hw + 9.0), Color(line, 0.85), edge_w)
		n.draw_line(_edge(i, hw - 9.0), _edge(i + 1, hw - 9.0), Color(line, 0.85), edge_w)
	if track.theme in ["night", "harbor", "desert"]:
		for i in range(0, track.count, 4):
			n.draw_line(_edge(i, 0.0), _edge(i + 2, 0.0), Color(line, 0.6), 4.0)
	# Kerbs on corners: outside and inside edges where the road bends.
	var ka := color(pal, "kerb_a")
	var kb := color(pal, "kerb_b")
	for i in range(track.count):
		var cv := 0.0
		for o in range(-3, 4):
			cv = maxf(cv, absf(track.curv[(i + o + track.count) % track.count]))
		if cv < 0.0016:
			continue
		var col := ka if (i / 2) % 2 == 0 else kb
		var a := i
		var b := i + 1
		for side: float in [-1.0, 1.0]:
			var d0 := side * hw
			var d1 := side * (hw + 16.0)
			_quad(n, PackedVector2Array([_edge(a, d0), _edge(b, d0), _edge(b, d1), _edge(a, d1)]), col)
	# Barriers: a dark band with alternating blocks.
	var wall := hw + track.runoff
	var bar := color(pal, "barrier")
	var bar_b := color(pal, "barrier_b")
	for i in range(track.count):
		for side: float in [-1.0, 1.0]:
			var d0 := side * wall
			var d1 := side * (wall + 14.0)
			var col := bar_b if (i / 3) % 2 == 0 else bar
			_quad(n, PackedVector2Array([_edge(i, d0), _edge(i + 1, d0), _edge(i + 1, d1), _edge(i, d1)]), col)
			n.draw_line(_edge(i, side * (wall + 15.0)), _edge(i + 1, side * (wall + 15.0)), Color(0, 0, 0, 0.35), 4.0)
	# Start line: a chequered strip across the road, grid boxes behind it.
	var cells := 12
	for row in range(2):
		for k in range(cells):
			var d0 := lerpf(-hw, hw, float(k) / cells)
			var d1 := lerpf(-hw, hw, float(k + 1) / cells)
			var s0 := row * 14.0
			var col := Color.WHITE if (k + row) % 2 == 0 else Color(0.08, 0.08, 0.1)
			n.draw_colored_polygon(PackedVector2Array([track.at(s0, d0), track.at(s0, d1), track.at(s0 + 14.0, d1), track.at(s0 + 14.0, d0)]), col)
	for slot in range(8):
		var g: Array = track.grid(slot)
		var p: Vector2 = g[0]
		var f := Vector2.from_angle(float(g[1]))
		var r := Vector2(-f.y, f.x)
		var lw := Color(line, 0.7)
		n.draw_line(p + f * 30.0 - r * 18.0, p + f * 30.0 + r * 18.0, lw, 3.0)
		n.draw_line(p + f * 30.0 - r * 18.0, p - f * 10.0 - r * 18.0, lw, 3.0)
		n.draw_line(p + f * 30.0 + r * 18.0, p - f * 10.0 + r * 18.0, lw, 3.0)

func _feature_quad(s: float, flen: float, d0: float, d1: float) -> PackedVector2Array:
	return PackedVector2Array([track.at(s, d0), track.at(s, d1), track.at(s + flen, d1), track.at(s + flen, d0)])

func _draw_features(n: Node2D) -> void:
	for p: Array in track.patches:
		var s0: float = p[0]
		var s1: float = p[1]
		var d0: float = p[2]
		var d1: float = p[3]
		var col := Color("#bfe6ff") if p[4] == CarPhysics.Surface.ICE else (Color("#101014") if p[4] == CarPhysics.Surface.OIL else Color("#6b4a2b"))
		# A blob: overlapping ellipses inside the rectangle.
		var rng := RandomNumberGenerator.new()
		rng.seed = int(s0 * 13.0)
		var blobs := int(maxf(3.0, (s1 - s0) / 30.0))
		for k in range(blobs):
			var s := lerpf(s0 + 20.0, s1 - 20.0, (k + 0.5) / blobs)
			var d := rng.randf_range(d0 + 20.0, d1 - 20.0)
			var r := rng.randf_range(22.0, 36.0) * minf(1.6, (d1 - d0) / 60.0)
			n.draw_circle(track.at(s, d), r, Color(col, 0.85))
		if p[4] == CarPhysics.Surface.ICE:
			for k in range(blobs):
				var s := lerpf(s0, s1, (k + 0.3) / blobs)
				n.draw_line(track.at(s, d0 + 25.0), track.at(s + 20.0, d0 + 45.0), Color(1, 1, 1, 0.7), 3.0)
		elif p[4] == CarPhysics.Surface.OIL:
			n.draw_circle(track.at((s0 + s1) * 0.5, (d0 + d1) * 0.5 - 8.0), 8.0, Color(0.5, 0.4, 0.9, 0.5))
	for j: Array in track.jumps:
		var s: float = j[0]
		var flen: float = j[1] - j[0]
		n.draw_colored_polygon(_feature_quad(s - 30.0, 30.0 + flen, -track.hw, track.hw), Color(0, 0, 0, 0.35))
		var stripes := 8
		for k in range(stripes):
			var d0 := lerpf(-track.hw, track.hw, float(k) / stripes)
			var d1 := lerpf(-track.hw, track.hw, float(k + 1) / stripes)
			n.draw_colored_polygon(_feature_quad(s, flen, d0, d1), Color("#f2c230") if k % 2 == 0 else Color("#222"))
		n.draw_colored_polygon(_feature_quad(s - 30.0, 30.0, -track.hw, track.hw), Color("#8a8f99"))
	for b: Array in track.boost_pads:
		n.draw_colored_polygon(_feature_quad(b[0], b[1] - b[0], b[2], b[3]), Color("#1d2433"))

## Boost pad chevrons scroll forward.
func _draw_anim(n: Node2D) -> void:
	for b: Array in track.boost_pads:
		var s0: float = b[0]
		var flen: float = b[1] - b[0]
		var dm: float = (b[2] + b[3]) * 0.5
		var hwid: float = (b[3] - b[2]) * 0.5 - 6.0
		for k in range(3):
			var ph := fmod(_t * 1.6 + k / 3.0, 1.0)
			var s := s0 + 6.0 + ph * (flen - 26.0)
			var a := 0.35 + 0.65 * sin(ph * PI)
			var col := Color(0.3, 0.95, 1.0, a)
			var tip := track.at(s + 20.0, dm)
			n.draw_polyline(PackedVector2Array([track.at(s, dm - hwid), tip, track.at(s, dm + hwid)]), col, 7.0)

func _draw_bridge(n: Node2D) -> void:
	for b: Array in track.bridges:
		var i0 := track.index_at(b[0])
		var i1 := track.index_at(b[1])
		if i1 < i0:
			i1 += track.count
		var hw := track.hw
		var wall := hw + 26.0
		# Shadow on the road below, then deck, railings and markings.
		for i in range(i0, i1):
			var off := Vector2(16, 22)
			n.draw_colored_polygon(PackedVector2Array([_edge(i, -wall) + off, _edge(i + 1, -wall) + off,
				_edge(i + 1, wall) + off, _edge(i, wall) + off]), Color(0, 0, 0, 0.35))
		_band(n, -wall, wall, Color("#3d4250"), i0, i1)
		_band(n, -hw, hw, color(pal, "road").lightened(0.05), i0, i1)
		for i in range(i0, i1):
			n.draw_line(_edge(i, -hw + 9.0), _edge(i + 1, -hw + 9.0), color(pal, "line"), 5.0)
			n.draw_line(_edge(i, hw - 9.0), _edge(i + 1, hw - 9.0), color(pal, "line"), 5.0)
			n.draw_line(_edge(i, -wall), _edge(i + 1, -wall), color(pal, "barrier_b"), 8.0)
			n.draw_line(_edge(i, wall), _edge(i + 1, wall), color(pal, "barrier_b"), 8.0)
			if i % 3 == 0:
				n.draw_circle(_edge(i, -wall), 7.0, Color("#cfd6e3"))
				n.draw_circle(_edge(i, wall), 7.0, Color("#cfd6e3"))

# --- Scenery ---------------------------------------------------------------------

## Distance from p to the nearest centreline sample (coarse, every 2nd).
func _clearance(p: Vector2) -> float:
	var best := INF
	for i in range(0, track.count, 2):
		best = minf(best, track.pts[i].distance_squared_to(p))
	return sqrt(best)

func _scatter() -> void:
	deco.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = track.seed + 991
	var b := track.bounds.grow(900.0)
	var wall := track.hw + track.runoff + 40.0
	var tries := int(b.get_area() / 52000.0)
	for _i in range(tries):
		var p := Vector2(rng.randf_range(b.position.x, b.end.x), rng.randf_range(b.position.y, b.end.y))
		var r := rng.randf_range(26.0, 60.0)
		var clear := _clearance(p)
		if clear < wall + r:
			continue
		# Denser near the track, sparse far away.
		if clear > wall + 900.0 and rng.randf() < 0.6:
			continue
		var ok := true
		for e: Array in deco:
			if (e[0] as Vector2).distance_to(p) < (float(e[1]) + r) * 0.9:
				ok = false
				break
		if ok:
			deco.append([p, r, rng.randi() % 4, rng.randf()])
	# Tyre stacks on the outside of the sharpest corners.
	for i in range(0, track.count, 6):
		if absf(track.curv[i]) > 0.0028:
			var side := -signf(track.curv[i])
			var p := _edge(i, side * (track.hw + track.runoff + 34.0))
			deco.append([p, 18.0, -1, 0.0])

func _draw_deco(n: Node2D) -> void:
	var kind := str(pal.get("deco", "trees"))
	for e: Array in deco:
		var p: Vector2 = e[0]
		var r: float = e[1]
		var v: int = e[2]
		var f: float = e[3]
		if v < 0:
			_tyres(n, p)
			continue
		match kind:
			"trees": _tree(n, p, r, f, Color("#2f6b2a"), Color("#3f8a36"))
			"pines": _pine(n, p, r, f)
			"cacti": _desert_thing(n, p, r, v, f)
			"city": _building(n, p, r, v, f)
			"harbor": _harbor_thing(n, p, r, v, f)
			"lava": _lava_thing(n, p, r, v, f)

func _tyres(n: Node2D, p: Vector2) -> void:
	for k in range(3):
		var q := p + Vector2(k * 14.0 - 14.0, (k % 2) * 6.0)
		n.draw_circle(q + Vector2(3, 4), 9.0, Color(0, 0, 0, 0.3))
		n.draw_circle(q, 9.0, Color("#1e1e22"))
		n.draw_circle(q, 4.0, Color("#3a3a40"))

func _tree(n: Node2D, p: Vector2, r: float, f: float, dark: Color, light: Color) -> void:
	n.draw_circle(p + Vector2(r * 0.35, r * 0.45), r, Color(0, 0, 0, 0.25))
	n.draw_circle(p, r, dark)
	n.draw_circle(p + Vector2(-r * 0.25, -r * 0.25), r * 0.7, light)
	n.draw_circle(p + Vector2(-r * 0.4, -r * 0.4), r * 0.3, light.lightened(0.15 + f * 0.1))

func _pine(n: Node2D, p: Vector2, r: float, f: float) -> void:
	# A conifer from above: stacked rings of needle points (many, short, so
	# it reads as a fir and not a flower), darkest at the rim, with snow
	# lying on the sunny upper-left side.
	n.draw_circle(p + Vector2(r * 0.4, r * 0.5), r * 0.95, Color(0.2, 0.3, 0.45, 0.24))
	var greens := [Color("#1c4230"), Color("#245539"), Color("#2f6a46")]
	for k in range(3):
		var rr := r * (1.0 - k * 0.27)
		var spikes := 14 - k * 2
		var twist := f * TAU + k * 0.4
		var pts := PackedVector2Array()
		for j in range(spikes * 2):
			var a := twist + TAU * j / (spikes * 2.0)
			pts.append(p + Vector2.from_angle(a) * (rr if j % 2 == 0 else rr * 0.8))
		n.draw_colored_polygon(pts, greens[k])
	for k in range(3):
		var q := p + Vector2.from_angle(PI * 1.25 + (k - 1) * 0.7) * r * (0.32 + 0.1 * k)
		n.draw_circle(q, r * (0.2 - 0.04 * k), Color(0.95, 0.97, 1.0, 0.9))

func _desert_thing(n: Node2D, p: Vector2, r: float, v: int, _f: float) -> void:
	if v < 2:
		# Cactus seen from above: a ribbed disc with arms.
		n.draw_circle(p + Vector2(6, 8), r * 0.5, Color(0, 0, 0, 0.2))
		n.draw_circle(p, r * 0.45, Color("#4f8a3c"))
		n.draw_circle(p + Vector2(r * 0.5, 0), r * 0.22, Color("#5c9b46"))
		n.draw_circle(p - Vector2(0, r * 0.5), r * 0.2, Color("#5c9b46"))
		n.draw_circle(p, r * 0.2, Color("#6fb055"))
	else:
		# Rock.
		n.draw_circle(p + Vector2(r * 0.3, r * 0.35), r * 0.8, Color(0, 0, 0, 0.2))
		n.draw_circle(p, r * 0.8, Color("#a8794a"))
		n.draw_circle(p + Vector2(-r * 0.2, -r * 0.25), r * 0.5, Color("#c08f5c"))

func _building(n: Node2D, p: Vector2, r: float, v: int, f: float) -> void:
	var size := Vector2(r * 2.2, r * (1.6 + f))
	var rect := Rect2(p - size * 0.5, size)
	n.draw_rect(Rect2(rect.position + Vector2(18, 22), rect.size), Color(0, 0, 0, 0.45))
	var roof: Color = [Color("#2b3042"), Color("#33283f"), Color("#24343b"), Color("#3a3328")][v]
	n.draw_rect(rect, roof)
	n.draw_rect(rect, Color(1, 1, 1, 0.08), false, 3.0)
	var neon: Color = [Color("#ff3fa4"), Color("#27e0ff"), Color("#ffd23a"), Color("#8a5cff")][(v + int(f * 10.0)) % 4]
	n.draw_line(rect.position + Vector2(6, 6), rect.position + Vector2(rect.size.x - 6, 6), neon, 3.0)
	# Rooftop units.
	n.draw_rect(Rect2(rect.get_center() - Vector2(10, 8), Vector2(20, 16)), roof.lightened(0.15))

func _harbor_thing(n: Node2D, p: Vector2, r: float, v: int, f: float) -> void:
	if v < 2:
		# Containers in stacks.
		var cols := [Color("#d0453a"), Color("#2f6fb8"), Color("#e0a33a"), Color("#3a9a6a")]
		var size := Vector2(r * 2.4, r * 0.9)
		var rect := Rect2(p - size * 0.5, size)
		n.draw_rect(Rect2(rect.position + Vector2(10, 12), size), Color(0, 0, 0, 0.3))
		n.draw_rect(rect, cols[int(f * 4.0) % 4])
		for k in range(1, 6):
			var x := rect.position.x + rect.size.x * k / 6.0
			n.draw_line(Vector2(x, rect.position.y), Vector2(x, rect.end.y), Color(0, 0, 0, 0.18), 2.0)
	elif v == 2:
		# A little boat on the water.
		var a := f * TAU
		var fw := Vector2.from_angle(a)
		var rt := Vector2(-fw.y, fw.x)
		var hull := PackedVector2Array([p + fw * r, p + rt * r * 0.4 - fw * r * 0.6, p - fw * r * 0.8, p - rt * r * 0.4 - fw * r * 0.6])
		n.draw_colored_polygon(hull, Color("#f2f2f2"))
		n.draw_circle(p - fw * r * 0.2, r * 0.22, Color("#c94a3a"))
	else:
		# Wave caps.
		for k in range(3):
			n.draw_arc(p + Vector2(k * 18.0, k * 7.0), r * 0.4, PI * 1.1, PI * 1.9, 8, Color(1, 1, 1, 0.35), 3.0)

func _lava_thing(n: Node2D, p: Vector2, r: float, v: int, f: float) -> void:
	if v < 2:
		var glow := 0.75 + 0.25 * sin(f * 10.0)
		n.draw_circle(p, r * 1.2, Color(1.0, 0.35, 0.05, 0.18))
		n.draw_circle(p, r * 0.85, Color(1.0, 0.42, 0.06) * glow)
		n.draw_circle(p + Vector2(-r * 0.2, -r * 0.1), r * 0.45, Color(1.0, 0.78, 0.25))
	else:
		n.draw_circle(p + Vector2(8, 10), r * 0.7, Color(0, 0, 0, 0.35))
		n.draw_circle(p, r * 0.7, Color("#1a1412"))
		n.draw_circle(p + Vector2(-r * 0.2, -r * 0.2), r * 0.35, Color("#2e2420"))
