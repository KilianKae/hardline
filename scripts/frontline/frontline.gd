extends Control
## The Frontline table scene (scenes/frontline.tscn), identical on every peer.
## A card with nothing to choose plays on one click; one with several targets or rows
## opens aim mode (or is dragged straight onto its target). Forecasts run the real rules
## (`FrontSim.from_public`) on what this player can see. Turns are acted out card by
## card: messages wait in `_inbox` until the board on screen has caught up.

const MENU := "res://scenes/frontline_menu.tscn"
const MUSIC := "front_loop"

var server: FrontServer
var view: FrontView
var roster := {}
var seat_ids: Array[int] = []
var my_seat := -1
var phase := FrontServer.Phase.WARMUP
var phase_left := 0.0
var turn_left := 14.0
var turn_total := 14.0
var simultaneous := false
var state := {}
var hand: Array = []
var deck_left := 0
var discard: Array = []
var results: Array = []

var cursor := 0
var target_seat := 0
var aiming := false
var has_played_once := false
var _last_step := -1
var _last_round := 0
var _play_sent_step := -1
var _elapsed := 0.0
var paused := false
var _gp: GamePause
var _pause_panel: PanelContainer
var _pause_first: Button
## Aim mode: the choices for the picked card (`FrontSim.play_options`) and the current one.
var aim_opts: Array = []
var aim_idx := 0
var _picked_rival := false
var _forecasts := {}
var _table: FrontSim
var _inbox: Array = []
var _held_flight := {}     # my card on its way out of the hand
var _acts: Array = []      # event groups still to act out, one per card played
var _act_left := 0.0
var _act_time := 0.0
var _board_due: Array = []
var _board_in := 0.0
# What the current card has done so far, for the story line and the reveal.
var _story_parts: Array[String] = []
var _rival_play := {}
var _rival_effects: Array[String] = []
var _auto: FrontBot
var _auto_in := 0.0

func _ready() -> void:
	Settings.last_game = "frontline"
	FrontConfig.ensure()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UiTheme.get_theme()
	if not Net.active():
		Net.host_lan(Settings.port)
	if Net.is_host():
		server = FrontServer.new(self)
		Lan.game_tag = "frontline"
		Lan.game_map = "%d seats" % server.seats
	view = FrontView.new()
	view.game = self
	add_child(view)
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	PartyExitBar.attach(self, func() -> bool: return phase == FrontServer.Phase.RESULTS)
	_build_pause()
	Audio.play_music(MUSIC)
	Net.message.connect(_on_message)
	Net.session_ended.connect(_on_session_ended)
	Net.peer_gone.connect(_on_peer_gone)
	if server != null:
		server.add_local(Net.local_id, Settings.player_name)
	Net.set_dispatch(true)
	if Settings.bot:
		_auto = FrontBot.new(2)

func _exit_tree() -> void:
	Lan.game_tag = ""
	Lan.game_map = ""
	Net.set_dispatch(false)

func _process(delta: float) -> void:
	_elapsed += delta
	if Settings.quit_after > 0.0 and _elapsed >= Settings.quit_after:
		get_tree().quit()
		return
	if paused:
		return
	if server != null:
		server.step(delta)
	if phase == FrontServer.Phase.PLAY:
		if not bool(state.get("no_timer", false)):
			turn_left = maxf(0.0, turn_left - delta * FrontConfig.speed)
	elif not bool(state.get("no_timer", false)):
		phase_left = maxf(0.0, phase_left - delta * FrontConfig.speed)
	_step_playback(delta)
	if _auto != null:
		_step_auto(delta)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if aiming:
			cancel_aim()
		else:
			_toggle_pause()
		get_viewport().set_input_as_handled()
		return
	if paused:
		return
	if phase == FrontServer.Phase.WARMUP or phase == FrontServer.Phase.ROUND_END or phase == FrontServer.Phase.RESULTS:
		if event.is_action_pressed("ui_accept") or (event is InputEventKey and event.pressed and event.keycode == KEY_SPACE):
			send_ready()
			get_viewport().set_input_as_handled()
		return
	if phase != FrontServer.Phase.PLAY:
		return
	if event.is_action_pressed("ui_left"):
		_step_cursor(-1)
	elif event.is_action_pressed("ui_right"):
		_step_cursor(1)
	elif event is InputEventKey and event.pressed and (event.keycode == KEY_Q or event.keycode == KEY_E):
		cycle_rival(1 if event.keycode == KEY_E else -1)
	elif event is InputEventKey and event.pressed and event.keycode == KEY_R:
		reroll_selected()
	elif event is InputEventKey and event.pressed and (event.keycode == KEY_P or event.keycode == KEY_X):
		action_pass()
	elif event is InputEventJoypadButton and event.pressed:
		match event.button_index:
			JOY_BUTTON_X: action_pass()
			JOY_BUTTON_Y: reroll_selected()
			JOY_BUTTON_LEFT_SHOULDER: cycle_rival(-1)
			JOY_BUTTON_RIGHT_SHOULDER: cycle_rival(1)
	elif event.is_action_pressed("ui_accept") or (event is InputEventKey and event.pressed and event.keycode == KEY_SPACE):
		if aiming:
			fire_aim(aim_idx)
		else:
			click_hand_card(cursor)

