extends SceneTree
## Bot skill ladder (a tuning aid, not a pass/fail test): average points per
## seat over many 5-round bot matches, alternating seats.
##   $GODOT --headless --path . -s res://tests/president_ladder.gd -- --matches=300 --seats=5

var _t: SceneTree

func _init() -> void:
	var matches := 200
	var seats := 5
	var pairs: Array = [[2, 1], [1, 0], [2, 0]]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--matches="):
			matches = a.get_slice("=", 1).to_int()
		if a.begins_with("--seats="):
			seats = a.get_slice("=", 1).to_int()
		if a == "--no-known":
			use_known = false
		if a == "--classic":
			dethrone = false
		if a.begins_with("--set="):
			for kv in a.get_slice("=", 1).split(","):
				hard_set[kv.get_slice(":", 0)] = kv.get_slice(":", 1).to_float()
		if a.begins_with("--pair="):
			pairs = [[a.get_slice("=", 1).get_slice(",", 0).to_int(), a.get_slice("=", 1).get_slice(",", 1).to_int()]]
	var t0 := Time.get_ticks_msec()
	for pair: Array in pairs:
		var tot := [0, 0]
		for m in range(matches):
			var skills: Array = []
			for i in range(seats):
				skills.append(pair[(i + m) % 2])
			var pts := play_match(skills, 5, 777 + m)
			for i in range(seats):
				tot[0 if skills[i] == pair[0] else 1] += pts[i]
		var na := 0
		for i in range(seats):
			na += 1 if pair[i % 2] == pair[0] else 0
		print("[ladder] skill %d vs %d, %d seats: %.2f vs %.2f points per seat per round" % [pair[0], pair[1], seats,
			float(tot[0]) / (matches * 5.0 * seats * 0.5), float(tot[1]) / (matches * 5.0 * seats * 0.5)])
	print("[ladder] %.0f s" % ((Time.get_ticks_msec() - t0) / 1000.0))
	preload("res://tests/test_quit.gd").now(self, 0)

## Ladder switches: the swap memory and the dethrone rule.
static var use_known := true
static var dethrone := true
## Properties set on every hard bot ("rollouts:0,w_break:5").
static var hard_set := {}

static func play_match(skills: Array, rounds: int, seed: int) -> Array:
	var n := skills.size()
	var bots: Array = []
	for i in range(n):
		var b := PresBot.new(skills[i], seed * 31 + i + 1)
		if int(skills[i]) == 2:
			for key: String in hard_set:
				b.set(key, type_convert(hard_set[key], typeof(b.get(key))))
		bots.append(b)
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
		r.deal(rng, maxi(0, roles.find(0)))
		var hands: Array = r.hands.duplicate(true)
		var swapped: Array = []
		for p: Array in PresRound.swap_pairs(roles):
			var tax := PresCards.best(hands[p[0]], p[2])
			for x in tax:
				(hands[p[0]] as Array).erase(x)
				(hands[p[1]] as Array).append(x)
			var back: Array = bots[p[1]].give_back(hands[p[1]], p[2])
			for x in back:
				(hands[p[1]] as Array).erase(x)
				(hands[p[0]] as Array).append(x)
			swapped.append([p[0], p[1], tax, back])
		r.set_hands(hands)
		r.swapped = swapped if use_known else []
		r.crown = roles.find(0) if dethrone else -1
		if roles.find(4) >= 0:
			r.start_with(roles.find(4))
		var steps := 0
		while not r.over and steps < 3000:
			steps += 1
			var s := r.turn
			var pick: Array = bots[s].choose(PresBot.view_of(r, s))
			if pick.is_empty() or not r.play(s, pick):
				if r.lead_count == 0:
					r.play(s, r.lowest_single(s))
				else:
					r.pass_turn(s)
		var rl := PresRound.roles(n)
		for p in range(n):
			roles[r.finished[p]] = rl[p]
			points[r.finished[p]] += PresRound.ROLE_POINTS[rl[p]]
	return points
