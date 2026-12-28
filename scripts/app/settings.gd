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
##   --bots=<n>             host: AI players to add (automated runs default to 0)
##   --bot-skill=<0..2>     host: easy, normal, hard
##   --mode=<id>            host: game mode id (see MODES)
##   --map=<id>             host: map id (file maps/<id>.txt)
##   --fog / --no-fog       host: line-of-sight fog of war
##   --time-limit=<min>     host: match length in minutes
##   --menu-page=<id>       open the menu on home, custom, join, profile or settings
##   --quick-play           press PLAY as soon as the menu opens
##   --discovery-port=<n>   LAN discovery port (default 24689; tests use their own)
##   --hints                show the in-match hints even in automated runs
##   --hat=<0..12>          hat for this run (0 none)
##   --color=<-1..7>        colour wish for this run (-1 any)
##   --race                 open Skidline (the racing game) instead of Hardline
##   --race-mode=<id>       race, knockout or trial
##   --track=<id>           greenhill, dunes, frostbite, neon, harbor, magma, random, daily, random:<seed>
##   --laps=<n>             laps per race (0: the track's own)
##   --race-bots=<0..7>     host: AI drivers
##   --items / --no-items   race items on or off
##   --cup                  four-race cup with points
##   --body=<0..3>          car body for this run
##   --paint=<0..7>         paint job for this run (if unlocked)
##   --couch=<devs>         split screen on this machine: keys_a,keys_b,pad:0,... (2-4)
##   --tilt                 open Tiltline (the 3D bar-and-ball arcade game)
##   --tilt-bots=<0..7>     host: AI players at their own machines
##   --tilt-minutes=<n>     host: round length in minutes
##   --tilt-seed=<n>        host: the first round's board seed (tests)
##   --tilt-camera=<0..2>   standing, close or arcade view
##   --keep                 open Keepline (the four-keep paddle game)
##   --keep-bots=<0..3>     host: bot keeps (3 fills every free corner)
##   --keep-rounds=<3|5>    best of 3 or 5 rounds
##   --powerups / --no-powerups   Keepline power-ups on or off
##   --soak                 print `[soak]` memory/node lines (every 60 s, after each map build)

const PATH := "user://settings.cfg"
const DEFAULT_PORT := 24690

var player_name := ""
var last_address := "127.0.0.1"
var port := DEFAULT_PORT
## 0..1 each; the master scales the other two (Audio.set_volume).
var master_volume := 1.0
var music_volume := 0.6
var sfx_volume := 0.8
var frag_limit := 25
## Set by --frag-limit: the menu keeps it even when it is not one of its choices.
var frag_limit_from_args := false
var time_limit_min := 5
var screen_shake := true
## 0..1, scales every camera shake (0 = off).
var shake_strength := 1.0
var fullscreen := false

# Host match setup (the host's values travel to clients in the welcome).
## Game mode ids. Rules: scripts/game/modes/ (GameMode and one file per mode).
const MODES := ["ffa", "tdm", "gun", "koth"]
const MODE_NAMES := {"ffa": "Deathmatch", "tdm": "Team Deathmatch", "gun": "Gun Game", "koth": "King of the Hill"}
## Default score limit per mode (frags, team frags, hill points), applied
## when the menu or `--mode` picks a mode; Gun Game ends on its last gun (0).
const MODE_SCORE := {"ffa": 25, "tdm": 50, "gun": 0, "koth": 30}
var game_mode := "ffa"
## Map id: maps/<id>.txt.
var map_name := "arena"
var bot_count := 3
var bot_skill := 1
## Test runs: the skill of the local player's own AI under `--bot`
## (`--self-skill`, -1: the bots' skill), for 1-vs-7 skill comparisons.
var self_skill := -1
var fog := true

