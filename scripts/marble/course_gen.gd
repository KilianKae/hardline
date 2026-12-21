class_name CourseGen
extends RefCounted
## Dropline's course generator: a seed becomes a course def in the same
## shape as CourseDefs.DEFS (a start and a list of track pieces), so a
## generated course is built, drawn, raced and checked exactly like a
## hand-made one. Same seed and VERSION, same course, on every peer: the
## host only sends the id ("g3.48213"), each peer builds it.
##
## A course is a theme (palette, names and character) and a run of
## sections. Every section is one feature (a hazard such as planks or a
## sweeper, or an easy one such as a banked chute) between plain ramps and
## flats; a checkpoint sits on a wide flat just before every hazard, so a
## fall there costs a quick retry. Headings only alternate between -Z and
## +X (the classic courses' staircase, up the screen), so a course never
## crosses itself and nothing ever hangs over a later part.
##
## The hazard sizes are capped by measurement (tests/marble_playtest.gd,
## the human models): see docs/playtest/dropline.md.

## Bump this whenever the same seed would build a different course.
const VERSION := 4
const PREFIX := "g"

## Plank caps, measured (marble_playtest.gd --plank-sweep): a key masher
## (holds full pushes, slow reactions) starts zigzagging off planks 2.6 m
## wide or narrower once they are 8 m long; at 2.8 m it holds on for 7 m,
## at 3 m for 8 m. A player who taps the keys or uses a stick never fell.
const PLANK_W := [2.8, 3.2]
const PLANK_LEN_MIN := 5.5

## The longest plank of width w.
static func plank_max(w: float) -> float:
	return minf(8.5, 7.0 + (w - 2.8) * 5.0)

## Themes: palette (MarbleView.THEMES), names, how many hazards and which,
## and the track's general width and steepness.
const THEMES := {
	"meadow": {
		"first": ["Clover", "Bramble", "Willow", "Honey", "Thistle", "Fern", "Daisy", "Hazel"],
		"second": ["Steps", "Terraces", "Run", "Hollow", "Glen", "Meander", "Downs", "Rise"],
		"hazards": [4, 4], "width": [6.0, 7.0], "drop": [2.0, 3.0], "risk": {"cut": 2, "leap": 1},
		"pool": {"narrows": 3, "tilt": 2, "pusher": 2, "posts": 1, "plank": 1, "jump": 1, "steps": 1},
		"easy": {"chute": 3, "ramp": 3, "funnel_s": 1},
	},
	"copper": {
		"first": ["Copper", "Brass", "Rivet", "Boiler", "Cog", "Piston", "Foundry", "Gear"],
		"second": ["Works", "Mill", "Yard", "Line", "Press", "Shop", "Plant", "Drive"],
		"hazards": [4, 5], "width": [6.0, 6.5], "drop": [2.5, 3.5], "risk": {"cut": 3, "leap": 1},
		"pool": {"pusher": 3, "sweeper": 3, "posts": 2, "plank": 1, "narrows": 1},
		"easy": {"ramp": 3, "chute": 1, "steps_e": 1, "zigzag": 1},
	},
	"glacier": {
		"first": ["Glacier", "Frost", "Rime", "Polar", "Hoar", "Floe", "Snowcap", "Icefall"],
		"second": ["Run", "Slide", "Shelf", "Pass", "Sheet", "Couloir", "Crest", "Drift"],
		"hazards": [4, 5], "width": [6.0, 6.5], "drop": [2.5, 3.5], "risk": {"cut": 1, "leap": 2},
		"pool": {"ice": 3, "tilt": 2, "jump": 2, "sweeper": 2, "plank": 1, "posts": 1},
		"easy": {"chute": 3, "ramp": 2},
	},
	"dusk": {
		"first": ["Dusk", "Twilight", "Gloam", "Violet", "Umbra", "Nightjar", "Vesper", "Shade"],
		"second": ["Spires", "Towers", "Walk", "Heights", "Needles", "Ledges", "Reach", "Peaks"],
		"hazards": [4, 5], "width": [5.5, 6.0], "drop": [2.5, 4.0], "risk": {"cut": 2, "leap": 1},
		"pool": {"plank": 3, "hops": 1, "sweeper": 2, "pusher": 2, "tilt": 1, "ice": 1, "narrows": 1},
		"easy": {"ramp": 3, "chute": 2, "zigzag": 1},
	},
	"canyon": {
		"first": ["Red Rock", "Mesa", "Dust", "Sandstone", "Coyote", "Butte", "Ochre", "Sunbaked"],
		"second": ["Canyon", "Gulch", "Drop", "Ledges", "Gorge", "Leap", "Wash", "Bluffs"],
		"hazards": [4, 5], "width": [6.0, 7.0], "drop": [2.5, 3.5], "risk": {"cut": 1, "leap": 3},
		"pool": {"jump": 3, "tilt": 2, "steps": 1, "pusher": 1, "sweeper": 1, "narrows": 1},
		"easy": {"ramp": 3, "steps_e": 2, "chute": 1, "zigzag": 1},
	},
	"lagoon": {
		"first": ["Lagoon", "Coral", "Reef", "Tide", "Palm", "Shell", "Mangrove", "Seafoam"],
		"second": ["Cove", "Keys", "Boardwalk", "Shallows", "Bay", "Pier", "Atoll", "Inlet"],
		"hazards": [4, 5], "width": [6.0, 6.5], "drop": [2.0, 3.0], "risk": {"cut": 2, "leap": 1},
		"pool": {"hops": 3, "pusher": 2, "posts": 1, "plank": 1, "ice": 1, "tilt": 1, "sweeper": 1},
		"easy": {"chute": 2, "ramp": 3, "funnel_s": 1, "zigzag": 1},
	},
}
const THEME_IDS := ["meadow", "copper", "glacier", "dusk", "canyon", "lagoon"]

