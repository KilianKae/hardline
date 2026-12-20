extends SceneTree
## Builds every circuit (and a few random seeds) and prints its report:
## length, tightest corner, features, validation problems, the racing
## line's lap time estimate. Exit code 1 when a built-in track has problems,
## or when a generated one (60 seeds) has problems, a corner tighter than
## the generator allows, the wrong lap count, builds differently twice, or
## takes too long to build, or is a plain blob (TrackDefs.has_character:
## real corners and an eight, a hairpin or a deep bay); and when the 60 are
## nearly all eights or have none.
##   $GODOT --headless --path . -s res://tests/race_tracks.gd

func _init() -> void:
	var bad := 0
	for id in TrackDefs.ids():
		var t := TrackDefs.build(id)
		print(t.describe(), "  est lap %.1fs" % _estimate(t))
		if not t.problems.is_empty():
			bad += 1
	var worst_ms := 0.0
	var eights := 0
	for seed in range(1, 61):
		var id := "random:%d" % seed
		var t0 := Time.get_ticks_usec()
		var t := TrackDefs.build(id)
		var ms := (Time.get_ticks_usec() - t0) / 1000.0
		worst_ms = maxf(worst_ms, ms)
		if seed <= 6:
			print(t.describe(), "  est lap %.1fs  %d laps  %.0f ms" % [_estimate(t), t.laps, ms])
		var min_r := INF
		for i in range(t.count):
			min_r = minf(min_r, 1.0 / maxf(absf(t.curv[i]), 0.00001))
		var why := ""
		if not t.problems.is_empty():
			why = "; ".join(t.problems)
		elif TrackDefs.ids().any(func(b: String) -> bool: return absf(TrackDefs.build(b).length - t.length) < 0.5):
			why = "fell back to a built-in layout"
		elif min_r < t.hw + t.runoff + 40.0:
			why = "corner radius %d" % int(min_r)
		elif not TrackDefs.has_character(t, not t.bridges.is_empty()):
			why = "a plain blob %s" % str(TrackDefs.character(t))
		elif t.laps < 3 or t.laps > 5 or TrackDefs.laps_for(id) != t.laps:
			why = "laps %d" % t.laps
		else:
			TrackDefs._last_generated = null
			if TrackDefs.build(id).shape() != t.shape():
				why = "built differently the second time"
		if why != "":
			print("BAD %s: %s" % [id, why])
			bad += 1
		if not t.bridges.is_empty():
			eights += 1
	print("generated: 60 seeds, %d eights, slowest build %.0f ms" % [eights, worst_ms])
	if eights < 6 or eights > 30:
		print("BAD the mix of layouts: %d eights in 60" % eights)
		bad += 1
	if worst_ms > 2500.0:
		print("BAD generation is too slow")
		bad += 1
	var d := TrackDefs.build(TrackDefs.daily_id())
	print(d.describe())
	preload("res://tests/test_quit.gd").now(self, 1 if bad > 0 else 0)

func _estimate(t: RaceTrack) -> float:
	var time := 0.0
	for i in range(t.count):
		time += (t.length / t.count) / maxf(60.0, t.line_speed[i])
	return time
