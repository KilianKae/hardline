extends SceneTree
## Bot commanders against each other, headless:
##   $GODOT --headless --path . -s res://tests/belt_balance_test.gd [-- --games=4 --first=0 --pairs=1v1,0v1,1v2 --verbose]
## (a war takes about half a minute: run several with other --first at once)
## Prints how each war went; fails if any command throws the sim off or no war ends.

func _initialize() -> void:
	var games := 4
	var pairs := ["1v1", "0v1", "1v2"]
	var verbose := false
	var first := 0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--games="): games = a.get_slice("=", 1).to_int()
		if a.begins_with("--pairs="): pairs = Array(a.get_slice("=", 1).split(","))
		if a.begins_with("--first="): first = a.get_slice("=", 1).to_int()
		if a == "--verbose": verbose = true
	for p: String in pairs:
		var sk := [p.get_slice("v", 0).to_int(), p.get_slice("v", 1).to_int()]
		var wins := [0, 0, 0]
		var secs := 0
		for g in range(first, first + games):
			# Swap sides every other game.
			var side := g % 2
			var lv := [sk[side], sk[1 - side]]
			var sim := BeltSim.new()
			sim.start(BeltMap.generate(g / 2 + 10))
			var bots := [BeltBot.new(0, lv[0], g * 2 + 1), BeltBot.new(1, lv[1], g * 2 + 2)]
			var t0 := Time.get_ticks_usec()
			var worst := 0
			var charge := [0, 0]
			sim.step([[-1, BeltSim.Op.JOIN, 0], [-2, BeltSim.Op.JOIN, 1]])
			while sim.winner < 0:
				var cmds: Array = []
				var a := Time.get_ticks_usec()
				cmds.append_array(bots[0].think(sim))
				cmds.append_array(bots[1].think(sim))
				sim.step(cmds)
				for e: Array in sim.events:
					if int(e[0]) == BeltSim.Ev.ORDER and int(e[2]) == 1 and charge[e[1]] == 0:
						charge[e[1]] = sim.seconds()
				worst = maxi(worst, Time.get_ticks_usec() - a)
				if verbose and sim.tick % 1200 == 0:
					print("  %2d min  metal %s  army %d/%d  cores %d/%d  buildings %d  stats %s %s" % [sim.tick / 1200, sim.metal, sim.army(0), sim.army(1), sim.core(0).hp, sim.core(1).hp, sim.list.size(), sim.stats[0], sim.stats[1]])
			var who: int = sim.winner if sim.winner == 2 else (sim.winner if side == 0 else 1 - sim.winner)
			wins[who] += 1
			secs += sim.seconds()
			print("[belt-balance] %s game %d map %d: %s wins at %d:%02d, %.2f ms a tick (worst %.0f), first attacks %s s, built %d/%d, scrap %d/%d, chains %s / %s" % [p, g, g / 2 + 10,
				["left", "right", "nobody"][sim.winner], sim.seconds() / 60, sim.seconds() % 60, (Time.get_ticks_usec() - t0) / 1000.0 / sim.tick, worst / 1000.0, charge,
				sim.stats[0][0], sim.stats[1][0], sim.stats[0][3], sim.stats[1][3],
				bots[0].chains.map(func(c): return c.name), bots[1].chains.map(func(c): return c.name)])
		print("[belt-balance] %s: %s, average %d s" % [p, wins, secs / maxi(1, games)])
	quit()
