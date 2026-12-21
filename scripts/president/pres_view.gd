class_name PresView
extends Control
## Everything Crownline draws: the felt table, a plate per seat (face, name,
## rank badge, cards left, turn clock, PASS bubbles), the pile in the middle,
## your hand along the bottom with the legal plays raised and the rest
## dimmed, the PLAY / PASS buttons, flying cards (deals, plays, the swaps
## shown face-up mid-table with a caption), callouts, the round's finishing
## order and the match podium. Mouse input on the hand and the buttons.

const HAND_SCALE := 0.8
const PILE_SCALE := 0.78
const PILE_SPREAD := 52.0
const PLATE_R := 25.0
const FEED_LIFE := 12.0
const GIFT_QUIPS_LOW := ["How generous.", "Truly magnanimous.", "Leftovers, with love.", "Don't spend it all at once."]
const GIFT_QUIPS_MID := ["Fair enough.", "Could be worse.", "A modest gesture."]
const GIFT_QUIPS_HIGH := ["Wait… a real card?!", "A rare act of mercy.", "Going soft, are we?"]
const TAX_QUIPS_TWO := ["There go the twos.", "Hand over the good stuff.", "Taxes are due!"]
const TAX_QUIPS := ["Slim pickings.", "The best of a bad hand.", "Pay up."]

var game: Node
var _t := 0.0
var _rng := RandomNumberGenerator.new()
## Pile entries: {seat, cards, land, rot, off}
var pile: Array = []
## Flying cards: {cards, face, from, to, mid, born, dur, hold, rot0, rot1, s0, s1, arc, caption, sub, col}
var flyers: Array = []
var _sweeps: Array = []
## Callouts: [text, sub, color, born, life, size]
var _callouts: Array = []
var _feed: Array = []
var _hint := ""
var _hint_born := -10.0
## Seat -> [text, born]
var _bubbles := {}
## Seat -> [mood, until]
var _moods := {}
## Card -> born: freshly received (taxes, gifts).
var _new_cards := {}
var _deal_born := -10.0
## When the next swap showcase may start (they queue).
var _show_free := 0.0
var _deal_step := 0.03
var _shake := 0.0
var _sel_shake := -10.0
var _hover_card := Vector2i(-1, -1)
var _hover_btn := ""
var _hand_hits: Array = []
var _buttons := {}
var _results: Array = []
var _results_born := 0.0
var _round_born := -10.0
var _last_tick := -1
var _heavy: Font
var _bold: Font

func _ready() -> void:
	_rng.randomize()
	_heavy = UiTheme.display_font()
	_bold = UiTheme.bold_font()
	mouse_filter = Control.MOUSE_FILTER_STOP

func _process(delta: float) -> void:
	_t += delta
	_shake = maxf(0.0, _shake - delta * 3.0)
	_tick_sound()
	queue_redraw()

# --- Layout -------------------------------------------------------------------------------

func center() -> Vector2:
	return Vector2(size.x * 0.5, size.y * 0.405)

func radii() -> Vector2:
	return Vector2(minf(size.x * 0.37, 560.0), size.y * 0.255)

func pile_center() -> Vector2:
	return center() + Vector2(0, -6)

func rel(seat: int) -> int:
	var n: int = maxi(1, game.seat_count())
	var me: int = game.my_seat if game.my_seat >= 0 else 0
	return posmod(seat - me, n)

## Where a seat's plate sits (yours: left of your hand).
func seat_pos(seat: int) -> Vector2:
	var n: int = maxi(1, game.seat_count())
	var ri := rel(seat)
	if ri == 0 and game.my_seat >= 0:
		return Vector2(78, size.y - 112)
	var a := PI * 0.5 + ri * TAU / n
	var c := center()
	var r := radii()
	return c + Vector2(cos(a) * (r.x + 6.0), sin(a) * (r.y + 4.0))

func hand_y() -> float:
	return size.y - 82.0

## Positions of the hand's cards: [[pos, gi, ci, card], ...].
func hand_layout() -> Array:
	var gs: Array = game.groups()
	var out: Array = []
	var count := 0
	for g: Array in gs:
		count += (g[1] as Array).size()
	if count == 0:
		return out
	# Sets overlap to show their corner index; the set under the cursor fans
	# out a little so the cards you are about to play are fully seen.
	var inner := 34.0
	var wide := 50.0
	var gap := 60.0
	var cur: int = -1 if game.giving() else game.cursor
	var avail := size.x - 450.0
	var width := (gs.size() - 1) * gap
	for gi in range(gs.size()):
		width += ((gs[gi][1] as Array).size() - 1) * (wide if gi == cur else inner)
	# Spare room (wide screens, small hands): first pull the sets apart until
	# they no longer overlap, then loosen the cards inside a set.
	var n_gap := gs.size() - 1
	var n_inner := 0
	for gi in range(gs.size()):
		if gi != cur:
			n_inner += (gs[gi][1] as Array).size() - 1
	if width < avail and n_gap > 0:
		var add := minf(PresArt.W * HAND_SCALE + 14.0 - gap, (avail - width) / n_gap)
		gap += add
		width += add * n_gap
	if width < avail and n_inner > 0:
		var add := minf(12.0, (avail - width) / n_inner)
		inner += add
		width += add * n_inner
	if width > avail:
		var k := avail / width
		inner *= k
		wide *= k
		gap *= k
		width = avail
	var x := size.x * 0.5 - width * 0.5 - 35.0
	for gi in range(gs.size()):
		var cards: Array = gs[gi][1]
		for ci in range(cards.size()):
			out.append([Vector2(x, hand_y()), gi, ci, int(cards[ci])])
			if ci < cards.size() - 1:
				x += wide if gi == cur else inner
		x += gap
	return out

# --- Events -------------------------------------------------------------------------------

