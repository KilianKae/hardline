extends SceneTree
## Feudline's picture: the presets, the squares the valley is drawn in, the models from Blender.
##   tools/godot_quiet.sh --path . --resolution 640x360 -s res://tests/feud_look_test.gd
## In a window: headless Godot forgets where the trees of a MultiMesh stand.
## The checks are in feud_look_check.gd: they need the autoloads, which are there a frame later.

var _check: RefCounted

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame
	_check = load("res://tests/feud_look_check.gd").new()
	quit(await _check.run(self))
