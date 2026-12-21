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
	## The human model (--slap-human): presses this player's real key.
	var human: SlapBot
	var human_due := -1.0
	var human_flip := -1
	var human_up := 0
	var human_d := 0.0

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
var challenge_owner := -1
var challenge_target := -1
var challenge_left := 0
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
## The last flip that showed a pattern, and whether anyone slapped it in time
## (else the feed says what was missed, so newcomers learn the patterns).
var _hit_flip := -1
var _hit_bits := 0
var _hit_claimed := false
## Players who left during this game: their seat keeps their name and colour.
var _gone := {}
## One player at this screen: your slaps that were in, per flip (ms), so a
## take you lost by a hair can say so.
var _my_in := {}
var _my_out_ms := -1
var _final_behind := -1
## The results' line about you when you did not win ("lost the final slap by
## 40 ms", "out 12 s before the end"); empty when you won or on a couch.
var close_line := ""

func _ready() -> void:
	SlapConfig.ensure()
	Settings.last_game = "slap"
	if not Net.active():
		# Opened directly (no menu, no party): host on the first free port.
		for i in range(10):
			if Net.host_lan(Settings.port + i) == OK:
				break
		if not Net.active():
			Settings.menu_notice = "Could not host: the ports %d-%d are busy." % [Settings.port, Settings.port + 9]
			get_tree().change_scene_to_file.call_deferred(MENU)
			return
	_make_locals()
	SlapBot.even = SlapConfig.human >= 0
	quick = SlapConfig.quick and not Party.active() and Net.is_host()
	SlapConfig.quick = false
	if Net.is_host():
		server = SlapServer.new(Net.local_id, {"rules": SlapConfig.rules, "minutes": SlapConfig.minutes,
			"skill": SkillLadder.quick_skill(LADDER_ID) if quick else SlapConfig.skill,
			"bots": QUICK_BOTS if quick else SlapConfig.bots, "lobby": SlapConfig.lobby, "seed": SlapConfig.seed,
			"open": SlapConfig.open or Party.active()})
		SlapConfig.open = false
		server.use_net(Net, Settings)
		phase = server.phase
		left = server.left
	else:
		_take_welcome(Net.welcome_state)
	table = SlapTable.new()
	table.game = self
	add_child(table)
	table.face_shown.connect(_on_face_shown)
	hud = SlapHud.new()
	hud.game = self
	add_child(hud)
	if hud_results_pending:
		hud_results_pending = false
		hud.show_results()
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
	if SlapConfig.human >= 0:
		for lv in locals:
			lv.human = SlapBot.new(SlapConfig.human, 777 + lv.slot)
	elif Settings.bot:
		for lv in locals:
			lv.autopilot = SlapBot.new(2 if lv.slot == 0 else 1, 4242 + lv.slot + absi(hash(Settings.player_name)) % 9973)
	Net.set_dispatch(true)
	print("[slap] %s (%d local player%s)" % ["hosting" if Net.is_host() else "joined", locals.size(), "" if locals.size() == 1 else "s"])

func _exit_tree() -> void:
	# A couch table is set up for one game: never carry it into the next
	# (a party start opens this scene without the menu).
	SlapConfig.couch = PackedStringArray()
	Lan.game_tag = ""
	Lan.game_map = ""
	Net.set_dispatch(false)

func _make_locals() -> void:
	locals.clear()
	var devices := SlapConfig.couch
	if Net.is_host() and devices.size() >= 2 and not Party.active():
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
	var r: Dictionary = roster.get(id, _gone.get(id, {}))
	return Player.COLORS[clampi(int(r.get("color", 0)), 0, Player.COLORS.size() - 1)]

func name_of(id: int) -> String:
	return str(roster.get(id, _gone.get(id, {})).get("name", "?"))

## True when `id` is the one player at this screen (a couch keeps names).
func is_you(id: int) -> bool:
	return is_local(id) and not is_split()

