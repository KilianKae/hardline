extends SceneTree
## Dropline playtest harness (headless, no network): races "human-like"
## players on every course and reports where they fall, how long courses
## take and how often marbles knock. A human model is a MarbleBot whose push
## is seen through a human's hands: a reaction delay (it acts on a state a
## few ticks old), keyboard keys (8 screen directions, all or nothing) or a
## stick, and a greed factor (rolls faster than is safe).
##   $GODOT --headless --path . -s res://tests/marble_playtest.gd
##   ... -- --course=copper --runs=20 --verbose

const P := preload("res://scripts/marble/marble_physics.gd")
const DT := 1.0 / 60.0

## name, reaction ticks, keys (true) or stick, greed (speed x), bot skill,
## key ramp (seconds a key takes to reach a full push; 0 = instant)
const MODELS := [
	["kid-keys", 14, true, 1.25, 0, 0.0],
	["casual-keys", 11, true, 1.12, 1, 0.0],
	["casual-stick", 11, false, 1.12, 1, 0.0],
	["good-stick", 8, false, 1.05, 2, 0.0],
]

## The key ramp the game uses (MarbleLocal.KEY_RAMP), or this for a test.
var key_ramp := 0.12

var _runs := 12
var _verbose := false
var _only := ""

func _init() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--runs="):
			_runs = arg.substr(7).to_int()
		elif arg.begins_with("--course="):
			_only = arg.substr(9)
		elif arg == "--verbose":
			_verbose = true
	for id: String in CourseDefs.ids():
		if _only != "" and id != _only:
			continue
		_course(id)
	quit(0)

## Path sample -> the piece it belongs to ("ramp#3"), from the course def.
func _pieces(id: String) -> PackedStringArray:
	var d: Dictionary = CourseDefs.DEFS[id]
	var c := MarbleCourse.new()
	var s: Array = d.start
	c.begin(s[0], s[1], float(s[2]))
	var names := PackedStringArray()
	for i in range(c.path.size()):
		names.append("start")
	var k := 0
	for piece: Array in d.pieces:
		c.callv(str(piece[0]), piece.slice(1))
		k += 1
		while names.size() < c.path.size():
			names.append("%s#%d" % [piece[0], k])
	return names

func _course(id: String) -> void:
	var c := CourseDefs.build(id)
	var pieces := _pieces(id)
	print("== %s (%s) %.0f m, par %.0f" % [id, c.name, c.length(), c.par])
	for m: Array in MODELS:
		var falls_at := {}
		var times: Array = []
		var falls := 0
		var dnf := 0
		var resets := 0
		for run in range(_runs):
			var r := _solo(c, m, 101 + run * 7, pieces)
			falls += int(r.falls)
			resets += int(r.resets)
			for f: String in r.where:
				falls_at[f] = int(falls_at.get(f, 0)) + 1
			if r.time > 0.0:
				times.append(r.time)
			else:
				dnf += 1
		times.sort()
		var med: float = times[times.size() / 2] if not times.is_empty() else -1.0
		var worst: float = times[times.size() - 1] if not times.is_empty() else -1.0
		var spots: Array = falls_at.keys()
		spots.sort_custom(func(a: String, b: String) -> bool: return int(falls_at[a]) > int(falls_at[b]))
		var top := []
		for sp: String in spots.slice(0, 5):
			top.append("%s x%d" % [sp, falls_at[sp]])
		print("  %-16s falls/run %.2f  median %.1f s  worst %.1f s  dnf %d  stuck-resets %d  | %s" % [
			m[0], float(falls) / _runs, med, worst, dnf, resets, ", ".join(top)])
	# Full fields of normal bots (a few seeds): knocks, pile-ups, stalls.
	for seed in [77, 5, 13, 21]:
		var field := _field(c, 8, 1, seed, pieces)
		print("  field of 8 bots (seed %d): %d finish, first %.1f last %.1f s, %d falls (%s), %d knock events, %d >=2.5 m/s, %d >=4 m/s" % [
			seed, field.finished, field.first, field.last, field.falls, ", ".join(field.where), field.knocks, field.mid, field.loud])

