class_name DiceGame
extends Node3D
## The Bluffline scene, the same on every peer (scenes/dice.tscn). It keeps
## a copy of the table as the host tells it (seats, die counts, the bid,
## this round's bids) plus the dice of the players at this machine, drives
## the 3D table (DiceView) and the HUD (DiceHud), and sends this machine's
## moves. On the host the DiceServer gets every message through the Net
## loopback, and the host's bots think here: each knows only its own dice,
## which reach it the same way as everyone's (Net.bot_message).
##
## Pass the pad: up to six players share this machine (DiceConfig.hotseat).
## Their dice stay hidden until it is their turn and they press A behind
## the privacy screen; the table turns so the player in turn sits nearest.

const MENU := "res://scenes/dice_menu.tscn"
## Emotes (EMOTE ids): short table talk.
const EMOTES := ["HA!", "Hmm…", "No way.", "Bold!", "Liar…", "GG"]

var server: DiceServer
var view: DiceView
var hud: DiceHud
var rules := {"wild": false, "exact": true, "start": 5}
var phase := DiceServer.Phase.WAIT
var phase_left := 0.0
var round_no := 0
var match_no := 1
var speed := 1.0
## Seats in order: {id, name, color, color_i, bot, count, out, place, wins}.
var seats: Array = []
var watchers: Array = []
var turn := 0
var turn_left := 0.0
var turn_max := 40.0
var bid_q := 0
var bid_f := 0
var bidder := 0
var history: Array = []  # [[id, q, f], ...]
## Dice of the players at this machine (and, on the host, of its bots).
var dice := {}
var reveal := {}
var results: Array = []
## The players at this machine: P1 first, then pass-the-pad guests.
var locals: Array[int] = []
## Pass the pad: the local player whose dice may show right now.
var peeking := false
var viewer := 0
## Host: bot id -> {brain, think}.
var bots := {}
## The bid picker.
var pick_q := 1
var pick_f := 2
var paused := false
var _results_shown := 0
var _round_seen := -1
var _elapsed := 0.0
var _quit_matches := 0
# Test counters (the --quit-after summary).
var _reveals_seen := 0
var _bids_seen := 0
var _rolls_seen := 0
var _states_seen := 0
var _leaks := 0
var _my_moves := 0

func _ready() -> void:
	DiceConfig.ensure()
	if Party.active():
		DiceConfig.quick = false  # a party table is never a ladder game
	Settings.last_game = "dice"
	if not Net.active():
		Net.host_lan(Settings.port)
	view = DiceView.new()
	add_child(view)
	view.event.connect(_on_view_event)
	hud = DiceHud.new()
	hud.game = self
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	layer.add_child(hud)
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	Audio.play_music("dice_loop")
	if DiceConfig.human >= 0:
		add_child(DiceHuman.new(self, DiceConfig.human))
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if Pad.using_pad else Input.MOUSE_MODE_VISIBLE
	Net.message.connect(_on_message)
	Net.bot_message.connect(_on_bot_message)
	Net.session_ended.connect(_on_session_ended)
	Net.peer_gone.connect(_on_peer_gone)
	locals = [Net.local_id]
	viewer = Net.local_id
	if Net.is_host():
		server = DiceServer.new(self)
		var names := PackedStringArray()
		for i in range(1, DiceConfig.hotseat):
			names.append(DiceConfig.guest_name(i + 1))
		var ids: Array = server.add_local(Net.local_id, Settings.player_name, names)
		for id: int in ids:
			locals.append(id)
		_take_state(server.state_for(Net.local_id))
		Lan.game_tag = "dice"
		Lan.game_map = "%d dice" % int(server.rules.start)
	else:
		_take_state(Net.welcome_state)
	Net.set_dispatch(true)
	print("[dice] %s (%d local player%s)" % ["hosting" if Net.is_host() else "joined", locals.size(), "" if locals.size() == 1 else "s"])

func _exit_tree() -> void:
	Lan.game_tag = ""
	Lan.game_map = ""
	Net.set_dispatch(false)

func hotseat() -> bool:
	return locals.size() > 1

func is_local(id: int) -> bool:
	return id in locals

