extends Control
## Dropline's start-screen card picture (`preview` in Games.LIST): an animated
## downhill marble course descending into sunlit sky haze with contrasting
## edge-trim slabs, a glowing speed-pad chevron strip, a spinning sweeper bar,
## a checkpoint arch, and colorful marbles rolling and hopping with ground shadows.

const BALL_COLORS := [Color("#ff5a4a"), Color("#3ae0d8"), Color("#ffc93a")]

var game := {}
var color := Color("#5ee06a")
var hot := false
var _t := 0.0

func setup(g: Dictionary) -> void:
	game = g
	color = Color(str(g.get("color", "#5ee06a")))

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	var p := get_parent()
	var lit := hot or (p != null and bool(p.get("hot")))
	_t += delta * (1.3 if lit else 0.75)
	queue_redraw()

func _draw() -> void:
	var w := size.x
	var h := size.y
	# Sky-to-horizon sunlit gradient.
	draw_rect(Rect2(0, 0, w, h), Color("#7aa6c9"))
	draw_rect(Rect2(0, 0, w, h * 0.55), Color("#8fd0ff"))
	draw_rect(Rect2(0, h * 0.42, w, h * 0.28), Color("#ffe2b0", 0.35))
	# Perspective downhill course slabs receding into the haze.
	var slabs := 8
	var scroll := fmod(_t * 1.4, 1.0)
	for i in range(slabs - 1, -1, -1):
		var u0 := (float(i) - scroll) / float(slabs)
		var u1 := (float(i + 1) - scroll) / float(slabs)
		if u1 <= 0.02:
			continue
		u0 = maxf(0.02, u0)
		var y0 := h * (0.28 + 0.72 * pow(u0, 1.35))
		var y1 := h * (0.28 + 0.72 * pow(u1, 1.35))
		var cx0 := w * (0.5 + 0.14 * sin(u0 * 3.8 + _t * 0.35))
		var cx1 := w * (0.5 + 0.14 * sin(u1 * 3.8 + _t * 0.35))
		var hw0 := w * (0.07 + 0.28 * pow(u0, 1.15))
		var hw1 := w * (0.07 + 0.28 * pow(u1, 1.15))
		var is_boost := (i + int(_t * 1.4)) % 4 == 2
		var slab_col := Color("#8cc26a") if (i + int(_t * 1.4)) % 2 == 0 else Color("#7db55c")
		if is_boost:
			slab_col = Color("#4a6e38")
		# Support column under slab.
		draw_rect(Rect2(cx1 - hw1 * 0.14, y1, hw1 * 0.28, h - y1), Color("#6f5a44", 0.55))
		# Slab top quad.
		var pts := PackedVector2Array([
			Vector2(cx0 - hw0, y0), Vector2(cx0 + hw0, y0),
			Vector2(cx1 + hw1, y1), Vector2(cx1 - hw1, y1),
		])
		draw_colored_polygon(pts, slab_col)
		# Contrasting edge-trim strips on both sides.
		var trim := Color("#f7e3a1")
		draw_line(pts[0], pts[3], trim, maxf(1.5, 3.5 * u1), true)
		draw_line(pts[1], pts[2], trim, maxf(1.5, 3.5 * u1), true)
		# Speed-pad chevron on boost slabs.
		if is_boost:
			var ym := (y0 + y1) * 0.5
			var cxm := (cx0 + cx1) * 0.5
			var hwm := (hw0 + hw1) * 0.42
			var cpts := PackedVector2Array([
				Vector2(cxm - hwm, ym - (y1 - y0) * 0.18),
				Vector2(cxm, ym + (y1 - y0) * 0.22),
				Vector2(cxm + hwm, ym - (y1 - y0) * 0.18),
			])
			draw_polyline(cpts, Color("#ffc93a"), maxf(2.0, 4.0 * u1), true)
	# Checkpoint arch near the upper third.
	var au := 0.36
	var ay := h * (0.28 + 0.72 * pow(au, 1.35))
	var acx := w * (0.5 + 0.14 * sin(au * 3.8 + _t * 0.35))
	var ahw := w * (0.07 + 0.28 * pow(au, 1.15))
	var ah := h * 0.16
	draw_line(Vector2(acx - ahw, ay), Vector2(acx - ahw, ay - ah), Color("#f2f4f7"), 3.0)
	draw_line(Vector2(acx + ahw, ay), Vector2(acx + ahw, ay - ah), Color("#f2f4f7"), 3.0)
	draw_rect(Rect2(acx - ahw - 2.0, ay - ah - 6.0, ahw * 2.0 + 4.0, 7.0), Color("#ffc93a"))
	# Three racing marbles with ground-projected contact shadow discs (lead marble hops!).
	for k in range(3):
		var u := 0.48 + float(k) * 0.17 + 0.03 * sin(_t * 2.1 + k * 2.0)
		var gy := h * (0.28 + 0.72 * pow(u, 1.35))
		var cx := w * (0.5 + 0.14 * sin(u * 3.8 + _t * 0.35))
		var hw := w * (0.07 + 0.28 * pow(u, 1.15))
		var lane := (float(k) - 1.0) * 0.42 + 0.18 * sin(_t * (1.9 + k * 0.4) + k)
		var px := cx + lane * hw
		var hop := maxf(0.0, sin(_t * 3.2 + k * 2.3) - 0.35) * 1.54
		var lift := hop * (h * 0.11) * u
		var r := (6.5 + 10.5 * u) * minf(w, h) / 180.0
		# Ground contact shadow disc (shrinks and softens while airborne).
		var sr := r * (1.15 - 0.4 * hop)
		draw_circle(Vector2(px, gy + r * 0.2), sr, Color(0, 0, 0, 0.42 * (1.0 - 0.55 * hop)))
		# Marble body, swirl highlight, and rim.
		var p := Vector2(px, gy - r * 0.75 - lift)
		var col: Color = BALL_COLORS[k]
		draw_circle(p, r + 1.2, Color(0.08, 0.09, 0.12, 0.7))
		draw_circle(p, r, col)
		draw_arc(p, r * 0.62, _t * 3.5 + k, _t * 3.5 + k + PI * 0.85, 12, Color(1, 1, 1, 0.65), maxf(1.5, r * 0.22), true)
		draw_circle(p - Vector2(r * 0.32, r * 0.35), r * 0.28, Color(1, 1, 1, 0.85))
