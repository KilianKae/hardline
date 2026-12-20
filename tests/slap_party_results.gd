extends SceneTree
## In a party, the results screen takes everyone back to the party view:
##   $GODOT --headless --path . -s res://tests/slap_party_results.gd -- --port=24845 --discovery-port=24849
## Hosts a LAN party, starts Slapline, ends the game, waits for the podium,
## checks the BACK TO THE PARTY button, presses Esc (a real key event) and
## checks that the party view is back with the party still up. Exit 1 on failure.
## The launcher names no project class; slap_party_results_check.gd does the work.

func _initialize() -> void:
	change_scene_to_file("res://scenes/games_hub.tscn")
	(func() -> void: root.add_child((load("res://tests/slap_party_results_check.gd") as GDScript).new())).call_deferred()