func event(kind: int, seat: int, cards: Array, arg: int) -> void:
	var nm: String = game.seat_name(seat) if seat >= 0 else ""
	var col: Color = game.seat_color(seat) if seat >= 0 else UiTheme.TEXT
	match kind:
		PresRound.Ev.PLAY:
			_on_play(seat, cards, arg)
		PresRound.Ev.PASS:
			_bubbles[seat] = ["PASS", _t]
			Audio.flat("pres_knock", -9.0, 0.08)
			_feed_pass("You" if seat == game.my_seat else nm)
		PresRound.Ev.CLEAR:
			_sweep(seat)
			if _hint.begins_with("Nothing in your hand"):
				_hint_born = -10.0  # "passed for you" was about the trick that just ended
			if seat == game.my_seat:
				callout("YOUR LEAD", "play anything", PresArt.GOLD, 1.2, 34)
		PresRound.Ev.OUT:
			_mood(seat, 2, 3.0)
			if seat == game.my_seat:
				var pts: String = "+%d points" % PresRound.ROLE_POINTS[PresRound.role_for(arg - 1, game.seat_count())] if arg >= 1 else ""
				if arg == 1:
					callout("YOU WIN THE ROUND!", "out first: you're the next PRESIDENT  ·  " + pts, PresArt.GOLD, 3.0, 50, 1)
					_shake = 0.6
					_confetti_born = _t
				else:
					callout("YOU'RE OUT %s!" % _place(arg).to_upper(), pts + " this round", PresArt.GOLD, 2.6, 46)
				Audio.flat("pres_fanfare" if arg == 1 else "pres_out", -3.0)
				feed("You went out %s" % _place(arg), col)
				return
			if arg == 1:
				callout("%s WINS THE ROUND" % nm.to_upper(), "out first: the next PRESIDENT", PresArt.GOLD, 2.4, 46)
				Audio.flat("pres_fanfare", -3.0)
				_shake = 0.6
			else:
				callout("%s is out" % nm, _place(arg), col, 1.6, 30)
				Audio.flat("pres_out", -5.0)
			feed("%s went out %s" % [nm, _place(arg)], col)
		PresRound.Ev.DETHRONE:
			_fallen = seat
			_mood(seat, -2, 6.0)
			_callouts.clear()
			var you: bool = seat == game.my_seat
			callout("YOU'RE DETHRONED!" if you else "%s IS DETHRONED!" % nm.to_upper(),
				"someone else went out first: down to SCUM", PresArt.ROLE_COLORS[4], 3.0, 44)
			_bubbles[seat] = ["DETHRONED", _t]
			feed("%s dethroned: drops %s" % ["You're" if you else nm + " is", PresCards.list_text(cards) if cards.size() <= 4 else "%d cards" % cards.size()], col)
			Audio.flat("pres_slam", -1.0)
			Audio.flat("pres_wahwah", -2.0)
			_shake = 1.0
			for i in range(cards.size()):
				var spill := seat_pos(seat).lerp(center(), 0.3) + Vector2(_rng.randf_range(-70, 70), _rng.randf_range(-30, 40))
				_fly([cards[i]], true, _launch_from(seat), spill, 0.45, i * 0.05, 0.3, 0.4, Vector2.ZERO, 1.2, _rng.randf_range(-1.2, 1.2))
		PresRound.Ev.REVOLUTION:
			var rev_on := arg != 0
			callout("REVOLUTION!" if rev_on else "COUNTER-REVOLUTION!",
				"3 is now HIGH, 2 is LOW" if rev_on else "2 is HIGH again", UiTheme.ACCENT if rev_on else PresArt.GOLD, 2.4, 44, 1)
			feed("%s triggered %s!" % ["You" if seat == game.my_seat else nm, "REVOLUTION (3 high)" if rev_on else "COUNTER-REVOLUTION (2 high)"], UiTheme.ACCENT if rev_on else PresArt.GOLD)
			Audio.flat("pres_slam", 0.0)
			_shake = 1.0
		PresRound.Ev.LAST:
			if _fallen >= 0:
				# The dethroned President is the Scum; the last one holding cards is not.
				feed("%s finishes %s" % ["You" if seat == game.my_seat else nm, _place(arg)], col)
				return
			_mood(seat, -2, 4.0)
			_callouts.clear()  # the Scum headline has the stage to itself
			callout("YOU'RE THE SCUM" if seat == game.my_seat else "%s IS THE SCUM" % nm.to_upper(), "stuck with %s" % PresCards.list_text(cards) if not cards.is_empty() else "", PresArt.ROLE_COLORS[4], 2.6, 42)
			Audio.flat("pres_wahwah", -3.0)
			if not cards.is_empty():
				_fly(cards, true, seat_pos(seat), pile_center() + Vector2(0, -20), 0.5, 0.0, 1.0, 0.9, Vector2.ZERO, 1.6)
		PresRound.Ev.LEAD:
			feed("You lead" if seat == game.my_seat else "%s leads" % nm, col)
		PresServer.EV_TAX:
			var two := false
			for c in cards:
				two = two or PresCards.rank(int(c)) >= PresCards.ACE
			var quip: String = (TAX_QUIPS_TWO if two else TAX_QUIPS)[_rng.randi_range(0, (TAX_QUIPS_TWO if two else TAX_QUIPS).size() - 1)]
			_showcase(seat, arg, cards, "TAXES!", "%s hands %s %s.  %s" % [nm, game.seat_name(arg), PresCards.list_text(cards), quip], TAX_COL)
			_mood(seat, -2, 3.0)
			_mood(arg, 2, 3.0)
			Audio.flat("pres_cash", -4.0)
			feed("%s gave %s %s" % ["You" if seat == game.my_seat else nm, "you" if arg == game.my_seat else game.seat_name(arg), PresCards.list_text(cards)], col,
				"%s → %s: %s" % ["You" if seat == game.my_seat else nm, "you" if arg == game.my_seat else game.seat_name(arg), _ranks(cards)])
		PresServer.EV_GIFT:
			var top := 0
			for c in cards:
				top = maxi(top, PresCards.rank(int(c)))
			var list: Array = GIFT_QUIPS_LOW if top <= 2 else (GIFT_QUIPS_HIGH if top >= 9 else GIFT_QUIPS_MID)
			_showcase(seat, arg, cards, "A GIFT", "%s gives back %s.  %s" % [nm, PresCards.list_text(cards), list[_rng.randi_range(0, list.size() - 1)]], PresArt.GOLD)
			Audio.flat("pres_gift", -5.0)
			feed("%s gave %s back %s" % ["You" if seat == game.my_seat else nm, "you" if arg == game.my_seat else game.seat_name(arg), PresCards.list_text(cards)], col,
				"%s → %s: %s back" % ["You" if seat == game.my_seat else nm, "you" if arg == game.my_seat else game.seat_name(arg), _ranks(cards)])
		PresServer.EV_TIMEOUT:
			_bubbles[seat] = ["TIME!", _t]
			feed("%s ran out of time" % nm, UiTheme.ACCENT)
			Audio.flat("pres_buzz", -6.0)
		PresServer.EV_AUTO:
			_bubbles[seat] = ["can't beat", _t]
			if seat == game.my_seat:
				flash_hint("Nothing in your hand beats that: passed for you")
				feed("You: can't beat it", Color(1, 1, 1, 0.55))
		PresServer.EV_DEAL:
			_fallen = -1
			if arg <= 1:
				_feed.clear()  # a new match: the last one's log goes
			pile.clear()
			_bubbles.clear()
			_new_cards.clear()
			_deal_born = _t
			_deal_step = 0.026
			var n: int = maxi(1, game.seat_count())
			for k in range(52):
				var s := k % n
				_fly([0], false, pile_center(), seat_pos(s) + Vector2(38, -8) if rel(s) != 0 or game.my_seat < 0 else Vector2(size.x * 0.5, hand_y()),
					0.28, k * _deal_step, 0.25, 0.3, Vector2.ZERO, 0.0, _rng.randf_range(-1.0, 1.0))
			callout("ROUND %d" % arg, "of %d" % game.rounds, UiTheme.TEXT, 1.6, 52)
			Audio.flat("pres_deal", -4.0)
		PresServer.EV_TAKEOVER:
			feed("%s takes seat %d" % [nm, seat + 1] if arg == 0 else "A bot keeps %s's seat warm" % nm, col)

## Cards as rank letters: "Q Q", "3 8".
func _ranks(cards: Array) -> String:
	var sorted := cards.duplicate()
	sorted.sort()
	return " ".join(PackedStringArray(sorted.map(func(c): return PresCards.RANK_NAMES[PresCards.rank(int(c))])))

func _place(p: int) -> String:
	match p:
		1: return "1st"
		2: return "2nd"
		3: return "3rd"
	return "%dth" % p

## Where a seat's cards start their flight: off the edge of its plate,
## toward the pile, so they never cover the player's face or name.
func _launch_from(seat: int) -> Vector2:
	var p := seat_pos(seat)
	return p + (pile_center() - p).normalized() * (PLATE_R + 46.0)

func _on_play(seat: int, cards: Array, left: int) -> void:
	if cards.is_empty():
		return
	_bubbles.erase(seat)
	var r := PresCards.rank(int(cards[0]))
	var entry := {"seat": seat, "cards": cards, "land": _t + 0.28, "rot": _rng.randf_range(-0.12, 0.12),
		"off": Vector2(_rng.randf_range(-16, 16), _rng.randf_range(-10, 10))}
	if seat == game.my_seat and _mine_launched(cards):
		# Land where (and when) the cards already flying from the hand arrive.
		entry.land = maxf(_t, _launch_land)
		entry.off = _launch_off
		entry.rot = _launch_rot
	else:
		_fly(cards, true, _launch_from(seat), pile_center() + entry.off, 0.28, 0.0, 0.5, PILE_SCALE, Vector2.ZERO, 0.0, entry.rot)
	pile.append(entry)
	while pile.size() > 6:
		pile.pop_front()
	var nm: String = game.seat_name(seat)
	var col: Color = game.seat_color(seat)
	feed("%s: %s" % ["You" if seat == game.my_seat else nm, PresCards.play_text(cards)], col, "%s: %s" % ["You" if seat == game.my_seat else nm, _ranks(cards)])
	if r == PresCards.TWO:
		Audio.flat("pres_slam", -2.0, 0.04)
		_shake = maxf(_shake, 0.5 + 0.2 * cards.size())
		_mood(seat, 2, 1.8)
	else:
		Audio.flat("pres_play", -4.0 + cards.size(), 0.06, 1.0 - 0.03 * cards.size())
	if cards.size() == 4:
		callout("FOUR %s!" % PresCards.RANK_PLURAL[r].to_upper(), "%s drops a bomb" % nm, col, 2.0, 46)
		_shake = 1.0
		Audio.flat("pres_slam", 0.0)
	elif cards.size() == 3 and r >= 9:
		callout("THREE %s" % PresCards.RANK_PLURAL[r].to_upper(), "", col, 1.4, 34)
	if left == 1:
		_bubbles[seat] = ["LAST CARD!", _t]
		Audio.flat("pres_alarm", -6.0)

var _launched: Array = []
## The seat dethroned this round (-1: none).
var _fallen := -1
## The TAXES! caption: a warm orange that reads on the felt (the Scum's
## olive did not).
const TAX_COL := Color("#ff9a5c")
## Widest a callout's text may be: it sits between the top seats' plates.
const CALLOUT_W := 400.0
var _launch_land := 0.0
var _launch_off := Vector2.ZERO
var _launch_rot := 0.0

## Your own play leaves the hand at once (before the host answers).
func launch_mine(cards: Array) -> void:
	var lay := hand_layout()
	var off := Vector2(_rng.randf_range(-12, 12), _rng.randf_range(-8, 8))
	var rot := _rng.randf_range(-0.1, 0.1)
	for i in range(cards.size()):
		var from := Vector2(size.x * 0.5, hand_y())
		for e: Array in lay:
			if int(e[3]) == int(cards[i]):
				from = e[0]
		var to := pile_center() + off + Vector2((i - (cards.size() - 1) * 0.5) * PILE_SPREAD * PILE_SCALE, 0).rotated(rot)
		_fly([cards[i]], true, from, to, 0.22, 0.0, HAND_SCALE, PILE_SCALE, Vector2.ZERO, 0.0, rot, 0.4)
	_launched = cards.duplicate()
	_launch_land = _t + 0.22
	_launch_off = off
	_launch_rot = rot
	Audio.flat("pres_swoosh", -10.0, 0.1)

func _mine_launched(cards: Array) -> bool:
	var ok := _launched.size() == cards.size()
	for c in cards:
		ok = ok and _launched.has(c)
	if ok:
		_launched.clear()
	return ok

## The trick is won: the pile slides to the next leader.
func _sweep(leader: int) -> void:
	var to := seat_pos(leader)
	for e: Dictionary in pile:
		_sweeps.append({"cards": e.cards, "from": pile_center() + e.off, "to": to, "born": _t, "rot": e.rot})
	pile.clear()
	Audio.flat("pres_sweep", -7.0)

