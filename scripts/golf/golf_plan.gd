class_name GolfPlan
extends RefCounted
## The holes one match plays, and how every machine builds them.
##
## A generated course ("gen", the default) is a seed: the theme and the pars
## the course aims for follow from it, and each hole is the GolfGen try the
## host's GolfJudge accepted. The host lays the holes out in the background
## (WorkerThreadPool, one hole after another), so a match starts on hole 1
## while the rest are still being played by the judge. Clients get the seed,
## the generator version and, per hole, the accepted try, its par, limit,
## clock, name and geometry hash; they rebuild the hole from that and check
## the hash. A classic course is a list of hand-made GolfCourses holes.
##
## A hole the judge cannot pass in GolfJudge.MAX_TRIES falls back to a
## hand-made hole of the same par.

const CLASSIC_BY_PAR := {2: "pinwheel", 3: "under_pier", 4: "lighthouse"}

var mode := "gen"
var seed := 0
var version := GolfGen.VERSION
var theme := "pier"
var course := "pier"
var quick := false
var count := 9
var wants: Array = []
## Per hole: {} until laid out, then the entry (see to_wire).
var entries: Array = []

## The hole laid out first (a match that starts later in the course, in tests).
var first := 0
## Lay out only hole `first`, then rest (the menu warms a course up this way;
## start() later goes on with the rest).
var just_first := false
var _mutex := Mutex.new()
var _task := -1
var _stop := false
var _log: Array = []

static func generated(p_seed: int, p_quick: bool) -> GolfPlan:
	var p := GolfPlan.new()
	p.mode = "gen"
	p.seed = p_seed
	p.quick = p_quick
	p.count = 3 if p_quick else 9
	p.theme = GolfGen.theme_for(p_seed)
	p.wants = GolfGen.wants(p_seed, p.count)
	p.entries.resize(p.count)
	for i in range(p.count):
		p.entries[i] = {}
	return p

static func classic(course_id: String, p_quick: bool) -> GolfPlan:
	var p := GolfPlan.new()
	p.mode = "classic"
	p.course = course_id
	p.quick = p_quick
	var ids := GolfCourses.hole_ids(course_id, p_quick)
	p.count = ids.size()
	for id: String in ids:
		var d: Dictionary = GolfCourses.HOLES[id]
		p.entries.append({"classic": id, "par": int(d.par), "limit": int(d.get("limit", int(d.par) + 3)),
			"time": float(d.get("time", 60.0)), "name": str(d.name)})
		p.wants.append(int(d.par))
	return p

func is_generated() -> bool:
	return mode == "gen"

func title() -> String:
	if is_generated():
		return str((GolfGen.THEMES.get(theme, GolfGen.THEMES.pier) as Dictionary).name)
	return str(GolfCourses.course(course).name)

func theme_id() -> String:
	return theme if is_generated() else "pier"

func ready(i: int) -> bool:
	_mutex.lock()
	var ok := i >= 0 and i < entries.size() and not (entries[i] as Dictionary).is_empty()
	_mutex.unlock()
	return ok

func entry(i: int) -> Dictionary:
	_mutex.lock()
	var e: Dictionary = entries[i] if i >= 0 and i < entries.size() else {}
	_mutex.unlock()
	return e

func par(i: int) -> int:
	var e := entry(i)
	return int(e.get("par", wants[i] if i < wants.size() else 3))

func limit(i: int) -> int:
	var e := entry(i)
	return int(e.get("limit", par(i) + 3))

func name_of(i: int) -> String:
	return str(entry(i).get("name", "Hole %d" % (i + 1)))

func ready_count() -> int:
	var n := 0
	for i in range(count):
		if ready(i):
			n += 1
	return n

## The hole, built here (null while it is still being laid out).
func build(i: int) -> GolfHole:
	var e := entry(i)
	if e.is_empty():
		return null
	var h: GolfHole
	if e.has("classic"):
		h = GolfCourses.build(str(e.classic))
	else:
		var d := GolfGen.make(seed, i, int(e.attempt), theme, int(wants[i]))
		d["name"] = str(e.get("name", d.name))
		h = GolfHole.build("gen%d" % i, d)
	h.par = int(e.par)
	h.limit = int(e.limit)
	h.time_limit = float(e.time)
	return h