## Left/right: walks the targets while aiming, the hand otherwise.
func _step_cursor(dir: int) -> void:
	if aiming:
		aim_idx = posmod(aim_idx + dir, aim_opts.size())
	elif not hand.is_empty():
		cursor = posmod(cursor + dir, hand.size())
	else:
		return
	Audio.flat("front_tick", -6.0)

# --- State helpers -----------------------------------------------------------------------

func seat_state(seat: int) -> Dictionary:
	var list: Array = state.get("seats", [])
	if seat >= 0 and seat < list.size():
		return list[seat]
	return {}

func seat_name(seat: int) -> String:
	if seat < 0 or seat >= seat_ids.size():
		return "Rival"
	return str(roster.get(seat_ids[seat], {}).get("name", "Rival"))

func can_act() -> bool:
	if phase != FrontServer.Phase.PLAY or my_seat < 0 or is_playing_back():
		return false
	var sd := seat_state(my_seat)
	if sd.is_empty() or bool(sd.get("passed", false)) or bool(sd.get("locked", false)):
		return false
	if _play_sent_step == int(state.get("step", -1)):
		return false
	if not simultaneous and int(state.get("turn_seat", -1)) != my_seat:
		return false
	return true

func has_any_playable_card() -> bool:
	return not hand.is_empty()

## My place this round at a full table (1 = leading); ties share the better place.
func round_place() -> int:
	var mine := int(seat_state(my_seat).get("power", 0))
	var place := 1
	for sd: Dictionary in (state.get("seats", []) as Array):
		if int(sd.power) > mine:
			place += 1
	return place

# --- Choosing and forecasting ------------------------------------------------------------

func _my_table() -> FrontSim:
	if _table == null and not (state.get("seats", []) as Array).is_empty():
		_table = FrontSim.from_public(state, my_seat, hand, discard)
	return _table

## The board, hand or rival changed: old forecasts no longer hold.
func _forget_table() -> void:
	_table = null
	_forecasts.clear()

## Every way to aim this card at the rival on screen, best default first.
func options(hand_idx: int) -> Array:
	var t := _my_table()
	if t == null or hand_idx < 0 or hand_idx >= hand.size():
		return []
	return t.play_options(my_seat, int(hand[hand_idx]), target_seat)

## What playing this card would do, by the real rules: {me, rival, tags: {uid: {tag, col}}}.
## `opt` is one of `options()`; empty means the default. Cards drawn stay a surprise.
func forecast(hand_idx: int, opt: Dictionary = {}) -> Dictionary:
	var opts := options(hand_idx)
	if opts.is_empty():
		return {}
	var o: Dictionary = opt if not opt.is_empty() else opts[0]
	var key := "%d:%d:%d:%d" % [hand_idx, int(o.seat), int(o.uid), int(o.row)]
	if _forecasts.has(key):
		return _forecasts[key]
	var before := _my_table()
	var after := before.clone()
	var tags := {}
	var cancelled := false
	for ev: Dictionary in after.try_play(my_seat, hand_idx, int(o.row), int(o.seat), int(o.uid)):
		var uid := int(ev.get("uid", -1))
		match int(ev.ev):
			FrontSim.Ev.DAMAGE:
				tags[uid] = {"tag": "BLOCKED", "col": FrontArt.SHIELD_COL} if bool(ev.blocked) \
					else {"tag": "-%d" % int(ev.amount), "col": FrontArt.DMG_COL}
			FrontSim.Ev.DESTROY: tags[uid] = {"tag": "DESTROY", "col": FrontArt.DMG_COL}
			FrontSim.Ev.STEAL: tags[uid] = {"tag": "STEAL", "col": FrontArt.MARK_COL}
			FrontSim.Ev.BUFF: tags[uid] = {"tag": "+%d" % int(ev.amount), "col": FrontArt.BUFF_COL}
			FrontSim.Ev.SHIELD: tags[uid] = {"tag": "SHIELD", "col": FrontArt.SHIELD_COL}
			FrontSim.Ev.MARK: tags[uid] = {"tag": "MARK", "col": FrontArt.MARK_COL}
			FrontSim.Ev.CANCEL: cancelled = true
	var out := {
		"me": after.seat_power(my_seat) - before.seat_power(my_seat),
		"rival": after.seat_power(target_seat) - before.seat_power(target_seat),
		"tags": tags, "cancelled": cancelled,
	}
	_forecasts[key] = out
	return out

