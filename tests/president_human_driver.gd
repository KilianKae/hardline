extends Node
## The human model of tests/president_human.gd. It READS the table the way
## a person sees it (hand, cursor, selection, whose turn, the swap banner)
## from the scene's public vars, but only ACTS through input events:
## InputEventKey (keyboard) or InputEventJoypadButton / InputEventJoypadMotion
## (pad). Each action is checked against what the screen shows next, and
## anything that did nothing or something else is logged as an anomaly.
##
## Beginner strategy: lead the lowest rank (the whole set, now and then a
## single from it); follow with the lowest rank that beats the pile; pass
## rather than spend an ace or a two while holding more than 4 cards; in
## the card swap give the pre-picked suggestion.
## Timing: 1.2-3.5 s to decide (+0.4 s on a lead), 150-250 ms between
## presses, keys held 70-110 ms.

const PLAY := 3
const DEAL := 1
const SWAP := 2
const ROUND_END := 4
const RESULTS := 5
const EV_TIMEOUT := 12
const EV_AUTO := 15
const ACE := 11
const MAX_TIME := 1500.0

var g: Node
var pad := false
var verbose := false
var probe_swap_enter := false
var shots := ""
var rng := RandomNumberGenerator.new()
var t0 := 0.0

var turns: Array = []
var rounds_log: Array = []
var anomalies: Array[String] = []
var swaps_log: Array = []
var my_timeouts := 0
var auto_passes := 0
var keys_total := 0
var _keys_turn := 0
var _last_move_acted := -1
var _swap_round := -1
var _ready_round := -1
var _paused_probe_done := false
var _shot_flags := {}
var _busy := false
var _done := false
var _last_phase := -1
var _round: Dictionary = {}
var _stick_moves: Array = []

func _ready() -> void:
	rng.seed = 4242
	for a in OS.get_cmdline_user_args():
		if a == "--pad":
			pad = true
		elif a == "--verbose":
			verbose = true
		elif a == "--probe-swap-enter":
			probe_swap_enter = true
		elif a.begins_with("--shots="):
			shots = a.get_slice("=", 1)
		elif a.begins_with("--hseed="):
			rng.seed = a.get_slice("=", 1).to_int()
	Input.use_accumulated_input = false
	_run()

## Game time (summed frame deltas), the clock the turn timer runs on: a
## throttled window (occluded on macOS) runs slower than the wall clock.
var _game_t := 0.0

static func now() -> float:
	return Time.get_ticks_msec() / 1000.0

func _t() -> float:
	return _game_t

func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout

func _frames(n := 2) -> void:
	for i in range(n):
		await get_tree().process_frame

func _anom(text: String) -> void:
	var line := "t=%.1f r%d %s" % [_t(), int(g.round_no) if g != null else -1, text]
	anomalies.append(line)
	print("[human-anomaly] ", line)

# --- Input (the only way this model acts) -------------------------------------------------

func _key(code: Key) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = true
	Input.parse_input_event(e)
	await _wait(rng.randf_range(0.07, 0.11))
	var r := InputEventKey.new()
	r.keycode = code
	r.physical_keycode = code
	r.pressed = false
	Input.parse_input_event(r)
	await _frames(2)
	_keys_turn += 1
	keys_total += 1

func _btn(b: JoyButton) -> void:
	var e := InputEventJoypadButton.new()
	e.device = 0
	e.button_index = b
	e.pressed = true
	e.pressure = 1.0
	Input.parse_input_event(e)
	await _wait(rng.randf_range(0.07, 0.11))
	var r := InputEventJoypadButton.new()
	r.device = 0
	r.button_index = b
	r.pressed = false
	Input.parse_input_event(r)
	await _frames(2)
	_keys_turn += 1
	keys_total += 1

