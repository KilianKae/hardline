extends SceneTree
## People at the keyboard, not bots (headless). Each run puts two modelled
## players on the two keyboard halves (W A S D Q and the arrows), sending real
## key events through Godot's `Input` into the game's own `StackLocal`, plus an
## easy, a normal and a hard bot dealt the same blocks for comparison.
##
##   $GODOT --headless --fixed-fps 60 --frame-delay 0 --path . -s res://tests/stack_feel_test.gd -- --mode=race --runs=8
##
## A modelled player looks at the screen every reaction time (with jitter),
## takes a moment to pick a spot (a fair spot, not the best: their judgement
## is noisy), then taps TURN, taps or holds a direction key (a held key
## repeats; they let go a look late and correct an overshoot) and, if they are
## the kind that does, holds DROP until the piece is a few cells above the
## tower. Taps last 70-150 ms, so a slow tap can repeat by accident.
##
## Profiles: novice (0.42 s looks, rough judgement, never drops), casual
## (0.30 s), expert (0.20 s), idle (never touches a key: must almost never
## beat the easy bot dealt the same blocks). Options: --mode=race|survival, --runs=<n> (pairs
## of players per profile), --limit=<s>, --seed=<n>, --profiles=novice,casual,
## --log (every piece). Prints one line per run and a `[stack-feel]` summary
## per profile and bot skill; exit code 1 when an expert can't reach the ribbon
## or a casual player can't outlast an easy bot in survival (most runs).

## Seconds that count as the early part of a round (control stats).
const EARLY := 60.0

const PROFILES := {
	"novice": {"react": 0.42, "think": 0.55, "noise": 3.0, "anticip": 0, "drop": 0.0, "tap": Vector2(0.08, 0.16)},
	"casual": {"react": 0.30, "think": 0.40, "noise": 1.8, "anticip": 1, "drop": 3.5, "tap": Vector2(0.07, 0.13)},
	"expert": {"react": 0.20, "think": 0.25, "noise": 0.9, "anticip": 1, "drop": 2.5, "tap": Vector2(0.06, 0.11)},
	"idle": {"idle": true, "react": 1.0, "think": 1.0, "noise": 0.0, "anticip": 0, "drop": 0.0, "tap": Vector2(0.1, 0.1)},
}
## Most of the runs an idle player may beat the easy bot in. Head to head with
## one easy bot it lands near 0.08 (3-5 of 40, the physics is chaotic); in real
## games against three easy bots idle won 2 rounds of 34.
const IDLE_WIN_MAX := 0.15
const KEYS := {
	"keys_a": {"left": KEY_A, "right": KEY_D, "turn": KEY_W, "back": KEY_Q, "drop": KEY_S},
	"keys_b": {"left": KEY_LEFT, "right": KEY_RIGHT, "turn": KEY_UP, "back": KEY_PERIOD, "drop": KEY_DOWN},
}

