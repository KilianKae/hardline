class_name PresBot
extends RefCounted
## A Crownline card player. It sees only what a person at the table sees:
## its own hand, the trick, every hand's size and the cards played so far
## this round (`view`, see `PresRound` / `view_of`).
##
## Skills: 0 easy (plays the cheapest thing it can, breaks sets, holds
## nothing back), 1 normal (dumps low cards early, keeps sets together,
## sits on twos and aces while the hand is long), 2 hard (also counts cards:
## knows when a play can no longer be beaten, plans its last few leads so it
## goes out on a winner, and spends high cards to stop someone about to go out).

var skill := 1
var rng := RandomNumberGenerator.new()
## Hard bots: play-outs per candidate move (0 turns the lookahead off).
var rollouts := 30
## Look ahead only once the hand is this small: earlier, greedy play-outs
## misjudge the long game (they burn aces and twos).
var mc_from := 7
## Hard bots: place the cards our swap told us about (off: random guesses).
var use_known := true
## Hard bots' habits, tuned over 2000-match ladders (tests/president_ladder.gd
## --pair=2,1 --set=rollouts:0,w_break:7 ...; normal bots keep 3.5/4/2):
## the cost of breaking a set (hard all but never breaks one), of spending a
## two or an ace on a trick,
var w_break := 7.0
var w_two := 4.0
var w_ace := 2.0
## pass rather than spend a non-boss ace or two while holding more than this,
var hold_high := 8
## don't break a set of this rank or higher while holding more than keep_hand
## (13: never; passing to keep a high set cost 0.06 points a round),
var keep_rank := 13
var keep_hand := 5
## take control with a boss play once this few cards would be left.
var boss_left := 4
## Hard leads: a set counts this many ranks lower per extra card (a pair of
## 7s before a lone 5), since sets are hard to beat and the lead comes back.
var lead_sets := 0.0
## Hard, as the reigning President under dethroning (it must go out first):
## hold_high while holding more than this (-1: as everyone else).
var crown_hold := -1

func _init(p_skill := 1, seed := 0) -> void:
	skill = clampi(p_skill, 0, 2)
	if seed != 0:
		rng.seed = seed
	else:
		rng.randomize()

## The public view of a round for `seat` (the host's bots and the tests).
static func view_of(r: PresRound, seat: int) -> Dictionary:
	var sizes := PackedInt32Array()
	for i in range(r.n):
		sizes.append((r.hands[i] as Array).size())
	var outs := PackedInt32Array()
	for i in range(r.n):
		outs.append(1 if r.out[i] else 0)
	return {"seat": seat, "hand": (r.hands[seat] as Array).duplicate(), "lead_count": r.lead_count,
		"lead_rank": r.lead_rank, "gone": r.gone, "sizes": sizes, "out": outs, "last": r.last_player,
		"known": r.known_to(seat), "crown": r.crown, "reversed": r.reversed,
		"twos_clear": r.twos_clear, "revolution": r.revolution_rule}

## Cards to play now, or [] to pass. Always legal for the view it is given.
func choose(view: Dictionary) -> Array:
	var hand: Array = view.hand
	if hand.is_empty():
		return []
	var cnt := PresCards.counts(hand)
	var lead_count := int(view.lead_count)
	if skill >= 2 and view.has("sizes") and rollouts > 0 and hand.size() <= mc_from:
		var mc := _mc(view, cnt)
		if not mc.is_empty():
			return [] if int(mc[1]) == 0 else _cards(hand, mc[0], mc[1])
	if lead_count == 0:
		var lr := _lead(view, cnt)
		return _cards(hand, lr[0], lr[1])
	var f := _follow(view, cnt, lead_count, int(view.lead_rank))
	if f.is_empty():
		return []
	return _cards(hand, f[0], f[1])

static func _cards(hand: Array, r: int, k: int) -> Array:
	var got: Array = []
	for c in hand:
		if PresCards.rank(int(c)) == r and got.size() < k:
			got.append(int(c))
	return got

static func _str(r: int, rev: bool) -> int:
	return (PresCards.RANKS - 1 - r) if rev else r

## Ranks held, weakest first (lowest normally, highest during Revolution).
static func _groups(cnt: PackedInt32Array, rev := false) -> Array:
	var g: Array = []
	for i in range(PresCards.RANKS):
		var r := (PresCards.RANKS - 1 - i) if rev else i
		if cnt[r] > 0:
			g.append(r)
	return g

## Cards of `r` nobody has played and this hand does not hold.
static func _unseen(view: Dictionary, cnt: PackedInt32Array, r: int) -> int:
	return 4 - int((view.gone as PackedInt32Array)[r]) - cnt[r]

