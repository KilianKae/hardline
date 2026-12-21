extends SceneTree
## Edgeline's headless checks (no network, no rendering): every arena
## builds and its spawns hold a marble still; no drift on tile seams; the
## dash and its cooldown; knocks, rams and bracing; bumpers; the turntable;
## the lotus plates tilting; the crumble's timing and determinism; client
## prediction replaying the host exactly; and bot rounds ending with one
## marble left. Exit code 1 on any failure.
##   $GODOT --headless --path . -s res://tests/sumo_sim_test.gd
##   ... -- --verbose     every check and per-arena round details

const P := preload("res://scripts/sumo/sumo_physics.gd")
const DT := 1.0 / 60.0

var _fails := 0
var _verbose := false

func _initialize() -> void:
	_verbose = "--verbose" in OS.get_cmdline_user_args()
	_arenas()
	_seams()
	_dash()
	_knocks()
	_bumpers()
	_turntable()
	_lotus()
	_crumble()
	_determinism()
	_prediction()
	_generator()
	_ladder()
	_variety()
	_check(_variety_done, "the variety checks all ran")
	# A script error inside _ladder would skip its checks silently: count that.
	_check(_ladder_done, "the ladder checks all ran")
	_bot_rounds()
	print("[sumo-test] %s (%d failures)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	preload("res://tests/test_quit.gd").now(self, 1 if _fails > 0 else 0)

func _check(ok: bool, what: String) -> void:
	if ok:
		if _verbose:
			print("  ok   ", what)
	else:
		_fails += 1
		print("  FAIL ", what)

func _marble(a: SumoArena, at: Vector3) -> P.SumoState:
	var st := P.SumoState.new()
	P.place(st, at)
	return st

func _run(st: P.SumoState, a: SumoArena, t0: float, ticks: int, push := Vector2.ZERO, buttons := 0) -> float:
	var t := t0
	for _i in range(ticks):
		t += DT
		P.step(st, push, DT, a, t, buttons)
	return t

# --- Arenas --------------------------------------------------------------------------

func _arenas() -> void:
	print("[sumo-test] arenas")
	for id: String in SumoArena.ids():
		var a := SumoArena.make(id, 7)
		print("  ", a.describe())
		_check(a.tiles.size() > 150, "%s has a ring of tiles (%d)" % [id, a.tiles.size()])
		for n in [2, 5, 8]:
			for slot in range(n):
				var st := _marble(a, a.spawn(slot, n))
				_run(st, a, 0.0, 90)
				_check(st.alive() and st.grounded, "%s spawn %d of %d stands on the ring" % [id, slot, n])
				# Lotus plates tilt and the turntable turns, so only stone-like rings must hold still.
				if id in ["stone", "garden", "frost"]:
					_check(Vector2(st.vel.x, st.vel.z).length() < 0.05, "%s spawn %d of %d holds still" % [id, slot, n])

## A marble left alone on a flat ring does not creep across tile seams.
func _seams() -> void:
	print("[sumo-test] seams")
	var a := SumoArena.make("stone", 3, false)
	for at in [Vector3(0.75, 0.6, 0.75), Vector3(0.0, 0.6, 0.0), Vector3(2.25, 0.6, -0.75), Vector3(-3.0, 0.6, 1.5)]:
		var st := _marble(a, at)
		_run(st, a, 0.0, 300)
		var moved := Vector2(st.pos.x - at.x, st.pos.z - at.z).length()
		_check(moved < 0.02, "a marble on a seam at %s stays put (moved %.4f m)" % [str(at), moved])
	# Rolling straight across many seams keeps its line.
	var st := _marble(a, Vector3(-6.0, 0.6, 0.37))
	_run(st, a, 0.0, 20)
	st.vel = Vector3(5.0, 0.0, 0.0)
	_run(st, a, 0.0, 90)
	_check(absf(st.pos.z - 0.37) < 0.05, "a marble rolling across seams keeps its line (z drift %.4f)" % absf(st.pos.z - 0.37))

func _dash() -> void:
	print("[sumo-test] dash")
	var a := SumoArena.make("stone", 1, false)
	var st := _marble(a, Vector3(-5.0, 0.6, 0.0))
	_run(st, a, 0.0, 30)
	P.step(st, Vector2(1, 0), DT, a, 1.0, P.BTN_DASH)
	_check(st.events & P.EV_DASH != 0, "the dash button dashes")
	_check(st.vel.x > P.DASH_SPEED * 0.85, "a dash from rest is a burst (%.1f m/s)" % st.vel.x)
	_check(st.ram > 0.0 and st.dash_cd > P.DASH_COOLDOWN - 0.1, "and makes a ram with the cooldown running")
	P.step(st, Vector2(1, 0), DT, a, 1.0 + DT, P.BTN_DASH)
	_check(st.events & P.EV_DASH == 0, "no second dash during the cooldown")
	var t := _run(st, a, 1.0, int(P.DASH_COOLDOWN / DT) + 2)
	P.step(st, Vector2(0, 1), DT, a, t + DT, P.BTN_DASH)
	_check(st.events & P.EV_DASH != 0, "the dash is back after %.1f s" % P.DASH_COOLDOWN)
	# A frozen marble (countdown) cannot dash.
	var fr := _marble(a, Vector3(3.0, 0.6, 3.0))
	_run(fr, a, 0.0, 20)
	fr.frozen = true
	P.step(fr, Vector2(1, 0), DT, a, 1.0, P.BTN_DASH)
	_check(fr.events & P.EV_DASH == 0 and fr.vel.length() < 0.1, "no dash while frozen")

## Two marbles meeting: [speed of a after, speed of b after] along x.
func _collide(a_vel: float, a_ram: bool, a_push: float, b_push: float) -> Array:
	var ar := SumoArena.make("stone", 1, false)
	var a := _marble(ar, Vector3(-0.6, 0.6, 0.0))
	var b := _marble(ar, Vector3(0.6 - 0.01, 0.6, 0.0))
	_run(a, ar, 0.0, 10)
	_run(b, ar, 0.0, 10)
	a.pos.x = -P.RADIUS + 0.01
	b.pos.x = P.RADIUS - 0.01
	a.vel = Vector3(a_vel, 0, 0)
	b.vel = Vector3.ZERO
	a.ram = P.RAM_TIME if a_ram else 0.0
	a.push = Vector2(a_push, 0)
	b.push = Vector2(b_push, 0)
	var s := P.knock(a, b)
	return [a.vel.x, b.vel.x, s]

func _knocks() -> void:
	print("[sumo-test] knocks")
	var plain := _collide(6.0, false, 0.0, 0.0)
	_check(plain[2] > 0.0, "touching marbles knock")
	_check(absf(plain[0] + plain[1] - 6.0) < 0.05, "a plain knock keeps momentum (%.2f + %.2f)" % [plain[0], plain[1]])
	_check(plain[1] > plain[0], "and hands it on (%.2f -> %.2f)" % [plain[0], plain[1]])
	var ram := _collide(6.0, true, 0.0, 0.0)
	_check(ram[1] > plain[1] + 0.1, "a ram launches the rival further (%.2f vs %.2f)" % [ram[1], plain[1]])
	_check(ram[0] > plain[0] + 0.5, "and the rammer ploughs on (%.2f vs %.2f)" % [ram[0], plain[0]])
	var brace := _collide(6.0, false, 0.0, -1.0)
	_check(brace[1] < plain[1] - 0.3, "a marble pushing back takes less (%.2f vs %.2f)" % [brace[1], plain[1]])
	var lean := _collide(6.0, false, 1.0, 0.0)
	_check(lean[1] > plain[1] + 0.3, "leaning into a knock hits harder (%.2f vs %.2f)" % [lean[1], plain[1]])
	# The client's own marble against a remote it cannot move.
	var ar := SumoArena.make("stone", 1, false)
	var a := _marble(ar, Vector3(-P.RADIUS + 0.01, 0.6, 0.0))
	var b := _marble(ar, Vector3(P.RADIUS - 0.01, 0.6, 0.0))
	a.vel = Vector3(4, 0, 0)
	P.knock(a, b, true)
	_check(b.vel.length() < 1e-6 and a.vel.x < 4.0, "a static knock moves only the predicted marble")

func _bumpers() -> void:
	print("[sumo-test] bumpers")
	var a := SumoArena.make("garden", 1, false)
	_check(a.bumpers.size() >= 5, "the garden has bumpers (%d)" % a.bumpers.size())
	var bp: SumoArena.Bumper = a.bumpers[0]
	var st := _marble(a, Vector3(bp.pos.x - 3.0, 0.6, bp.pos.y))
	_run(st, a, 0.0, 20)
	st.vel = Vector3(3.0, 0, 0)
	var hit := false
	var t := 0.0
	for _i in range(90):
		t += DT
		P.step(st, Vector2.ZERO, DT, a, t)
		if st.events & P.EV_BUMPER:
			hit = true
			break
	_check(hit, "rolling into a bumper hits it")
	_check(st.vel.x < -P.BUMPER_KICK * 0.9, "and it flings the marble back hard (%.1f m/s)" % st.vel.x)

func _turntable() -> void:
	print("[sumo-test] turntable")
	var a := SumoArena.make("turntable", 1, false)
	_check(a.spin != 0.0 and a.arm != null and a.post != null, "the turntable has a spin, an arm and a post")
	var st := _marble(a, Vector3(2.4, 0.6, 0.0))
	var ang0 := atan2(st.pos.z, st.pos.x)
	var t := _run(st, a, 0.0, 180)
	var ang1 := atan2(st.pos.z, st.pos.x)
	_check(st.alive(), "a marble on the table stays on")
	_check(absf(wrapf(ang1 - ang0, -PI, PI)) > 0.25, "and is carried round (%.2f rad)" % wrapf(ang1 - ang0, -PI, PI))
	# The arm sweeps a still marble off its spot.
	var b := _marble(a, Vector3(0.0, 0.6, 1.6))
	var start := Vector2(b.pos.x, b.pos.z)
	_run(b, a, t, 300)
	_check(Vector2(b.pos.x, b.pos.z).distance_to(start) > 0.5 or not b.alive(), "the arm moves marbles near the post")

func _lotus() -> void:
	print("[sumo-test] lotus")
	var a := SumoArena.make("lotus", 1, false)
	_check(a.plates == 4, "the lotus has four plates")
	# Somewhere in a tilt period a marble on a plate starts rolling.
	var st := _marble(a, Vector3(6.0, 0.6, 0.5))
	var peak := 0.0
	var t := 0.0
	for _i in range(int(SumoArena.TILT_PERIOD / DT)):
		t += DT
		P.step(st, Vector2.ZERO, DT, a, t)
		peak = maxf(peak, Vector2(st.vel.x, st.vel.z).length())
	_check(peak > 0.8, "a plate tilts a still marble into rolling (peak %.2f m/s)" % peak)

func _crumble() -> void:
	print("[sumo-test] crumble")
	var a := SumoArena.make("stone", 5)
	_check(a.floor_ok(Vector2(10.0, 0.0), SumoArena.GRACE - 0.1), "the rim stands through the grace time")
	_check(a.floor_ok(Vector2.ZERO, SumoArena.SHRINK_END - 8.0), "the middle stands late")
	_check(not a.floor_ok(Vector2(10.0, 0.0), SumoArena.SHRINK_END - 8.0), "the rim is gone late")
	_check(not a.floor_ok(Vector2.ZERO, SumoArena.SHRINK_END + 3.0), "nothing stands after the end")
	_check(a.safe_radius(SumoArena.GRACE + 20.0) < a.safe_radius(SumoArena.GRACE), "the safe radius shrinks")
	# Tiles go in from the outside: a later drop never lies outside an earlier one by much.
	var order_ok := true
	for tl: SumoArena.Tile in a.tiles:
		if tl.dist < 3.0 and tl.drop_at < SumoArena.GRACE + 25.0:
			order_ok = false
	_check(order_ok, "the middle tiles drop last")
	# A marble standing on the rim falls when its tile goes.
	var st := _marble(a, Vector3(9.75, 0.6, 0.75))
	_run(st, a, 0.0, 30)
	var t := _run(st, a, 0.5, int(SumoArena.SHRINK_END / DT))
	_check(not st.alive(), "a marble left on the rim falls with it (t %.1f)" % t)
	# No crumble (warm-up): the rim stays.
	var w := SumoArena.make("stone", 5, false)
	_check(w.floor_ok(Vector2(10.0, 0.0), SumoArena.SHRINK_END), "without crumble the rim stays")

## Same arena, seed and inputs: the same result, bit for bit.
func _determinism() -> void:
	print("[sumo-test] determinism")
	for id: String in SumoArena.ids():
		var r1 := _replay(id)
		var r2 := _replay(id)
		_check(r1 == r2, "%s: the same round twice ends the same (%s)" % [id, str(r1).left(60)])

func _replay(id: String) -> Array:
	var a := SumoArena.make(id, 42)
	var sts: Array = []
	var bots: Array = []
	for i in range(4):
		sts.append(_marble(a, a.spawn(i, 4)))
		bots.append(SumoBot.new(1, 500 + i))
	for tick in range(1, 60 * 25):
		var t := tick * DT
		for i in range(4):
			var st: P.SumoState = sts[i]
			st.frozen = t < 1.0
			var rivals := {}
			for k in range(4):
				if k != i:
					rivals[k] = sts[k]
			var out: Array = bots[i].think(st, a, rivals, t, DT)
			P.step(st, out[0], DT, a, t, out[1])
		P.knock_all(sts)
	return sts.map(func(s: P.SumoState) -> Vector3: return s.pos)

## The client predicts its own marble from its inputs; the host steps the same
## inputs late; on each snapshot the client rewinds and replays. With no other
## marbles the replay must land exactly on the host's state.
func _prediction() -> void:
	print("[sumo-test] prediction and reconciliation")
	for id: String in ["stone", "lotus", "turntable"]:
		var a := SumoArena.make(id, 9)
		var bot := SumoBot.new(2, 9)
		var host := _marble(a, a.spawn(0, 2))
		var pred := _marble(a, a.spawn(0, 2))
		var phantom := _marble(a, a.spawn(1, 2))
		var lag := 4
		var history := {}
		var to_host: Array = []
		var to_client: Array = []
		var worst := 0.0
		var dashes := 0
		for tick in range(1, 1200):
			var t := tick * DT
			pred.frozen = t < 1.0
			host.frozen = pred.frozen
			var out: Array = bot.think(pred, a, {1: phantom}, t, DT)
			history[tick] = out
			P.step(pred, out[0], DT, a, t, out[1])
			to_host.append([tick + lag, tick, out])
			while not to_host.is_empty() and int(to_host[0][0]) <= tick:
				var m: Array = to_host.pop_front()
				var k: int = m[1]
				host.frozen = k * DT < 1.0
				P.step(host, m[2][0], DT, a, k * DT, m[2][1])
				if host.events & P.EV_DASH:
					dashes += 1
				if k % 2 == 0:
					var copy := P.SumoState.new()
					copy.copy_from(host)
					to_client.append([tick + lag, k, copy])
			while not to_client.is_empty() and int(to_client[0][0]) <= tick:
				var s: Array = to_client.pop_front()
				var acked: int = s[1]
				var before := pred.pos
				pred.copy_from(s[2])
				for k in range(acked + 1, tick + 1):
					pred.frozen = k * DT < 1.0
					P.step(pred, history[k][0], DT, a, k * DT, history[k][1])
				worst = maxf(worst, before.distance_to(pred.pos))
				for k in history.keys():
					if int(k) <= acked:
						history.erase(k)
			if not host.alive():
				break
		_check(worst < 1e-4, "%s: replayed prediction matches the host (worst %.6f m)" % [id, worst])
		_check(dashes > 0, "%s: and it dashed on the way (%d)" % [id, dashes])

# --- Generated rings ---------------------------------------------------------------

## 200 seeds at every size: each builds a valid ring (or the stone fallback,
## rarely), the same twice, the same straight from the host's attempt, with
## fair spawns that stand still, in real variety, quickly.
func _generator() -> void:
	print("[sumo-test] generated rings")
	var combos := {}
	var names := {}
	var fallbacks := 0
	var times: Array = []
	var bad_spawn := 0
	var spawn_checks := 0
	for s in range(1, 201):
		for size in [0, 1, 2]:
			var t0 := Time.get_ticks_usec()
			var a := SumoArena.make(SumoArena.GEN, s, true, size)
			times.append((Time.get_ticks_usec() - t0) / 1000.0)
			if a.gen_attempt < 0:
				fallbacks += 1
				continue
			var p := a.plan
			combos[[p.shape.type, p.shape.has("hole"), p.mid, p.field, p.crumble.type]] = true
			names[a.name] = true
			_check(SumoGen.problems(a, size).is_empty(), "seed %d size %d passes its own checks" % [s, size])
			if s <= 3:
				var again := SumoArena.make(SumoArena.GEN, s, true, size)
				_check(again.geometry_hash() == a.geometry_hash(), "seed %d size %d builds the same twice" % [s, size])
				var direct := SumoArena.make(SumoArena.GEN, s, true, size, a.gen_attempt)
				_check(direct.geometry_hash() == a.geometry_hash(), "seed %d size %d: the host's attempt rebuilds the same ring" % [s, size])
			if s % 10 == 0:
				for n: int in SumoGen.SIZE_COUNTS[size]:
					for slot in range(n):
						spawn_checks += 1
						var st := _marble(a, a.spawn(slot, n))
						_run(st, a, 0.0, 60)
						# (A tilting plate may lift it off for a tick: still there.)
						if not (st.alive() and a.tile_index(Vector2(st.pos.x, st.pos.z)) >= 0):
							bad_spawn += 1
	times.sort()
	_check(fallbacks <= 6, "at most 1%% of rings fall back to stone (%d of 600)" % fallbacks)
	_check(combos.size() >= 60, "real variety: %d different shape/middle/field/crumble mixes, %d names" % [combos.size(), names.size()])
	_check(bad_spawn == 0, "every checked spawn stands on its ring (%d of %d failed)" % [bad_spawn, spawn_checks])
	_check(float(times[times.size() / 2]) < 60.0, "a ring builds quickly (median %.0f ms, p95 %.0f, max %.0f)" % [times[times.size() / 2], times[times.size() * 95 / 100], times[-1]])
	print("  600 rings: %d mixes, %d names, %d fallbacks; build median %.0f ms, p95 %.0f ms, max %.0f ms" % [
		combos.size(), names.size(), fallbacks, times[times.size() / 2], times[times.size() * 95 / 100], times[-1]])
	# A different generator version would build different rings: it is in the seed.
	_check(SumoGen.plan(5, 1, 0).hash() != SumoGen.plan(6, 1, 0).hash(), "different seeds, different plans")

# --- Quick play's SkillLadder -----------------------------------------------------

var _variety_done := false

## A match's rings in a row: the host skips a seed whose ring has the last
## two rings' shape family or theme (SumoServer._varied). 50 matches of 6
## rings at the 3-marble size, against plain seeds in turn.
func _variety() -> void:
	print("[sumo-test] ring variety in a match")
	var srv: GDScript = load("res://scripts/sumo/sumo_server.gd")
	var plain := {"shape": 0, "theme": 0, "frost": 0}
	var varied := {"shape": 0, "theme": 0, "frost": 0}
	var rings := 0
	for m in range(50):
		var s := 1000 + m * 37
		var recent: Array = []
		var s2 := s
		var last_plain: Array = []
		for i in range(6):
			rings += 1
			var a: SumoArena = srv.call("_varied", SumoArena.GEN, s2, 0, recent)
			var look: Array = srv.call("look_of", a)
			for old: Array in recent:
				varied.shape += int(old[0] == look[0])
				varied.theme += int(old[1] == look[1])
			varied.frost += int(look[1] == "frost")
			recent.append(look)
			if recent.size() > 2:
				recent.pop_front()
			s2 = srv.call("_step_seed", a.arena_seed)
			var b := SumoArena.make(SumoArena.GEN, s, true, 0)
			var lb: Array = srv.call("look_of", b)
			for old: Array in last_plain:
				plain.shape += int(old[0] == lb[0])
				plain.theme += int(old[1] == lb[1])
			plain.frost += int(lb[1] == "frost")
			last_plain.append(lb)
			if last_plain.size() > 2:
				last_plain.pop_front()
			s = srv.call("_step_seed", s)
	print("  %d rings: repeats within two rings, plain seeds: %d shapes, %d themes (%d frost); varied: %d shapes, %d themes (%d frost)" % [
		rings, plain.shape, plain.theme, plain.frost, varied.shape, varied.theme, varied.frost])
	_check(int(varied.shape) + int(varied.theme) <= rings / 50, "a match's rings differ from the last two (%d repeats in %d rings)" % [int(varied.shape) + int(varied.theme), rings])
	_check(int(varied.frost) * 5 <= rings, "ice-blue is at most one ring in five (%d of %d)" % [int(varied.frost), rings])
	_variety_done = true

var _ladder_done := false

func _ladder() -> void:
	print("[sumo-test] quick play ladder")
	# Loaded now, not named: SumoConfig uses the Settings autoload, which a
	# test script's own compile can't see yet.
	var cfg: GDScript = load("res://scripts/sumo/sumo_config.gd")
	var id := str(cfg.get("LADDER_ID"))
	SkillLadder.reset_for_tests()
	var was_quick: bool = cfg.get("quick")
	cfg.set("quick", true)
	var skill := func() -> int: return int(cfg.call("bot_skill"))
	var count := func() -> int: return int(cfg.call("bot_count"))
	_check(skill.call() == SumoBot.ROOKIE and count.call() == 2 and int(cfg.call("match_wins")) == 3, "a newcomer's quick play: 2 rookies, first to 3 (%d, %d)" % [skill.call(), count.call()])
	SkillLadder.report(id, true)
	_check(skill.call() == 0 and count.call() == 2, "a win steps up: 2 easy bots (%d, %d)" % [skill.call(), count.call()])
	SkillLadder.report(id, true)
	SkillLadder.report(id, true)
	_check(skill.call() == 1 and count.call() == 3, "the top rung: 3 normal bots (%d, %d)" % [skill.call(), count.call()])
	SkillLadder.report(id, false)
	SkillLadder.report(id, false)
	_check(skill.call() == 0, "two losses step back down (%d)" % skill.call())
	cfg.set("quick", false)
	_check(skill.call() != SumoBot.ROOKIE and count.call() == int(cfg.get("bots")) and int(cfg.call("match_wins")) == int(cfg.get("wins")), "custom games keep the player's own level, bots and match length")
	cfg.set("quick", was_quick)
	# A rookie still plays: it moves, and stays on a plain ring for a while.
	var a := SumoArena.make("stone", 3)
	var st := _marble(a, a.spawn(0, 2))
	var foe := _marble(a, a.spawn(1, 2))
	var bot := SumoBot.new(SumoBot.ROOKIE, 3)
	var moved := 0.0
	for tick in range(1, 20 * 60):
		var t := tick * DT
		st.frozen = t < 1.0
		var out: Array = bot.think(st, a, {1: foe}, t, DT)
		P.step(st, out[0], DT, a, t, out[1])
		moved += Vector2(st.vel.x, st.vel.z).length() * DT
	_check(st.alive() and moved > 5.0, "a rookie rolls about and stays on (moved %.0f m)" % moved)
	_ladder_done = true

# --- Bots ----------------------------------------------------------------------------

func _bot_rounds() -> void:
	print("[sumo-test] bot rounds")
	for id: String in SumoArena.ids():
		for n in [2, 8]:
			var r := _round(id, n, 11 + n)
			_check(r.alive <= 1, "%s: %d bots, the round ends with %d left (%.1f s)" % [id, n, r.alive, r.time])
			_check(r.time > 8.0, "%s: %d bots, and it isn't over in a blink (%.1f s)" % [id, n, r.time])
			_check(r.knocks > 0, "%s: %d bots knock each other (%d)" % [id, n, r.knocks])
			print("  %s, %d bots: %.1f s, %d dashes, %d knocks" % [id, n, r.time, r.dashes, r.knocks])
	# Skill tells: a hard bot beats an easy one more often than not.
	var hard := 0
	for k in range(10):
		var r := _round(SumoArena.ids()[k % SumoArena.ids().size()], 2, 300 + k, [2, 0])
		if r.winner == 0:
			hard += 1
	_check(hard >= 6, "a hard bot beats an easy one most of the time (%d of 10)" % hard)

func _round(id: String, n: int, seed_v: int, skills := []) -> Dictionary:
	var a := SumoArena.make(id, seed_v)
	var sts: Array = []
	var bots: Array = []
	for i in range(n):
		sts.append(_marble(a, a.spawn(i, n)))
		bots.append(SumoBot.new(skills[i] if i < skills.size() else 1, seed_v * 100 + i))
	var alive := n
	var dashes := 0
	var knocks := 0
	var t := 0.0
	var last := -1
	for tick in range(1, 100 * 60):
		t = tick * DT
		for i in range(n):
			var st: P.SumoState = sts[i]
			st.frozen = t < 3.0
			if not st.alive():
				continue
			var rivals := {}
			for k in range(n):
				if k != i:
					rivals[k] = sts[k]
			var out: Array = bots[i].think(st, a, rivals, t, DT)
			P.step(st, out[0], DT, a, t, out[1])
			if st.events & P.EV_DASH:
				dashes += 1
			if st.events & P.EV_FALL:
				st.out = true
				alive -= 1
				last = i
		for h: Array in P.knock_all(sts.filter(func(s: P.SumoState) -> bool: return s.alive())):
			if float(h[2]) > 2.0:
				knocks += 1
		if alive <= 1:
			break
	var winner := last
	for i in range(n):
		if (sts[i] as P.SumoState).alive():
			winner = i
	return {"alive": alive, "time": t, "dashes": dashes, "knocks": knocks, "winner": winner}
