class_name CourseDefs
extends RefCounted
## Dropline's courses as data: a start, then pieces in order (each starts
## where the last ended; MarbleCourse's cursor methods by name). A match runs
## them in the order of IDS (the first 3 or 4).
##
## Pieces: [flat, len, w?] [bridge, len, w] [ice, len, w?] [ramp, len, drop, w?]
## [chute, len, drop, w?, bank?] [funnel, len, w_to] [turn, ±1 (right/left)]
## [drop, h] [gap, len] [kicker, len, rise] [sweeper, len, w?, spin?, phase?]
## [posts, len, w?, rows?] [checkpoint] [finish_line, pad?, w?]
##
## Checkpoints sit shortly before the hard bits (planks, sweepers), so a
## fall there costs a quick retry, not a long roll back.

const IDS := ["meadow", "copper", "glacier", "dusk"]

const DEFS := {
	"meadow": {
		"name": "Meadow Steps", "theme": "meadow", "par": 34.0,
		"blurb": "Wide terraces, a banked chute and one plank to warm up on.",
		"start": [Vector3(0, 60, 0), Vector3(0, 0, -1), 7.0],
		"pieces": [
			["flat", 5.0], ["ramp", 14.0, 2.5], ["flat", 4.0], ["turn", 1],
			["ramp", 14.0, 3.0, 6.0], ["checkpoint"], ["funnel", 7.0, 3.6], ["flat", 9.0], ["funnel", 5.0, 6.0],
			["chute", 22.0, 5.0, 6.0], ["flat", 4.0], ["checkpoint"], ["turn", -1],
			["ramp", 10.0, 2.0], ["bridge", 9.0, 2.4], ["flat", 5.0, 6.0], ["checkpoint"],
			["drop", 1.4], ["flat", 5.0], ["ramp", 16.0, 3.5, 5.0], ["turn", 1], ["flat", 3.0],
			["ramp", 10.0, 2.0], ["finish_line", 8.0, 7.0],
		],
	},
	"copper": {
		"name": "Copper Works", "theme": "copper", "par": 40.0,
		"blurb": "Spinning sweeper arms and a forest of posts. Time your gaps.",
		"start": [Vector3(0, 60, 0), Vector3(1, 0, 0), 7.0],
		"pieces": [
			["flat", 5.0], ["ramp", 12.0, 2.5], ["sweeper", 10.0, 8.0, 1.1], ["flat", 3.0], ["checkpoint"],
			["turn", -1], ["ramp", 14.0, 3.0, 5.0], ["posts", 14.0, 6.0, 3], ["flat", 3.0], ["checkpoint"],
			["drop", 2.0], ["flat", 4.0], ["turn", 1], ["bridge", 8.0, 2.2], ["flat", 4.0, 6.0], ["checkpoint"],
			["sweeper", 10.0, 8.0, -1.4, 0.8], ["flat", 3.0], ["checkpoint"], ["funnel", 6.0, 3.2],
			["ramp", 16.0, 4.0], ["funnel", 4.0, 6.0], ["turn", -1], ["flat", 3.0], ["ramp", 10.0, 2.0],
			["finish_line", 8.0, 7.0],
		],
	},
	"glacier": {
		"name": "Glacier Run", "theme": "glacier", "par": 38.0,
		"blurb": "Slick ice where pushing barely steers, a long chute and a jump.",
		"start": [Vector3(0, 60, 0), Vector3(0, 0, -1), 7.0],
		"pieces": [
			["flat", 4.0], ["ramp", 14.0, 3.0], ["ice", 12.0, 6.0], ["flat", 3.0], ["turn", 1],
			["ramp", 12.0, 2.5], ["checkpoint"], ["chute", 24.0, 6.0, 6.0], ["flat", 4.0], ["ice", 10.0, 5.0],
			["flat", 3.0], ["checkpoint"], ["turn", -1], ["flat", 6.0], ["kicker", 2.5, 0.5], ["gap", 2.2],
			["drop", 1.2], ["flat", 6.0, 6.0], ["ramp", 14.0, 3.0], ["checkpoint"], ["turn", 1],
			["bridge", 11.0, 2.4], ["flat", 3.0, 6.0], ["ramp", 10.0, 2.5, 5.0], ["ice", 8.0],
			["finish_line", 8.0, 7.0],
		],
	},
	"dusk": {
		"name": "Dusk Spires", "theme": "dusk", "par": 44.0,
		"blurb": "Planks over the void, a sweeper, a chute and ice at the end.",
		"start": [Vector3(0, 60, 0), Vector3(1, 0, 0), 7.0],
		"pieces": [
			["flat", 4.0], ["ramp", 10.0, 2.5, 6.0], ["funnel", 6.0, 2.2], ["bridge", 13.0, 2.2],
			["funnel", 4.0, 6.0], ["checkpoint"], ["turn", 1], ["sweeper", 10.0, 8.0, 1.2],
			["chute", 18.0, 4.0, 5.0], ["flat", 3.0], ["checkpoint"], ["turn", -1], ["posts", 12.0, 6.0, 3],
			["drop", 2.0], ["bridge", 10.0, 1.9], ["flat", 4.0, 6.0], ["checkpoint"], ["ramp", 14.0, 4.0, 4.0],
			["ice", 8.0, 5.0], ["flat", 2.0], ["turn", 1], ["ramp", 10.0, 2.0], ["finish_line", 8.0, 7.0],
		],
	},
}

static var _cache := {}

static func ids() -> Array:
	return IDS.duplicate()

static func has(id: String) -> bool:
	return DEFS.has(id)

static func display_name(id: String) -> String:
	return str(DEFS.get(id, {}).get("name", id))

## The course (built once per id and kept: courses are read-only data).
static func build(id: String) -> MarbleCourse:
	if not DEFS.has(id):
		id = IDS[0]
	if _cache.has(id):
		return _cache[id]
	var d: Dictionary = DEFS[id]
	var c := MarbleCourse.new()
	c.id = id
	c.name = str(d.name)
	c.theme = str(d.theme)
	c.blurb = str(d.blurb)
	c.par = float(d.par)
	var s: Array = d.start
	c.begin(s[0], s[1], float(s[2]))
	for piece: Array in d.pieces:
		c.callv(str(piece[0]), piece.slice(1))
	c.done()
	_cache[id] = c
	return c

## The courses of a match of `count` (3 or 4).
static func match_courses(count: int) -> Array:
	return IDS.slice(0, clampi(count, 1, IDS.size()))
