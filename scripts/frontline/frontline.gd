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
var _veterans_painted := false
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
var run: FrontRun          # this table plays Classic Duels (always solo, so always the host's)
var lesson: FrontLesson    # this table is the tutorial (always solo too)
var coop := false          # this table plays the campaign (FrontWarServer), alone or together
var hands: Array = []      # the cards of every hero, by seat
var plans := {}            # hero seat -> {id, own, uid, row}: what a friend is about to play
var _plan := []            # mine, as last sent
var _plan_in := 0.0
var war := {}              # its campaign, as the host last told it
var ready_sent := false
var timed := false         # the phase on screen has a clock
var gifting := false       # dragging a card that can only be handed to a friend
var _camp: FrontCamp
var _cry_sent := false
var _took: Array = []      # the reward I have just chosen from
var _on_road := 0.0        # seconds the banner still travels over the map; the rest waits

func _ready() -> void:
	Settings.last_game = "frontline"
	FrontConfig.ensure()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UiTheme.get_theme()
	if not Net.active():
		Net.host_lan(Settings.port)
	if Net.is_host():
		coop = FrontConfig.warband
		server = FrontWarServer.new(self) if coop else FrontServer.new(self)
		run = server.run
		lesson = server.lesson
		Lan.game_tag = "conquest" if run != null else "lesson" if lesson != null else "frontline"
		Lan.game_map = "Campaign" if coop else "%d seats" % server.seats
	else:
		coop = bool((Net.welcome_state.get("setup", {}) as Dictionary).get("war", false))
	if coop:
		phase = FrontServer.Phase.CAMP
	view = FrontView.new()
	view.game = self
	add_child(view)
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if coop:
		_camp = FrontCamp.new()
		_camp.game = self
		add_child(_camp)
		_camp.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(choice)
	choice.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	choice.chosen.connect(_on_drafted)
	choice.skipped.connect(_on_skipped)
	PartyExitBar.attach(self, func() -> bool: return phase in [FrontServer.Phase.RESULTS, FrontServer.Phase.CAMP])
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
		_auto = FrontWarBot.new(2) if coop else FrontBot.new(2)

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
	if coop:
		_share_plan(delta)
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
	if _camp != null and _camp.shown():
		if _camp.visible:
			_camp.key(event)
		return
	if lesson != null and int(lesson_page().get("want", 0)) == FrontLesson.NOTHING and (event.is_action_pressed("ui_accept") or (event is InputEventKey and event.pressed and event.keycode == KEY_SPACE)):
		if not event.is_echo():
			lesson_next()
		get_viewport().set_input_as_handled()
		return
	if phase == FrontServer.Phase.WARMUP or phase == FrontServer.Phase.ROUND_END or phase == FrontServer.Phase.RESULTS:
		if event.is_action_pressed("ui_accept") or (event is InputEventKey and event.pressed and event.keycode == KEY_SPACE):
			send_ready()
			get_viewport().set_input_as_handled()
		return
	if phase != FrontServer.Phase.PLAY:
		return
	if coop and _war_input(event):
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

## Leaves the reward: a small deck draws its best cards more often.
func _on_skipped() -> void:
	if run != null and not run.reward.is_empty():
		run.skip()
		_reward_done()
	elif coop and phase == FrontServer.Phase.SPOILS:
		_took = war.reward
		choice.close()
		ask(FrontWarServer.Ask.SKIP)

func _reward_done() -> void:
	FrontConfig.save()
	FrontFaces.need(self, run.deck)
	choice.close()
	send_ready()

func _on_drafted(idx: int) -> void:
	if run != null and not run.reward.is_empty():
		run.take(idx)
		_reward_done()
		return
	if coop and phase == FrontServer.Phase.SPOILS:
		_took = war.reward
		choice.close()
		ask(FrontWarServer.Ask.PICK, idx)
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
	# With friends, their cards may still be landing while I choose mine.
	if phase != FrontServer.Phase.PLAY or my_seat < 0 or (is_playing_back() and not coop):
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

# --- The tutorial --------------------------------------------------------------------------

