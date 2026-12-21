extends Node3D
## The Pitline scene, the same on every peer (scenes/pitline.tscn). Every
## player has a board of their own; this peer simulates its own balls (its
## player, and on the host its couch guests and bots) at 240 Hz, reports
## them 20 times a second and claims checkpoints and the finish. The host's
## PitServer receives all of it through the Net loopback. Rivals appear on
## every board as ghost balls (from the host's M_SNAP) and in the HUD's
## progress bars. Split screen puts each local board in its own pane.

const MENU := "res://scenes/pitline_menu.tscn"
const STATE_INTERVAL := 0.05
const PLACE_HOLD := 0.6
## Rival name tags on split screen, against solo size (needs a TV test).
const TAG_SPLIT := 1.8
const PLACE_GAP := 3.0
const BOARD_SPACING := 0.75
const SNAP_DELAY := 0.1

var server: PitServer
var setup := {}
var maze: PitMaze
var phase := PitServer.Phase.WARMUP
var phase_left := 0.0
var roster := {}  # id -> {name, color, bot, wins}
var locals: Array[PitLocal] = []
var bots := {}    # host: id -> PitBot (its sim is bot.sim)
## What the bots pace against: the best person racing, or a pacer once they
## stop making headway (PitBot.Watch).
var _watch := PitBot.Watch.new()
## Rival balls from the snapshots: id -> {pos, prev, t, state, progress, cp}.
var ghosts := {}
var results: Array = []
var match_over := false
# When the results table came up (msec): a key already in flight doesn't skip it.
var _results_shown := 0
var paused := false
var hud: PitHud
var _stage: Node3D
var _state_in := 0.0
var _seq := 0
## The match SkillLadder last heard about.
var _ladder_match := 0
## cp -> {id: race time}: who reached each checkpoint when (this round).
var _splits := {}
var _panes: Array = []
var _roll_players: Array[AudioStreamPlayer] = []
var _clock_offset := 0.0
var _beeped := -1
# Test-run counters (the --quit-after summary).
var _elapsed := 0.0
var _snaps := 0
var _cps_seen := 0
var _finishes_seen := 0
var _rounds_seen := 0
var _resets_seen := 0
## Client: fresh mazes rebuilt from their seed on a worker thread, to check
## against the host's hash ([task id, job]); and how those checks went.
var _geo_checks: Array = []
var _geo_ok := 0
var _geo_bad := 0

func _ready() -> void:
	var t0 := Time.get_ticks_msec()
	PitConfig.ensure()
	Settings.last_game = "pitline"
	if not Net.active():
		Net.host_lan(Settings.port)
	if not Net.is_host():
		PitServer.stop_head_start()
	if Net.is_host():
		server = PitServer.new(self)
		setup = server.setup
		phase = server.phase
		phase_left = server.left
	else:
		_take_welcome(Net.welcome_state)
	_make_locals()
	_stage = Node3D.new()
	add_child(_stage)
	PitStage.build(_stage, Vector2(maxf(3.0, BOARD_SPACING * locals.size() + 2.0), 2.0))
	hud = PitHud.new()
	hud.game = self
	add_child(hud)
	_adopt(str(setup.get("maze", PitMazes.ORDER[0])))
	_build_world(str(setup.get("maze", PitMazes.ORDER[0])))
	_build_views()
	Audio.play_music("pit_loop")
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	Net.message.connect(_on_message)
	Net.bot_message.connect(_on_bot_message)
	Net.session_ended.connect(_on_session_ended)
	Net.peer_gone.connect(_on_peer_gone)
	if server != null:
		var names := PackedStringArray()
		for i in range(1, locals.size()):
			names.append("Player %d" % (i + 1))
		var ids: Array = server.add_local(Net.local_id, Settings.player_name, names)
		for i in range(ids.size()):
			locals[i + 1].id = int(ids[i])
		locals.resize(ids.size() + 1)
		_lan_tag()
	if Settings.bot:
		for lv in locals:
			lv.autopilot = PitBot.new(lv.sim, 2, 900 + lv.slot)
	Net.set_dispatch(true)
	_enter_phase(phase)
	print("[pitline] %s on %s (%d local player%s)" % ["hosting" if Net.is_host() else "joined", maze.id, locals.size(), "" if locals.size() == 1 else "s"])
	print("[pit-time] board ready at %d ms (built in %d ms)" % [Time.get_ticks_msec(), Time.get_ticks_msec() - t0])

func _exit_tree() -> void:
	if server != null:
		server.shutdown()
	PitServer.stop_head_start()
	for c: Array in _geo_checks:
		WorkerThreadPool.wait_for_task_completion(int(c[0]))
	_geo_checks.clear()
	# A couch pick is for the game it was made for, not the next one.
	PitConfig.couch = PackedStringArray()
	Lan.game_tag = ""
	Lan.game_map = ""
	Net.set_dispatch(false)
	_stop_roll_audio()

