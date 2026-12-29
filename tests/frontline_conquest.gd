extends SceneTree
## How hard Conquest is: a Hard bot plays whole runs and takes the most promising reward.
## `tools/frontline_balance.py --conquest` runs several of these side by side.
##   --seconds=<n>  how long to play    --seed=<n>

func _initialize() -> void:
	var seconds := 20.0
	var rng := RandomNumberGenerator.new()
	for a in OS.get_cmdline_user_args():
		match a.get_slice("=", 0):
			"--seconds": seconds = float(a.get_slice("=", 1))
			"--seed": rng.seed = int(a.get_slice("=", 1))
	var out := {"played": [0, 0, 0, 0, 0, 0], "won": [0, 0, 0, 0, 0, 0], "runs": [0, 0, 0, 0], "runs_won": [0, 0, 0, 0]}
	var began := Time.get_ticks_msec()
	var k := 0
	while Time.get_ticks_msec() - began < seconds * 1000.0:
		var run := FrontRun.start(k % 4)
		k += 1
		while not run.over:
			var ok := _duel(run, rng)
			out.played[run.at] += 1
			out.won[run.at] += int(ok)
			run.report(ok, rng)
			if not run.reward.is_empty():
				run.take(_best(run))
		out.runs[run.faction] += 1
		out.runs_won[run.faction] += int(run.is_won())
	print("LAB ", JSON.stringify(out))
	quit()

func _duel(run: FrontRun, rng: RandomNumberGenerator) -> bool:
	var sim := FrontSim.new()
	run.deal(sim, rng.randi())
	var bots := [FrontBot.new(2, rng.randi()), run.make_bot(rng.randi())]
	for i in range(2):
		sim.apply_mulligan(i, bots[i].pick_mulligan(sim.seats[i].hand))
	while not sim.match_over:
		if sim.round_no > 0:
			sim.make_offers()
			for i in range(2):
				sim.pick_draft(i, bots[i].pick_draft(sim, i))
		sim.start_round()
		while not sim.round_over:
			var i := sim.turn_seat
			var act: Dictionary = bots[i].choose_action(sim, i)
			sim.submit_action(i, act.card_idx, act.row, act.target_seat, act.target_uid)
	return sim.standings()[0] == 0

func _best(run: FrontRun) -> int:
	var worth := run.reward.map(func(id: int) -> float:
		return (60.0 if id >= FrontCards.UP else float(FrontBot.DRAFT_WORTH.get(id, 50))) * run.copies(id))
	return worth.find(worth.max())
