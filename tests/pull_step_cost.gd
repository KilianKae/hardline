extends SceneTree
## How long one 240 Hz physics step of a woken 15-layer tower takes, with a
## block being pulled (the turn-taker's load): prints mean and worst ms.
##   $GODOT --headless --path . -s res://tests/pull_step_cost.gd

var tower: PullTower

func _initialize() -> void:
	Engine.physics_ticks_per_second = PullTower.PHYSICS_HZ
	Engine.max_physics_steps_per_frame = 1
	var root := Node3D.new()
	get_root().add_child(root)
	tower = PullTower.new()
	root.add_child(tower)
	_run.call_deferred()

func _run() -> void:
	tower.set_dynamic(false)
	tower.build(7, 15)
	tower.set_dynamic(true)
	for i in range(480):
		await physics_frame
	var turn := PullTurn.new(tower)
	turn.begin(tower.state(), 45.0, 0)
	turn.step(1.0 / 240.0, {"grab": true})
	var times: Array = []
	for i in range(1200):
		turn.step(1.0 / 240.0, {"pull": 0.4})
		await physics_frame
		times.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)
	var sum := 0.0
	var worst := 0.0
	for t: float in times:
		sum += t
		worst = maxf(worst, t)
	print("[pull-step] %d steps: mean %.3f ms, worst %.3f ms per physics frame (stage %d)" % [times.size(), sum / times.size(), worst, turn.stage])
	preload("res://tests/test_quit.gd").now(self, 0)
