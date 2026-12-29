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
var choice := FrontChoice.new()
var roster := {}
var seat_ids: Array[int] = []
var my_seat := -1
var phase := FrontServer.Phase.WARMUP
var phase_left := 0.0
var turn_left := 14.0
var turn_total := 14.0
var state := {}
var hand: Array = []
var deck_left := 0
var discard: Array = []
var results: Array = []

var cursor := 0
var target_seat := 0       # the seat I duel this round
var aiming := false
var has_played_once := false
var pass_heard := false    # my own pass already sounded when I chose it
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
var _forecasts := {}
var _table: FrontSim
var _inbox: Array = []
var _steps: Array = []     # the turn being acted out, from FrontBeats.plan
var _step_t := 0.0
var _step_end := 0.0
var _auto: FrontBot
var _auto_in := 0.0
var run: FrontRun          # this table plays a Conquest (always solo, so always the host's)

func _ready() -> void:
	Settings.last_game = "frontline"
	FrontConfig.ensure()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UiTheme.get_theme()
	if not Net.active():
		Net.host_lan(Settings.port)
	if Net.is_host():
		server = FrontServer.new(self)
		run = server.run
		Lan.game_tag = "frontline" if run == null else "conquest"
		Lan.game_map = "%d seats" % server.seats
	view = FrontView.new()
	view.game = self
	add_child(view)
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(choice)
	choice.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	choice.chosen.connect(_on_drafted)
	PartyExitBar.attach(self, func() -> bool: return phase == FrontServer.Phase.RESULTS)
	if run != null:
		FrontFaces.need(self, run.deck)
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
	if run != null and phase == FrontServer.Phase.WARMUP and not run.reward.is_empty() and not choice.visible:
		_conquest_next()  # resumed before the last reward was taken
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
	if choice.is_open():
		_choice_input(event)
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
	elif event is InputEventKey and event.pressed and event.keycode == KEY_R:
		reroll_selected()
	elif event is InputEventKey and event.pressed and (event.keycode == KEY_P or event.keycode == KEY_X):
		action_pass()
	elif event is InputEventJoypadButton and event.pressed:
		match event.button_index:
			JOY_BUTTON_X: action_pass()
			JOY_BUTTON_Y: reroll_selected()
	elif event.is_action_pressed("ui_accept") or (event is InputEventKey and event.pressed and event.keycode == KEY_SPACE):
		if aiming:
			fire_aim(aim_idx)
		else:
			click_hand_card(cursor)

func _choice_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_left"):
		choice.step(-1)
	elif event.is_action_pressed("ui_right"):
		choice.step(1)
	elif event is InputEventKey and event.pressed and event.keycode >= KEY_1 and event.keycode <= KEY_9:
		choice.confirm(event.keycode - KEY_1)
	elif event.is_action_pressed("ui_accept") or (event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_SPACE):
		choice.confirm()

func _on_drafted(idx: int) -> void:
	if run != null and not run.reward.is_empty():
		run.take(idx)
		FrontConfig.save()
		FrontFaces.need(self, run.deck)
		choice.close()
		send_ready()
		return
	view.deal_from(choice.cards[idx], choice.card_rect(idx))
	choice.wait("Waiting for the others")
	Net.send_to_host([Proto.FR_DRAFT, idx])

## Left/right: walks the targets while aiming, the hand otherwise.
func _step_cursor(dir: int) -> void:
	if aiming:
		aim_idx = posmod(aim_idx + dir, aim_opts.size())
	elif not hand.is_empty():
		cursor = posmod(cursor + dir, hand.size())
	else:
		return
	FrontSound.play("tick")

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
	if sd.is_empty() or bool(sd.get("passed", false)):
		return false
	if _play_sent_step == my_step():
		return false
	return int(sd.get("turn", -1)) == my_seat

func has_any_playable_card() -> bool:
	return not hand.is_empty()

