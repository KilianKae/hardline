extends SceneTree
## Dropline playtest harness (headless, no network): races "human-like"
## players on courses and reports where they fall, how long courses take
## and how often marbles knock. A human model is a MarbleBot whose push is
## seen through a human's hands: a reaction delay (it acts on a state a few
## ticks old), keys or a stick, and a greed factor (rolls faster than is
## safe). Keys come two ways: "mash" holds a full push in one of the 8
## directions whenever it wants to steer at all; "tap" taps the keys (each
## press at least MIN_TAP ticks) so that on average it pushes as hard as it
## means to, as a player who taps to steer does.
##   $GODOT --headless --path . -s res://tests/marble_playtest.gd
##   ... -- --course=copper --runs=20 --verbose
##   ... -- --gen=0..199 --runs=3 --csv=test-output/gen.csv   (generated courses)

const P := preload("res://scripts/marble/marble_physics.gd")
const DT := 1.0 / 60.0
const MIN_TAP := 6
## MarbleServer.TIME_LIMIT (the server script needs autoloads to load).
const TIME_LIMIT := 2.5

## name, reaction ticks, input ("mash", "tap", "stick"), greed (speed x), bot skill
const MODELS := [
	["kid-mash", 14, "mash", 1.25, 0],
	["casual-tap", 11, "tap", 1.12, 1],
	["casual-stick", 11, "stick", 1.12, 1],
	["good-stick", 8, "stick", 1.05, 2],
]

var _runs := 12
var _verbose := false
## --fast-lanes: the models take every shortcut plank (its risk).
var _fast_lanes := false
## --bot-risk=X: the chance a field bot takes each shortcut (default: by skill).
var _bot_risk := -1.0
var _only := ""
var _gen := []
var _csv := ""
var _models := []
var _fields := [77, 5, 13, 21]
## Over all courses run: falls per model per feature, courses per feature.
var _feat_falls := {}
var _feat_seen := {}
var _sweep_w := [2.2, 2.6, 3.0]
var _sweep_l := [6.0, 8.0, 10.0, 13.0]

func _init() -> void:
	_models = MODELS.duplicate()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--runs="):
			_runs = arg.substr(7).to_int()
		elif arg.begins_with("--course="):
			_only = arg.substr(9)
		elif arg.begins_with("--gen="):
			var r := arg.substr(6).split("..")
			var a := r[0].to_int()
			var b := r[r.size() - 1].to_int()
			for sd in range(a, b + 1):
				_gen.append(sd)
		elif arg.begins_with("--csv="):
			_csv = arg.substr(6)
		elif arg.begins_with("--fields="):
			_fields = []
			for f in arg.substr(9).split(","):
				if f != "":
					_fields.append(f.to_int())
		elif arg.begins_with("--models="):
			var want := arg.substr(9).split(",")
			_models = MODELS.filter(func(m: Array) -> bool: return want.has(str(m[0])))
		elif arg.begins_with("--sweep-w="):
			_sweep_w = Array(arg.substr(10).split(",")).map(func(x: String) -> float: return x.to_float())
		elif arg.begins_with("--sweep-l="):
			_sweep_l = Array(arg.substr(10).split(",")).map(func(x: String) -> float: return x.to_float())
		elif arg == "--verbose":
			_verbose = true
		elif arg == "--fast-lanes":
			_fast_lanes = true
		elif arg.begins_with("--bot-risk="):
			_bot_risk = arg.substr(11).to_float()
	var rows: Array = []
	if OS.get_cmdline_user_args().has("--plank-sweep"):
		_plank_sweep()
	elif not _gen.is_empty():
		for sd: int in _gen:
			rows.append(run_course(CourseGen.id_for(sd)))
	else:
		for id: String in CourseDefs.ids():
			if _only != "" and id != _only:
				continue
			rows.append(run_course(id))
	if _csv != "":
		_write_csv(rows)
	if rows.size() > 1:
		_summary(rows)
	quit(0)

