extends Control
## The Crownline table, the same scene on every peer (scenes/president.tscn).
## The host runs PresServer here; every peer (the host's own player too,
## through Net's loopback) only sends its moves and draws what it is told:
## its own hand (PR_HAND), the public table (PR_TABLE) and the events that
## animate it (PR_EVENT).
##
## Card selection, built for speed: the hand is grouped by rank; the cursor
## jumps between groups (←/→, D-pad, or a click) and sits on the cheapest
## legal play when your turn starts, so A / Enter plays it at once. ↑/↓
## (or the wheel) sets how many of a rank to lead. X / P / Backspace passes.

const MENU := "res://scenes/president_menu.tscn"
const MUSIC := "pres_loop"
const TAUNTS := ["Hurry up!", "Nice one.", "Ouch!", "Bow to me.", "Uh oh…", "Heh heh."]

var server: PresServer
var view: PresView
## id -> {name, color, bot, score, role, pres, seat}
var roster := {}
var seat_ids := PackedInt64Array()
var my_seat := -1
var phase := PresServer.Phase.WARMUP
var phase_left := 0.0
var round_no := 0
var rounds := 5
var match_no := 1
var turn_total := 15.0
var table := {}
var hand: Array = []
## Cards sent with PR_PLAY, hidden from the hand until the host answers.
var pending: Array = []
var results: Array = []
var turn_left := 0.0
var hold_left := 0.0
var paused := false
var _gp: GamePause
## Selection: a rank group of the hand and how many of it.
var cursor := 0
var sel_count := 1
## The player moved the selection since their last turn: keep it then.
var picked := false
## Card swap: cards picked to hand back, the cursor over the hand, sent.
var gift_pick: Array = []
var gift_cursor := 0
var gift_sent := false
var _last_turn_key := ""
var _elapsed := 0.0
var _pause_panel: PanelContainer
var _pause_first: Button
var _auto: PresBot
var _auto_in := 0.0
var _taunt_i := 0
var stats := {"events": 0, "hands": 0, "tables": 0, "plays": 0, "passes": 0, "gifts": 0}

func _ready() -> void:
	Settings.last_game = "president"
	PresConfig.ensure()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UiTheme.get_theme()
	if not Net.active():
		Net.host_lan(Settings.port)
	if Net.is_host():
		server = PresServer.new(self)
		Lan.game_tag = "president"
		Lan.game_map = "%d seats" % server.seats
	view = PresView.new()
	view.game = self
	add_child(view)
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_pause()
	Audio.play_music(MUSIC)
	Net.message.connect(_on_message)
	Net.session_ended.connect(_on_session_ended)
	Net.peer_gone.connect(_on_peer_gone)
	if server != null:
		server.add_local(Net.local_id, Settings.player_name)
	Net.set_dispatch(true)
	if Settings.bot:
		_auto = PresBot.new(2)
	print("[pres] %s" % ("hosting" if Net.is_host() else "joined"))

func _exit_tree() -> void:
	Lan.game_tag = ""
	Lan.game_map = ""
	Net.set_dispatch(false)

# --- Roster helpers ----------------------------------------------------------------------

func seat_count() -> int:
	return seat_ids.size()

func info_at(seat: int) -> Dictionary:
	if seat < 0 or seat >= seat_ids.size():
		return {}
	return roster.get(seat_ids[seat], {})

func seat_name(seat: int) -> String:
	return str(info_at(seat).get("name", "?"))

func seat_color(seat: int) -> Color:
	var info := info_at(seat)
	if info.is_empty():
		return UiTheme.MUTED
	return Player.COLORS[clampi(int(info.color), 0, Player.COLORS.size() - 1)]

func seat_role(seat: int) -> int:
	return int(info_at(seat).get("role", -1))

func is_my_turn() -> bool:
	return phase == PresServer.Phase.PLAY and my_seat >= 0 and int(table.get("turn", -1)) == my_seat and hold_left <= 0.0 and pending.is_empty()

func lead_count() -> int:
	return int(table.get("lead_count", 0))

func lead_rank() -> int:
	return int(table.get("lead_rank", -1))

func is_reversed() -> bool:
	return bool(table.get("reversed", false))