func seat_of(id: int) -> Dictionary:
	for s: Dictionary in seats:
		if int(s.id) == id:
			return s
	return {}

## "You" for the one person at this screen, else the seat's name (pass the
## pad keeps every name: the couch needs them).
func who(id: int) -> String:
	return "You" if is_local(id) and not hotseat() else name_of(id)

## This match's knock-outs, for the podium's "how close": the round each
## seat went out in, and the reveal that put you out.
var _outs := {"match": 0, "rounds": {}, "mine": {}}
func _note_out(id: int) -> void:
	if int(_outs.match) != match_no:
		_outs = {"match": match_no, "rounds": {}, "mine": {}}
	_outs.rounds[id] = round_no
	if is_local(id) and not hotseat():
		_outs.mine = reveal.duplicate(true)

## How your match ended, for the podium: {} if this screen saw no knock-out
## of yours (you won, joined late, pass the pad). Else round (out in),
## rounds (the match took), rv (the reveal that put you out), and for the
## seat one place above you: above_id, above_round (0 if it won).
func exit_info() -> Dictionary:
	if int(_outs.match) != match_no or (_outs.mine as Dictionary).is_empty() or results.is_empty():
		return {}
	var mine_place := 0
	var me := 0
	for row: Array in results:
		if is_local(int(row[0])):
			mine_place = int(row[4])
			me = int(row[0])
	if mine_place < 2 or not (_outs.rounds as Dictionary).has(me):
		return {}
	var above := 0
	for row: Array in results:
		if int(row[4]) == mine_place - 1:
			above = int(row[0])
	return {"round": int(_outs.rounds[me]), "rounds": round_no, "rv": _outs.mine,
		"above_id": above, "above_round": int((_outs.rounds as Dictionary).get(above, 0))}

## How a reveal went for the one person at this screen: 1 won the call, -1
## lost a die (or is out), 0 not in it (or pass the pad).
func my_call_result(rv: Dictionary) -> int:
	if hotseat() or rv.is_empty():
		return 0
	var lost := is_local(int(rv.loser)) and int(rv.change) < 0
	if lost:
		return -1
	if is_local(int(rv.caller)) or is_local(int(rv.bidder)) or (is_local(int(rv.loser)) and int(rv.change) > 0):
		return 1
	return 0

func name_of(id: int) -> String:
	var s := seat_of(id)
	if not s.is_empty():
		return str(s.name)
	for w: Array in watchers:
		if int(w[0]) == id:
			return str(w[1])
	return "?"

func color_of(id: int) -> Color:
	var s := seat_of(id)
	return s.color if not s.is_empty() else UiTheme.MUTED

func total_dice() -> int:
	var n := 0
	for s: Dictionary in seats:
		if not bool(s.out):
			n += int(s.count)
	return n

func wild() -> bool:
	return bool(rules.get("wild", false))

func rate() -> float:
	return speed * DiceConfig.speed

## The local player whose move it is (and who may make it), or 0.
func my_turn() -> int:
	if phase != DiceServer.Phase.BID or not is_local(turn):
		return 0
	if hotseat() and not peeking:
		return 0
	return turn

## Dice the screen may show (the viewer's, if allowed).
func shown_dice() -> PackedInt32Array:
	if not _may_show():
		return PackedInt32Array()
	return dice.get(viewer, PackedInt32Array())

func _may_show() -> bool:
	if not is_local(viewer):
		return false
	if not hotseat():
		return true
	return peeking and turn == viewer

func curtain_for() -> int:
	if hotseat() and phase == DiceServer.Phase.BID and is_local(turn) and not peeking and not Settings.bot:
		return turn
	return 0

# --- State from the host --------------------------------------------------------------

