class_name GolfCourses
extends RefCounted
## Puttline's courses as data, like Skidline's tracks and Dropline's
## CourseDefs: every hole is a dictionary GolfHole.build reads, inside a
## 1000 x 620 frame (the scoreboard has its own column beside it).
##
## Hole keys:
##   name, blurb, par, limit (stroke limit), time (seconds)
##   green: [shape...]         the felt, a union; railed all round
##   tee: [centre, facing]     two rows of four start spots across it
##   cup: Vector2
##   walls: [[p0, p1, ...]]    interior rails (polylines)
##   blocks: [shape...]        solid raised islands (railed)
##   posts / bumpers: [[centre, radius]]   bumpers kick back harder
##   sand / water: [shape...]  water: +1 stroke, back to where you putted from
##   slopes: [[shape, accel]]  ramps and humps (accel points downhill, u/s²)
##   spinners: [[centre, arms, length, rad/s, phase]]   pinwheels
##   movers: [[a, b, amplitude, rad/s, phase]]          tide gates
##   tunnels: [[p0, p1, ...]]  a pipe between its two ends (both ways)
##   loops: [[entry, direction, radius, exit shift]]
##   jumps: [[a, b, launch direction]]                  kickers
## Shapes: Rect2, a polygon (3+ Vector2) or a circle [centre, radius].

const ORDER := ["pier"]

const COURSES := {
	"pier": {
		"name": "Sunset Pier",
		"blurb": "Nine holes on a boardwalk over the bay: pinwheels, tide gates, pipes, a leap and the big wheel.",
		"holes": ["first_light", "pinwheel", "sandbar", "tide_gates", "under_pier", "camelback", "lagoon_leap", "big_wheel", "lighthouse"],
		"quick": ["pinwheel", "under_pier", "big_wheel"],
	},
}

