class_name PresRound
extends RefCounted
## The rules of one Crownline round, headless (the host's authority and the
## tests run it; nothing here touches the network or the screen).
##
## Climbing: the leader plays a single, pair, triple or four of a kind; each
## next player beats it with as many cards of a strictly higher rank, or
## passes. Passing does not lock you out of the trick: once everyone else
## has passed since the last play, the pile clears and the last player to
## play leads anything. A player who empties their hand is out and takes the
## next finishing place; if they made the last play, the lead goes to the
## next player still in. The last player holding cards finishes last.
##
## Dethroned (optional, `crown`): if anyone but the reigning President goes
## out first, the President drops their hand at once and finishes last.

enum Ev { PLAY, PASS, CLEAR, OUT, LAST, LEAD, DETHRONE, REVOLUTION }

var n := 0
## Seat -> sorted card ints.
var hands: Array = []
var turn := 0
## The trick: 0 cards to beat means a free lead.
var lead_count := 0
var lead_rank := -1
var last_player := -1
## Seats that passed since the last play (this trick).
var passed: Array[bool] = []
## The plays of this trick, oldest first: [seat, cards].
var pile: Array = []
var finished: Array[int] = []
var out: Array[bool] = []
## Cards of each rank played this round (public: everyone saw them).
var gone := PackedInt32Array()
var trick_no := 0
var plays := 0
var over := false
## The reigning President\'s seat (-1: no dethroning this round).
var crown := -1
## The dethroned seat, placed last when the round ends.
var sunk := -1
## Optional house rules.
var twos_clear := false
var revolution_rule := false
## True while 4-of-a-kind Revolution has reversed rank order (3 high, 2 low).
var reversed := false
## This round's swaps, [low, high, tax cards, cards given back]: the two
## seats in a swap each know where the other's cards went (`known_to`).
var swapped: Array = []
## [kind, seat, cards, arg] since the last drain.
var events: Array = []

func _init(seats := 4) -> void:
	n = seats
	hands.clear()
	for i in range(n):
		hands.append([])
	passed.resize(n)
	out.resize(n)
	gone.resize(PresCards.RANKS)

## Deals the shuffled deck round-robin from `first` (extras go to the
## first seats dealt). The holder of the lowest card leads unless `leader`
## is given.
func deal(rng: RandomNumberGenerator, first := 0) -> void:
	var deck := PresCards.shuffled_deck(rng)
	for i in range(n):
		hands[i] = []
	for k in range(deck.size()):
		hands[(first + k) % n].append(deck[k])
	for i in range(n):
		(hands[i] as Array).sort()
	_reset()

## Starts play from given hands (tests, and after the card swaps).
func set_hands(h: Array) -> void:
	for i in range(n):
		hands[i] = (h[i] as Array).duplicate()
		(hands[i] as Array).sort()
	_reset()

func _reset() -> void:
	finished.clear()
	for i in range(n):
		out[i] = false
		passed[i] = false
	for r in range(PresCards.RANKS):
		gone[r] = 0
	pile.clear()
	lead_count = 0
	lead_rank = -1
	last_player = -1
	trick_no = 1
	plays = 0
	over = false
	sunk = -1
	reversed = false
	events.clear()
	turn = holder_of_lowest()

func holder_of_lowest() -> int:
	var best := 99
	var who := 0
	for i in range(n):
		for c in hands[i]:
			if int(c) < best:
				best = int(c)
				who = i
	return who

func start_with(seat: int) -> void:
	turn = seat
	events.append([Ev.LEAD, seat, [], 0])

func active_count() -> int:
	var k := 0
	for i in range(n):
		if not out[i]:
			k += 1
	return k

func next_active(seat: int) -> int:
	for k in range(1, n + 1):
		var s := (seat + k) % n
		if not out[s]:
			return s
	return seat

func is_free_lead() -> bool:
	return lead_count == 0

## Effective strength of rank `r` (0..12): flipped during Revolution.
static func strength(r: int, rev: bool) -> int:
	return (PresCards.RANKS - 1 - r) if rev else r

func beats(r: int, target: int) -> bool:
	return strength(r, reversed) > strength(target, reversed)

func top_rank() -> int:
	return 0 if reversed else PresCards.TWO

## Whether `cards` (all one rank, from the hand) is a legal play for `seat` now.
func legal(seat: int, cards: Array) -> bool:
	if over or seat != turn or out[seat] or cards.is_empty() or cards.size() > 4:
		return false
	var r := PresCards.rank(int(cards[0]))
	var hand: Array = hands[seat]
	var seen := {}
	for c in cards:
		if PresCards.rank(int(c)) != r or not hand.has(int(c)) or seen.has(int(c)):
			return false
		seen[int(c)] = true
	if lead_count == 0:
		return true
	return cards.size() == lead_count and beats(r, lead_rank)

## Every legal (rank, count) for `seat` as [rank, count] (free lead: every
## size of every rank it holds).
func options(seat: int) -> Array:
	var out_opts: Array = []
	if over or out[seat]:
		return out_opts
	var cnt := PresCards.counts(hands[seat])
	for r in range(PresCards.RANKS):
		if cnt[r] == 0:
			continue
		if lead_count == 0:
			for k in range(1, cnt[r] + 1):
				out_opts.append([r, k])
		elif beats(r, lead_rank) and cnt[r] >= lead_count:
			out_opts.append([r, lead_count])
	return out_opts

func can_beat(seat: int) -> bool:
	if lead_count == 0:
		return true
	var cnt := PresCards.counts(hands[seat])
	for r in range(PresCards.RANKS):
		if beats(r, lead_rank) and cnt[r] >= lead_count:
			return true
	return false

