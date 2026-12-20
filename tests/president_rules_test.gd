extends SceneTree
## Crownline's rules and bots, headless (no scene, no network):
##   - card masks round-trip; play text
##   - the trick: same count, strictly higher rank, passes clear the pile,
##     the last player to play leads, the lead skips players who are out
##   - finishing order, roles for 3-8 seats, swap pairs
##   - whole bot matches for 3-8 seats at every skill: every card is played
##     exactly once, every play legal, every round ends, swaps keep 52 cards
##   - hard bots beat easy bots over many matches
##   - the Crownline messages pass Proto's schema
## Exit code 1 on any failure.
##   $GODOT --headless --path . -s res://tests/president_rules_test.gd

var _fails := 0
var _rng := RandomNumberGenerator.new()

func _init() -> void:
	_rng.seed = 1234
	_cards()
	_trick()
	_lead_after_out()
	_dethrone()
	_known()
	_roles()
	_bot_matches()
	_skill_ladder()
	_proto()
	print("[pres-test] %s" % ("all passed" if _fails == 0 else "%d FAILED" % _fails))
	preload("res://tests/test_quit.gd").now(self, 1 if _fails > 0 else 0)

func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
		print("[pres-test] FAIL: " + what)

## Card for rank r (0 = three .. 12 = two), suit s.
func c(r: int, s := 0) -> int:
	return r * 4 + s

func _cards() -> void:
	var hand := [0, 5, 17, 51, 50]
	var m := PresCards.mask_of(hand)
	var back := PresCards.from_mask(m)
	hand.sort()
	_check(back == hand, "mask round-trip")
	_check(PresCards.from_mask(PresCards.mask_of(range(52))).size() == 52, "full deck mask")
	_check(PresCards.rank(51) == PresCards.TWO and PresCards.card_name(51) == "2♠", "the two of spades is the top card")
	_check(PresCards.play_text([c(6), c(6, 1)]) == "a pair of nines", "play text")
	_check(PresCards.best([c(0), c(12), c(5), c(11)], 2) == [c(11), c(12)], "best two cards")

func _trick() -> void:
	var r := PresRound.new(3)
	r.set_hands([[c(0), c(1), c(1, 1), c(5)], [c(2), c(3), c(3, 1), c(9)], [c(4), c(6), c(6, 2), c(12)]])
	_check(r.turn == 0, "the three of clubs leads")
	_check(not r.legal(1, [c(2)]), "out of turn")
	_check(r.play(0, [c(1), c(1, 1)]), "lead a pair")
	_check(not r.legal(1, [c(2)]), "a single does not beat a pair")
	_check(not r.legal(1, [c(1, 2), c(1, 3)]), "cards not in hand")
	_check(r.play(1, [c(3), c(3, 1)]), "higher pair")
	_check(r.legal(2, [c(6), c(6, 2)]), "higher pair again")
	_check(r.pass_turn(2), "pass")
	_check(r.lead_count == 2 and r.turn == 0, "still the pairs trick")
	_check(not r.legal(0, [c(1, 2), c(1, 3)]), "equal rank does not beat")
	_check(r.pass_turn(0), "pass 2")
	_check(r.lead_count == 0 and r.turn == 1 and r.trick_no == 2, "everyone passed: the last player leads a fresh trick")
	_check(not r.pass_turn(1), "no passing on a free lead")
	_check(r.options(1) == [[2, 1], [9, 1]], "free lead options: the two singles left")
	_check(r.play(1, [c(9)]), "lead a queen")
	_check(r.options(2) == [[12, 1]], "only the two beats a queen")
	_check(r.play(2, [c(12)]), "the two")
	_check(r.pass_turn(0) and r.pass_turn(1), "two passes")
	_check(r.turn == 2 and r.lead_count == 0, "back to the two's owner")

func _lead_after_out() -> void:
	var r := PresRound.new(3)
	r.set_hands([[c(0), c(12)], [c(1), c(5)], [c(2), c(6)]])
	r.play(0, [c(0)])
	r.play(1, [c(1)])
	r.play(2, [c(2)])
	r.play(0, [c(12)])  # seat 0 goes out on a two
	_check(r.out[0] and r.finished == [0], "seat 0 is out first")
	_check(r.turn == 1, "the next player answers")
	r.pass_turn(1)
	r.pass_turn(2)
	_check(r.lead_count == 0 and r.turn == 1, "lead passes to the next player still in")
	r.play(1, [c(5)])
	_check(r.over and r.finished == [0, 1, 2], "the second to go out ends a three-seat round (got %s)" % str(r.finished))