func sizes() -> PackedInt32Array:
	return table.get("sizes", PackedInt32Array())

## The hand as drawn: what the host says, minus cards on their way to the pile.
func shown_hand() -> Array:
	if pending.is_empty():
		return hand
	return hand.filter(func(c: int) -> bool: return not pending.has(c))

## [[rank, [cards...]], ...] lowest rank first.
func groups() -> Array:
	var out: Array = []
	for c: int in shown_hand():
		var r := PresCards.rank(c)
		if out.is_empty() or int(out[out.size() - 1][0]) != r:
			out.append([r, []])
		(out[out.size() - 1][1] as Array).append(c)
	return out

## Whether `count` cards of `rank` would be a legal play now (ignoring whose turn).
func legal(rank: int, count: int) -> bool:
	if count < 1:
		return false
	var lc := lead_count()
	if lc == 0:
		return true
	var rev := is_reversed()
	return count == lc and PresRound.strength(rank, rev) > PresRound.strength(lead_rank(), rev)

func group_legal(g: Array) -> bool:
	var lc := lead_count()
	var n := (g[1] as Array).size()
	return legal(int(g[0]), lc if lc > 0 else 1) and n >= maxi(lc, 1)

func any_legal() -> bool:
	for g: Array in groups():
		if group_legal(g):
			return true
	return false

## The selected cards (empty when the selection does not exist any more).
func selection() -> Array:
	var gs := groups()
	if cursor < 0 or cursor >= gs.size():
		return []
	var cards: Array = gs[cursor][1]
	var k := clampi(sel_count, 1, cards.size())
	return cards.slice(0, k)

func selection_legal() -> bool:
	var sel := selection()
	return not sel.is_empty() and legal(PresCards.rank(sel[0]), sel.size()) and sel.size() == (lead_count() if lead_count() > 0 else sel.size())

## The cheapest sensible play: a whole set of the lowest legal rank, sets
## kept whole when an exact match exists (twos last).
func suggest() -> void:
	var gs := groups()
	if gs.is_empty():
		return
	var lc := lead_count()
	var rev := is_reversed()
	var best := -1
	var best_score := 1e9
	for i in range(gs.size()):
		var g: Array = gs[i]
		if not group_legal(g):
			continue
		var n := (g[1] as Array).size()
		var sr := PresRound.strength(int(g[0]), rev)
		var score := float(sr) + (3.0 * (n - lc) if lc > 0 else 0.0)
		if sr == PresCards.TWO and gs.size() > 1:
			score += 6.0
		if score < best_score:
			best_score = score
			best = i
	if best >= 0:
		cursor = best
		sel_count = lc if lc > 0 else (gs[best][1] as Array).size()

# --- Actions -----------------------------------------------------------------------------

func play_selection() -> void:
	if not is_my_turn():
		Audio.flat("denied", -14.0)
		return
	var sel := selection()
	if sel.is_empty() or not selection_legal():
		Audio.flat("denied", -10.0)
		view.shake_selection()
		return
	pending = sel.duplicate()
	picked = false
	view.launch_mine(sel)
	Net.send_to_host([Proto.PR_PLAY, int(table.get("move", 0)), PresCards.mask_of(sel)])
	stats.plays += 1

func pass_turn() -> void:
	if not is_my_turn():
		return
	if lead_count() == 0:
		view.flash_hint("You lead: play something")
		Audio.flat("denied", -10.0)
		return
	pending = [-1]
	picked = false
	Net.send_to_host([Proto.PR_PLAY, int(table.get("move", 0)), 0])
	stats.passes += 1

func move_cursor(step: int, legal_only := false) -> void:
	picked = true
	var gs := groups()
	if gs.is_empty():
		return
	var i := cursor
	for k in range(gs.size()):
		i = posmod(i + step, gs.size())
		if not legal_only or group_legal(gs[i]):
			break
	cursor = i
	var n := (gs[cursor][1] as Array).size()
	sel_count = lead_count() if lead_count() > 0 else n
	Audio.flat("pres_tick", -12.0, 0.0, 1.0 + 0.04 * PresCards.rank(int(gs[cursor][1][0])))