## Across courses: how many meet the targets, and falls per feature.
func _summary(rows: Array) -> void:
	print("== summary over %d courses (%d runs per model)" % [rows.size(), _runs])
	for m: Array in _models:
		var k := str(m[0])
		var falls: Array = rows.map(func(r: Dictionary) -> float: return float(r[k + "_falls"]))
		falls.sort()
		var rare := falls.filter(func(f: float) -> bool: return f <= 0.5).size()
		var dnf := rows.filter(func(r: Dictionary) -> bool: return int(r[k + "_dnf"]) > 0).size()
		var mean := 0.0
		for f: float in falls:
			mean += f
		print("  %-14s falls/run mean %.2f, median %.2f, worst %.2f; courses with <=0.5 falls/run %d/%d; courses with a dnf %d" % [
			k, mean / falls.size(), falls[falls.size() / 2], falls[falls.size() - 1], rare, rows.size(), dnf])
	if not _fields.is_empty():
		var bots_ok := rows.filter(func(r: Dictionary) -> bool: return int(r.bot_dnf) == 0 and float(r.bot_last) <= float(r.limit)).size()
		var slack: Array = rows.map(func(r: Dictionary) -> float: return float(r.bot_last) / float(r.limit))
		slack.sort()
		print("  bot fields: all 8 finish inside the time limit on %d/%d courses; last finisher at most %.0f%% of the limit" % [
			bots_ok, rows.size(), slack[slack.size() - 1] * 100.0])
	print("  falls per run of a course with the feature (feature: courses with it):")
	var feats: Array = _feat_seen.keys()
	feats.sort()
	for f: String in feats:
		var line := "    %-16s %4d " % [f, int(_feat_seen[f])]
		for m: Array in _models:
			var k := str(m[0])
			var n := float((_feat_falls.get(k, {}) as Dictionary).get(f, 0))
			line += "  %s %.2f" % [k, n / (float(_feat_seen[f]) * _runs)]
		print(line)

## Path sample -> the piece it belongs to ("ramp#3"), from a course def.
static func pieces_of(d: Dictionary) -> PackedStringArray:
	var c := MarbleCourse.new()
	var s: Array = d.start
	c.begin(s[0], s[1], float(s[2]))
	var names := PackedStringArray()
	for i in range(c.path.size()):
		names.append("start")
	var k := 0
	var tags: Array = d.get("tags", [])
	for piece: Array in d.pieces:
		c.callv(str(piece[0]), piece.slice(1))
		k += 1
		# Generated courses: the section's feature first ("plank:bridge#12").
		var name := "%s#%d" % [piece[0], k]
		if k - 1 < tags.size():
			name = "%s:%s" % [tags[k - 1], name]
		while names.size() < c.path.size():
			names.append(name)
	return names

## Every model on one course (by id), then fields of bots. Returns a row of stats.
func run_course(id: String) -> Dictionary:
	var d := CourseDefs.def(id)
	var c := CourseDefs.build(id)
	if _fast_lanes:
		d = d.duplicate(true)
		for piece: Array in d.pieces:
			if str(piece[0]) == "corner_cut":
				piece[6] = true
		c = CourseDefs.make(d, id)
	return run_def(c, d, id)

func run_def(c: MarbleCourse, d: Dictionary, id: String) -> Dictionary:
	var pieces := pieces_of(d)
	var row := {"id": id, "name": c.name, "theme": c.theme, "length": c.length(), "par": c.par,
		"features": "+".join(PackedStringArray(d.get("features", [])))}
	print("== %s (%s, %s) %.0f m, par %.0f  %s" % [id, c.name, c.theme, c.length(), c.par, c.blurb])
	var seen_tags := {}
	for tg: String in d.get("tags", ["classic"]):
		seen_tags[tg] = true
	for tg: String in seen_tags:
		_feat_seen[tg] = int(_feat_seen.get(tg, 0)) + 1
	row.tags = "|".join(PackedStringArray(seen_tags.keys()))
	for m: Array in _models:
		var falls_at := {}
		var times: Array = []
		var falls := 0
		var dnf := 0
		var resets := 0
		if not _feat_falls.has(str(m[0])):
			_feat_falls[str(m[0])] = {}
		var ff: Dictionary = _feat_falls[str(m[0])]
		for run in range(_runs):
			var r := solo(c, m, 101 + run * 7, pieces)
			falls += int(r.falls)
			resets += int(r.resets)
			for f: String in r.where:
				falls_at[f] = int(falls_at.get(f, 0)) + 1
				var tag := f.get_slice(":", 0) if f.contains(":") else "classic"
				ff[tag] = int(ff.get(tag, 0)) + 1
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
		row[str(m[0]) + "_falls"] = float(falls) / _runs
		row[str(m[0]) + "_med"] = med
		row[str(m[0]) + "_dnf"] = dnf
		row[str(m[0]) + "_top"] = str(spots[0]) if not spots.is_empty() else ""
		var by_tag := {}
		for sp: String in spots:
			var tag := sp.get_slice(":", 0) if sp.contains(":") else "classic"
			by_tag[tag] = int(by_tag.get(tag, 0)) + int(falls_at[sp])
		var parts := PackedStringArray()
		for tg: String in by_tag:
			parts.append("%s=%d" % [tg, by_tag[tg]])
		row[str(m[0]) + "_where"] = "|".join(parts)
	# Full fields of normal bots (a few seeds): knocks, pile-ups, stalls.
	var bot_last := 0.0
	var bot_dnf := 0
	var bot_falls := 0
	for seed: int in _fields:
		var field := _field(c, 8, 1, seed, pieces)
		bot_last = maxf(bot_last, field.last if field.finished == 8 else c.par * 3.0)
		bot_dnf += 8 - int(field.finished)
		bot_falls += int(field.falls)
		print("  field of 8 bots (seed %d): %d finish, first %.1f last %.1f s, %d falls (%s), %d knock events, %d >=2.5 m/s, %d >=4 m/s" % [
			seed, field.finished, field.first, field.last, field.falls, ", ".join(field.where), field.knocks, field.mid, field.loud])
	row.bot_last = bot_last
	row.bot_dnf = bot_dnf
	row.bot_falls = float(bot_falls) / maxf(1.0, _fields.size() * 8.0)
	row.limit = c.par * TIME_LIMIT
	return row