## The cards of `rank` x `count` from a seat's hand (lowest suits first).
func pick(seat: int, r: int, count: int) -> Array:
	var got: Array = []
	for c in hands[seat]:
		if PresCards.rank(int(c)) == r and got.size() < count:
			got.append(int(c))
	return got

func play(seat: int, cards: Array) -> bool:
	if not legal(seat, cards):
		return false
	var hand: Array = hands[seat]
	for c in cards:
		hand.erase(int(c))
	var r := PresCards.rank(int(cards[0]))
	gone[r] += cards.size()
	lead_count = cards.size()
	lead_rank = r
	last_player = seat
	pile.append([seat, cards.duplicate()])
	for i in range(n):
		passed[i] = false
	plays += 1
	events.append([Ev.PLAY, seat, cards.duplicate(), hand.size()])
	if revolution_rule and cards.size() == 4:
		reversed = not reversed
		events.append([Ev.REVOLUTION, seat, cards.duplicate(), 1 if reversed else 0])
	if hand.is_empty():
		out[seat] = true
		finished.append(seat)
		events.append([Ev.OUT, seat, [], finished.size()])
		if finished.size() == 1 and crown >= 0 and crown != seat and not out[crown]:
			_dethrone(crown)
		if active_count() <= 1:
			_finish_last()
			return true
	if twos_clear and r == top_rank():
		_clear_pile()
		return true
	turn = next_active(seat)
	# Nobody left who could answer (everyone else is out): clear at once.
	_check_trick()
	return true

func pass_turn(seat: int) -> bool:
	if over or seat != turn or out[seat] or lead_count == 0:
		return false
	passed[seat] = true
	events.append([Ev.PASS, seat, [], 0])
	turn = next_active(seat)
	_check_trick()
	return true

## Everyone still in has passed since the last play: clear the pile.
func _check_trick() -> void:
	if lead_count == 0 or over:
		return
	for i in range(n):
		if out[i] or i == last_player:
			continue
		if not passed[i]:
			return
	_clear_pile()

func _clear_pile() -> void:
	var leader := last_player if not out[last_player] else next_active(last_player)
	events.append([Ev.CLEAR, leader, [], trick_no])
	pile.clear()
	lead_count = 0
	lead_rank = -1
	trick_no += 1
	for i in range(n):
		passed[i] = false
	turn = leader

## Cards `seat` knows another seat still holds, from its own swap: the
## Scum knows the President has its best cards, the President knows what it
## gave back. Only unplayed cards count (a played card is face up anyway).
## Returns {seat: [cards]}.
func known_to(seat: int) -> Dictionary:
	var k := {}
	for s: Array in swapped:
		var other := -1
		var cards: Array = []
		if int(s[0]) == seat:
			other = int(s[1])
			cards = s[2]
		elif int(s[1]) == seat:
			other = int(s[0])
			cards = s[3]
		if other < 0:
			continue
		for c in cards:
			if (hands[other] as Array).has(int(c)):
				if not k.has(other):
					k[other] = []
				(k[other] as Array).append(int(c))
	return k

## The President lost the race out: their cards go face up (counted as
## gone) and they will finish last.
func _dethrone(seat: int) -> void:
	var dropped: Array = (hands[seat] as Array).duplicate()
	for c in dropped:
		gone[PresCards.rank(int(c))] += 1
	(hands[seat] as Array).clear()
	out[seat] = true
	sunk = seat
	events.append([Ev.DETHRONE, seat, dropped, 0])

func _finish_last() -> void:
	for i in range(n):
		if not out[i]:
			out[i] = true
			finished.append(i)
			events.append([Ev.LAST, i, (hands[i] as Array).duplicate(), finished.size()])
	if sunk >= 0:
		finished.append(sunk)
	over = true
	pile.clear()
	lead_count = 0
	lead_rank = -1

## The lowest single (a timed-out leader plays it).
func lowest_single(seat: int) -> Array:
	var hand: Array = hands[seat]
	if hand.is_empty():
		return []
	return [int(hand[hand.size() - 1])] if reversed else [int(hand[0])]

func drain_events() -> Array:
	var e := events
	events = []
	return e

## Seat -> finishing place (0 first), after the round.
func place_of(seat: int) -> int:
	return finished.find(seat)

static func role_for(place: int, seats: int) -> int:
	return PresRound.roles(seats)[place]

## Role per finishing place: 0 President, 1 Vice, 2 Citizen, 3 Vice-Scum,
## 4 Scum. Three players have no vices.
static func roles(seats: int) -> Array:
	var r: Array = []
	for p in range(seats):
		if p == 0:
			r.append(0)
		elif p == seats - 1:
			r.append(4)
		elif seats >= 4 and p == 1:
			r.append(1)
		elif seats >= 4 and p == seats - 2:
			r.append(3)
		else:
			r.append(2)
	return r

const ROLE_NAMES := ["PRESIDENT", "VICE", "CITIZEN", "VICE-SCUM", "SCUM"]
## Round points by role.
const ROLE_POINTS := [4, 3, 2, 1, 0]

## The swaps before a round, from each seat's role (-1: no role yet):
## [low seat, high seat, cards]. The low seat hands over its best cards;
## the high seat hands back any of its choice.
static func swap_pairs(roles_by_seat: Array) -> Array:
	var pairs: Array = []
	var pres := roles_by_seat.find(0)
	var scum := roles_by_seat.find(4)
	if pres >= 0 and scum >= 0:
		pairs.append([scum, pres, 2])
	var vice := roles_by_seat.find(1)
	var vscum := roles_by_seat.find(3)
	if vice >= 0 and vscum >= 0:
		pairs.append([vscum, vice, 1])
	return pairs
