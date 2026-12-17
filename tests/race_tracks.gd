extends SceneTree
## Builds every circuit (and a few random seeds) and prints its report:
## length, tightest corner, features, validation problems, the racing
## line's lap time estimate. Exit code 1 when a built-in track has problems.
##   $GODOT --headless --path . -s res://tests/race_tracks.gd

func _init() -> void:
	var bad := 0
	for id in TrackDefs.ids():
		var t := TrackDefs.build(id)
		print(t.describe(), "  est lap %.1fs" % _estimate(t))
		if not t.problems.is_empty():
			bad += 1
	for seed in [1, 2, 3, 42, 777, 2026]:
		var t := TrackDefs.build("random:%d" % seed)
		print(t.describe(), "  est lap %.1fs" % _estimate(t))
	var d := TrackDefs.build(TrackDefs.daily_id())
	print(d.describe())
	quit(1 if bad > 0 else 0)

func _estimate(t: RaceTrack) -> float:
	var time := 0.0
	for i in range(t.count):
		time += (t.length / t.count) / maxf(60.0, t.line_speed[i])
	return time