## Cards shown face-up mid-table, then sent on to the receiver.
func _showcase(from_seat: int, to_seat: int, cards: Array, caption: String, sub: String, col: Color) -> void:
	var mid := pile_center() + Vector2(0, -36)
	var src := _launch_from(from_seat) if rel(from_seat) != 0 or game.my_seat < 0 else Vector2(size.x * 0.5, hand_y())
	var dst := _launch_from(to_seat) if rel(to_seat) != 0 or game.my_seat < 0 else Vector2(size.x * 0.5, hand_y())
	var delay := maxf(0.0, _show_free - _t)
	var f := _fly(cards, true, src, dst, PresServer.SHOW_EACH - 0.1, delay, 0.4, 0.5, mid, 0.0)
	_show_free = _t + delay + PresServer.SHOW_EACH
	f.mid_scale = 1.15
	f.top = true
	f.caption = caption
	f.sub = sub
	f.col = col

func _fly(cards: Array, face: bool, from: Vector2, to: Vector2, dur: float, delay: float, s0: float, s1: float,
		mid: Vector2, hold: float, rot := 0.0, arc := 0.25) -> Dictionary:
	var f := {"cards": cards, "face": face, "from": from, "to": to, "mid": mid, "born": _t + delay, "dur": dur,
		"hold": hold, "rot0": _rng.randf_range(-0.5, 0.5), "rot1": rot, "s0": s0, "s1": s1, "arc": arc,
		"caption": "", "sub": "", "col": Color.WHITE, "mid_scale": 1.0, "top": false}
	flyers.append(f)
	return f

## prio: a live callout with a higher prio stays up over newer ones (your
## round win is not pushed off by the next "X is out").
func callout(text: String, sub: String, col: Color, life := 1.8, size_px := 40, prio := 0) -> void:
	_callouts.append([text, sub, col, _t, life, size_px, prio])
	while _callouts.size() > 3:
		_callouts.pop_front()

## short: the same line in fewer letters ("Wanda: Q Q"), for when the play
## log is squeezed between seats.
func feed(text: String, col: Color, short := "") -> void:
	_feed.append([text, col, _t, [], short])
	while _feed.size() > 7:
		_feed.pop_front()

## Passes share one grey line until someone plays.
func _feed_pass(who: String) -> void:
	if not _feed.is_empty() and not (_feed[-1][3] as Array).is_empty():
		var names: Array = _feed[-1][3]
		names.append(who)
		_feed[-1][0] = "%s passed" % ", ".join(PackedStringArray(names))
		_feed[-1][2] = _t
		return
	feed("%s passed" % who, Color(1, 1, 1, 0.55))
	_feed[-1][3] = [who]

func flash_hint(text: String) -> void:
	_hint = text
	_hint_born = _t

func shake_selection() -> void:
	_sel_shake = _t

func taunt(seat: int, text: String) -> void:
	_bubbles[seat] = [text, _t]
	Audio.flat("pres_taunt", -8.0, 0.15)

func _mood(seat: int, mood: int, secs: float) -> void:
	_moods[seat] = [mood, _t + secs]

func hand_changed(old: Array, now: Array, why: int) -> void:
	if why == PresServer.HAND_DEAL:
		return
	if why == PresServer.HAND_TAX or why == PresServer.HAND_GIFT:
		for c in now:
			if not old.has(c):
				_new_cards[c] = _t + 0.9
	if why == PresServer.HAND_SYNC and not game.pending.is_empty():
		_launched.clear()

## A client that joins mid-trick: the pile from the table state.
func sync_pile() -> void:
	pile.clear()
	for p: Array in game.table.get("pile", []):
		pile.append({"seat": int(p[0]), "cards": Array(p[1]), "land": _t, "rot": _rng.randf_range(-0.1, 0.1),
			"off": Vector2(_rng.randf_range(-14, 14), _rng.randf_range(-8, 8))})

func round_over() -> void:
	_round_born = _t
	for e: Dictionary in pile:
		e.land = _t + 2.0  # keep it in view: hidden by the next deal


func phase_changed(_old: int, now: int) -> void:
	if now == PresServer.Phase.PLAY:
		_bubbles.clear()
	if now == PresServer.Phase.WARMUP:
		_results = []

func show_results(rows: Array) -> void:
	_results = rows
	_results_born = _t
	pile.clear()
	flyers.clear()
	_callouts.clear()
	var mine := not rows.is_empty() and int(rows[0][0]) == Net.local_id
	Audio.flat("pres_match_win" if mine else "pres_round_end", -2.0)
	if mine:
		_confetti_born = _t
		Audio.flat("pres_fanfare", -4.0)
		PresConfig.matches_won += 1
		PresConfig.save()

func _tick_sound() -> void:
	if not game.is_my_turn():
		_last_tick = -1
		return
	var left: float = game.turn_left
	var s := int(ceil(left))
	if left > 0.0 and left <= 5.0 and s != _last_tick:
		_last_tick = s
		Audio.flat("pres_timer", -8.0 + (5 - s) * 1.0, 0.0, 1.0 + (5 - s) * 0.05)

# --- Mouse ----------------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	var mm := event as InputEventMouseMotion
	if mm != null:
		_hover_card = _card_at(mm.position)
		_hover_btn = _button_at(mm.position)
		return
	var mb := event as InputEventMouseButton
	if mb == null or not mb.pressed:
		return
	if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
		game.change_count(1)
		accept_event()
		return
	if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		game.change_count(-1)
		accept_event()
		return
	if mb.button_index == MOUSE_BUTTON_RIGHT:
		var hit := _card_at(mb.position)
		if hit.x >= 0 and hit.x == game.cursor:
			game.change_count(-1)
		accept_event()
		return
	if mb.button_index != MOUSE_BUTTON_LEFT:
		return
	accept_event()
	var btn := _button_at(mb.position)
	match btn:
		"play":
			game.play_selection()
			return
		"pass":
			game.pass_turn()
			return
		"give":
			game.send_gift()
			return
		"ready":
			game.send_ready()
			return
		"more":
			game.change_count(1)
			return
		"less":
			game.change_count(-1)
			return
	var hit := _card_at(mb.position)
	if hit.x >= 0:
		game.click_card(hit.x, hit.y, mb.double_click)

func _card_at(p: Vector2) -> Vector2i:
	for i in range(_hand_hits.size() - 1, -1, -1):
		var h: Array = _hand_hits[i]
		if (h[0] as Rect2).has_point(p):
			return Vector2i(int(h[1]), int(h[2]))
	return Vector2i(-1, -1)

func _button_at(p: Vector2) -> String:
	for k: String in _buttons:
		if (_buttons[k] as Rect2).has_point(p):
			return k
	return ""

# --- Drawing --------------------------------------------------------------------------------

func _text(t: String, at: Vector2, size_px: int, col: Color, heavy := false, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0, outline := 5) -> void:
	var f: Font = _heavy if heavy else _bold
	if outline > 0:
		draw_string_outline(f, at, t, align, width, size_px, outline, Color(0, 0, 0, 0.7 * col.a))
	draw_string(f, at, t, align, width, size_px, col)

func _panel(r: Rect2, alpha := 0.78, edge := Color(1, 1, 1, 0.1)) -> void:
	draw_style_box(UiTheme.box(Color(0.05, 0.06, 0.085, alpha), edge, 10, 1, 0), r)

func _draw() -> void:
	if game == null:
		return
	_buttons.clear()
	var off := Vector2(randf_range(-1, 1), randf_range(-1, 1)) * _shake * 6.0 * Settings.shake_strength
	draw_rect(Rect2(Vector2.ZERO, size), Color("#0b0d14"))
	_draw_room()
	draw_set_transform(off, 0.0, Vector2.ONE)
	PresArt.table(self, center(), radii(), _t)
	draw_set_transform_matrix(Transform2D.IDENTITY)
	_draw_pile()
	_draw_flyers(false)
	for s in range(game.seat_count()):
		_draw_plate(s)
	_draw_flyers(true)
	_draw_hand()
	_draw_controls()
	_draw_top()
	_draw_feed()
	_draw_bubbles()
	_draw_swap_banner()
	_draw_callouts()
	match game.phase:
		PresServer.Phase.WARMUP:
			_draw_warmup()
		PresServer.Phase.ROUND_END:
			_draw_round_end()
		PresServer.Phase.RESULTS:
			_draw_results()
	_draw_confetti()

## A dim room: wallpaper stripes and a lamp cone over the table.
func _draw_room() -> void:
	var step := 64.0
	for i in range(int(size.x / step) + 1):
		draw_rect(Rect2(i * step, 0, step * 0.5, size.y), Color(1, 1, 1, 0.012))
	var c := center()
	for k in range(10):
		var rr := radii() * (1.9 - k * 0.09)
		PresArt._oval(self, c, rr, Color(1.0, 0.86, 0.55, 0.012))

