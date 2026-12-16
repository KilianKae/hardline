extends Node
## Local settings (autoload `Settings`): player name, last address, volumes,
## host match rules, input map and command-line test switches.
##
## Command line (after `--`):
##   --host                 host a LAN game at once
##   --join=<ip>            join a LAN game at once
##   --port=<n>             LAN port (default 24690)
##   --name=<text>          player name for this run
##   --bot                  the local player is driven by a simple AI
##   --frag-limit=<n>       host: frags to win (tests)
##   --quit-after=<sec>     print a summary and quit (tests)
##   --screenshot=<path>    save screenshots at 5, 14, 24 s (windowed)
##   --net-sim=rtt,jitter,loss   emulate a bad link (ms, ms, percent)

const PATH := "user://settings.cfg"
const DEFAULT_PORT := 24690

var player_name := ""
var last_address := "127.0.0.1"
var port := DEFAULT_PORT
var music_volume := 0.6
var sfx_volume := 0.8
var frag_limit := 20
var time_limit_min := 8
var screen_shake := true

# Test / automation switches (never saved).
var auto_host := false
var auto_join := ""
var bot := false
var quit_after := 0.0
var screenshot_path := ""
var net_sim := PackedFloat32Array()
## Screenshot times (seconds since launch) for --screenshot=<path.png>;
## shot n is saved as <path>_n.png.
var screenshot_times := PackedFloat32Array([5.0, 14.0, 24.0])
var _shots_taken := 0
var _elapsed := 0.0

## A message the main menu shows once (why a session ended).
var menu_notice := ""

func _ready() -> void:
	_register_inputs()
	_load()
	_parse_args()
	if player_name.strip_edges() == "":
		player_name = "Player%03d" % (randi() % 1000)

func _process(delta: float) -> void:
	if screenshot_path == "" or _shots_taken >= screenshot_times.size():
		return
	_elapsed += delta
	if _elapsed >= screenshot_times[_shots_taken]:
		_shots_taken += 1
		var path := screenshot_path.get_basename() + "_%d.png" % _shots_taken
		get_viewport().get_texture().get_image().save_png(path)
		print("[test] screenshot saved to %s" % path)

func _exit_tree() -> void:
	# Static caches would otherwise outlive the engine's resource cleanup.
	Fx._tex.clear()
	UiTheme._theme = null

func _load() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	player_name = str(cfg.get_value("player", "name", player_name))
	last_address = str(cfg.get_value("net", "address", last_address))
	port = int(cfg.get_value("net", "port", port))
	music_volume = float(cfg.get_value("audio", "music", music_volume))
	sfx_volume = float(cfg.get_value("audio", "sfx", sfx_volume))
	frag_limit = int(cfg.get_value("match", "frag_limit", frag_limit))
	time_limit_min = int(cfg.get_value("match", "time_limit", time_limit_min))
	screen_shake = bool(cfg.get_value("video", "shake", screen_shake))

## True when launched with test/automation switches: never save then.
func automated() -> bool:
	return auto_host or auto_join != "" or bot or quit_after > 0.0 or screenshot_path != ""

func save() -> void:
	if automated():
		return
	var cfg := ConfigFile.new()
	cfg.set_value("player", "name", player_name)
	cfg.set_value("net", "address", last_address)
	cfg.set_value("net", "port", port)
	cfg.set_value("audio", "music", music_volume)
	cfg.set_value("audio", "sfx", sfx_volume)
	cfg.set_value("match", "frag_limit", frag_limit)
	cfg.set_value("match", "time_limit", time_limit_min)
	cfg.set_value("video", "shake", screen_shake)
	cfg.save(PATH)

func _parse_args() -> void:
	for arg in OS.get_cmdline_user_args():
		var key := arg
		var value := ""
		var eq := arg.find("=")
		if eq >= 0:
			key = arg.substr(0, eq)
			value = arg.substr(eq + 1)
		match key:
			"--host": auto_host = true
			"--join": auto_join = value if value != "" else "127.0.0.1"
			"--port": port = value.to_int()
			"--name": player_name = value
			"--bot": bot = true
			"--frag-limit": frag_limit = maxi(1, value.to_int())
			"--quit-after": quit_after = value.to_float()
			"--screenshot": screenshot_path = value
			"--screenshot-times":
				screenshot_times = PackedFloat32Array()
				for t in value.split(","):
					screenshot_times.append(t.to_float())
			"--net-sim":
				var parts := value.split(",")
				net_sim = PackedFloat32Array([0.0, 0.0, 0.0])
				for i in range(mini(3, parts.size())):
					net_sim[i] = parts[i].to_float()

func clean_name(text: String) -> String:
	var out := ""
	for c in text.strip_edges():
		if c.unicode_at(0) >= 32:
			out += c
	return out.substr(0, 16) if out != "" else "Player"

# --- Input map -----------------------------------------------------------

func _register_inputs() -> void:
	_keys("move_up", [KEY_W, KEY_UP])
	_keys("move_down", [KEY_S, KEY_DOWN])
	_keys("move_left", [KEY_A, KEY_LEFT])
	_keys("move_right", [KEY_D, KEY_RIGHT])
	_keys("dash", [KEY_SPACE, KEY_SHIFT])
	_keys("grenade", [KEY_G])
	_mouse("grenade", MOUSE_BUTTON_RIGHT)
	_mouse("fire", MOUSE_BUTTON_LEFT)
	_keys("weapon_1", [KEY_1])
	_keys("weapon_2", [KEY_2])
	_keys("weapon_3", [KEY_3])
	_keys("weapon_4", [KEY_4])
	_keys("weapon_last", [KEY_Q])
	_keys("reload", [KEY_R])
	_mouse("weapon_next", MOUSE_BUTTON_WHEEL_DOWN)
	_mouse("weapon_prev", MOUSE_BUTTON_WHEEL_UP)
	_keys("scoreboard", [KEY_TAB])
	_keys("pause", [KEY_ESCAPE])

func _ensure(action: String) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.2)

func _keys(action: String, keys: Array) -> void:
	_ensure(action)
	for k: int in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k as Key
		InputMap.action_add_event(action, ev)

func _mouse(action: String, button: int) -> void:
	_ensure(action)
	var ev := InputEventMouseButton.new()
	ev.button_index = button as MouseButton
	InputMap.action_add_event(action, ev)