## How many actions my duel has seen; the host refuses a play made for an older one.
func my_step() -> int:
	return int(seat_state(my_seat).get("step", -1))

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
	var arrive: Array = []
	var cancelled := false
	for ev: Dictionary in after.try_play(my_seat, hand_idx, int(o.row), int(o.seat), int(o.uid)):
		var uid := int(ev.get("uid", -1))
		match int(ev.ev):
			FrontSim.Ev.DAMAGE:
				var sum := int(ev.amount) + int((tags.get(uid, {}) as Dictionary).get("sum", 0))
				tags[uid] = {"kind": "block", "tag": "BLOCKED", "col": FrontArt.SHIELD_COL, "line": "Blocked"} if bool(ev.blocked) \
					else {"kind": "hit", "tag": "-%d" % sum, "sum": sum, "col": FrontArt.DMG_COL}
			FrontSim.Ev.DESTROY: tags[uid] = {"kind": "kill", "tag": "DESTROY", "col": FrontArt.DMG_COL, "line": "Destroyed"}
			FrontSim.Ev.STEAL: tags[uid] = {"kind": "steal", "tag": "", "col": Color("#a05ae0"), "line": "Joins you"}
			FrontSim.Ev.BUFF: tags[uid] = {"kind": "buff", "tag": "+%d" % int(ev.amount), "col": FrontArt.BUFF_COL}
			FrontSim.Ev.SHIELD: tags[uid] = {"kind": "shield", "tag": "", "col": FrontArt.SHIELD_COL, "line": "Shield"}
			FrontSim.Ev.MARK: tags[uid] = {"kind": "mark", "tag": "", "col": FrontArt.MARK_COL, "line": "Marked"}
			FrontSim.Ev.MERGE: tags[uid] = {"kind": "steal", "tag": "", "col": FrontArt.BUFF_COL, "line": "Merges"}
			FrontSim.Ev.MOVE:
				if not tags.has(uid):
					tags[uid] = {"kind": "mark", "tag": "", "col": FrontArt.ENERGY}
				tags[uid].line = "To %s" % ["Front", "Back"][int(ev.row)]
			FrontSim.Ev.KEEP: tags[uid].line = "Keeps %d" % int(ev.keep)
			FrontSim.Ev.MORPH: arrive[-1].id = int(ev.unit.id)
			FrontSim.Ev.SUMMON: arrive.append({"id": int(ev.card_id), "seat": int(ev.seat), "row": int(ev.row)})
			FrontSim.Ev.CANCEL: cancelled = true
	# Weather changes units without an event of its own: show every unit's new Power.
	for seat: int in [my_seat, target_seat]:
		for row: Array in after.seats[seat].rows:
			for u: FrontSim.Unit in row:
				var old := before._find_unit(seat, u.uid)
				if old == null:
					continue
				var from := before.unit_effective_power(before.seats[seat], old)
				var to := after.unit_effective_power(after.seats[seat], u)
				if from == to:
					continue
				if not tags.has(u.uid):
					tags[u.uid] = {"kind": "buff" if to > from else "hit", "tag": "%+d" % (to - from), "col": FrontArt.BUFF_COL if to > from else FrontArt.ENERGY}
				if not (tags[u.uid] as Dictionary).has("line"):
					tags[u.uid].line = "%d > %d" % [from, to]
	var out := {
		"me": after.seat_power(my_seat) - before.seat_power(my_seat),
		"rival": after.seat_power(target_seat) - before.seat_power(target_seat),
		"tags": tags, "cancelled": cancelled, "arrive": arrive,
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
		FrontSound.play("pick")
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
	if aiming:
		FrontSound.play("pick")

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
		FrontSound.play("back")

func can_swap() -> bool:
	return can_act() and int(state.get("round", 0)) == 1 and not hand.is_empty() \
		and int(seat_state(my_seat).get("rerolls_left", 0)) > 0 and deck_left > 0

## Round 1: trade the selected card for a new one, twice.
func reroll_selected() -> void:
	if not can_swap():
		return
	aiming = false
	FrontSound.play("shuffle")
	Net.send_to_host([Proto.FR_MULLIGAN, cursor])

func send_ready() -> void:
	if run != null and phase == FrontServer.Phase.RESULTS and _conquest_next():
		return
	FrontSound.play("confirm")
	Net.send_to_host([Proto.FR_READY])

## After a Conquest duel: the reward first, or back to the map when the run is over.
## False if the next duel can start.
func _conquest_next() -> bool:
	if run.over:
		_leave()
		return true
	if run.reward.is_empty():
		return false
	FrontSound.play("confirm")
	FrontFaces.need(self, run.reward)
	choice.open(run.reward, "Choose your reward", "It joins your deck for the rest of the Conquest.", run.reward.map(run.badge))
	return true

func _play(idx: int, opt: Dictionary) -> void:
	if not can_act() or idx < 0 or idx >= hand.size():
		return
	var cid := int(hand[idx])
	var step := my_step()
	aiming = false
	has_played_once = true
	_play_sent_step = step
	view.hold_card(idx)
	FrontSound.play("play", 0.0, 0.04)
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
	var step := my_step()
	_play_sent_step = step
	pass_heard = true
	FrontSound.play("pass")
	Net.send_to_host([Proto.FR_PLAY, step, -1, 0, -1, -1])

# --- Acting out turns --------------------------------------------------------------------

func is_playing_back() -> bool:
	return not _steps.is_empty() or not _inbox.is_empty()

## Each effect sets off, travels, and changes the board as it lands (FrontBeats).
func _start_playback(events: Array) -> void:
	if not FrontBeats.any_shown(events, my_seat, target_seat):
		_show_on_board(events)  # another duel: only its scores show here
		return
	var plan := FrontBeats.plan(events, my_seat, target_seat)
	_steps = plan.steps
	_step_end = float(plan.total)
	_step_t = 0.0

func _step_playback(delta: float) -> void:
	if not _steps.is_empty():
		_step_t += delta * FrontConfig.speed
		for s: Dictionary in _steps:
			var seen := FrontBeats.shows(s.ev, my_seat, target_seat)
			if not bool(s.sent) and _step_t >= float(s.at):
				s.sent = true
				if seen:
					view.spells.perform(s.ev, float(s.hit) - float(s.at))
			if not bool(s.done) and _step_t >= float(s.hit):
				s.done = true
				if int(s.ev.ev) == FrontSim.Ev.DESTROY and seen:
					view.spells.impact(s.ev)
					_show_on_board([s.ev])
				else:
					_show_on_board([s.ev])
					view.sync_units()
					if seen:
						view.spells.impact(s.ev)
		if _step_t < _step_end:
			return
		_steps = []
	while not _inbox.is_empty() and _steps.is_empty():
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
					"base": p, "power": p, "eff": p, "shield": bool(ev.get("shield", false)),
					"carry": bool(ev.get("carry", false)), "marked": false, "ward": bool(ev.get("ward", false))})
			FrontSim.Ev.STEAL:
				var u := _take_unit(seat_state(int(ev.from_seat)), int(ev.uid))
				if not u.is_empty():
					((sd.rows as Array)[int(u.row)] as Array).append(u)
				_retotal(seat_state(int(ev.from_seat)))
			FrontSim.Ev.DESTROY, FrontSim.Ev.MERGE:
				_take_unit(sd, int(ev.uid))
			FrontSim.Ev.BOUNCE:
				sd.hand_count = int(sd.hand_count) + 1
			FrontSim.Ev.TAKE:
				sd.hand_count = int(sd.hand_count) + 1
				var from := seat_state(int(ev.from_seat))
				from.hand_count = maxi(0, int(from.hand_count) - 1)
			FrontSim.Ev.SNARE:
				sd.snared = true
			FrontSim.Ev.BELL:
				sd.plays_left = 1
			FrontSim.Ev.MOVE:
				var moved := _take_unit(sd, int(ev.uid))
				if not moved.is_empty():
					moved.row = int(ev.row)
					((sd.rows as Array)[int(ev.row)] as Array).append(moved)
			FrontSim.Ev.MORPH:
				for row: Array in (sd.rows as Array):
					for u: Dictionary in row:
						if int(u.uid) == int(ev.uid):
							u.merge(ev.unit, true)
			FrontSim.Ev.CANCEL:
				for row: Array in (sd.rows as Array):
					for u: Dictionary in row:
						if int(u.uid) == int(ev.get("uid", -1)):
							u.ward = false
			FrontSim.Ev.DAMAGE, FrontSim.Ev.BUFF, FrontSim.Ev.SHIELD, FrontSim.Ev.MARK, FrontSim.Ev.KEEP:
				if kind == FrontSim.Ev.DAMAGE and str(ev.why) == "snare":
					sd.snared = false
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
						elif kind == FrontSim.Ev.KEEP:
							u.carry = true
							u.keep = int(ev.keep)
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
				p += 2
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
			if int(msg[1]) != phase and int(msg[1]) != FrontServer.Phase.DRAFT and choice.visible:
				choice.close()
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
			var me := seat_state(my_seat)
			turn_left = float(me.get("clock", turn_left))
			turn_total = float(state.get("turn_total", turn_total))
			target_seat = int(me.get("foe", target_seat))
			var rd := int(state.get("round", 0))
			if rd > 0 and rd != _last_round:
				_last_round = rd
				var sub_s := "Most Power takes the round. Two rounds win." if seat_ids.size() == 2 else "Your rival this round: %s" % seat_name(target_seat)
				if run != null and rd == 1:
					view.show_round_announce("Duel %d: %s" % [run.at + 1, FrontRun.full_name(run.rival())], str(run.rival().line), 3.4)
				else:
					view.show_round_announce("Round %d" % rd if rd < 3 else "Final round", sub_s)
			if my_step() != _last_step:
				_last_step = my_step()
				_play_sent_step = -1
				aiming = false
		Proto.FR_EVENT:
			_start_playback(msg[1])
		Proto.FR_RESULTS:
			results = msg[1]
		Proto.FR_OFFER:
			var offer: Array = msg[1]
			if offer.is_empty():
				choice.wait("Waiting for the others")
			else:
				choice.open(offer, "Take a card", "It is yours for the rest of the match." if offer.size() == FrontSim.DRAFT_CARDS else "It is yours for the rest of the match. You lost the round, so you see one more.")

func _apply_setup(setup: Dictionary) -> void:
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
	if choice.is_open():
		choice.confirm(randi() % choice.cards.size())
	elif phase == FrontServer.Phase.PLAY and can_act():
		if hand.is_empty():
			action_pass()
		elif aiming:
			fire_aim(randi() % aim_opts.size())
		else:
			click_hand_card(randi() % hand.size())
	elif phase == FrontServer.Phase.ROUND_END or (run != null and phase == FrontServer.Phase.RESULTS):
		send_ready()

# --- Pause menu --------------------------------------------------------------------------

func _build_pause() -> void:
	_pause_panel = PanelContainer.new()
	_pause_panel.visible = false
	_pause_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_pause_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_pause_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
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