## The reigning President (seat 0) loses the race out to seat 1: dethroned
## on the spot, cards counted as gone, placed last at the end.
func _dethrone() -> void:
	var r := PresRound.new(4)
	r.set_hands([[c(0), c(9), c(10)], [c(1)], [c(2), c(6)], [c(3), c(7)]])
	r.crown = 0
	r.start_with(0)
	r.drain_events()
	r.play(0, [c(0)])
	r.play(1, [c(1)])  # seat 1 goes out first
	var kinds: Array = r.drain_events().map(func(e: Array) -> int: return int(e[0]))
	_check(kinds.has(PresRound.Ev.DETHRONE), "the President is dethroned when someone else goes out first")
	_check(r.out[0] and (r.hands[0] as Array).is_empty() and r.gone[9] == 1 and r.gone[10] == 1, "dethroned: hand dropped and counted as gone")
	_check(r.turn == 2, "play goes on past the fallen President (turn %d)" % r.turn)
	r.pass_turn(2)
	r.pass_turn(3)
	r.play(2, [c(2)])
	r.play(3, [c(3)])
	r.pass_turn(2)
	r.play(3, [c(7)])
	_check(r.over and r.finished == [1, 3, 2, 0], "the dethroned President finishes last (got %s)" % str(r.finished))
	var keep := PresRound.new(3)
	keep.set_hands([[c(0)], [c(1), c(5)], [c(2), c(6)]])
	keep.crown = 0
	keep.start_with(0)
	keep.play(0, [c(0)])
	_check(keep.out[0] and keep.finished == [0] and keep.sunk == -1, "a President who goes out first keeps the crown")

## Swap memory: the Scum (seat 1) knows the President (seat 0) holds its
## best cards until they are played; the President knows what it gave back.
func _known() -> void:
	var r := PresRound.new(3)
	r.set_hands([[c(12), c(11), c(0)], [c(1), c(2)], [c(3), c(4)]])
	r.swapped = [[1, 0, [c(12), c(11)], [c(2)]]]
	_check(r.known_to(1) == {0: [c(12), c(11)]}, "the Scum knows where its best cards went (got %s)" % str(r.known_to(1)))
	_check(r.known_to(0) == {1: [c(2)]}, "the President knows what it gave back")
	_check(r.known_to(2).is_empty(), "a seat outside the swap knows nothing")
	r.start_with(0)
	r.play(0, [c(12)])
	_check(r.known_to(1) == {0: [c(11)]}, "a played card is no longer 'known'")
	_check((PresBot.view_of(r, 1).known as Dictionary).has(0), "the bot view carries it")

func _roles() -> void:
	_check(PresRound.roles(3) == [0, 2, 4], "3 seats: no vices")
	_check(PresRound.roles(4) == [0, 1, 3, 4], "4 seats")
	_check(PresRound.roles(5) == [0, 1, 2, 3, 4], "5 seats")
	_check(PresRound.roles(8) == [0, 1, 2, 2, 2, 2, 3, 4], "8 seats")
	_check(PresRound.swap_pairs([4, 0, 2]) == [[0, 1, 2]], "3 seats swap")
	_check(PresRound.swap_pairs([3, 1, 4, 0]) == [[2, 3, 2], [0, 1, 1]], "4 seats swaps")
	_check(PresRound.swap_pairs([-1, -1, -1]).is_empty(), "no swaps in round one")