func change_count(step: int) -> void:
	picked = true
	var gs := groups()
	if cursor < 0 or cursor >= gs.size() or lead_count() > 0:
		return
	var n := (gs[cursor][1] as Array).size()
	var k := clampi(sel_count + step, 1, n)
	if k != sel_count:
		sel_count = k
		Audio.flat("pres_tick", -10.0, 0.0, 0.9 + 0.12 * k)

## Mouse: a click on a card of group `gi`, card `ci` within it.
func click_card(gi: int, ci: int, double := false) -> void:
	if giving():
		var shown := shown_hand()
		var flat_i := 0
		var gs := groups()
		for i in range(gi):
			flat_i += (gs[i][1] as Array).size()
		flat_i += ci
		if flat_i < shown.size():
			gift_cursor = flat_i
			toggle_gift(shown[flat_i])
		return
	var gs := groups()
	if gi < 0 or gi >= gs.size():
		return
	var was := gi == cursor
	picked = true
	cursor = gi
	var n := (gs[gi][1] as Array).size()
	if lead_count() > 0:
		sel_count = lead_count()
	elif not was:
		sel_count = n
	if (was or double) and is_my_turn() and selection_legal():
		play_selection()
	else:
		Audio.flat("pres_tick", -10.0)

# --- Card swap --------------------------------------------------------------------------------

## The swap this player owes a gift in, or [].
func my_swap() -> Array:
	for s: Array in table.get("swaps", []):
		if int(s[1]) == my_seat:
			return s
	return []

func giving() -> bool:
	if phase != PresServer.Phase.SWAP or int(table.get("swap_step", 0)) != 1 or gift_sent:
		return false
	var s := my_swap()
	return not s.is_empty() and (s[4] as PackedInt32Array).is_empty()

func gift_need() -> int:
	var s := my_swap()
	return int(s[2]) if not s.is_empty() else 0

func toggle_gift(c: int) -> void:
	if gift_pick.has(c):
		gift_pick.erase(c)
	else:
		gift_pick.append(c)
		while gift_pick.size() > gift_need():
			gift_pick.pop_front()
	Audio.flat("pres_tick", -9.0)

func send_gift() -> void:
	if not giving():
		return
	if gift_pick.size() != gift_need():
		view.flash_hint("Pick %d card%s to give" % [gift_need(), "" if gift_need() == 1 else "s"])
		Audio.flat("denied", -10.0)
		return
	gift_sent = true
	Net.send_to_host([Proto.PR_GIVE, round_no, PresCards.mask_of(gift_pick)])
	stats.gifts += 1
	Audio.flat("pres_swoosh", -6.0)

func _suggest_gift() -> void:
	gift_pick = PresBot.new(1).give_back(hand, gift_need())
	gift_cursor = -1  # no card under the cursor until you move: ENTER then gives

func send_ready() -> void:
	Net.send_to_host([Proto.PR_READY])

func taunt(kind: int) -> void:
	Net.send_to_host([Proto.PR_TAUNT, kind])

# --- Input ------------------------------------------------------------------------------------

var _stick := Vector2.ZERO
var _stick_dir := Vector2i.ZERO

