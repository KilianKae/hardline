extends Node2D
## The Slapline scene (scenes/slap.tscn), the same on every peer. It keeps
## the table as the host's messages describe it (seats, hand counts, the
## face-up pile run) and draws it through SlapTable and SlapHud. On the host
## it also runs the SlapServer, which gets its players' slaps straight from
## here (exact host time) and remote ones through Net.
##
## One slap key each: solo it is SPACE / ENTER / a click / a pad's A; a couch
## game (2-4 at this screen) gives each player one key (Z, M, Q or P) or one
## pad. Esc / Start pauses.

const MENU := "res://scenes/slap_menu.tscn"
const SOLO_KEYS := [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]
const COUCH_KEYS := {"z": KEY_Z, "m": KEY_M, "q": KEY_Q, "p": KEY_P}

## A player at this machine.
class Local:
	var slot := 0
	var id := 0
	## "" (solo: every key, pad and the mouse), "z" / "m" / "q" / "p", or "pad:<n>".
	var device := ""
	var autopilot: SlapBot
	var slapped_flip := -1
	var auto_due := -1.0
	var auto_flip := -1

var server: SlapServer
var clock := SlapClock.new()
var roster := {}  # id -> {name, color, bot, wins}
var seats: Array = []
var counts: Array = []
var out: Array = []
var places: Array = []
var up: Array = []
var down := 0
var flip := 0
var turn := 0
var rules := SlapRules.SETS.classic
var minutes := 3.0
var phase := SlapServer.Phase.LOBBY
var left := 0.0
var results: Array = []
var locals: Array[Local] = []
var paused := false
var table: SlapTable
var hud: SlapHud
var _results_shown := 0
var _beeped := -1
var _elapsed := 0.0
# Test-run counters (the --quit-after summary).
var _flips_seen := 0
var _takes_seen := 0
var _slaps_sent := 0
var _wrong_seen := 0
var _games_seen := 0

func _ready() -> void:
	SlapConfig.ensure()
	Settings.last_game = "slap"
	if not Net.active():
		Net.host_lan(Settings.port)
	_make_locals()
	if Net.is_host():
		server = SlapServer.new(Net.local_id, {"rules": SlapConfig.rules, "minutes": SlapConfig.minutes,
			"skill": SlapConfig.skill, "bots": SlapConfig.bots, "lobby": SlapConfig.lobby, "seed": SlapConfig.seed})
		server.use_net(Net, Settings)
		phase = server.phase
		left = server.left
	else:
		_take_welcome(Net.welcome_state)
	table = SlapTable.new()
	table.game = self
	add_child(table)
	hud = SlapHud.new()
	hud.game = self
	add_child(hud)
	Audio.play_music("slap_loop")
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if locals.size() > 1 or Settings.bot else Input.MOUSE_MODE_VISIBLE
	Net.message.connect(_on_message)
	Net.session_ended.connect(_on_session_ended)
	Net.peer_gone.connect(_on_peer_gone)
	if server != null:
		var names := PackedStringArray()
		for i in range(1, locals.size()):
			names.append("Player %d" % (i + 1))
		var ids: Array = server.add_local(Net.local_id, Settings.player_name, names)
		for i in range(ids.size()):
			locals[i + 1].id = int(ids[i])
		locals.resize(ids.size() + 1)
		Lan.game_tag = "slap"
		Lan.game_map = SlapRules.SET_NAMES.get(SlapConfig.rules, "Classic").get_slice(":", 0)
	if Settings.bot:
		for lv in locals:
			lv.autopilot = SlapBot.new(2 if lv.slot == 0 else 1, 4242 + lv.slot + absi(hash(Settings.player_name)) % 9973)
	Net.set_dispatch(true)
	print("[slap] %s (%d local player%s)" % ["hosting" if Net.is_host() else "joined", locals.size(), "" if locals.size() == 1 else "s"])

func _exit_tree() -> void:
	Lan.game_tag = ""
	Lan.game_map = ""
	Net.set_dispatch(false)

func _make_locals() -> void:
	locals.clear()
	var devices := SlapConfig.couch
	if Net.is_host() and devices.size() >= 2:
		for i in range(mini(devices.size(), 4)):
			var lv := Local.new()
			lv.slot = i
			lv.device = devices[i]
			locals.append(lv)
	else:
		locals.append(Local.new())
	locals[0].id = Net.local_id

func is_split() -> bool:
	return locals.size() > 1

func local_by_id(id: int) -> Local:
	for lv in locals:
		if lv.id == id:
			return lv
	return null