## No one else can beat `k` cards of rank `r` any more.
static func is_boss(view: Dictionary, cnt: PackedInt32Array, r: int, k: int) -> bool:
	var rev := bool(view.get("reversed", false))
	var sr := _str(r, rev)
	for h in range(PresCards.RANKS):
		if _str(h, rev) > sr and _unseen(view, cnt, h) >= k:
			return false
	return true

## Fewest cards any rival still holds.
static func _rival_min(view: Dictionary) -> int:
	var m := 99
	var sizes: PackedInt32Array = view.sizes
	for i in range(sizes.size()):
		if i != int(view.seat) and int((view.out as PackedInt32Array)[i]) == 0:
			m = mini(m, sizes[i])
	return m

func _lead(view: Dictionary, cnt: PackedInt32Array) -> Array:
	var rev := bool(view.get("reversed", false))
	var groups := _groups(cnt, rev)
	if groups.size() == 1:
		return [groups[0], cnt[groups[0]]]  # all one rank: out in one go
	if skill == 0:
		# Easy: the weakest card, now and then a random set.
		if rng.randf() < 0.25:
			var r: int = groups[rng.randi_range(0, groups.size() - 1)]
			return [r, cnt[r]]
		return [groups[0], cnt[groups[0]]]
	var low: int = groups[0]
	if skill >= 2:
		# Two plays from out: lead the boss first, then the rest comes back to us.
		var bosses: Array = []
		for r: int in groups:
			if is_boss(view, cnt, r, cnt[r]):
				bosses.append(r)
		if groups.size() == 2 and not bosses.is_empty():
			return [bosses[0], cnt[bosses[0]]]
		# Someone nearly out: lead a set they cannot match, or our strongest
		# single so they cannot slip a weak card under it.
		var rival := _rival_min(view)
		if rival <= 2:
			for r: int in groups:
				if cnt[r] > rival and _str(r, rev) < PresCards.ACE:
					return [r, cnt[r]]
			if rival == 1:
				var top: int = groups[groups.size() - 1]
				return [top, 1]
	if skill >= 2 and lead_sets > 0.0:
		var pick := low
		var pick_score := 1e9
		for r: int in groups:
			if _str(r, rev) >= PresCards.ACE:
				continue
			var sc := float(_str(r, rev)) - lead_sets * (cnt[r] - 1)
			if sc < pick_score:
				pick_score = sc
				pick = r
		return [pick, cnt[pick]]
	# Lead the weakest set whole: weak singles go early, pairs stay pairs.
	return [low, cnt[low]]

func _follow(view: Dictionary, cnt: PackedInt32Array, k: int, beat: int) -> Array:
	var rev := bool(view.get("reversed", false))
	var beat_s := _str(beat, rev)
	var cands: Array = []
	for i in range(PresCards.RANKS):
		var r := (PresCards.RANKS - 1 - i) if rev else i
		if _str(r, rev) > beat_s and cnt[r] >= k:
			cands.append(r)
	if cands.is_empty():
		return []
	var hand_size: int = (view.hand as Array).size()
	if skill == 0:
		if rng.randf() < 0.1:
			return []
		return [cands[0], k]
	var rival := _rival_min(view)
	var danger := rival <= k + 1 or rival <= 2
	# Going out with this play beats every plan.
	for r: int in cands:
		if cnt[r] == k and hand_size == k:
			return [r, k]
	# Score each candidate: cheap ranks first, breaking a bigger set costs.
	var best := -1
	var best_score := 1e9
	for r: int in cands:
		var hard := skill >= 2
		var sr := _str(r, rev)
		var score := float(sr)
		if cnt[r] > k:
			score += (w_break if hard else 3.5) * (cnt[r] - k)
		if sr >= PresCards.ACE:
			if sr == PresCards.TWO:
				score += w_two if hard else 4.0
			else:
				score += w_ace if hard else 2.0
		if score < best_score:
			best_score = score
			best = r
	var high := _str(best, rev) >= PresCards.ACE
	if skill >= 2:
		# A boss with a short hand left: take control and lead out.
		if is_boss(view, cnt, best, k) and hand_size - k <= boss_left:
			return [best, k]
		if danger:
			return [best, k]
		var hold := hold_high
		if crown_hold >= 0 and int(view.get("crown", -1)) == int(view.seat):
			hold = crown_hold
		if high and hand_size > hold and not is_boss(view, cnt, best, k):
			return []  # an ace or two thrown at a mid-game trick is wasted
		if cnt[best] > k and _str(best, rev) >= keep_rank and hand_size > keep_hand:
			return []  # don't break high sets to chase a trick
		return [best, k]
	# Normal: hold top cards while the hand is long, unless someone is close.
	if high and hand_size > 5 and not danger and rng.randf() < 0.75:
		return []
	if cnt[best] > k and hand_size > 6 and rng.randf() < 0.5:
		return []
	return [best, k]