# Look.
## Preferred colour index into Player.COLORS (-1 = any free one).
var color_pref := -1
## Cosmetic hat index (0 = none); sprites are hat_<n>.
var hat := 0
## Show the controls overlay at the start of a match.
var show_hints := true
## Gamepad: gentle slow-down and pull toward visible enemies near the aim.
var aim_assist := true
## Contextual hints already shown this session (never saved).
var hints_seen := {}

## Race setup fields Quick Race overrides for one session (as saved_setup).
const RACE_SETUP_KEYS := ["race_mode", "race_track", "race_bots", "race_items", "race_cup"]
var race_saved := {}

## Host setup fields Quick Play overrides for one session.
const SETUP_KEYS := ["game_mode", "map_name", "bot_count", "fog", "frag_limit", "bot_skill"]
## The player's own host setup while a session overrides it (Quick Play
## rules, a resolved random map): save() writes these, the menu restores them.
var saved_setup := {}

# Test / automation switches (never saved).
var auto_host := false
var auto_join := ""
var bot := false
var quit_after := 0.0
var screenshot_path := ""
var menu_page := ""
var quick_play := false
var discovery_port := 0
## --soak: memory and node counts in the log (leak hunting).
var soak := false
var net_sim := PackedFloat32Array()
## Screenshot times (seconds since launch) for --screenshot=<path.png>;
## shot n is saved as <path>_n.png.
var screenshot_times := PackedFloat32Array([5.0, 14.0, 24.0])
var _shots_taken := 0
var _elapsed := 0.0
var _launched_automated := false

## A message the main menu shows once (why a session ended).
var menu_notice := ""

# Skidline (racing). The host's choices travel in the welcome (R_SETUP).
## Which game the app opens with: "shooter", "race" or "tilt" (the last one played).
var last_game := "shooter"
var race_mode := "race"
var race_track := "greenhill"
## Laps per race; 0 uses the track's own count.
var race_laps := 0
## Bot cars in a race: none unless the player picks some (exactly that many).
var race_bots := 0
var race_items := true
var race_cup := false
var race_trial_minutes := 5.0
## Car body style (RaceCar.BODIES), cosmetic only.
var car_body := 0
## Paint job (RaceCar.PAINTS), used once unlocked (RaceRecords).
var car_paint := 0
## Steer-only driving: the car accelerates by itself (brake still works).
var auto_gas := false
## --race on the command line: open the racing menu.
var race_launch := false

# Tiltline (3D bar-and-ball arcade). The host's choices travel in the welcome.
## AI players, each at its own machine (two, so a solo player has rivals).
var tilt_bots := 2
var tilt_bot_skill := 1
## Round length in minutes.
var tilt_minutes := 3
## First round's board seed; 0 picks one at random.
var tilt_seed := 0
## --tilt on the command line: open the Tiltline menu.
var tilt_launch := false
## Camera view at the machine (TiltCamera.Mode), kept between rounds.
var tilt_camera := 0
## Couch race (split screen): one input device per local player, P1 first
## ("keys_a", "keys_b", "pad:<n>"). Fewer than two means a normal race.
var couch_devices := PackedStringArray()

# Keepline (four keeps, one ward each). The host's choices travel in K_SETUP.
## Bot keeps: 3 fills every corner nobody sits in.
var keep_bots := 3
## Best of 3 or 5 rounds.
var keep_rounds := 3
var keep_powerups := true
## --keep on the command line: open Keepline's menu.
var keep_launch := false

func _ready() -> void:
	_register_inputs()
	if not _automated_launch():
		_load()  # test runs never read the player's settings: reproducible
	_parse_args()
	if player_name.strip_edges() == "":
		player_name = "Player%03d" % (randi() % 1000)
	if fullscreen and not automated():
		apply_window_mode.call_deferred()

## Fullscreen or windowed, as `fullscreen` says (no-op headless).
func apply_window_mode() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var want := DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
	if DisplayServer.window_get_mode() != want:
		DisplayServer.window_set_mode(want)