func _take_state(st: Dictionary) -> void:
	_states_seen += 1
	rules = st.get("rules", rules)
	phase = int(st.get("phase", 0)) as DiceServer.Phase
	phase_left = float(st.get("left", 0.0))
	if phase != DiceServer.Phase.RESULTS:
		# The rematch's state comes before its flow: close the podium here too,
		# or Enter / A keeps meaning "continue" all through the next match.
		hud.hide_results()
	round_no = int(st.get("round", 0))
	match_no = int(st.get("match", 1))
	speed = float(st.get("speed", 1.0))
	turn = int(st.get("turn", 0))
	var b: Array = st.get("bid", [0, 0, 0])
	bid_q = int(b[0])
	bid_f = int(b[1])
	bidder = int(b[2])
	history = st.get("history", [])
	results = st.get("results", [])
	watchers = st.get("watchers", [])
	_take_seats(st.get("seats", []))
	var you := int(st.get("you", Net.local_id))
	var mine: PackedInt32Array = st.get("mine", PackedInt32Array())
	if is_local(you) or server == null:
		dice[you] = mine
	_refresh_view(true)
	hud.rebuild()

func _take_seats(rows: Array) -> void:
	seats.clear()
	for row: Array in rows:
		seats.append({"id": int(row[0]), "name": str(row[1]), "color_i": int(row[2]),
			"color": Player.COLORS[clampi(int(row[2]), 0, Player.COLORS.size() - 1)], "bot": bool(row[3]),
			"count": int(row[4]), "out": bool(row[5]), "place": int(row[6]), "wins": int(row[7])})
	# A state that arrives mid-reveal already has the loser's new count: hold
	# it back until the table shows the die go.
	if phase == DiceServer.Phase.REVEAL and not reveal.is_empty() and not _reveal_applied:
		var s := seat_of(int(reveal.loser))
		if not s.is_empty():
			s.count = int(reveal.loser_count) - int(reveal.change)
			s.out = false
			s.place = 0
	if server != null:
		_sync_bots()

func _refresh_view(snap := false) -> void:
	var rows: Array = []
	for s: Dictionary in seats:
		rows.append({"id": s.id, "color": s.color, "count": s.count, "out": s.out})
	if not is_local(viewer):
		viewer = locals[0]
	view.set_seats(rows, viewer, snap)
	if reveal.is_empty():
		view.set_viewer_dice(dice.get(viewer, PackedInt32Array()), _may_show())
	view.set_thinking(turn if phase == DiceServer.Phase.BID else 0)

func _on_message(from: int, msg: Array) -> void:
	var kind: int = msg[0]
	if server != null and kind in Proto.FROM_CLIENT:
		server.handle(from, msg)
		return
	match kind:
		Proto.WELCOME:
			_take_state(msg[3])
			Net.send_to_host([Proto.LOOK, Settings.color_pref, 0])
		Proto.D_STATE:
			var st: Dictionary = msg[1]
			_check_privacy(st)
			_take_state(st)
		Proto.D_FLOW: _on_flow(int(msg[1]), float(msg[2]), int(msg[3]), float(msg[4]))
		Proto.D_ROLL: _on_roll(Net.local_id, msg)
		Proto.D_TURN: _on_turn(int(msg[1]), int(msg[2]), float(msg[3]))
		Proto.D_BIDDED: _on_bid(int(msg[1]), int(msg[2]), int(msg[3]), int(msg[4]))
		Proto.D_REVEAL: _on_reveal(msg[1])
		Proto.D_RESULTS:
			results = msg[1]
			_results_shown = Time.get_ticks_msec()
			hud.show_results()
			if not results.is_empty():
				var win := int(results[0][0])
				Audio.flat("dice_win" if is_local(win) else "dice_round", -3.0)
				if is_local(win) and results.size() > 1:
					Audio.flat("dice_cheer", -2.0)
				moment_shot("podium", 0.35)
				moment_shot("podium", 2.2)
		Proto.D_NOTE:
			match int(msg[1]):
				DiceServer.NOTE_TIMEOUT: hud.feed("%s ran out of time" % ("You" if who(int(msg[2])) == "You" else str(msg[3])), UiTheme.MUTED)
				DiceServer.NOTE_REROLL: hud.feed("%s left the table: everyone rolls again" % str(msg[3]), UiTheme.ACCENT)
				DiceServer.NOTE_TAKEOVER:
					var me := who(int(msg[2])) == "You"
					hud.feed("%s %s %s's seat" % [who(int(msg[2])), "take" if me else "takes", str(msg[3])], UiTheme.ACCENT_2)
				DiceServer.NOTE_BOT_SEAT: hud.feed("%s left: %s plays on with their dice" % [str(msg[3]), name_of(int(msg[2]))], UiTheme.ACCENT)
		Proto.EMOTED:
			hud.emote(int(msg[1]), clampi(int(msg[2]), 0, EMOTES.size() - 1))
			Audio.flat("dice_emote", -10.0, 0.08)
		Proto.LOOK_SET:
			for s: Dictionary in seats:
				if int(s.id) == int(msg[1]):
					s.color_i = int(msg[2])
					s.color = Player.COLORS[clampi(int(msg[2]), 0, Player.COLORS.size() - 1)]
			_refresh_view()