## The choice shown right now: the aimed one, or the default of the hovered card.
func shown_option(hover_idx: int) -> Dictionary:
	if aiming:
		return aim_opts[aim_idx]
	var opts := options(hover_idx)
	return opts[0] if not opts.is_empty() else {}

## A card in hand was clicked. Clicking it again while aiming takes the default target.
func click_hand_card(idx: int) -> void:
	if not can_act() or idx < 0 or idx >= hand.size():
		return
	if aiming and idx == cursor:
		fire_aim(aim_idx)
		return
	cursor = idx
	var opts := options(idx)
	if opts.size() > 1:
		aiming = true
		aim_opts = opts
		aim_idx = 0
		Audio.flat("front_tick", -4.0)
	elif not opts.is_empty():
		_play(idx, opts[0])

## Starts aiming for a drag; the drop fires or cancels.
func begin_drag(idx: int) -> void:
	if not can_act() or idx < 0 or idx >= hand.size():
		return
	cursor = idx
	aim_opts = options(idx)
	aim_idx = 0
	aiming = not aim_opts.is_empty()

## Index of the choice for this unit or row, or -1.
func aim_index(seat: int, uid: int, row: int) -> int:
	if not aiming:
		return -1
	for i in range(aim_opts.size()):
		var o: Dictionary = aim_opts[i]
		if int(o.seat) == seat and int(o.uid) == uid and (uid >= 0 or int(o.row) == row):
			return i
	return -1

func fire_aim(idx: int) -> void:
	if aiming and idx >= 0 and idx < aim_opts.size():
		_play(cursor, aim_opts[idx])

func cancel_aim() -> void:
	if aiming:
		aiming = false
		Audio.flat("front_tick", -7.0)

func select_rival(seat: int) -> void:
	if seat >= 0 and seat != my_seat and seat < seat_ids.size():
		target_seat = seat
		_picked_rival = true
		_forget_table()
		if aiming:
			aim_opts = options(cursor)
			aim_idx = 0
		Audio.flat("front_tick", -6.0)

func cycle_rival(dir: int) -> void:
	var n := seat_ids.size()
	if n <= 1:
		return
	var s := target_seat
	for _i in range(n):
		s = (s + dir + n) % n
		if s != my_seat:
			select_rival(s)
			return

func can_swap() -> bool:
	return can_act() and int(state.get("round", 0)) == 1 and not hand.is_empty() \
		and int(seat_state(my_seat).get("rerolls_left", 0)) > 0 and deck_left > 0

## Round 1: trade the selected card for a new one, twice.
func reroll_selected() -> void:
	if not can_swap():
		return
	aiming = false
	Audio.flat("front_play", -5.0)
	Net.send_to_host([Proto.FR_MULLIGAN, cursor])

func send_ready() -> void:
	Audio.flat("ui_click", -4.0)
	Net.send_to_host([Proto.FR_READY])

func _play(idx: int, opt: Dictionary) -> void:
	if not can_act() or idx < 0 or idx >= hand.size():
		return
	var cid := int(hand[idx])
	var step := int(state.get("step", 0))
	aiming = false
	has_played_once = true
	_play_sent_step = step
	_held_flight = {"cid": cid, "from": view.hand_card_center(idx)}
	Audio.flat("front_play", -3.0)
	Net.send_to_host([Proto.FR_PLAY, step, idx, int(opt.row), int(opt.seat), int(opt.uid)])
	# Off my hand at once; the host sends the real hand after the turn (or if it refuses).
	# On the host that answer may already be waiting.
	if idx < hand.size() and int(hand[idx]) == cid:
		hand.remove_at(idx)
		cursor = clampi(cursor, 0, maxi(0, hand.size() - 1))
		_forget_table()