class Human:
	var who := ""
	var dev := "keys_a"
	var p: Dictionary
	var tower: StackTower
	var local: StackLocal
	var eyes: StackBot
	var rng := RandomNumberGenerator.new()
	var t := 0.0
	var next_look := 0.0
	var plan_n := -1
	var target_x := 0.0
	var target_ang := 0.0
	var land_y := 0.0
	var holding := ""  # direction key held down ("left"/"right"), or ""
	var dropping := false
	var releases := {}  # key name -> time to let go (taps)
	var taps := 0
	var log := false
	var plans := {}  # piece n -> [target x, target angle, landing, score]
	# Control quality: seconds from a piece's spawn to lined up, and
	# direction reversals (overshoots corrected).
	var spawned_at := 0.0
	var aligned_n := -1
	var align_sum := 0.0
	var aligned := 0
	# Pieces seen and lined up in time, in the first EARLY s and after
	# (in survival: is the beat too quick for this player?).
	var seen := [0, 0]
	var in_time := [0, 0]
	var last_dir := ""
	var reversals := 0

	func _key(name: String, down: bool) -> void:
		var ev := InputEventKey.new()
		var k: int = KEYS[dev][name]
		ev.keycode = k
		ev.physical_keycode = k
		ev.pressed = down
		Input.parse_input_event(ev)

	func _tap(name: String, delay := 0.0) -> void:
		if releases.has(name):
			return
		_key(name, true)
		taps += 1
		var tr: Vector2 = p.tap
		releases[name] = t + delay + rng.randf_range(tr.x, tr.y)

	func release_all() -> void:
		for k: String in ["left", "right", "turn", "back", "drop"]:
			_key(k, false)
		releases.clear()
		holding = ""
		dropping = false

	func update(dt: float) -> void:
		t += dt
		if bool(p.get("idle", false)):
			return
		for k: String in releases.keys():
			if t >= float(releases[k]):
				_key(k, false)
				releases.erase(k)
		if t < next_look:
			return
		next_look = t + float(p.react) * rng.randf_range(0.8, 1.3)
		_look()

	func _look() -> void:
		var a := tower.active
		if a == null:
			if holding != "":
				_key(holding, false)
				holding = ""
			if dropping:
				_key("drop", false)
				dropping = false
			return
		if a.n != plan_n:
			plan_n = a.n
			spawned_at = t
			seen[0 if t < EARLY else 1] += 1
			last_dir = ""
			_plan()
			next_look = t + float(p.think) * rng.randf_range(0.8, 1.3)
			return
		var pos := tower.active_cells()
		# Turns still to do (TURN is a quarter turn clockwise: the angle drops).
		var q := int(round(wrapf(tower.active_angle() - target_ang, -PI, PI) / (PI * 0.5)))
		var sym := StackPieces.distinct_turns(a.kind)
		if sym == 1 or (sym == 2 and absi(q) == 2):
			q = 0
		if q != 0:
			_tap("turn" if q > 0 else "back")
			return
		var steps := int(round((target_x - pos.x) / StackTower.STEP))
		var dir := "right" if steps > 0 else "left"
		if steps != 0 and holding == "" and last_dir != "" and dir != last_dir:
			reversals += 1
		if steps != 0 and holding == "":
			last_dir = dir
		if steps == 0 and holding == "" and aligned_n != a.n:
			aligned_n = a.n
			aligned += 1
			align_sum += t - spawned_at
			in_time[0 if spawned_at < EARLY else 1] += 1
		if holding != "":
			var hd := 1 if holding == "right" else -1
			if steps * hd <= int(p.anticip):
				_key(holding, false)
				holding = ""
			return
		if absi(steps) >= 3:
			_key(dir, true)
			holding = dir
			return
		if steps != 0:
			_tap(dir)
			return
		# Lined up: drop fast, or let it fall.
		if float(p.drop) > 0.0:
			var low := INF
			for c in StackPieces.corners(a.kind, pos, tower.active_angle(), a.flags):
				low = minf(low, c.y)
			var want := low - land_y > float(p.drop)
			if want != dropping:
				_key("drop", want)
				dropping = want

	func _plan() -> void:
		var a := tower.active
		var surf := eyes.read_surface()
		var mass := eyes.tower_mass()
		var best := -INF
		var base := tower.active_angle()
		for r in range(StackPieces.distinct_turns(a.kind)):
			var ang := base - r * PI * 0.5
			var x := -5.0
			while x <= 5.001:
				var sc: Array = StackBot.score(a.kind, a.flags, x, ang, surf, mass)
				if float(sc[0]) > -INF:
					var s := float(sc[0]) + rng.randf_range(-1.0, 1.0) * float(p.noise) - (0.4 if r == 2 else 0.0)
					if s > best:
						best = s
						target_x = x
						target_ang = ang
						land_y = float(sc[1])
				x += StackTower.STEP
		plans[a.n] = [target_x, target_ang, land_y, best]
		if log:
			print("  %s n%d kind %d -> x %.1f ang %.2f" % [who, a.n, a.kind, target_x, target_ang])

var _quitting := false
## Script and engine errors during the run fail the test.
var _watch = preload("res://tests/stack_error_watch.gd").new()
var world: SubViewport
var mode := "race"
var runs := 4
var limit := 150.0
var seed0 := 7100
var profiles: Array = ["novice", "casual", "expert"]
var do_log := false
var _queue: Array = []  # [profile, seed]
var _humans: Array = []
var _bots: Array = []
var _locals: Array = []
var _t := 0.0
var _results := {}  # label -> Array of [finished, time, height, placed, falls, lives]
var _failures := 0
var _why := {}  # label -> {own, knock, creep}
var _control := {}  # profile -> [align seconds, pieces aligned, reversals]
var _vs := {}  # profile -> [runs won against the easy bot, runs]

func _initialize() -> void:
	OS.add_logger(_watch)
	for a in OS.get_cmdline_user_args():
		var v := a.get_slice("=", 1)
		match a.get_slice("=", 0):
			"--mode": mode = v
			"--runs": runs = v.to_int()
			"--limit": limit = v.to_float()
			"--seed": seed0 = v.to_int()
			"--profiles": profiles = Array(v.split(","))
			"--log": do_log = true
			# Tuning: the easy bot's race weights (StackBot.race_top_w / race_narrow).
			"--easy-top": StackBot.race_top_w[0] = v.to_float()
			"--easy-narrow": StackBot.race_narrow[0] = v.to_float()
			"--easy-taste": StackBot.taste[0] = v.to_float()
			"--easy-react": StackBot.race_react[0] = v.to_float()
			"--nudge":  # half-cell steps a spawn may be nudged, e.g. 1,2,3
				StackTower.spawn_nudge = []
				for n in v.split(","):
					StackTower.spawn_nudge.append(n.to_int())
	if mode == "survival" and limit == 150.0:
		limit = 180.0
	for prof in profiles:
		for i in range(runs):
			_queue.append([prof, seed0 + i * 13])
	world = StackWorld.make()
	root.add_child(world)
	physics_frame.connect(_tick)
	_next_run()

