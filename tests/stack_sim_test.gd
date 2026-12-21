extends SceneTree
## Teeterline headless, no network:
##   $GODOT --headless --path . -s res://tests/stack_sim_test.gd
## Checks the piece geometry and the deal, that a dropped block lands and
## settles on the plinth, that the piece in play won't move into the tower,
## that a block off the edge is lost (and costs a survival life), clean and
## messy placements, the hexes on the tower, the host's checks (its own
## height reading, lives from missing pieces, refused finishes, hex charge
## and routing), and that bots build a sensible tower: few blocks lost, a
## race finished in time. Exit code 1 on any failure.

var _quitting := false
## Script and engine errors during the run fail the test.
var _watch = preload("res://tests/stack_error_watch.gd").new()
var failures: Array[String] = []
var world: SubViewport
var _steps: Array = []
var _step_i := 0
var _wait := 0
var _phase_t := 0.0

func _initialize() -> void:
	OS.add_logger(_watch)
	_geometry()
	_deal()
	world = StackWorld.make()
	root.add_child(world)
	_server_checks()
	_ladder()
	_callouts()
	# Physics checks run over physics frames, one after the other.
	_steps = [_t_land, _t_blocked, _t_lost, _t_clean, _t_curses, _t_bots_race, _t_bots_survival]
	physics_frame.connect(_tick)

func check(ok: bool, what: String) -> void:
	if not ok:
		failures.append(what)
		print("[stack-test] FAIL: ", what)

func _finish() -> void:
	if failures.is_empty():
		print("[stack-test] all passed")
	_quit(0 if failures.is_empty() else 1)

# --- Pure checks --------------------------------------------------------------------

## At most two callouts on a pane: the newest replaces the oldest, a tagged
## one replaces its own tag, and HEX READY can be taken down when sent.
func _callouts() -> void:
	var lv := StackLocal.new()
	lv.big("HEX READY: RUSH", Color.WHITE, 0.0, 3.2, "press E", "ready")
	lv.big("FROST FROM GABLE!", Color.WHITE, 0.1, 2.6, "next piece is ice", "hit")
	lv.big("-1 ♥", Color.WHITE, 0.2, 1.8, "slid off", "life")
	check(lv.bigs.size() == StackLocal.MAX_CALLOUTS and StackLocal.MAX_CALLOUTS == 2, "callouts capped at 2 (%d)" % lv.bigs.size())
	check(str(lv.bigs[0][0]) == "FROST FROM GABLE!" and str(lv.bigs[1][0]) == "-1 ♥", "the newest callout replaces the oldest")
	lv.big("BLOAT FROM CORBEL!", Color.WHITE, 0.3, 2.6, "next piece is huge", "hit")
	check(lv.bigs.size() == 2 and str(lv.bigs[0][0]) == "-1 ♥" and str(lv.bigs[1][0]) == "BLOAT FROM CORBEL!", "a tagged callout replaces its own tag")
	lv.big("HEX READY: GUST", Color.WHITE, 0.4, 1.6, "press E", "ready")
	lv.drop_big("ready")
	check(lv.bigs.size() == 1 and str(lv.bigs[0][0]) == "BLOAT FROM CORBEL!", "HEX READY comes down when the hex is sent")

## Quick play follows the SkillLadder; custom games keep the picked skill.
func _ladder() -> void:
	# Loaded at run time: naming StackConfig here would compile it before the
	# autoloads exist.
	var C = load("res://scripts/stack/stack_config.gd")
	var L = load("res://scripts/app/skill_ladder.gd")
	L.reset_for_tests()
	var keep := [C.quick, C.skill, C.bots]
	C.skill = 2
	C.bots = 0
	C.quick = true
	check(C.bot_skill() == 0, "a newcomer's quick game has easy bots")
	check(C.bot_count() == 3, "quick play never runs without bots")
	L.report("stack", true)
	check(C.bot_skill() == 1, "a quick win steps the bots up")
	C.quick = false
	check(C.bot_skill() == 2 and C.bot_count() == 0, "custom games keep the picked skill and bots")
	C.quick = keep[0]
	C.skill = keep[1]
	C.bots = keep[2]
	L.reset_for_tests()