## The rolling loops let go of their stream (a quit mid-roll left it in use).
func _stop_roll_audio() -> void:
	for p in _roll_players:
		p.stop()
		p.stream = null

func _lan_tag() -> void:
	if Net.is_host():
		Lan.game_tag = "pitline"
		Lan.game_map = maze.id

## P1, and on a couch host the guests (PitConfig.couch, 2-4 devices; not
## in a party, which seats one player per machine).
func _make_locals() -> void:
	locals.clear()
	var devices := PitConfig.couch if not Party.active() else PackedStringArray()
	if Net.is_host() and devices.size() >= 2:
		for i in range(mini(devices.size(), 4)):
			locals.append(PitLocal.new(i, devices[i]))
	else:
		locals.append(PitLocal.new(0, ""))
	locals[0].id = Net.local_id

func is_split() -> bool:
	return locals.size() > 1

func local_by_id(id: int) -> PitLocal:
	for lv in locals:
		if lv.id == id:
			return lv
	return null

func is_local(id: int) -> bool:
	return local_by_id(id) != null

func color_of(id: int) -> Color:
	var r: Dictionary = roster.get(id, {})
	return Player.COLORS[clampi(int(r.get("color", 0)), 0, Player.COLORS.size() - 1)]

func name_of(id: int) -> String:
	return str(roster.get(id, {}).get("name", "?"))

## How the screen names a player: "YOU" for the one player at this
## machine; a couch race (split screen) keeps everyone's real names.
func who(id: int) -> String:
	return "YOU" if is_local(id) and not is_split() else name_of(id)

## The tag over your own ball: "YOU", or on a couch pane your name.
func me_name(id: int) -> String:
	return "YOU" if not is_split() else (name_of(id) if roster.has(id) else "P%d" % (local_by_id(id).slot + 1 if local_by_id(id) != null else 1))

# --- World ------------------------------------------------------------------------

func _build_world(id: String) -> void:
	maze = PitMazes.get_maze(id)
	for lv in locals:
		if lv.view != null:
			lv.view.queue_free()
		lv.sim = PitSim.new(maze, 31 + lv.slot)
		if lv.autopilot != null:
			lv.autopilot = PitBot.new(lv.sim, 2, 900 + lv.slot)
		lv.view = PitBoardView.new()
		# A split pane shows the board smaller: the rivals' names grow to
		# stay readable from a couch (TAG_SPLIT, one constant to tune).
		lv.view.tag_scale = TAG_SPLIT if is_split() else 1.0
		lv.view.me_tag = me_name(lv.id)
		_stage.add_child(lv.view)
		lv.view.place(Vector3(lv.slot * BOARD_SPACING, 0.0, 0.0))
		lv.view.build(maze, color_of(lv.id) if roster.has(lv.id) else Player.COLORS[lv.slot])
		lv.level_knobs()
	var round_seed := int(setup.get("round", 1)) * 131 + int(setup.get("match", 1)) * 7919
	for id2: int in bots:
		var b: PitBot = bots[id2]
		bots[id2] = PitBot.new(PitSim.new(maze, id2 + round_seed), b.skill, id2 * 7 + round_seed)
	ghosts.clear()
	_lan_tag()

## The host moves everyone to the next maze (PitServer calls this; clients
## follow M_SETUP).
func change_maze(id: String) -> void:
	_adopt(id)
	if maze == null or id != maze.id:
		_build_world(id)
		_recolor()
	hud.maze_changed()

## A client meeting a fresh maze it has not built: it races the host's rows
## (setup.rows) at once, and rebuilds the board from the seed on a worker
## thread to check the generator gave the same geometry (`_check_geo`).
func _adopt(id: String) -> void:
	if server != null or not PitMazes.is_fresh(id) or PitMazes.cached(id):
		return
	var rows := PackedStringArray(setup.get("rows", [])) if str(setup.get("maze", "")) == id else PackedStringArray()
	var m := PitMazes.build_fresh(id, rows)
	PitMazes.put(m)
	var job := {"id": id, "host": int(setup.get("geo", 0)), "mine": 0}
	var task := WorkerThreadPool.add_task(func() -> void: job.mine = PitMazes.build_fresh(str(job.id)).geo, false, "pitline geo")
	_geo_checks.append([task, job])
	if m.geo != int(setup.get("geo", m.geo)):
		print("[pit-geo] client %s: the rows sent do not match the hash sent (%08x vs %08x)" % [id, m.geo, int(setup.get("geo", 0))])

func _check_geo() -> void:
	var i := 0
	while i < _geo_checks.size():
		var task := int(_geo_checks[i][0])
		if not WorkerThreadPool.is_task_completed(task):
			i += 1
			continue
		WorkerThreadPool.wait_for_task_completion(task)
		var job: Dictionary = _geo_checks[i][1]
		_geo_checks.remove_at(i)
		var same := int(job.mine) == int(job.host)
		if same:
			_geo_ok += 1
		else:
			_geo_bad += 1
		print("[pit-geo] client %s host %08x rebuilt %08x %s" % [job.id, int(job.host), int(job.mine), "match" if same else "MISMATCH (racing the host's rows)"])