const HOLES := {
	"first_light": {
		"name": "First Light", "par": 2, "limit": 5, "time": 45.0,
		"blurb": "Straight through the posts.",
		"green": [Rect2(60, 230, 880, 160)],
		"tee": [Vector2(140, 310), Vector2(1, 0)],
		"cup": Vector2(850, 310),
		"posts": [[Vector2(500, 268), 14.0], [Vector2(500, 352), 14.0]],
		"sand": [Rect2(905, 255, 35, 110)],
	},
	"pinwheel": {
		"name": "The Pinwheel", "par": 2, "limit": 5, "time": 50.0,
		"blurb": "Time it through the blades, or thread the gap by the rail.",
		"green": [Rect2(60, 190, 880, 220)],
		"tee": [Vector2(140, 300), Vector2(1, 0)],
		"cup": Vector2(860, 300),
		"spinners": [[Vector2(520, 300), 3, 84.0, 1.15, 0.3]],
	},
	"sandbar": {
		"name": "Sandbar", "par": 3, "limit": 6, "time": 55.0,
		"blurb": "Two bends and the beach waiting on the outside of each.",
		"green": [Rect2(60, 60, 520, 160), Rect2(420, 60, 160, 500), Rect2(420, 400, 520, 160)],
		"tee": [Vector2(140, 140), Vector2(1, 0)],
		"cup": Vector2(860, 480),
		"sand": [[Vector2(580, 60), 70.0], [Vector2(420, 560), 70.0], Rect2(650, 400, 70, 80)],
		"posts": [[Vector2(500, 300), 16.0]],
	},
	"tide_gates": {
		"name": "Tide Gates", "par": 3, "limit": 6, "time": 55.0,
		"blurb": "Two gates slide across the fairway. Wait for the gap.",
		"green": [Rect2(60, 170, 880, 280)],
		"tee": [Vector2(140, 310), Vector2(1, 0)],
		"cup": Vector2(860, 310),
		"movers": [
			[Vector2(360, 230), Vector2(360, 390), Vector2(0, 60), 1.3, 0.0],
			[Vector2(620, 230), Vector2(620, 390), Vector2(0, 60), 1.3, PI],
		],
		"sand": [[Vector2(940, 310), 60.0]],
	},
	"under_pier": {
		"name": "Under the Pier", "par": 3, "limit": 6, "time": 60.0,
		"blurb": "Two pipes under the water. One comes out nearer the cup.",
		"green": [Rect2(60, 120, 330, 380), Rect2(610, 120, 330, 380)],
		"tee": [Vector2(140, 310), Vector2(1, 0)],
		"cup": Vector2(850, 230),
		"tunnels": [
			[Vector2(370, 200), Vector2(450, 200), Vector2(540, 420), Vector2(630, 420)],
			[Vector2(370, 420), Vector2(450, 420), Vector2(540, 200), Vector2(630, 200)],
		],
		"walls": [[Vector2(330, 160), Vector2(390, 176)], [Vector2(330, 240), Vector2(390, 224)],
			[Vector2(330, 380), Vector2(390, 396)], [Vector2(330, 460), Vector2(390, 444)]],
		"sand": [[Vector2(300, 420), 34.0]],
		"posts": [[Vector2(760, 330), 16.0]],
	},
	"camelback": {
		"name": "Camelback", "par": 3, "limit": 6, "time": 55.0,
		"blurb": "Over the little hump, up onto the big one. Overshoot and the back slope drops you in the drink.",
		"green": [Rect2(60, 160, 880, 300)],
		"tee": [Vector2(130, 310), Vector2(1, 0)],
		"cup": Vector2(625, 310),
		"slopes": [
			[Rect2(220, 160, 60, 300), Vector2(-300, 0)], [Rect2(280, 160, 60, 300), Vector2(300, 0)],
			[Rect2(430, 160, 90, 300), Vector2(-330, 0)],
			[Rect2(700, 160, 90, 300), Vector2(330, 0)],
		],
		"blocks": [Rect2(548, 282, 22, 56)],
		"posts": [[Vector2(640, 215), 14.0], [Vector2(640, 405), 14.0]],
		"water": [Rect2(860, 160, 80, 300)],
	},
	"lagoon_leap": {
		"name": "Lagoon Leap", "par": 3, "limit": 6, "time": 60.0,
		"blurb": "Hit the kicker hard to clear the lagoon, or creep over the plank.",
		"green": [Rect2(60, 200, 880, 220)],
		"tee": [Vector2(140, 300), Vector2(1, 0)],
		"cup": Vector2(872, 252),
		"slopes": [[Rect2(380, 200, 70, 165), Vector2(-200, 0)]],
		"jumps": [[Vector2(450, 200), Vector2(450, 365), Vector2(1, 0)]],
		"blocks": [Rect2(790, 200, 18, 118)],
		"bumpers": [[Vector2(690, 232), 15.0]],
		"water": [Rect2(470, 200, 130, 170)],
		"sand": [[Vector2(470, 420), 26.0], [Vector2(600, 420), 26.0]],
	},
	"big_wheel": {
		"name": "The Big Wheel", "par": 3, "limit": 6, "time": 60.0,
		"blurb": "Fast enough and the wheel throws you at the cup. Too slow, back you come.",
		"green": [Rect2(60, 330, 150, 140), [Vector2(210, 330), Vector2(290, 362), Vector2(420, 362), Vector2(420, 438), Vector2(290, 438), Vector2(210, 470)],
			Rect2(420, 120, 520, 330)],
		"tee": [Vector2(150, 400), Vector2(1, 0)],
		"cup": Vector2(820, 220),
		"loops": [[Vector2(500, 400), Vector2(1, 0), 70.0, Vector2(0, -66)]],
		"walls": [[Vector2(420, 362), Vector2(460, 370)], [Vector2(460, 370), Vector2(500, 370)],
			[Vector2(420, 438), Vector2(460, 430)], [Vector2(460, 430), Vector2(500, 430)]],
		"sand": [Rect2(880, 120, 60, 200)],
		"bumpers": [[Vector2(700, 160), 15.0], [Vector2(700, 300), 15.0]],
	},
	"lighthouse": {
		"name": "Lighthouse", "par": 4, "limit": 7, "time": 75.0,
		"blurb": "The long way home: a pinwheel, the climb, a gate and bumpers round the cup.",
		"green": [Rect2(60, 440, 660, 140), Rect2(560, 80, 160, 500), Rect2(560, 80, 380, 150)],
		"tee": [Vector2(120, 510), Vector2(1, 0)],
		"cup": Vector2(870, 155),
		"spinners": [[Vector2(370, 510), 4, 62.0, -1.3, 0.0]],
		"slopes": [[Rect2(560, 250, 160, 90), Vector2(0, 240)]],
		"movers": [[Vector2(600, 400), Vector2(680, 400), Vector2(40, 0), 1.1, 0.0]],
		"bumpers": [[Vector2(790, 110), 14.0], [Vector2(790, 200), 14.0]],
		"sand": [Rect2(900, 80, 40, 150), [Vector2(720, 580), 50.0]],
	},
}

static func course(id: String) -> Dictionary:
	return COURSES.get(id, COURSES[ORDER[0]])

## The hole ids a match plays: the whole course, or its quick three.
static func hole_ids(course_id: String, quick: bool) -> Array:
	var c := course(course_id)
	return (c.quick if quick else c.holes).duplicate()

static func build(hole_id: String) -> GolfHole:
	return GolfHole.build(hole_id, HOLES.get(hole_id, HOLES.first_light))

static func has(course_id: String) -> bool:
	return COURSES.has(course_id)