func _geometry() -> void:
	for k in range(StackPieces.COUNT):
		var cs := StackPieces.cells(k)
		check(cs.size() == 4, "piece %d has 4 cells" % k)
		# Quarter turns keep cells on the half-cell grid.
		for r in range(4):
			for c in StackPieces.world_cells(k, Vector2.ZERO, -r * PI * 0.5):
				var fx := fposmod(c.x * 2.0, 1.0)
				var fy := fposmod(c.y * 2.0, 1.0)
				check(minf(fx, 1.0 - fx) < 0.01 and minf(fy, 1.0 - fy) < 0.01, "piece %d turn %d off the half grid: %s" % [k, r, c])
	# A flat bar at y 0.5 reaches 1.0; bloated half again.
	check(absf(StackPieces.top_of(StackPieces.Kind.BAR, Vector2(0, 0.5), 0.0) - 1.0) < 0.001, "bar top")
	check(absf(StackPieces.top_of(StackPieces.Kind.BAR, Vector2(0, 0.75), 0.0, StackPieces.F_BLOAT) - 1.5) < 0.001, "bloated bar top")
	# Heights from rows: active and lost pieces do not count.
	var rows := PackedFloat32Array([0, StackPieces.Kind.SQUARE, 0.0, 1.0, 0.0, 0,
		1, StackPieces.Kind.BAR, 0.0, 9.0, 0.0, StackPieces.F_ACTIVE,
		2, StackPieces.Kind.BAR, 0.0, 6.0, 0.0, StackPieces.F_LOST])
	check(absf(StackPieces.tower_height(rows) - 2.0) < 0.001, "tower height ignores active and lost pieces")
	check(StackPieces.settled_count(rows) == 1, "settled count")
	check(StackTower._flat(0.02) and StackTower._flat(PI * 0.5 - 0.03) and not StackTower._flat(0.5), "flat test")

func _deal() -> void:
	var a := StackPieces.deal(77, 70)
	var b := StackPieces.deal(77, 70)
	check(a == b, "the deal is the same from the same seed")
	check(StackPieces.deal(78, 70) != a, "another seed deals differently")
	for bag in range(10):
		var seen := {}
		for i in range(7):
			seen[a[bag * 7 + i]] = true
		check(seen.size() == 7, "bag %d has all seven" % bag)
	for i in range(1, a.size()):
		check(a[i] != a[i - 1], "no shape twice in a row (at %d)" % i)