func _recolor() -> void:
	for lv in locals:
		if roster.has(lv.id) and lv.view != null:
			lv.view.me_tag = me_name(lv.id)
			lv.view.build(maze, color_of(lv.id))

func _build_views() -> void:
	if not is_split():
		var cam := _make_camera(locals[0])
		add_child(cam)
		cam.make_current()
		hud.attach(locals[0], null)
		return
	var layer := CanvasLayer.new()
	layer.layer = 1
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)
	for lv in locals:
		var cont := SubViewportContainer.new()
		cont.stretch = true
		cont.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_child(cont)
		var svp := SubViewport.new()
		svp.gui_disable_input = true
		svp.handle_input_locally = false
		svp.msaa_3d = Viewport.MSAA_4X
		cont.add_child(svp)
		var cam := _make_camera(lv)
		svp.add_child(cam)
		cam.make_current()
		var hl := CanvasLayer.new()
		hl.layer = 10
		svp.add_child(hl)
		var canvas := hud.make_pane(lv)
		hl.add_child(canvas)
		_panes.append([cont, svp, canvas])
	hud.attach(null, root)
	_layout_panes()
	get_viewport().size_changed.connect(_layout_panes)

func _make_camera(lv: PitLocal) -> Camera3D:
	var cam := Camera3D.new()
	cam.fov = 34.0 if not is_split() else 38.0
	lv.camera = cam
	_frame_camera(lv, 16.0 / 9.0)
	return cam

## The box, its frame and both knobs (board metres, around the board centre):
## the camera keeps all of it in view.
const VIEW_LO := Vector3(-0.21, -0.05, -0.17)
const VIEW_HI := Vector3(0.232, 0.024, 0.195)

## Places a player's camera for a view of `aspect` (width / height): the
## usual angle and distance, pulled back if a narrow pane (two players side
## by side) would cut off the frame or the right-hand knob.
func _frame_camera(lv: PitLocal, aspect: float) -> void:
	var cam := lv.camera
	var at := Vector3(lv.slot * BOARD_SPACING, 0.0, 0.0)
	var off := Vector3(0.0, 0.47, 0.37) if locals.size() != 2 else Vector3(0.0, 0.62, 0.36)
	var look := at + Vector3((VIEW_LO.x + VIEW_HI.x) * 0.5, -0.01, 0.012)
	var dist := off.length()
	var dir := off / dist
	var basis := Basis.looking_at(-dir)
	var ty := tan(deg_to_rad(cam.fov) * 0.5) * 0.94
	var tx := ty * aspect
	var need := dist
	for i in range(8):
		var p := Vector3(VIEW_HI.x if i & 1 else VIEW_LO.x, VIEW_HI.y if i & 2 else VIEW_LO.y, VIEW_HI.z if i & 4 else VIEW_LO.z) + at - look
		# Camera space: right, up, and depth along the view.
		var x := p.dot(basis.x)
		var y := p.dot(basis.y)
		var z := -p.dot(basis.z)
		need = maxf(need, maxf(absf(x) / tx, absf(y) / ty) - z)
	cam.position = look + dir * need
	cam.basis = basis

static func pane_rects(n: int, sz: Vector2) -> Array[Rect2]:
	var g := 3.0
	var out: Array[Rect2] = []
	var hw := (sz.x - g) * 0.5
	var hh := (sz.y - g) * 0.5
	if n == 2:
		out.append(Rect2(0, 0, hw, sz.y))
		out.append(Rect2(hw + g, 0, hw, sz.y))
	else:
		for i in range(4):
			out.append(Rect2((i % 2) * (hw + g), (i / 2) * (hh + g), hw, hh))
	return out

func _layout_panes() -> void:
	var sz := get_viewport().get_visible_rect().size
	var rects := pane_rects(locals.size(), sz)
	for i in range(_panes.size()):
		var cont: SubViewportContainer = _panes[i][0]
		cont.position = rects[i].position
		cont.size = rects[i].size
		var canvas: Control = _panes[i][2]
		canvas.size = rects[i].size
		if i < locals.size() and rects[i].size.y > 0.0:
			_frame_camera(locals[i], rects[i].size.x / rects[i].size.y)

