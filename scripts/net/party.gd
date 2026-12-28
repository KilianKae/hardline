class_name Party
extends Node
## The party: friends who stay together across games (a child of the `Net`
## autoload, reached with `Party.get_party()`).
##
## A party is one ordinary Net session (a Steam lobby or a LAN/direct-IP ENet
## host) that is never torn down between games. The host's machine runs one
## authority at a time:
##
## - In the party view (the start screen, or a game's own menu the host
##   opened from it) this node answers every HELLO with a WELCOME whose state
##   has game "party", and keeps the roster: names, ready flags, suggestions.
## - When the host starts a game it broadcasts P_GO <game> and calls
##   `Net.regroup()`: every player goes back to "waiting for hello" on the
##   host, and `Net.rehello()` on each client. The host opens the game's
##   scene, whose server answers the fresh HELLOs exactly as if each player
##   had just joined (games need no party code for this), and each client
##   follows its new WELCOME's `game` to the same scene.
## - Leaving the game (the one hook every game calls, `Party.leave_game()`)
##   does the same with P_GO "party": everyone lands back in the party view.
##
## Party messages (P_PICK, P_READY up; P_STATE, P_GO down) are handled by Net
## at once, outside the game's message stream, so games never see them.

signal changed
signal pause_changed(paused: bool, by: String)

const START := "res://scenes/games_hub.tscn"
const SteamTransport = preload("res://scripts/net/transport_steam.gd")
const PORT_TRIES := 10
## The host re-sends the party state this often (late joiners, lost peers).
const STATE_EVERY := 2.0

static var _inst: Party

## This machine hosts the party.
var hosting := false
## This client belongs to a party (welcomed into one, or told by its host).
var member := false
## Host: no game runs (party view, or a game's own menu): joiners get the
## party's WELCOME.
var in_lobby := false
## The game being played right now ("" in the party view).
var playing := ""
## The host's pick (the game it selected for everyone).
var pick := ""
## Host: the game whose own menu the host opened from the party view.
var setting_up := ""
## Client: own suggestion and ready flag.
var my_pick := ""
var my_ready := false
## Host: id -> {name, ready, pick}.
var roster := {}
## Client: the host's last P_STATE (host: its own, see `state()`).
var last_state := {}
## Why the last party ended, for the start screen.
var notice := ""
## Client: joined from the start screen: follow the welcome wherever it goes.
var _joining := false
var _invite_on_ready := false
var _dirty := false
var _since_state := 0.0
var _launch_checked := false
var _booted := false
var _scene_now := ""
var _scene_before := ""
var _names := {}
## Party host froze the current game for everyone (`Proto.P_PAUSE`).
var remote_paused := false
var paused_by := ""

static func get_party() -> Party:
	return _inst

## THE PER-GAME HOOK. A game's "leave" (pause menu, results screen) calls it
## first: in a party it takes over and returns true (the host brings
## everyone back to the party view; a member leaves the party for the start
## screen), else it returns false and the game leaves as it always did.
static func leave_game() -> bool:
	if _inst == null or not _inst.in_party():
		return false
	_inst._leave_game_now()
	return true

## Optional: the words for a game's leave button ("LEAVE RACE" alone;
## "BACK TO THE PARTY" for a party host, "LEAVE THE PARTY" for a member).
static func leave_label(alone: String) -> String:
	if not active():
		return alone
	return "BACK TO THE PARTY" if _inst.is_host() else "LEAVE THE PARTY"

## In a party right now (host or member, connected).
static func active() -> bool:
	return _inst != null and _inst.in_party()

## RESULTS AND REMATCH SCREENS. In a party the host must be able to take
## everyone back to the party view from the end-of-match screen, not only
## from the pause menu. Next to REMATCH / NEXT:
##   if Party.can_end_game():          # this machine hosts the party
##       add a button Party.BACK_LABEL that calls Party.end_game()
##   elif Party.active():              # a party member
##       show Party.wait_note() ("Sam picks what's next")
## Rematch stays as the game has it. Party.end_game() does what the host's
## leave hook does (everyone follows to the party view).
const BACK_LABEL := "BACK TO THE PARTY"

