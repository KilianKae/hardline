class_name MapData
extends RefCounted
## Parses an ASCII map (maps/<id>.txt, built by tools/gen_map.py). Every peer
## parses the same file, so prop and pickup ids (reading order) agree
## without being sent. Format and legend: DESIGN.md "Map files".
##
## Metadata lines first (`; key: value`): name, players ("4-8"), modes
## ("ffa,tdm,gun,koth"), theme, ambient (#rrggbb) and lamp (one colour, or
## four for the quadrants: top-left, top-right, bottom-left, bottom-right).
## Grid legend:
##   # wall  . floor  @ spawn  1/2 red/blue team spawn  C crate  B barrel  L lamp
##   m smg  s shotgun  r sniper  b burst  n grenade launcher  h health  a armor  g grenades
##   P power weapon pad  U power-up pad  _ low cover  ~ pit
##   T teleporter (paired in reading order)  J jump pad (to the nearest j)  j landing
##   Z hill zone tile (each 4-connected group is one zone)

const TILE := 64.0
const DIR := "res://maps/"
const PICKUP_KINDS := "msrbnhag"
## Tile codes in `tiles`.
const FLOOR := 0
const WALL := 1    ## blocks walking, shots and sight
const LOW := 2     ## low cover: blocks walking only
const PIT := 3     ## blocks walking only
const DEFAULT_AMBIENT := Color(0.46, 0.49, 0.6)
const DEFAULT_LAMP := Color(1.0, 0.86, 0.62)

# Metadata.
var id := ""
var name := ""
## Player range as written ("4-8") and parsed.
var players := ""
var min_players := 2
var max_players := 8
var modes := PackedStringArray(["ffa"])
var theme := "foundry"
var ambient := DEFAULT_AMBIENT
var lamp_colors: Array[Color] = [DEFAULT_LAMP]

var width := 0
var height := 0
var tiles: Array[PackedByteArray] = []
var spawns: Array[Vector2] = []
## Team of each spawn (parallel to `spawns`): 0 any, 1 red, 2 blue.
var spawn_teams := PackedByteArray()
var props: Array = []    # [kind, pos]  kind 0 crate, 1 barrel
var pickups: Array = []  # [kind String, pos]  (includes kinds Pickup may not know yet)
var lamps: Array[Vector2] = []
## Teleporter centres in reading order; i pairs with i ^ 1.
var teleporters: Array[Vector2] = []
## [pad: Vector2, landing: Vector2]: each jump pad flies to its nearest landing.
var jumps: Array = []
var landings: Array[Vector2] = []
var power_pads: Array[Vector2] = []
var powerup_pads: Array[Vector2] = []
## Hill zones: {rect: Rect2 (px), center: Vector2 (px), tiles: Array[Vector2i]}.
var hills: Array = []
var _prop_tiles := {}  # Vector2i -> true

static func load_file(path: String) -> MapData:
	var text := FileAccess.get_file_as_string(path)
	var m := MapData.new()
	m.id = path.get_file().get_basename()
	m._parse(text)
	return m

## Every map in res://maps/: [{id, name, players, min_players, max_players, modes}], by id.
static func list_maps() -> Array:
	var out := []
	var dir := DirAccess.open(DIR)
	if dir == null:
		return out
	var files := dir.get_files()
	files.sort()
	for f in files:
		if not f.ends_with(".txt"):
			continue
		var m := MapData.new()
		m.id = f.get_basename()
		m._parse_meta(FileAccess.get_file_as_string(DIR + f))
		out.append({"id": m.id, "name": m.name, "players": m.players, "min_players": m.min_players,
			"max_players": m.max_players, "modes": m.modes})
	return out

# --- Parsing -------------------------------------------------------------------

