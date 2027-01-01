extends SceneTree
## Beltline's rules, headless and without the network (about 20 s):
##
##   $GODOT --headless --path . -s res://tests/belt_sim_test.gd
##
## Maps mirror each other, the starter line feeds the core, routes work and
## cross, machines make what they say, towers need ammo, a dead bot drops its
## metal and whoever is there first gets it, zones, reach and refunds hold,
## a war ends, and two sims fed the same commands (one restored from the
## other's packed state half way) agree on every checksum.

const D = preload("res://scripts/belt/belt_data.gd")
const Quit = preload("res://tests/test_quit.gd")
const K = D.K
const Op = BeltSim.Op
var _fails := 0
var _passes := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, what: String) -> void:
	if ok:
		_passes += 1
	else:
		_fails += 1
	print("[belt-test] %s %s" % ["OK  " if ok else "FAIL", what])

func _war(map_seed := 3) -> BeltSim:
	var s := BeltSim.new()
	s.start(BeltMap.generate(map_seed))
	s.step([[1, Op.JOIN, 0], [2, Op.JOIN, 1]])
	s.metal = [5000, 5000]
	return s

func _run_for(s: BeltSim, n: int) -> void:
	for i in range(n):
		s.step([])

func _first(s: BeltSim, team: int, kind: int) -> BeltSim.Building:
	for b in s.list:
		if b.team == team and b.kind == kind:
			return b
	return null

func _bot(s: BeltSim, team: int, kind: int, x: int, y: int, order := 0) -> BeltSim.Bot:
	var u := BeltSim.Bot.new()
	u.id = s.next_id
	s.next_id += 1
	u.team = team
	u.kind = kind
	u.x = x
	u.y = y
	u.px = x
	u.py = y
	u.hp = D.BOT_HP[kind]
	u.order = order
	s.bots.append(u)
	return u

func _run() -> void:
	_maps()
	_starter()
	_factory()
	_scrap()
	_towers()
	_limits()
	_war_ends()
	_lockstep()
	print("[belt-test] %s" % ("all %d passed" % _passes if _fails == 0 else "%d FAILED" % _fails))
	Quit.now(self, 1 if _fails > 0 else 0)

func _maps() -> void:
	var fair := true
	var ready := true
	for i in range(40):
		var m := BeltMap.generate(i)
		for y in range(BeltMap.H):
			for x in range(BeltMap.W / 2):
				fair = fair and m.at(x, y) == m.at(BeltMap.W - 1 - x, y)
		var s := BeltSim.new()
		s.start(m)
		ready = ready and _first(s, 0, K.SMELTER) != null and _first(s, 1, K.SMELTER) != null
	_check(fair, "40 maps are the same for both sides")
	_check(ready, "40 maps have a starter line on both sides")

func _starter() -> void:
	var s := BeltSim.new()
	s.start(BeltMap.generate(1))
	_run_for(s, 1200)
	_check(int(s.stats[0][4]) > 60 and absi(int(s.stats[0][4]) - int(s.stats[1][4])) <= 2, "the starter line earns, the same on both sides (%d / %d a minute)" % [s.stats[0][4], s.stats[1][4]])

func _factory() -> void:
	var s := _war()
	var sm := _first(s, 0, K.SMELTER)
	var at := BeltPlan.site(s, 0, K.FACTORY, Vector2i(sm.x + 5, sm.y - 3), 2)
	s.step([[-9, Op.JOIN, 0], [-9, Op.BUILD, K.FACTORY, at.x, at.y, D.B.RUNNER]])
	var f := s.at(at.x, at.y)
	_check(f != null and f.kind == K.FACTORY and int(s.metal[0]) <= 5000 - 200 + 5, "a factory goes up and is paid for")
	var path := BeltPlan.route(s, 0, Vector2i(sm.x, sm.y), at)
	_check(not path.is_empty(), "a route from smelter to factory exists")
	var cmd := [-9]
	cmd.append_array(BeltPlan.line_cmd(path))
	s.step([cmd])
	_run_for(s, 900)
	_check(s.army(0) >= 2, "plates on the belt become runners (%d in 45 s)" % s.army(0))
	_check(s.army(1) == 0, "and not for the other side")
	var before := int(s.metal[0])
	s.step([[-9, Op.REMOVE, at.x, at.y]])
	_check(s.at(at.x, at.y) == null and int(s.metal[0]) - before >= 150, "removing it pays three quarters back")