static func can_end_game() -> bool:
	return active() and _inst.is_host()

static func end_game() -> void:
	if can_end_game():
		_inst.back_to_party()

static func wait_note() -> String:
	if not active() or _inst.is_host():
		return ""
	return "%s picks what's next" % _inst.host_name()

## True when this machine hosts an active online party with remote members.
static func can_pause_party() -> bool:
	return active() and _inst.is_host() and not Net.members.is_empty()

static func is_party_paused() -> bool:
	return _inst != null and _inst.remote_paused

static func paused_by_name() -> String:
	return _inst.paused_by if _inst != null else ""

## Host: freeze or resume the current game for every party member.
static func set_party_paused(on: bool) -> void:
	if _inst == null or not _inst.is_host():
		return
	var who := Settings.player_name if on else ""
	_inst._set_remote_pause(on, who)
	Net.party_send([Proto.P_PAUSE, 1 if on else 0, who])

func _set_remote_pause(on: bool, by: String) -> void:
	if remote_paused == on and paused_by == by:
		return
	remote_paused = on
	paused_by = by if on else ""
	pause_changed.emit(remote_paused, paused_by)

## How long "You joined Mia's game…" stays up.
const JOIN_NOTE_SECONDS := 7.0
var _note: CanvasLayer
var _note_text := ""

func _ready() -> void:
	_inst = self
	process_mode = Node.PROCESS_MODE_ALWAYS
	Net.party_message.connect(_on_party_message)
	Net.message.connect(_on_message)
	Net.joined.connect(_on_joined)
	Net.session_ended.connect(_on_session_ended)
	Net.accepted.connect(_on_accepted)
	Net.steam_lobby_ready.connect(_on_lobby_ready)

func in_party() -> bool:
	return Net.active() and (hosting and Net.is_host() or member and Net.is_client())

func is_host() -> bool:
	return hosting and Net.is_host()

# --- Hosting -----------------------------------------------------------------------

## Starts a party (Steam lobby, or a LAN host on the first free port).
func host(steam: bool) -> Error:
	if in_party():
		return OK
	notice = ""
	var err: Error = ERR_UNAVAILABLE
	if steam:
		err = Net.host_steam()
	else:
		for i in range(PORT_TRIES):
			err = Net.host_lan(Settings.port + i)
			if err == OK:
				break
	if err != OK:
		return err
	hosting = true
	member = false
	playing = ""
	roster = {}
	_names = {}
	_add(Net.local_id, Settings.player_name)
	roster[Net.local_id].ready = true
	enter_lobby()
	print("[party] hosting a party (%s)" % Net.kind_label)
	return OK

## The start screen calls this whenever it opens: the party view is up.
func enter_lobby() -> void:
	if not in_party():
		return
	if hosting:
		in_lobby = true
		playing = ""
		setting_up = ""
		_sync_lan()
		_steam_status()
	Net.set_dispatch(true)
	_dirty = true
	changed.emit()

## Host: start `id` (a Games id) for everyone, with that game's last setup.
func start(id: String) -> void:
	var g := Games.by_id(id)
	if not is_host() or g.is_empty():
		return
	if roster.size() > Games.max_players(id):
		# The game would refuse the extra players, who would drop out of the
		# party: stay in the party view (the START button checks this too).
		notice = "%s seats %d: the party has %d." % [str(g.get("title", id)).capitalize(), Games.max_players(id), roster.size()]
		print("[party] %s refused: it seats %d, the party has %d" % [id, Games.max_players(id), roster.size()])
		changed.emit()
		return
	Settings.couch_devices = PackedStringArray()
	Settings.last_game = id
	Settings.save()
	_go(id)
	print("[party] starting %s for %d players" % [id, roster.size()])
	get_tree().change_scene_to_file.call_deferred(str(g.scene))