## The direction a stick was just pushed (once per push), else ZERO.
func _stick_step(m: InputEventJoypadMotion) -> Vector2i:
	if m.axis == JOY_AXIS_LEFT_X:
		_stick.x = m.axis_value
	elif m.axis == JOY_AXIS_LEFT_Y:
		_stick.y = m.axis_value
	else:
		return Vector2i.ZERO
	var dir := Vector2i.ZERO
	if _stick.length() > 0.6:
		dir = Vector2i(int(signf(_stick.x)), 0) if absf(_stick.x) >= absf(_stick.y) else Vector2i(0, int(signf(_stick.y)))
	elif _stick.length() > 0.3:
		return Vector2i.ZERO  # in between: keep the last state
	if dir == _stick_dir:
		return Vector2i.ZERO
	_stick_dir = dir
	return dir

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		toggle_pause()
		get_viewport().set_input_as_handled()
		return
	if paused:
		var pb := event as InputEventJoypadButton
		if pb != null and pb.pressed and pb.button_index == JOY_BUTTON_B:
			toggle_pause()
			get_viewport().set_input_as_handled()
		return
	var handled := true
	var left := event.is_action_pressed("ui_left", true) or event.is_action_pressed("move_left", true)
	var right := event.is_action_pressed("ui_right", true) or event.is_action_pressed("move_right", true)
	var up := event.is_action_pressed("ui_up", true) or event.is_action_pressed("move_up", true)
	var down := event.is_action_pressed("ui_down", true) or event.is_action_pressed("move_down", true)
	if event is InputEventJoypadMotion:
		# A stick flick sends many samples: step once per push, not per sample.
		var dir := _stick_step(event as InputEventJoypadMotion)
		left = dir == Vector2i.LEFT
		right = dir == Vector2i.RIGHT
		up = dir == Vector2i.UP
		down = dir == Vector2i.DOWN
		if dir == Vector2i.ZERO:
			return
	var accept := event.is_action_pressed("ui_accept")
	var key := event as InputEventKey
	var kc := key.physical_keycode if key != null and key.pressed and not key.echo else KEY_NONE
	var pad := event as InputEventJoypadButton
	var btn := pad.button_index if pad != null and pad.pressed else JOY_BUTTON_INVALID
	var pass_btn := kc in [KEY_P, KEY_X, KEY_BACKSPACE] or btn == JOY_BUTTON_X
	var next_legal := kc in [KEY_TAB, KEY_E] or btn == JOY_BUTTON_RIGHT_SHOULDER
	var prev_legal := kc == KEY_Q or btn == JOY_BUTTON_LEFT_SHOULDER
	var y_btn := btn == JOY_BUTTON_Y or kc == KEY_G
	if kc >= KEY_1 and kc <= KEY_6:
		taunt(kc - KEY_1)
	elif giving():
		var shown := shown_hand()
		if left and not shown.is_empty():
			gift_cursor = shown.size() - 1 if gift_cursor < 0 else posmod(gift_cursor - 1, shown.size())
			Audio.flat("pres_tick", -12.0)
		elif right and not shown.is_empty():
			gift_cursor = 0 if gift_cursor < 0 else posmod(gift_cursor + 1, shown.size())
			Audio.flat("pres_tick", -12.0)
		elif accept and gift_cursor < 0 and gift_pick.size() == gift_need():
			send_gift()  # the picks stand: ENTER / A gives them
		elif accept and not shown.is_empty():
			gift_cursor = clampi(gift_cursor, 0, shown.size() - 1)
			toggle_gift(shown[gift_cursor])
		elif y_btn or kc == KEY_Y:
			send_gift()
		else:
			handled = false
	elif phase == PresServer.Phase.PLAY or phase == PresServer.Phase.SWAP or phase == PresServer.Phase.DEAL:
		if left:
			move_cursor(-1)
		elif right:
			move_cursor(1)
		elif next_legal:
			move_cursor(1, true)
		elif prev_legal:
			move_cursor(-1, true)
		elif up:
			change_count(1)
		elif down:
			change_count(-1)
		elif accept:
			play_selection()
		elif pass_btn:
			pass_turn()
		elif y_btn:
			_taunt_i = (_taunt_i + 1) % TAUNTS.size()
			taunt(_taunt_i)
		else:
			handled = false
	elif accept:
		send_ready()
	else:
		handled = false
	if handled:
		get_viewport().set_input_as_handled()

# --- Messages ---------------------------------------------------------------------------------

func _on_message(from: int, msg: Array) -> void:
	var kind: int = msg[0]
	if server != null and kind in Proto.FROM_CLIENT:
		server.handle(from, msg)
		return
	match kind:
		Proto.WELCOME: _on_welcome(msg[3])
		Proto.PR_SETUP: _on_setup(msg[1])
		Proto.PR_FLOW: _on_flow(int(msg[1]), float(msg[2]))
		Proto.PR_TABLE: _on_table(msg[1])
		Proto.PR_HAND: _on_hand(int(msg[1]), int(msg[2]))
		Proto.PR_EVENT: _on_event(int(msg[1]), int(msg[2]), Array(msg[3]), int(msg[4]))
		Proto.PR_RESULTS:
			results = msg[1]
			view.show_results(results)
		Proto.PR_TAUNTED:
			var seat := int(msg[1])
			view.taunt(seat, TAUNTS[clampi(int(msg[2]), 0, TAUNTS.size() - 1)])
		Proto.LEFT:
			var info: Dictionary = roster.get(int(msg[1]), {})
			if not info.is_empty() and not bool(info.bot):
				view.feed("%s left the table" % str(info.name), UiTheme.MUTED)