func _scrap() -> void:
	var s := _war()
	var u := _bot(s, 1, D.B.CRUSHER, 30 * D.U, 20 * D.U)
	u.hp = 0
	s.step([])
	_check(s.scraps.size() == 1 and s.scraps[0].amount == 32, "a dead crusher drops 32 metal")
	var sc := s.scraps[0]
	var m := int(s.metal[0])
	var d := s.drone(1)
	d.x = sc.x
	d.y = sc.y
	d.tx = d.x
	d.ty = d.y
	s.step([])
	_check(int(s.metal[0]) - m >= 32 and int(s.stats[0][3]) == 32, "the drone on the spot takes it: an attack that fails pays the defender")
	var w := _bot(s, 0, D.B.RUNNER, 40 * D.U, 20 * D.U)
	w.hp = 0
	s.step([])
	_run_for(s, D.SCRAP_TICKS + 2)
	_check(s.scraps.is_empty(), "scrap nobody fetches rusts away")

func _towers() -> void:
	var s := _war()
	s.step([[-9, Op.JOIN, 0]])
	var at := BeltPlan.site(s, 0, K.TURRET, Vector2i(22, 20), 1)
	s.step([[-9, Op.BUILD, K.TURRET, at.x, at.y, 0]])
	var t := s.at(at.x, at.y)
	_check(t != null and t.n == D.TURRET_START, "a gun tower comes with a little ammo")
	for i in range(8):
		_bot(s, 1, D.B.CRUSHER, (at.x + 4) * D.U, (at.y - 2) * D.U + i * 120, 0)
	_run_for(s, 200)
	_check(t.n == 0 or t.hp <= 0, "without ammo by belt it runs dry")

func _limits() -> void:
	var s := _war()
	_check(s.why_not(0, K.WALL, 66, 20) != "", "nobody builds on the enemy's side")
	var d := s.drone(1)
	var far := Vector2i(-1, -1)
	var near := BeltPlan.site(s, 0, K.WALL, Vector2i(d.x / D.U + 2, d.y / D.U + 2), 0)
	for x in range(36, 20, -1):
		if s.can_place(0, K.WALL, x, 20) and not s.in_reach(d, x, 20):
			far = Vector2i(x, 20)
			break
	s.step([[1, Op.BUILD, K.WALL, near.x, near.y, 0], [1, Op.BUILD, K.WALL, far.x, far.y, 0], [2, Op.REMOVE, near.x, near.y]])
	_check(s.at(near.x, near.y) != null, "a wall within reach stands; the enemy cannot remove it")
	_check(far.x > 0 and s.at(far.x, far.y) == null, "nothing goes up out of the drone's reach")
	s.metal = [0, 0]
	var two := BeltPlan.site(s, 0, K.WALL, near + Vector2i(2, 0), 0)
	s.step([[1, Op.BUILD, K.WALL, two.x, two.y, 0]])
	_check(s.at(two.x, two.y) == null, "no metal, no wall")
	s.step([[1, 99, -5, 1 << 40], [1, Op.BUILD, -3, -9, 900, 7], [1, Op.RECIPE, 5000, -2, 77], [1, Op.LINE, PackedInt32Array([-1, 5, 9, 1, 3])], [77, Op.ATTACK]])
	_check(s.winner == -1, "nonsense commands are ignored")

func _war_ends() -> void:
	var s := _war()
	s.core(1).hp = 5
	_bot(s, 0, D.B.RUNNER, s.core(1).cx() - 500, s.core(1).cy(), 1)
	for i in range(400):
		s.step([])
		if s.winner >= 0:
			break
	_check(s.winner == 0, "a core shot down ends the war")
	s = _war()
	s.core(0).hp -= 100
	s.tick = D.TIME_LIMIT - 2
	_run_for(s, 5)
	_check(s.winner == 1, "at the time limit the healthier core wins")

func _lockstep() -> void:
	var a := BeltSim.new()
	a.start(BeltMap.generate(6))
	var b := BeltSim.new()
	b.start(BeltMap.generate(6))
	var bots := [BeltBot.new(0, 2, 1), BeltBot.new(1, 1, 2)]
	var same := true
	var log: Array = [[[-1, Op.JOIN, 0], [-2, Op.JOIN, 1], [5, Op.JOIN, 0]]]
	a.step(log[0])
	b.step(log[0])
	var kills := 0
	for i in range(5000):
		var cmds: Array = bots[0].think(a)
		cmds.append_array(bots[1].think(a))
		a.step(cmds)
		b.step(cmds)
		if i == 2500:
			b = BeltSim.unpack(a.pack())
		if i % 50 == 0:
			same = same and a.checksum() == b.checksum()
	kills = int(a.stats[0][2]) + int(a.stats[1][2])
	_check(same and a.checksum() == b.checksum(), "two sims agree on every checksum over %d s, one restored half way (%d bots died, state %d bytes)" % [a.seconds(), kills, a.pack().size()])