## One human-model marble alone on the course.
func _solo(c: MarbleCourse, m: Array, seed: int, pieces: PackedStringArray) -> Dictionary:
	var bot := MarbleBot.new(int(m[4]), seed)
	var st := P.MarbleState.new()
	P.place(st, c, c.grid(seed % 8), seed % 8)
	var delay := int(m[1])
	var keys := bool(m[2])
	var greed := float(m[3])
	var hist: Array = []
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var t := 0.0
	var falls := 0
	var resets := 0
	var where: Array = []
	var still := 0
	var axes := _screen_axes()
	var pending := Vector2.ZERO
	var ramp := float(m[5]) if float(m[5]) >= 0.0 else key_ramp
	while t < c.par * 3.0:
		# The human sees the past: think on a copy of the state `delay` ticks old.
		hist.append(st.copy())
		if hist.size() > delay + 1:
			hist.pop_front()
		var seen: P.MarbleState = hist[0]
		var push := Vector2.ZERO
		if not st.falling():
			var saved := seen.copy()
			saved.vel *= 1.0 / greed
			push = bot.think(saved, c, [saved], DT, t - delay * DT)
			# Greedy players push harder along their roll than the bot would.
			push = push.limit_length(1.0)
			if keys:
				push = _keys(push, axes)
			# Hands are jittery.
			push = (push + Vector2(rng.randf_range(-0.08, 0.08), rng.randf_range(-0.08, 0.08))).limit_length(1.0)
		if keys and ramp > 0.0:
			pending = pending.move_toward(push, DT / ramp)
		else:
			pending = push
		var buttons := 0
		if st.grounded and st.vel.length() < 0.3 and not st.finished:
			still += 1
			if still > 180:
				buttons = P.BTN_RESET
				resets += 1
				still = 0
		else:
			still = 0
		P.step(st, pending, DT, c, t, buttons)
		if st.events & P.EV_FALL and buttons == 0:
			falls += 1
			where.append(pieces[clampi(st.idx, 0, pieces.size() - 1)])
		if st.events & P.EV_RESPAWN:
			hist.clear()
		if st.finished:
			return {"time": t, "falls": falls, "where": where, "resets": resets}
		t += DT
	if _verbose:
		print("    dnf: ended at %s (sample %d/%d, %s) vel %s" % [st.pos, st.idx, c.path.size(), pieces[clampi(st.idx, 0, pieces.size() - 1)], st.vel])
	return {"time": -1.0, "falls": falls, "where": where, "resets": resets}

## MarbleCamera.screen_axes() without loading the camera (it needs autoloads).
static func _screen_axes() -> Array:
	var b := Basis.from_euler(Vector3(deg_to_rad(-35.0), deg_to_rad(45.0), 0.0))
	return [Vector2(b.x.x, b.x.z).normalized(), Vector2(-b.z.x, -b.z.z).normalized()]

## A stick push as keys: none, or one of 8 screen directions at full push.
static func _keys(push: Vector2, axes: Array) -> Vector2:
	if push.length() < 0.35:
		return Vector2.ZERO
	var right: Vector2 = axes[0]
	var up: Vector2 = axes[1]
	var sx := push.dot(right)
	var sy := push.dot(up)
	var ang := atan2(sy, sx)
	var oct := roundi(ang / (PI / 4.0))
	var a := oct * PI / 4.0
	var s := Vector2(cos(a), sin(a))
	return (right * s.x + up * s.y).normalized()

func _field(c: MarbleCourse, count: int, skill: int, seed: int, pieces: PackedStringArray) -> Dictionary:
	var states: Array = []
	var bots: Array = []
	for i in range(count):
		var st := P.MarbleState.new()
		P.place(st, c, c.grid(i), i)
		states.append(st)
		bots.append(MarbleBot.new(skill, seed + i))
	var finished := 0
	var first := 0.0
	var last := 0.0
	var falls := 0
	var where: Array = []
	var knocks := 0
	var loud := 0
	var mid := 0
	var t := 0.0
	while t < c.par * 3.0 and finished < count:
		for i in range(count):
			var st: P.MarbleState = states[i]
			var push: Vector2 = (bots[i] as MarbleBot).think(st, c, states, DT, t)
			P.step(st, push, DT, c, t)
			if st.events & P.EV_FALL:
				falls += 1
				where.append(pieces[clampi(st.idx, 0, pieces.size() - 1)])
			if st.events & P.EV_FINISH:
				finished += 1
				if finished == 1:
					first = t
				last = t
		for h: Array in P.knock_all(states):
			knocks += 1
			if float(h[2]) >= 4.0:
				loud += 1
			if float(h[2]) >= 2.5:
				mid += 1
		t += DT
	return {"finished": finished, "first": first, "last": last, "falls": falls, "where": where, "knocks": knocks, "loud": loud, "mid": mid}