## The cards to hand back in a swap: the lowest, singles before sets.
func give_back(hand: Array, k: int) -> Array:
	var cnt := PresCards.counts(hand)
	var sorted := hand.duplicate()
	sorted.sort()
	if skill == 0:
		return sorted.slice(0, k)
	var picked: Array = []
	# Singles of low rank first.
	for c in sorted:
		if picked.size() >= k:
			break
		if cnt[PresCards.rank(int(c))] == 1 and PresCards.rank(int(c)) < PresCards.ACE:
			picked.append(int(c))
	for c in sorted:
		if picked.size() >= k:
			break
		if not picked.has(int(c)):
			picked.append(int(c))
	return picked

# --- Hard: Monte Carlo lookahead ---------------------------------------------------------
# Each candidate move is tried against `rollouts` guesses of the rivals'
# hands (the unseen cards dealt at random to the sizes everyone holds), and
# the rest of the round is played out on rank counts with a quick greedy
# policy. The move with the best average finishing score wins.

func _mc(view: Dictionary, cnt: PackedInt32Array) -> Array:
	var me := int(view.seat)
	var sizes: PackedInt32Array = view.sizes
	var outs: PackedInt32Array = view.out
	var n := sizes.size()
	var lc := int(view.lead_count)
	var lrank := int(view.lead_rank)
	var rev := bool(view.get("reversed", false))
	var twos_clear := bool(view.get("twos_clear", false))
	var rev_rule := bool(view.get("revolution", false))
	var cands: Array = []
	if lc == 0:
		for r in range(PresCards.RANKS):
			if cnt[r] > 0:
				cands.append([r, cnt[r]])
				if cnt[r] > 1:
					cands.append([r, 1])
	else:
		cands.append([-1, 0])
		var lstr := _str(lrank, rev)
		for r in range(PresCards.RANKS):
			if _str(r, rev) > lstr and cnt[r] >= lc:
				cands.append([r, lc])
	if cands.size() <= 1:
		return cands[0] if not cands.is_empty() else []
	# Unseen cards, by rank.
	var pool := PackedInt32Array()
	var gone: PackedInt32Array = view.gone
	for r in range(PresCards.RANKS):
		for k in range(4 - gone[r] - cnt[r]):
			pool.append(r)
	var others := 0
	for i in range(n):
		if i != me and outs[i] == 0:
			others += sizes[i]
	if others != pool.size():
		return []  # the view does not add up (a hand mid-update): fall back
	var best: Array = []
	var best_score := -1e9
	var deals: Array = []
	for k in range(rollouts):
		deals.append(_guess(pool, sizes, outs, me, cnt, view.get("known", {}) if use_known else {}))
	var last := int(view.get("last", -1))
	for c: Array in cands:
		var total := 0.0
		for d: Array in deals:
			total += _playout(d, me, n, outs, lc, lrank, last, c, rev, twos_clear, rev_rule)
		# Small tie-breaks: keep top cards, don't break sets.
		var score := total / deals.size()
		if int(c[1]) > 0:
			if _str(int(c[0]), rev) == PresCards.TWO:
				score -= 0.05
			if cnt[int(c[0])] > int(c[1]):
				score -= 0.03
		if score > best_score:
			best_score = score
			best = c
	return best

