class_name MapData
extends RefCounted
## Parses an ASCII arena (maps/*.txt). Every peer parses the same file, so
## prop and pickup ids (reading order) agree without being sent.
## Legend: # wall  . floor  @ spawn  C crate  B barrel  L lamp
##         m smg  s shotgun  r rifle  h health  a armor  g grenades

const TILE := 64.0
const PICKUP_KINDS := "msrhag"

var width := 0
var height := 0
var solid: Array[PackedByteArray] = []
var spawns: Array[Vector2] = []
var props: Array = []    # [kind, pos]  kind 0 crate, 1 barrel
var pickups: Array = []  # [kind String, pos]
var lamps: Array[Vector2] = []

static func load_file(path: String) -> MapData:
	var text := FileAccess.get_file_as_string(path)
	var m := MapData.new()
	m._parse(text)
	return m

func _parse(text: String) -> void:
	var rows := text.strip_edges().split("\n")
	height = rows.size()
	for r in rows:
		width = maxi(width, r.strip_edges().length())
	for y in range(height):
		var row := rows[y].strip_edges()
		var bits := PackedByteArray()
		bits.resize(width)
		for x in range(width):
			var c := row[x] if x < row.length() else "#"
			var pos := Vector2((x + 0.5) * TILE, (y + 0.5) * TILE)
			bits[x] = 1 if c == "#" else 0
			match c:
				"@": spawns.append(pos)
				"C": props.append([0, pos])
				"B": props.append([1, pos])
				"L": lamps.append(pos)
				_:
					if PICKUP_KINDS.contains(c):
						pickups.append([c, pos])
		solid.append(bits)

func pixel_size() -> Vector2:
	return Vector2(width, height) * TILE

func is_wall(x: int, y: int) -> bool:
	if x < 0 or y < 0 or x >= width or y >= height:
		return true
	return solid[y][x] == 1

## Wall tiles merged into few rectangles: horizontal runs first, then
## equal runs stacked vertically.
func wall_rects() -> Array[Rect2]:
	var out: Array[Rect2] = []
	var open := {}  # key -> Rect2i being grown
	for y in range(height):
		var row_keys := {}
		var x := 0
		while x < width:
			if solid[y][x] == 1:
				var x0 := x
				while x < width and solid[y][x] == 1:
					x += 1
				row_keys["%d,%d" % [x0, x]] = Vector2i(x0, x)
			else:
				x += 1
		# Close rects whose run did not continue.
		for key: String in open.keys():
			if not row_keys.has(key):
				var r: Rect2i = open[key]
				out.append(Rect2(Vector2(r.position) * TILE, Vector2(r.size) * TILE))
				open.erase(key)
		for key: String in row_keys:
			var span: Vector2i = row_keys[key]
			if open.has(key):
				var r: Rect2i = open[key]
				r.size.y += 1
				open[key] = r
			else:
				open[key] = Rect2i(span.x, y, span.y - span.x, 1)
	for key: String in open:
		var r: Rect2i = open[key]
		out.append(Rect2(Vector2(r.position) * TILE, Vector2(r.size) * TILE))
	return out
