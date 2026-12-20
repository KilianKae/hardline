extends RefCounted
## How a test quits: after the Audio autoload has let go of every sound, so
## nothing still playing is reported "resources still in use at exit".
## A stopped sound is only freed by the AudioServer on a later main-loop
## frame, so this can't happen inside the quit itself (Audio._exit_tree is too
## late): it has to come first. Only the first call counts.
## A SceneTree script's `_process` must not return true to end the run (that
## ends it at once): call now() and return false; going() is true from then on.
##
##   preload("res://tests/test_quit.gd").now(self, code)         # extends SceneTree
##   preload("res://tests/test_quit.gd").now(get_tree(), code)   # a Node

static var _going := false

static func going() -> bool:
	return _going

static func now(tree: SceneTree, code := 0) -> void:
	if _going:
		return
	_going = true
	var audio = tree.root.get_node_or_null("Audio")
	if audio != null and audio.is_inside_tree() and audio.has_method("release_all"):
		await audio.release_all()
	tree.quit(code)