func _draw_top() -> void:
	var r := Rect2(16, 14, 236, 66)
	_panel(r)
	_text("CROWNLINE", Vector2(30, 40), 20, PresArt.GOLD, true)
	var sub := "WARM-UP" if game.phase == PresServer.Phase.WARMUP else "ROUND %d / %d" % [maxi(1, game.round_no), game.rounds]
	_text(sub, Vector2(30, 64), 14, UiTheme.MUTED)
	if game.is_reversed():
		var rv := Rect2(146, 48, 96, 22)
		draw_style_box(UiTheme.box(Color(UiTheme.ACCENT, 0.25), UiTheme.ACCENT, 6, 1, 0), rv)
		_text("REVOLUTION", rv.position + Vector2(0, 16), 11, UiTheme.ACCENT, true, HORIZONTAL_ALIGNMENT_CENTER, rv.size.x, 0)
	# Compact remaining high-cards indicator (2s & Aces, or 3s & 4s in Revolution).
	if game.phase in [PresServer.Phase.PLAY, PresServer.Phase.SWAP]:
		var gone: PackedInt32Array = game.table.get("gone", PackedInt32Array())
		if gone.size() >= PresCards.RANKS:
			var rev: bool = game.is_reversed()
			var hi1 := 0 if rev else PresCards.TWO
			var hi2 := 1 if rev else PresCards.ACE
			var left1 := maxi(0, 4 - int(gone[hi1]))
			var left2 := maxi(0, 4 - int(gone[hi2]))
			var hr := Rect2(16, 86, 236, 30)
			_panel(hr, 0.72, Color(PresArt.GOLD, 0.35) if left1 > 0 else Color(1, 1, 1, 0.1))
			_text("LEFT", Vector2(26, 106), 11, UiTheme.MUTED, true, HORIZONTAL_ALIGNMENT_LEFT, -1, 0)
			var l1 := "%ss" % PresCards.RANK_NAMES[hi1]
			var l2 := "%ss" % PresCards.RANK_NAMES[hi2]
			_text(l1, Vector2(68, 106), 13, PresArt.GOLD if left1 > 0 else UiTheme.MUTED, true, HORIZONTAL_ALIGNMENT_LEFT, -1, 2)
			for i in range(4):
				draw_circle(Vector2(98 + i * 11, 101), 3.6, PresArt.GOLD if i < left1 else Color(1, 1, 1, 0.14))
			_text(l2, Vector2(152, 106), 13, Color("#c9d3e0") if left2 > 0 else UiTheme.MUTED, true, HORIZONTAL_ALIGNMENT_LEFT, -1, 2)
			for i in range(4):
				draw_circle(Vector2(182 + i * 11, 101), 3.6, Color("#c9d3e0") if i < left2 else Color(1, 1, 1, 0.14))
	# Scores, top right.
	var rows: Array = []
	for s in range(game.seat_count()):
		var info: Dictionary = game.info_at(s)
		rows.append([int(info.get("score", 0)), s])
	rows.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0] if a[0] != b[0] else a[1] < b[1])
	var sr := _score_rect()
	_panel(sr)
	_text("SCORE", Vector2(sr.position.x + 14, 34), 13, UiTheme.MUTED)
	for i in range(rows.size()):
		var s: int = rows[i][1]
		var y := 55.0 + i * 21.0
		var col: Color = game.seat_color(s)
		draw_circle(Vector2(sr.position.x + 20, y - 5), 5.0, col)
		_text("YOU" if s == game.my_seat else game.seat_name(s), Vector2(sr.position.x + 32, y), 14, UiTheme.TEXT if s != game.my_seat else PresArt.GOLD, false, HORIZONTAL_ALIGNMENT_LEFT, 120, 3)
		_text(str(rows[i][0]), Vector2(sr.position.x + 150, y), 15, UiTheme.TEXT, true, HORIZONTAL_ALIGNMENT_RIGHT, 46, 3)

## Where a seat's face, name, badge and speech bubble sit: the play log
## keeps out of it.
func _seat_zone(seat: int) -> Rect2:
	var p := seat_pos(seat)
	return Rect2(p.x - 56.0, p.y - PLATE_R - 46.0, 112.0, PLATE_R * 2.0 + 98.0)

## How wide a play-log line may be between y0 and y1 (top left, clear of
## the seats: at 6-8 seats the upper-left plates crowd it).
func _feed_room(y0: float, y1: float) -> float:
	var w := 330.0
	for s in range(game.seat_count()):
		if rel(s) == 0 and game.my_seat >= 0:
			continue
		var z := _seat_zone(s)
		if z.position.y < y1 and z.end.y > y0 and z.end.x > 12.0:
			w = minf(w, z.position.x - 12.0 - 14.0)
	return w

func _score_rect() -> Rect2:
	return Rect2(size.x - 226, 14, 210, 26.0 + game.seat_count() * 21.0)

func _draw_feed() -> void:
	var live: Array = []
	for e: Array in _feed:
		if _t - float(e[2]) <= FEED_LIFE:
			live.append(e)
	var start_y := 136.0 if game.phase in [PresServer.Phase.PLAY, PresServer.Phase.SWAP] else 102.0
	# Rows that have room beside the seats; the newest lines get them.
	var rows := 0
	while rows < live.size() and _feed_room(start_y + rows * 21.0 - 17.0, start_y + rows * 21.0 + 4.0) >= 80.0:
		rows += 1
	var y := start_y
	for e: Array in live.slice(live.size() - rows):
		var age := _t - float(e[2])
		var room := _feed_room(y - 17.0, y + 4.0)
		var a := clampf((FEED_LIFE - age) / 1.5, 0.0, 1.0)
		var text := str(e[0])
		var fs := 15
		var tw := _bold.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		if tw > room and e.size() > 4 and str(e[4]) != "":
			text = str(e[4])  # the short form reads better than a squeezed long one
			tw = _bold.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		while tw > room and fs > 12:
			fs -= 1
			tw = _bold.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		if tw > room and not (e[3] as Array).is_empty():
			text = "%d passed" % (e[3] as Array).size()
			tw = _bold.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		while tw > room and text.length() > 4:
			text = text.left(text.length() - 2) + "…"
			tw = _bold.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_style_box(UiTheme.box(Color(0.04, 0.05, 0.07, 0.62 * a), Color.TRANSPARENT, 6, 0, 0), Rect2(12, y - 16.0, tw + 16.0, 21.0))
		# Seat colours lightened a touch: dark greens and purples vanish on the room.
		var col: Color = (e[1] as Color).lerp(Color.WHITE, 0.25)
		_text(text, Vector2(20, y), fs, Color(col, (e[1] as Color).a * a), false, HORIZONTAL_ALIGNMENT_LEFT, -1, 4)
		y += 21.0

## The rank ladder, low to high: what beats the top card at a glance. Ranks
## at or under the top are faded, the ones that beat it lit; a green dot
## marks ranks you could play on it.
func _draw_ladder(at: Vector2, top: int) -> void:
	var step := 25.0
	var x0 := at.x - step * (PresCards.RANKS - 1) * 0.5
	var mine := PresCards.counts(game.hand)
	var rev: bool = game.is_reversed()
	var playable := false
	_text("low", Vector2(x0 - step - 22, at.y + 4), 11, Color(1, 1, 1, 0.35), false, HORIZONTAL_ALIGNMENT_CENTER, 40, 2)
	_text("high", Vector2(x0 + step * PresCards.RANKS - 18, at.y + 4), 11, Color(1, 1, 1, 0.35), false, HORIZONTAL_ALIGNMENT_CENTER, 40, 2)
	var top_s := PresRound.strength(top, rev) if top >= 0 else -1
	for i in range(PresCards.RANKS):
		var r := (PresCards.RANKS - 1 - i) if rev else i
		var x := x0 + i * step
		var beats := top < 0 or PresRound.strength(r, rev) > top_s
		var col := Color(1, 1, 1, 0.22)
		if r == top:
			col = Color(1, 1, 1, 0.75)
		elif beats and top >= 0:
			col = Color(PresArt.GOLD, 0.9)
		elif top < 0:
			col = Color(1, 1, 1, 0.5)
		if r == top:
			draw_style_box(UiTheme.box(Color(1, 1, 1, 0.12), Color(1, 1, 1, 0.4), 4, 1, 0), Rect2(x - 11, at.y - 13, 22, 22))
		_text(PresCards.RANK_NAMES[r], Vector2(x - 12, at.y + 4), 14, col, true, HORIZONTAL_ALIGNMENT_CENTER, 24, 2)
		if beats and mine[r] >= maxi(1, game.lead_count()):
			draw_circle(Vector2(x, at.y + 15), 3.2, Color("#7dff9a"))
			playable = true
	if playable:
		draw_circle(Vector2(x0 + step * PresCards.RANKS + 28, at.y - 1), 3.2, Color("#7dff9a"))
		_text("you can play", Vector2(x0 + step * PresCards.RANKS + 35, at.y + 4), 11, Color("#7dff9a", 0.8), false, HORIZONTAL_ALIGNMENT_LEFT, -1, 2)