## A name for the feed, the podium and the results: "You" for the one
## player at this screen.
func who(id: int) -> String:
	return "You" if is_you(id) else name_of(id)

func playing() -> bool:
	return phase == SlapServer.Phase.PLAY or SlapServer.sudden(phase)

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
		if lv.human != null and lv.human_flip == flip:
			# The human model's pipeline lag: flip to key event, minus its reaction.
			human_lag_sum += Net.now() - _flip_host_t - lv.human_d
			human_lag_n += 1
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
		if lv.human != null and lv.human_due >= 0.0 and t >= lv.human_due:
			lv.human_due = -1.0
			_press_key(lv)
		if lv.autopilot != null and lv.auto_due >= 0.0 and t >= lv.auto_due:
			lv.auto_due = -1.0
			if lv.auto_flip == flip:
				slap(lv)
	if phase == SlapServer.Phase.SUDDEN or (phase == SlapServer.Phase.PLAY and left <= 10.0):
		var n := int(ceil(left))
		if n != _beeped and n >= 1 and n <= 5:
			_beeped = n
			Audio.flat("slap_tick", -2.0)

## The human model: a card's face reached the screen. Each modelled player
## decides, like a bot of the same skill, and presses their key later.
func _on_face_shown() -> void:
	for lv in locals:
		if lv.human == null or seat_of(lv.id) < 0 or out[seat_of(lv.id)]:
			continue
		var d := lv.human.react(up, rules, SlapServer.sudden(phase))
		if d >= 0.0:
			# One more frame until the drawn frame is on the display.
			lv.human_due = Net.now() + 1.0 / 60.0 + d
			lv.human_flip = flip
			lv.human_d = d
			human_presses += 1

## A real key event for that player's slap key (it goes through _input).
func _press_key(lv: Local) -> void:
	var key := KEY_SPACE if lv.device == "" else int(COUCH_KEYS.get(lv.device, KEY_SPACE))
	if lv.device.begins_with("pad:"):
		var b := InputEventJoypadButton.new()
		b.device = lv.device.get_slice(":", 1).to_int()
		b.button_index = JOY_BUTTON_A
		b.pressed = true
		Input.parse_input_event(b)
		var up_b := b.duplicate() as InputEventJoypadButton
		up_b.pressed = false
		Input.parse_input_event(up_b)
		return
	var ev := InputEventKey.new()
	ev.keycode = key
	ev.physical_keycode = key
	ev.pressed = true
	Input.parse_input_event(ev)
	var rel := ev.duplicate() as InputEventKey
	rel.pressed = false
	Input.parse_input_event(rel)

var human_presses := 0
var human_lag_sum := 0.0
var human_lag_n := 0
var _flip_host_t := 0.0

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
	results = state.get("results", [])
	if not results.is_empty():
		hud_results_pending = true

## A welcome during RESULTS carries the podium; the HUD shows it once built.
var hud_results_pending := false
## A QUICK PLAY table: bots at SkillLadder's level, solo games move it.
var quick := false
const LADDER_ID := "slap"
## Quick play always deals in this many bots (CUSTOM GAME's count is its own:
## a couch setup with no bots must not leave quick play waiting alone).
const QUICK_BOTS := 3
## The flip number when this game was dealt (flip numbers run on across games).
var deal_flip := 0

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
	deal_flip = flip
	turn = int(st.get("turn", 0))
	challenge_owner = -1
	challenge_target = -1
	challenge_left = 0

