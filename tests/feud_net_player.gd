extends Node
## See feud_net_play.gd.

const D = preload("res://scripts/feud/feud_data.gd")
var opt := {}
var bad := 0

func say(text: String) -> void:
	print("[net-play] %s %s" % [opt.get("role", "?"), text])

func ok(good: bool, what: String) -> void:
	bad += int(not good)
	say("%s %s" % ["OK  " if good else "FAIL", what])

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		opt[a.get_slice("=", 0).trim_prefix("--")] = a.get_slice("=", 1) if a.contains("=") else "1"
	_run()

func game() -> Node:
	var g := get_tree().current_scene
	return g if g != null and g.scene_file_path == "res://scenes/feud.tscn" else null

func until(what: Callable, seconds: float) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end:
		if what.call():
			return true
		await get_tree().process_frame
	return false

func wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout

func shot(what: String) -> void:
	if opt.has("shots") and DisplayServer.get_name() != "headless":
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s_%s_%s.png" % [opt.shots, opt.role, what])

func finish() -> void:
	say("DONE bad=%d" % bad)
	get_tree().quit(int(bad > 0))

func click(p: Vector2, button := MOUSE_BUTTON_LEFT) -> void:
	for down: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = button
		e.pressed = down
		e.position = p
		e.global_position = p
		Input.parse_input_event(e)
		await get_tree().process_frame
		await get_tree().process_frame

func _run() -> void:
	get_tree().change_scene_to_file("res://scenes/feud_menu.tscn")
	if not await until(func() -> bool: return game() != null, 20.0):
		ok(false, "the game opens (notice: %s)" % Settings.menu_notice)
		return finish()
	var war := 1
	while true:
		if not await _war(war):
			return finish()
		war += 1

## True: another one follows.
func _war(n: int) -> bool:
	if n > 1 or game().sim == null:
		ok(await until(func() -> bool: return game() != null and (game()._lobby != null or game().sim != null), 20.0), "war %d: the lobby" % n)
		if opt.has("seat") and n == 1 and game()._lobby != null:
			game().take_seat(int(opt.seat))
			ok(await until(func() -> bool: return game().sim != null or int(game()._lobby._state.seats[int(opt.seat)][0]) == Net.local_id, 5.0), "sits on seat %s" % opt.seat)
		await wait(0.5)
		await shot("lobby%d" % n)
	ok(await until(func() -> bool: return game() != null and game().sim != null and game().sim.ticks > 5 and game().sim.lord(game().me) != null, 40.0), "war %d begins" % n)
	var g := game()
	if g == null or g.sim == null:
		return false
	var sim: FeudSim = g.sim
	say("seat %d of %d, names %s, %s" % [g.me, sim.sides.size(), g.names, "a copy" if sim.replica else "the war itself"])
	ok(sim.units.values().all(func(c: FeudSim.Unit) -> bool: return not g.is_foe(c.side) or not g.view.shows(c)), "no enemy in sight at the start")
	# The Lord walks where he is sent, by a real right click.
	var lord := sim.lord(g.me)
	var from := lord.pos
	var to := from + Vector2(-8 if g.me & 1 else 8, -4)
	await get_tree().process_frame
	await click(g.to_screen(to), MOUSE_BUTTON_RIGHT)
	var t := Time.get_ticks_msec()
	ok(await until(func() -> bool: return sim.lord(g.me) != null and sim.lord(g.me).pos.distance_to(from) > 0.4, 4.0), "his Lord obeys after %d ms" % (Time.get_ticks_msec() - t))
	# He builds a mine on the nearest vein, and trains.
	var best := Vector2i(-1, -1)
	for v: Vector2i in sim.map.veins:
		if sim.why_not(g.me, D.Build.MINE, v) == "" and (best.x < 0 or Vector2(v).distance_to(from / 2.0) < Vector2(best).distance_to(from / 2.0)):
			best = v
	g.order(FeudOrders.Op.BUILD, [lord.id], Vector2(best), D.Build.MINE)
	ok(await until(func() -> bool: return not sim.side_buildings(g.me, D.Build.MINE).is_empty(), 12.0), "his mine is laid out")
	g.order(FeudOrders.Op.BUILD, [lord.id], Vector2(sim.snap(D.Build.YARD, FeudMap.center(FeudMap.base(g.me)) + Vector2(-14 if g.me & 1 else 14, 0))), D.Build.YARD, FeudOrders.QUEUE)
	if opt.has("leave"):
		await wait(float(opt.leave))
		say("leaves")
		g.leave_game()
		await wait(1.0)
		ok(not Net.active(), "and is out")
		return false
	# And he fells the trees nearest to him, which must vanish from his own map.
	var trees := Array(sim.growth(from, 45.0, D.Take.TREES)).filter(func(t: Vector2i) -> bool: return sim.map.in_reach(t))
	trees.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return FeudMap.center(a).distance_to(sim.lord(g.me).pos) < FeudMap.center(b).distance_to(sim.lord(g.me).pos))
	if opt.has("fell-trees"):
		g._collect([lord.id], FeudMap.center(trees[0]), false, 1.0, D.Take.TREES)
		ok(await until(func() -> bool: return g.view.cleared.has(trees[0]) and sim.map.at(trees[0]) == FeudMap.GRASS, 14.0), "he fells a tree, and it is gone from his map")
	if Net.is_client():
		g.mark(from)
	await wait(1.0)
	await shot("war%d" % n)
	if opt.has("fell"):
		await until(func() -> bool: return sim.time > float(opt.fell), 60.0)
		say("people %d, sent %.1f KB/s" % [g.host.people(), g.host.sent / 1024.0 / sim.time])
		ok(range(sim.sides.size()).all(func(i: int) -> bool: return (g.host.seats[i] == 0) == g.host.bots.has(i)), "a bot on every free seat, and only there")
		await shot("late%d" % n)
		for i in range(1, sim.sides.size(), 2):
			sim._hurt(sim.lord(i), 99999.0, 0)
	if opt.has("starve"):   # as if the last steps had come late, while it waits to have a few in hand
		await until(func() -> bool: return sim.time > float(opt.starve), 60.0)
		g._flow = false
		g._spare = 1000
	if opt.has("quit-host"):
		await wait(float(opt["quit-host"]))
		say("the host goes")
		g.leave_game()
		await wait(1.0)
		return false
	if not await until(func() -> bool: return game() != g or sim.winner >= 0, 90.0) or game() != g:
		ok(opt.has("lost"), "the war is broken off: %s" % Settings.menu_notice)
		await wait(1.0)
		ok(get_tree().current_scene != null and get_tree().current_scene.scene_file_path == "res://scenes/feud_menu.tscn", "back in the menu, told why: %s" % (get_tree().current_scene._status.text if get_tree().current_scene != null and "_status" in get_tree().current_scene else ""))
		return false
	ok(sim.winner == 0, "war %d is over after %.0f s, the west has won" % [n, sim.time])
	ok(await until(func() -> bool: return g.hud._results != null, 6.0), "the result is shown")
	await wait(0.4)
	await shot("result%d" % n)
	ok(sim.sides[1 - (g.me & 1)].stats.mined > 0.0, "with everybody's sums")
	if n >= int(opt.get("wars", 1)):
		await wait(2.0)
		return false
	if Net.is_host():
		await wait(1.0)
		g.again()
	return await until(func() -> bool: return game() != null and game() != g, 15.0)