func _draw_pile() -> void:
	var pc := pile_center()
	var lc: int = game.lead_count()
	if pile.is_empty() and game.phase == PresServer.Phase.PLAY:
		var turn := int(game.table.get("turn", -1))
		if turn >= 0 and _callouts.is_empty() and _sweeps.is_empty():
			# (not while the last trick's cards are still sweeping across it)
			var a := 0.35 + 0.15 * sin(_t * 3.0)
			_text("You lead" if turn == game.my_seat else "%s leads" % game.seat_name(turn), pc + Vector2(-200, 8), 22, Color(1, 1, 1, a), true, HORIZONTAL_ALIGNMENT_CENTER, 400)
	for i in range(pile.size()):
		var e: Dictionary = pile[i]
		if _t < float(e.land):
			continue
		var newest := i == pile.size() - 1
		var cards: Array = e.cards
		var dim := 0.0 if newest else 0.45
		var rot: float = e.rot
		var land_k := clampf((_t - float(e.land)) / 0.12, 0.0, 1.0)
		var sc := PILE_SCALE * (1.0 + 0.12 * (1.0 - land_k)) * (1.0 if newest else 0.9)
		for k in range(cards.size()):
			var p: Vector2 = pc + e.off + Vector2((k - (cards.size() - 1) * 0.5) * PILE_SPREAD * sc, 0).rotated(rot)
			PresArt.card(self, int(cards[k]), p, rot, sc, true, dim)
	if not pile.is_empty() and lc > 0:
		var top: Dictionary = pile[pile.size() - 1]
		var who := int(top.seat)
		var txt := "%s · %s" % ["You" if who == game.my_seat else game.seat_name(who), PresCards.play_text(top.cards)]
		_text(txt, pc + Vector2(-220, 104), 15, Color(1, 1, 1, 0.8), false, HORIZONTAL_ALIGNMENT_CENTER, 440, 4)
		var rev: bool = game.is_reversed()
		var top_r := 0 if rev else PresCards.TWO
		var need := "nothing beats a %s" % PresCards.RANK_NAMES[top_r] if game.lead_rank() == top_r else "beat it: %s %s than %s" % [PresCards.SET_WORDS[lc] if lc > 1 else "a single", "lower" if rev else "higher", PresCards.RANK_NAMES[game.lead_rank()]]
		_text(need, pc + Vector2(-220, 124), 13, Color(PresArt.GOLD, 0.75), false, HORIZONTAL_ALIGNMENT_CENTER, 440, 3)
	if game.phase == PresServer.Phase.PLAY and _sweeps.is_empty():
		# Hidden while a trick sweeps away: its dots would answer a trick
		# that is already over (and contradict "passed for you").
		_draw_ladder(pc + Vector2(0, 150), game.lead_rank() if lc > 0 else -1)
	# Sweeps.
	for i in range(_sweeps.size() - 1, -1, -1):
		var s: Dictionary = _sweeps[i]
		var k := (_t - float(s.born)) / 0.45
		if k >= 1.0:
			_sweeps.remove_at(i)
			continue
		var e := k * k
		var p: Vector2 = (s.from as Vector2).lerp(s.to, e)
		var cards: Array = s.cards
		for j in range(cards.size()):
			PresArt.card(self, int(cards[j]), p + Vector2(j * 10.0, 0), float(s.rot) + k * 1.5, PILE_SCALE * (1.0 - 0.7 * e), false, 0.0)

func _seat_mood(seat: int) -> int:
	var m: Array = _moods.get(seat, [])
	if not m.is_empty() and _t < float(m[1]):
		return int(m[0])
	return PresArt.mood_for(game.seat_role(seat))

func _draw_plate(seat: int) -> void:
	var p := seat_pos(seat)
	var mine: bool = seat == game.my_seat
	var info: Dictionary = game.info_at(seat)
	var col: Color = game.seat_color(seat)
	var role := int(info.get("role", -1))
	if seat == _fallen and game.phase == PresServer.Phase.PLAY:
		role = 4  # dethroned: the crown is already gone
	var sz: PackedInt32Array = game.sizes()
	var cards := sz[seat] if seat < sz.size() else 0
	var fin: PackedInt32Array = game.table.get("finished", PackedInt32Array())
	var place := fin.find(seat)
	var turn_seat := int(game.table.get("turn", -1))
	var playing: bool = game.phase == PresServer.Phase.PLAY
	var turn: bool = turn_seat == seat and playing
	var non_active: bool = playing and turn_seat >= 0 and not turn
	# Card backs fanned behind the face.
	if game.phase != PresServer.Phase.WARMUP and not mine:
		var shown := mini(cards, 8)
		for k in range(shown):
			var a := -0.5 + (k / maxf(1.0, shown - 1.0)) * 1.0 if shown > 1 else 0.0
			PresArt.card(self, 0, p + Vector2(34 + k * 3.0, -8).rotated(a * 0.2), a * 0.5, 0.26, false)
		if cards > 0:
			var cr := Rect2(p + Vector2(28, -2), Vector2(30, 20))
			draw_style_box(UiTheme.box(Color(0, 0, 0, 0.75), Color(1, 1, 1, 0.2) if cards > 2 else UiTheme.ACCENT, 6, 1, 0), cr)
			_text(str(cards), cr.position + Vector2(0, 16), 15, UiTheme.TEXT if cards > 2 else UiTheme.ACCENT, true, HORIZONTAL_ALIGNMENT_CENTER, 30, 0)
	# Animated active-turn spotlight & rotating seat-ring highlight + clock.
	if turn:
		var pulse := 0.5 + 0.5 * sin(_t * 6.0)
		draw_circle(p, PLATE_R + 24.0 + pulse * 4.0, Color(PresArt.GOLD, 0.07 + 0.04 * pulse))
		draw_circle(p, PLATE_R + 14.0 + pulse * 2.5, Color(PresArt.GOLD, 0.16 + 0.06 * pulse))
		var spin := _t * 1.8
		draw_arc(p, PLATE_R + 12.5, spin, spin + PI * 0.65, 24, Color(PresArt.GOLD, 0.65 + 0.2 * pulse), 2.2, true)
		draw_arc(p, PLATE_R + 12.5, spin + PI, spin + PI * 1.65, 24, Color(PresArt.GOLD, 0.65 + 0.2 * pulse), 2.2, true)
		var total: float = maxf(1.0, game.turn_total)
		var f: float = clampf(game.turn_left / total, 0.0, 1.0)
		var tc := Color("#5ee06a").lerp(UiTheme.ACCENT, 1.0 - f)
		draw_arc(p, PLATE_R + 7.0, -PI * 0.5, -PI * 0.5 + TAU * f, 40, tc, 4.0, true)
	var blink := 1.0 if fmod(_t + seat * 1.37, 4.1) < 0.12 else 0.0
	var talk := 0.0
	var b: Array = _bubbles.get(seat, [])
	if not b.is_empty() and _t - float(b[1]) < 0.6 and str(b[0]) in game.TAUNTS:
		talk = 0.5 + 0.5 * sin(_t * 30.0)
	var faded: bool = place >= 0 and playing
	var face_col := col.darkened(0.25) if faded else (col.darkened(0.12) if non_active else col)
	PresArt.face(self, p, PLATE_R, face_col, _seat_mood(seat), role, blink, talk)
	if place >= 0 and game.phase in [PresServer.Phase.PLAY, PresServer.Phase.ROUND_END]:
		var mr := Rect2(p + Vector2(-38, -22), Vector2(26, 20))
		draw_style_box(UiTheme.box(PresArt.GOLD.darkened(0.3) if place == 0 else Color(0.2, 0.22, 0.28), Color.TRANSPARENT, 6, 0, 0), mr)
		_text("#%d" % (place + 1), mr.position + Vector2(0, 15), 13, Color.WHITE, true, HORIZONTAL_ALIGNMENT_CENTER, 26, 0)
	var nm := str(info.get("name", "?"))
	if mine:
		nm = "YOU"
	var name_col := Color.WHITE if not mine else PresArt.GOLD
	if non_active:
		name_col.a = 0.72
	_text(nm, p + Vector2(-70, PLATE_R + 20), 15, name_col, true, HORIZONTAL_ALIGNMENT_CENTER, 140, 4)
	if role >= 0:
		PresArt.badge(self, p + Vector2(0, PLATE_R + 36), role, 0.9, 0.62 if non_active else 1.0)

func _draw_bubbles() -> void:
	for seat: int in _bubbles.keys():
		var b: Array = _bubbles[seat]
		var age := _t - float(b[1])
		var life := 2.2 if str(b[0]) != "PASS" else 99.0
		var passed: PackedInt32Array = game.table.get("passed", PackedInt32Array())
		if str(b[0]) == "PASS" and (seat >= passed.size() or passed[seat] == 0) and age > 0.6:
			_bubbles.erase(seat)
			continue
		if age > life:
			_bubbles.erase(seat)
			continue
		var p := seat_pos(seat) + Vector2(0, -PLATE_R - 30)
		var pop := minf(1.0, age / 0.12)
		var text := str(b[0])
		var w := _bold.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 22.0
		var col := Color("#f7f0e1") if text != "LAST CARD!" else UiTheme.ACCENT
		var a := clampf(life - age, 0.0, 1.0) if life < 50.0 else 0.92
		var tail := PackedVector2Array([p + Vector2(-6, 11), p + Vector2(6, 11), p + Vector2(0, 20)])
		if Rect2(p - Vector2(w * 0.5, 14), Vector2(w, 26)).intersects(_score_rect()):
			# Above, it would cover the scoreboard: sit beside the face, table side.
			var q := seat_pos(seat)
			var side := -1.0 if q.x > center().x else 1.0
			p = q + Vector2(side * (PLATE_R + 14.0 + w * 0.5), -PLATE_R + 2.0)
			var tip := q + Vector2(side * (PLATE_R + 4.0), -PLATE_R + 10.0)
			tail = PackedVector2Array([p + Vector2(-side * (w * 0.5 - 2.0), -4), p + Vector2(-side * (w * 0.5 - 2.0), 8), tip])
		elif seat_pos(seat).x < size.x * 0.3 and p.y < 300.0:
			# Upper-left seats: lean right, off the play log (the tail stays put).
			p.x += maxf(0.0, w * 0.5 - 22.0)
		var r := Rect2(p - Vector2(w * 0.5, 14) * pop, Vector2(w, 26) * pop)
		draw_style_box(UiTheme.box(Color(col, a), Color.TRANSPARENT, 12, 0, 0), r)
		draw_colored_polygon(tail, Color(col, a))
		if pop >= 1.0:
			draw_string(_bold, Vector2(r.position.x, p.y + 5), text, HORIZONTAL_ALIGNMENT_CENTER, w, 15, Color(0.1, 0.1, 0.14, a) if text != "LAST CARD!" else Color(1, 1, 1, a))