func action_pass() -> void:
	if not can_act():
		return
	aiming = false
	var step := int(state.get("step", 0))
	_play_sent_step = step
	Audio.flat("front_pass", -3.0)
	Net.send_to_host([Proto.FR_PLAY, step, -1, 0, -1, -1])

# --- Acting out turns --------------------------------------------------------------------

func is_playing_back() -> bool:
	return not _acts.is_empty() or _act_left > 0.0 or not _inbox.is_empty()

## Splits a turn into one group per card played (end-of-turn effects form the last one).
func _start_playback(events: Array) -> void:
	_acts.clear()
	var plays := 0
	var was := -1
	for ev: Dictionary in events:
		var kind := int(ev.ev)
		var opens := kind in [FrontSim.Ev.PLAY, FrontSim.Ev.PASS, FrontSim.Ev.ROUND_END]
		if _acts.is_empty() or opens:
			_acts.append([])
		# The card lands first; what it does follows as its own beat.
		elif was in [FrontSim.Ev.PLAY, FrontSim.Ev.SUMMON] and kind != FrontSim.Ev.SUMMON:
			_acts.append([])
		if kind == FrontSim.Ev.PLAY:
			plays += 1
		(_acts.back() as Array).append(ev)
		was = kind
	_act_time = minf(FrontServer.PLAYBACK_PER_PLAY, FrontServer.PLAYBACK_MAX / float(maxi(1, plays)))
	_act_left = 0.0
	_next_act()

func _next_act() -> void:
	if _acts.is_empty():
		return
	var act: Array = _acts.pop_front()
	var kind := int((act[0] as Dictionary).ev)
	match kind:
		FrontSim.Ev.PLAY: _act_left = _act_time * 0.42
		FrontSim.Ev.PASS: _act_left = 0.35
		FrontSim.Ev.ROUND_END: _act_left = 1.0
		_: _act_left = _act_time * 0.58
	_handle_events(act)
	if kind == FrontSim.Ev.PLAY:
		_show_on_board(act)
	else:
		# Numbers drop when the hit arrives, not when it is fired.
		_board_due = act
		_board_in = minf(FrontView.HIT_TIME, _act_left * 0.8)

func _step_playback(delta: float) -> void:
	if _act_left > 0.0:
		_act_left -= delta * FrontConfig.speed
		_board_in -= delta * FrontConfig.speed
		if not _board_due.is_empty() and (_board_in <= 0.0 or _act_left <= 0.0):
			_show_on_board(_board_due)
			_board_due = []
		if _act_left > 0.0:
			return
	if not _acts.is_empty():
		_next_act()
		return
	while not _inbox.is_empty() and _act_left <= 0.0 and _acts.is_empty():
		_apply_message(_inbox.pop_front())

## Applies events to the board on screen, so each card changes it as it lands.
## The host's full state follows and settles anything approximated here.
func _show_on_board(events: Array) -> void:
	for ev: Dictionary in events:
		var kind := int(ev.ev)
		var sd := seat_state(int(ev.get("to_seat", ev.get("seat", -1))))
		if sd.is_empty():
			continue
		match kind:
			FrontSim.Ev.PASS:
				sd.passed = true
			FrontSim.Ev.PLAY:
				sd.hand_count = maxi(0, int(sd.hand_count) - 1)
			FrontSim.Ev.DRAW:
				sd.hand_count = int(sd.hand_count) + int(ev.count)
			FrontSim.Ev.HEX:
				(sd.hexes as Array)[int(ev.row)] = int(ev.hex)
			FrontSim.Ev.SUMMON:
				var p := int(ev.power)
				((sd.rows as Array)[int(ev.row)] as Array).append({
					"uid": int(ev.uid), "id": int(ev.card_id), "owner": int(ev.seat), "row": int(ev.row),
					"base": p, "power": p, "eff": p, "shield": false, "carry": false, "marked": false, "ward": false})
			FrontSim.Ev.STEAL:
				var u := _take_unit(seat_state(int(ev.from_seat)), int(ev.uid))
				if not u.is_empty():
					((sd.rows as Array)[int(u.row)] as Array).append(u)
				_retotal(seat_state(int(ev.from_seat)))
			FrontSim.Ev.DESTROY:
				_take_unit(sd, int(ev.uid))
			FrontSim.Ev.DAMAGE, FrontSim.Ev.BUFF, FrontSim.Ev.SHIELD, FrontSim.Ev.MARK:
				for row: Array in (sd.rows as Array):
					for u: Dictionary in row:
						if int(u.uid) != int(ev.uid):
							continue
						if kind == FrontSim.Ev.BUFF:
							u.power = int(u.power) + int(ev.amount)
						elif kind == FrontSim.Ev.DAMAGE:
							u.power = int(u.power) - int(ev.amount)
							if bool(ev.blocked):
								u.shield = false
						elif kind == FrontSim.Ev.SHIELD:
							u.shield = true
						else:
							u.marked = true
		_retotal(sd)