## Planks alone: one plank of each length x width, reached from a standing
## start at a checkpoint ("rest") or straight off a ramp ("fast"); falls on
## the plank per crossing, per model. Sets the generator's plank caps.
func _plank_sweep() -> void:
	_fields = []
	print("plank sweep: falls per run on the plank (runs %d)" % _runs)
	for approach: String in ["rest", "fast"]:
		for w: float in _sweep_w:
			for l: float in _sweep_l:
				var pieces: Array = [["flat", 4.0], ["ramp", 10.0, 2.5], ["flat", 4.0, 6.0], ["checkpoint"]]
				if approach == "fast":
					pieces += [["ramp", 12.0, 3.0]]
				pieces += [["funnel", 4.0, w + 0.4], ["bridge", l, w], ["funnel", 3.0, 6.0], ["flat", 3.0], ["checkpoint"],
					["ramp", 10.0, 2.0], ["flat", 3.0], ["checkpoint"], ["ramp", 8.0, 2.0], ["finish_line", 8.0, 7.0]]
				var d := {"name": "plank", "theme": "dusk", "par": 30.0, "blurb": "", "start": [Vector3(0, 60, 0), Vector3(1, 0, 0), 7.0], "pieces": pieces}
				var c := CourseDefs.make(d, "plank")
				var names := pieces_of(d)
				var line := "  %-4s w %.1f l %4.1f |" % [approach, w, l]
				for m: Array in _models:
					var on_plank := 0
					var dnf := 0
					for run in range(_runs):
						var r := solo(c, m, 101 + run * 7, names)
						if r.time < 0.0:
							dnf += 1
						for f: String in r.where:
							if f.begins_with("bridge") or f.begins_with("funnel"):
								on_plank += 1
					line += "  %s %.2f%s" % [m[0], float(on_plank) / _runs, " (dnf %d)" % dnf if dnf > 0 else ""]
				print(line)

func _write_csv(rows: Array) -> void:
	if rows.is_empty():
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://test-output"))
	var f := FileAccess.open(_csv if _csv.begins_with("/") else "res://" + _csv, FileAccess.WRITE)
	var keys: Array = rows[0].keys()
	f.store_line(",".join(PackedStringArray(keys)))
	for r: Dictionary in rows:
		var cells := PackedStringArray()
		for k: String in keys:
			cells.append(str(r.get(k, "")).replace(",", ";"))
		f.store_line(",".join(cells))
	f.close()

