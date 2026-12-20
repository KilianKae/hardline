class_name PitPicker
extends RefCounted
## The host's search for the next fresh maze, on a worker thread so nothing
## hitches: candidate seeds for a tier, each built (PitGen through
## PitMazes.build_fresh) and raced by the human models (PitGen.judge). The
## first one inside the tier's band is the pick. If none is by TRIES, the
## one nearest the band; if the search has not got that far when the maze
## is needed, the best so far, or else a maze built there and then.
## The job shares only `_job` (a Dictionary, locked by its mutex) with the
## thread, and PitServer stops it (`stop`) before the game goes away.

const TRIES := 6

var tier := 0
var _task := -1
var _job := {}

## `after`: the board raced before this one (a PitMaze, or {theme, layout}:
## the last launch's first board), so the next is not the same wood or the
## same layout (when one of the tries can avoid it).
func _init(p_tier: int, seed: int, after: Variant = null) -> void:
	tier = p_tier
	var avoid := {"theme": "", "layout": ""}
	if after is PitMaze:
		avoid = {"theme": (after as PitMaze).theme, "layout": (after as PitMaze).layout}
	elif after is Dictionary:
		avoid = {"theme": str(after.get("theme", "")), "layout": str(after.get("layout", ""))}
	_job = {"tier": p_tier, "seed": seed, "avoid": avoid, "cancel": false, "mutex": Mutex.new(), "pick": null, "score": INF, "ok": false, "tried": 0, "log": []}
	_task = WorkerThreadPool.add_task(PitPicker._work.bind(_job), false, "pitline maze")

static func _work(job: Dictionary) -> void:
	var mutex: Mutex = job.mutex
	for i in range(TRIES):
		if cancelled(job):
			return
		var s := int(job.seed) + i * 7717
		var avoid: Dictionary = job.avoid
		var last_try := i == TRIES - 1
		# The wood follows the seed: skip a repeat before building.
		if not last_try and PitGen.THEMES[posmod(s, PitGen.THEMES.size())] == str(avoid.theme):
			continue
		var id := PitMazes.fresh_id(int(job.tier), s)
		var m := PitMazes.build_fresh(id)
		if not last_try and m.layout != "" and m.layout == str(avoid.layout):
			mutex.lock()
			job.log.append("%s skipped (%s again)" % [id, m.layout])
			mutex.unlock()
			continue
		var j := PitGen.judge(m, job)
		mutex.lock()
		job.tried = i + 1
		job.log.append("%s %s (falls %.1f, %.0f s, %.0f%% finished)" % [id, j.verdict, j.falls, j.time, 100.0 * j.done])
		if j.verdict != "cancel" and (job.pick == null or float(j.score) < float(job.score)):
			job.pick = m
			job.score = j.score
			job.ok = j.verdict == "ok"
		var ok: bool = job.ok
		mutex.unlock()
		if ok:
			return

static func cancelled(job: Dictionary) -> bool:
	if job.is_empty():
		return false
	var mutex: Mutex = job.mutex
	mutex.lock()
	var c: bool = job.cancel
	mutex.unlock()
	return c

func done() -> bool:
	return _task < 0 or WorkerThreadPool.is_task_completed(_task)

## The pick so far (null before the first candidate is judged), with how
## the search went for the host's log.
func take() -> Dictionary:
	var mutex: Mutex = _job.mutex
	mutex.lock()
	var out := {"maze": _job.pick, "ok": _job.ok, "tried": _job.tried, "log": (_job.log as Array).duplicate(), "done": done()}
	mutex.unlock()
	return out

## Ends the search (waits for the candidate in hand, a second or so at most).
func stop() -> void:
	if _task < 0:
		return
	var mutex: Mutex = _job.mutex
	mutex.lock()
	_job.cancel = true
	mutex.unlock()
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
