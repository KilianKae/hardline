extends SceneTree
const DT := 1.0 / PullTower.PHYSICS_HZ
## Timberline, headless (no scene, no network):
##   $GODOT --headless --fixed-fps 240 --path . -s res://tests/pull_sim_test.gd [-- --rounds=n --skill=s]
## Checks the tower's rules on states (layers, locked blocks, drop slots,
## falls), that a fresh tower settles without anything falling, that a
## loose block slides out with little strain and a pinched one does not,
## and plays bot rounds turn after turn (every turn's end is checked the
## way the host checks it). Prints how many turns each tower lasted by
## skill. Exit code 1 on any failure.

var failures: Array[String] = []
var tower: PullTower
var rounds := 3
var only_skill := -1
var verbose := false
var mixed := 0

func _initialize() -> void:
	Engine.physics_ticks_per_second = PullTower.PHYSICS_HZ
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--rounds="):
			rounds = a.substr(9).to_int()
		elif a.begins_with("--skill="):
			only_skill = a.substr(8).to_int()
		elif a == "--verbose":
			verbose = true
		elif a.begins_with("--mixed="):
			mixed = a.substr(8).to_int()
	var root := Node3D.new()
	get_root().add_child(root)
	tower = PullTower.new()
	root.add_child(tower)
	_run.call_deferred()

func check(ok: bool, what: String) -> void:
	if not ok:
		failures.append(what)
		print("[pull-test] FAIL: ", what)

func _frames(n: int) -> void:
	for i in range(n):
		await physics_frame

func _run() -> void:
	_rules()
	if mixed > 0:
		await _mixed_rounds()
	else:
		await _settle_and_pull()
		await _bot_rounds()
	if failures.is_empty():
		print("[pull-test] all passed")
	preload("res://tests/test_quit.gd").now(self, 0 if failures.is_empty() else 1)

func _rules() -> void:
	var d := PullTower.make_dims(11, 15)
	check(d.size() == 45, "45 blocks for 15 layers")
	check(PullTower.make_dims(11, 15) == d, "same dims for the same seed")
	var s := PullTower.initial_state(d, 0)  # a square tower (no worn start)
	var worn := PullTower.initial_state(d)
	check(PullTower.layers_of(worn).size() == PullTower.layers_of(s).size() + 1, "a worn start has one more layer")
	check(PullTower.layers_of(worn)[-1].size() == 3, "the worn start's top layer is full")
	check(PullTower.initial_state(d) == worn, "the worn start is the same every time (every machine agrees)")
	check(s.size() == 45 * PullTower.STRIDE, "state size")
	var ls := PullTower.layers_of(s)
	check(ls.size() == 15, "15 layers found (%d)" % ls.size())
	var ok_layers := true
	for k in range(ls.size()):
		var layer: PackedInt32Array = ls[k]
		if layer.size() != 3:
			ok_layers = false
		for i in layer:
			if i / 3 != k:
				ok_layers = false
	check(ok_layers, "each layer holds its own three blocks")
	var lock := PullTower.locked(s)
	check(lock.size() == 3 and 42 in lock and 44 in lock, "a full top layer is locked")
	check(PullTower.fallen(s, s) < 0, "an unchanged tower has not fallen")
	var s2 := s.duplicate()
	s2[20 * PullTower.STRIDE + 1] -= 0.8
	check(PullTower.came_down(s, s2) == PackedInt32Array([20]), "a dropped block came down")
	check(PullTower.fallen(s, s2) < 0, "one stray block is not a topple")
	check(PullTower.came_down(s, s2, 20).is_empty(), "the held block does not count")
	var s3x := s2.duplicate()
	s3x[21 * PullTower.STRIDE + 1] -= 0.8
	s3x[25 * PullTower.STRIDE + 1] -= 3.0
	check(PullTower.fallen(s, s3x) == 20, "three blocks down is a topple")
	var acc := PackedInt32Array()
	PullTower.gather(acc, PullTower.came_down(s, s2))
	PullTower.gather(acc, PullTower.came_down(s, s2))
	check(acc.size() == 1, "a block counts once per turn")
	var parked := s.duplicate()
	parked[20 * PullTower.STRIDE + 1] = PullTower.OUT_Y
	check(PullTower.is_out(parked, 20) and PullTower.layers_of(parked).size() == 15 and (PullTower.layers_of(parked)[6] as PackedInt32Array).size() == 2,
		"a cleared block leaves its layer and makes no layer of its own")
	check(PullTower.came_down(parked, parked).is_empty(), "a block cleared before the turn does not count again")
	# Take block 20 to the top: a new layer across the top one, three slots.
	var slots := PullTower.place_slots(s, d, 20)
	check(slots.size() == 3, "three slots on a full top layer (%d)" % slots.size())
	if slots.size() == 3:
		var t: Transform3D = slots[1]
		check(t.origin.y > PullTower.height_of(s, d), "the slot sits on the top")
		check(PullTower.along_x(t) != PullTower.along_x(PullTower.xf_of(s, 42)), "a new layer crosses the one below")
		var s3 := s.duplicate()
		var q := t.basis.get_rotation_quaternion()
		var o := 20 * PullTower.STRIDE
		for k in range(7):
			s3[o + k] = [t.origin.x, t.origin.y, t.origin.z, q.x, q.y, q.z, q.w][k]
		var slots2 := PullTower.place_slots(s3, d, 21)
		check(slots2.size() == 2, "two slots left beside the new block (%d)" % slots2.size())
		var lock2 := PullTower.locked(s3)
		check(20 in lock2 and 42 in lock2 and not 39 in lock2, "an unfinished top layer locks the full one under it too")