## Rank counts per seat: our own hand, the pool dealt at random to the rest.
## Cards we know a seat holds (from our swap) go to that seat first.
func _guess(pool: PackedInt32Array, sizes: PackedInt32Array, outs: PackedInt32Array, me: int, mine: PackedInt32Array, known: Dictionary = {}) -> Array:
	var p := pool.duplicate()
	var fixed := {}
	for seat: int in known:
		if seat == me or seat >= sizes.size() or outs[seat] != 0:
			continue
		var h := PackedInt32Array()
		h.resize(PresCards.RANKS)
		for c in known[seat]:
			var r := PresCards.rank(int(c))
			var at := p.find(r)
			if at >= 0:
				p.remove_at(at)
				h[r] += 1
		fixed[seat] = h
	for i in range(p.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t := p[i]
		p[i] = p[j]
		p[j] = t
	var hands: Array = []
	var at := 0
	for i in range(sizes.size()):
		var h := PackedInt32Array()
		h.resize(PresCards.RANKS)
		if i == me:
			h = mine.duplicate()
		elif outs[i] == 0:
			var have := 0
			if fixed.has(i):
				h = (fixed[i] as PackedInt32Array).duplicate()
				for r in range(PresCards.RANKS):
					have += h[r]
			for k in range(sizes[i] - have):
				h[p[at]] += 1
				at += 1
		hands.append(h)
	return hands

## The play-out policy (everyone, ourselves after the first move): the
## normal bot's habits, deterministic. Returns (rank, count); count 0 passes.
static func _policy(hc: PackedInt32Array, left: int, lc: int, lrank: int, rival: int, rev := false) -> Vector2i:
	if lc == 0:
		for i in range(PresCards.RANKS):
			var x := (PresCards.RANKS - 1 - i) if rev else i
			if hc[x] > 0:
				return Vector2i(x, hc[x])
		return Vector2i(-1, 0)
	var lstr := _str(lrank, rev)
	var best := -1
	var best_score := 1e9
	for i in range(PresCards.RANKS):
		var x := (PresCards.RANKS - 1 - i) if rev else i
		var sx := _str(x, rev)
		if sx <= lstr or hc[x] < lc:
			continue
		if hc[x] == lc and left == lc:
			return Vector2i(x, lc)  # out
		var sc := float(sx) + 3.5 * (hc[x] - lc)
		if sx == PresCards.TWO:
			sc += 4.0
		elif sx == PresCards.ACE:
			sc += 2.0
		if sc < best_score:
			best_score = sc
			best = x
	if best < 0:
		return Vector2i(-1, 0)
	var danger := rival <= lc + 1 or rival <= 2
	if _str(best, rev) >= PresCards.ACE and left > 5 and not danger:
		return Vector2i(-1, 0)
	if hc[best] > lc and left > 6 and not danger:
		return Vector2i(-1, 0)
	return Vector2i(best, lc)

## Plays the round out from `first` (our move) with the greedy policy;
## returns our score (role points for the place we finish).
static func _playout(deal: Array, me: int, n: int, outs: PackedInt32Array, lc: int, lrank: int, last: int, first: Array,
		rev := false, twos_clear := false, rev_rule := false) -> float:
	var h: Array = []
	var left := PackedInt32Array()
	var out := PackedByteArray()
	out.resize(n)
	var active := 0
	var finished := 0
	for i in range(n):
		h.append((deal[i] as PackedInt32Array).duplicate())
		var tot := 0
		for r in range(PresCards.RANKS):
			tot += h[i][r]
		left.append(tot)
		out[i] = 1 if outs[i] != 0 else 0
		if out[i] == 0:
			active += 1
		else:
			finished += 1
	var base_place := finished
	var passed := PackedByteArray()
	passed.resize(n)
	var turn := me
	var steps := 0
	var move: Array = first
	while active > 1 and steps < 400:
		steps += 1
		var r := -1
		var k := 0
		if steps == 1:
			r = int(move[0])
			k = int(move[1])
		else:
			var rival := 99
			for i in range(n):
				if i != turn and out[i] == 0:
					rival = mini(rival, left[i])
			var pk := _policy(h[turn], left[turn], lc, lrank, rival, rev)
			r = pk.x
			k = pk.y
		var instant_clear := false
		if k > 0:
			h[turn][r] -= k
			left[turn] -= k
			lc = k
			lrank = r
			last = turn
			for i in range(n):
				passed[i] = 0
			if rev_rule and k == 4:
				rev = not rev
			if twos_clear and _str(r, rev) == PresCards.TWO:
				instant_clear = true
			if left[turn] == 0:
				out[turn] = 1
				active -= 1
				if turn == me:
					return float(PresRound.ROLE_POINTS[PresRound.role_for(finished, n)])
				finished += 1
		else:
			if lc == 0:
				return 0.0  # cannot happen: a lead always plays
			passed[turn] = 1
		# Next seat still in.
		var nxt := turn
		for s in range(1, n + 1):
			var c := (turn + s) % n
			if out[c] == 0:
				nxt = c
				break
		turn = nxt
		# Trick over?
		var all_passed := instant_clear
		if not all_passed:
			all_passed = true
			for i in range(n):
				if out[i] == 0 and i != last and passed[i] == 0:
					all_passed = false
					break
		if all_passed and lc > 0:
			lc = 0
			lrank = -1
			for i in range(n):
				passed[i] = 0
			if out[last] == 0:
				turn = last
			else:
				for s in range(1, n + 1):
					var c := (last + s) % n
					if out[c] == 0:
						turn = c
						break
	if out[me] == 0:
		return float(PresRound.ROLE_POINTS[PresRound.role_for(n - 1, n)])
	return float(PresRound.ROLE_POINTS[PresRound.role_for(base_place, n)])