func _next_run() -> void:
	for h: Human in _humans:
		h.release_all()
	for c in world.get_children():
		c.queue_free()
	_humans.clear()
	_bots.clear()
	_locals.clear()
	_t = 0.0
	if _queue.is_empty():
		_report()
		return
	var job: Array = _queue.pop_front()
	var slot := 0
	for dev in ["keys_a", "keys_b"]:
		var tw := StackTower.new(slot)
		world.add_child(tw)
		# Both players of a pair get the same deal as the bots beside them.
		tw.reset(int(job[1]) + (0 if dev == "keys_a" else 1), mode, 15.0)
		tw.start()
		var h := Human.new()
		h.who = "%s/%s" % [job[0], dev]
		h.dev = dev
		h.p = PROFILES[job[0]]
		h.tower = tw
		h.local = StackLocal.new(slot, dev)
		h.local.tower = tw
		h.eyes = StackBot.new(tw, 1, 0)
		h.rng.seed = int(job[1]) * 31 + slot
		h.next_look = 0.3
		h.log = do_log
		_humans.append(h)
		slot += 1
	for skill in range(3):
		var tw := StackTower.new(slot)
		world.add_child(tw)
		tw.reset(int(job[1]), mode, 15.0)
		tw.start()
		_bots.append(StackBot.new(tw, skill, int(job[1]) + skill))
		slot += 1

func _tick() -> void:
	if _quitting:
		return
	if _humans.is_empty():
		return
	var dt := 1.0 / 60.0
	_t += dt
	for h: Human in _humans:
		if h.tower.running:
			h.update(dt)
			h.local.read(dt)
		h.tower.step(dt)
		_causes(h.who.get_slice("/", 0), h.tower)
	for i in range(_bots.size()):
		var b: StackBot = _bots[i]
		if b.tower.running:
			b.drive(dt)
		b.tower.step(dt)
		_causes("bot%d" % i, b.tower)
	var all_done := true
	for tw: StackTower in _towers():
		if tw.finished or (mode == "survival" and tw.lives <= 0):
			if tw.running:
				tw.set_meta("done_t", _t)
				tw.stop()
		if tw.running:
			all_done = false
	if all_done or _t >= limit:
		for h: Human in _humans:
			_record(h.who.get_slice("/", 0), h.tower, h.taps)
			var cs: Array = _control.get(h.who.get_slice("/", 0), [0.0, 0, 0])
			var cs2: Array = cs + [0, 0, 0, 0] if cs.size() == 3 else cs
			_control[h.who.get_slice("/", 0)] = [cs2[0] + h.align_sum, cs2[1] + h.aligned, cs2[2] + h.reversals,
				cs2[3] + h.seen[0], cs2[4] + h.in_time[0], cs2[5] + h.seen[1], cs2[6] + h.in_time[1]]
		# Head to head with the easy bot dealt the same blocks: in a race the
		# first to the ribbon, in survival the last one standing.
		var easy: StackTower = (_bots[0] as StackBot).tower
		var et := float(easy.get_meta("done_t", _t))
		for h: Human in _humans:
			var label := h.who.get_slice("/", 0)
			var ht := float(h.tower.get_meta("done_t", _t))
			var won := (h.tower.finished and (not easy.finished or ht < et)) if mode == "race" else ht > et
			var v: Array = _vs.get(label, [0, 0])
			_vs[label] = [int(v[0]) + (1 if won else 0), int(v[1]) + 1]
		for i in range(_bots.size()):
			_record("bot%d" % i, (_bots[i] as StackBot).tower, 0)
		_next_run()

## Why each block was lost: "own" (it never came to rest: dropped off or slid
## straight off), "knock" (it had settled and a new block's landing, within
## 3 s, brought it down), "creep" (it had settled and nothing landed lately).
func _causes(label: String, tw: StackTower) -> void:
	for e: Array in tw.events:
		if e[0] == "drop":
			tw.set_meta("last_drop", _t)
		elif e[0] == "lost":
			var why := "own"
			for p in tw.pieces:
				if p.n == int(e[1]) and p.settled:
					why = "knock" if _t - float(tw.get_meta("last_drop", -9.0)) < 3.0 else "creep"
			var c: Dictionary = _why.get(label, {})
			c[why] = int(c.get(why, 0)) + 1
			_why[label] = c
			if do_log and why == "own":
				for h: Human in _humans:
					if h.tower == tw:
						for p in tw.pieces:
							if p.n == int(e[1]):
								var pl: Array = h.plans.get(p.n, [])
								print("[own] %s n%d kind %d flags %d plan %s lost at %s age %.1f" % [h.who, p.n, p.kind, p.flags, str(pl), str(e[2]), p.age])
	tw.events.clear()

