extends SceneTree
const DT := 1.0 / PullTower.PHYSICS_HZ
## Timberline's human path, headless: key events go through PullInput into
## PullTurn the way the scene feeds them.
##   $GODOT --headless --fixed-fps 240 --path . -s res://tests/pull_input_test.gd
## The arrows move the cursor, Space takes hold, Esc lets go, a held S
## slides a loose block out (eased in), the arrows pick a slot, Space sets
## it down, and the tower stands. Exit code 1 on any failure.

var failures: Array[String] = []
var tower: PullTower
var turn: PullTurn
var input: PullInput

func _initialize() -> void:
	Engine.physics_ticks_per_second = PullTower.PHYSICS_HZ
	var root := Node3D.new()
	get_root().add_child(root)
	tower = PullTower.new()
	root.add_child(tower)
	_run.call_deferred()

func check(ok: bool, what: String) -> void:
	if not ok:
		failures.append(what)
		print("[pull-input] FAIL: ", what)

func _key(code: Key, down: bool) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = down
	Input.parse_input_event(e)
	input.handle_event(e)
	return e

## Steps the turn with the input's intent for up to `secs`, until `until` holds.
func _play(secs: float, until: Callable) -> float:
	var t := 0.0
	while t < secs:
		turn.step(DT, input.intent(turn, DT))
		await physics_frame
		t += DT
		if until.call():
			break
	return t

func _run() -> void:
	tower.build(7, 15)
	tower.set_dynamic(true)
	for i in range(480):
		await physics_frame
	var state := tower.state()
	var loose := -1
	for k in range(2, 10):
		var hs := [tower.dims[k * 3].y, tower.dims[k * 3 + 1].y, tower.dims[k * 3 + 2].y]
		if hs[1] < minf(hs[0], hs[2]) - 0.02:
			loose = k * 3 + 1
			break
	check(loose >= 0, "seed 7 has a loose centre block")
	input = PullInput.new()
	input.tower = tower
	turn = PullTurn.new(tower)
	turn.begin(state, 45.0, 0)
	# The cursor moves with the arrows.
	var before := turn.sel
	_key(KEY_UP, true)
	await _play(0.05, func() -> bool: return turn.sel != before)
	_key(KEY_UP, false)
	check(turn.sel != before and turn.sel >= 0 and PullTower.pos_of(tower.state(), turn.sel).y > PullTower.pos_of(tower.state(), before).y,
		"Up moves the cursor up the tower (%d -> %d)" % [before, turn.sel])
	before = turn.sel
	_key(KEY_DOWN, true)
	await _play(0.05, func() -> bool: return turn.sel != before)
	_key(KEY_DOWN, false)
	check(PullTower.pos_of(tower.state(), turn.sel).y < PullTower.pos_of(tower.state(), before).y, "Down moves it down")
	# Hold, then let go with Esc.
	turn.sel = loose
	_key(KEY_SPACE, true)
	_key(KEY_SPACE, false)
	await _play(0.1, func() -> bool: return turn.stage == PullTurn.Stage.PULL)
	check(turn.stage == PullTurn.Stage.PULL and tower.held == loose, "Space takes hold of the block under the cursor")
	_key(KEY_ESCAPE, true)
	_key(KEY_ESCAPE, false)
	await _play(0.1, func() -> bool: return turn.stage == PullTurn.Stage.SELECT)
	check(turn.stage == PullTurn.Stage.SELECT and tower.held < 0, "Esc lets go")
	# Take hold again and pull it out with a held S.
	turn.sel = loose
	_key(KEY_SPACE, true)
	_key(KEY_SPACE, false)
	await _play(0.1, func() -> bool: return turn.stage == PullTurn.Stage.PULL)
	_key(KEY_S, true)
	var early := 0.0
	var t0 := 0.0
	var t := 0.0
	while t < 12.0 and turn.stage == PullTurn.Stage.PULL:
		turn.step(DT, input.intent(turn, DT))
		await physics_frame
		t += DT
		if t < 0.25:
			early = maxf(early, absf(tower.hand_rate))
		t0 = t
	_key(KEY_S, false)
	check(early > 0.0 and early < 0.5, "a held key eases in (rate %.2f in the first 0.25 s)" % early)
	check(turn.stage == PullTurn.Stage.CARRY or turn.stage == PullTurn.Stage.PLACE, "a held S slides the loose block out (stage %d after %.1f s)" % [turn.stage, t0])
	await _play(3.0, func() -> bool: return turn.stage == PullTurn.Stage.PLACE)
	check(turn.stage == PullTurn.Stage.PLACE, "the block is carried to the top")
	if turn.stage == PullTurn.Stage.PLACE:
		var slot := turn.slot_i
		_key(KEY_RIGHT, true)
		await _play(0.05, func() -> bool: return turn.slot_i != slot)
		_key(KEY_RIGHT, false)
		check(turn.slots.size() < 2 or turn.slot_i != slot, "Right picks another slot")
		_key(KEY_SPACE, true)
		_key(KEY_SPACE, false)
		await _play(10.0, func() -> bool: return turn.stage == PullTurn.Stage.DONE or turn.stage == PullTurn.Stage.FALLING)
		check(turn.stage == PullTurn.Stage.DONE, "Space sets it down and the tower stands (stage %d)" % turn.stage)
	print("[pull-input] pulled block %d out in %.1f s" % [loose, t0])
	if failures.is_empty():
		print("[pull-input] all passed")
	preload("res://tests/test_quit.gd").now(self, 0 if failures.is_empty() else 1)