## A state for P1 must only ever carry P1's own dice.
func _check_privacy(st: Dictionary) -> void:
	for row: Array in st.get("seats", []):
		for v: Variant in row:
			if v is PackedInt32Array:
				_leaks += 1

## Host: messages addressed to a pass-the-pad guest or a bot.
func _on_bot_message(id: int, msg: Array) -> void:
	match int(msg[0]):
		Proto.D_ROLL:
			dice[id] = msg[3]
			if id == viewer and is_local(id):
				view.set_viewer_dice(msg[3], _may_show())
		Proto.D_STATE:
			var st: Dictionary = msg[1]
			dice[id] = st.get("mine", PackedInt32Array())

func _on_flow(p: int, left: float, rnd: int, spd: float) -> void:
	var old := phase
	phase = p as DiceServer.Phase
	phase_left = left
	round_no = rnd
	speed = spd
	if phase != DiceServer.Phase.RESULTS:
		hud.hide_results()
	if phase == DiceServer.Phase.WAIT and old == DiceServer.Phase.RESULTS:
		reveal = {}
	if phase == DiceServer.Phase.BID and old != DiceServer.Phase.BID:
		view.set_thinking(turn)
	hud.phase_changed(old)

func _on_roll(id: int, msg: Array) -> void:
	_rolls_seen += 1
	round_no = int(msg[1])
	var counts: Array = msg[2]
	for row: Array in counts:
		var s := seat_of(int(row[0]))
		if not s.is_empty():
			s.count = int(row[1])
			s.out = int(row[1]) <= 0
	dice[id] = msg[3]
	bid_q = 0
	bid_f = 0
	bidder = 0
	history.clear()
	reveal = {}
	turn = 0
	# Pass the pad: nobody's dice show until their turn.
	peeking = false
	phase = DiceServer.Phase.ROLL
	_refresh_view()
	view.start_roll(rate())
	view.set_viewer_dice(dice.get(viewer, PackedInt32Array()), _may_show())
	hud.round_started(int(msg[4]))

func _on_turn(rnd: int, id: int, left: float) -> void:
	if rnd != round_no:
		return
	var prev := turn
	turn = id
	turn_left = left
	turn_max = left
	if my_turn() != 0:
		_first_moment("your first move")
		moment_shot("turn", 0.8)
	view.set_thinking(id)
	if hotseat():
		# The pad goes round: hide the dice, turn to whoever is next here.
		peeking = false
		if is_local(id):
			viewer = id
			view.set_viewer(id)
		view.show_viewer_dice(false)
	if is_local(id) and my_turn() != 0:
		_open_picker()
		Audio.flat("dice_turn", -5.0)
	elif is_local(id) and hotseat():
		Audio.flat("dice_turn", -8.0, 0.0, 0.8)
	hud.turn_changed(prev)
	if server != null and bots.has(id):
		var b: Dictionary = bots[id]
		var brain: DiceBot = b.brain
		var p := 0.5
		if bid_q > 0:
			p = brain.estimate(id, dice.get(id, PackedInt32Array()), total_dice() - (dice.get(id, PackedInt32Array()) as PackedInt32Array).size(), bid_q, bid_f, history, wild())
		b.think = brain.think_time(p)
	if Settings.bot and is_local(id):
		_autopilot_think = DiceConfig.think * randf_range(0.6, 1.4)