## Host: everyone back to the party view.
func back_to_party() -> void:
	if not is_host():
		return
	_go("party")
	print("[party] back to the party view")
	get_tree().change_scene_to_file.call_deferred(START)

## Net.host_lan / host_steam while hosting a party (a game's own menu,
## opened from the party view, pressed its host button): start the game
## the menu belongs to on the party's connection. True when it did.
func host_from_menu() -> bool:
	if not is_host():
		return false
	# The game whose setup the host opened; not Settings.last_game, which
	# several menus never set (it would start the previous game).
	var id := setting_up if setting_up != "" else pick
	if roster.size() > Games.max_players(id):
		# The game would refuse the extra players (and they would lose the
		# party): back to the party view instead.
		notice = "%s seats %d: the party has %d." % [str(Games.by_id(id).get("title", id)).capitalize(), Games.max_players(id), roster.size()]
		setting_up = ""
		get_tree().change_scene_to_file.call_deferred(START)
		return true
	Settings.couch_devices = PackedStringArray()
	_go(id)
	print("[party] %s's menu started it for the party" % id)
	Net.session_started.emit.call_deferred()
	return true

## Host: open `id`'s own menu to change its setup; the party waits (its
## host button then starts the game for everyone).
func open_setup(id: String) -> void:
	var g := Games.by_id(id)
	if not is_host() or g.is_empty():
		return
	select(id)
	setting_up = id
	_dirty = true
	get_tree().change_scene_to_file.call_deferred(str(g.menu))

## Net.join_* / Net.leave() from a game's menu the party host opened for its
## setup (Quick Play finding another game nearby, JOIN, the menu's Cancel):
## refused, so the party survives. END PARTY is on the start screen.
func blocks_join() -> bool:
	return _setup_guard("join")

func blocks_leave() -> bool:
	return _setup_guard("leave")

func _setup_guard(what: String) -> bool:
	if is_host() and setting_up != "":
		print("[party] a %s from %s's menu was refused: the party host is setting it up" % [what, setting_up])
		return true
	return false

func _go(id: String) -> void:
	_set_remote_pause(false, "")
	setting_up = ""
	in_lobby = id == "party"
	playing = "" if in_lobby else id
	if not in_lobby:
		pick = id
	for rec: Dictionary in roster.values():
		rec.pick = ""
		rec.ready = false
	if roster.has(Net.local_id):
		roster[Net.local_id].ready = true
	Net.party_send([Proto.P_GO, id])
	Net.regroup()
	# The next scene sets its own beacon tags.
	Lan.game_tag = ""
	Lan.game_map = ""
	_dirty = true
	changed.emit()

## Host: select the game everyone will play (shown on every member's list).
func select(id: String) -> void:
	if not is_host() or (id != "" and Games.by_id(id).is_empty()) or id == pick:
		return
	pick = id
	_sync_lan()
	_dirty = true
	changed.emit()

func kick(id: int) -> void:
	if is_host() and id != Net.local_id:
		Net.kick(id)
		roster.erase(id)
		_dirty = true
		changed.emit()

# --- Members -----------------------------------------------------------------------

func suggest(id: String) -> void:
	if not member or not Net.is_client():
		return
	my_pick = id
	Net.send_to_host([Proto.P_PICK, id])
	changed.emit()

func set_ready(on: bool) -> void:
	if not member or not Net.is_client():
		return
	my_ready = on
	Net.send_to_host([Proto.P_READY, 1 if on else 0])
	changed.emit()

func join_lan(address: String, port: int) -> Error:
	_reset()
	notice = ""
	_joining = true
	var err := Net.join_lan(address, port)
	if err != OK:
		_joining = false
	changed.emit()
	return err

## Joins a Steam lobby (a friend's party or game) from the start screen.
func join_steam(lobby: int, from_invite := false) -> Error:
	_reset()
	if Net.active():
		Net.leave()
	notice = ""
	_joining = true
	if from_invite and _current_scene() != START:
		get_tree().change_scene_to_file.call_deferred(START)
	var err := Net.join_steam(lobby)
	if err != OK:
		_joining = false
		notice = "Steam is not available."
	changed.emit()
	return err