func _draw_flyers(top: bool) -> void:
	for i in range(flyers.size() - 1, -1, -1):
		var f: Dictionary = flyers[i]
		if bool(f.top) != top:
			continue
		var age := _t - float(f.born)
		if age < 0.0:
			continue
		var dur: float = f.dur
		if age >= dur:
			flyers.remove_at(i)
			continue
		var cards: Array = f.cards
		var p: Vector2
		var sc: float
		var rot: float
		var has_mid := (f.mid as Vector2) != Vector2.ZERO
		if has_mid:
			# In to the middle (18%), shown (64%), out to the receiver (18%).
			var k := age / dur
			if k < 0.18:
				var e := _ease(k / 0.18)
				p = (f.from as Vector2).lerp(f.mid, e)
				sc = lerpf(f.s0, f.mid_scale, e)
				rot = lerpf(f.rot0, 0.0, e)
			elif k < 0.82:
				p = (f.mid as Vector2) + Vector2(0, sin(age * 3.0) * 3.0)
				sc = float(f.mid_scale) * (1.0 + 0.03 * sin(age * 5.0))
				rot = 0.0
				_draw_caption(f, (k - 0.18) / 0.64)
			else:
				var e := _ease((k - 0.82) / 0.18)
				p = (f.mid as Vector2).lerp(f.to, e)
				sc = lerpf(f.mid_scale, f.s1, e)
				rot = lerpf(0.0, 0.4, e)
		else:
			var e := _ease(age / dur)
			p = (f.from as Vector2).lerp(f.to, e) + Vector2(0, -sin(e * PI) * 60.0 * float(f.arc))
			sc = lerpf(f.s0, f.s1, e)
			rot = lerpf(f.rot0, f.rot1, e)
		for k2 in range(cards.size()):
			var q := p + Vector2((k2 - (cards.size() - 1) * 0.5) * (66.0 if has_mid else PILE_SPREAD) * sc, 0).rotated(rot)
			PresArt.card(self, int(cards[k2]), q, rot, sc, bool(f.face), 0.0, Color.TRANSPARENT, 0.6)