func _take_unit(sd: Dictionary, uid: int) -> Dictionary:
	for row: Array in (sd.get("rows", []) as Array):
		for u: Dictionary in row:
			if int(u.uid) == uid:
				row.erase(u)
				return u
	return {}

func _retotal(sd: Dictionary) -> void:
	if sd.is_empty():
		return
	var total := 0
	for r in range(2):
		var sum := 0
		var hex := int((sd.hexes as Array)[r])
		for u: Dictionary in ((sd.rows as Array)[r] as Array):
			var p := int(u.power)
			if hex == FrontCards.Hex.EMP:
				p = maxi(1, p - 2)
			elif hex == FrontCards.Hex.FORTIFY and bool(u.shield):
				p += 1
			u.eff = maxi(0, p)
			sum += int(u.eff)
		(sd.row_powers as Array)[r] = sum
		total += sum
	sd.power = total

# --- Network messages --------------------------------------------------------------------

func _on_message(from: int, msg: Array) -> void:
	var kind: int = msg[0]
	if server != null and kind in Proto.FROM_CLIENT:
		server.handle(from, msg)
		return
	# Keep order: while a turn is being acted out, everything after it waits.
	if is_playing_back():
		_inbox.append(msg)
	else:
		_apply_message(msg)

func _apply_message(msg: Array) -> void:
	match int(msg[0]):
		Proto.WELCOME:
			var st: Dictionary = msg[3]
			if st.has("setup"):
				_apply_setup(st.setup)
			Net.send_to_host([Proto.FR_DECK, FrontConfig.deck])
			Net.send_to_host([Proto.FR_LOOK, Settings.color_pref])
		Proto.FR_SETUP:
			_apply_setup(msg[1])
		Proto.FR_FLOW:
			phase = int(msg[1])
			var t := float(msg[2])
			if phase == FrontServer.Phase.PLAY:
				turn_left = t
			else:
				phase_left = t
		Proto.FR_HAND:
			hand = (msg[1] as Array).duplicate()
			deck_left = int(msg[2])
			discard = (msg[3] as Array).duplicate()
			cursor = clampi(cursor, 0, maxi(0, hand.size() - 1))
			_play_sent_step = -1 if int(msg[4]) == FrontServer.HAND_SYNC else _play_sent_step
			_forget_table()
		Proto.FR_STATE:
			# A copy: acting out turns edits it, and on the host this is the sent dictionary.
			state = (msg[1] as Dictionary).duplicate(true)
			_forget_table()
			turn_left = float(state.get("turn_left", turn_left))
			turn_total = float(state.get("turn_total", turn_total))
			var rd := int(state.get("round", 0))
			if rd > 0 and rd != _last_round:
				_last_round = rd
				_picked_rival = false
				var sub_s := "First to 2 Rounds wins!" if not simultaneous else "Highest Power scores 3 / 2 / 1 pts!"
				view.show_round_announce("ROUND %d" % rd, sub_s)
			var st_step := int(state.get("step", -1))
			if st_step != _last_step:
				_last_step = st_step
				_play_sent_step = -1
				aiming = false
			var ldr := int(state.get("leader", -1))
			if target_seat == my_seat or target_seat < 0 or target_seat >= seat_ids.size():
				target_seat = (my_seat + 1) % maxi(1, seat_ids.size())
				_picked_rival = false
			# Watch the rival to beat until the player picks one.
			if not _picked_rival and not aiming:
				target_seat = _top_rival(target_seat)
		Proto.FR_EVENT:
			_start_playback(msg[1])
		Proto.FR_RESULTS:
			results = msg[1]