func _process(delta: float) -> void:
	if screenshot_path == "" or _shots_taken >= screenshot_times.size():
		return
	_elapsed += delta
	if _elapsed >= screenshot_times[_shots_taken]:
		_shots_taken += 1
		var path := screenshot_path.get_basename() + "_%d.png" % _shots_taken
		var shot := get_viewport().get_texture().get_image()
		if get_viewport().use_hdr_2d:
			shot.linear_to_srgb()
			shot.convert(Image.FORMAT_RGB8)
		shot.save_png(path)
		print("[test] screenshot saved to %s at t=%.2f" % [path, Time.get_ticks_msec() / 1000.0])

func _exit_tree() -> void:
	# Static caches would otherwise outlive the engine's resource cleanup.
	Fx._tex.clear()
	TiltCabinet._mats.clear()
	FrontArt.clear_cache()
	UiTheme._theme = null
	UiTheme._bold = null
	UiTheme._display = null
	UiTheme._icon_mat = null

func _load() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	player_name = str(cfg.get_value("player", "name", player_name))
	last_address = str(cfg.get_value("net", "address", last_address))
	port = int(cfg.get_value("net", "port", port))
	master_volume = clampf(float(cfg.get_value("audio", "master", master_volume)), 0.0, 1.0)
	music_volume = float(cfg.get_value("audio", "music", music_volume))
	sfx_volume = float(cfg.get_value("audio", "sfx", sfx_volume))
	frag_limit = int(cfg.get_value("match", "frag_limit", frag_limit))
	time_limit_min = int(cfg.get_value("match", "time_limit", time_limit_min))
	screen_shake = bool(cfg.get_value("video", "shake", screen_shake))
	shake_strength = float(cfg.get_value("video", "shake_strength", shake_strength))
	fullscreen = bool(cfg.get_value("video", "fullscreen", fullscreen))
	game_mode = str(cfg.get_value("match", "mode", game_mode))
	map_name = str(cfg.get_value("match", "map", map_name))
	bot_count = int(cfg.get_value("match", "bots", bot_count))
	bot_skill = int(cfg.get_value("match", "bot_skill", bot_skill))
	fog = bool(cfg.get_value("match", "fog", fog))
	color_pref = int(cfg.get_value("player", "color", color_pref))
	hat = int(cfg.get_value("player", "hat", hat))
	show_hints = bool(cfg.get_value("player", "hints", show_hints))
	aim_assist = bool(cfg.get_value("input", "aim_assist", aim_assist))
	last_game = str(cfg.get_value("app", "last_game", last_game))
	race_mode = str(cfg.get_value("race", "mode", race_mode))
	race_track = str(cfg.get_value("race", "track", race_track))
	race_laps = int(cfg.get_value("race", "laps", race_laps))
	race_bots = clampi(int(cfg.get_value("race", "bot_cars", race_bots)), 0, 7)
	race_items = bool(cfg.get_value("race", "items", race_items))
	race_cup = bool(cfg.get_value("race", "cup", race_cup))
	car_body = int(cfg.get_value("race", "body", car_body))
	car_paint = int(cfg.get_value("race", "paint", car_paint))
	auto_gas = bool(cfg.get_value("race", "auto_gas", auto_gas))
	tilt_bots = clampi(int(cfg.get_value("tilt", "bots", tilt_bots)), 0, 7)
	tilt_bot_skill = clampi(int(cfg.get_value("tilt", "bot_skill", tilt_bot_skill)), 0, 2)
	tilt_minutes = clampi(int(cfg.get_value("tilt", "minutes", tilt_minutes)), 1, 10)
	tilt_camera = clampi(int(cfg.get_value("tilt", "camera", tilt_camera)), 0, 2)
	keep_bots = clampi(int(cfg.get_value("keep", "bots", keep_bots)), 0, 3)
	keep_rounds = 5 if int(cfg.get_value("keep", "rounds", keep_rounds)) >= 5 else 3
	keep_powerups = bool(cfg.get_value("keep", "powerups", keep_powerups))