## What the tutorial says now (FrontLesson.page), {} if nothing.
func lesson_page() -> Dictionary:
	if lesson == null or not can_act() or view.hud.announcing():
		return {}
	var rows: Array = seat_state(my_seat).rows
	return lesson.page(int(state.round), (rows[0] as Array).size() + (rows[1] as Array).size())

## False while the tutorial waits for another move than this card (or FrontLesson.PASS).
func lesson_allows(what: int) -> bool:
	if lesson == null:
		return true
	# Also while its words are not up yet, so that a quick click cannot leave the script.
	if view.hud.announcing():
		return false
	var page := lesson_page()
	return page.is_empty() or int(page.want) == what

func lesson_next() -> void:
	if int(lesson_page().get("want", 0)) == FrontLesson.NOTHING:
		FrontSound.play("page")
		lesson.turn_page()

# --- Choosing and forecasting ------------------------------------------------------------

func _my_table() -> FrontSim:
	if _table == null and not (state.get("seats", []) as Array).is_empty():
		if coop:
			_table = FrontWarband.new()
			_table.read_public(state, my_seat, hand, discard)
		else:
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
	var wear := 0
	for ev: Dictionary in after.try_play(my_seat, hand_idx, int(o.row), int(o.seat), int(o.uid)):
		var uid := int(ev.get("uid", -1))
		match int(ev.ev):
			FrontSim.Ev.DAMAGE:
				if int(ev.seat) == target_seat:
					wear += FrontWarband.BLOCK_BREAKS if bool(ev.blocked) else int(ev.amount)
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
		"tags": tags, "cancelled": cancelled, "arrive": arrive, "wear": wear,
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
	if not lesson_allows(int(hand[idx])):
		view.coach.nudge()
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
	gifting = coop and not can_act() and can_give_any() and idx >= 0 and idx < hand.size()
	if gifting:
		cursor = idx
		FrontSound.play("pick")
		return
	if not can_act() or idx < 0 or idx >= hand.size():
		return
	if not lesson_allows(int(hand[idx])):
		view.coach.nudge()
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
	return lesson == null and can_act() and int(state.get("round", 0)) == 1 and not hand.is_empty() \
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
	if lesson != null and phase == FrontServer.Phase.RESULTS and battle_won():
		_leave()
		return
	if ready_sent and coop:
		return
	ready_sent = true
	FrontSound.play("confirm")
	Net.send_to_host([Proto.FR_READY])

## After a Classic Duel: the reward first, or back to the map when the run is over.
## False if the next duel can start.
func _conquest_next() -> bool:
	if run.over:
		_leave()
		return true
	if run.reward.is_empty():
		return false
	FrontSound.play("confirm")
	FrontFaces.need(self, run.reward)
	_offer(run.reward, "Choose your reward", "It joins your deck for the rest of the run.", run.reward.map(run.badge), "Take nothing")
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
	if not lesson_allows(FrontLesson.PASS):
		view.coach.nudge()
		return
	aiming = false
	var step := my_step()
	_play_sent_step = step
	pass_heard = true
	FrontSound.play("pass")
	Net.send_to_host([Proto.FR_PLAY, step, -1, 0, -1, -1])

# --- Acting out turns --------------------------------------------------------------------

func is_playing_back() -> bool:
	return not _steps.is_empty() or not _inbox.is_empty() or _on_road > 0.0

## Each effect sets off, travels, and changes the board as it lands (FrontBeats).
func _start_playback(events: Array) -> void:
	if coop:
		events = FrontBeats.for_hero(events, my_seat, target_seat)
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
		if coop:
			_keep_aim()
		if _step_t < _step_end:
			return
		_steps = []
	_on_road = maxf(0.0, _on_road - delta * FrontConfig.speed)
	while not _inbox.is_empty() and _steps.is_empty() and _on_road <= 0.0:
		_apply_message(_inbox.pop_front())