func _draw_caption(f: Dictionary, k: float) -> void:
	var a := clampf(minf(k * 6.0, (1.0 - k) * 6.0), 0.0, 1.0)
	var mid: Vector2 = f.mid
	var col: Color = f.col
	# Under the cards (above them it covered the top seat's face and name),
	# on solid dark plates so it reads on the felt.
	var cy := mid.y + PresArt.H * float(f.mid_scale) * 0.5 + 10.0
	var tw := _heavy.get_string_size(str(f.caption), HORIZONTAL_ALIGNMENT_LEFT, -1, 34).x
	draw_style_box(UiTheme.box(Color(0.04, 0.05, 0.07, 0.97 * a), Color(col, 0.8 * a), 12, 3, 0),
		Rect2(size.x * 0.5 - tw * 0.5 - 22, cy, tw + 44, 46))
	_text(str(f.caption), Vector2(0, cy + 36), 34, Color(col, a), true, HORIZONTAL_ALIGNMENT_CENTER, size.x, 6)
	var sw := _bold.get_string_size(str(f.sub), HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
	if sw > 0.0:
		draw_style_box(UiTheme.box(Color(0.04, 0.05, 0.07, 0.95 * a), Color.TRANSPARENT, 10, 0, 0),
			Rect2(size.x * 0.5 - sw * 0.5 - 16, cy + 52, sw + 32, 28))
	_text(str(f.sub), Vector2(0, cy + 72), 17, Color(1, 1, 1, a), false, HORIZONTAL_ALIGNMENT_CENTER, size.x, 5)

static func _ease(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return 1.0 - pow(1.0 - x, 3.0)

var _hand_x := {}

func _draw_hand() -> void:
	_hand_hits.clear()
	var lay := hand_layout()
	if lay.is_empty():
		return
	var my_turn: bool = game.is_my_turn()
	var giving: bool = game.giving()
	var lc: int = game.lead_count()
	var gs: Array = game.groups()
	var sel: Array = game.selection()
	var shown: Array = game.shown_hand()
	var shake := 0.0
	if _t - _sel_shake < 0.3:
		shake = sin((_t - _sel_shake) * 60.0) * 6.0 * (1.0 - (_t - _sel_shake) / 0.3)
	var playable_phase: bool = game.phase in [PresServer.Phase.PLAY, PresServer.Phase.DEAL, PresServer.Phase.SWAP]
	for idx in range(lay.size()):
		var e: Array = lay[idx]
		var c := int(e[3])
		var gi := int(e[1])
		var appear := _deal_born + idx * _deal_step * maxf(1.0, game.seat_count()) + 0.25
		if _t < appear:
			continue
		var pos: Vector2 = e[0]
		# Slide (not jump) when the cursor's set fans out or cards leave.
		var hx: float = lerpf(float(_hand_x.get(c, pos.x)), pos.x, 0.3)
		_hand_x[c] = hx
		pos.x = hx
		var lift := 0.0
		var dim := 0.0
		var glow := Color.TRANSPARENT
		var legal_g: bool = gi < gs.size() and game.group_legal(gs[gi])
		if giving:
			var flat_i := shown.find(c)
			if game.gift_pick.has(c):
				lift = 30.0
				glow = PresArt.GOLD
			if flat_i == game.gift_cursor:
				lift += 10.0
				glow = Color.WHITE if glow.a == 0.0 else glow
		elif playable_phase and game.phase == PresServer.Phase.PLAY:
			if not legal_g and lc > 0:
				dim = 0.75 if my_turn else 0.35
			elif my_turn:
				lift = 12.0
			if sel.has(c):
				lift = 34.0 if my_turn else 18.0
				glow = PresArt.GOLD if my_turn and game.selection_legal() else Color(1, 1, 1, 0.55)
				pos.x += shake
			elif gi == game.cursor and not sel.has(c):
				lift = maxf(lift, 6.0)
		if _hover_card == Vector2i(gi, int(e[2])):
			lift += 6.0
		var born: float = _new_cards.get(c, -1.0)
		var swapping: bool = game.phase == PresServer.Phase.SWAP
		if born > 0.0 and (_t < born + 2.5 or swapping):
			var k := clampf((_t - born) / 0.3, 0.0, 1.0)
			if _t < born:
				continue
			# Just received: glows (all through the swap, so you can see what you got).
			var fade := 0.0 if swapping else clampf((_t - born - 1.5) / 1.0, 0.0, 1.0)
			if not game.gift_pick.has(c):
				glow = Color("#6fe3ff", 0.9 * (1.0 - fade))
			lift += 20.0 * (1.0 - k)
		pos.y -= lift
		var rot := (pos.x - size.x * 0.5) / size.x * 0.12
		PresArt.card(self, c, pos, rot, HAND_SCALE, true, dim, glow, lift / 40.0)
		var half := Vector2(PresArt.W, PresArt.H) * HAND_SCALE * 0.5
		_hand_hits.append([Rect2(pos - half, half * 2.0), gi, int(e[2])])
	# Count arrows over a leading selection of a set.
	if my_turn and lc == 0 and not sel.is_empty() and game.cursor < gs.size() and (gs[game.cursor][1] as Array).size() > 1:
		var x := 0.0
		var n := 0
		for e: Array in lay:
			if int(e[1]) == game.cursor:
				x += (e[0] as Vector2).x
				n += 1
		x /= maxf(1.0, n)
		var top := hand_y() - PresArt.H * HAND_SCALE * 0.5 - 52.0
		var up := Rect2(x - 30, top - 26, 28, 24)
		var dn := Rect2(x + 2, top - 26, 28, 24)
		for pair: Array in [["more", up, "▲"], ["less", dn, "▼"]]:
			var r: Rect2 = pair[1]
			draw_style_box(UiTheme.box(Color(0, 0, 0, 0.7), PresArt.GOLD if _hover_btn == pair[0] else Color(1, 1, 1, 0.2), 6, 1, 0), r)
			_text(pair[2], r.position + Vector2(0, 18), 14, Color.WHITE, false, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 0)
			_buttons[pair[0]] = r

func _button(key: String, r: Rect2, text: String, sub: String, col: Color, enabled := true) -> void:
	var hover := _hover_btn == key and enabled
	var bg := col.darkened(0.55) if enabled else Color(0.12, 0.13, 0.16)
	if hover:
		bg = col.darkened(0.3)
	draw_style_box(UiTheme.box(Color(bg, 0.95), col if enabled else Color(1, 1, 1, 0.1), 10, 2 if enabled else 1, 0), r)
	_text(text, Vector2(r.position.x, r.position.y + r.size.y * 0.5 + (2 if sub != "" else 8)), 20, Color.WHITE if enabled else UiTheme.MUTED, true, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 0)
	if sub != "":
		_text(sub, Vector2(r.position.x, r.position.y + r.size.y - 8), 11, Color(1, 1, 1, 0.65) if enabled else Color(1, 1, 1, 0.3), false, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 0)
	if enabled:
		_buttons[key] = r

func _draw_controls() -> void:
	var pad: bool = Pad.using_pad
	var x := size.x - 206.0
	if game.giving():
		var need: int = game.gift_need()
		var ok: bool = game.gift_pick.size() == need
		_button("give", Rect2(x, size.y - 150, 186, 60), "GIVE %d" % need, "A / Y" if pad else "ENTER / G", PresArt.GOLD, ok)
		if ok and game.gift_cursor < 0:
			_hint_line("Picked for you: %s gives them  ·  %s to change a pick  ·  blue glow = just received" % ["A" if pad else "ENTER", "D-pad ←/→" if pad else "←/→ or click"])
		else:
			_hint_line("Pick %d card%s to give back  ·  %s pick  ·  %s give  ·  blue glow = just received" % [need, "" if need == 1 else "s", "A" if pad else "ENTER / click", "Y" if pad else "G"])
		return
	if game.phase != PresServer.Phase.PLAY or game.my_seat < 0:
		return
	if game.hand.is_empty():
		var place: int = (game.table.get("finished", PackedInt32Array()) as PackedInt32Array).find(game.my_seat) + 1
		_panel(Rect2(x, size.y - 158, 186, 114), 0.6)
		var fell: bool = _fallen == game.my_seat
		_text("DETHRONED" if fell else "YOU'RE OUT", Vector2(x, size.y - 116), 22, PresArt.ROLE_COLORS[4] if fell else PresArt.GOLD, true, HORIZONTAL_ALIGNMENT_CENTER, 186, 0)
		_text("you finish last" if fell else ("%s place" % _place(place) if place > 0 else ""), Vector2(x, size.y - 90), 15, UiTheme.TEXT, false, HORIZONTAL_ALIGNMENT_CENTER, 186, 0)
		_text("bots finish it, fast ▸▸" if _bots_only() else "waiting for the rest…", Vector2(x, size.y - 66), 13, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, 186, 0)
		return
	var my_turn: bool = game.is_my_turn()
	var sel: Array = game.selection()
	var ok: bool = my_turn and game.selection_legal()
	var label := "PLAY"
	if not sel.is_empty() and game.selection_legal():
		var rn: String = PresCards.RANK_NAMES[PresCards.rank(int(sel[0]))]
		label = "PLAY FOUR %sS" % rn if sel.size() >= 4 else "PLAY " + " ".join(PackedStringArray(Array(sel).map(func(_c): return rn)))
	var turn_now := int(game.table.get("turn", -1))
	# Your turn already, held for the trick-clear pause: show the keys, not "wait".
	var sub := ("A" if pad else "ENTER / SPACE / click") if my_turn or turn_now == game.my_seat else "wait: %s turn" % _whose(turn_now)
	_button("play", Rect2(x, size.y - 158, 186, 60), label, sub, PresArt.GOLD, ok)
	var can_pass: bool = my_turn and game.lead_count() > 0
	_button("pass", Rect2(x, size.y - 90, 186, 46), "PASS", "X" if pad else "P / X / BACKSPACE", Color("#8e97a8"), can_pass)
	# Your clock.
	if my_turn:
		var f: float = clampf(game.turn_left / maxf(1.0, game.turn_total), 0.0, 1.0)
		var w := size.x - 520.0
		var r := Rect2(size.x * 0.5 - w * 0.5 - 20.0, size.y - 214, w, 8)
		draw_style_box(UiTheme.box(Color(0, 0, 0, 0.5), Color.TRANSPARENT, 4, 0, 0), r)
		var tc := Color("#5ee06a").lerp(UiTheme.ACCENT, 1.0 - f)
		draw_style_box(UiTheme.box(tc, Color.TRANSPARENT, 4, 0, 0), Rect2(r.position, Vector2(r.size.x * f, r.size.y)))
		var any: bool = game.any_legal()
		var msg := "YOUR TURN" if any else "Nothing beats that: passing…"
		if game.lead_count() == 0:
			msg = "YOUR LEAD: any single, pair, triple or four"
		_text(msg, Vector2(r.position.x, r.position.y - 8), 16, PresArt.GOLD if any else UiTheme.MUTED, true, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 4)
		_hint_line("%s choose  ·  %s how many  ·  %s next legal" % ["D-pad ←/→" if pad else "←/→ or click", "D-pad ↑/↓" if pad else "↑/↓ or wheel", "LB/RB" if pad else "TAB"])
	elif _t - _hint_born < 2.0:
		_hint_line(_hint)
	else:
		var turn := int(game.table.get("turn", -1))
		if turn >= 0:
			_hint_line("%s turn  ·  you may pick your next play while you wait  ·  1-6 taunt" % ("Your" if turn == game.my_seat else _whose(turn)))

## Only bots still hold cards (the host plays those out faster).
func _bots_only() -> bool:
	var sz: PackedInt32Array = game.sizes()
	for i in range(sz.size()):
		if sz[i] > 0 and not bool(game.info_at(i).get("bot", true)):
			return false
	return true

## "your" for my seat, else "Rosa's" (a bot driving my seat, or a hold
## between plays, can make it my seat's turn without my controls live).
func _whose(seat: int) -> String:
	return "your" if seat == game.my_seat else "%s's" % game.seat_name(seat)

func _hint_line(text: String) -> void:
	var t := text if _t - _hint_born >= 2.0 else _hint
	_text(t, Vector2(0, size.y - 12), 13, Color(1, 1, 1, 0.5), false, HORIZONTAL_ALIGNMENT_CENTER, size.x - 230, 3)

func _draw_swap_banner() -> void:
	if game.phase != PresServer.Phase.SWAP:
		return
	var step := int(game.table.get("swap_step", 0))
	if step != 1:
		return
	var y := center().y + radii().y * 0.74
	var lines := PackedStringArray()
	for s: Array in game.table.get("swaps", []):
		var high := int(s[1])
		var low := int(s[0])
		if not (s[4] as PackedInt32Array).is_empty():
			lines.append("%s has chosen." % game.seat_name(high))
		elif high == game.my_seat:
			lines.append("YOU give %s back ANY %d card%s (your worst, usually)" % [game.seat_name(low), int(s[2]), "" if int(s[2]) == 1 else "s"])
		else:
			lines.append("%s picks %d to give back to %s…" % [game.seat_name(high), int(s[2]), game.seat_name(low)])
	for i in range(lines.size()):
		_text(lines[i], Vector2(0, y + i * 24), 18, PresArt.GOLD if lines[i].begins_with("YOU") else Color(1, 1, 1, 0.8), true, HORIZONTAL_ALIGNMENT_CENTER, size.x, 5)
	_text("CARD SWAP  ·  %d s" % ceili(game.phase_left), Vector2(0, y - 34), 20, Color(1, 1, 1, 0.6), true, HORIZONTAL_ALIGNMENT_CENTER, size.x)

func _draw_callouts() -> void:
	# One banner at a time, on its own dark plate between the top seats' name
	# plates; older callouts wait out their life unseen.
	var y := center().y - radii().y * 0.3
	for i in range(_callouts.size() - 1, -1, -1):
		if _t - float(_callouts[i][3]) > float(_callouts[i][4]):
			_callouts.remove_at(i)
	if _callouts.is_empty():
		return
	for f: Dictionary in flyers:
		if str(f.caption) != "" and _t >= float(f.born):
			return  # a swap showcase has the middle of the table
	var c: Array = _callouts[_callouts.size() - 1]
	for k in range(_callouts.size() - 1, -1, -1):
		if int(_callouts[k][6]) > int(c[6]):
			c = _callouts[k]
	var age := _t - float(c[3])
	var life := float(c[4])
	var pop := 1.0 + 0.35 * maxf(0.0, 1.0 - age / 0.15)
	var a := clampf((life - age) / 0.4, 0.0, 1.0) * clampf(age / 0.08, 0.0, 1.0)
	var sz := int(float(c[5]) * pop)
	var tw := _heavy.get_string_size(str(c[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
	if tw > CALLOUT_W:
		sz = int(sz * CALLOUT_W / tw)
		tw = CALLOUT_W
	var sub := str(c[1])
	var ssz := 17
	var sw := _bold.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, ssz).x if sub != "" else 0.0
	if sw > CALLOUT_W:
		ssz = int(ssz * CALLOUT_W / sw)
		sw = CALLOUT_W
	var w := maxf(tw, sw) + 48.0
	var top := y - float(sz) * 0.86 - 12.0
	var h := (y + (34.0 if sub != "" else 12.0)) - top
	var plate := Rect2(size.x * 0.5 - w * 0.5, top, w, h)
	draw_style_box(UiTheme.box(Color(0.04, 0.05, 0.07, 0.97 * a), Color(c[2], 0.75 * a), 12, 3, 0), plate)
	_text(str(c[0]), Vector2(0, y), sz, Color(c[2], a), true, HORIZONTAL_ALIGNMENT_CENTER, size.x, 6)
	if sub != "":
		_text(sub, Vector2(0, y + 26), ssz, Color(1, 1, 1, a * 0.9), false, HORIZONTAL_ALIGNMENT_CENTER, size.x, 3)

func _draw_warmup() -> void:
	var c := center()
	var r := Rect2(c.x - 250, c.y - 70, 500, 140)
	_panel(r, 0.82, PresArt.GOLD)
	_text("TAKE YOUR SEATS", Vector2(r.position.x, r.position.y + 44), 30, PresArt.GOLD, true, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
	_text("%d at the table  ·  first deal in %d s" % [game.seat_count(), ceili(game.phase_left)], Vector2(r.position.x, r.position.y + 78), 17, UiTheme.TEXT, false, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
	var who := "ENTER / A: deal now" if game.server != null else "Waiting for the host…"
	_text(who, Vector2(r.position.x, r.position.y + 108), 14, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)

func _draw_round_end() -> void:
	var fin: PackedInt32Array = game.table.get("finished", PackedInt32Array())
	# The Scum's callout plays out first.
	var age := _t - _round_born - 2.0
	if fin.is_empty() or age < 0.0:
		return
	var n := fin.size()
	var w := 460.0
	var h := 104.0 + n * 34.0
	var c := center()
	var r := Rect2(c.x - w * 0.5, c.y - h * 0.5 - 10, w, h)
	_panel(r, 0.97, PresArt.GOLD)
	var won: bool = fin[0] == game.my_seat
	var head := "YOU WIN ROUND %d!" % game.round_no if won else "%s WINS ROUND %d" % [game.seat_name(fin[0]).to_upper(), game.round_no]
	_text(head, Vector2(r.position.x, r.position.y + 36), 26, PresArt.GOLD, true, HORIZONTAL_ALIGNMENT_CENTER, w)
	if game.my_seat >= 0 and age > 0.25 + n * 0.18:
		_text(_match_line(), Vector2(r.position.x, r.end.y - 16), 16, PresArt.GOLD if won else UiTheme.TEXT, true, HORIZONTAL_ALIGNMENT_CENTER, w, 3)
	for i in range(n):
		if age < 0.25 + i * 0.18:
			continue
		var s := fin[i]
		var y := r.position.y + 72 + i * 34
		var role: int = game.seat_role(s)
		PresArt.face(self, Vector2(r.position.x + 40, y - 6), 13.0, game.seat_color(s), PresArt.mood_for(role), role)
		_text("%d. %s" % [i + 1, "YOU" if s == game.my_seat else game.seat_name(s)], Vector2(r.position.x + 64, y), 18, Color.WHITE, true, HORIZONTAL_ALIGNMENT_LEFT, 190, 3)
		PresArt.badge(self, Vector2(r.position.x + 310, y - 6), role, 1.0)
		var pts: int = PresRound.ROLE_POINTS[role] if role >= 0 else 0
		_text("+%d" % pts, Vector2(r.position.x + w - 70, y), 18, PresArt.GOLD if pts >= 3 else UiTheme.TEXT, true, HORIZONTAL_ALIGNMENT_RIGHT, 50, 3)
	var key := "A" if Pad.using_pad else "ENTER"
	var last: bool = game.round_no >= game.rounds
	var next := ("Final standings in %d s  ·  %s: now" if last else "Next round in %d s  ·  %s: ready") % [ceili(game.phase_left), key]
	_text(next, Vector2(r.position.x - 100, r.end.y + 24), 15, UiTheme.TEXT, false, HORIZONTAL_ALIGNMENT_CENTER, w + 200, 4)
	if not last:
		_text("then the Scum gives the President their 2 best cards, and gets 2 back", Vector2(r.position.x - 100, r.end.y + 44), 13, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, w + 200, 4)

## Under the match headline: by how much the winner won, or how close you came.
func _close_line(won: bool) -> String:
	if _results.size() < 2:
		return ""
	var lead := int(_results[0][4]) - int(_results[1][4])
	if won:
		return "1ST  ·  by %d point%s over %s" % [lead, "" if lead == 1 else "s", str(_results[1][1])] if lead > 0 else "1ST  ·  on the tie-break"
	for i in range(1, _results.size()):
		if int(_results[i][0]) == Net.local_id:
			var gap := int(_results[0][4]) - int(_results[i][4])
			if gap == 0:
				return "You finished %s: level on points, beaten on the tie-break" % _place(i + 1)
			return "You finished %s  ·  %d point%s behind %s%s" % [_place(i + 1), gap, "" if gap == 1 else "s", str(_results[0][1]), "  ·  so close!" if gap <= 2 else ""]
	return ""

## How the match stands for you, in a few words (scores so far).
func _match_line() -> String:
	var mine := 0
	var best := -1
	var best_seat := -1
	var second := -1
	for s in range(game.seat_count()):
		var sc := int(game.info_at(s).get("score", 0))
		if s == game.my_seat:
			mine = sc
			continue
		if sc > best:
			second = best
			best = sc
			best_seat = s
		elif sc > second:
			second = sc
	var left: int = game.rounds - game.round_no
	var tail := "  ·  %d round%s left" % [left, "" if left == 1 else "s"] if left > 0 else ""
	if mine > best:
		return "Match: you lead by %d point%s%s" % [mine - best, "" if mine - best == 1 else "s", tail]
	if mine == best:
		return "Match: tied for the lead with %s%s" % [game.seat_name(best_seat), tail]
	return "Match: %d point%s behind %s%s" % [best - mine, "" if best - mine == 1 else "s", game.seat_name(best_seat), tail]

## A shower of gold and seat-coloured flecks (you won a round or the match).
var _confetti_born := -10.0

func _draw_confetti() -> void:
	var age := _t - _confetti_born
	if age > 3.2:
		return
	var cols := [PresArt.GOLD, Color("#ff6b6b"), Color("#5ee06a"), Color("#6bb8ff"), Color.WHITE]
	for i in range(90):
		var h := float((i * 7919) % 1000) / 1000.0
		var h2 := float((i * 104729) % 1000) / 1000.0
		var x := size.x * h + sin(age * (2.0 + h2 * 3.0) + i) * 24.0
		var y := -20.0 + age * (170.0 + h2 * 210.0) + 60.0 * age * age - h * 120.0
		if y < -10.0 or y > size.y:
			continue
		var a := clampf((3.2 - age) / 0.8, 0.0, 1.0)
		var col: Color = cols[i % cols.size()]
		var spin := age * (4.0 + h * 6.0) + i
		var d := Vector2(cos(spin), sin(spin)) * 6.0
		draw_line(Vector2(x, y) - d, Vector2(x, y) + d, Color(col, a), 4.0)

func _draw_results() -> void:
	if _results.is_empty():
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.02, 0.04, 0.9))
	var age := _t - _results_born
	var c := Vector2(size.x * 0.5, size.y * 0.5)
	var top: Array = _results[0]
	var won := int(top[0]) == Net.local_id
	var champ := "YOU WIN THE MATCH!" if won else "%s WINS THE MATCH" % str(top[1]).to_upper()
	var pop := 1.0 + 0.3 * maxf(0.0, 1.0 - age / 0.2)
	_text(champ, Vector2(0, 92), int(44 * pop), PresArt.GOLD, true, HORIZONTAL_ALIGNMENT_CENTER, size.x, 8)
	_text(_close_line(won), Vector2(0, 126), 18, Color.WHITE if won else UiTheme.TEXT, true, HORIZONTAL_ALIGNMENT_CENTER, size.x, 4)
	# Podium: 2nd, 1st, 3rd.
	var order := [1, 0, 2]
	var heights := [120.0, 170.0, 90.0]
	for k in range(3):
		var i: int = order[k]
		if i >= _results.size():
			continue
		var row: Array = _results[i]
		var x := c.x + (k - 1) * 190.0
		var grow := clampf((age - 0.2 - (2 - i) * 0.25) / 0.4, 0.0, 1.0)
		var h: float = heights[k] * _ease(grow)  # by podium spot: the middle is the tallest
		var base := c.y + 120.0
		var col: Color = Player.COLORS[clampi(int(row[2]), 0, 7)]
		draw_style_box(UiTheme.box(Color(col.darkened(0.5), 0.95), col, 8, 2, 0), Rect2(x - 75, base - h, 150, h))
		if grow >= 1.0:
			_text(str(i + 1), Vector2(x - 75, base - h + 52), 40, Color(1, 1, 1, 0.85), true, HORIZONTAL_ALIGNMENT_CENTER, 150)
			var role := 0 if i == 0 else (int(row[6]) if int(row[6]) > 0 else 2)
			PresArt.face(self, Vector2(x, base - h - 44), 30.0, col, 2 if i == 0 else 1, 0 if i == 0 else -1)
			_text("YOU" if int(row[0]) == Net.local_id else str(row[1]), Vector2(x - 95, base - h - 92 if i == 0 else base - h - 84), 18, Color.WHITE, true, HORIZONTAL_ALIGNMENT_CENTER, 190, 4)
			_text("%d pt%s  ·  %d× president" % [int(row[4]), "" if int(row[4]) == 1 else "s", int(row[5])], Vector2(x - 95, base + 24), 14, UiTheme.TEXT, false, HORIZONTAL_ALIGNMENT_CENTER, 190, 3)
			var _r := role
	# The rest.
	# Two columns, so 8 seats still clear the quick-play line and REMATCH.
	var two := _results.size() > 4
	for i in range(3, _results.size()):
		var row: Array = _results[i]
		var k := i - 3
		var x := c.x + ((-130.0 if k % 2 == 0 else 130.0) if two else 0.0)
		var y := c.y + 172.0 + (k / 2 if two else k) * 20.0
		var mine: bool = int(row[0]) == Net.local_id
		_text("%d. %s  ·  %d pt%s" % [i + 1, "YOU" if mine else str(row[1]), int(row[4]), "" if int(row[4]) == 1 else "s"], Vector2(x - 130, y), 15, PresArt.GOLD if mine else UiTheme.MUTED, mine, HORIZONTAL_ALIGNMENT_CENTER, 260, 3)
	# The footer sits well clear of the bottom edge (it was 8 px off it).
	var btn := Rect2(c.x - 130, size.y - 96, 260, 50)
	_button("ready", btn, "REMATCH", "ENTER / A  ·  in %d s" % ceili(game.phase_left), PresArt.GOLD)
	_text("A new match deals itself when the clock runs out  ·  ESC / START: %s" % Party.leave_label("leave").to_lower(), Vector2(0, btn.end.y + 22), 13, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, size.x, 3)
	if PresConfig.quick and game.server != null:
		_text("Quick play  ·  next match against %s" % SkillLadder.label(PresConfig.LADDER_ID), Vector2(0, btn.position.y - 14), 14, PresArt.GOLD, false, HORIZONTAL_ALIGNMENT_CENTER, size.x, 3)