## Test/automation switches on the command line (checked before loading),
## or a test script run (`-s res://tests/...`).
static func _automated_launch() -> bool:
	for arg in OS.get_cmdline_user_args():
		if arg.get_slice("=", 0) in ["--host", "--join", "--bot", "--quit-after", "--screenshot"]:
			return true
	var args := OS.get_cmdline_args()
	return args.has("-s") or args.has("--script")

## True when launched with test/automation switches: never save then.
## Latched at launch, since the menu and arena consume some switches
## (auto_host, quit_after) before the final save on quit.
func automated() -> bool:
	return _launched_automated or auto_host or auto_join != "" or bot or quit_after > 0.0 or screenshot_path != ""

func save() -> void:
	if automated():
		return
	var cfg := ConfigFile.new()
	cfg.set_value("player", "name", player_name)
	cfg.set_value("net", "address", last_address)
	cfg.set_value("net", "port", port)
	cfg.set_value("audio", "master", master_volume)
	cfg.set_value("audio", "music", music_volume)
	cfg.set_value("audio", "sfx", sfx_volume)
	cfg.set_value("match", "frag_limit", saved_setup.get("frag_limit", frag_limit))
	cfg.set_value("match", "time_limit", time_limit_min)
	cfg.set_value("video", "shake", screen_shake)
	cfg.set_value("video", "shake_strength", shake_strength)
	cfg.set_value("video", "fullscreen", fullscreen)
	cfg.set_value("match", "mode", saved_setup.get("game_mode", game_mode))
	cfg.set_value("match", "map", saved_setup.get("map_name", map_name))
	cfg.set_value("match", "bots", saved_setup.get("bot_count", bot_count))
	cfg.set_value("match", "bot_skill", saved_setup.get("bot_skill", bot_skill))
	cfg.set_value("match", "fog", saved_setup.get("fog", fog))
	cfg.set_value("player", "color", color_pref)
	cfg.set_value("player", "hat", hat)
	cfg.set_value("player", "hints", show_hints)
	cfg.set_value("input", "aim_assist", aim_assist)
	cfg.set_value("app", "last_game", last_game)
	cfg.set_value("race", "mode", race_saved.get("race_mode", race_mode))
	cfg.set_value("race", "track", race_saved.get("race_track", race_track))
	cfg.set_value("race", "laps", race_laps)
	cfg.set_value("race", "bot_cars", race_saved.get("race_bots", race_bots))
	cfg.set_value("race", "items", race_saved.get("race_items", race_items))
	cfg.set_value("race", "cup", race_saved.get("race_cup", race_cup))
	cfg.set_value("race", "body", car_body)
	cfg.set_value("race", "paint", car_paint)
	cfg.set_value("race", "auto_gas", auto_gas)
	cfg.set_value("tilt", "bots", tilt_bots)
	cfg.set_value("tilt", "bot_skill", tilt_bot_skill)
	cfg.set_value("tilt", "minutes", tilt_minutes)
	cfg.set_value("tilt", "camera", tilt_camera)
	cfg.set_value("keep", "bots", keep_bots)
	cfg.set_value("keep", "rounds", keep_rounds)
	cfg.set_value("keep", "powerups", keep_powerups)
	cfg.save(PATH)