func is_local(id: int) -> bool:
	return local_by_id(id) != null

func seat_of(id: int) -> int:
	return seats.find(id)

func id_at(seat: int) -> int:
	return int(seats[seat]) if seat >= 0 and seat < seats.size() else 0

func color_of(id: int) -> Color:
	var r: Dictionary = roster.get(id, {})
	return Player.COLORS[clampi(int(r.get("color", 0)), 0, Player.COLORS.size() - 1)]

func name_of(id: int) -> String:
	return str(roster.get(id, {}).get("name", "?"))

func playing() -> bool:
	return phase == SlapServer.Phase.PLAY or phase == SlapServer.Phase.SUDDEN

## The seat the table is drawn around (P1's, or the first seat when watching).
func home_seat() -> int:
	for lv in locals:
		var s := seat_of(lv.id)
		if s >= 0:
			return s
	return 0

## The key label a local player's seat shows.
func key_label(lv: Local) -> String:
	if lv.device.begins_with("pad:"):
		return "PAD %d  A" % (int(lv.device.substr(4)) + 1)
	if COUCH_KEYS.has(lv.device):
		return lv.device.to_upper()
	return "SPACE"

# --- Slapping ---------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if paused:
		return
	for lv in locals:
		if lv.autopilot == null and _is_slap(lv, event):
			get_viewport().set_input_as_handled()
			if phase == SlapServer.Phase.RESULTS:
				_continue()
			elif phase == SlapServer.Phase.LOBBY and server != null and lv.slot == 0:
				server.skip_lobby()
			else:
				slap(lv)
			return

func _is_slap(lv: Local, event: InputEvent) -> bool:
	if event is InputEventKey:
		var k := event as InputEventKey
		if not k.pressed or k.echo:
			return false
		if lv.device == "":
			return k.physical_keycode in SOLO_KEYS
		return COUCH_KEYS.has(lv.device) and k.physical_keycode == COUCH_KEYS[lv.device]
	if event is InputEventJoypadButton:
		var b := event as InputEventJoypadButton
		if not b.pressed or b.button_index != JOY_BUTTON_A:
			return false
		if lv.device == "":
			return true
		return lv.device == "pad:%d" % b.device
	if event is InputEventMouseButton and lv.device == "":
		var m := event as InputEventMouseButton
		return m.pressed and m.button_index == MOUSE_BUTTON_LEFT
	return false

## A local player slaps the pile as it is on this screen now.
func slap(lv: Local) -> void:
	var s := seat_of(lv.id)
	if not playing() or s < 0 or out[s] or flip <= 0 or lv.slapped_flip == flip:
		return
	lv.slapped_flip = flip
	_slaps_sent += 1
	table.slap_hand(s, -1)
	if server != null:
		server.slap(lv.id, flip, Net.now())
	else:
		Net.send_to_host([Proto.SL_SLAP, flip, clock.to_host(Net.now())])

func _continue() -> void:
	if Time.get_ticks_msec() - _results_shown < 900:
		return
	if server != null:
		server.skip_results()
	else:
		results.clear()

# --- Frame ------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if server != null:
		server.tick(delta)
	elif Net.is_client():
		var ping := clock.poll(Net.now())
		if not ping.is_empty():
			Net.send_to_host(ping, false)

func _process(delta: float) -> void:
	_elapsed += delta
	if Settings.quit_after > 0.0 and _elapsed >= Settings.quit_after:
		_quit_summary()
		return
	left = maxf(0.0, left - delta)
	var t := Net.now()
	for lv in locals:
		if lv.autopilot != null and lv.auto_due >= 0.0 and t >= lv.auto_due:
			lv.auto_due = -1.0
			if lv.auto_flip == flip:
				slap(lv)
	if phase == SlapServer.Phase.SUDDEN or (phase == SlapServer.Phase.PLAY and left <= 10.0):
		var n := int(ceil(left))
		if n != _beeped and n >= 1 and n <= 5:
			_beeped = n
			Audio.flat("slap_tick", -2.0)

# --- Messages ---------------------------------------------------------------------------

func _take_welcome(state: Dictionary) -> void:
	_take_setup(state.get("setup", {}))
	phase = int(state.get("phase", 0)) as SlapServer.Phase
	left = float(state.get("left", 0.0))
	roster.clear()
	for row: Array in state.get("roster", []):
		roster[int(row[0])] = {"name": str(row[1]), "color": int(row[2]), "bot": bool(row[3]), "wins": int(row[4])}
	var tb: Dictionary = state.get("table", {})
	if not tb.is_empty():
		seats = tb.get("seats", [])
		counts = tb.get("counts", [])
		out = tb.get("out", [])
		places = tb.get("places", [])
		up = tb.get("up", [])
		down = int(tb.get("down", 0))
		flip = int(tb.get("flip", 0))
		turn = int(tb.get("turn", 0))