## What the countdown says about each hazard.
const SAY := {
	"plank": ["a plank", "two planks", "planks"],
	"hops": ["an island hop", "two island hops", "island hops"],
	"sweeper": ["a sweeper", "two sweepers", "sweepers"],
	"pusher": ["a pusher", "two pushers", "pushers"],
	"tilt": ["a tilted deck", "two tilted decks", "tilted decks"],
	"posts": ["a post forest", "two post forests", "post forests"],
	"ice": ["an ice sheet", "two ice sheets", "ice"],
	"jump": ["a jump", "two jumps", "jumps"],
	"narrows": ["a narrows", "two narrows", "narrows"],
	"steps": ["a staircase", "two staircases", "staircases"],
	"cut": ["a shortcut", "two shortcuts", "shortcuts"],
	"leap": ["a gap shortcut", "two gap shortcuts", "gap shortcuts"],
}

## Risk lines (risk and reward): a corner with a shortcut plank straight
## across the void inside it, from `reach` metres before the corner to
## `reach` after (about 0.6 × reach shorter than going round). Going round
## is an ordinary corner, as safe as any; the plank has no rails. A
## "leap"'s plank has a gap in the middle: at speed you clear it, slow you
## drop in. Taking either is always a choice. These are the dials.
const CUT_REACH := [10.0, 13.0]
const CUT_W := [2.4, 2.8]
const LEAP_W := [3.0, 3.4]
const LEAP_GAP := [1.25, 1.5]
const LEAP_STEP := [0.3, 0.45]

## Main-line danger: hazards on the one way through, where going slowly
## and carefully is safe and going fast is a gamble (a casual player falls
## about once a course: docs/playtest/dropline.md, audit 3). The dials:
## the sweeper's arm reaches past the platform's side edges, so it can
## shove you off; pusher blocks slide from edge to edge (wait for one to
## pass); a tilted deck rolls you to its low edge unless you lean on the
## stick; a jump's gap needs a run at it; narrows are plank-narrow ramps.
const SWEEP_W := 8.0
const SWEEP_ARM := 4.4
const SWEEP_SPIN := [0.7, 0.95]
const PUSH_LEN := [9.0, 11.0]
const PUSH_OMEGA := [2.2, 2.6]
const PUSH_W := 5.0
const TILT_LEN := [9.0, 12.0]
const TILT_DEG := [12.0, 15.0]
const TILT_W := [4.0, 4.6]
const JUMP_GAP := [2.3, 2.9]
const NARROW_W := [2.8, 3.2]