## Applies events to the board on screen, so each card changes it as it lands.
## The host's full state follows and settles anything approximated here.
func _show_on_board(events: Array) -> void:
	for ev: Dictionary in events:
		var kind := int(ev.ev)
		var sd := seat_state(int(ev.get("to_seat", ev.get("seat", -1))))
		# Hands and passes belong to one hero, the board to all of them.
		if ev.has("who") and kind in [FrontSim.Ev.PASS, FrontSim.Ev.PLAY, FrontSim.Ev.DRAW, FrontSim.Ev.BOUNCE, FrontSim.Ev.TAKE]:
			sd = seat_state(int(ev.who))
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
					"uid": int(ev.uid), "id": int(ev.card_id), "owner": int(ev.get("who", ev.seat)), "row": int(ev.row),
					"base": p, "power": p, "eff": p, "shield": bool(ev.get("shield", false)),
					"carry": bool(ev.get("carry", false)), "marked": false, "ward": bool(ev.get("ward", false)),
					"keep": 0, "timer": 0, "given": 0})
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
				var from := seat_state(int(ev.get("whom", ev.from_seat)))
				from.hand_count = maxi(0, int(from.hand_count) - 1)
			FrontSim.Ev.GIFT:
				var giver := seat_state(int(ev.who))
				giver.hand_count = maxi(0, int(giver.hand_count) - 1)
				var taker := seat_state(int(ev.to))
				taker.hand_count = int(taker.hand_count) + 1
				continue
			FrontSim.Ev.CRY:
				state.war.charge = 0
				continue
			FrontSim.Ev.BREAK:
				state.war.got = 0
				state.war.power_in = FrontWarband.POWER_EVERY + 1
				continue
			FrontSim.Ev.POWER:
				state.war.got = 0
				state.war.power_in = FrontWarband.POWER_EVERY
				continue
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
				if coop and kind == FrontSim.Ev.DAMAGE and int(ev.seat) == target_seat:
					state.war.got = int(state.war.got) + (FrontWarband.BLOCK_BREAKS if bool(ev.blocked) else int(ev.amount))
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
	if coop:
		_forget_table()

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
	if kind == Proto.FR_PING:
		_on_ping(int(msg[1]), int(msg[2]), int(msg[3]), int(msg[4]))
	elif kind == Proto.FR_PLAN:
		if coop and int(msg[1]) != my_seat:
			plans[int(msg[1])] = {"id": int(msg[2]), "own": int(msg[3]) != target_seat, "uid": int(msg[4]), "row": int(msg[5])}
	elif is_playing_back():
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
			if int(msg[1]) != phase:
				ready_sent = false
				if int(msg[1]) >= FrontServer.Phase.CAMP:
					state = {}
					hand = []
					my_seat = -1
					_last_round = 0
					_forget_table()
			phase = int(msg[1])
			var t := float(msg[2])
			timed = t >= 0.0
			if phase == FrontServer.Phase.PLAY:
				turn_left = t
			else:
				phase_left = t
			_sync_war()
		Proto.FR_BAND:
			hands = msg[1]
		Proto.FR_WAR:
			var was := war
			war = msg[1]
			if phase == FrontServer.Phase.ROAD and not was.is_empty() and int(was.act) == int(war.act) and int(war.here) >= 0 and int(was.here) != int(war.here):
				_on_road = FrontMap.TRAVEL * 1.05  # the map lifts as the last of the way is walked
			_sync_war()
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
			if coop:
				_cry_sent = false
				for i in range(int(state.war.heroes)):
					state.seats[i].rows = state.seats[0].rows
			_forget_table()
			var me := seat_state(my_seat)
			turn_left = float(me.get("clock", turn_left))
			turn_total = float(state.get("turn_total", turn_total))
			target_seat = int(me.get("foe", target_seat))
			var rd := int(state.get("round", 0))
			if rd > 0 and rd != _last_round:
				_last_round = rd
				var sub_s := "Most Power takes the round. Two rounds win." if seat_ids.size() == 2 else "Your rival this round: %s" % seat_name(target_seat)
				if coop:
					view.show_round_announce("Act %d: %s" % [war_act() + 1, seat_name(target_seat)] if rd == 1 else ("Round 2" if rd == 2 else "Final round"), str(war_foe().get("line", "")) if rd == 1 else "Most Power takes the round. Two rounds win.", 3.4 if rd == 1 else 2.1)
					var p := int(state.war.power)
					if bool(state.war.rage) and p >= 0:
						view.last_stand("%s: %s" % [FrontWarband.POWER_NAMES[p], FrontWarband.power_text(p, int(state.war.heroes))])
				elif run != null and rd == 1:
					view.show_round_announce("Duel %d: %s" % [run.at + 1, FrontRun.full_name(run.rival())], str(run.rival().line), 3.4)
				else:
					view.show_round_announce("Round %d" % rd if rd < 3 else "Final round", sub_s)
			if my_step() != _last_step:
				_last_step = my_step()
				_play_sent_step = -1
				aiming = false
			_keep_aim()
		Proto.FR_EVENT:
			_start_playback(msg[1])
		Proto.FR_RESULTS:
			results = msg[1]
		Proto.FR_OFFER:
			var offer: Array = msg[1]
			if offer.is_empty():
				choice.wait("Waiting for the others")
			elif lesson != null:
				_offer(offer, "Take a card", "Between rounds you draw a card, and take one of these. Any of them will do.")
			else:
				_offer(offer, "Take a card", "It is yours for the rest of the match." if offer.size() == FrontSim.DRAFT_CARDS else "It is yours for the rest of the match. You lost the round, so you see one more.")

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