# --- Simulation -----------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	for lv in locals:
		var inp := Vector2.ZERO if paused and lv.autopilot == null else lv.read(delta)
		if phase == PitServer.Phase.RESULTS and lv.autopilot == null:
			inp = Vector2.ZERO
		lv.sim.input = inp
		lv.sim.advance(delta)
		_events(lv.id, lv.sim, lv)
	var human := _best_human_s()
	_watch.see(human, delta)
	var target := _watch.target(human)
	for id: int in bots:
		var b: PitBot = bots[id]
		b.pace = 1.0 if human < 0.0 else PitBot.pace_for(b.skill, b.sim.progress() * maze.length - target, b.sim.progress())
		b.sim.input = b.drive(delta) if phase != PitServer.Phase.RESULTS else Vector2.ZERO
		b.sim.advance(delta)
		_events(id, b.sim, null)
	_state_in -= delta
	if _state_in <= 0.0:
		_state_in += STATE_INTERVAL
		_seq += 1
		for lv in locals:
			_send(lv.id, _state_msg(lv.sim), false)
		for id: int in bots:
			_send(id, _state_msg((bots[id] as PitBot).sim), false)
	if server != null:
		server.tick(delta)
		_sync_bots()

## How far along the line (m) the best person still racing is, for the
## bots' pacing; -1 when no person is racing (or one has finished: the
## bots then race flat out for the places).
func _best_human_s() -> float:
	if phase != PitServer.Phase.RACE:
		return -1.0
	var best := -1.0
	for id: int in roster:
		if bots.has(id) or bool(roster[id].get("bot", false)):
			continue
		var lv := local_by_id(id)
		var pr := -1.0
		var st := -1
		if lv != null:
			pr = lv.sim.progress()
			st = int(lv.sim.state)
		elif ghosts.has(id):
			pr = float(ghosts[id].progress)
			st = int(ghosts[id].state)
		if st == PitSim.State.DONE:
			return -1.0
		if pr >= 0.0:
			best = maxf(best, pr * maze.length)
	return best

func _state_msg(s: PitSim) -> Array:
	return [Proto.M_STATE, _seq, s.pos, s.tilt, int(s.state), s.progress()]

## P1 talks to the host directly; guests and bots through the loopback.
func _send(id: int, msg: Array, reliable := true) -> void:
	if id == Net.local_id:
		Net.send_to_host(msg, reliable)
	else:
		Net.send_from(id, msg, reliable)

## Claims and sounds from a sim's events.
func _events(id: int, s: PitSim, lv: PitLocal) -> void:
	var racing := phase == PitServer.Phase.RACE and s.running
	for e: Array in s.events:
		match e[0]:
			"cp":
				if racing:
					_send(id, [Proto.M_CHECK, int(e[1]), float(e[2])])
				if lv != null:
					Audio.flat("pit_check", -4.0, 0.0, 1.0 + 0.06 * int(e[1]))
					lv.cp_flash = 1.0
					if lv.view != null and int(e[1]) < s.maze.checkpoints.size():
						lv.view.celebrate(s.maze.checkpoints[int(e[1])], PitBoardView.NEXT_COL, false)
			"finish":
				if racing:
					_send(id, [Proto.M_FINISH, float(e[1])])
				if lv != null:
					Audio.flat("pit_goal", -2.0)
					if lv.view != null:
						lv.view.celebrate(s.maze.goal, PitBoardView.ME_COL, true)
			"sink":
				if lv != null:
					Audio.flat("pit_drop", -3.0, 0.05)
			"fall":
				_send(id, [Proto.M_FALL, int(e[1])])
				if lv != null:
					lv.fall_flash = 1.0
					hud.big_for(lv, "MISSED A CHECKPOINT" if bool(e[2]) else "IN THE HOLE", UiTheme.ACCENT, 1.4)
			"respawn":
				if lv != null:
					Audio.flat("pit_place", -6.0, 0.05)
			"wall":
				if lv != null:
					var v := float(e[1])
					Audio.flat("pit_clack", clampf(-26.0 + 40.0 * v, -26.0, 0.0), 0.12, clampf(0.9 + v, 0.9, 1.3))
			"rim":
				if lv != null:
					Audio.flat("pit_rim", clampf(-20.0 + 40.0 * float(e[1]), -20.0, -2.0), 0.1)
			"land":
				if lv != null:
					Audio.flat("pit_clack", -18.0, 0.2, 1.4)
			"bumper":
				if lv != null:
					var v := float(e[1])
					Audio.flat("pit_rim", clampf(-14.0 + 35.0 * v, -14.0, -2.0), 0.08, clampf(1.2 + v * 1.5, 1.2, 1.6))
					if lv.view != null and e.size() > 2:
						lv.view.celebrate(e[2], PitBoardView.ME_COL, false)
	s.events.clear()

## Host: bot sims follow the roster (a bot that joined gets a board).
func _sync_bots() -> void:
	for r: PitServer.Rec in server.players.values():
		if r.bot and not bots.has(r.id):
			var s := PitSim.new(maze, r.id)
			var b := PitBot.new(s, PitConfig.race_skill(), r.id * 7 + 1)
			bots[r.id] = b
			_prime(s)
	for id: int in bots.keys():
		if not server.players.has(id):
			bots.erase(id)