func _server_checks() -> void:
	var S: GDScript = load("res://scripts/stack/stack_server.gd")
	var host_node := Node.new()
	var srv = S.new(host_node)
	var id := 5
	srv._join(id, "Tester", false, true)
	srv._join(6, "Rival", false, true)
	srv._start_countdown()
	srv._go()
	var me = srv.players[id]
	# Height: the host reads the rows, whatever the claimed number.
	var rows := PackedFloat32Array([0, StackPieces.Kind.SQUARE, 0.0, 1.0, 0.0, 0])
	srv.handle(id, [Proto.S_PLACED, 0])
	srv.handle(id, [Proto.S_STATE, 1, rows, 99.0, 0])
	check(absf(me.height - 2.0) < 0.001, "host height is its own reading (%.2f)" % me.height)
	# A finish claim under the line is refused.
	srv.handle(id, [Proto.S_FINISH, 16.0])
	check(not me.finished, "finish under the ribbon refused")
	# Lives in survival: pieces let go but missing from the tower count as lost.
	srv.setup.mode = "survival"
	for n in range(1, 5):
		srv.handle(id, [Proto.S_PLACED, n])
	check(me.placed == 5, "pieces let go counted (%d)" % me.placed)
	srv.handle(id, [Proto.S_PLACED, 9])
	check(me.placed == 5, "out-of-order placement ignored")
	srv.handle(id, [Proto.S_STATE, 2, rows, 2.0, 0])  # 5 let go, 1 standing, 1 may be in flight -> 3 lost
	check(me.falls == 3 and me.lives_lost == 1 and not me.out, "one collapse costs one life (falls %d, lives lost %d)" % [me.falls, me.lives_lost])
	srv.build_t += 1.0
	srv.handle(id, [Proto.S_FALL, 4])
	check(me.lives_lost == 1, "a block lost in the same collapse is free")
	srv.build_t += StackTower.COLLAPSE + 0.5
	srv.handle(id, [Proto.S_FALL, 5])
	srv.build_t += StackTower.COLLAPSE + 0.5
	srv.handle(id, [Proto.S_FALL, 9])
	check(me.falls == 5 and me.lives_lost == 2 and not me.out, "fall claims are capped by pieces let go (%d, %d)" % [me.falls, me.lives_lost])
	srv.handle(id, [Proto.S_PLACED, 5])
	srv.handle(id, [Proto.S_FALL, 6])
	check(me.lives_lost == 3 and me.out, "third collapse: out (%s)" % str(me.out))
	# Hexes: one pip per clean piece that was let go, once each.
	srv.setup.mode = "race"
	srv.left = 100.0
	var rival = srv.players[6]
	# Every meter starts the round with OPENING_CHARGE pips.
	var opening: int = S.get_script_constant_map()["OPENING_CHARGE"]
	check(rival.charge == opening, "meters start the round at %d pips (%d)" % [opening, rival.charge])
	rival.charge = 0
	for n in range(6):
		srv.handle(6, [Proto.S_PLACED, n])
	srv.handle(6, [Proto.S_CLEAN, 0])
	srv.handle(6, [Proto.S_CLEAN, 0])
	srv.handle(6, [Proto.S_CLEAN, 40])
	check(rival.charge == 1, "clean pips once per piece let go (%d)" % rival.charge)
	srv.handle(6, [Proto.S_CURSE, id])
	check(srv._rejects >= 1 and rival.charge == 1, "no hex without a full meter")
	for n in range(1, StackCurses.PIPS):
		srv.handle(6, [Proto.S_CLEAN, n])
	check(rival.curse >= 0 and rival.charge == 0, "a full meter rolls a hex")
	rival.curse = StackCurses.FROST
	srv.handle(6, [Proto.S_CURSE, 6])
	check(rival.curse >= 0, "no hexing yourself")
	# The out player can't be hexed; a third, live one can.
	srv._join(7, "Third", false, true)
	srv.players[7].in_round = true
	srv.handle(6, [Proto.S_CURSE, 7])
	check(rival.curse < 0 and srv.players[7].hexes_got == 1, "hex routed to a live rival")
	# Per-tower immunity cooldown blocks immediate repeat hex when no other target exists.
	rival.curse = StackCurses.BLOAT
	srv.handle(6, [Proto.S_CURSE, 7])
	check(rival.curse == StackCurses.BLOAT and srv.players[7].hexes_got == 1, "curse immunity cooldown blocks repeat dogpile")
	# Self-cast utility spells (Mortar / Cleanse) apply to self.
	rival.curse = StackCurses.MORTAR
	srv.handle(6, [Proto.S_CURSE, 6])
	check(rival.curse < 0, "self-cast mortar accepted")
	# Finish: the host must have seen the tower over the line for HOLD_SEEN.
	var tall := PackedFloat32Array()
	for k in range(8):
		tall.append_array([k, StackPieces.Kind.BAR, 0.0, 0.5 + 2.0 * k, PI * 0.5, 0])
	for n in range(6, 9):
		srv.handle(6, [Proto.S_PLACED, n])
	srv.handle(6, [Proto.S_STATE, 3, tall, 16.0, 0])
	srv.handle(6, [Proto.S_FINISH, 16.0])
	check(not rival.finished, "finish refused before the host saw it held")
	srv.tick(float(S.get_script_constant_map()["HOLD_SEEN"]) + 0.2)
	srv.handle(6, [Proto.S_STATE, 4, tall, 16.0, 0])
	srv.handle(6, [Proto.S_FINISH, 16.0])
	check(rival.finished and rival.place == 1, "finish accepted after the hold")
	host_node.free()
	print("[stack-test] server checks done")

# --- Physics checks (stepped) ------------------------------------------------------------

func _tick() -> void:
	if _quitting:
		return
	if _step_i >= _steps.size():
		_finish()
		return
	var f: Callable = _steps[_step_i]
	if f.call(_wait):
		_step_i += 1
		_wait = 0
	else:
		_wait += 1

var _tw: StackTower
var _bots: Array = []
var _towers: Array = []
var _nudge: Array = []

func _fresh(mode := "race", slot := 0) -> StackTower:
	var t := StackTower.new(slot)
	world.add_child(t)
	t.reset(4242, mode, 15.0)
	return t

func _run(t: StackTower, frames: int) -> void:
	for i in range(frames):
		t.step(1.0 / 60.0)

func _drop_all(t: StackTower) -> void:
	t.in_drop = true

