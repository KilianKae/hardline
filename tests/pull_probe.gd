extends SceneTree
const DT := 1.0 / PullTower.PHYSICS_HZ
## Timberline physics probe (tuning aid, not a pass/fail test):
##   $GODOT --headless --fixed-fps 240 --path . -s res://tests/pull_probe.gd -- [--seed=n] [--rate=1.0]
## Settles a tower, then pulls blocks one at a time from the settled state
## and prints how each one came: time, peak strain, whether the tower fell.

var tower: PullTower
var maxt_arg := 8.0
var abort_at := 0.0

func _initialize() -> void:
	Engine.physics_ticks_per_second = PullTower.PHYSICS_HZ
	var seed := 7
	var rate := 1.0
	var only := -1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seed="):
			seed = a.substr(7).to_int()
		elif a.begins_with("--rate="):
			rate = a.substr(7).to_float()
		elif a.begins_with("--only="):
			only = a.substr(7).to_int()
		elif a.begins_with("--abort="):
			abort_at = a.substr(8).to_float()
		elif a.begins_with("--maxt="):
			maxt_arg = a.substr(7).to_float()
	var root := Node3D.new()
	get_root().add_child(root)
	tower = PullTower.new()
	root.add_child(tower)
	tower.build(seed, PullTower.LAYERS)
	tower.set_dynamic(true)
	_run.call_deferred(rate, only)

func _frames(n: int) -> void:
	for i in range(n):
		await physics_frame

func _run(rate: float, only: int) -> void:
	var s0 := tower.state()
	await _frames(720)
	var s1 := tower.state()
	var maxd := 0.0
	for i in range(tower.count()):
		maxd = maxf(maxd, PullTower.pos_of(s0, i).distance_to(PullTower.pos_of(s1, i)))
	var asleep := 0
	for b in tower.blocks:
		if b.sleeping:
			asleep += 1
	print("[probe] settle: max move %.4f, asleep %d/%d, fell %d" % [maxd, asleep, tower.count(), PullTower.fallen(s0, s1)])
	await _frames(480)
	var s2 := tower.state()
	maxd = 0.0
	for i in range(tower.count()):
		maxd = maxf(maxd, PullTower.pos_of(s1, i).distance_to(PullTower.pos_of(s2, i)))
	print("[probe] drift 2 s later: %.4f" % maxd)
	var lock := PullTower.locked(s2)
	var from_ids: Array = range(tower.count()) if only < 0 else [only]
	var free_n := 0
	var fell_n := 0
	for i: int in from_ids:
		if i in lock:
			continue
		tower.apply_state(s2, true)
		await _frames(8)
		var b := tower.blocks[i]
		tower.grab(i, b.global_position + b.global_basis.x * 10.0)
		var peak := 0.0
		var t := 0.0
		var fell := -1
		var got := false
		var drag := 0.0
		while t < maxt_arg:
			tower.hand_rate = rate
			await physics_frame
			t += DT
			peak = maxf(peak, tower.strain)
			var now := tower.state()
			fell = PullTower.fallen(s2, now, i)
			if fell >= 0:
				break
			if tower.pulled_free():
				got = true
				break
			if abort_at > 0.0:
				var md := 0.0
				for j in range(tower.count()):
					if j != i:
						md = maxf(md, PullTower.pos_of(s2, j).distance_to(PullTower.pos_of(now, j)))
				if md > abort_at:
					tower.hand_rate = 0.0
					tower.release_hold()
					var t2 := 0.0
					while t2 < 5.0:
						await physics_frame
						t2 += DT
						fell = PullTower.fallen(s2, tower.state(), i)
						if fell >= 0:
							break
					print("[probe] aborted at s=%.2f (moved %.2f): %s" % [tower.pull_s, md, "fell" if fell >= 0 else "stood"])
					break
		# How far the rest of the tower moved.
		var now2 := tower.state()
		for j in range(tower.count()):
			if j != i:
				drag = maxf(drag, PullTower.pos_of(s2, j).distance_to(PullTower.pos_of(now2, j)))
		tower.release_hold()
		var h := tower.dims[i].y
		print("[probe] block %2d layer %2d slot %d h %.3f: %s in %.2f s, peak strain %.2f, tower moved %.3f%s" % [
			i, i / 3, i % 3, h, "FREE" if got else ("FELL" if fell >= 0 else "stuck"), t, peak, drag,
			(" (block %d fell)" % fell) if fell >= 0 else ""])
		if got:
			free_n += 1
		if fell >= 0:
			fell_n += 1
	print("[probe] free %d, fell %d" % [free_n, fell_n])
	preload("res://tests/test_quit.gd").now(self)
