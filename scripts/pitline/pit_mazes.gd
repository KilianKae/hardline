class_name PitMazes
extends RefCounted
## The handcrafted Pitline boards, easiest first. Rounds cycle through them
## in this order. Grid legend in PitMaze.

const ORDER := ["maple_run", "switchback", "whirlpool"]

const DEFS := {
	"maple_run": {
		"name": "Maple Run",
		"blurb": "Four wide lanes, a handful of holes. Learn the knobs.",
		"difficulty": 1,
		"rows": [
			"############################",
			"#..........................#",
			"#.S.............o..........#",
			"#........o.................#",
			"#..........................#",
			"#######################.1..#",
			"#..........................#",
			"#...o...........o....o.....#",
			"#..........................#",
			"#..........................#",
			"#.2..#######################",
			"#..........................#",
			"#............o.........o...#",
			"#..........................#",
			"#..........................#",
			"#######################.3..#",
			"#..........................#",
			"#......o...................#",
			"#..........................#",
			"#...G........o.............#",
			"#..........................#",
			"############################",
		],
	},
	"switchback": {
		"name": "Switchback",
		"blurb": "Five narrow columns, holes left and right: weave or drop.",
		"difficulty": 2,
		"rows": [
			"############################",
			"#....#.........#...........#",
			"#.S..#....2....#....4......#",
			"#....#.........#...........#",
			"#....#.........#...........#",
			"#..o.#....#....#....#......#",
			"#....#....#..o.#..o.#.o..o.#",
			"#....#.o..#....#....#......#",
			"#....#....#....#....#......#",
			"#.o..#....#....#....#......#",
			"#....#....#.o..#.o..#...o..#",
			"#....#..o.#....#....#......#",
			"#....#....#....#....#......#",
			"#..o.#....#....#....#......#",
			"#....#....#..o.#..o.#.o..o.#",
			"#....#.o..#....#....#......#",
			"#....#....#....#....#......#",
			"#.........#.........#..o...#",
			"#....1....#....3....#......#",
			"#.........#.........#...G..#",
			"#.........#.........#......#",
			"############################",
		],
	},
	"whirlpool": {
		"name": "Whirlpool",
		"blurb": "A spiral to the cup in the middle. Hug the walls past the holes.",
		"difficulty": 3,
		"rows": [
			"############################",
			"#..........................#",
			"#.S..........o...........o.#",
			"#..........................#",
			"########################...#",
			"#......................#...#",
			"#.2.........o........o.#...#",
			"#......................#...#",
			"#...################...#...#",
			"#...#..............#...#...#",
			"#...#.4....o.......#...#...#",
			"#...#.........o..G.#.o.#.o.#",
			"#...#..............#...#...#",
			"#...#...############...#...#",
			"#...#..................#...#",
			"#...#.o.......o......3.#...#",
			"#...#..................#...#",
			"#...####################...#",
			"#..........................#",
			"#.................o......1.#",
			"#..........................#",
			"############################",
		],
	},
}

static var _cache := {}
## Fresh maze ids in the cache, oldest first (only the last few are kept).
static var _fresh_kept: Array[String] = []
const FRESH_KEEP := 6

## The menu's pick that means a fresh maze every round (PitConfig.maze).
const FRESH := "fresh"

static func ids() -> Array:
	return ORDER.duplicate()

## A classic id, or a fresh one PitGen can build.
static func has(id: String) -> bool:
	return DEFS.has(id) or is_fresh(id)

## Fresh maze ids are "g<generator version>-<tier>-<seed>": all a client
## needs to build the same board (the host sends the rows and a hash too).
static func is_fresh(id: String) -> bool:
	return id.begins_with("g") and id.get_slice_count("-") == 3 and id.get_slice("-", 0).substr(1).is_valid_int() \
		and id.get_slice("-", 1).is_valid_int() and id.get_slice("-", 2).is_valid_int()

static func fresh_id(tier: int, seed: int) -> String:
	return "g%d-%d-%d" % [PitGen.VERSION, clampi(tier, 0, 2), seed]

## A match gets harder as it goes: easy first, hard by its last rounds
## (first to 3: easy, medium, then hard; first to 1: always easy).
static func tier_for(round: int, wins: int) -> int:
	return clampi((round - 1) * 3 / maxi(1, wins), 0, 2)

static func tier_of(id: String) -> int:
	if is_fresh(id):
		return clampi(id.get_slice("-", 1).to_int(), 0, 2)
	return maxi(0, ORDER.find(id))

static func display_name(id: String) -> String:
	if is_fresh(id):
		return "Fresh maze (%s)" % PitGen.TIER_NAMES[tier_of(id)]
	if id == FRESH:
		return "Fresh mazes"
	return str(DEFS.get(id, {}).get("name", id))

## The parsed maze (cached: every board on this machine shares it).
static func get_maze(id: String) -> PitMaze:
	if not has(id):
		id = ORDER[0]
	if not _cache.has(id):
		if is_fresh(id):
			put(build_fresh(id))
		else:
			var d: Dictionary = DEFS[id]
			var m := PitMaze.parse(id, str(d.name), d.rows, str(d.blurb), int(d.difficulty))
			m.geo = geo_hash(d.rows)
			_cache[id] = m
	return _cache[id]

## Builds a fresh maze from its id, touching no shared state (safe on a
## worker thread). `rows` given: those rows (the host's) instead. A seed
## the generator cannot use gets the classic maze of its tier, so host and
## clients still agree.
static func build_fresh(id: String, rows: PackedStringArray = PackedStringArray()) -> PitMaze:
	var tier := tier_of(id)
	var info := {}
	if rows.is_empty() and id.get_slice("-", 0).substr(1).to_int() == PitGen.VERSION:
		info = PitGen.make(tier, id.get_slice("-", 2).to_int())
		if not info.is_empty():
			rows = info.rows
	if rows.is_empty():
		var d: Dictionary = DEFS[ORDER[tier]]
		rows = PackedStringArray(d.rows)
		info = {"name": str(d.name), "blurb": str(d.blurb), "theme": "maple"}
	if info.is_empty():
		info = {"name": "Fresh maze", "blurb": "", "theme": PitGen.THEMES[posmod(id.get_slice("-", 2).to_int(), PitGen.THEMES.size())]}
	var m := PitMaze.parse(id, str(info.name), Array(rows), str(info.blurb), tier + 1)
	m.theme = str(info.theme)
	m.layout = str(info.get("layout", ""))
	m.fresh = true
	m.rows = rows
	m.geo = geo_hash(rows)
	return m

## Puts a built maze in the cache (main thread).
static func put(m: PitMaze) -> void:
	_cache[m.id] = m
	if m.fresh:
		_fresh_kept.erase(m.id)
		_fresh_kept.append(m.id)
		while _fresh_kept.size() > FRESH_KEEP:
			_cache.erase(_fresh_kept.pop_front())

static func cached(id: String) -> bool:
	return _cache.has(id)

## The geometry hash a client checks against the host's: 32-bit FNV-1a over
## the rows (the rows fix every wall, hole, checkpoint and the cup).
static func geo_hash(rows: Variant) -> int:
	var h := 2166136261
	for r in rows:
		for b in str(r).to_utf8_buffer():
			h = ((h ^ b) * 16777619) & 0xffffffff
		h = ((h ^ 10) * 16777619) & 0xffffffff
	return h

## The maze after `id` in the classic round cycle.
static func next_id(id: String) -> String:
	var i := ORDER.find(id)
	return ORDER[(i + 1) % ORDER.size()]