# --- The campaign ---------------------------------------------------------------------------

## Opens the choice. With `skip` the cards may be left, by a button that says so.
func _offer(cards: Array, title: String, sub: String, badges: Array = [], skip := "") -> void:
	choice.skip_text = skip
	choice.open(cards, title, sub, badges)

## Who waits in the battle ahead or on the table (FR_WAR), {} if nobody does.
func war_foe() -> Dictionary:
	return war.get("foe", {})

## The act of this battle: at its results the war may already stand in the next.
func war_act() -> int:
	return int(war_foe().get("act", war.get("act", 0)))

## The kind of stop the warband stands on (FrontCampaign.Stop), or -1.
func war_stop() -> int:
	if not war_foe().is_empty():
		return int(war_foe().kind)
	return -1 if war.is_empty() or int(war.here) < 0 else int(FrontCampaign.act_map(int(war.seed), int(war.act))[int(war.here)].kind)

## Nobody else in the warband, no bots either: the words on screen speak to one player.
func alone() -> bool:
	return (war.get("who", []) as Array).size() <= 1

func ask(what: int, a := 0, b := 0) -> void:
	Net.send_to_host([Proto.FR_ASK, what, a, b])

func solo_table() -> bool:
	return (war.get("who", []) as Array).filter(func(h: Dictionary) -> bool: return not bool(h.bot)).size() <= 1

func hero_color(seat: int) -> Color:
	if coop:
		var f := int(seat_state(seat).get("faction", 0))
		return FrontArt.hero_color(f, range(maxi(0, seat)).filter(func(i: int) -> bool: return int(seat_state(i).get("faction", -1)) == f).size())
	var id: int = seat_ids[seat] if seat >= 0 and seat < seat_ids.size() else -1
	return Player.COLORS[posmod(int(roster.get(id, {}).get("color", 0)), Player.COLORS.size())]

func battle_won() -> bool:
	return not results.is_empty() and int(results[0].seat) != target_seat

func can_cry() -> bool:
	if not coop or phase != FrontServer.Phase.PLAY or _cry_sent or my_seat < 0 or not state.has("war"):
		return false
	return not bool(state.war.enemy_turn) and not bool(state.get("round_over", false)) and int(state.war.charge) >= int(state.war.cry_cost)

func warcry() -> void:
	if can_cry():
		_cry_sent = true
		ask(FrontWarServer.Ask.CRY)

