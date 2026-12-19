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
		"lead_rank": r.lead_rank, "gone": r.gone, "sizes": sizes, "out": outs, "last": r.last_player}

## Cards to play now, or [] to pass. Always legal for the view it is given.
func choose(view: Dictionary) -> Array:
	var hand: Array = view.hand
	if hand.is_empty():
		return []
	var cnt := PresCards.counts(hand)
	var lead_count := int(view.lead_count)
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

## Ranks held, lowest first.
static func _groups(cnt: PackedInt32Array) -> Array:
	var g: Array = []
	for r in range(PresCards.RANKS):
		if cnt[r] > 0:
			g.append(r)
	return g

## Cards of `r` nobody has played and this hand does not hold.
static func _unseen(view: Dictionary, cnt: PackedInt32Array, r: int) -> int:
	return 4 - int((view.gone as PackedInt32Array)[r]) - cnt[r]

## No one else can beat `k` cards of rank `r` any more.
static func is_boss(view: Dictionary, cnt: PackedInt32Array, r: int, k: int) -> bool:
	for h in range(r + 1, PresCards.RANKS):
		if _unseen(view, cnt, h) >= k:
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
	var groups := _groups(cnt)
	if groups.size() == 1:
		return [groups[0], cnt[groups[0]]]  # all one rank: out in one go
	if skill == 0:
		# Easy: the lowest card, now and then a random set.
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
		# Someone nearly out: lead a set they cannot match, or our highest
		# single so they cannot slip a low card under it.
		var rival := _rival_min(view)
		if rival <= 2:
			for r: int in groups:
				if cnt[r] > rival and r < PresCards.ACE:
					return [r, cnt[r]]
			if rival == 1:
				var top: int = groups[groups.size() - 1]
				return [top, 1]
	# Lead the lowest set whole: low singles go early, pairs stay pairs. A
	# hand of only high cards leads its lowest.
	if low >= PresCards.ACE:
		return [low, cnt[low]]
	return [low, cnt[low]]

func _follow(view: Dictionary, cnt: PackedInt32Array, k: int, beat: int) -> Array:
	var cands: Array = []
	for r in range(beat + 1, PresCards.RANKS):
		if cnt[r] >= k:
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
		var score := float(r)
		if cnt[r] > k:
			score += 3.5 * (cnt[r] - k)
		if r >= PresCards.ACE:
			score += 4.0 if r == PresCards.TWO else 2.0
		if score < best_score:
			best_score = score
			best = r
	var high := best >= PresCards.ACE
	if skill >= 2:
		# A boss with a short hand left: take control and lead out.
		if is_boss(view, cnt, best, k) and hand_size - k <= 4:
			return [best, k]
		if danger:
			return [best, k]
		if high and hand_size > 6 and not is_boss(view, cnt, best, k):
			return []  # an ace or two thrown at a mid-game trick is wasted
		if cnt[best] > k and best >= 8 and hand_size > 5:
			return []  # don't break high sets to chase a trick
		return [best, k]
	# Normal: hold twos and aces while the hand is long, unless someone is close.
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