## Lands a block, which settles on the plinth.
func _t_land(w: int) -> bool:
	if w == 0:
		# Race spawns are nudged off centre; untouched ones may slide off. Check
		# the nudge, then land centred blocks.
		var xs := {}
		var ok := true
		for n in range(60):
			var x := StackTower.spawn_x(4242, n)
			xs[signf(x)] = true
			ok = ok and x != 0.0 and absf(x) <= 1.5 and x == StackTower.spawn_x(4242, n)
		check(ok and xs.size() == 2, "race spawns nudged 0.5-1.5 cells either way, the same for the same deal")
		_nudge = StackTower.spawn_nudge
		StackTower.spawn_nudge = [0]
		_tw = _fresh()
		_tw.start()
		return false
	_tw.in_drop = true
	_tw.step(1.0 / 60.0)
	if w < 240:
		return false
	check(_tw.placed >= 1, "a block was let go (%d)" % _tw.placed)
	check(_tw.falls == 0, "nothing lost on an empty plinth")
	check(_tw.height > 0.9 and _tw.height < 10.0, "height after a few blocks (%.2f)" % _tw.height)
	var p: StackTower.Piece = _tw.pieces[0]
	check(p.body.position.y < 0.0 and p.body.position.y > -4.0 * StackTower.PX, "first block rests on the plinth (%s)" % str(p.body.position / StackTower.PX))
	StackTower.spawn_nudge = _nudge
	_tw.queue_free()
	return true

## The piece in play won't slide into the tower or turn into it.
func _t_blocked(w: int) -> bool:
	if w == 0:
		_tw = _fresh("race", 1)
		_tw.deal = PackedInt32Array([StackPieces.Kind.BAR, StackPieces.Kind.BAR])
		_tw.start()
		return false
	if w < 6:
		_tw.step(1.0 / 60.0)
		return false
	if w == 6:
		# Park the piece in play beside a wall of blocks: a bar standing at x 1.
		_tw.active.body.position = Vector2(-1.0 * StackTower.PX, -3.0 * StackTower.PX)
		var wall := _tw._make_body(StackPieces.Kind.BAR, 0)
		wall.freeze = true
		wall.rotation = PI * 0.5
		wall.position = Vector2(2.5 * StackTower.PX, -3.0 * StackTower.PX)
		_tw.add_child(wall)
		return false
	if w < 9:
		return false
	var before := _tw.active_cells().x
	for i in range(6):
		_tw.in_move = 1
		_tw.step(1.0 / 60.0)
	var after := _tw.active_cells().x
	# The bar in play (horizontal, 4 wide, centred) stops with its right end at the wall's left side (x 2).
	check(after <= 0.0 + 0.01 and after >= before, "a step into the tower is refused (x %.2f -> %.2f)" % [before, after])
	_tw.queue_free()
	return true

## A block dropped off the plinth is lost, and in survival costs a life.
func _t_lost(w: int) -> bool:
	if w == 0:
		_tw = _fresh("survival", 2)
		_tw.start()
		return false
	if w < 4:
		_tw.step(1.0 / 60.0)
		return false
	if w == 4:
		_tw.active.body.position = Vector2(StackTower.REACH * StackTower.PX, _tw.active.body.position.y)
	_tw.in_drop = true
	_tw.step(1.0 / 60.0)
	var lost := false
	for e: Array in _tw.events:
		if e[0] == "lost":
			lost = true
	_tw.events.clear()
	if not lost and w < 400:
		return false
	check(lost, "a block off the edge is lost")
	check(_tw.lives == StackTower.LIVES - 1, "it cost a life (%d)" % _tw.lives)
	_tw.queue_free()
	return true

## A square set gently on the plinth is clean; one teetering on an edge is not.
func _t_clean(w: int) -> bool:
	if w == 0:
		_tw = _fresh("race", 3)
		_tw.deal = PackedInt32Array([StackPieces.Kind.SQUARE, StackPieces.Kind.BAR, StackPieces.Kind.SQUARE])
		_tw.start()
		return false
	_tw.step(1.0 / 60.0)
	var verdicts := []
	for e: Array in _tw.events:
		if e[0] in ["clean", "messy"]:
			verdicts.append(e[0])
	if not verdicts.is_empty():
		_tw.set_meta("v", (_tw.get_meta("v", []) as Array) + verdicts)
	_tw.events.clear()
	var got: Array = _tw.get_meta("v", [])
	if got.size() < 1 and w < 600:
		return false
	check(got.size() >= 1 and got[0] == "clean", "a square set on the plinth is clean (%s)" % str(got))
	_tw.queue_free()
	return true

