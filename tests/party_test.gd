extends SceneTree
## A party over ENet with local instances (headless): the host starts every
## game in turn, the clients follow it in and back out to the party view.
##
##   $GODOT --headless --path . -s res://tests/party_test.gd -- --port=25410 --discovery-port=25419
##
## Options: --party-games=race,tilt,keep,pitline,marble,shooter (the order
## played; default: every Games.LIST entry), --party-clients=2 (spawned
## child processes), --party-play=5 (seconds in each game), --party-setup-all
## (every game started from its own menu, as CHANGE SETUP does, after that
## menu's Net.leave() and Net.join_lan() were refused), --party-late-join=0 (no
## late joiner: with --party-clients=1 the run stays at 2 Godot processes).
##
## The host (this process) starts a LAN party on the start screen, spawns the
## clients (each joins from its own start screen, sets ready and suggests a
## game), then for each game: picks it, starts it, waits until every client
## said hello to the game's own server, lets it run, and leaves through the
## game's own leave function (the `Party.leave_game()` hook) so everyone
## lands back in the party view. One game starts through its own menu
## instead (Net.host_lan while hosting a party reuses the connection). A
## late client joins while a game runs and must follow into it; in the last
## game one client leaves through the same hook and must drop out of the
## party alone. Each client writes the scenes it went through; the host
## checks them. Prints one `[party]` line; exit code 1 on any failure.
##
## The launcher names no project class (it compiles before the autoloads);
## tests/party_check.gd does the work.

func _initialize() -> void:
	change_scene_to_file("res://scenes/games_hub.tscn")
	_start.call_deferred()

func _start() -> void:
	root.add_child((load("res://tests/party_check.gd") as GDScript).new())