func _parse_meta(text: String) -> void:
	name = id.capitalize()
	for line in text.split("\n"):
		var l := line.strip_edges()
		if not l.begins_with(";"):
			continue
		var colon := l.find(":")
		if colon < 0:
			continue
		var key := l.substr(1, colon - 1).strip_edges().to_lower()
		var value := l.substr(colon + 1).strip_edges()
		match key:
			"name": name = value
			"players":
				players = value
				var parts := value.split("-")
				min_players = maxi(1, parts[0].to_int())
				max_players = maxi(min_players, parts[-1].to_int())
			"modes":
				modes = PackedStringArray()
				for m in value.split(","):
					if m.strip_edges() != "":
						modes.append(m.strip_edges())
			"theme": theme = value.to_lower()
			"ambient":
				if Color.html_is_valid(value):
					ambient = Color.html(value)
			"lamp":
				var colors: Array[Color] = []
				for c in value.split(","):
					if Color.html_is_valid(c.strip_edges()):
						colors.append(Color.html(c.strip_edges()))
				if not colors.is_empty():
					lamp_colors = colors
	if players == "":
		players = "%d-%d" % [min_players, max_players]

func _parse(text: String) -> void:
	_parse_meta(text)
	var rows := PackedStringArray()
	for line in text.split("\n"):
		var l := line.strip_edges()
		if l != "" and not l.begins_with(";"):
			rows.append(l)
	height = rows.size()
	for r in rows:
		width = maxi(width, r.length())
	var tele_tiles: Array[Vector2i] = []
	var pads: Array[Vector2] = []
	var zone := {}  # Vector2i -> true
	for y in range(height):
		var row := rows[y]
		var codes := PackedByteArray()
		codes.resize(width)
		for x in range(width):
			var c := row[x] if x < row.length() else "#"
			var pos := Vector2((x + 0.5) * TILE, (y + 0.5) * TILE)
			codes[x] = WALL if c == "#" else LOW if c == "_" else PIT if c == "~" else FLOOR
			match c:
				"@", "1", "2":
					spawns.append(pos)
					spawn_teams.append(0 if c == "@" else c.to_int())
				"C":
					props.append([0, pos])
					_prop_tiles[Vector2i(x, y)] = true
				"B":
					props.append([1, pos])
					_prop_tiles[Vector2i(x, y)] = true
				"L": lamps.append(pos)
				"T":
					teleporters.append(pos)
					tele_tiles.append(Vector2i(x, y))
				"J": pads.append(pos)
				"j": landings.append(pos)
				"P": power_pads.append(pos)
				"U": powerup_pads.append(pos)
				"Z": zone[Vector2i(x, y)] = true
				_:
					if PICKUP_KINDS.contains(c):
						pickups.append([c, pos])
		tiles.append(codes)
	for pad in pads:
		var best := -1
		for i in range(landings.size()):
			if best < 0 or pad.distance_to(landings[i]) < pad.distance_to(landings[best]) - 0.01:
				best = i
		if best >= 0:
			jumps.append([pad, landings[best]])
	_group_hills(zone)

## Each 4-connected group of Z tiles becomes one zone (its bounding rect).
func _group_hills(zone: Dictionary) -> void:
	var keys: Array = zone.keys()
	keys.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y < b.y or (a.y == b.y and a.x < b.x))
	for start: Vector2i in keys:
		if not zone.has(start):
			continue
		zone.erase(start)
		var group: Array[Vector2i] = [start]
		var queue: Array[Vector2i] = [start]
		var lo := start
		var hi := start
		while not queue.is_empty():
			var t: Vector2i = queue.pop_back()
			for d: Vector2i in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]:
				var n := t + d
				if zone.has(n):
					zone.erase(n)
					group.append(n)
					queue.append(n)
					lo = Vector2i(mini(lo.x, n.x), mini(lo.y, n.y))
					hi = Vector2i(maxi(hi.x, n.x), maxi(hi.y, n.y))
		var rect := Rect2(Vector2(lo) * TILE, Vector2(hi - lo + Vector2i.ONE) * TILE)
		hills.append({"rect": rect, "center": rect.get_center(), "tiles": group})

# --- Queries -------------------------------------------------------------------

func pixel_size() -> Vector2:
	return Vector2(width, height) * TILE

func tile_of(pos: Vector2) -> Vector2i:
	return Vector2i(floori(pos.x / TILE), floori(pos.y / TILE))

func tile_code(x: int, y: int) -> int:
	if x < 0 or y < 0 or x >= width or y >= height:
		return WALL
	return tiles[y][x]

## Blocks sight and shots (and walking).
func is_wall(x: int, y: int) -> bool:
	return tile_code(x, y) == WALL