func _on_message(from: int, msg: Array) -> void:
	var kind: int = msg[0]
	if server != null and kind in Proto.FROM_CLIENT:
		server.handle(from, msg)
		return
	match kind:
		Proto.WELCOME:
			_take_welcome(msg[3])
			if hud_results_pending:
				hud_results_pending = false
				hud.show_results()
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
			if roster.has(id):
				_gone[id] = roster[id]
			roster.erase(id)
			hud.rebuild()
		Proto.LOOK_SET:
			var id := int(msg[1])
			if roster.has(id):
				roster[id].color = int(msg[2])
		Proto.SL_CLOCK:
			clock.on_answer(float(msg[1]), float(msg[2]), Net.now())
		Proto.SL_SETUP:
			_gone.clear()
			_take_setup(msg[1])
			results.clear()
			close_line = ""
			_reset_close()
			for lv in locals:
				lv.slapped_flip = -1
			table.deal()
			hud.rebuild()
		Proto.SL_FLOW: _on_flow(int(msg[1]), float(msg[2]))
		Proto.SL_FLIP:
			_flip_host_t = float(msg[4])
			_on_flip(int(msg[1]), int(msg[2]), int(msg[3]), int(msg[5]))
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
				var why: String = ["ran out of cards", "slapped with nothing left", "were cut" if is_you(id) else "was cut", "left", "lost the final slap"][clampi(int(msg[3]), 0, 4)]
				hud.feed("%s %s · %s" % [who(id), why, _ordinal(int(msg[2]))], color_of(id))
				if is_you(id):
					_my_out_ms = Time.get_ticks_msec()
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
			close_line = _close_line(results, winner)
			# Your win gets the fanfare; a loss a warm "so close" (a couch: the fanfare for its winner).
			var lost := not is_split() and not is_local(winner) and _in_results(locals[0].id)
			Audio.flat("slap_close" if lost else "slap_win", -2.0)
			if not Settings.bot and not is_split():
				for row: Array in results:
					if int(row[0]) == locals[0].id:
						SlapConfig.record(int(row[3]) == 1, int(row[7]))
			_ladder(results)
			hud.show_results()

## How close you came, for the results (empty if you won, or on a couch).
func _close_line(rows: Array, winner: int) -> String:
	if is_split() or locals.is_empty() or is_local(winner):
		_reset_close()
		return ""
	var line := ""
	for row: Array in rows:
		if int(row[0]) != locals[0].id:
			continue
		var place := int(row[3])
		line = "You were %s of %d" % [_ordinal(place), rows.size()]
		if _final_behind >= 0:
			line = "You lost the final slap by %d ms" % _final_behind if _final_behind < 1000 else "You lost the final slap"
		elif _my_out_ms >= 0:
			var secs := int(round((Time.get_ticks_msec() - _my_out_ms) / 1000.0))
			line += "  ·  out %s before the end" % ("%d s" % secs if secs < 90 else "%d:%02d" % [secs / 60, secs % 60]) if secs >= 1 else "  ·  out at the very end"
		var piles := int(row[5])
		if piles > 0:
			line += "  ·  %d pile%s" % [piles, "" if piles == 1 else "s"]
	_reset_close()
	return line

func _in_results(id: int) -> bool:
	for row: Array in results:
		if int(row[0]) == id:
			return true
	return false

func _reset_close() -> void:
	_my_out_ms = -1
	_final_behind = -1
	_my_in.clear()

## A quick game against bots ended: move the ladder once for the local
## player, and deal the rematch at the new level. Not with anyone else at the
## table (a LAN friend joined), on a couch, or in a party.
func _ladder(rows: Array) -> void:
	if not quick or server == null or Party.active() or locals.size() != 1:
		return
	var won := false
	for row: Array in rows:
		var id := int(row[0])
		if id == locals[0].id:
			won = int(row[3]) == 1
		elif not bool(row[10]):
			return
	var level := SkillLadder.report(LADDER_ID, won)
	server.set_bot_skill(level)
	print("[slap] quick game %s: bots now %s" % ["won" if won else "lost", SkillLadder.label(LADDER_ID).to_lower()])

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
		SlapServer.Phase.FINAL:
			hud.big("FINAL SLAP", UiTheme.ACCENT_2, 2.6, "Two left: the next pile wins the game")
			Audio.flat("slap_sudden", 0.0)
			table.shake(20.0)
		SlapServer.Phase.RESULTS:
			Audio.play_music("slap_menu_loop", 1.0)
		SlapServer.Phase.LOBBY, SlapServer.Phase.DEAL:
			pass
	_beeped = -1