func can_give(to: int) -> bool:
	if not coop or phase != FrontServer.Phase.PLAY or my_seat < 0 or to == my_seat or not state.has("war") or hand.is_empty():
		return false
	if to < 0 or to >= int(state.war.heroes) or int((state.war.gifts as Array)[my_seat]) <= 0 or _play_sent_step == my_step():
		return false
	var sd := seat_state(to)
	return not bool(sd.passed) and int(sd.hand_count) < FrontSim.HAND_CAP

func can_give_any() -> bool:
	return _neediest() >= 0

## The friend with the fewest cards who can take one, or -1.
func _neediest() -> int:
	var best := -1
	for i in range(int((state.get("war", {}) as Dictionary).get("heroes", 0))):
		if can_give(i) and (best < 0 or int(seat_state(i).hand_count) < int(seat_state(best).hand_count)):
			best = i
	return best

func give(idx: int, to: int) -> void:
	aiming = false
	gifting = false
	if not can_give(to) or idx < 0 or idx >= hand.size():
		return
	_play_sent_step = my_step()  # one thing at a time: the host counts my hand's cards
	FrontSound.play("play", 0.0, 0.04)
	ask(FrontWarServer.Ask.GIVE, idx, to)

## Points at a unit, or at a lane (uid -1), for everyone to see.
func ping(is_own: bool, uid: int, row: int) -> void:
	ask(FrontWarServer.Ask.PING, uid if uid >= 0 else -1 - ((0 if is_own else 2) + row))

## Tells my friends which card I have in mind, a few times a second at most.
func _share_plan(delta: float) -> void:
	_plan_in -= delta
	if _plan_in > 0.0 or solo_table() or phase != FrontServer.Phase.PLAY or my_seat < 0:
		return
	var idx: int = view.focus_idx()
	var where := FrontWarServer.NOWHERE
	if aiming and idx >= 0 and aim_idx < aim_opts.size():
		var o: Dictionary = aim_opts[aim_idx]
		where = int(o.uid) if int(o.uid) >= 0 else -1 - ((0 if int(o.seat) == my_seat else 2) + int(o.row))
	var now := [idx, where]
	if now != _plan:
		_plan = now
		_plan_in = 0.18
		ask(FrontWarServer.Ask.PLAN, idx, where)

func _on_ping(by: int, seat: int, uid: int, row: int) -> void:
	if coop and phase == FrontServer.Phase.PLAY:
		view.spells.ping(by, seat != target_seat, uid, row)

func _war_input(event: InputEvent) -> bool:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_C:
			warcry()
			return true
		if event.keycode == KEY_TAB:
			view.band.peek_next()
			return true
		if event.keycode >= KEY_1 and event.keycode <= KEY_4:
			give(cursor if view._hover_hand < 0 else view._hover_hand, event.keycode - KEY_1)
			return true
	elif event is InputEventJoypadButton and event.pressed:
		if event.button_index == JOY_BUTTON_RIGHT_SHOULDER:
			warcry()
			return true
		if event.button_index == JOY_BUTTON_LEFT_STICK:
			view.band.peek_next()
			return true
		if event.button_index == JOY_BUTTON_LEFT_SHOULDER:
			give(cursor, _neediest())
			return true
	return false

## The board changed under my aim: keep the same target if it is still there.
func _keep_aim() -> void:
	if not aiming or not coop:
		return
	var was: Dictionary = aim_opts[aim_idx]
	aim_opts = options(cursor)
	aiming = not aim_opts.is_empty()
	aim_idx = 0
	for i in range(aim_opts.size()):
		if int(aim_opts[i].uid) == int(was.uid) and int(aim_opts[i].seat) == int(was.seat) and int(aim_opts[i].row) == int(was.row):
			aim_idx = i

## The round is over but the battle is not.
func battle_open() -> bool:
	return phase == FrontServer.Phase.ROUND_END and not bool(state.get("match_over", false))