var _autopilot_think := -1.0
## The reveal's die change has reached the plates.
var _reveal_applied := false
## Table time of the match so far (shaking, bidding, reveals: not the
## warm-up or the podium), at real speed.
var _match_clock := 0.0
var _match_round0 := 0

func _on_bid(rnd: int, id: int, q: int, f: int) -> void:
	if rnd != round_no:
		return
	_bids_seen += 1
	bid_q = q
	bid_f = f
	bidder = id
	history.append([id, q, f])
	hud.bid_made(id, q, f)
	Audio.flat("dice_bid", -4.0, 0.03, 0.9 + 0.03 * mini(history.size(), 8))
	if hotseat() and is_local(id):
		peeking = false
		view.show_viewer_dice(false)

func _on_reveal(rv: Dictionary) -> void:
	_first_moment("first reveal")
	_reveals_seen += 1
	reveal = rv
	_reveal_applied = false
	speed = float(rv.get("speed", speed))
	peeking = false
	view.set_thinking(0)
	_bot_banter(rv)
	view.reveal(rv, rate())
	hud.reveal_started(rv)
	var liar := int(rv.kind) == DiceRules.Call.LIAR
	Audio.flat("dice_liar" if liar else "dice_spot", -1.0)

## The view's beats: sounds, and the counts on the HUD.
func _on_view_event(kind: String, data: Dictionary) -> void:
	match kind:
		"rattle": Audio.flat("dice_rattle", -4.0, 0.05)
		"slam":
			Audio.flat("dice_slam", -2.0 if bool(data.viewer) else -7.0, 0.08)
			if bool(data.viewer):
				Audio.flat("dice_tumble", -6.0, 0.05)
		"lift": Audio.flat("dice_lift", -4.0, 0.05)
		"count":
			var n := int(data.n)
			var q := int(data.q)
			Audio.flat("dice_tick", -3.0 if n < q else 0.0, 0.0, minf(2.0, 0.85 + 0.07 * n))
			hud.counted(n, q)
		"verdict":
			hud.verdict(data)
			var holds := int(data.count) >= int(data.q)
			if int(data.kind) == DiceRules.Call.EXACT:
				Audio.flat("dice_gain" if int(data.change) > 0 or int(data.count) == int(data.q) else "dice_lose", -2.0)
			else:
				Audio.flat("dice_holds" if holds else "dice_caught", -2.0)
			if my_call_result(data) > 0:
				Audio.flat("dice_callwin", -1.0)
			var mine_r := my_call_result(data)
			moment_shot("verdict" if mine_r == 0 else ("callwin" if mine_r > 0 else "calllose"), 0.7)
			if not _firsts.has("first verdict"):
				_firsts["first verdict"] = true
				var mine := my_call_result(data)
				print("[dice-first] first verdict at %.1f s after the table opened: %s" % [(Time.get_ticks_msec() - _scene_ms) / 1000.0,
					"you won the call" if mine > 0 else ("you lost a die" if mine < 0 else "not your call")])
		"lose":
			Audio.flat("dice_out" if bool(data.out) else "dice_lose", -3.0)
			if bool(data.out):
				_note_out(int(data.id))
			hud.die_lost(int(data.id), bool(data.out))
			_reveal_applied = true
			var s := seat_of(int(data.id))
			if not s.is_empty():
				s.count = int(reveal.get("loser_count", maxi(0, int(s.count) - 1)))
				s.out = int(s.count) == 0
				if s.out:
					s.place = int(reveal.get("place", 0))
		"gain":
			Audio.flat("dice_gain", -3.0)
			_reveal_applied = true
			var s := seat_of(int(data.id))
			if not s.is_empty():
				s.count = int(reveal.get("loser_count", int(s.count) + 1))

# --- Moves ---------------------------------------------------------------------------

