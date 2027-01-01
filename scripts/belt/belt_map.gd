class_name BeltMap
extends RefCounted
## A Beltline battlefield: a W x H tile grid, the right half a mirror of the
## left so neither side has the better ground. Each side has an iron and a
## copper field at home and one of each further out; rich fields lie on the
## middle strip, where both teams may build.

const W := 72
const H := 40
enum T { GROUND, ROCK, IRON, COPPER }
const NAMES := ["Rust Flats", "Two Gullies", "Cinder Pass", "Old Quarry", "Slag Mile", "The Cut"]
## Tiles past the centre line a team may still build on.
const OVERLAP := 5

var seed := 0
var name := ""
var cells := PackedByteArray()
## Top-left tile of each team's core.
var core := [Vector2i(5, 18), Vector2i(W - 8, 18)]
var _state := 1

static func generate(seed_: int) -> BeltMap:
	for k in range(40):
		var m := BeltMap.new()
		m.seed = seed_
		m._state = (seed_ * 7919 + k * 104729 + 12345) & 0x7fffffff
		m._build()
		if m._fair():
			return m
	var plain := BeltMap.new()
	plain.seed = seed_
	plain._state = seed_ & 0x7fffffff
	plain._build(false)
	return plain

func at(x: int, y: int) -> int:
	return cells[y * W + x] if x >= 0 and y >= 0 and x < W and y < H else T.ROCK

## Whether `team` may build on column x.
static func in_zone(team: int, x: int, w: int) -> bool:
	return x + w <= W / 2 + OVERLAP if team == 0 else x >= W / 2 - OVERLAP

func _rnd(n: int) -> int:
	_state = (_state * 1103515245 + 12345) & 0x7fffffff
	return (_state >> 8) % n

func _build(rocks := true) -> void:
	name = NAMES[seed % NAMES.size()]
	cells.resize(W * H)
	cells.fill(T.GROUND)
	var flip := _rnd(2) == 1
	var iron_y := 9 + _rnd(3)
	var copper_y := 29 + _rnd(3)
	if flip:
		var t := iron_y
		iron_y = copper_y
		copper_y = t
	var fields := [
		[Vector2i(13 + _rnd(3), iron_y), 4, 3, T.IRON],
		[Vector2i(13 + _rnd(3), copper_y), 3, 3, T.COPPER],
		[Vector2i(24 + _rnd(3), copper_y + _rnd(3) - 1), 4, 3, T.IRON],
		[Vector2i(24 + _rnd(3), iron_y + _rnd(3) - 1), 3, 3, T.COPPER],
		[Vector2i(W / 2 - 1, 5 + _rnd(3)), 4, 3, T.IRON if _rnd(2) == 0 else T.COPPER],
		[Vector2i(W / 2 - 1, 33 + _rnd(2)), 4, 3, T.IRON if _rnd(2) == 0 else T.COPPER],
	]
	if rocks:
		var n := 9 + _rnd(4)
		for i in range(n):
			_blob(Vector2i(11 + _rnd(24), _rnd(H)), 1 + _rnd(3), 1 + _rnd(3), T.ROCK, true)
		for i in range(7):
			_blob(Vector2i(_rnd(34), 0 if _rnd(2) == 0 else H - 1), 2 + _rnd(3), 1 + _rnd(2), T.ROCK, true)
	for f: Array in fields:
		# Room to build round every field.
		_blob(f[0], int(f[1]) + 3, int(f[2]) + 3, T.GROUND, false)
		_blob(f[0], f[1], f[2], f[3], true)
	# Clear ground round the core and in front of it.
	for y in range(12, 28):
		for x in range(0, 18):
			if at(x, y) == T.ROCK:
				cells[y * W + x] = T.GROUND
	for y in range(H):
		for x in range(W / 2):
			cells[y * W + (W - 1 - x)] = cells[y * W + x]

func _blob(c: Vector2i, rx: int, ry: int, what: int, rough: bool) -> void:
	for y in range(c.y - ry, c.y + ry + 1):
		for x in range(c.x - rx, c.x + rx + 1):
			if x < 0 or y < 0 or x >= W / 2 or y >= H:
				continue
			var dx := (x - c.x) * 100 / (rx + 1)
			var dy := (y - c.y) * 100 / (ry + 1)
			var edge := 9000 if not rough else 7000 + _rnd(3200)
			if dx * dx + dy * dy < edge:
				cells[y * W + x] = what

## Both cores and every ore field can be reached.
func _fair() -> bool:
	var seen := PackedByteArray()
	seen.resize(W * H)
	var start: Vector2i = core[0]
	var stack := PackedInt32Array([start.y * W + start.x])
	seen[stack[0]] = 1
	while not stack.is_empty():
		var c := stack[stack.size() - 1]
		stack.resize(stack.size() - 1)
		for d in range(4):
			var x: int = c % W + BeltData.DX[d]
			var y: int = c / W + BeltData.DY[d]
			if x < 0 or y < 0 or x >= W or y >= H:
				continue
			var n := y * W + x
			if seen[n] == 0 and cells[n] != T.ROCK:
				seen[n] = 1
				stack.append(n)
	var iron := 0
	var copper := 0
	for i in range(W * H):
		if cells[i] >= T.IRON:
			if seen[i] == 0:
				return false
			if cells[i] == T.IRON:
				iron += 1
			else:
				copper += 1
	var far: Vector2i = core[1]
	return seen[far.y * W + far.x] == 1 and iron >= 90 and copper >= 70