func _take_setup(st: Dictionary) -> void:
	rules = int(st.get("rules", rules))
	minutes = float(st.get("minutes", minutes))
	seats = st.get("seats", seats)
	counts = (st.get("counts", counts) as Array).duplicate()
	out = []
	places = []
	for i in range(seats.size()):
		out.append(false)
		places.append(0)
	up = []
	down = 0
	flip = int(st.get("flip", flip))
	turn = int(st.get("turn", 0))

func _on_message(from: int, msg: Array) -> void:
	var kind: int = msg[0]
	if server != null and kind in Proto.FROM_CLIENT:
		server.handle(from, msg)
		return
	match kind:
		Proto.WELCOME:
			_take_welcome(msg[3])
			if Net.is_client():
				Net.send_to_host([Proto.LOOK, Settings.color_pref, 0])
			table.rebuild()
			hud.rebuild()
		Proto.JOINED:
			var id := int(msg[1])
			roster[id] = {"name": str(msg[2]), "color": int(msg[3]), "bot": bool(msg[4]), "wins": 0}
			if not bool(msg[4]) and not is_local(id):
				hud.feed("%s sat down" % str(msg[2]), color_of(id))
				Audio.flat("slap_join", -6.0)
			hud.rebuild()
		Proto.LEFT:
			var id := int(msg[1])
			if roster.has(id) and not bool(roster[id].bot):
				hud.feed("%s left" % name_of(id), UiTheme.MUTED)
			roster.erase(id)
			hud.rebuild()
		Proto.LOOK_SET:
			var id := int(msg[1])
			if roster.has(id):
				roster[id].color = int(msg[2])
		Proto.SL_CLOCK:
			clock.on_answer(float(msg[1]), float(msg[2]), Net.now())
		Proto.SL_SETUP:
			_take_setup(msg[1])
			results.clear()
			for lv in locals:
				lv.slapped_flip = -1
			table.deal()
			hud.rebuild()
		Proto.SL_FLOW: _on_flow(int(msg[1]), float(msg[2]))
		Proto.SL_FLIP: _on_flip(int(msg[1]), int(msg[2]), int(msg[3]), int(msg[5]))
		Proto.SL_SLAPPED: _on_slapped(int(msg[1]), int(msg[2]), int(msg[3]), int(msg[4]))
		Proto.SL_TAKE: _on_take(msg)
		Proto.SL_BURN:
			var s := int(msg[1])
			if s >= 0 and s < counts.size():
				counts[s] = int(msg[3])
				down += int(msg[2])
				table.burn(s, int(msg[2]), int(msg[4]))
		Proto.SL_OUT:
			var s := int(msg[1])
			if s >= 0 and s < out.size():
				out[s] = true
				places[s] = int(msg[2])
				var id := id_at(s)
				var why: String = ["ran out of cards", "slapped with nothing left", "was cut", "left"][clampi(int(msg[3]), 0, 3)]
				hud.feed("%s %s · %s" % [name_of(id), why, _ordinal(int(msg[2]))], color_of(id))
				table.knocked(s, int(msg[3]))
				if playing():
					Audio.flat("slap_out", -4.0)
		Proto.SL_RESULTS:
			results = msg[1]
			_games_seen += 1
			_results_shown = Time.get_ticks_msec()
			for row: Array in results:
				if roster.has(int(row[0])):
					roster[int(row[0])].wins = int(row[9])
			var winner := int(results[0][0]) if not results.is_empty() else 0
			Audio.flat("slap_win" if is_local(winner) or not is_split() else "slap_win", -2.0)
			if not Settings.bot and not is_split():
				for row: Array in results:
					if int(row[0]) == locals[0].id:
						SlapConfig.record(int(row[3]) == 1, int(row[7]))
			hud.show_results()