func _open_picker() -> void:
	var mine: PackedInt32Array = dice.get(turn, PackedInt32Array())
	var total := total_dice()
	# Start on the smallest raise of the face this player holds most of.
	var best_f := DiceRules.lowest_face(wild())
	var best_m := -1
	for f in range(DiceRules.lowest_face(wild()), 7):
		var m := DiceRules.count_in(mine, f, wild())
		if m >= best_m:
			best_m = m
			best_f = f
	pick_f = best_f
	if bid_q <= 0:
		pick_q = clampi(maxi(1, best_m), 1, total)
	else:
		pick_q = DiceRules.min_qty_for(pick_f, bid_q, bid_f)
		if pick_q > total:
			var m := DiceRules.min_raise(bid_q, bid_f, wild(), total)
			pick_q = m.x
			pick_f = m.y
	hud.picker_changed()

func picker_step(dq: int, df: int) -> void:
	var id := my_turn()
	if id == 0:
		return
	var total := total_dice()
	if df != 0:
		var lo := DiceRules.lowest_face(wild())
		var was_min := pick_q <= DiceRules.min_qty_for(pick_f, bid_q, bid_f)
		pick_f = lo + posmod(pick_f - lo + df, 7 - lo)
		var need := DiceRules.min_qty_for(pick_f, bid_q, bid_f)
		if was_min or pick_q < need:
			pick_q = need
		if pick_q > total:
			pick_f = clampi(pick_f - df, lo, 6)
			pick_q = DiceRules.min_qty_for(pick_f, bid_q, bid_f)
			Audio.flat("denied", -12.0)
			hud.picker_changed()
			return
	if dq != 0:
		var nq := pick_q + dq
		if nq < DiceRules.min_qty_for(pick_f, bid_q, bid_f) or nq > total or nq < 1:
			Audio.flat("denied", -12.0)
			return
		pick_q = nq
	Audio.flat("dice_pick", -10.0, 0.0, 0.9 + 0.05 * pick_q)
	hud.picker_changed()

func submit_bid() -> void:
	var id := my_turn()
	if id == 0 or not DiceRules.is_raise(pick_q, pick_f, bid_q, bid_f, wild(), total_dice()):
		return
	_my_moves += 1
	_send(id, [Proto.D_BID, round_no, pick_q, pick_f])
	_done_moving(id)

func call_liar(kind := DiceRules.Call.LIAR) -> void:
	var id := my_turn()
	if id == 0 or bid_q <= 0 or bidder == id:
		return
	if kind == DiceRules.Call.EXACT and not bool(rules.get("exact", false)):
		return
	_my_moves += 1
	_send(id, [Proto.D_CALL, round_no, kind])
	_done_moving(id)

func _done_moving(id: int) -> void:
	# Never twice for the same turn (the host's answer is on its way).
	turn = -id
	hud.turn_changed(id)
	if hotseat():
		peeking = false
		view.show_viewer_dice(false)

func send_emote(i: int) -> void:
	var id := turn if is_local(turn) and hotseat() else Net.local_id
	_send(id, [Proto.EMOTE, i])

## P1 talks to the host directly; guests and bots through the loopback.
func _send(id: int, msg: Array) -> void:
	if id == Net.local_id:
		Net.send_to_host(msg)
	else:
		Net.send_from(id, msg)

func peek() -> void:
	if curtain_for() == 0:
		return
	peeking = true
	viewer = turn
	view.set_viewer(turn)
	view.set_viewer_dice(dice.get(turn, PackedInt32Array()), true)
	view.show_viewer_dice(true)
	Audio.flat("dice_lift", -6.0)
	_open_picker()
	hud.turn_changed(turn)

# --- Bots (host) ----------------------------------------------------------------------

func _sync_bots() -> void:
	for s: Dictionary in seats:
		var want := int(server.rules.skill)
		if bool(s.bot) and (not bots.has(int(s.id)) or (bots[int(s.id)].brain as DiceBot).skill != want):
			bots[int(s.id)] = {"brain": DiceBot.new(want, int(s.id) * 977 + randi() % 1000), "think": -1.0}
	for id: int in bots.keys():
		if seat_of(id).is_empty():
			bots.erase(id)