func _on_welcome(state: Dictionary) -> void:
	_on_setup(state.get("setup", {}))
	phase = int(state.get("phase", 0)) as PresServer.Phase
	phase_left = float(state.get("left", 0.0))
	_on_table(state.get("table", {}))
	view.sync_pile()
	Net.send_to_host([Proto.PR_LOOK, Settings.color_pref])

func _on_setup(s: Dictionary) -> void:
	var had := roster.keys()
	roster.clear()
	for row: Array in s.get("roster", []):
		var id := int(row[0])
		roster[id] = {"name": str(row[1]), "color": int(row[2]), "bot": bool(row[3]), "score": int(row[4]),
			"role": int(row[5]), "pres": int(row[6]), "seat": int(row[7])}
		if not had.is_empty() and not had.has(id) and not bool(row[3]) and id != Net.local_id:
			view.feed("%s sat down" % str(row[1]), Player.COLORS[clampi(int(row[2]), 0, 7)])
	seat_ids = s.get("seats", PackedInt64Array())
	round_no = int(s.get("round", round_no))
	rounds = int(s.get("rounds", rounds))
	match_no = int(s.get("match", match_no))
	turn_total = float(s.get("turn_total", turn_total))
	my_seat = int((roster.get(Net.local_id, {}) as Dictionary).get("seat", -1))

func _on_flow(p: int, left: float) -> void:
	var old := phase
	phase = p as PresServer.Phase
	phase_left = left
	if phase == old:
		return
	match phase:
		PresServer.Phase.DEAL:
			gift_sent = false
			gift_pick.clear()
			results = []
		PresServer.Phase.ROUND_END:
			view.round_over()
		PresServer.Phase.WARMUP, PresServer.Phase.RESULTS:
			pass
	view.phase_changed(old, phase)

func _on_table(t: Dictionary) -> void:
	stats.tables += 1
	var old_turn := int(table.get("turn", -1))
	var old_step := int(table.get("swap_step", 0))
	table = t
	turn_left = float(t.get("turn_left", 0.0))
	hold_left = float(t.get("hold", 0.0))
	if pending.has(-1):
		pending.clear()
	var turn := int(t.get("turn", -1))
	var key := "%d:%d" % [int(t.get("move", 0)), turn]
	if turn == my_seat and my_seat >= 0 and key != _last_turn_key and phase == PresServer.Phase.PLAY:
		_last_turn_key = key
		if old_turn != my_seat:
			Audio.flat("pres_your_turn", -6.0)
		if not picked or not selection_legal():
			suggest()
		picked = false
	elif phase == PresServer.Phase.PLAY and not picked and my_seat >= 0 and turn != my_seat:
		suggest()  # preview what we would play against the new top
	if phase == PresServer.Phase.SWAP and int(t.get("swap_step", 0)) == 1 and old_step != 1 and giving():
		_suggest_gift()
		Audio.flat("pres_your_turn", -6.0)

func _on_hand(mask: int, why: int) -> void:
	stats.hands += 1
	var old := hand
	hand = PresCards.from_mask(mask)
	pending.clear()
	view.hand_changed(old, hand, why)
	var gs := groups()
	cursor = clampi(cursor, 0, maxi(0, gs.size() - 1))
	if why == PresServer.HAND_DEAL:
		cursor = 0
		sel_count = 1

func _on_event(kind: int, seat: int, cards: Array, arg: int) -> void:
	stats.events += 1
	view.event(kind, seat, cards, arg)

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

# --- Per frame ------------------------------------------------------------------------------

func _process(delta: float) -> void:
	_elapsed += delta
	if Settings.quit_after > 0.0 and _elapsed >= Settings.quit_after:
		_quit_summary()
		return
	if server != null:
		server.tick(delta)
	phase_left = maxf(0.0, phase_left - delta)
	if hold_left > 0.0:
		hold_left -= delta
	elif phase == PresServer.Phase.PLAY and int(table.get("turn", -1)) >= 0:
		turn_left = maxf(0.0, turn_left - delta)
	if _auto != null:
		_autoplay(delta)