## Players may stand here: not a wall, low cover or pit (crates are props).
func walkable(x: int, y: int) -> bool:
	return tile_code(x, y) == FLOOR

func has_prop(x: int, y: int) -> bool:
	return _prop_tiles.has(Vector2i(x, y))

## Spawns a team may use (team 0: all of them; FFA uses all).
func spawns_for(team: int) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for i in range(spawns.size()):
		if team == 0 or spawn_teams[i] == 0 or spawn_teams[i] == team:
			out.append(spawns[i])
	return out if not out.is_empty() else spawns.duplicate()

## Lamp colour for a lamp at `pos` (per quadrant when the map gives four).
func lamp_color_at(pos: Vector2) -> Color:
	if lamp_colors.size() < 4:
		return lamp_colors[0]
	var half := pixel_size() / 2.0
	return lamp_colors[(1 if pos.x >= half.x else 0) + (2 if pos.y >= half.y else 0)]

func teleport_partner(i: int) -> int:
	var j := i ^ 1
	return j if i >= 0 and j < teleporters.size() else -1

## Index of the paired teleporter within `radius` of `pos`, or -1.
func teleporter_near(pos: Vector2, radius: float) -> int:
	for i in range(teleporters.size()):
		if pos.distance_to(teleporters[i]) <= radius and teleport_partner(i) >= 0:
			return i
	return -1

## Where teleporter `i` puts a player moving along `dir`: beside its partner,
## on the open side closest to that direction (so it does not bounce back).
func teleport_exit(i: int, dir: Vector2, offset: float) -> Vector2:
	var j := teleport_partner(i)
	var centre := teleporters[j]
	var t := tile_of(centre)
	var best := Vector2.ZERO
	var best_dot := -INF
	for d: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP]:
		var n := t + d
		var spot := (Vector2(n) + Vector2(0.5, 0.5)) * TILE
		if not walkable(n.x, n.y) or has_prop(n.x, n.y) or jump_near(spot, 1.0) >= 0 or _teleporter_at(spot):
			continue
		var dot := Vector2(d).dot(dir)
		if dot > best_dot + 0.001:
			best_dot = dot
			best = Vector2(d)
	return centre + best * offset

func _teleporter_at(spot: Vector2) -> bool:
	for t in teleporters:
		if t.distance_to(spot) < 1.0:
			return true
	return false

## Index of the jump pad within `radius` of `pos`, or -1.
func jump_near(pos: Vector2, radius: float) -> int:
	for i in range(jumps.size()):
		if pos.distance_to(jumps[i][0]) <= radius:
			return i
	return -1

func jump_length(i: int) -> float:
	return (jumps[i][0] as Vector2).distance_to(jumps[i][1])

## Flight progress 0..1 of `pos` along jump `i` (pad to landing).
func jump_progress(i: int, pos: Vector2) -> float:
	var a: Vector2 = jumps[i][0]
	var b: Vector2 = jumps[i][1]
	return clampf((pos - a).dot(b - a) / maxf(1.0, a.distance_squared_to(b)), 0.0, 1.0)

## Distance from `pos` to the flight line of jump `i`.
func jump_line_distance(i: int, pos: Vector2) -> float:
	return pos.distance_to(Geometry2D.get_closest_point_to_segment(pos, jumps[i][0], jumps[i][1]))

## The jump whose flight line passes closest to `pos` (-1 if none).
func jump_along(pos: Vector2) -> int:
	var best := -1
	var best_d := INF
	for i in range(jumps.size()):
		var d := jump_line_distance(i, pos)
		if d < best_d:
			best_d = d
			best = i
	return best

## Tiles of `code` merged into few rectangles: horizontal runs first, then
## equal runs stacked vertically.
func rects_of(code: int) -> Array[Rect2]:
	var out: Array[Rect2] = []
	var open := {}  # key -> Rect2i being grown
	for y in range(height):
		var row_keys := {}
		var x := 0
		while x < width:
			if tiles[y][x] == code:
				var x0 := x
				while x < width and tiles[y][x] == code:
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

func wall_rects() -> Array[Rect2]:
	return rects_of(WALL)