func _bot_move(id: int, brain: DiceBot) -> void:
	var mine: PackedInt32Array = dice.get(id, PackedInt32Array())
	var d := brain.decide(id, mine, total_dice(), bid_q, bid_f, history, wild(), bool(rules.get("exact", false)))
	if _opening_jolt(id, brain, mine):
		d = {"kind": "liar"}
	match str(d.kind):
		"bid": _send(id, [Proto.D_BID, round_no, int(d.q), int(d.f)])
		"liar": _send(id, [Proto.D_CALL, round_no, DiceRules.Call.LIAR])
		"exact": _send(id, [Proto.D_CALL, round_no, DiceRules.Call.EXACT])
	# Now and then a bot talks.
	if randf() < 0.07:
		_send(id, [Proto.EMOTE, [1, 3, 4][randi() % 3] if str(d.kind) == "bid" else 0])

## A quick game's first round: when your opening bid is a real stretch,
## the easy bot right after you often doubts it out loud (LIAR!), so the
## first reveal, about you, lands within seconds. A safe opening is never
## called (audit 4: "LIAR on 1 one with 20 dice" made the bot a joke): the
## bots raise it, and the round plays out.
const JOLT_CHANCE := 0.75
## The opening is called only when it holds less often than this (the odds
## from the bot's own dice, without the easy bot's noise).
const JOLT_DOUBT := 0.7
func _opening_jolt(id: int, brain: DiceBot, mine: PackedInt32Array) -> bool:
	if not DiceConfig.quick or match_no != 1 or round_no != 1 or history.size() != 1:
		return false
	if brain.skill != DiceBot.Skill.EASY or not is_local(int(history[0][0])) or bots.has(int(history[0][0])):
		return false
	var p := brain.clean_p(id, mine, total_dice() - mine.size(), bid_q, bid_f, history, wild())
	var go := p < JOLT_DOUBT and brain.rng.randf() < JOLT_CHANCE
	print("[dice-jolt] your opening %s: holds %.2f from the bot's seat, %s" % [DiceRules.bid_text(bid_q, bid_f), p, "calls LIAR" if go else "plays on"])
	return go

## Host bots react to a reveal: a gloat or a groan.
func _bot_banter(rv: Dictionary) -> void:
	if server == null:
		return
	var loser := int(rv.loser)
	for id: int in bots:
		if randf() > 0.25:
			continue
		if id == loser and int(rv.change) < 0:
			_send(id, [Proto.EMOTE, 2])
		elif id == int(rv.caller) and id != loser:
			_send(id, [Proto.EMOTE, 0])
		break

# --- Frame -------------------------------------------------------------------------------

func _process(delta: float) -> void:
	_elapsed += delta
	if Settings.quit_after > 0.0 and _elapsed >= Settings.quit_after:
		_quit_summary()
	var r := rate()
	var slow := phase == DiceServer.Phase.WAIT or phase == DiceServer.Phase.RESULTS
	phase_left = maxf(0.0, phase_left - delta * (DiceConfig.speed if slow else r))
	if phase == DiceServer.Phase.BID:
		turn_left = maxf(0.0, turn_left - delta * r)
	if not slow:
		_match_clock += delta * DiceConfig.speed  # real minutes (a bots-only finish runs faster)
	if server != null:
		server.tick(delta)
		for id: int in bots:
			var b: Dictionary = bots[id]
			if phase == DiceServer.Phase.BID and turn == id and float(b.think) >= 0.0:
				b.think = float(b.think) - delta * r
				if float(b.think) < 0.0:
					_bot_move(id, b.brain)
	if Settings.bot and _autopilot_think >= 0.0 and phase == DiceServer.Phase.BID and is_local(turn):
		_autopilot_think -= delta * r
		if _autopilot_think < 0.0:
			_autopilot()

## --bot: the players at this machine play themselves (tests).
var _auto_brain: DiceBot
func _autopilot() -> void:
	if _auto_brain == null:
		_auto_brain = DiceBot.new(2, 4242 + Net.local_id)
	var id := turn
	peeking = true
	var d := _auto_brain.decide(id, dice.get(id, PackedInt32Array()), total_dice(), bid_q, bid_f, history, wild(), bool(rules.get("exact", false)))
	match str(d.kind):
		"bid":
			pick_q = int(d.q)
			pick_f = int(d.f)
			submit_bid()
		"liar": call_liar(DiceRules.Call.LIAR)
		"exact": call_liar(DiceRules.Call.EXACT)