func _settle_and_pull() -> void:
	tower.build(7, 15)
	tower.set_dynamic(true)
	var s0 := tower.state()
	await _frames(480)
	var s1 := tower.state()
	check(PullTower.fallen(s0, s1) < 0, "a fresh tower stands")
	var move := 0.0
	for i in range(tower.count()):
		move = maxf(move, PullTower.pos_of(s0, i).distance_to(PullTower.pos_of(s1, i)))
	check(move < 0.3, "a fresh tower settles in place (moved %.3f)" % move)
	# A short block in a full layer comes out easily; a loaded one fights.
	var loose := -1
	var tight := -1
	for k in range(2, 10):
		var hs := [tower.dims[k * 3].y, tower.dims[k * 3 + 1].y, tower.dims[k * 3 + 2].y]
		if hs[1] < minf(hs[0], hs[2]) - 0.02 and loose < 0:
			loose = k * 3 + 1
		if absf(hs[0] - hs[1]) < 0.01 and absf(hs[1] - hs[2]) < 0.01 and tight < 0 and k < 6:
			tight = k * 3 + 1
	check(loose >= 0 and tight >= 0, "seed 7 has a loose and a full layer")
	if loose >= 0:
		var r := await _try_pull(s1, loose, 0.8, 8.0)
		check(r.free and r.peak < 0.4 and r.fell < 0, "a loose block slides out (free %s, strain %.2f)" % [r.free, r.peak])
	if tight >= 0:
		var r2 := await _try_pull(s1, tight, 0.8, 3.0)
		check(not r2.free and r2.peak > 0.9, "a pinched block holds (free %s, strain %.2f)" % [r2.free, r2.peak])

func _try_pull(from: PackedFloat32Array, i: int, rate: float, secs: float) -> Dictionary:
	tower.apply_state(from, true)
	await _frames(4)
	var b := tower.blocks[i]
	tower.grab(i, b.global_position + b.global_basis.x * 10.0)
	var peak := 0.0
	var t := 0.0
	var fell := -1
	var free := false
	while t < secs:
		tower.hand_rate = rate
		await physics_frame
		t += DT
		peak = maxf(peak, tower.strain)
		fell = PullTower.fallen(from, tower.state(), i)
		if fell >= 0:
			break
		if tower.pulled_free():
			free = true
			break
	tower.hand_rate = 0.0
	tower.release_hold()
	return {"free": free, "peak": peak, "fell": fell}

## Bot rounds: four bots of one skill take turns until the tower falls.
func _bot_rounds() -> void:
	var skills := [0, 1, 2] if only_skill < 0 else [only_skill]
	for sk: int in skills:
		var lasted: Array = []
		var timeouts := 0
		for r in range(rounds):
			var res := await _round(sk, 1000 + r * 17 + sk * 101)
			lasted.append(res.turns)
			timeouts += int(res.timeouts)
			check(res.turns > 0 or res.timeouts > 0, "skill %d round %d: a bot finished a turn" % [sk, r])
		var total := 0
		for n: int in lasted:
			total += n
		print("[pull-test] skill %d: towers lasted %s turns (mean %.1f), %d timeouts" % [sk, str(lasted), float(total) / lasted.size(), timeouts])