## One human-model marble alone on the course.
func solo(c: MarbleCourse, m: Array, seed: int, pieces: PackedStringArray) -> Dictionary:
	var bot := MarbleBot.new(int(m[4]), seed)
	# A player model keeps to the centre line (with --fast-lanes, that runs
	# over every shortcut plank); only the bot fields pick shortcuts.
	bot.risk = 0.0
	var st := P.MarbleState.new()
	P.place(st, c, c.grid(seed % 8), seed % 8)
	var delay := int(m[1])
	var hands := str(m[2])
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
	var tap := Tapper.new()
	var last_v := Vector3.ZERO
	var last_i := 0
	while t < c.par * 3.0:
		# The human sees the past: think on a copy of the state `delay` ticks old.
		hist.append(st.copy())
		if hist.size() > delay + 1:
			hist.pop_front()
		var seen: P.MarbleState = hist[0]
		var push := Vector2.ZERO
		if not st.falling():
			var saved := seen.copy()
			# Greedy players push harder along their roll than the bot would.
			saved.vel *= 1.0 / greed
			push = bot.think(saved, c, [saved], DT, t - delay * DT).limit_length(1.0)
			# Hands are jittery.
			push = (push + Vector2(rng.randf_range(-0.08, 0.08), rng.randf_range(-0.08, 0.08))).limit_length(1.0)
			if hands == "mash":
				push = _keys(push, axes)
			elif hands == "tap":
				push = tap.keys(push, axes)
		var buttons := 0
		if st.grounded and st.vel.length() < 0.3 and not st.finished:
			still += 1
			if still > 180:
				buttons = P.BTN_RESET
				resets += 1
				still = 0
		else:
			still = 0
		P.step(st, push, DT, c, t, buttons)
		if st.events & P.EV_FALL and buttons == 0:
			falls += 1
			where.append(pieces[clampi(st.idx, 0, pieces.size() - 1)])
			if _verbose:
				var lat := _lateral(c, st)
				print("    fall %s: %s at sample %d, %.1f m off centre (width %.1f), speed %.1f, last on ground %s" % [
					m[0], pieces[clampi(st.idx, 0, pieces.size() - 1)], st.idx, lat, c.widths[st.idx], Vector2(last_v.x, last_v.z).length(), pieces[clampi(last_i, 0, pieces.size() - 1)]])
		if st.grounded:
			last_v = st.vel
			last_i = st.idx
		if st.events & P.EV_RESPAWN:
			hist.clear()
		if st.finished:
			return {"time": t, "falls": falls, "where": where, "resets": resets}
		t += DT
	if _verbose:
		print("    dnf: ended at %s (sample %d/%d, %s) vel %s" % [st.pos, st.idx, c.path.size(), pieces[clampi(st.idx, 0, pieces.size() - 1)], st.vel])
	return {"time": -1.0, "falls": falls, "where": where, "resets": resets}

## Keys tapped to steer: per screen axis a key is up, down or off, held at
## least MIN_TAP ticks, chosen so that on average it pushes as meant
## (a sigma-delta, as a tapping thumb does).
class Tapper:
	var key := [0, 0]
	var held := [99, 99]
	var err := [0.0, 0.0]

	func keys(push: Vector2, axes: Array) -> Vector2:
		var right: Vector2 = axes[0]
		var up: Vector2 = axes[1]
		var want := [push.dot(right), push.dot(up)]
		# What the keys push now, per screen axis (a diagonal is 0.71 each way).
		var out := Vector2(float(key[0]), float(key[1])).limit_length(1.0)
		for a in range(2):
			err[a] = clampf(float(err[a]) + float(want[a]) - out[a], -2.0, 2.0)
		for a in range(2):
			if held[a] >= MIN_TAP:
				# The key that pays the error back over the next press, and
				# never the opposite of where the player means to go.
				var aim: float = float(want[a]) + float(err[a]) / MIN_TAP
				var k := clampi(roundi(aim), -1, 1)
				if absf(float(want[a])) > 0.25 and k != 0 and signf(float(k)) != signf(float(want[a])):
					k = 0
				if k != key[a]:
					key[a] = k
					held[a] = 0
			held[a] += 1
		# As MarbleLocal.stick(): two keys make a diagonal of length 1.
		return (right * float(key[0]) + up * float(key[1])).limit_length(1.0)

## Signed distance off the centre line (metres, + = the traveller's right).
static func _lateral(c: MarbleCourse, st: P.MarbleState) -> float:
	var i := clampi(st.idx, 0, c.path.size() - 1)
	var d := c.dirs[i]
	var off := st.pos - c.path[i]
	return off.dot(d.cross(Vector3.UP).normalized())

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
		var b := MarbleBot.new(skill, seed + i)
		b.risk = _bot_risk
		bots.append(b)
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