## A new sim joins whatever phase it is.
func _prime(s: PitSim) -> void:
	match phase:
		PitServer.Phase.WARMUP: s.practice()
		PitServer.Phase.COUNTDOWN, PitServer.Phase.RESULTS: s.reset()
		PitServer.Phase.RACE: s.reset()

func all_sims() -> Array:
	var out: Array = []
	for lv in locals:
		out.append(lv.sim)
	for b: PitBot in bots.values():
		out.append(b.sim)
	return out

func _enter_phase(p: int) -> void:
	var old := phase
	phase = p as PitServer.Phase
	match phase:
		PitServer.Phase.WARMUP:
			for s: PitSim in all_sims():
				if s.state == PitSim.State.HOLD and s.hold_left < 0.0:
					s.practice()
		PitServer.Phase.COUNTDOWN:
			results.clear()
			_splits.clear()
			_watch.reset()
			_beeped = -1
			for s: PitSim in all_sims():
				s.reset()
			for lv in locals:
				lv.level_knobs()
				lv.finish_text = ""
				lv.new_best = false
			hud.round_starting()
		PitServer.Phase.RACE:
			if old != PitServer.Phase.RACE:
				print("[pit-time] race GO at %d ms" % Time.get_ticks_msec())
			for s: PitSim in all_sims():
				s.release()
			if old != PitServer.Phase.RACE:
				Audio.flat("go", -4.0)
				for lv in locals:
					hud.big_for(lv, "ROLL!", UiTheme.ACCENT_2, 0.9)
		PitServer.Phase.RESULTS:
			pass

func _process(delta: float) -> void:
	_elapsed += delta
	if not _geo_checks.is_empty():
		_check_geo()
	if Settings.quit_after > 0.0 and _elapsed >= Settings.quit_after:
		_quit_summary()
	phase_left = maxf(0.0, phase_left - delta)
	if phase == PitServer.Phase.COUNTDOWN:
		var n := int(ceil(phase_left))
		if n != _beeped and n >= 1 and n <= 3:
			_beeped = n
			Audio.flat("countdown", -5.0)
	var t := Net.now()
	_track_places()
	for lv in locals:
		lv.view.sync(lv.sim, delta, _rivals_for(lv.id, t))
		lv.cp_flash = maxf(0.0, lv.cp_flash - delta * 1.5)
		lv.fall_flash = maxf(0.0, lv.fall_flash - delta * 1.5)
	_roll_audio()

## Rows for a board's rivals: every other player (local ones exactly, the
## rest from snapshots, interpolated SNAP_DELAY behind):
## [id, pos, state, color, y, name].
func _rivals_for(me: int, t: float) -> Array:
	var rows: Array = []
	for lv in locals:
		if lv.id != me:
			rows.append([lv.id, lv.sim.pos, int(lv.sim.state), color_of(lv.id), lv.sim.y, name_of(lv.id)])
	for id: int in bots:
		if id != me:
			var s: PitSim = (bots[id] as PitBot).sim
			rows.append([id, s.pos, int(s.state), color_of(id), s.y, name_of(id)])
	for id: int in ghosts:
		if id == me or is_local(id) or bots.has(id):
			continue
		var g: Dictionary = ghosts[id]
		var k := clampf((t - SNAP_DELAY - float(g.t0)) / maxf(0.001, float(g.t1) - float(g.t0)), 0.0, 1.2)
		var p: Vector2 = (g.prev as Vector2).lerp(g.pos, k)
		var y := PitSim.BALL_R if int(g.state) != PitSim.State.SINK else -0.004
		rows.append([id, p, int(g.state), color_of(id), y, name_of(id)])
	return rows

## A quick match against bots is over: SkillLadder hears whether the one
## local player won (never for a custom game, a couch race, a party, or a
## match with other people in it), once per match.
func _ladder_report() -> void:
	var m := int(setup.get("match", 1))
	if server == null or not PitConfig.quick or Party.active() or locals.size() != 1 or m == _ladder_match:
		return
	for id: int in roster:
		if not is_local(id) and not bool(roster[id].get("bot", false)):
			return
	_ladder_match = m
	var won := false
	var best := -1
	for row: Array in results:
		if int(row[6]) > best:
			best = int(row[6])
			won = is_local(int(row[0]))
	var level := SkillLadder.report("pitline", won)
	print("[pitline] quick match %s: next quick play uses %s" % ["won" if won else "lost", ["easy", "normal", "hard"][level]])