## What the host sends (in G_SETUP and WELCOME).
func to_wire() -> Dictionary:
	_mutex.lock()
	var es: Array = []
	for e: Dictionary in entries:
		es.append(e.duplicate())
	_mutex.unlock()
	return {"mode": mode, "seed": seed, "ver": version, "theme": theme, "course": course, "quick": quick,
		"count": count, "wants": wants.duplicate(), "entries": es}

static func from_wire(w: Dictionary) -> GolfPlan:
	var p := GolfPlan.new()
	p.mode = str(w.get("mode", "classic"))
	p.seed = int(w.get("seed", 0))
	p.version = int(w.get("ver", GolfGen.VERSION))
	p.theme = str(w.get("theme", "pier"))
	p.course = str(w.get("course", "pier"))
	p.quick = bool(w.get("quick", false))
	p.count = int(w.get("count", 9))
	p.wants = (w.get("wants", []) as Array).duplicate()
	p.entries = (w.get("entries", []) as Array).duplicate(true)
	while p.entries.size() < p.count:
		p.entries.append({})
	return p

## Same course as another plan (so a client keeps its built holes).
func same_course(o: GolfPlan) -> bool:
	return o != null and o.mode == mode and o.seed == seed and o.course == course and o.quick == quick

# --- Host: laying the course out -----------------------------------------------------

## Starts judging the holes in the background (generated courses only).
func start() -> void:
	if not is_generated():
		return
	if _task >= 0:
		if not WorkerThreadPool.is_task_completed(_task):
			return
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	_stop = false
	_task = WorkerThreadPool.add_task(_prepare, false, "Puttline course")

## Lays the whole course out now, on this thread (tests, tools).
func prepare_now() -> void:
	if is_generated():
		_prepare()

func stop() -> void:
	_stop = true
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1

func busy() -> bool:
	return _task >= 0 and not WorkerThreadPool.is_task_completed(_task)

func take_log() -> Array:
	_mutex.lock()
	var l := _log.duplicate()
	_log.clear()
	_mutex.unlock()
	return l

func _prepare() -> void:
	var taken: Array = []
	var order: Array = [clampi(first, 0, count - 1)]
	for i in range(count):
		if not order.has(i):
			order.append(i)
	for i: int in order:
		if _stop:
			return
		if ready(i):
			taken.append(name_of(i))
			continue
		var r := GolfJudge.plan_hole(seed, i, theme, int(wants[i]), taken, func() -> bool: return _stop)
		if _stop:
			return
		var e := {}
		if bool(r.fallback):
			var id: String = CLASSIC_BY_PAR.get(int(wants[i]), "under_pier")
			var d: Dictionary = GolfCourses.HOLES[id]
			e = {"classic": id, "par": int(d.par), "limit": int(d.get("limit", int(d.par) + 3)),
				"time": float(d.get("time", 60.0)), "name": str(d.name)}
		else:
			e = {"attempt": int(r.attempt), "par": int(r.par), "limit": int(r.limit), "time": float(r.time),
				"hash": int(r.hash), "name": str(r.name)}
		taken.append(str(e.name))
		_mutex.lock()
		entries[i] = e
		if just_first:
			_stop = true  # resting: start() goes on (stop flag reset there)
		_log.append("[golf-gen] seed %d hole %d/%d %s: %s par %d after %d tries in %d ms%s" % [seed, i + 1, count, theme,
			e.name, e.par, int(r.tries), int(r.ms), " (FALLBACK to a classic hole)" if bool(r.fallback) else
			"  good %.2f casual %.2f probe %.2f/%.2f %s %s" % [r.stats.good, r.stats.casual, r.stats.probe_casual, r.stats.probe_good, r.stats.shape, r.stats.features]])
		_mutex.unlock()