func _on_flip(k: int, s: int, card: int, hand_left: int) -> void:
	flip = k
	if s >= 0 and s < counts.size():
		counts[s] = hand_left
	if SlapRules.has_challenge(rules):
		var ch := SlapRules.face_chances(card)
		if ch > 0:
			challenge_owner = s
			challenge_left = ch
			challenge_target = _next_seat_with_cards((s + 1) % maxi(1, seats.size()))
			turn = challenge_target if challenge_target >= 0 and challenge_target != s else s
		elif challenge_left > 0:
			challenge_left -= 1
			if challenge_left > 0:
				var nxt := _next_seat_with_cards(challenge_target if challenge_target >= 0 else s)
				challenge_target = nxt
				turn = nxt if nxt >= 0 and nxt != challenge_owner else challenge_owner
			else:
				turn = challenge_owner
		else:
			turn = (s + 1) % maxi(1, seats.size())
	else:
		turn = (s + 1) % maxi(1, seats.size())
	if _hit_flip == k - 1 and _hit_bits != 0 and not _hit_claimed and playing():
		var rule := SlapRules.headline(_hit_bits)
		var shown := PackedStringArray()
		for c: int in SlapRules.proof(up, rule):
			shown.append(SlapRules.RANK_TEXT[SlapRules.rank(c)])
		hud.feed("Nobody slapped: %s (%s)" % [str(SlapRules.NAMES[rule]).to_lower(), " ".join(shown)], UiTheme.MUTED)
	up.append(card)
	_hit_flip = k
	_hit_bits = SlapRules.matches(up, rules)
	_hit_claimed = false
	_flips_seen += 1
	table.flip_card(s, card, k)
	for lv in locals:
		if lv.autopilot != null and seat_of(lv.id) >= 0 and not out[seat_of(lv.id)]:
			var d := lv.autopilot.react(up, rules, SlapServer.sudden(phase))
			# Like a host bot: from when the card is readable, not when it arrives.
			lv.auto_due = Net.now() + SlapServer.BOT_SEE - SlapServer.LOCAL_DELAY + d if d >= 0.0 else -1.0
			lv.auto_flip = k