## Leaves the party (the host's leaving ends it for everyone).
func leave() -> void:
	setting_up = ""
	Net.leave()
	_reset()
	changed.emit()

func joining() -> bool:
	return _joining and Net.is_client() and not Net.is_welcomed()

## Client between games: the host moved the party and its next welcome has
## not come yet.
func moving() -> bool:
	return member and Net.is_client() and not Net.is_welcomed()

# --- Steam -------------------------------------------------------------------------

## Opens the overlay's invite dialog, starting a Steam party first when
## there is none. False when this party is on LAN or Steam is missing.
func invite_steam() -> bool:
	if not Net.steam_available():
		return false
	if not in_party():
		_invite_on_ready = true
		return host(true) == OK
	if not Net.is_steam():
		return false
	if Net.steam_lobby() == 0:
		_invite_on_ready = true
	else:
		Net.invite_friends()
	return true

func invite_friend(friend_id: int) -> bool:
	if not Net.is_steam() or Net.transport == null or not Net.transport.has_method("invite_user"):
		return false
	return bool(Net.transport.call("invite_user", friend_id))

func _on_lobby_ready(_lobby: int) -> void:
	if not hosting:
		return
	if roster.size() == 1 and not roster.has(Net.local_id):
		# Steam gave the host its id with the lobby.
		var rec: Dictionary = roster.values()[0]
		roster = {Net.local_id: rec}
	_sync_lan()
	_steam_status()
	if _invite_on_ready:
		_invite_on_ready = false
		Net.invite_friends()
	changed.emit()

func _steam_status() -> void:
	if Net.transport == null or not Net.transport.has_method("set_status"):
		return
	var title := str(Games.by_id(playing).get("title", "")) if playing != "" else ""
	Net.transport.call("set_status", "In a party" + (" · " + title.capitalize() if title != "" else ""))
	Net.transport.call("set_data", "party", "1")
	Net.transport.call("set_data", "pick", pick)

# --- State -------------------------------------------------------------------------

## The party as every member sees it.
func state() -> Dictionary:
	if not hosting:
		return last_state
	var rows: Array = []
	var ids: Array = roster.keys()
	ids.sort_custom(func(a: int, b: int) -> bool:
		return a == Net.local_id or (b != Net.local_id and a < b))
	for id: int in ids:
		var r: Dictionary = roster[id]
		rows.append([id, str(r.name), 1 if r.ready else 0, str(r.pick)])
	return {"host": Net.local_id, "pick": pick, "playing": playing, "lobby": in_lobby,
		"setup": setting_up, "members": rows, "via": Net.kind_label}

## [{id, name, ready, pick, host, me}], host first.
func members() -> Array:
	var out: Array = []
	if not in_party():
		return out
	var s := state()
	var host_id := int(s.get("host", 0))
	for row: Variant in s.get("members", []):
		if not row is Array or (row as Array).size() < 4:
			continue
		var r: Array = row
		out.append({"id": int(r[0]), "name": str(r[1]), "ready": int(r[2]) != 0, "pick": str(r[3]),
			"host": int(r[0]) == host_id, "me": int(r[0]) == Net.local_id})
	return out

func ready_count() -> int:
	var n := 0
	for m: Dictionary in members():
		if m.ready:
			n += 1
	return n

func host_name() -> String:
	for m: Dictionary in members():
		if m.host:
			return str(m.name)
	return "the host"

func _add(id: int, pname: String) -> void:
	if roster.has(id):
		return
	roster[id] = {"name": pname, "ready": false, "pick": ""}
	_dirty = true

func _send_state_to(id: int) -> void:
	if is_host() and id in Net.peer_ids():
		Net.send_to(id, [Proto.P_STATE, state()])