static func id_for(seed: int) -> String:
	return "%s%d.%d" % [PREFIX, VERSION, seed & 0x7fffffff]

## [version, seed] of a generated id, or [] for any other id.
static func parse(id: String) -> Array:
	if not id.begins_with(PREFIX):
		return []
	var dot := id.find(".")
	if dot < 2:
		return []
	var v := id.substr(1, dot - 1)
	var s := id.substr(dot + 1)
	if not v.is_valid_int() or not s.is_valid_int():
		return []
	return [v.to_int(), s.to_int()]

## Whether this build can make the course of `id` (a generated id of this VERSION).
static func can_build(id: String) -> bool:
	var p := parse(id)
	return not p.is_empty() and int(p[0]) == VERSION

static func is_generated(id: String) -> bool:
	return not parse(id).is_empty()

## A fresh seed for a match (the host's own randomness).
static func random_seed() -> int:
	return randi() & 0x7fffffff

## Course length band (metres along the centre line): about 30-40 s a race.
const LENGTH := [215.0, 275.0]

## The course def of `seed` (CourseDefs.DEFS shape, plus "features").
## Each attempt is built and measured; the first that fits wins, else the
## attempt closest to the length band.
static func def(seed: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	# The theme cycles through the list by seed, so a match of consecutive
	# seeds shows different themes.
	var theme: String = THEME_IDS[seed % THEME_IDS.size()]
	var best := {}
	var best_miss := INF
	for attempt in range(16):
		rng.seed = _mix(seed, attempt)
		var d := _make(rng, theme)
		var c := CourseDefs.make(d)
		var l := c.length()
		d.length = l
		d.par = _par(l, d.features)
		var miss := maxf(float(LENGTH[0]) - l, l - float(LENGTH[1]))
		if not c.problems.is_empty():
			miss += 1000.0
		if miss <= 0.0:
			return d
		if miss < best_miss:
			best_miss = miss
			best = d
	return best

## The generator's own seed for an attempt: plain integer maths (the same
## on every machine and engine build).
static func _mix(seed: int, attempt: int) -> int:
	var x := (seed & 0x7fffffff) * 2654435761 + attempt * 40503 + VERSION * 9176
	x = (x ^ (x >> 16)) * 73244475
	return (x ^ (x >> 16)) & 0x7fffffffffff

# --- Building a def ---------------------------------------------------------------

static func _make(rng: RandomNumberGenerator, theme: String) -> Dictionary:
	var th: Dictionary = THEMES[theme]
	var hz: Array = th.hazards
	var count := rng.randi_range(int(hz[0]), int(hz[1]))
	# One risk line on every course (two on the longest), among the rest.
	var risky := 2 if count >= 5 else 1
	var hazards := _pick_hazards(rng, th.pool, count - risky)
	for r in range(risky):
		var kind := _weighted(rng, th.risk) if r == 0 else ("leap" if hazards.has("cut") else "cut")
		var at := rng.randi_range(0, hazards.size())
		hazards.insert(at, kind)
	var w := _range(rng, th.width)
	var drop: Array = th.drop
	var heading := Vector3(0, 0, -1) if rng.randf() < 0.5 else Vector3(1, 0, 0)
	var g := {"rng": rng, "pieces": [], "dir": heading, "w": w, "base_w": w, "drop": drop, "turns": 0, "tags": [], "tag": "start"}
	_add(g, ["flat", 3.0 + rng.randf_range(0.0, 1.5)])
	_add(g, ["ramp", rng.randf_range(9.0, 12.0), _range(rng, drop)])
	var easy: Dictionary = th.easy
	for i in range(hazards.size()):
		# Between hazards: one easy bit, and often a corner.
		if i > 0:
			_easy(g, _weighted(rng, easy))
			if rng.randf() < 0.6 or g.turns < i - 1:
				_turn(g)
		_hazard(g, str(hazards[i]))
	_turn(g)
	g.tag = "finish"
	_add(g, ["ramp", rng.randf_range(8.0, 12.0), _range(rng, drop)])
	_add(g, ["finish_line", 8.0, 7.0])
	var first: String = th.first[rng.randi() % th.first.size()]
	var k: int = rng.randi() % (th.second as Array).size()
	var name: String = "%s %s" % [first, th.second[k]]
	# Never a classic course's name.
	for cid: String in CourseDefs.IDS:
		if name == str(CourseDefs.DEFS[cid].name):
			name = "%s %s" % [first, th.second[(k + 1) % th.second.size()]]
	return {
		"name": name, "theme": theme, "par": 40.0,
		"blurb": _blurb(hazards),
		"start": [Vector3(0, 60, 0), heading, 7.0],
		"pieces": g.pieces, "tags": g.tags, "features": hazards, "length": 0.0,
	}

static func _pick_hazards(rng: RandomNumberGenerator, pool: Dictionary, count: int) -> Array:
	var out: Array = []
	var used := {}
	while out.size() < count:
		var h := _weighted(rng, pool)
		# Never the same twice in a row, never three of a kind, at most two
		# plank sections (planks and island hops together).
		var fam := "plank" if h == "hops" else h
		if not out.is_empty() and (out[out.size() - 1] == h or (fam == "plank" and _family(out[out.size() - 1]) == "plank")):
			continue
		if int(used.get(fam, 0)) >= 2:
			continue
		out.append(h)
		used[fam] = int(used.get(fam, 0)) + 1
	# The theme's favourite always shows up (the course's character).
	var fav := ""
	var best := -1
	for k: String in pool:
		if int(pool[k]) > best:
			best = int(pool[k])
			fav = k
	if not out.has(fav):
		var at := rng.randi_range(0, out.size() - 1)
		# One of its family is there already (an island hop for a plank):
		# swap that one, so the family rules still hold.
		for j in range(out.size()):
			if _family(out[j]) == _family(fav):
				out[j] = fav
				return out
		if (at > 0 and out[at - 1] == fav) or (at < out.size() - 1 and out[at + 1] == fav):
			at = 0 if out[1] != fav else out.size() - 1
		out[at] = fav
	return out

static func _family(h: String) -> String:
	return "plank" if h == "hops" else h

static func _add(g: Dictionary, piece: Array) -> void:
	(g.pieces as Array).append(piece)
	(g.tags as Array).append(str(g.tag))
	# Track the width the cursor has now (pieces with a width argument set it).
	match str(piece[0]):
		"flat", "ice", "boost":
			if piece.size() > 2 and float(piece[2]) > 0.0:
				g.w = float(piece[2])
		"ramp":
			if piece.size() > 3 and float(piece[3]) > 0.0:
				g.w = float(piece[3])
		"chute":
			if piece.size() > 3 and float(piece[3]) > 0.0:
				g.w = float(piece[3])
		"funnel":
			g.w = float(piece[2])
		"sweeper", "posts", "pusher":
			if piece.size() > 2 and float(piece[2]) > 0.0:
				g.w = float(piece[2])
		"tilt_deck":
			if piece.size() > 3 and float(piece[3]) > 0.0:
				g.w = float(piece[3])

static func _turn(g: Dictionary) -> void:
	g.tag = "turn"
	# The staircase: from -Z only right, from +X only left.
	var d: Vector3 = g.dir
	var side := 1 if d.z < -0.5 else -1
	if float(g.w) < 5.0:
		_add(g, ["funnel", 3.0, float(g.base_w)])
	# Flat ground before the corner: a marble coming off a drop lands and
	# can still brake and lean in.
	_add(g, ["flat", 3.5])
	_add(g, ["turn", side])
	g.dir = Vector3(1, 0, 0) if side == 1 else Vector3(0, 0, -1)
	g.turns = int(g.turns) + 1

## A wide flat with a checkpoint at its end: hazards start here.
static func _checkpoint(g: Dictionary, run := 3.0) -> void:
	var bw: float = g.base_w
	if absf(float(g.w) - bw) > 0.1:
		_add(g, ["funnel", 3.0, bw])
	_add(g, ["flat", run, bw])
	_add(g, ["checkpoint"])

static func _easy(g: Dictionary, kind: String) -> void:
	g.tag = "easy-" + kind
	var rng: RandomNumberGenerator = g.rng
	var drop: Array = g.drop
	match kind:
		"ramp":
			_add(g, ["ramp", rng.randf_range(9.0, 14.0), _range(rng, drop)])
			_add(g, ["boost", 5.0])
		"chute":
			var cw := float(g.base_w)
			_add(g, ["chute", rng.randf_range(14.0, 22.0), rng.randf_range(3.5, 6.0), cw])
			_add(g, ["boost", 4.5])
		"funnel_s":
			_add(g, ["funnel", 5.0, 4.0])
			_add(g, ["ramp", rng.randf_range(7.0, 10.0), _range(rng, drop)])
			_add(g, ["funnel", 4.0, float(g.base_w)])
		"zigzag":
			# Two quick corners (the heading comes back): brake, lean, lean.
			_turn(g)
			g.tag = "easy-" + kind
			_add(g, ["flat", 2.0])
			_turn(g)
			g.tag = "easy-" + kind
			_add(g, ["ramp", rng.randf_range(7.0, 10.0), _range(rng, drop)])
		"steps_e":
			for k in range(2):
				_add(g, ["drop", rng.randf_range(0.8, 1.2)])
				_add(g, ["flat", rng.randf_range(4.5, 5.5)])
			_add(g, ["flat", 3.0])

static func _hazard(g: Dictionary, kind: String) -> void:
	g.tag = kind
	var rng: RandomNumberGenerator = g.rng
	var bw: float = g.base_w
	match kind:
		"plank":
			_checkpoint(g, 4.0)
			var pw := rng.randf_range(float(PLANK_W[0]), float(PLANK_W[1]))
			var pl := rng.randf_range(PLANK_LEN_MIN, plank_max(pw))
			_add(g, ["funnel", 4.0, pw + 0.4])
			_add(g, ["bridge", pl, pw])
			_add(g, ["funnel", 3.0, bw])
			_add(g, ["flat", 3.0])
		"hops":
			# Two short planks with a small island between.
			_checkpoint(g, 4.0)
			# Wider planks than a lone one, and an island long enough to
			# straighten up on before the second (a masher came off the first
			# one zigzagging and fell off the second).
			var hw := rng.randf_range(3.0, float(PLANK_W[1]))
			var top := minf(5.5, plank_max(hw))
			_add(g, ["funnel", 4.0, hw + 0.4])
			_add(g, ["bridge", rng.randf_range(4.0, top), hw])
			_add(g, ["flat", rng.randf_range(2.5, 3.0), 4.8])
			_add(g, ["funnel", 2.0, hw + 0.4])
			_add(g, ["bridge", rng.randf_range(4.0, top), hw])
			_add(g, ["funnel", 3.0, bw])
			_add(g, ["flat", 3.0])
		"sweeper":
			_checkpoint(g, 3.0)
			# The arm reaches past the side edges: meet it there and you go
			# over. Slip through behind it or wait at the entry.
			var spin := _range(rng, SWEEP_SPIN) * (1.0 if rng.randf() < 0.5 else -1.0)
			_add(g, ["funnel", 3.0, SWEEP_W])
			_add(g, ["sweeper", 10.0, SWEEP_W, spin, rng.randf_range(0.0, TAU), SWEEP_ARM])
			_add(g, ["funnel", 5.0, bw])
		"pusher":
			_checkpoint(g, 3.0)
			_add(g, ["funnel", 2.0, PUSH_W])
			_add(g, ["pusher", _range(rng, PUSH_LEN), PUSH_W, 3, _range(rng, PUSH_OMEGA), rng.randf_range(0.0, TAU)])
			_add(g, ["flat", 2.0])
			_add(g, ["funnel", 2.0, bw])
		"tilt":
			_checkpoint(g, 3.0)
			var tw := _range(rng, TILT_W)
			var deg := _range(rng, TILT_DEG) * (1.0 if rng.randf() < 0.5 else -1.0)
			_add(g, ["funnel", 3.0, tw])
			_add(g, ["tilt_deck", _range(rng, TILT_LEN), deg])
			# A wide run-out: a masher came off the low side at the end and
			# ran straight off a narrow flat after it, again and again.
			_add(g, ["flat", 4.0, maxf(bw, 7.5)])
			_add(g, ["funnel", 3.0, bw])
		"posts":
			_checkpoint(g, 3.0)
			# Wider than the track, the outer posts in from the edges: a lane
			# of 1.4 m or more on either side and between the posts, so a
			# bounce off a post is a scare, not a fall.
			_add(g, ["funnel", 3.0, 8.0])
			_add(g, ["posts", rng.randf_range(10.0, 13.0), 8.0, rng.randi_range(2, 3), 0.22])
			_add(g, ["funnel", 4.0, bw])
		"ice":
			_checkpoint(g, 3.0)
			_add(g, ["ice", rng.randf_range(8.0, 12.0), maxf(5.5, bw)])
			_add(g, ["flat", 4.0, bw])
		"jump":
			_checkpoint(g, 3.0)
			_add(g, ["flat", rng.randf_range(4.0, 6.0)])
			_add(g, ["kicker", 2.5, 0.5])
			_add(g, ["gap", _range(rng, JUMP_GAP)])
			_add(g, ["drop", rng.randf_range(1.0, 1.4)])
			# A long, wide landing: a masher came down crooked and rolled
			# off a 6 m pad again and again.
			_add(g, ["flat", 7.5, maxf(7.5, bw)])
			_add(g, ["funnel", 3.0, bw])
		"narrows":
			_checkpoint(g, 3.0)
			var nw := _range(rng, NARROW_W)
			_add(g, ["funnel", 5.0, nw])
			_add(g, ["ramp", rng.randf_range(8.0, 12.0), rng.randf_range(1.5, 2.5)])
			_add(g, ["flat", rng.randf_range(3.0, 5.0)])
			_add(g, ["funnel", 4.0, bw])
		"cut", "leap":
			# A corner with a plank across the void inside it: go round
			# (safe, as any corner) or take the plank (shorter, no rails).
			_checkpoint(g, 3.0)
			var d: Vector3 = g.dir
			var side := 1 if d.z < -0.5 else -1
			var reach := _range(rng, CUT_REACH)
			var cw := _range(rng, CUT_W if kind == "cut" else LEAP_W)
			var jump := _range(rng, LEAP_GAP) if kind == "leap" else 0.0
			# A run down to the corner: a respawn right before a corner
			# had players cutting it from a standstill.
			_add(g, ["ramp", rng.randf_range(7.0, 9.0), rng.randf_range(1.0, 1.5)])
			var lip := _range(rng, LEAP_STEP) if kind == "leap" else 0.0
			_add(g, ["corner_cut", side, reach + 1.5, reach, cw, jump, false, lip])
			g.dir = Vector3(1, 0, 0) if side == 1 else Vector3(0, 0, -1)
			g.turns = int(g.turns) + 1
		"steps":
			_checkpoint(g, 3.0)
			for k in range(3):
				_add(g, ["drop", rng.randf_range(1.0, 1.5)])
				_add(g, ["flat", rng.randf_range(5.0, 6.0)])
			# Down the stairs you fly: ground to brake on before what's next.
			_add(g, ["flat", 3.0])

## Par (seconds): about what a casual player takes, from length and hazards.
static func _par(length: float, hazards: Array) -> float:
	var extra := 0.0
	for h: String in hazards:
		match h:
			"sweeper", "pusher": extra += 3.0
			"plank", "posts": extra += 2.0
			_: extra += 1.0
	return float(roundi(length / 5.2 + extra))

static func _blurb(hazards: Array) -> String:
	var counts := {}
	var order: Array = []
	for h: String in hazards:
		if not counts.has(h):
			order.append(h)
		counts[h] = int(counts.get(h, 0)) + 1
	var parts: Array = []
	for h: String in order:
		var say: Array = SAY[h]
		parts.append(say[0] if counts[h] == 1 else say[1])
	var text := ""
	for i in range(parts.size()):
		if i > 0:
			text += " and " if i == parts.size() - 1 else ", "
		text += str(parts[i])
	return text.substr(0, 1).to_upper() + text.substr(1) + "."

static func _range(rng: RandomNumberGenerator, r: Array) -> float:
	return rng.randf_range(float(r[0]), float(r[1]))

static func _weighted(rng: RandomNumberGenerator, w: Dictionary) -> String:
	var total := 0
	for k: String in w:
		total += int(w[k])
	var roll := rng.randi_range(1, total)
	for k: String in w:
		roll -= int(w[k])
		if roll <= 0:
			return k
	return str(w.keys()[0])
