extends Control
## Teeterline's start-screen card picture (`preview` in Games.LIST): blocks
## drop one by one onto a stone plinth under a sunset, the tower sways, the
## gold ribbon lights up when the top passes it, then the top block teeters
## and tumbles off. Loops every LOOP seconds. Drawn from code, no assets.

const LOOP := 8.0
const DROP := 0.62  # seconds per block
const FALL := 0.38  # of those, the fall itself
const RIBBON_ROW := 6.0
const SKY_TOP := Color("#2a1f4f")
const SKY_LOW := Color("#f0906a")
const GOLD := Color("#ffc94a")
const STONE := Color("#6d6a7a")
## Blocks in drop order: colour index, cells (column 0-6, row up from the plinth).
const BLOCKS := [
	[0, [Vector2(0, 0), Vector2(1, 0), Vector2(2, 0), Vector2(3, 0)]],
	[1, [Vector2(4, 0), Vector2(5, 0), Vector2(4, 1), Vector2(5, 1)]],
	[2, [Vector2(0, 1), Vector2(1, 1), Vector2(2, 1), Vector2(1, 2)]],
	[6, [Vector2(2, 2), Vector2(3, 2), Vector2(4, 2), Vector2(4, 3)]],
	[3, [Vector2(0, 2), Vector2(0, 3), Vector2(1, 3), Vector2(1, 4)]],
	[4, [Vector2(2, 3), Vector2(3, 3), Vector2(3, 4), Vector2(4, 4)]],
	[5, [Vector2(2, 5), Vector2(3, 5), Vector2(4, 5), Vector2(2, 6)]],
	[1, [Vector2(3, 6), Vector2(4, 6), Vector2(3, 7), Vector2(4, 7)]],
]
const COLORS := [Color("#4fc3e8"), Color("#f2c14e"), Color("#b07be6"), Color("#6fd36f"),
	Color("#ef6461"), Color("#f39a4a"), Color("#5b7fe0")]

var _t := 0.0

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	var hot: bool = get_parent() != null and bool(get_parent().get("hot"))
	_t += delta * (1.0 if hot else 0.6)
	queue_redraw()

func _draw() -> void:
	var s := size
	if s.y < 8.0:
		return
	var u := fmod(_t, LOOP)
	# Sky, sun and a couple of clouds.
	for i in range(8):
		var k := float(i) / 8.0
		draw_rect(Rect2(0, s.y * k, s.x, s.y / 8.0 + 1.0), SKY_TOP.lerp(SKY_LOW, k * k))
	draw_circle(Vector2(s.x * 0.8, s.y * 0.72), s.y * 0.16, Color("#ffe0a8", 0.9))
	for c in [Vector2(0.18, 0.3), Vector2(0.27, 0.27), Vector2(0.7, 0.42), Vector2(0.78, 0.4)]:
		var drift := fmod(_t * 4.0, s.x * 0.2)
		draw_circle(Vector2(c.x * s.x + drift, c.y * s.y), s.y * 0.07, Color(1, 1, 1, 0.12))
	var cell := s.y / 9.8
	var plinth_w := 7.0 * cell
	var base := Vector2(s.x * 0.4 - plinth_w * 0.5, s.y - cell * 1.1)  # plinth top-left
	# Ribbon (lit while the tower stands over it).
	var placed := mini(BLOCKS.size(), int(u / DROP))
	var over := placed >= BLOCKS.size()
	var lit := 0.0
	if over and u < BLOCKS.size() * DROP + 1.6:
		lit = 0.5 + 0.5 * sin(u * 14.0)
	var ry := base.y - RIBBON_ROW * cell
	var seg := cell * 0.7
	var x := 0.0
	var i := 0
	while x < s.x:
		var col := GOLD.lerp(Color.WHITE, lit * 0.6) if i % 2 == 0 else Color(0.15, 0.1, 0.2)
		draw_rect(Rect2(x, ry - cell * 0.12, minf(seg, s.x - x), cell * 0.24), Color(col, 0.9))
		x += seg
		i += 1
	# The tower sways a touch about the plinth's middle.
	var pivot := base + Vector2(plinth_w * 0.5, 0)
	var sway := sin(_t * 2.3) * 0.02 * float(placed) / BLOCKS.size()
	draw_set_transform(pivot, sway, Vector2.ONE)
	for b in range(BLOCKS.size()):
		var drop_at := b * DROP
		if u < drop_at:
			break
		var col: Color = COLORS[int(BLOCKS[b][0])]
		var off := Vector2.ZERO
		var rot := 0.0
		var land := clampf((u - drop_at) / FALL, 0.0, 1.0)
		off.y = -(1.0 - land * land) * cell * 7.0
		# The last block teeters, then tumbles off to the right.
		var tip_at := BLOCKS.size() * DROP + 2.0
		if b == BLOCKS.size() - 1 and u > tip_at:
			var k := u - tip_at
			rot = minf(k * k * 6.0, 2.6) + sin(k * 30.0) * 0.04 * maxf(0.0, 0.4 - k)
			off += Vector2(k * k * cell * 8.0, k * k * k * cell * 30.0)
		_block(BLOCKS[b][1], col, cell, -pivot + base, off, rot)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# Plinth: stone courses.
	draw_rect(Rect2(base, Vector2(plinth_w, s.y - base.y)), STONE)
	for row in range(2):
		var y := base.y + row * cell * 0.7
		draw_line(Vector2(base.x, y), Vector2(base.x + plinth_w, y), Color(0, 0, 0, 0.25), 1.0)
		for k in range(4):
			var bx := base.x + (k + 0.5 * (row % 2)) * plinth_w / 4.0
			draw_line(Vector2(bx, y), Vector2(bx, y + cell * 0.7), Color(0, 0, 0, 0.2), 1.0)
	draw_rect(Rect2(base - Vector2(cell * 0.2, cell * 0.15), Vector2(plinth_w + cell * 0.4, cell * 0.22)), STONE.lightened(0.25))
	var flag := PackedVector2Array([base + Vector2(plinth_w * 0.32, cell * 0.1), base + Vector2(plinth_w * 0.68, cell * 0.1),
		base + Vector2(plinth_w * 0.68, cell * 1.1), base + Vector2(plinth_w * 0.5, cell * 0.85), base + Vector2(plinth_w * 0.32, cell * 1.1)])
	draw_colored_polygon(flag, Color("#ffb86b"))

## One block: its cells as glazed tiles. `org` maps the grid to the drawing
## (with the sway transform on), `off`/`rot` move the whole block.
func _block(cells: Array, col: Color, cell: float, org: Vector2, off: Vector2, rot: float) -> void:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for c: Vector2 in cells:
		lo = lo.min(c)
		hi = hi.max(c)
	var mid := Vector2((lo.x + hi.x + 1.0) * 0.5, (lo.y + hi.y + 1.0) * 0.5)
	for c: Vector2 in cells:
		var local := (c + Vector2(0.5, 0.5) - mid).rotated(-rot)
		var centre := org + Vector2((mid.x + local.x) * cell, -(mid.y + local.y) * cell) + off
		var r := Rect2(centre - Vector2.ONE * cell * 0.5, Vector2.ONE * cell)
		draw_rect(r.grow(-0.5), col)
		draw_rect(Rect2(r.position + Vector2(1, 1), Vector2(cell - 2, cell * 0.28)), Color(1, 1, 1, 0.28))
		draw_rect(r.grow(-0.5), col.darkened(0.35), false, 1.0)