func _on_flow(p: int, l: float) -> void:
	var old := phase
	phase = p as SlapServer.Phase
	left = l
	if phase == old:
		return
	match phase:
		SlapServer.Phase.PLAY:
			hud.big("SLAP!", UiTheme.ACCENT_2, 0.9)
			Audio.flat("go", -4.0)
			Audio.play_music("slap_loop", 0.5)
		SlapServer.Phase.SUDDEN:
			hud.big("SUDDEN DEATH", UiTheme.ACCENT, 2.2, "Lowest stack is cut every %d s · wrong slaps cost 2" % int(SlapServer.CUT_EVERY))
			Audio.flat("slap_sudden", -2.0)
			Audio.play_music("slap_sudden_loop", 0.3)
			table.shake(16.0)
		SlapServer.Phase.RESULTS:
			Audio.play_music("slap_menu_loop", 1.0)
		SlapServer.Phase.LOBBY, SlapServer.Phase.DEAL:
			pass
	_beeped = -1

func _on_flip(k: int, s: int, card: int, hand_left: int) -> void:
	flip = k
	turn = (s + 1) % maxi(1, seats.size())
	if s >= 0 and s < counts.size():
		counts[s] = hand_left
	up.append(card)
	_flips_seen += 1
	table.flip_card(s, card, k)
	for lv in locals:
		if lv.autopilot != null and seat_of(lv.id) >= 0 and not out[seat_of(lv.id)]:
			var d := lv.autopilot.react(up, rules, phase == SlapServer.Phase.SUDDEN)
			lv.auto_due = Net.now() + d if d >= 0.0 else -1.0
			lv.auto_flip = k

func _on_slapped(s: int, k: int, result: int, ms: int) -> void:
	var id := id_at(s)
	var mine := is_local(id) and result == SlapServer.Res.IN
	if not mine and not (is_local(id) and local_by_id(id).slapped_flip == k):
		table.slap_hand(s, result)
	else:
		table.mark_hand(s, result)
	match result:
		SlapServer.Res.WRONG:
			_wrong_seen += 1
			table.seat_text(s, "WRONG!", UiTheme.ACCENT)
			Audio.flat("slap_wrong", -3.0 if is_local(id) else -9.0)
		SlapServer.Res.LATE:
			table.seat_text(s, "TOO LATE  %.2f s" % (ms / 1000.0) if ms > 0 else "TOO LATE", UiTheme.MUTED)
			if is_local(id):
				Audio.flat("slap_late", -4.0)

func _on_take(msg: Array) -> void:
	var s := int(msg[1])
	var rule := int(msg[3])
	var ms := int(msg[5])
	var margin := int(msg[6])
	var pile := int(msg[7])
	_takes_seen += 1
	if s >= 0 and s < counts.size():
		counts[s] = int(msg[4])
	var id := id_at(s)
	var col := color_of(id)
	if rule != 0:
		var sub := "%s takes %d  ·  %.2f s" % [name_of(id), pile, ms / 1000.0]
		if margin >= 0 and margin < 100:
			sub += "  ·  by %d ms!" % margin
		hud.big(SlapRules.NAMES.get(rule, "SLAP") + "!", SlapRules.COLORS.get(rule, col), 1.5, sub, col)
		Audio.flat("slap_call", -2.0)
	else:
		hud.big("KEPT", UiTheme.MUTED, 1.2, "Nobody could flip: %s keeps the pile" % name_of(id), col)
	table.take(s, pile)
	up.clear()
	down = 0
	turn = s
	Audio.flat("slap_take", -3.0, 0.0, 1.0 if pile < 12 else 0.92)

static func _ordinal(n: int) -> String:
	if n % 100 in [11, 12, 13]:
		return "%dth" % n
	return "%d%s" % [n, {1: "st", 2: "nd", 3: "rd"}.get(n % 10, "th")]

func _on_peer_gone(id: int) -> void:
	if server != null:
		server.remove_player(id)

func _on_session_ended(reason: String) -> void:
	Settings.menu_notice = reason
	get_tree().change_scene_to_file.call_deferred(MENU)

func leave_game() -> void:
	if Party.leave_game():
		return
	Net.leave()
	Settings.menu_notice = ""
	get_tree().change_scene_to_file.call_deferred(MENU)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		hud.toggle_pause()
		get_viewport().set_input_as_handled()

func _quit_summary() -> void:
	Settings.quit_after = 0.0
	print("[slap-summary] id %d phase %d flips_seen %d takes_seen %d slaps_sent %d wrong_seen %d games_seen %d seats %d roster %d clock_offset %.4f rtt %.3f samples %d dropped %d fps %d" % [
		Net.local_id, phase, _flips_seen, _takes_seen, _slaps_sent, _wrong_seen, _games_seen, seats.size(), roster.size(),
		clock.offset, clock.rtt, clock.samples, Net.dropped_messages, Engine.get_frames_per_second()])
	if server != null:
		print("[slap-host-summary] " + server.summary())
	Audio.quit_game()