func _parse_args() -> void:
	var bots_given := false
	var hints_given := false
	var mode_given := false
	var limit_given := false
	var race_bots_given := false
	var tilt_bots_given := false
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
			"--frag-limit":
				frag_limit = maxi(1, value.to_int())
				limit_given = true
				frag_limit_from_args = true
			"--quit-after": quit_after = value.to_float()
			"--screenshot": screenshot_path = value
			"--screenshot-times":
				screenshot_times = PackedFloat32Array()
				for t in value.split(","):
					screenshot_times.append(t.to_float())
			"--bots":
				bot_count = clampi(value.to_int(), 0, 7)
				bots_given = true
			"--bot-skill":
				bot_skill = clampi(value.to_int(), 0, 2)
				tilt_bot_skill = bot_skill
			"--self-skill": self_skill = clampi(value.to_int(), 0, 2)
			"--mode":
				game_mode = value
				mode_given = true
			"--map": map_name = value
			"--fog": fog = true
			"--no-fog": fog = false
			"--time-limit": time_limit_min = maxi(1, value.to_int())
			"--menu-page": menu_page = value
			"--quick-play": quick_play = true
			"--discovery-port": discovery_port = clampi(value.to_int(), 0, 65535)
			"--hints": hints_given = true
			"--soak": soak = true
			"--hat": hat = clampi(value.to_int(), 0, 12)
			"--color": color_pref = clampi(value.to_int(), -1, 7)
			"--race": race_launch = true
			"--race-mode": race_mode = value
			"--track": race_track = value
			"--laps": race_laps = clampi(value.to_int(), 0, 20)
			"--race-bots":
				race_bots = clampi(value.to_int(), 0, 7)
				race_bots_given = true
			"--items": race_items = true
			"--no-items": race_items = false
			"--cup": race_cup = true
			"--body": car_body = clampi(value.to_int(), 0, 3)
			"--paint": car_paint = clampi(value.to_int(), 0, 7)
			"--auto-gas": auto_gas = true
			"--couch": couch_devices = value.split(",", false)
			"--tilt": tilt_launch = true
			"--tilt-bots":
				tilt_bots = clampi(value.to_int(), 0, 7)
				tilt_bots_given = true
			"--tilt-minutes": tilt_minutes = clampi(value.to_int(), 1, 10)
			"--tilt-seed": tilt_seed = value.to_int()
			"--tilt-camera": tilt_camera = clampi(value.to_int(), 0, 2)
			"--keep": keep_launch = true
			"--keep-bots": keep_bots = clampi(value.to_int(), 0, 3)
			"--keep-rounds": keep_rounds = 5 if value.to_int() >= 5 else 3
			"--powerups": keep_powerups = true
			"--no-powerups": keep_powerups = false
			"--net-sim":
				var parts := value.split(",")
				net_sim = PackedFloat32Array([0.0, 0.0, 0.0])
				for i in range(mini(3, parts.size())):
					net_sim[i] = parts[i].to_float()
	# A `-s` test script counts too: it read no settings, so it must not save
	# its own over the player's (Audio.quit_game and the pause menu save).
	_launched_automated = automated() or _automated_launch()
	SkillLadder.persist = not _launched_automated
	if _launched_automated and OS.get_environment("GODOT_TEST_SOUND") != "1":
		# Test runs stay silent even without tools/godot_quiet.sh: someone may be
		# watching a video on this machine. GODOT_TEST_SOUND=1 to hear one.
		AudioServer.set_bus_mute(0, true)
	if automated():
		# Tests are reproducible: no hints, no bots unless asked for.
		show_hints = hints_given
		if not bots_given:
			bot_count = 0
		if not race_bots_given:
			race_bots = 0
		if not tilt_bots_given:
			tilt_bots = 0
	if not MODES.has(game_mode):
		game_mode = "ffa"
	if mode_given and not limit_given:
		apply_mode_defaults()
	if auto_host and map_name != "random":
		_check_host_map()

## --host: the map named on the command line must exist and support the
## mode; else (said out loud) one that does, fitting 1 + bot_count players
## if any does.
func _check_host_map() -> void:
	var maps := MapData.list_maps()
	var fits: Array = []
	var any: Array = []
	for m: Dictionary in maps:
		if not (m.modes as PackedStringArray).has(game_mode):
			continue
		if m.id == map_name:
			return
		any.append(m.id)
		var players := 1 + bot_count
		if players >= int(m.min_players) and players <= int(m.max_players):
			fits.append(m.id)
	var pool: Array = fits if not fits.is_empty() else any
	var pick: String = pool.pick_random() if not pool.is_empty() else "arena"
	var known := false
	for m: Dictionary in maps:
		known = known or m.id == map_name
	if known:
		print("[host] map %s does not support mode %s, using %s" % [map_name, game_mode, pick])
	else:
		print("[host] no map %s, using %s" % [map_name, pick])
	map_name = pick

