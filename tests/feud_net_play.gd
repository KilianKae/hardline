extends SceneTree
## One player of a real Feudline war over the network: opens the game like the app does, sits down,
## gives orders with real events, and prints what it sees. tests/feud_net_play.sh starts several.
## After `--`: the usual --feud --host / --join, --port, --feud-lands, --feud-start, and
##   --role=<name>   printed before each line;  --seat=<n> asks for it
##   --leave=<s>     leaves after so many seconds of war;  --again  host: back to the lobby after the war
##   --fell=<s>      host: the Lords of the east fall then
##   --shots=<prefix> pictures (windowed)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame
	root.add_child((load("res://tests/feud_net_player.gd") as GDScript).new())