func _top_rival(fallback: int) -> int:
	var best := fallback
	var best_p := int(seat_state(fallback).get("power", 0))
	for sd: Dictionary in (state.get("seats", []) as Array):
		if int(sd.seat) != my_seat and int(sd.power) > best_p:
			best = int(sd.seat)
			best_p = int(sd.power)
	return best

func _apply_setup(setup: Dictionary) -> void:
	simultaneous = bool(setup.get("simultaneous", false))
	turn_total = float(setup.get("turn_total", 14.0))
	roster.clear()
	seat_ids.clear()
	my_seat = -1
	var list: Array = setup.get("roster", [])
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.seat) < int(b.seat))
	for r: Dictionary in list:
		var id := int(r.id)
		roster[id] = r
		if int(r.seat) >= 0:
			seat_ids.append(id)
			if id == Net.local_id:
				my_seat = int(r.seat)
	if my_seat >= 0 and (target_seat == my_seat or target_seat >= seat_ids.size()):
		target_seat = (my_seat + 1) % maxi(1, seat_ids.size())

const HOSTILE := [FrontCards.Tgt.RIVAL_UNIT, FrontCards.Tgt.RIVAL_FRONT, FrontCards.Tgt.RIVAL_ROW, FrontCards.Tgt.RIVAL_SEAT]

## Where a played card flies to: the row it joins, or the one it is cast on.
func _landing(d: Dictionary, ev: Dictionary, mine: bool) -> Vector2:
	var tgt := int(d.get("target", 0))
	var crosses := tgt == FrontCards.Tgt.RIVAL_SEAT or (int(d.get("kind", 0)) != FrontCards.Kind.UNIT and tgt in HOSTILE)
	return view.row_center(mine != crosses, int(ev.row))