## Opens my reward when both the campaign and the phase say it is time.
func _sync_war() -> void:
	if not coop or war.is_empty():
		return
	var reward: Array = war.reward
	if reward.is_empty():
		_took = []
	if not _veterans_painted:
		# Foes, friends and merchants bring upgraded cards of every kind: all are painted once.
		_veterans_painted = true
		FrontFaces.need(self, FrontCards.all_ids().filter(FrontCards.can_upgrade).map(func(id: int) -> int: return id + FrontCards.UP))
	if phase == FrontServer.Phase.SPOILS and not reward.is_empty() and reward != _took and not choice.is_open():
		FrontFaces.need(self, reward)
		var forged: bool = (war.badges as Array).all(func(s: String) -> bool: return s.begins_with("Upgrade"))
		var title := "Choose your reward"
		var sub := "It joins your deck for the rest of the war." + ("" if alone() else " Everyone chooses their own.")
		if forged:
			title = {FrontCampaign.Stop.FORGE: "The forge is hot", FrontCampaign.Stop.CAMP: "An evening of drill", FrontCampaign.Stop.FIGHT: "What the defeat taught you", FrontCampaign.Stop.ELITE: "What the defeat taught you", FrontCampaign.Stop.BOSS: "What the defeat taught you"}.get(war_stop(), "Choose an upgrade")
			sub = "Upgrade one kind of card in your deck."
		_offer(reward, title, sub, war.badges, "Leave it for %d gold" % int(war.skip_gold))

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
		if choice.skip_text != "" and randf() < 0.1:
			choice.skip()
		else:
			choice.confirm(randi() % choice.cards.size())
	elif _camp != null and _camp.shown():
		_auto_camp()
	elif can_cry() and randf() < 0.3:
		warcry()
	elif coop and randf() < 0.1 and can_give_any() and not hand.is_empty() and not aiming:
		give(randi() % hand.size(), _neediest())
	elif lesson != null and can_act() and not aiming and (view.hud.announcing() or not lesson_page().is_empty()):
		var want := int(lesson_page().get("want", FrontLesson.NOTHING))
		if want == FrontLesson.NOTHING:
			lesson_next()
		elif want == FrontLesson.PASS:
			action_pass()
		else:
			click_hand_card(hand.find(want))
	elif phase == FrontServer.Phase.PLAY and can_act():
		if hand.is_empty():
			action_pass()
		elif aiming:
			fire_aim(randi() % aim_opts.size())
		else:
			click_hand_card(randi() % hand.size())
	elif phase == FrontServer.Phase.ROUND_END or ((run != null or lesson != null or coop) and phase == FrontServer.Phase.RESULTS):
		send_ready()

## Between battles: anything that is allowed, now and then nothing at all.
func _auto_camp() -> void:
	const ASK := FrontWarServer.Ask
	if war.is_empty() or int(war.phase) != phase:
		return
	var voted: bool = (war.votes as Dictionary).has(Net.local_id)
	var me: Array = (war.who as Array).filter(func(h: Dictionary) -> bool: return int(h.id) == Net.local_id)
	var chose: bool = not me.is_empty() and bool(me[0].chose)
	if phase != FrontServer.Phase.CAMP and int(war.drops) > 0 and randf() < 0.7:
		ask(ASK.DROP, randi() % maxi(1, (war.deck as Array).size()))
		return
	match phase:
		FrontServer.Phase.CAMP: send_ready()
		FrontServer.Phase.ROAD: if not voted: ask(ASK.VOTE, randi() % maxi(1, (war.roads as Array).size()))
		FrontServer.Phase.SHRINE: if not voted: ask(ASK.VOTE, randi() % maxi(1, (war.shrine as Array).size()))
		FrontServer.Phase.EVENT: if not voted: ask(ASK.VOTE, randi() % maxi(1, (war.can as Array).size()))
		FrontServer.Phase.REST:
			if not chose:
				if int(war.camp) < 0:
					ask(ASK.REST, randi() % FrontWar.CAMPS.size())
				else:
					ask(ASK.LEAVE)
		FrontServer.Phase.MARKET:
			if not chose:
				var items: Array = (war.stall as Dictionary).get("items", [])
				if items.is_empty() or randf() < 0.4:
					ask(ASK.LEAVE)
				else:
					ask(ASK.BUY, randi() % items.size())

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