func _on_slapped(s: int, k: int, result: int, ms: int) -> void:
	var id := id_at(s)
	var mine := is_local(id) and result == SlapServer.Res.IN
	if not mine and not (is_local(id) and local_by_id(id).slapped_flip == k):
		table.slap_hand(s, result)
	else:
		table.mark_hand(s, result)
	if result == SlapServer.Res.IN and k == _hit_flip:
		_hit_claimed = true
	if result == SlapServer.Res.IN and is_you(id):
		_my_in[k] = ms
	match result:
		SlapServer.Res.WRONG:
			_wrong_seen += 1
			table.seat_text(s, "WRONG!", UiTheme.ACCENT)
			Audio.flat("slap_wrong", -3.0 if is_local(id) else -9.0)
			var seen := _up_at(k)
			var why := SlapRules.why_not(seen, rules)
			var cost := "%d card%s" % [_penalty(), "" if _penalty() == 1 else "s"]
			if is_local(id):
				hud.big("NO SLAP", UiTheme.ACCENT, 1.7, "%s  ·  %s under the pile" % [why[0].to_upper() + why.substr(1), cost],
					UiTheme.TEXT, seen.slice(maxi(0, seen.size() - 3)))
				hud._big["wrong"] = true
			else:
				hud.feed("%s slapped wrong: %s" % [name_of(id), why], color_of(id))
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
	if rule == SlapRules.CHALLENGE:
		var taker := "You take" if is_you(id) else "%s takes" % name_of(id)
		var sub := "%s %d  ·  face-card challenge" % [taker, pile]
		if phase == SlapServer.Phase.FINAL:
			sub += "  ·  WINS THE GAME!"
		hud.big("CHALLENGE!", SlapRules.COLORS.get(rule, UiTheme.ACCENT_2), 1.5, sub, col)
		Audio.flat("slap_call", -2.0)
	elif rule != 0:
		var taker := "You take" if is_you(id) else "%s takes" % name_of(id)
		var sub := "%s %d  ·  in %.2f s" % [taker, pile, ms / 1000.0]
		var behind := -1
		if not is_local(id) and _my_in.has(int(msg[2])):
			behind = maxi(0, int(_my_in[int(msg[2])]) - ms)
		if behind >= 0:
			# Your slap was in, a hair late: the near miss is the news.
			sub += "  ·  you: %d ms behind" % behind if behind < 1000 else "  ·  you were in, too late"
			Audio.flat("slap_near", -6.0)
			if phase == SlapServer.Phase.FINAL:
				_final_behind = behind
		elif margin >= 0 and margin < 100:
			sub += "  ·  by %d ms!" % margin
		if phase == SlapServer.Phase.FINAL:
			sub += "  ·  WINS THE GAME!"
		hud.big(SlapRules.NAMES.get(rule, "SLAP") + "!", SlapRules.COLORS.get(rule, col), 1.6, sub, col,
			SlapRules.proof(_up_at(int(msg[2])), rule))
		Audio.flat("slap_call", -2.0)
	else:
		hud.big("KEPT", UiTheme.MUTED, 1.2, "Nobody could flip: %s the pile" % ("you keep" if is_you(id) else "%s keeps" % name_of(id)), col)
	table.take(s, pile, rule)
	_my_in.clear()
	up.clear()
	down = 0
	turn = s
	challenge_owner = -1
	challenge_target = -1
	challenge_left = 0
	Audio.flat("slap_take", -3.0, 0.0, 1.0 if pile < 12 else 0.92)

func _next_seat_with_cards(from: int) -> int:
	var n := seats.size()
	for i in range(n):
		var s := (from + i) % n
		if s < out.size() and not bool(out[s]) and s < counts.size() and int(counts[s]) > 0:
			return s
	return -1

## The face-up cards as they were when flip `k` landed.
func _up_at(k: int) -> Array:
	var extra := clampi(flip - k, 0, up.size())
	return up.slice(0, up.size() - extra)

func _penalty() -> int:
	return SlapServer.PENALTY_SUDDEN if SlapServer.sudden(phase) else SlapServer.PENALTY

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
	# In a party the results screen's Esc / Start is the way back to the party.
	if event.is_action_pressed("pause") and Party.active() and phase == SlapServer.Phase.RESULTS and hud._results_t >= 0.0:
		get_viewport().set_input_as_handled()
		leave_game()
		return
	if event.is_action_pressed("pause"):
		hud.toggle_pause()
		get_viewport().set_input_as_handled()

func _quit_summary() -> void:
	Settings.quit_after = 0.0
	print("[slap-summary] id %d phase %d flips_seen %d takes_seen %d slaps_sent %d wrong_seen %d games_seen %d seats %d roster %d clock_offset %.4f rtt %.3f samples %d dropped %d human_presses %d human_lag_ms %d (%d) fps %d" % [
		Net.local_id, phase, _flips_seen, _takes_seen, _slaps_sent, _wrong_seen, _games_seen, seats.size(), roster.size(),
		clock.offset, clock.rtt, clock.samples, Net.dropped_messages, human_presses,
		int(round(human_lag_sum / maxi(1, human_lag_n) * 1000.0)), human_lag_n, Engine.get_frames_per_second()])
	if server != null:
		print("[slap-host-summary] " + server.summary())
	Audio.quit_game()