## Race places: who is in front is held PLACE_HOLD before the HUD shows
## it, and taking or losing the lead gets a callout (not more often than
## every PLACE_GAP).
func _track_places() -> void:
	if phase != PitServer.Phase.RACE or roster.size() < 2:
		for lv in locals:
			lv.place = 0
			lv.place_next = 0
		return
	var order: Array = standings()
	var t := hud.now()
	for lv in locals:
		var now_place := 0
		for i in range(order.size()):
			if int(order[i][0]) == lv.id:
				now_place = i + 1
		if lv.sim.state == PitSim.State.DONE:
			lv.place = now_place
			continue
		if now_place != lv.place_next:
			lv.place_next = now_place
			lv.place_since = t
		if lv.place_next == lv.place or t - lv.place_since < PLACE_HOLD:
			continue
		var was := lv.place
		lv.place = lv.place_next
		if was == 0 or t - lv.place_said < PLACE_GAP:
			continue
		if lv.place == 1:
			lv.place_said = t
			hud.big_for(lv, "YOU TAKE THE LEAD", UiTheme.ACCENT_2, 1.2)
		elif was == 1:
			lv.place_said = t
			var lead := int(order[0][0])
			hud.big_for(lv, "%s TAKES THE LEAD" % name_of(lead).to_upper(), color_of(lead), 1.2)

## The time `id` reached checkpoint `cp`, splits against the others: the
## board's local players see how far ahead or behind they are, like a
## split time in a real race.
func _split(id: int, cp: int, t: float) -> void:
	if not _splits.has(cp):
		_splits[cp] = {}
	var at: Dictionary = _splits[cp]
	var first_id := 0
	var first_t := INF
	for other: int in at:
		if other != id and float(at[other]) < first_t:
			first_t = float(at[other])
			first_id = other
	at[id] = t
	var lv := local_by_id(id)
	if lv != null:
		if first_id == 0:
			if roster.size() > 1:
				hud.big_for(lv, "1ST AT CHECKPOINT %d" % (cp + 1), UiTheme.ACCENT_2, 1.3)
		else:
			hud.big_for(lv, "+%s  ·  %s WAS FIRST" % [PitHud.HudCanvas.gap_text(t - first_t), name_of(first_id).to_upper()], UiTheme.ACCENT, 1.3)
	var jolt := ": jolt!" if bool(setup.get("jolts", true)) else ""
	if is_local(id) and not is_split():
		return
	# A rival: how they stand against you (one board on screen), else plain.
	var you := locals[0].id if locals.size() == 1 else 0
	if you != 0 and at.has(you) and you != id:
		hud.feed("%s at checkpoint %d, %.1f s behind you%s" % [name_of(id), cp + 1, t - float(at[you]), jolt], color_of(id))
	elif you != 0 and not at.has(you) and first_id == 0:
		hud.feed("%s is first at checkpoint %d%s" % [name_of(id), cp + 1, jolt], color_of(id))
	else:
		hud.feed("%s at checkpoint %d%s" % [name_of(id), cp + 1, jolt], color_of(id))

## Progress rows for the HUD: [id, progress, cp, state, finished_time].
func standings() -> Array:
	var out: Array = []
	for id: int in roster:
		var pr := 0.0
		var cp := 0
		var st := 0
		var lv := local_by_id(id)
		if lv != null:
			pr = lv.sim.progress()
			cp = lv.sim.cp
			st = int(lv.sim.state)
		elif bots.has(id):
			var s: PitSim = (bots[id] as PitBot).sim
			pr = s.progress()
			cp = s.cp
			st = int(s.state)
		elif ghosts.has(id):
			pr = float(ghosts[id].progress)
			cp = int(ghosts[id].cp)
			st = int(ghosts[id].state)
		out.append([id, pr, cp, st, float(roster[id].get("time", 0.0))])
	# On the results, the round's places (the times are cleared by then).
	if phase == PitServer.Phase.RESULTS and not results.is_empty():
		var at := {}
		for row: Array in results:
			at[int(row[0])] = int(row[3])
		out.sort_custom(func(a: Array, b: Array) -> bool: return int(at.get(int(a[0]), 99)) < int(at.get(int(b[0]), 99)))
		return out
	out.sort_custom(func(a: Array, b: Array) -> bool:
		if (float(a[4]) > 0.0) != (float(b[4]) > 0.0):
			return float(a[4]) > 0.0
		if float(a[4]) > 0.0:
			return float(a[4]) < float(b[4])
		return float(a[1]) > float(b[1]))
	return out

func _roll_audio() -> void:
	while _roll_players.size() < locals.size():
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		p.stream = Audio.streams.get("pit_roll_loop")
		p.volume_db = -60.0
		add_child(p)
		if p.stream != null:
			p.play()
		_roll_players.append(p)
	for i in range(locals.size()):
		var s := locals[i].sim
		var p := _roll_players[i]
		var v := s.speed() if s.state == PitSim.State.ROLL and s.on_floor else 0.0
		var target := -60.0 if v < 0.004 else clampf(-30.0 + 30.0 * sqrt(v / 0.4), -30.0, -4.0) - (3.0 if is_split() else 0.0)
		p.volume_db = lerpf(p.volume_db, target, 0.3)
		p.pitch_scale = clampf(0.7 + v * 1.4, 0.7, 1.6)