func _handle_events(events: Array) -> void:
	for ev: Dictionary in events:
		match int(ev.ev):
			FrontSim.Ev.PLAY:
				_story_parts.clear()
				_rival_effects.clear()
				_rival_play = {}
				var ev_seat := int(ev.seat)
				var nm := "YOU" if ev_seat == my_seat else seat_name(ev_seat)
				var cid := int(ev.card_id)
				var d := FrontCards.get_card(cid)
				var cname := str(d.get("name", "Card"))
				var fcol := FrontCards.faction_color(int(d.get("faction", 0)))
				view.add_log("%s: %s" % [nm, cname])
				if ev_seat == my_seat or ev_seat == target_seat:
					_story_parts.append("%s played %s" % [nm, cname])
				# Hits on me are shown whoever they come from.
				var at_me := int(ev.target_seat) == my_seat and int(d.get("target", 0)) in HOSTILE
				if ev_seat == my_seat:
					var from: Vector2 = _held_flight.get("from", Vector2(view.size.x * 0.5, view.size.y - 100.0))
					_held_flight = {}
					view.add_flight(cid, from, _landing(d, ev, true))
				elif ev_seat == target_seat or at_me:
					if ev_seat != target_seat:
						_story_parts.append("%s played %s" % [nm, cname])
					_rival_play = {"cid": cid, "who": nm, "col": fcol, "def": d}
					view.add_flight(cid, Vector2(view.size.x * 0.5, 40.0), _landing(d, ev, false))
			FrontSim.Ev.SUMMON:
				var ev_seat := int(ev.seat)
				if ev_seat == my_seat or ev_seat == target_seat:
					var uid := int(ev.uid)
					view.add_unit_slam(uid)
			FrontSim.Ev.PASS:
				var ev_seat := int(ev.seat)
				var nm := "YOU" if ev_seat == my_seat else seat_name(ev_seat)
				view.add_log("%s passed." % nm)
				if ev_seat == target_seat:
					_story_parts.append("%s PASSED (locked at %d Pwr)" % [nm, int(seat_state(ev_seat).get("power", 0))])
			FrontSim.Ev.DAMAGE:
				var ev_seat := int(ev.seat)
				if ev_seat == my_seat or ev_seat == target_seat:
					var is_own := ev_seat == my_seat
					var uid := int(ev.uid)
					var p := view.unit_pos_or_row(uid, is_own, 0)
					var src := view.row_center(int(ev.by_seat) == my_seat, 0)
					view.add_unit_pop(uid)
					if bool(ev.blocked):
						view.add_projectile(src, p, FrontArt.SHIELD_COL, "SHIELD!", FrontArt.SHIELD_COL, 0.24)
						_story_parts.append("Blocked by Shield!")
						if not _rival_play.is_empty():
							_rival_effects.append("Blocked by Shield!")
						Audio.flat("front_shield", -4.0)
					else:
						var amt := int(ev.amount)
						view.add_projectile(src, p, FrontArt.DMG_COL, "-%d" % amt, FrontArt.DMG_COL, 0.24)
						_story_parts.append("-%d dmg" % amt)
						if not _rival_play.is_empty():
							_rival_effects.append("-%d dmg" % amt)
						view.kick(5.0)
						Audio.flat("front_strike", -4.0)
			FrontSim.Ev.DESTROY:
				var d := FrontCards.get_card(int(ev.card_id))
				var ev_seat := int(ev.seat)
				var dname := str(d.get("name", "unit"))
				if ev_seat == my_seat or ev_seat == target_seat:
					var p := view.unit_pos_or_row(int(ev.uid), ev_seat == my_seat, 0)
					var dead := int(ev.card_id)
					view.later(FrontView.HIT_TIME, func() -> void:
						view.add_death(dead, p)
						view.kick(8.0))
					_story_parts.append("Destroyed %s!" % dname)
					if not _rival_play.is_empty():
						_rival_effects.append("KO'd %s!" % FrontArt.board_label(int(ev.card_id)))
					Audio.flat("front_destroy", -3.0)
				view.add_log("Destroyed %s!" % dname)
			FrontSim.Ev.BUFF:
				var ev_seat := int(ev.seat)
				if ev_seat == my_seat or ev_seat == target_seat:
					var is_own := ev_seat == my_seat
					var uid := int(ev.uid)
					var p := view.unit_pos_or_row(uid, is_own, 0)
					view.add_unit_pop(uid)
					view.add_ring(p, FrontArt.BUFF_COL)
					view.add_popup(p + Vector2(0, -10.0), "+%d" % int(ev.amount), FrontArt.BUFF_COL)
					if not _rival_play.is_empty() and not is_own:
						_rival_effects.append("+%d buff" % int(ev.amount))
					Audio.flat("front_buff", -5.0)
			FrontSim.Ev.SHIELD:
				var ev_seat := int(ev.seat)
				if ev_seat == my_seat or ev_seat == target_seat:
					var uid := int(ev.uid)
					var p := view.unit_pos_or_row(uid, ev_seat == my_seat, 0)
					view.add_unit_pop(uid)
					view.add_ring(p, FrontArt.SHIELD_COL)
					view.add_popup(p + Vector2(0, -10.0), "SHIELD!", FrontArt.SHIELD_COL)
				Audio.flat("front_shield", -5.0)
			FrontSim.Ev.STEAL:
				var from_seat := int(ev.from_seat)
				var to_seat := int(ev.to_seat)
				var sname := str(FrontCards.get_card(int(ev.card_id)).get("name", "unit"))
				if my_seat in [from_seat, to_seat] or target_seat in [from_seat, to_seat]:
					var p := view.unit_pos_or_row(int(ev.uid), from_seat == my_seat, 0)
					view.add_projectile(p, view.row_center(to_seat == my_seat, 0), FrontArt.MARK_COL, "STOLEN!", FrontArt.MARK_COL)
					_story_parts.append("Stole %s!" % sname)
					_rival_effects.append("Stole %s!" % sname)
					Audio.flat("front_hex", -4.0)
				view.add_log("%s stole %s" % ["YOU" if to_seat == my_seat else seat_name(to_seat), sname])
			FrontSim.Ev.MARK:
				var ev_seat := int(ev.seat)
				if ev_seat == my_seat or ev_seat == target_seat:
					var p := view.unit_pos_or_row(int(ev.uid), ev_seat == my_seat, 0)
					view.add_ring(p, FrontArt.MARK_COL)
					view.add_popup(p + Vector2(0, -10.0), "MARK +2", FrontArt.MARK_COL)
			FrontSim.Ev.HEX:
				var hx := int(ev.hex)
				if hx != FrontCards.Hex.NONE:
					var ev_seat := int(ev.seat)
					var hx_name: String = FrontCards.HEX_NAMES[hx]
					view.add_log("%s on %s" % [hx_name, "YOU" if ev_seat == my_seat else seat_name(ev_seat)])
					_story_parts.append("Cast %s!" % hx_name)
					if ev_seat == my_seat or ev_seat == target_seat:
						var src := view.row_center(int(ev.by_seat) == my_seat, 0)
						var dst := view.row_center(ev_seat == my_seat, int(ev.row))
						view.add_projectile(src, dst, FrontCards.HEX_COLORS[hx], hx_name.to_upper() + "!", FrontCards.HEX_COLORS[hx], 0.28)
					if not _rival_play.is_empty():
						_rival_effects.append("Cast %s!" % hx_name)
					Audio.flat("front_hex", -4.0)
			FrontSim.Ev.CANCEL:
				view.show_banner("RUNE WARD CANCELLED SPELL!", FrontArt.ENERGY_LIGHT, 2.2)
				_story_parts.append("Cancelled by Rune Ward!")
				if not _rival_play.is_empty():
					_rival_effects.append("Cancelled by Ward!")
				Audio.flat("front_shield", -3.0)
			FrontSim.Ev.DRAW:
				if int(ev.seat) == my_seat:
					view.add_popup(Vector2(95.0, view.size.y - 125.0), "+%d CARDS!" % int(ev.count), FrontArt.GOLD)
				elif not _rival_play.is_empty():
					_rival_effects.append("Drew %d!" % int(ev.count))
			FrontSim.Ev.ROUND_END:
				Audio.flat("front_round_win", -3.0)
			FrontSim.Ev.MATCH_END:
				Audio.flat("front_match_win", -2.0)
	if not _rival_play.is_empty():
		var rtxt := ""
		if not _rival_effects.is_empty():
			rtxt = "→ " + " · ".join(_rival_effects.slice(0, 2))
			if rtxt.length() > 24:
				rtxt = "→ " + _rival_effects[0]
		else:
			var rdef: Dictionary = _rival_play.def
			var rpwr := int(rdef.get("power", 0))
			rtxt = "→ +%d Power" % rpwr if rpwr > 0 else "→ Cast Spell"
		view.show_rival_reveal(int(_rival_play.cid), str(_rival_play.who), _rival_play.col, rtxt)
	if not _story_parts.is_empty():
		view.show_story(" → ".join(_story_parts.slice(0, 3)), FrontArt.GOLD)