func _sync_lan() -> void:
	if not is_host() or not in_lobby:
		return
	Lan.race_track = ""
	Lan.tilt_round = 0
	Lan.game_tag = "party"
	Lan.game_map = str(Games.by_id(pick).get("title", ""))

# --- Net events --------------------------------------------------------------------

func _on_message(from: int, msg: Array) -> void:
	if not hosting or not Net.is_host() or msg[0] != Proto.HELLO or from == Net.local_id:
		return
	var pname := Settings.clean_name(str(msg[2]))
	if pname == "":
		pname = "Player %d" % (roster.size() + 1)
	_names[from] = pname
	if not in_lobby:
		return  # a game is on: its server answers (we keep the name)
	if from in Net.members:
		return
	Net.accept(from)
	Net.send_to(from, [Proto.WELCOME, from, Proto.PROTOCOL, {"game": "party", "party": state()}])
	print("[party] %s joined the party view" % pname)

func _on_accepted(id: int) -> void:
	if not hosting:
		return
	_add(id, str(_names.get(id, "Player")))
	if roster[id].name == "Player" and _names.has(id):
		roster[id].name = _names[id]
	changed.emit()
	# After the scene's own WELCOME (sent right after accepting).
	_send_state_to.call_deferred(id)
	if remote_paused:
		Net.send_to(id, [Proto.P_PAUSE, 1, paused_by])

func _on_party_message(from: int, msg: Array) -> void:
	match int(msg[0]):
		Proto.P_PICK:
			if hosting and roster.has(from):
				var id := str(msg[1])
				roster[from].pick = id if not Games.by_id(id).is_empty() else ""
				_dirty = true
				changed.emit()
		Proto.P_READY:
			if hosting and roster.has(from):
				roster[from].ready = int(msg[1]) != 0
				_dirty = true
				changed.emit()
		Proto.P_STATE:
			if hosting:
				return
			var was := member
			member = true
			_joining = false
			last_state = msg[1]
			pick = str(last_state.get("pick", ""))
			playing = str(last_state.get("playing", ""))
			if not was and _current_scene() == START and Net.is_welcomed():
				enter_lobby()
			changed.emit()
		Proto.P_GO:
			if hosting:
				return
			member = true
			_set_remote_pause(false, "")
			var id := str(msg[1])
			playing = "" if id == "party" else id
			if id != "party":
				pick = id
			my_pick = ""
			my_ready = false
			print("[party] the host moves the party to %s" % id)
			if _current_scene() != START:
				get_tree().change_scene_to_file.call_deferred(START)
			changed.emit()
		Proto.P_PAUSE:
			if hosting:
				return
			member = true
			_set_remote_pause(int(msg[1]) != 0, str(msg[2]))

func _on_joined() -> void:
	# Not for the start screen's JOIN (picked on purpose, and maybe a party
	# already playing): for Quick Play or a menu's JOIN dropping you in.
	if not member and not _joining and str(Net.welcome_state.get("game", "")) != "party":
		_show_join_note()
	if not (_joining or member):
		return
	_joining = false
	var game := str(Net.welcome_state.get("game", ""))
	if game == "":
		game = "shooter"
	if game == "party":
		member = true
		playing = ""
		var s: Variant = Net.welcome_state.get("party", {})
		if s is Dictionary:
			last_state = s
			pick = str(last_state.get("pick", ""))
		print("[party] in the party view of %s" % host_name())
		if _current_scene() != START:
			get_tree().change_scene_to_file.call_deferred(START)
		else:
			enter_lobby()
		changed.emit()
		return
	playing = game
	var scene := Games.scene_for(game)
	if scene == "":
		scene = "res://scenes/arena.tscn"
	print("[party] following the host into %s" % game)
	get_tree().change_scene_to_file.call_deferred(scene)
	changed.emit()

func _on_session_ended(reason: String) -> void:
	var was := hosting or member or _joining
	_reset()
	if was:
		notice = "The party is over: %s" % reason if reason != "" else "The party is over."
		changed.emit()

