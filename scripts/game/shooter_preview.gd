extends Control
## Hardline's start screen card picture: a live miniature foundry arena room
## with perimeter and cover walls, directional shadows, overhead lamp pools,
## combatants weaving around cover, muzzle flashes, and dashed bullet trails.
## Same interface as GamePreview: setup(game), `hot`; as GamePreview's child
## it reads `hot` from its parent.

const FLOOR_BG := Color("#171c26")
const WALL_FILL := Color("#3a4252")
const WALL_RIM := Color("#79839a")
const LOW_FILL := Color("#3c4351")
const LOW_RIM := Color("#76809a")
const PLAYERS := [Color("#ff5a4a"), Color("#4aa8ff"), Color("#5ee06a")]

var game := {}
var color := Color.WHITE
var hot := false
var _t := 0.0

func setup(g: Dictionary) -> void:
	game = g
	color = Color(str(g.get("color", "#ff5a4a")))

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	var parent_hot: bool = get_parent().get("hot") == true if get_parent() != null else false
	_t += delta * (1.0 if hot or parent_hot else 0.55)
	queue_redraw()

func _draw() -> void:
	var s := size
	if s.x <= 0.0 or s.y <= 0.0:
		return
	# Foundry floor base and plate grid.
	draw_rect(Rect2(Vector2.ZERO, s), FLOOR_BG)
	var step := maxf(18.0, minf(s.x, s.y) * 0.14)
	var x := 0.0
	while x < s.x:
		draw_line(Vector2(x, 0), Vector2(x, s.y), Color(1, 1, 1, 0.045), 1.0)
		x += step
	var y := 0.0
	while y < s.y:
		draw_line(Vector2(0, y), Vector2(s.x, y), Color(1, 1, 1, 0.045), 1.0)
		y += step
	# Subtle floor grime breakup.
	draw_circle(Vector2(s.x * 0.28, s.y * 0.68), 16.0, Color(0, 0, 0, 0.14))
	draw_circle(Vector2(s.x * 0.74, s.y * 0.34), 14.0, Color(0, 0, 0, 0.12))
	# Warm overhead lamp pools.
	draw_circle(Vector2(s.x * 0.25, s.y * 0.32), s.y * 0.34, Color(1.0, 0.78, 0.45, 0.055))
	draw_circle(Vector2(s.x * 0.75, s.y * 0.68), s.y * 0.34, Color(0.45, 0.78, 1.0, 0.05))
	# Glowing power-up pad in the centre lane.
	var pad := Vector2(s.x * 0.5, s.y * 0.52)
	var pulse := 0.5 + 0.5 * sin(_t * 4.5)
	draw_circle(pad, 13.0, Color(1.0, 0.42, 0.24, 0.08 + 0.07 * pulse))
	draw_arc(pad, 9.0, 0.0, TAU, 20, Color(1.0, 0.55, 0.28, 0.45 + 0.25 * pulse), 1.5)
	# Perimeter walls + interior cover pillars (with directional shadows).
	var bw := 7.0
	var walls: Array[Rect2] = [
		Rect2(0, 0, s.x, bw),
		Rect2(0, s.y - bw, s.x, bw),
		Rect2(0, 0, bw, s.y),
		Rect2(s.x - bw, 0, bw, s.y),
		Rect2(s.x * 0.24, s.y * 0.22, s.x * 0.13, s.y * 0.18),
		Rect2(s.x * 0.65, s.y * 0.58, s.x * 0.14, s.y * 0.18),
	]
	for w: Rect2 in walls:
		draw_rect(Rect2(w.position + Vector2(4, 5), w.size), Color(0, 0, 0, 0.42))
	for w: Rect2 in walls:
		draw_rect(w, WALL_FILL)
		draw_rect(w, WALL_RIM, false, 1.5)
	# Low cover barrier near bottom-left with amber hazard end-caps.
	var low := Rect2(s.x * 0.42, s.y * 0.74, s.x * 0.16, 10.0)
	draw_rect(Rect2(low.position + Vector2(2.5, 3.5), low.size), Color(0, 0, 0, 0.36))
	draw_rect(low, LOW_FILL)
	draw_rect(Rect2(low.position, Vector2(5.0, low.size.y)), Color(0.86, 0.66, 0.2))
	draw_rect(Rect2(Vector2(low.end.x - 5.0, low.position.y), Vector2(5.0, low.size.y)), Color(0.86, 0.66, 0.2))
	draw_rect(low, LOW_RIM, false, 1.2)
	# Combatant patrol orbits clear of the pillars.
	var pos: Array[Vector2] = [
		Vector2(s.x * (0.18 + 0.08 * sin(_t * 1.15)), s.y * (0.58 + 0.18 * cos(_t * 0.92))),
		Vector2(s.x * (0.78 + 0.09 * cos(_t * 1.05 + 1.2)), s.y * (0.28 + 0.14 * sin(_t * 1.25))),
		Vector2(s.x * (0.50 + 0.18 * sin(_t * 0.85 + 2.4)), s.y * (0.26 + 0.11 * cos(_t * 1.35))),
	]
	var aims: Array[Vector2] = []
	for i in range(3):
		var target := pos[(i + 1) % 3]
		aims.append((target - pos[i]).normalized())
	# Gunfire: muzzle flash + dashed bullet trails + impact spark.
	for i in range(3):
		var j := (i + 1) % 3
		var phase := fmod(_t * 1.45 + i * 0.34, 1.0)
		var dir := aims[i]
		var muzzle := pos[i] + dir * 12.0
		var hit_pos := pos[j] - dir * 8.0
		if phase < 0.09:
			# Muzzle flash glow and cross-star.
			var fk := 1.0 - phase / 0.09
			draw_circle(muzzle, 6.5 * fk, Color(1.0, 0.82, 0.35, 0.55 * fk))
			draw_circle(muzzle, 3.0 * fk, Color(1.0, 0.98, 0.88, 0.95 * fk))
			var side := Vector2(-dir.y, dir.x)
			draw_line(muzzle - dir * 2.0, muzzle + dir * (11.0 * fk), Color(1.0, 0.95, 0.75, 0.9 * fk), 2.0)
			draw_line(muzzle - side * (5.5 * fk), muzzle + side * (5.5 * fk), Color(1.0, 0.85, 0.45, 0.85 * fk), 1.5)
		if phase < 0.30:
			# Dashed tracer streak traveling toward the target.
			var u := clampf(phase / 0.24, 0.0, 1.0)
			var dist := muzzle.distance_to(hit_pos)
			var head_d := dist * u
			var tail_d := maxf(0.0, head_d - minf(dist * 0.58, 56.0))
			var seg_len := 7.0
			var gap_len := 4.5
			var d := tail_d
			var fade := 1.0 - clampf((phase - 0.18) / 0.12, 0.0, 1.0)
			while d < head_d:
				var seg_end := minf(head_d, d + seg_len)
				var frac := (seg_end - tail_d) / maxf(head_d - tail_d, 1.0)
				var col := Color(1.0, 0.94, 0.68, (0.25 + 0.7 * frac) * fade)
				draw_line(muzzle + dir * d, muzzle + dir * seg_end, col, 1.8, true)
				d += seg_len + gap_len
		if phase >= 0.22 and phase < 0.36:
			# Small impact spark at target.
			var sk := 1.0 - (phase - 0.22) / 0.14
			for k in range(3):
				var ang := (-dir).angle() + (k - 1) * 0.65
				draw_line(hit_pos, hit_pos + Vector2.from_angle(ang) * (7.0 * sk), Color(1.0, 0.85, 0.45, 0.85 * sk), 1.4)
	# Combatants: shadow, coloured body, shoulder highlight and gun barrel.
	for i in range(3):
		var p := pos[i]
		var dir := aims[i]
		draw_circle(p + Vector2(2.5, 3.5), 7.5, Color(0, 0, 0, 0.4))
		draw_circle(p, 7.5, PLAYERS[i])
		draw_arc(p, 7.5, 0.0, TAU, 18, Color(1, 1, 1, 0.25), 1.2)
		draw_line(p + dir * 2.0, p + dir * 13.0, Color(0.14, 0.15, 0.2), 3.6)
		draw_line(p + dir * 3.0, p + dir * 12.0, Color(0.62, 0.66, 0.74), 1.4)
	# Soft vignette edge.
	draw_rect(Rect2(0, s.y - 14, s.x, 14), Color(0, 0, 0, 0.2))
	draw_rect(Rect2(Vector2.ZERO, s), Color(0, 0, 0, 0.35), false, 2.0)
