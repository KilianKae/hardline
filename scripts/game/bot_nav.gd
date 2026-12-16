class_name BotNav
extends RefCounted
## Grid pathfinding for bots over the map tiles (AStarGrid2D, one per
## arena, shared by every bot). Walls are solid; tiles holding a standing
## crate or barrel are solid too (a player does not fit past one), and free
## again while it is broken. Paths run between tile centres, with diagonal
## steps only where no corner is cut.

const TILE := MapData.TILE

var map: MapData
var astar := AStarGrid2D.new()
## Tile of each prop, in map order (prop ids).
var _prop_tiles: Array[Vector2i] = []
var _prop_solid: Array[bool] = []

func _init(map_data: MapData) -> void:
	map = map_data
	astar.region = Rect2i(0, 0, map.width, map.height)
	astar.cell_size = Vector2(TILE, TILE)
	astar.offset = Vector2(TILE, TILE) / 2.0
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	astar.update()
	for y in range(map.height):
		for x in range(map.width):
			if not map.walkable(x, y):  # walls, low cover, pits
				astar.set_point_solid(Vector2i(x, y), true)
	for row: Array in map.props:
		_prop_tiles.append(tile_of(row[1]))
		_prop_solid.append(false)

static func tile_of(pos: Vector2) -> Vector2i:
	return Vector2i(floori(pos.x / TILE), floori(pos.y / TILE))

static func center_of(tile: Vector2i) -> Vector2:
	return (Vector2(tile) + Vector2(0.5, 0.5)) * TILE

## Marks the tiles of standing props solid (cheap: call before a search).
func sync_props(props: Array) -> void:
	for i in range(mini(props.size(), _prop_tiles.size())):
		var standing: bool = (props[i] as Prop).alive
		if standing != _prop_solid[i]:
			_prop_solid[i] = standing
			if map.walkable(_prop_tiles[i].x, _prop_tiles[i].y):
				astar.set_point_solid(_prop_tiles[i], standing)

func walkable(tile: Vector2i) -> bool:
	return astar.is_in_boundsv(tile) and not astar.is_point_solid(tile)

## The closest walkable tile to `pos` (searching outwards a few rings).
func nearest_walkable(pos: Vector2) -> Vector2i:
	var t := tile_of(pos)
	if walkable(t):
		return t
	var best := t
	var best_d := INF
	for r in range(1, 4):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var c := t + Vector2i(dx, dy)
				if walkable(c):
					var d := center_of(c).distance_squared_to(pos)
					if d < best_d:
						best_d = d
						best = c
		if best_d < INF:
			return best
	return t

## Tile-centre waypoints from the tile at `from` to the one at `to` (both
## included). Empty when there is no way at all.
func find_path(from: Vector2, to: Vector2, props: Array) -> PackedVector2Array:
	sync_props(props)
	var a := nearest_walkable(from)
	var b := nearest_walkable(to)
	if not walkable(a) or not walkable(b):
		return PackedVector2Array()
	return astar.get_point_path(a, b, true)