# --- Messages ----------------------------------------------------------------------------

func _take_welcome(state: Dictionary) -> void:
	setup = state.get("setup", setup)
	phase = int(state.get("phase", 0)) as PitServer.Phase
	phase_left = float(state.get("left", 0.0))
	for row: Array in state.get("roster", []):
		roster[int(row[0])] = {"name": str(row[1]), "color": int(row[2]), "bot": bool(row[3]), "wins": int(row[4]), "time": 0.0}

func _on_message(from: int, msg: Array) -> void:
	var kind: int = msg[0]
	if server != null and kind in Proto.FROM_CLIENT:
		server.handle(from, msg)
		return
	match kind:
		Proto.WELCOME:
			var old := str(setup.get("maze", ""))
			_take_welcome(msg[3])
			if str(setup.get("maze", "")) != maze.id or old != maze.id:
				change_maze(str(setup.maze))
			_recolor()
			_enter_phase(phase)
			Net.send_to_host([Proto.LOOK, Settings.color_pref, 0])
			hud.rebuild()
		Proto.JOINED:
			var id := int(msg[1])
			roster[id] = {"name": str(msg[2]), "color": int(msg[3]), "bot": bool(msg[4]), "wins": 0, "time": 0.0}
			if is_local(id):
				_recolor()
			if not bool(msg[4]) and not is_local(id):
				hud.feed("%s joined" % str(msg[2]), color_of(id))
			hud.rebuild()
		Proto.LEFT:
			var id := int(msg[1])
			if roster.has(id) and not bool(roster[id].bot):
				hud.feed("%s left" % name_of(id), UiTheme.MUTED)
			roster.erase(id)
			ghosts.erase(id)
			hud.rebuild()
		Proto.LOOK_SET:
			var id := int(msg[1])
			if roster.has(id):
				roster[id].color = int(msg[2])
				if is_local(id):
					_recolor()
		Proto.M_SNAP: _on_snap(msg)
		Proto.M_FLOW:
			phase_left = float(msg[2])
			if int(msg[1]) != int(phase) or int(msg[1]) == PitServer.Phase.COUNTDOWN:
				_enter_phase(int(msg[1]))
		Proto.M_SETUP:
			setup = msg[1]
			# Round 1 is a new match: last match's win pips go.
			if int(setup.get("round", 1)) == 1:
				for id: int in roster:
					roster[id].wins = 0
			change_maze(str(setup.get("maze", maze.id)))
		Proto.M_CP:
			var id := int(msg[1])
			var cp := int(msg[2])
			_cps_seen += 1
			if bool(setup.get("jolts", true)):
				for s: PitSim in _sims_except(id):
					s.jolt()
				# The HUD says what shook the board (a newcomer has not read How to Play).
				for lv2 in locals:
					if lv2.id != id and lv2.sim.state == PitSim.State.ROLL:
						lv2.jolt_at = hud.now()
						lv2.jolt_by = who(id)
				if not is_local(id) or is_split():
					Audio.flat("pit_jolt", -8.0, 0.1)
			_split(id, cp, float(msg[3]))
		Proto.M_FINISHED:
			var id := int(msg[1])
			var t := float(msg[2])
			_finishes_seen += 1
			# First in the cup this round (nobody else has a time yet)?
			var first := true
			for other: int in roster:
				if other != id and float(roster[other].get("time", 0.0)) > 0.0:
					first = false
			if roster.has(id):
				roster[id].time = t
			var lv := local_by_id(id)
			if lv != null:
				lv.finish_text = PitConfig.time_text(t)
				lv.new_best = not Settings.bot and not maze.fresh and PitConfig.record(maze.id, t)
				if first and roster.size() > 1:
					# The moment you win it: loud, gold, with the win sting
					# (alone on the screen: older callouts make way).
					lv.bigs.clear()
					hud.big_for(lv, "1ST!", UiTheme.ACCENT_2, 2.6)
					hud.big_for(lv, "IN THE CUP  " + lv.finish_text, UiTheme.ACCENT_2, 2.6)
					hud.cheer(lv)
					Audio.flat("pit_win", -4.0)
				else:
					hud.big_for(lv, "FINISHED  " + lv.finish_text, UiTheme.ACCENT_2, 2.4)
			hud.feed("%s finished  %s" % [who(id), PitConfig.time_text(t)], color_of(id))
		Proto.M_RESULTS:
			results = msg[1]
			match_over = bool(msg[2])
			_rounds_seen += 1
			for row: Array in results:
				if roster.has(int(row[0])):
					roster[int(row[0])].wins = int(row[6])
			# The results speak now: the race's callouts make way.
			for lv2 in locals:
				lv2.bigs.clear()
			hud.show_results()
			_results_shown = Time.get_ticks_msec()
			if not results.is_empty() and bool(results[0][7]):
				var win_id := int(results[0][0])
				Audio.flat("pit_win" if is_local(win_id) else "pit_round", -3.0)
				if is_local(win_id):
					hud.cheer(local_by_id(win_id))
					if match_over:
						Audio.flat("award", -4.0)
			if match_over:
				_ladder_report()
			for id: int in roster:
				roster[id].time = 0.0
		Proto.M_RESET:
			var lv := local_by_id(int(msg[1]))
			_resets_seen += 1
			if lv != null:
				lv.sim.put_back(int(msg[2]))
				hud.big_for(lv, "BACK TO %s" % ("THE START" if int(msg[2]) == 0 else "CHECKPOINT %d" % int(msg[2])), UiTheme.ACCENT, 1.4)
		Proto.M_FELL:
			var id := int(msg[1])
			if not is_local(id) and not bool(roster.get(id, {}).get("bot", false)):
				hud.feed("%s fell in" % name_of(id), UiTheme.MUTED)