func _motion(axis: JoyAxis, v: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.device = 0
	e.axis = axis
	e.axis_value = v
	Input.parse_input_event(e)

## A quick stick flick as a real pad reports it: a ramp up, a few jittery
## samples while held ~120 ms, a ramp back to centre.
func _flick(axis: JoyAxis, dir: float) -> void:
	for v: float in [0.22, 0.48, 0.74, 0.93, 1.0]:
		_motion(axis, v * dir)
		await get_tree().process_frame
	for v: float in [0.99, 1.0, 0.98, 1.0]:
		_motion(axis, v * dir)
		await _wait(0.03)
	for v: float in [0.7, 0.35, 0.08, 0.0]:
		_motion(axis, v * dir)
		await get_tree().process_frame
	await _frames(2)
	_keys_turn += 1
	keys_total += 1

func _pause_key() -> void:
	if pad:
		await _btn(JOY_BUTTON_START)
	else:
		await _key(KEY_ESCAPE)

func _accept_key() -> void:
	if pad:
		await _btn(JOY_BUTTON_A)
	else:
		await _key(KEY_ENTER if rng.randf() < 0.6 else KEY_SPACE)

# --- Main loop -----------------------------------------------------------------------------

func _run() -> void:
	while true:
		await get_tree().process_frame
		var cs := get_tree().current_scene
		if cs != null and cs.has_method("is_my_turn") and cs.get("view") != null:
			g = cs
			break
	t0 = now()
	Net.message.connect(_on_msg)
	print("[human] driving Crownline with %s, %d seats, skill %d, pace %d" % ["a pad" if pad else "the keyboard",
		PresConfig.seats, PresConfig.skill, PresConfig.pace])
	while not _done:
		await get_tree().process_frame
		if _t() > MAX_TIME:
			_anom("harness timeout: match did not finish in %d s" % int(MAX_TIME))
			_finish()
			return
		if bool(g.paused):
			continue
		var ph := int(g.phase)
		if g.giving() and _swap_round != int(g.round_no):
			await _do_swap()
		elif ph == PLAY and g.is_my_turn() and int(g.table.get("move", 0)) != _last_move_acted:
			if g.any_legal():
				await _do_turn()
		elif ph == PLAY and not _paused_probe_done and int(g.round_no) == 2 and not g.is_my_turn() and g.hand.size() > 3:
			await _pause_probe()
		elif ph == ROUND_END and _ready_round != int(g.round_no):
			await _do_round_end()
		elif ph == RESULTS:
			await _do_results()
			return

func _process(delta: float) -> void:
	_game_t += delta
	if g == null or _done:
		return
	var ph := int(g.phase)
	if ph != _last_phase:
		if ph == DEAL:
			_round = {"round": int(g.round_no), "start": _t(), "my_time": 0.0, "wait": 0.0, "out_wait": 0.0,
				"other": 0.0, "turns": 0, "keys": 0, "auto": 0, "timeouts": 0}
		elif ph == ROUND_END and not _round.is_empty():
			_round.end = _t()
			_round.len = _round.end - _round.start
			var fin: PackedInt32Array = g.table.get("finished", PackedInt32Array())
			_round.place = fin.find(int(g.my_seat)) + 1
			_round.score = int((g.roster.get(Net.local_id, {}) as Dictionary).get("score", 0))
			rounds_log.append(_round)
			print("[human-round] round %d: place %d/%d, score %d, %.1f s long: my turns %d (%.1f s), waiting in play %.1f s, out and waiting %.1f s, deal/swap %.1f s, keys %d, auto-passes %d, timeouts %d" % [
				_round.round, _round.place, g.seat_count(), _round.score, _round.len, _round.turns, _round.my_time,
				_round.wait, _round.out_wait, _round.other, _round.keys, _round.auto, _round.timeouts])
			_round = {}
		_last_phase = ph
	if _round.is_empty():
		return
	if ph == PLAY:
		if g.is_my_turn():
			_round.my_time += delta
		elif g.shown_hand().is_empty():
			_round.out_wait += delta
		else:
			_round.wait += delta
	elif ph == DEAL or ph == SWAP:
		_round.other += delta

func _on_msg(_from: int, msg: Array) -> void:
	if g == null or msg.is_empty() or int(msg[0]) != Proto.PR_EVENT:
		return
	if int(msg[2]) != int(g.my_seat):
		return
	if int(msg[1]) == EV_TIMEOUT:
		my_timeouts += 1
		if not _round.is_empty():
			_round.timeouts += 1
		_anom("MY CLOCK RAN OUT (arg %d)" % int(msg[4]))
	elif int(msg[1]) == EV_AUTO:
		auto_passes += 1
		if not _round.is_empty():
			_round.auto += 1

# --- A turn --------------------------------------------------------------------------------

func _still(mv: int) -> bool:
	return int(g.phase) == PLAY and g.is_my_turn() and int(g.table.get("move", 0)) == mv

func _group_index(rank: int) -> int:
	var gs: Array = g.groups()
	for i in range(gs.size()):
		if int(gs[i][0]) == rank:
			return i
	return -1

## [rank, count] to play, or [] to pass.
func _choose() -> Array:
	var gs: Array = g.groups()
	var lc: int = g.lead_count()
	var lr: int = g.lead_rank()
	var hs: int = g.shown_hand().size()
	if lc == 0:
		var n := (gs[0][1] as Array).size()
		var k := n
		if n >= 2 and rng.randf() < 0.2:
			k = 1
		return [int(gs[0][0]), k]
	for grp: Array in gs:
		if int(grp[0]) > lr and (grp[1] as Array).size() >= lc:
			if int(grp[0]) >= ACE and hs > 4:
				return []
			return [int(grp[0]), lc]
	return []

func _do_turn() -> void:
	var mv := int(g.table.get("move", 0))
	_last_move_acted = mv
	var start := _t()
	var clock0: float = g.turn_left
	_keys_turn = 0
	var lead: bool = g.lead_count() == 0
	var cursor0: int = g.cursor
	var think := rng.randf_range(1.2, 3.5) + (0.4 if lead else 0.0)
	await _wait(think)
	var thought := _t() - start
	if not _still(mv):
		_anom("turn gone while thinking %.1f s (clock was %.1f)" % [think, clock0])
		return
	var plan := _choose()
	var action := "pass"
	if plan.is_empty():
		var before: int = g.stats.passes
		if pad:
			await _btn(JOY_BUTTON_X)
		else:
			await _key([KEY_P, KEY_X, KEY_BACKSPACE][rng.randi_range(0, 2)])
		if int(g.stats.passes) == before:
			_anom("pass key did nothing (lead %d, my turn %s)" % [g.lead_count(), g.is_my_turn()])
	else:
		action = "%d x %s" % [int(plan[1]), PresCards.RANK_NAMES[int(plan[0])]]
		await _navigate(int(plan[0]), int(plan[1]), mv)
		if not _still(mv):
			_anom("turn gone while choosing")
			return
		await _shot("lead" if lead else "follow")
		if not g.selection_legal():
			_anom("selection not legal after choosing %s: cursor %d count %d lead %d/%d" % [action, g.cursor, g.sel_count, g.lead_count(), g.lead_rank()])
		var before: int = g.stats.plays
		await _accept_key()
		if int(g.stats.plays) == before:
			_anom("play key did nothing for %s (legal %s, my turn %s, pending %s)" % [action, g.selection_legal(), g.is_my_turn(), g.pending])
	var acted := _t()
	# Wait for the host to answer.
	var w := 0.0
	while int(g.table.get("move", 0)) == mv and int(g.phase) == PLAY and w < 3.0:
		await get_tree().process_frame
		w += get_process_delta_time()
	var dur := acted - start
	var rec := {"round": int(g.round_no), "lead": lead, "action": action, "dur": dur, "keys": _keys_turn,
		"clock": clock0, "moved_cursor": cursor0 != int(g.cursor), "think": thought}
	turns.append(rec)
	if not _round.is_empty():
		_round.turns += 1
		_round.keys += _keys_turn
	if verbose:
		print("[human-turn] t=%.1f r%d %s %s: %d keys, %.2f s of %.0f s (thought %.2f s, planned %.2f)" % [_t(), rec.round, "lead" if lead else "follow", action, _keys_turn, dur, clock0, thought, think])

func _navigate(rank: int, count: int, mv: int) -> void:
	var use_tab: bool = int(g.lead_count()) != 0 and rng.randf() < 0.3
	var use_stick: bool = pad and rng.randf() < 0.35
	for step in range(14):
		if not _still(mv):
			return
		var ti := _group_index(rank)
		var cur: int = g.cursor
		if ti < 0 or cur == ti:
			break
		var n: int = g.groups().size()
		var dir := 1 if ti > cur else -1
		var what := ""
		if use_tab:
			what = "next legal" if dir > 0 else "prev legal"
			if pad:
				await _btn(JOY_BUTTON_RIGHT_SHOULDER if dir > 0 else JOY_BUTTON_LEFT_SHOULDER)
			else:
				await _key((KEY_TAB if rng.randf() < 0.7 else KEY_E) if dir > 0 else KEY_Q)
			if int(g.cursor) == cur:
				_anom("%s did nothing (cursor %d)" % [what, cur])
				use_tab = false
		elif use_stick:
			await _flick(JOY_AXIS_LEFT_X, float(dir))
			var moved := posmod(int(g.cursor) - cur, n) if dir > 0 else posmod(cur - int(g.cursor), n)
			_stick_moves.append(moved)
			if moved != 1:
				_anom("one stick flick %s moved the cursor %d groups (from %d to %d of %d)" % ["right" if dir > 0 else "left", moved, cur, g.cursor, n])
				use_stick = false
		else:
			if pad:
				await _btn(JOY_BUTTON_DPAD_RIGHT if dir > 0 else JOY_BUTTON_DPAD_LEFT)
			elif rng.randf() < 0.75:
				await _key(KEY_RIGHT if dir > 0 else KEY_LEFT)
			else:
				await _key(KEY_D if dir > 0 else KEY_A)
			var want := posmod(cur + dir, n)
			if int(g.cursor) != want:
				_anom("%s moved the cursor %d -> %d, expected %d" % ["right" if dir > 0 else "left", cur, g.cursor, want])
		await _wait(rng.randf_range(0.08, 0.14))
	for step in range(6):
		if not _still(mv) or int(g.sel_count) == count:
			break
		var before: int = g.sel_count
		var up := count > before
		if pad:
			await _btn(JOY_BUTTON_DPAD_UP if up else JOY_BUTTON_DPAD_DOWN)
		else:
			await _key(KEY_UP if up else KEY_DOWN)
		if int(g.sel_count) == before:
			_anom("%s did not change the count (%d, lead %d)" % ["up" if up else "down", before, g.lead_count()])
			break
		await _wait(rng.randf_range(0.08, 0.14))

# --- Card swap -----------------------------------------------------------------------------

func _do_swap() -> void:
	_swap_round = int(g.round_no)
	var start := _t()
	_keys_turn = 0
	var left0: float = g.phase_left
	await _frames(3)
	await _shot("swap")
	await _wait(rng.randf_range(1.5, 3.5))
	if not g.giving():
		_anom("swap: no longer giving after reading (%.1f s left at start)" % left0)
		return
	var need: int = g.gift_need()
	var picks: Array = (g.gift_pick as Array).duplicate()
	var note := ""
	if picks.size() != need:
		_anom("swap: %d cards pre-picked, %d needed" % [picks.size(), need])
	if probe_swap_enter and swaps_log.is_empty():
		# The hint reads "click / ENTER pick · G give": try Enter first, as a
		# player who thinks Enter confirms would.
		var before := (g.gift_pick as Array).duplicate()
		await _key(KEY_ENTER)
		var after := (g.gift_pick as Array).duplicate()
		if g.gift_sent:
			note = "Enter sent the gift"
		elif after != before:
			note = "Enter toggled %s (cursor card) instead of sending: picks %s -> %s" % [_names(_diff(before, after) + _diff(after, before)), _names(before), _names(after)]
			_anom("swap: " + note)
			# Put it back: Enter again on the same card.
			await _wait(rng.randf_range(0.4, 0.9))
			await _key(KEY_ENTER)
			if (g.gift_pick as Array).size() != need:
				_anom("swap: second Enter left %d of %d picked" % [(g.gift_pick as Array).size(), need])
		else:
			note = "Enter did nothing"
			_anom("swap: Enter did nothing")
	if probe_swap_enter and not pad and swaps_log.is_empty() and not g.gift_sent and (g.gift_pick as Array).size() == need:
		# The GIVE button's caption on a keyboard reads "Y / G": try Y.
		await _wait(rng.randf_range(0.3, 0.6))
		await _key(KEY_Y)
		if g.gift_sent:
			note += " | Y sent it"
		else:
			note += " | Y (as the GIVE button says) did nothing"
			_anom("swap: Y key, shown on the GIVE button, did nothing on the keyboard")
	if not g.gift_sent:
		await _wait(rng.randf_range(0.15, 0.25))
		if pad:
			await _btn(JOY_BUTTON_Y)
		else:
			await _key(KEY_G)
	if not g.gift_sent:
		_anom("swap: give key did nothing (picked %d of %d, giving %s)" % [(g.gift_pick as Array).size(), need, g.giving()])
		# Recover as a person would after the "Pick N cards" hint: walk the
		# highlight to the lowest unpicked cards, pick them, give again.
		await _wait(rng.randf_range(0.8, 1.5))
		for tries in range(need):
			if not g.giving() or (g.gift_pick as Array).size() >= need:
				break
			var shown: Array = g.shown_hand()
			var want := -1
			for i in range(shown.size()):
				if not (g.gift_pick as Array).has(shown[i]):
					want = i
					break
			for st in range(shown.size()):
				if int(g.gift_cursor) == want or not g.giving():
					break
				var dir := 1 if want > int(g.gift_cursor) else -1
				if pad:
					await _btn(JOY_BUTTON_DPAD_RIGHT if dir > 0 else JOY_BUTTON_DPAD_LEFT)
				else:
					await _key(KEY_RIGHT if dir > 0 else KEY_LEFT)
				await _wait(rng.randf_range(0.08, 0.14))
			await _accept_key()
			await _wait(rng.randf_range(0.15, 0.25))
		if g.giving():
			if pad:
				await _btn(JOY_BUTTON_Y)
			else:
				await _key(KEY_G)
		note += " | recovered: %s" % ("sent" if g.gift_sent else "NOT sent")
	var rec := {"round": _swap_round, "dur": _t() - start, "keys": _keys_turn, "need": need, "gave": _names(g.gift_pick),
		"window": left0, "note": note}
	swaps_log.append(rec)
	print("[human-swap] r%d gave %s in %.1f s of %.0f s, %d keys %s" % [rec.round, rec.gave, rec.dur, left0, rec.keys, note])

func _diff(a: Array, b: Array) -> Array:
	return a.filter(func(c: int) -> bool: return not b.has(c))

func _names(cards: Array) -> String:
	return " ".join(PackedStringArray(cards.map(func(c: int) -> String: return PresCards.card_name(c))))

# --- Between rounds ------------------------------------------------------------------------

func _do_round_end() -> void:
	_ready_round = int(g.round_no)
	var left0: float = g.phase_left
	await _wait(0.6)
	_shot("round_end")
	await _wait(rng.randf_range(2.0, 3.8))
	if int(g.phase) != ROUND_END:
		if verbose:
			print("[human] round end screen gone before I pressed accept (%.1f s window)" % left0)
		return
	var t := _t()
	await _accept_key()
	var w := 0.0
	while int(g.phase) == ROUND_END and w < 2.0:
		await get_tree().process_frame
		w += get_process_delta_time()
	if int(g.phase) == ROUND_END:
		_anom("round end: accept did not move on (%.1f s later still on the round end screen)" % (_t() - t))

func _do_results() -> void:
	var rows: Array = (g.results as Array).duplicate()
	await _wait(1.0)
	await _shot("results")
	await _wait(2.0)
	await _shot("results")
	await _wait(rng.randf_range(0.5, 2.0))
	var m0: int = g.match_no
	await _accept_key()
	var w := 0.0
	while int(g.phase) == RESULTS and w < 3.0:
		await get_tree().process_frame
		w += get_process_delta_time()
	var rematch := "accept on results -> phase %d, match %d -> %d after %.1f s" % [g.phase, m0, g.match_no, w]
	if int(g.phase) == RESULTS:
		_anom("results: accept did not start a new match: " + rematch)
	_finish(rows, rematch)

func _pause_probe() -> void:
	_paused_probe_done = true
	await _pause_key()
	if not g.paused:
		_anom("pause key did not pause")
		return
	await _wait(0.8)
	_shot("pause")
	var focus := get_viewport().gui_get_focus_owner()
	var fname := str(focus.get("text")) if focus != null else "nothing"
	if pad:
		await _btn(JOY_BUTTON_B)
		await _wait(0.3)
		if g.paused:
			_anom("pause: pad B (back) does not close the pause menu; focus on %s" % fname)
	if g.paused:
		# Accept on the focused RESUME button.
		await _accept_key()
		await _wait(0.3)
	if g.paused:
		_anom("pause: accept on %s did not resume" % fname)
		await _pause_key()
	var after := get_viewport().gui_get_focus_owner()
	if after != null:
		_anom("pause: after resuming, focus is still on %s (arrows may go to it)" % str(after.get("text")))
	print("[human] pause probe: focus %s, resumed %s" % [fname, not g.paused])

# --- Screenshots and the end ---------------------------------------------------------------

func _shot(tag: String) -> void:
	if shots == "" or DisplayServer.get_name() == "headless" or _shot_flags.get(tag, 0) >= 2:
		return
	_shot_flags[tag] = _shot_flags.get(tag, 0) + 1
	await RenderingServer.frame_post_draw
	var path := "%s_%s_%d.png" % [shots, tag, _shot_flags[tag]]
	get_viewport().get_texture().get_image().save_png(path)
	print("[human] screenshot %s" % path)

func _finish(rows: Array = [], rematch := "") -> void:
	_done = true
	var n := turns.size()
	var keys := 0
	var dur := 0.0
	var worst := 0.0
	var plays := 0
	var passes := 0
	var nav := 0
	for t: Dictionary in turns:
		keys += int(t.keys)
		dur += float(t.dur)
		worst = maxf(worst, float(t.dur))
		if str(t.action) == "pass":
			passes += 1
		else:
			plays += 1
		if int(t.keys) > 1:
			nav += 1
	var places := PackedStringArray()
	var wait := 0.0
	var outw := 0.0
	var mine := 0.0
	var total := 0.0
	for r: Dictionary in rounds_log:
		places.append(str(r.place))
		wait += float(r.wait)
		outw += float(r.out_wait)
		mine += float(r.my_time)
		total += float(r.len)
	var standing := PackedStringArray()
	var my_rank := -1
	for i in range(rows.size()):
		var row: Array = rows[i]
		standing.append("%s%s %d" % [row[1], "" if bool(row[3]) else "(me)", int(row[4])])
		if int(row[0]) == Net.local_id:
			my_rank = i + 1
	print("[human-summary] input %s seats %d skill %d | rounds %d/%d places %s | match place %d of %d: %s | turns %d (plays %d passes %d, %d needed navigation) keys %d (%.2f per turn) | turn time avg %.2f s worst %.2f s of %.0f s | timeouts %d auto-passes %d | swaps %d (%s) | per round: %.1f s long, my turns %.1f s, waiting in play %.1f s, out and waiting %.1f s | stick flicks %s | anomalies %d | %s | game %.0f s wall %.0f s" % [
		"pad" if pad else "keys", g.seat_count(), PresConfig.skill, rounds_log.size(), int(g.rounds), ",".join(places),
		my_rank, rows.size(), ", ".join(standing), n, plays, passes, nav, keys, float(keys) / maxf(1, n),
		dur / maxf(1, n), worst, float(g.turn_total), my_timeouts, auto_passes, swaps_log.size(),
		"; ".join(PackedStringArray(swaps_log.map(func(s: Dictionary) -> String: return "%.1fs/%dk" % [s.dur, s.keys]))),
		total / maxf(1, rounds_log.size()), mine / maxf(1, rounds_log.size()), wait / maxf(1, rounds_log.size()),
		outw / maxf(1, rounds_log.size()), str(_stick_moves), anomalies.size(), rematch, _game_t, now() - t0])
	g.call("_quit_summary")