## Hexes change the next pieces; a gust pushes the piece in play sideways.
func _t_curses(w: int) -> bool:
	if w == 0:
		_tw = _fresh("race", 4)
		_tw.curse(StackCurses.FROST)
		_tw.curse(StackCurses.BLOAT)
		_tw.curse(StackCurses.RUSH)
		_tw.start()
		return false
	if w == 1:
		_tw.step(1.0 / 60.0)
		var a := _tw.active
		check(a.flags & StackPieces.F_ICE and a.flags & StackPieces.F_RUSH, "frost and rush on the next piece (%d)" % a.flags)
		check(_tw.rush_left == 2, "two rush pieces to come")
		check(a.body.physics_material_override.friction < 0.1, "an icy piece slides")
		return false
	if w == 2:
		var y0 := _tw.active.body.position.y
		_tw.step(1.0 / 60.0)
		var dy := (_tw.active.body.position.y - y0) / StackTower.PX * 60.0
		check(absf(dy - StackTower.FALL * StackTower.RUSH_MUL) < 0.2, "a rush piece falls fast (%.2f cells/s)" % dy)
		_tw.in_drop = true
		return false
	if _tw.placed < 1:
		_tw.in_drop = true
		_tw.step(1.0 / 60.0)
		return w > 600
	if _tw.active == null:
		_tw.step(1.0 / 60.0)
		return w > 600
	check(_tw.active.flags & StackPieces.F_BLOAT, "bloat on the piece after")
	var shape: RectangleShape2D = (_tw.active.body.get_child(0) as CollisionShape2D).shape
	check(shape.size.x > StackTower.PX * 1.4, "a bloated piece is bigger")
	_tw.curse(StackCurses.GUST)
	var x0 := _tw.active_cells().x
	for i in range(30):
		_tw.step(1.0 / 60.0)
	if _tw.active != null:
		check(absf(_tw.active_cells().x - x0) > 0.4, "a gust drifts the piece in play")
	_tw.queue_free()
	return true

## Three bots of each skill race: few blocks lost, a hard bot holds the ribbon in time.
func _t_bots_race(w: int) -> bool:
	if w == 0:
		_towers.clear()
		_bots.clear()
		for i in range(3):
			var t := _fresh("race", 5 + i)
			t.reset(900 + i, "race", 15.0)
			t.start()
			_towers.append(t)
			_bots.append(StackBot.new(t, 2 - i, 31 + i))
		_phase_t = 0.0
		return false
	_phase_t += 1.0 / 60.0
	for i in range(_towers.size()):
		(_bots[i] as StackBot).drive(1.0 / 60.0)
		(_towers[i] as StackTower).step(1.0 / 60.0)
		(_towers[i] as StackTower).events.clear()
	var hard: StackTower = _towers[0]
	if not hard.finished and _phase_t < 140.0:
		return false
	check(hard.finished, "a hard bot holds the ribbon (height %.1f at %.0f s)" % [hard.height, _phase_t])
	check(_phase_t > 35.0, "the race isn't trivially quick (%.0f s)" % _phase_t)
	# A collapse is chaotic, so one tower says little: judge the three together.
	var lost := 0
	var placed := 0
	for i in range(_towers.size()):
		var t: StackTower = _towers[i]
		print("[stack-test] race bot skill %d: %.1f m, %d placed, %d lost at %.0f s" % [2 - i, t.height, t.placed, t.falls, _phase_t])
		check(t.placed > 0, "skill %d bot builds" % (2 - i))
		lost += t.falls
		placed += t.placed
		t.queue_free()
	check(float(lost) / maxi(1, placed) < 0.3, "bots lose few blocks (%d of %d)" % [lost, placed])
	return true

## Survival bots last a while.
func _t_bots_survival(w: int) -> bool:
	if w == 0:
		_towers.clear()
		_bots.clear()
		for i in range(6):
			var t := _fresh("survival", i)
			t.reset(1300 + i * 7, "survival", 15.0)
			t.start()
			_towers.append(t)
			_bots.append(StackBot.new(t, 2, 51 + i))
		_phase_t = 0.0
		return false
	_phase_t += 1.0 / 60.0
	for i in range(_towers.size()):
		(_bots[i] as StackBot).drive(1.0 / 60.0)
		(_towers[i] as StackTower).step(1.0 / 60.0)
		(_towers[i] as StackTower).events.clear()
	if _phase_t < 45.0:
		return false
	var alive := 0
	for i in range(_towers.size()):
		var t: StackTower = _towers[i]
		print("[stack-test] survival hard bot %d: %.1f m, %d placed, %d lives after %.0f s" % [i, t.height, t.placed, t.lives, _phase_t])
		check(t.placed >= 12 and t.placed <= 18, "survival bot places on the beat (%d)" % t.placed)
		if t.lives >= 1:
			alive += 1
	check(alive >= 3, "most hard bots survive 45 s (%d of 6)" % alive)
	return true


## Lets the mixer release every stream first (a fast fixed-fps run leaks
## playbacks otherwise), then quits.
func _quit(code := 0) -> void:
	_quitting = true
	var a := root.get_node_or_null("Audio")
	if a != null:
		await a.release_all()
	OS.remove_logger(_watch)
	if _watch.report("[stack-test]"):
		code = 1
	quit(code)