## Host: messages addressed to a couch guest or a bot.
func _on_bot_message(id: int, msg: Array) -> void:
	if int(msg[0]) != Proto.M_RESET:
		return
	var lv := local_by_id(id)
	if lv != null:
		lv.sim.put_back(int(msg[2]))
	elif bots.has(id):
		(bots[id] as PitBot).sim.put_back(int(msg[2]))

func _sims_except(id: int) -> Array:
	var out: Array = []
	for lv in locals:
		if lv.id != id:
			out.append(lv.sim)
	for bid: int in bots:
		if bid != id:
			out.append((bots[bid] as PitBot).sim)
	return out

func _on_snap(msg: Array) -> void:
	_snaps += 1
	var t := Net.now()
	for row: Array in msg[2]:
		var id := int(row[0])
		if is_local(id) or bots.has(id):
			continue
		var g: Dictionary = ghosts.get(id, {})
		var p: Vector2 = row[1]
		if g.is_empty():
			g = {"pos": p, "prev": p, "t0": t - 0.05, "t1": t}
		else:
			var jump := (g.pos as Vector2).distance_to(p) > 0.05
			g.prev = p if jump else g.pos
			g.pos = p
			g.t0 = g.t1
			g.t1 = t
		g.state = int(row[2])
		g.progress = float(row[3])
		g.cp = int(row[4])
		ghosts[id] = g

func _on_peer_gone(id: int) -> void:
	if server != null:
		server.remove_player(id)

func _on_session_ended(reason: String) -> void:
	Settings.menu_notice = reason
	get_tree().change_scene_to_file.call_deferred(MENU)

func leave_game() -> void:
	if Party.leave_game():
		return
	Net.leave()
	Settings.menu_notice = ""
	get_tree().change_scene_to_file.call_deferred(MENU)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		hud.toggle_pause()
		get_viewport().set_input_as_handled()
		return
	if paused:
		return
	if event.is_action_pressed("ui_accept") and server != null and phase == PitServer.Phase.WARMUP and not _is_level_key(event):
		server.skip_warmup()
	# On the results screen Enter / Space / A moves on: the host starts the
	# next round now, a guest just hides the table.
	elif phase == PitServer.Phase.RESULTS and not results.is_empty() and _is_continue(event) \
			and Time.get_ticks_msec() - _results_shown > 800:
		get_viewport().set_input_as_handled()
		if server != null:
			server.skip_results()
		else:
			results.clear()

static func _is_continue(event: InputEvent) -> bool:
	if event.is_echo():
		return false
	return event.is_action_pressed("ui_accept") or (event is InputEventKey and event.pressed and _is_level_key(event))

## Space and Enter level the board on the keyboard: they never skip the warm-up.
static func _is_level_key(event: InputEvent) -> bool:
	var k := event as InputEventKey
	return k != null and k.physical_keycode in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]

func _quit_summary() -> void:
	Settings.quit_after = 0.0
	print("[pit-summary] id %d maze %s phase %d snaps %d ghosts %d cps_seen %d finishes_seen %d rounds_seen %d resets %d roster %d locals %d dropped %d fps %d geo_ok %d geo_bad %d" % [
		Net.local_id, maze.id, phase, _snaps, ghosts.size(), _cps_seen, _finishes_seen, _rounds_seen, _resets_seen,
		roster.size(), locals.size(), Net.dropped_messages, Engine.get_frames_per_second(), _geo_ok, _geo_bad])
	for lv in locals:
		print("[pit-local] P%d %s id %d cp %d falls %d state %d progress %.2f" % [lv.slot + 1, lv.device, lv.id, lv.sim.cp, lv.sim.falls, lv.sim.state, lv.sim.progress()])
	if server != null:
		print("[pit-host-summary] " + server.summary())
	_stop_roll_audio()
	Audio.quit_game()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and server != null:
		print("[pit-host] ", server.summary())