## One easy, one normal and one hard bot at the same tower, `mixed` rounds
## (the seat order turns each round): who topples it, how long it lasts.
func _mixed_rounds() -> void:
	var lost := [0, 0, 0]
	var lasted: Array = []
	var strays := 0
	var timeouts := 0
	for r in range(mixed):
		var seats: Array = [0, 1, 2]
		for k in range(r % 3):
			seats.push_back(seats.pop_front())
		var res := await _round(-1, 5000 + r * 31, seats)
		lasted.append(res.turns)
		strays += int(res.strays)
		timeouts += int(res.timeouts)
		if int(res.loser) >= 0:
			lost[int(res.loser)] += 1
	var total := 0
	for n: int in lasted:
		total += n
	var parts: Array = []
	for st in range(6):
		parts.append("%s %.1f" % [["select", "pull", "carry", "place", "lower", "settle"][st], stage_time[st] / maxf(1.0, stage_turns)])
	print("[pull-test] a bot turn on average: %s s" % ", ".join(parts))
	print("[pull-test] mixed table, %d rounds: topples by easy / normal / hard = %d / %d / %d; towers lasted %s (mean %.1f); %d strays cleared, %d timeouts" % [
		mixed, lost[0], lost[1], lost[2], str(lasted), float(total) / maxf(1, lasted.size()), strays, timeouts])
	check(lost[0] > lost[2], "easy bots topple more than hard ones")

## Seconds spent in each PullTurn stage over all turns, and the turns counted.
var stage_time := PackedFloat32Array([0, 0, 0, 0, 0, 0, 0, 0])
var stage_turns := 0

func _round(sk: int, p_seed: int, seats: Array = []) -> Dictionary:
	tower.set_dynamic(false)
	tower.build(p_seed, 15)
	tower.set_dynamic(true)
	await _frames(600)
	var state := tower.state()
	var turn := PullTurn.new(tower)
	var bots: Array = []
	if seats.is_empty():
		seats = [sk, sk, sk, sk]
	for k in range(seats.size()):
		bots.append(PullBot.new(int(seats[k]), p_seed * 7 + k))
		bots[k].brisk = PullBot.brisk_for(seats.size())
	var strays := 0
	var loser := -1
	var turns := 0
	var timeouts := 0
	var corner := 0
	var limit := 35.0  # the default clock (PullConfig.turn_time; it needs Settings, not loaded here)
	while turns < 60:
		var bot: PullBot = bots[turns % bots.size()]
		bot._tried.clear()
		bot.log.clear()
		bot._phase = "think"
		turn.begin(state, PullTurn.limit_for(limit, turns, bots.size()), corner)
		var t := 0.0
		var lost := false
		while true:
			var it := bot.intent(turn, DT)
			stage_time[clampi(turn.stage, 0, 7)] += DT
			turn.step(DT, it)
			await physics_frame
			t += DT
			if turn.stage == PullTurn.Stage.DONE:
				break
			if turn.stage == PullTurn.Stage.FALLING:
				lost = true
				break
			if turn.timed_out and turn.stage < PullTurn.Stage.SETTLE and t > turn.limit + 1.5:
				timeouts += 1
				lost = true
				break
		if verbose:
			print("[pull-test]   turn %d: block %d (layer %d) %s in %.1f s" % [turns, turn.taken, turn.taken / 3,
				"fell" if lost else "stood", t])
		strays += turn.downs.size() if not lost else 0
		if lost:
			loser = bot.skill
			if verbose:
				print("[pull-test]     tries %s; fell: block %d, stage %d, sel %d, strain %.2f, s %.2f" % [str(bot.log), turn.fell_block, turn.stage, turn.sel, tower.strain, tower.pull_s])
			break
		var end := tower.state()
		# The host's check of a finished turn (strays are parked and fine).
		check(PullTower.came_down(state, end, turn.taken).size() < PullTower.TOPPLE_BLOCKS, "a turn that stood passes the host's check")
		check(PullTower.pos_of(end, turn.taken).y > PullTower.pos_of(state, turn.taken).y + 0.8 or PullTower.is_out(end, turn.taken),
			"the block taken went up (or slid off the top and was cleared)")
		state = end
		turns += 1
		stage_turns += 1
		corner = (corner + 1) % 4
	return {"turns": turns, "timeouts": timeouts, "strays": strays, "loser": loser}