## DiceServer: a match ended (tests can stop after n of them).
func match_finished(n: int) -> void:
	var rounds := int(round_no) - _match_round0
	print("[dice-match] match %d: %d players, %d rounds, %.1f min at the table (%.0f s a round)" % [n, seats.size(), rounds,
		_match_clock / 60.0, _match_clock / maxf(1.0, rounds)])
	_match_clock = 0.0
	_match_round0 = int(round_no)
	_report_ladder()
	if DiceConfig.matches > 0 and n >= DiceConfig.matches:
		_quit_matches = n
		get_tree().create_timer(1.5).timeout.connect(_quit_summary)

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

## The host starts now (waiting) or the rematch (results); a guest closes the table.
func press_continue() -> void:
	if phase == DiceServer.Phase.RESULTS and Time.get_ticks_msec() - _results_shown < 900:
		return
	if server != null:
		server.skip()
	elif phase == DiceServer.Phase.RESULTS:
		hud.hide_results()

func _quit_summary() -> void:
	Settings.quit_after = 0.0
	print("[dice-summary] id %d phase %s round %d match %d seats %d states %d rolls %d bids %d reveals %d my_moves %d leaks %d dropped %d fps %d" % [
		Net.local_id, DiceServer.Phase.keys()[phase], round_no, match_no, seats.size(), _states_seen, _rolls_seen,
		_bids_seen, _reveals_seen, _my_moves, _leaks, Net.dropped_messages, Engine.get_frames_per_second()])
	if server != null:
		print("[dice-host-summary] " + server.summary())
	Audio.quit_game()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and server != null:
		print("[dice-host] ", server.summary())

## QUICK GAME against bots only: tell the SkillLadder how this player did
## (once a match). Never for custom tables, pass the pad, other people at
## the table, or a party.
func _report_ladder() -> void:
	if server == null or not DiceConfig.quick or Party.active() or hotseat():
		return
	for id: int in server.seats:
		var r: DiceServer.Rec = server.players[id]
		if not r.bot and id != Net.local_id:
			return
	var me: DiceServer.Rec = server.players.get(Net.local_id)
	if me == null or not server.seats.has(Net.local_id):
		return
	var before := SkillLadder.quick_skill("dice")
	var after := SkillLadder.report("dice", me.place == 1)
	print("[dice-ladder] place %d: quick-game bots %d -> %d" % [me.place, before, after])
	if after > before:
		hud.feed("You beat the table: the next game has %s" % SkillLadder.label("dice").to_lower(), UiTheme.ACCENT_2)
	elif after < before:
		hud.feed("The next game has %s" % SkillLadder.label("dice").to_lower(), UiTheme.MUTED)

## The first 30 seconds: log when this player first gets to move and when
## the first cups lift, from QUICK GAME (or the process start) and from
## this scene opening.
var _firsts := {}
var _scene_ms := Time.get_ticks_msec()
## Tests (--dice-shots): a screenshot `delay` real seconds after a moment.
var _shot_n := {}
func moment_shot(tag: String, delay: float) -> void:
	if DiceConfig.shots == "" or DisplayServer.get_name() == "headless":
		return
	var n := int(_shot_n.get(tag, 0)) + 1
	_shot_n[tag] = n
	if n > 4:
		return
	await get_tree().create_timer(delay, true, false, true).timeout
	if not is_inside_tree():
		return
	var path := "%s_%s_%d.png" % [DiceConfig.shots, tag, n]
	get_viewport().get_texture().get_image().save_png(path)
	print("[dice-shot] %s" % path)

func _first_moment(what: String) -> void:
	if _firsts.has(what):
		return
	_firsts[what] = true
	var now := Time.get_ticks_msec()
	var from := DiceConfig.quick_pressed_ms if DiceConfig.quick_pressed_ms > 0 else 0
	print("[dice-first] %s: %.1f s after %s, %.1f s after the table opened" % [what, (now - from) / 1000.0,
		"QUICK GAME" if from > 0 else "launch", (now - _scene_ms) / 1000.0])
