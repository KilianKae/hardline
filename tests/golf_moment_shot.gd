extends Node
## Puttline's big moments on cue, for screenshots: loads the game, and on
## the first hole fires your sink with --moment=ace|eagle|birdie|par|bogey
## at --moment-at=<s> (default 7). Use with --golf --host --golf-seed,
## --screenshot and --quit-after as for the game.
##   $GODOT --path . --resolution 1600x900 res://tests/golf_moment_shot.tscn -- --golf --host --golf-seed=7 --golf-warmup=0.5 --moment=ace --screenshot=test-output/ace.png --screenshot-times=7.3 --quit-after=9

var _game: Node
var _t := 0.0
var _done := false
var _kind := "ace"
var _at := 7.0

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--moment="):
			_kind = a.get_slice("=", 1)
		elif a.begins_with("--moment-at="):
			_at = a.get_slice("=", 1).to_float()
	_game = (load("res://scenes/golf.tscn") as PackedScene).instantiate()
	add_child(_game)

func _process(delta: float) -> void:
	_t += delta
	if _done or _t < _at or _game.get("hole") == null or bool(_game.get("practice")):
		return
	_done = true
	var par := int(_game.hole.par)
	var strokes: int = {"ace": 1, "eagle": par - 2, "birdie": par - 1, "par": par, "bogey": par + 1}.get(_kind, 1)
	_game._on_sink(Net.local_id, maxi(1, strokes), _game.hole.cup)
	print("[golf-moment-shot] fired %s (%d on a par %d)" % [_kind, strokes, par])