func _reset() -> void:
	hosting = false
	member = false
	in_lobby = false
	playing = ""
	setting_up = ""
	my_pick = ""
	my_ready = false
	roster = {}
	last_state = {}
	_joining = false
	_invite_on_ready = false
	_set_remote_pause(false, "")

## Joined someone's game outside a party (Quick Play found it on the
## network, or a JOIN): say whose, for a few seconds over whatever opens, and
## how to get out, so nobody lands in a stranger's game without noticing.
func _show_join_note() -> void:
	var who := Net.join_host if Net.join_host != "" else ("a friend" if Net.is_steam() else "someone")
	var game := str(Net.welcome_state.get("game", ""))
	var title := str(Games.by_id(game if game != "" else "shooter").get("title", "")).capitalize()
	var where := "on Steam" if Net.is_steam() else "on your network"
	_note_text = "You joined %s's %s game %s  ·  Esc: leave" % [who, title, where]
	print("[party] %s" % _note_text)
	if DisplayServer.get_name() == "headless":
		return
	if _note == null:
		_note = CanvasLayer.new()
		_note.layer = 95
		add_child(_note)
		var lbl := UiTheme.bold("", 16, Color.WHITE)
		lbl.add_theme_stylebox_override("normal", UiTheme.box(Color(0.03, 0.035, 0.05, 0.9), Color(UiTheme.ACCENT_2, 0.8), 8, 1, 10))
		lbl.set_anchors_preset(Control.PRESET_CENTER_TOP)
		lbl.grow_horizontal = Control.GROW_DIRECTION_BOTH
		lbl.offset_top = 128  # below the games' top HUD lines
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_note.add_child(lbl)
	var l := _note.get_child(0) as Label
	l.text = "  %s  " % _note_text
	l.modulate.a = 1.0
	_note.visible = true
	var tw := create_tween()
	tw.tween_interval(JOIN_NOTE_SECONDS)
	tw.tween_property(l, "modulate:a", 0.0, 0.8)
	tw.tween_callback(func() -> void: _note.visible = false)

func _leave_game_now() -> void:
	if is_host():
		back_to_party()
		return
	leave()
	notice = "You left the party."
	Settings.menu_notice = ""
	get_tree().change_scene_to_file.call_deferred(START)

# --- Start-up and scene bookkeeping ---------------------------------------------------

## True once per launch: the main menu's first visit shows the start
## screen instead (never in automated runs, or with a launch request).
func take_boot() -> bool:
	if _booted:
		return false
	_booted = true
	return not Settings.automated() and not Settings.auto_host and Settings.auto_join == "" \
		and not Settings.quick_play

## A Steam lobby from the launch line (a friend's invite started the game),
## once per launch.
func take_launch_lobby() -> int:
	if _launch_checked:
		return 0
	_launch_checked = true
	return SteamTransport.launch_lobby()

## The scene shown before the one at `own_path` (main_menu.gd: coming back
## from a game's own menu lands on the start screen). Works from `_ready`,
## whether or not the tree already calls the new scene current.
func came_from(own_path: String) -> String:
	return _scene_now if _scene_now != own_path else _scene_before

func _current_scene() -> String:
	var cs := get_tree().current_scene
	return cs.scene_file_path if cs != null else ""

func _process(delta: float) -> void:
	var cur := _current_scene()
	if cur != _scene_now and cur != "":  # "" between two scenes
		_scene_before = _scene_now
		_scene_now = cur
	if not hosting:
		return
	if not Net.is_host():
		_reset()
		changed.emit()
		return
	var peers := Net.peer_ids()
	for id: int in roster.keys():
		if id != Net.local_id and not id in peers:
			roster.erase(id)
			_dirty = true
			changed.emit()
	_since_state += delta
	if _dirty or _since_state >= STATE_EVERY:
		_dirty = false
		_since_state = 0.0
		Net.party_send([Proto.P_STATE, state()])
		_steam_status()