## --bot runs: a hard bot plays this seat through the same messages a person sends.
func _autoplay(delta: float) -> void:
	if paused:
		return
	if giving():
		_auto_in -= delta
		if _auto_in <= -3.0:
			_auto_in = 0.0
			gift_pick = _auto.give_back(hand, gift_need())
			send_gift()
		return
	if not is_my_turn():
		_auto_in = 0.9 / PresConfig.speed
		return
	_auto_in -= delta
	if _auto_in > 0.0:
		return
	_auto_in = 0.9 / PresConfig.speed
	var view_d := {"seat": my_seat, "hand": hand.duplicate(), "lead_count": lead_count(), "lead_rank": lead_rank(),
		"gone": table.get("gone", PackedInt32Array()), "sizes": sizes(), "out": _out_flags(), "last": int(table.get("last", -1)),
		"reversed": is_reversed(), "twos_clear": bool(table.get("twos_clear", false)), "revolution": bool(table.get("revolution", false))}
	var pick := _auto.choose(view_d)
	if pick.is_empty():
		if lead_count() > 0:
			pass_turn()
		return
	var gs := groups()
	for i in range(gs.size()):
		if int(gs[i][0]) == PresCards.rank(pick[0]):
			cursor = i
			sel_count = pick.size()
	play_selection()

func _out_flags() -> PackedInt32Array:
	var f := PackedInt32Array()
	var fin: PackedInt32Array = table.get("finished", PackedInt32Array())
	for i in range(seat_count()):
		f.append(1 if fin.has(i) else 0)
	return f

# --- Pause menu ------------------------------------------------------------------------------

func _build_pause() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	_pause_panel = PanelContainer.new()
	_pause_panel.add_theme_stylebox_override("panel", UiTheme.box(Color(0.05, 0.05, 0.08, 0.95), PresArt.GOLD, 14, 2, 26))
	_pause_panel.visible = false
	layer.add_child(_pause_panel)
	_pause_panel.set_anchors_preset(Control.PRESET_CENTER)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_pause_panel.add_child(v)
	v.add_child(UiTheme.display("PAUSED", 34, PresArt.GOLD))
	var note := UiTheme.label("The table keeps playing: your clock still runs.", 14, UiTheme.MUTED)
	v.add_child(note)
	_pause_first = _pause_button(v, "RESUME", toggle_pause)
	if server != null:
		_pause_button(v, "START NOW", func() -> void:
			toggle_pause()
			send_ready())
	_pause_button(v, Party.leave_label("LEAVE TABLE"), leave_game)
	_pause_panel.reset_size()
	_gp = GamePause.attach(self, _pause_panel, toggle_pause, {
		"note": note,
		"online_note": "The table keeps playing: your clock still runs.",
		"countdown": false,
		"party_parent": v,
		"party_width": 260,
	})

func _pause_button(parent: Control, text: String, cb: Callable) -> Button:
	var b := UiTheme.button(text, cb, 260)
	parent.add_child(b)
	return b

func toggle_pause() -> void:
	paused = not paused
	_pause_panel.visible = paused
	if paused:
		if _gp != null:
			_gp.sync(true)
		_pause_panel.reset_size()
		_pause_panel.position = (get_viewport_rect().size - _pause_panel.size) * 0.5
		_pause_first.grab_focus()
	elif _gp != null:
		_gp.sync(false)
	Audio.flat("ui_click", -6.0)

func _quit_summary() -> void:
	Settings.quit_after = 0.0
	print("[pres-summary] id %d seat %d phase %d round %d hand %d events %d hands %d tables %d plays %d passes %d gifts %d roster %d dropped %d fps %d" % [
		Net.local_id, my_seat, phase, round_no, hand.size(), stats.events, stats.hands, stats.tables, stats.plays,
		stats.passes, stats.gifts, roster.size(), Net.dropped_messages, Engine.get_frames_per_second()])
	if server != null:
		print("[pres-host-summary] " + server.summary())
	Audio.quit_game()