## One whole match among bots; returns total points per seat.
func _match(skills: Array, rounds: int, seed: int) -> Array:
	var n := skills.size()
	var bots: Array = []
	for i in range(n):
		bots.append(PresBot.new(skills[i], seed * 31 + i + 1))
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var roles: Array = []
	roles.resize(n)
	roles.fill(-1)
	var points: Array = []
	points.resize(n)
	points.fill(0)
	for rnd in range(rounds):
		var r := PresRound.new(n)
		r.deal(rng, roles.find(0) if roles.find(0) >= 0 else 0)
		var hands: Array = r.hands.duplicate(true)
		for p: Array in PresRound.swap_pairs(roles):
			var low: int = p[0]
			var high: int = p[1]
			var k: int = p[2]
			var tax := PresCards.best(hands[low], k)
			for x in tax:
				(hands[low] as Array).erase(x)
				(hands[high] as Array).append(x)
			var back: Array = bots[high].give_back(hands[high], k)
			_check(back.size() == k, "give back %d cards" % k)
			for x in back:
				(hands[high] as Array).erase(x)
				(hands[low] as Array).append(x)
		var total := 0
		for h: Array in hands:
			total += h.size()
		_check(total == 52, "52 cards after the swaps")
		r.set_hands(hands)
		if roles.find(4) >= 0:
			r.start_with(roles.find(4))
		var seen := {}
		var steps := 0
		while not r.over and steps < 2000:
			steps += 1
			var s := r.turn
			var pick: Array = bots[s].choose(PresBot.view_of(r, s))
			if pick.is_empty():
				if r.lead_count == 0:
					_check(false, "a bot passed on a free lead")
					pick = r.lowest_single(s)
				else:
					r.pass_turn(s)
					continue
			_check(r.legal(s, pick), "bot play legal: %s on %d x %d" % [str(pick), r.lead_count, r.lead_rank])
			for x in pick:
				_check(not seen.has(x), "card %d played twice" % x)
				seen[x] = true
			if not r.play(s, pick):
				r.pass_turn(s) if r.lead_count > 0 else r.play(s, r.lowest_single(s))
		_check(r.over, "round ends (%d seats, %d steps)" % [n, steps])
		var leftover := 0
		for e: Array in r.events:
			if int(e[0]) == PresRound.Ev.LAST:
				leftover += (e[2] as Array).size()
		_check(seen.size() + leftover == 52, "every card played once or left in the last hand (%d + %d)" % [seen.size(), leftover])
		_check(r.finished.size() == n, "everyone has a finishing place")
		var rl := PresRound.roles(n)
		for p in range(n):
			var seat: int = r.finished[p]
			roles[seat] = rl[p]
			points[seat] += PresRound.ROLE_POINTS[rl[p]]
	return points

func _bot_matches() -> void:
	var before := _fails
	for n in range(3, 9):
		for skill in range(3):
			var skills: Array = []
			skills.resize(n)
			skills.fill(skill)
			_match(skills, 5, n * 10 + skill)
	_check(_fails == before, "bot matches clean")

func _skill_ladder() -> void:
	# Two hard bots vs two easy, seats alternating: hard should score more.
	var hard := 0
	var easy := 0
	var normal_vs_easy := [0, 0]
	for m in range(120):
		var pts := _match([2, 0, 2, 0], 5, 9000 + m)
		hard += pts[0] + pts[2]
		easy += pts[1] + pts[3]
		var p2 := _match([1, 0, 1, 0], 5, 19000 + m)
		normal_vs_easy[0] += p2[0] + p2[2]
		normal_vs_easy[1] += p2[1] + p2[3]
	print("[pres-test] hard %d vs easy %d; normal %d vs easy %d (points over 120 matches)" % [hard, easy, normal_vs_easy[0], normal_vs_easy[1]])
	_check(hard > easy, "hard bots outscore easy bots")
	_check(normal_vs_easy[0] > normal_vs_easy[1], "normal bots outscore easy bots")

func _proto() -> void:
	var msgs := [
		[Proto.PR_PLAY, 3, PresCards.mask_of([c(5), c(5, 1)])],
		[Proto.PR_GIVE, 2, PresCards.mask_of([c(0), c(1)])],
		[Proto.PR_LOOK, 2],
		[Proto.PR_READY],
		[Proto.PR_TAUNT, 1],
		[Proto.PR_SETUP, {"round": 1}],
		[Proto.PR_FLOW, 2, 3.5],
		[Proto.PR_HAND, PresCards.mask_of(range(52)), 0],
		[Proto.PR_TABLE, {"turn": 1}],
		[Proto.PR_EVENT, 0, 1, PackedInt32Array([4, 5]), 0],
		[Proto.PR_RESULTS, [], true],
		[Proto.PR_TAUNTED, 3, 1],
	]
	for m: Array in msgs:
		_check(Proto.valid(m), "proto valid %s" % str(m))
	for m: Array in [[Proto.PR_PLAY, 3, PresCards.mask_of(range(52))], [Proto.PR_GIVE, 1, 3], [Proto.PR_READY], [Proto.PR_TAUNT, 2]]:
		_check(Proto.client_layout(Proto.encode(m)), "client layout ok %s" % str(m[0]))
		_check(m[0] in Proto.FROM_CLIENT, "from client %d" % m[0])