## The mode's default score limit (Gun Game keeps the frag limit: unused).
func apply_mode_defaults() -> void:
	var limit := int(MODE_SCORE.get(game_mode, 0))
	if limit > 0:
		frag_limit = limit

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
	_keys("weapon_5", [KEY_5])
	_keys("weapon_6", [KEY_6])
	_keys("weapon_7", [KEY_7])
	_keys("weapon_last", [KEY_Q])
	_keys("reload", [KEY_R])
	_mouse("weapon_next", MOUSE_BUTTON_WHEEL_DOWN)
	_mouse("weapon_prev", MOUSE_BUTTON_WHEEL_UP)
	_keys("scoreboard", [KEY_TAB])
	_keys("pause", [KEY_ESCAPE])
	# Emotes: tap for the last one, hold to pick (EmotePicker).
	_keys("emote", [KEY_T])
	# Skidline: driving (arrows or WASD), drift, item, reset, horn.
	_keys("race_gas", [KEY_W, KEY_UP])
	_keys("race_brake", [KEY_S, KEY_DOWN])
	_keys("race_left", [KEY_A, KEY_LEFT])
	_keys("race_right", [KEY_D, KEY_RIGHT])
	_keys("race_drift", [KEY_SPACE, KEY_SHIFT])
	_keys("race_item", [KEY_E, KEY_CTRL, KEY_ENTER])
	_keys("race_reset", [KEY_R])
	_keys("race_horn", [KEY_H])
	_keys("race_spectate_next", [KEY_RIGHT, KEY_D])
	_keys("race_spectate_prev", [KEY_LEFT, KEY_A])
	_axis("race_gas", JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_axis("race_brake", JOY_AXIS_TRIGGER_LEFT, 1.0)
	_axis("race_left", JOY_AXIS_LEFT_X, -1.0)
	_axis("race_right", JOY_AXIS_LEFT_X, 1.0)
	InputMap.action_set_deadzone("race_gas", 0.08)
	InputMap.action_set_deadzone("race_brake", 0.08)
	InputMap.action_set_deadzone("race_left", 0.15)
	InputMap.action_set_deadzone("race_right", 0.15)
	_pad("race_gas", [JOY_BUTTON_A])
	_pad("race_brake", [JOY_BUTTON_X])
	_pad("race_drift", [JOY_BUTTON_RIGHT_SHOULDER, JOY_BUTTON_B])
	_pad("race_item", [JOY_BUTTON_LEFT_SHOULDER])
	_pad("race_reset", [JOY_BUTTON_Y])
	_pad("race_horn", [JOY_BUTTON_LEFT_STICK])
	_pad("race_spectate_next", [JOY_BUTTON_DPAD_RIGHT])
	_pad("race_spectate_prev", [JOY_BUTTON_DPAD_LEFT])
	_pad("emote", [JOY_BUTTON_DPAD_DOWN])
	# Tiltline: each end of the rod has its own motor. Keyboard: W/S the
	# left end, Up/Down (or I/K) the right; pad: the left and right sticks.
	_keys("tilt_left_up", [KEY_W])
	_keys("tilt_left_down", [KEY_S])
	_keys("tilt_right_up", [KEY_UP, KEY_I])
	_keys("tilt_right_down", [KEY_DOWN, KEY_K])
	_keys("tilt_camera", [KEY_C])
	_keys("tilt_start", [KEY_ENTER, KEY_KP_ENTER])
	_keys("tilt_watch_next", [KEY_E, KEY_RIGHT])
	_keys("tilt_watch_prev", [KEY_Q, KEY_LEFT])
	_axis("tilt_left_up", JOY_AXIS_LEFT_Y, -1.0)
	_axis("tilt_left_down", JOY_AXIS_LEFT_Y, 1.0)
	_axis("tilt_right_up", JOY_AXIS_RIGHT_Y, -1.0)
	_axis("tilt_right_down", JOY_AXIS_RIGHT_Y, 1.0)
	for a: String in ["tilt_left_up", "tilt_left_down", "tilt_right_up", "tilt_right_down"]:
		InputMap.action_set_deadzone(a, 0.12)
	_pad("tilt_camera", [JOY_BUTTON_Y])
	_pad("tilt_start", [JOY_BUTTON_A])
	_pad("tilt_watch_next", [JOY_BUTTON_RIGHT_SHOULDER, JOY_BUTTON_DPAD_RIGHT])
	_pad("tilt_watch_prev", [JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_DPAD_LEFT])
	# Gamepad, twin-stick: left stick moves, right stick aims (PlayerInput
	# applies the radial dead zones), triggers fire and throw.
	_axis("move_left", JOY_AXIS_LEFT_X, -1.0)
	_axis("move_right", JOY_AXIS_LEFT_X, 1.0)
	_axis("move_up", JOY_AXIS_LEFT_Y, -1.0)
	_axis("move_down", JOY_AXIS_LEFT_Y, 1.0)
	_axis("aim_left", JOY_AXIS_RIGHT_X, -1.0)
	_axis("aim_right", JOY_AXIS_RIGHT_X, 1.0)
	_axis("aim_up", JOY_AXIS_RIGHT_Y, -1.0)
	_axis("aim_down", JOY_AXIS_RIGHT_Y, 1.0)
	_axis("fire", JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_axis("grenade", JOY_AXIS_TRIGGER_LEFT, 1.0)
	InputMap.action_set_deadzone("fire", 0.3)
	InputMap.action_set_deadzone("grenade", 0.3)
	_pad("dash", [JOY_BUTTON_A, JOY_BUTTON_RIGHT_SHOULDER])
	_pad("reload", [JOY_BUTTON_X])
	# Buttons cycle on press (the wheel actions above fire on release).
	_pad("pad_weapon_next", [JOY_BUTTON_Y, JOY_BUTTON_DPAD_RIGHT])
	_pad("pad_weapon_prev", [JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_DPAD_LEFT])
	_pad("pause", [JOY_BUTTON_START])
	_pad("scoreboard", [JOY_BUTTON_BACK])
	# Menus: the built-in ui_* actions only know the D-pad and left stick.
	_pad("ui_accept", [JOY_BUTTON_A])
	_pad("ui_cancel", [JOY_BUTTON_B])

func _ensure(action: String) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.2)

func _keys(action: String, keys: Array) -> void:
	_ensure(action)
	for k: int in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k as Key
		InputMap.action_add_event(action, ev)

## Joypad buttons from any connected pad.
func _pad(action: String, buttons: Array) -> void:
	_ensure(action)
	for b: int in buttons:
		var ev := InputEventJoypadButton.new()
		ev.device = -1
		ev.button_index = b as JoyButton
		if not InputMap.action_has_event(action, ev):
			InputMap.action_add_event(action, ev)

## One direction of a joypad axis (value -1 or 1) from any connected pad.
func _axis(action: String, axis: int, value: float) -> void:
	_ensure(action)
	var ev := InputEventJoypadMotion.new()
	ev.device = -1
	ev.axis = axis as JoyAxis
	ev.axis_value = value
	if not InputMap.action_has_event(action, ev):
		InputMap.action_add_event(action, ev)

func _mouse(action: String, button: int) -> void:
	_ensure(action)
	var ev := InputEventMouseButton.new()
	ev.button_index = button as MouseButton
	InputMap.action_add_event(action, ev)