func _towers() -> Array:
	var out: Array = []
	for h: Human in _humans:
		out.append(h.tower)
	for b: StackBot in _bots:
		out.append(b.tower)
	return out

func _record(label: String, tw: StackTower, taps: int) -> void:
	var done_t := float(tw.get_meta("done_t", _t))
	var row := [tw.finished, done_t, tw.height, tw.placed, tw.falls, tw.lives]
	if not _results.has(label):
		_results[label] = []
	_results[label].append(row)
	if label.begins_with("bot"):
		return
	if mode == "race":
		print("[feel] %-7s %s at %5.1f s  %4.1f m  %2d placed  %2d lost  %3d taps" % [label, "FINISH" if tw.finished else "no    ", done_t, tw.height, tw.placed, tw.falls, taps])
	else:
		print("[feel] %-7s %s at %5.1f s  %4.1f m  %2d placed  %2d lost  %d lives" % [label, "OUT   " if tw.lives <= 0 else "stands", done_t, tw.height, tw.placed, tw.falls, tw.lives])

func _report() -> void:
	var labels := ["idle", "novice", "casual", "expert", "bot0", "bot1", "bot2"]
	var names := {"bot0": "easy bot", "bot1": "normal bot", "bot2": "hard bot"}
	var medians := {}
	for label: String in labels:
		if not _results.has(label):
			continue
		var rows: Array = _results[label]
		var times: Array = []
		var fin := 0
		var lost := 0
		var placed := 0
		for r: Array in rows:
			if (mode == "race" and r[0]) or (mode == "survival"):
				times.append(float(r[1]))
			if r[0] or (mode == "survival" and int(r[5]) > 0):
				fin += 1
			lost += int(r[4])
			placed += int(r[3])
		times.sort()
		var med := float(times[times.size() / 2]) if not times.is_empty() else -1.0
		medians[label] = med
		var what := "finished" if mode == "race" else "standing at the end"
		var c: Dictionary = _why.get(label, {})
		var hs: Array = []
		for r: Array in rows:
			hs.append(float(r[2]))
		hs.sort()
		print("[stack-feel] %s %-10s %d/%d %s, median %s %.1f s, %.1f blocks placed, median height %.1f m, %.2f lost per block (own %d, knocked %d, creep %d)" % [mode, names.get(label, label), fin, rows.size(), what, "finish" if mode == "race" else "time alive", med, float(placed) / rows.size(), float(hs[hs.size() / 2]), float(lost) / maxi(1, placed), int(c.get("own", 0)), int(c.get("knock", 0)), int(c.get("creep", 0))])
		if mode == "race" and label == "expert" and fin * 2 < rows.size():
			_failures += 1
			print("[stack-feel] FAIL: an expert can't reach the ribbon")
	for label: String in ["idle", "novice", "casual", "expert"]:
		if _vs.has(label):
			var v: Array = _vs[label]
			print("[stack-feel] %s %-7s beats the easy bot (same blocks) in %d/%d runs" % [mode, label, int(v[0]), int(v[1])])
			if label == "idle" and float(v[0]) > IDLE_WIN_MAX * float(v[1]):
				_failures += 1
				print("[stack-feel] FAIL: doing nothing beats easy bots too often")
	for label: String in ["novice", "casual", "expert"]:
		if _control.has(label):
			var cs: Array = _control[label]
			print("[stack-feel] control %-7s %.2f s from spawn to lined up, %.2f overshoots per piece, lined up in time %d%% in the first %d s, %d%% after" % [label, cs[0] / maxi(1, cs[1]), float(cs[2]) / maxi(1, cs[1]),
				int(100.0 * cs[4] / maxi(1, cs[3])), int(EARLY), int(100.0 * cs[6] / maxi(1, cs[5]))])
	if mode == "survival" and medians.has("casual") and medians.has("bot0") and medians.casual < medians.bot0 * 0.8:
		_failures += 1
		print("[stack-feel] FAIL: casual players fall well before easy bots")
	_quit(1 if _failures > 0 else 0)


## Lets the mixer release every stream first (a fast fixed-fps run leaks
## playbacks otherwise), then quits.
func _quit(code := 0) -> void:
	_quitting = true
	var a := root.get_node_or_null("Audio")
	if a != null:
		await a.release_all()
	OS.remove_logger(_watch)
	if _watch.report("[stack-feel]"):
		code = 1
	quit(code)
