extends SceneTree
## Feudline's repeating training orders: each on a yard's list goes round again or is trained once.
##
##   $GODOT --headless --path . -s res://tests/feud_repeat_test.gd

const D = preload("res://scripts/feud/feud_data.gd")
var fails := 0
var count := 0

func ok(good: bool, what: String) -> void:
	count += 1
	if not good:
		fails += 1
	print("[feud-repeat] %s %s" % ["OK  " if good else "FAIL", what])

## Runs with full stores until `n` men in all have come out.
func out(sim: FeudSim, n: int) -> void:
	var stop := sim.time + 900.0
	while sim.sides[0].stats.trained < n and sim.time < stop:
		sim.sides[0].iron = 1000.0
		sim.sides[0].food = 5000.0
		sim.step()

func house(sim: FeudSim, type: int) -> FeudSim.Building:
	var b := sim._add_building(0, type, sim.snap(type, FeudMap.center(FeudMap.base(0)) + Vector2(16, 14)))
	b.progress = 1.0
	b.hp = b.hp_max
	return b

func fresh() -> FeudSim:
	var sim := FeudSim.new()
	sim.start(3)
	return sim

func _initialize() -> void:
	const S := D.Unit.SPEARS
	const A := D.Unit.ARCHERS
	const M := D.Unit.MASONS
	var sim := fresh()
	var y := house(sim, D.Build.YARD)
	sim.train(y.id, S, true)
	sim.train(y.id, M)
	sim.train(y.id, A, true)
	ok(y.loops == [true, false, true], "each order repeats or not")
	out(sim, 1)
	ok(y.queue == [M, A, S] and y.loops == [false, true, true], "a repeating one goes to the end")
	out(sim, 2)
	ok(y.queue == [A, S] and y.loops == [true, true], "one trained once is gone")
	out(sim, 6)
	ok(y.queue == [A, S] and y.loops == [true, true], "the order stays the same, round after round")
	sim.train(y.id, M)
	sim.untrain(y.id, 1)
	ok(y.queue == [A, M] and y.loops == [true, false], "taking one off leaves the others as they are")
	sim.untrain(y.id, 0)
	out(sim, 7)
	ok(y.queue.is_empty() and y.loops.is_empty(), "with the repeating ones cancelled the list runs out")

	sim.train(y.id, S)
	sim.train(y.id, A)
	sim.set_again(y.id, true)
	sim.train(y.id, M)
	ok(y.loops == [true, true, true], "repeat all: what is there and what comes later")
	out(sim, 10)
	ok(y.queue == [S, A, M], "a whole round, and it starts anew")
	sim.set_again(y.id, false)
	sim.train(y.id, S)
	ok(y.loops == [false, false, false, false], "off: nothing repeats")
	out(sim, 14)
	ok(y.queue.is_empty(), "and the list runs out")

	for i in 25:
		sim.train(y.id, S if i % 2 == 0 else A, true)
	ok(y.queue.size() == 20 and y.loops.size() == 20, "no more than twenty on the list")
	out(sim, 17)
	ok(y.queue.size() == 20 and y.loops.count(true) == 20, "and a full one goes on repeating")

	var works := fresh()
	var smithy := house(works, D.Build.SMITHY)
	works.set_again(smithy.id, true)
	works.train(smithy.id, D.SMITH, true)
	works.set_again(smithy.id, true)
	ok(smithy.loops == [false], "the smith's crafts never repeat")
	var stop := works.time + 600.0
	while works.sides[0].craft[0] == 0 and works.time < stop:
		works.sides[0].iron = 1000.0
		works.sides[0].food = 5000.0
		works.step()
	ok(works.sides[0].craft[0] == 1 and smithy.queue.is_empty() and smithy.loops.is_empty(), "one level, and his list is empty")
	_early()
	print("[feud-repeat] %s" % ("all %d passed" % count if fails == 0 else "%d of %d FAILED" % [fails, count]))
	quit(0 if fails == 0 else 1)

## Orders given to a house that is still being built.
func _early() -> void:
	const S := D.Unit.SPEARS
	const A := D.Unit.ARCHERS
	var sim := fresh()
	var y := house(sim, D.Build.YARD)
	y.progress = 0.5
	ok(sim.train(y.id, S) and sim.train(y.id, A, true) and sim.train(y.id, S), "a half-built yard takes orders")
	ok(not sim.train(y.id, D.Unit.KNIGHTS), "but only for what it trains")
	sim.untrain(y.id, 2)
	ok(y.queue == [S, A] and y.loops == [false, true], "and gives them up again")
	ok(sim.train(y.id, A, false, true) and y.queue == [A, S, A] and y.loops == [false, false, true], "next, while nothing is at work, is first")
	sim.untrain(y.id, 0)
	var iron: float = sim.sides[0].iron
	sim.units.clear()   # nobody builds
	sim.add_unit(0, D.Unit.LORD, FeudMap.center(FeudMap.base(0)) + Vector2(-20, 0))
	for i in 50:
		sim.step()
	ok(not y.done() and y.train == 0.0 and y.queue.size() == 2 and sim.sides[0].iron >= iron, "they wait and cost nothing until it stands")
	var men := []
	for i in 4:
		men.append(sim.add_unit(0, D.Unit.MASONS, y.pos + Vector2(-9, i * 1.5)).id)
	sim.order_help(men, y.id)
	var stop := sim.time + 600.0
	while not y.done() and sim.time < stop:
		sim.sides[0].iron = 1000.0
		sim.sides[0].food = 5000.0
		sim.step()
	ok(y.done() and y.train == 0.0, "the last work on the walls trains nobody")
	sim.step()
	ok(y.train > 0.0, "one step after it stands the first is at work")
	out(sim, 2)
	ok(sim.sides[0].stats.trained >= 2 and y.queue == [A], "both come out, the repeating one goes on")

	var busy := fresh()
	var b := house(busy, D.Build.YARD)
	for what: int in [S, S, S]:
		busy.train(b.id, what)
	for i in 20:
		busy.step()
	var work := b.train
	ok(busy.train(b.id, A, true, true) and b.queue == [S, A, S, S] and b.loops == [false, true, false, false] and work > 0.0 and b.train == work, "next: behind the one at work, ahead of the rest, no work lost")
	while b.queue.size() < 20:
		busy.train(b.id, S)
	ok(not busy.train(b.id, A, false, true) and b.queue.size() == 20 and b.loops.size() == 20, "nor does next go past twenty")

	var works := fresh()
	var smithy := house(works, D.Build.SMITHY)
	smithy.progress = 0.5
	ok(works.train(smithy.id, D.SMITH) and not works.train(smithy.id, D.SMITH), "a half-built smithy takes a craft, once")
	smithy.progress = 1.0
	works.sides[0].iron = 1000.0
	works.sides[0].food = 5000.0
	works.step()
	ok(smithy.train > 0.0, "and starts on it when it stands")