func _on_peer_gone(id: int) -> void:
	if server != null:
		server.peer_gone(id)

func _on_session_ended(reason: String) -> void:
	Settings.menu_notice = reason
	get_tree().change_scene_to_file(MENU)

func _step_auto(delta: float) -> void:
	_auto_in -= delta
	if _auto_in > 0.0:
		return
	_auto_in = 0.35
	if phase == FrontServer.Phase.PLAY and can_act():
		if hand.is_empty():
			action_pass()
		elif aiming:
			fire_aim(randi() % aim_opts.size())
		else:
			click_hand_card(randi() % hand.size())
	elif phase == FrontServer.Phase.ROUND_END:
		send_ready()

# --- Pause menu --------------------------------------------------------------------------

func _build_pause() -> void:
	_pause_panel = PanelContainer.new()
	_pause_panel.visible = false
	_pause_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_pause_panel.add_theme_stylebox_override("panel", UiTheme.box(Color("#121722"), Color("#ff9f43"), 12, 2, 24))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	box.custom_minimum_size = Vector2(280, 0)
	_pause_panel.add_child(box)
	var title := UiTheme.label("PAUSED", 26, Color.WHITE)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var note := UiTheme.label("", 14, UiTheme.MUTED)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(note)
	_pause_first = Button.new()
	_pause_first.text = "RESUME"
	_pause_first.custom_minimum_size = Vector2(0, 46)
	_pause_first.pressed.connect(_toggle_pause)
	box.add_child(_pause_first)
	var leave := Button.new()
	leave.text = Party.leave_label("LEAVE TABLE")
	leave.custom_minimum_size = Vector2(0, 46)
	leave.pressed.connect(_leave)
	box.add_child(leave)
	add_child(_pause_panel)
	_gp = GamePause.attach(self, _pause_panel, _toggle_pause, {
		"note": note,
		"online_note": "The table keeps playing: your clock still runs.",
		"party_parent": box,
	})

func _toggle_pause() -> void:
	paused = not paused
	_pause_panel.visible = paused
	if _gp != null:
		_gp.sync(paused)
	if paused:
		_pause_first.grab_focus()

func _leave() -> void:
	if Party.leave_game():
		return
	Net.leave()
	Settings.menu_notice = ""
	get_tree().change_scene_to_file.call_deferred(MENU)
