extends SceneTree
## Deterministic check of teleporters and jump pads against the host's
## movement validation (headless, no network peers needed: the host's own
## player goes through the same MatchServer._on_state as every client):
##
##   $GODOT --headless --path . -s res://tests/traversal_test.gd -- --map=chasm --port=24712 --bots=0
##
## Walks the local player onto every teleporter and jump pad of the map in
## turn (placed beside the pad first, host record included, like a respawn)
## and asserts the host accepted every state (no reject, no CORRECT), each
## teleport put it beside the partner, each flight flew (FLAG_AIR on the
## host) and landed on its landing. Then forges impossible states (inside a
## wall, on a pit or low cover, airborne without a pad, a teleport hop far
## from any teleporter) and asserts the host rejects each one. Prints one
## `[traversal]` line per map; exit code 1 on any failure.
##
## This launcher names no project class: a -s script compiles before the
## autoloads exist, so the checks (tests/traversal_check.gd) load later.

func _initialize() -> void:
	var settings := root.get_node("Settings")
	settings.set("quit_after", 0.0)
	settings.set("bot", false)
	change_scene_to_file("res://scenes/arena.tscn")
	_start.call_deferred()

func _start() -> void:
	root.add_child((load("res://tests/traversal_check.gd") as GDScript).new())
