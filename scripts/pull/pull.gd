extends Node3D
## The Timberline scene, the same on every peer (scenes/pull.tscn). One
## shared tower. On the machine whose turn it is (a player's own, or the
## host for bots and hot-seat guests) the tower is live physics: PullTurn
## runs the pull and this scene streams every block's transform to the host
## 30 times a second (P_PULL). Everywhere else the tower is frozen and
## replays the host's relay of that stream (P_SNAP), interpolated 0.1 s
## behind. The host's PullServer gets everything through the Net loopback.

const MENU := "res://scenes/pull_menu.tscn"
const STREAM_INTERVAL := 1.0 / 30.0
const SNAP_DELAY := 0.1

var server: PullServer
var setup := {}
var phase := PullServer.Phase.LOBBY
var phase_left := 0.0
var roster := {}  # id -> {name, color, bot, points, pulls, falls, guest}
var order: Array = []  # ids in turn order
var tower: PullTower
var cam: PullCam
var hud: PullHud
var input: PullInput
var turn: PullTurn
var bot: PullBot
var autopilot := false
var paused := false
var cur_turn := 0
var current := -1
var turn_limit := 30.0
var clock := 0.0
var clock_stopped := false
var results: Array = []
var final := false
var last_loser := -1
## Hot-seat players on this machine (the host's guests): ids.
var guests: Array = []
# The local turn's stream.
var _streaming := false
## This machine runs the current turn (its view comes from PullTurn, not the stream).
var _local := false
var _stream_until := 0.0
var _stream_in := 0.0
var _seq := 0
var _done_sent := false
# Spectating: [time, frames] pairs, and the latest stream fields.
var _snaps: Array = []
var _spec_stage := 0
var _spec_sel := -1
var _spec_corner := 0
var _spec_strain := 0.0
var _building := false
var _build_in := 0.0
var _beeped := -1
var _results_shown := 0
var _prev_hz := 60
var _prev_steps := 4
# Sounds.
var _scrape: AudioStreamPlayer
var _creak: AudioStreamPlayer
var _impacts := 0
var _impact_t := 0.0
var _dust_cd := 0.0
# Test-run counters (the --quit-after summary).
var _elapsed := 0.0
## The tower at this turn's start (for counting what came down, as a spectator too).
var _turn_start := PackedFloat32Array()
var _downs_seen := 0
## SWAY counts from the moment the block was taken hold of.
var _sway_from := PackedFloat32Array()
var _sway_stage := 0
var _downs_now := 0
## Real-time end of the topple's slow motion (msec), 0 when off.
var _slow_until := 0
var _turns_seen := 0
var _snaps_seen := 0
var _falls_seen := 0
var _rounds_seen := 0
var _my_turns := 0

func _ready() -> void:
	PullConfig.ensure()
	Settings.last_game = "pull"
	_prev_hz = Engine.physics_ticks_per_second
	Engine.physics_ticks_per_second = PullTower.PHYSICS_HZ
	# The project allows 4 steps a frame: at 240 Hz that is slow motion under
	# 60 fps. A step costs about 0.9 ms, so allow enough for 15 fps.
	_prev_steps = Engine.max_physics_steps_per_frame
	Engine.max_physics_steps_per_frame = PullTower.MAX_STEPS
	if not Net.active():
		Net.host_lan(Settings.port)
	PullStage.build(self)
	tower = PullTower.new()
	add_child(tower)
	tower.impact.connect(_on_impact)
	cam = PullCam.new()
	add_child(cam)
	cam.make_current()
	input = PullInput.new()
	input.camera = cam
	input.tower = tower
	turn = PullTurn.new(tower)
	hud = PullHud.new()
	hud.game = self
	add_child(hud)
	autopilot = Settings.bot
	if Net.is_host():
		server = PullServer.new(self)
		setup = server.setup
		phase = server.phase
		phase_left = server.left
		tower.build(int(setup.seed), int(setup.layers), PullStage.dress_block)
	else:
		_take_welcome(Net.welcome_state)
	_loops()
	Audio.play_music("pull_loop")
	Net.message.connect(_on_message)
	Net.session_ended.connect(_on_session_ended)
	Net.peer_gone.connect(_on_peer_gone)
	if server != null:
		var names := PackedStringArray()
		for i in range(1, PullConfig.hotseat):
			names.append("Player %d" % (i + 1))
		guests = server.add_local(Net.local_id, Settings.player_name, names)
		_sync_roster_from_server()
		Lan.game_tag = "pull"
		Lan.game_map = "round %d" % int(setup.round)
	Net.set_dispatch(true)
	print("[pull] %s (%d layers, seed %d)" % ["hosting" if Net.is_host() else "joined", int(setup.get("layers", 15)), int(setup.get("seed", 0))])

func _exit_tree() -> void:
	Engine.physics_ticks_per_second = _prev_hz
	Engine.max_physics_steps_per_frame = _prev_steps
	Engine.time_scale = 1.0
	Lan.game_tag = ""
	Lan.game_map = ""
	Net.set_dispatch(false)
	_stop_loops()

## Stop the scrape and creak loops and let go of their streams (a loop
## still playing when the app quits leaks its playback).
func _stop_loops() -> void:
	for p in [_scrape, _creak]:
		if p != null and is_instance_valid(p):
			p.stop()
			p.stream = null

func _loops() -> void:
	_scrape = AudioStreamPlayer.new()
	_scrape.bus = "SFX"
	_scrape.stream = Audio.streams.get("pull_scrape_loop")
	_scrape.volume_db = -60.0
	add_child(_scrape)
	_creak = AudioStreamPlayer.new()
	_creak.bus = "SFX"
	_creak.stream = Audio.streams.get("pull_creak_loop")
	_creak.volume_db = -60.0
	add_child(_creak)
	for p in [_scrape, _creak]:
		if p.stream != null:
			p.play()

# --- Roster -------------------------------------------------------------------------

func _sync_roster_from_server() -> void:
	_take_rows(server.roster_rows())

func _take_rows(rows: Array) -> void:
	roster.clear()
	order.clear()
	for row: Array in rows:
		var id := int(row[0])
		roster[id] = {"name": str(row[1]), "color": int(row[2]), "bot": bool(row[3]), "points": int(row[4]),
			"pulls": int(row[5]), "falls": int(row[6]), "guest": bool(row[7]) if row.size() > 7 else false}
		order.append(id)

func color_of(id: int) -> Color:
	var r: Dictionary = roster.get(id, {})
	return Player.COLORS[clampi(int(r.get("color", 0)), 0, Player.COLORS.size() - 1)]

## What the HUD calls a player: "YOU" for the local player (pass-the-pad
## keeps real names, since several people share the screen).
func name_of(id: int) -> String:
	return shown_name(id, str(roster.get(id, {}).get("name", "?")))

func shown_name(id: int, raw: String) -> String:
	return "YOU" if id == Net.local_id and not hotseat() else raw

func hotseat() -> bool:
	return not guests.is_empty()

## A person at this machine plays this id (this player or a hot-seat guest).
func is_human_here(id: int) -> bool:
	return id == Net.local_id or guests.has(id)

## This machine simulates this id's turns (its people; on the host, the bots too).
func runs_turn_of(id: int) -> bool:
	if is_human_here(id):
		return true
	return server != null and bool(roster.get(id, {}).get("bot", false))

func is_my_turn() -> bool:
	return phase == PullServer.Phase.TURN and is_human_here(current) and not autopilot

## Rows for the HUD's order panel: [id, name, color, points, lost_last, you].
## The local player's results row ([] if none, or in pass-the-pad).
func my_result() -> Array:
	if hotseat():
		return []
	for row: Array in results:
		if int(row[0]) == Net.local_id:
			return row
	return []

## One loud line for the results: who won (or how you did), and how close.
## Returns [headline, colour, sub-line].
func result_headline() -> Array:
	if results.is_empty():
		return ["", Color.WHITE, ""]
	var me := my_result()
	var lead: Array = results[0]
	if not final:
		var loser := ""
		for row: Array in results:
			if bool(row[8]):
				loser = shown_name(int(row[0]), str(row[1]))
		var standing := _standing(me)
		if me.is_empty():
			return ["%s TOPPLED IT" % loser.to_upper() if loser != "" else "ROUND OVER", PullHud.WOOD, "Topple penalty: -3 pts. Pull blocks for +1 (+2 risky)."]
		if bool(me[8]):
			return ["YOU TOPPLED IT", UiTheme.ACCENT, _cap(standing)]
		var said := ("%s toppled it (-3)." % loser) if loser != "" else ""
		if standing != "":
			said = (said + "  " if said != "" else "") + _cap(standing)
		return ["YOU KEPT IT UP", Color("#b4f08a"), said]
	if me.is_empty():
		return ["%s WINS!" % str(lead[1]).to_upper(), PullHud.WOOD, "%d pts · %s" % [int(lead[3]), _topples(int(lead[5]))]]
	if int(me[7]) == 1:
		var shared := 0
		for row: Array in results:
			if int(row[7]) == 1:
				shared += 1
		var second: Array = results[1] if results.size() > 1 else []
		var by := int(me[3]) - (int(second[3]) if not second.is_empty() else 0)
		if shared > 1:
			return ["YOU SHARE 1ST!", UiTheme.ACCENT_2, "Level on points, topples and clean pulls"]
		return ["YOU WIN!", UiTheme.ACCENT_2, ("%d pts, %d ahead of anyone" % [int(me[3]), by]) if by > 0 else "Level on points, ahead on tie-breakers"]
	return ["%s PLACE" % _ordinal(int(me[7])), PullHud.WOOD, _cap(_standing(me))]

## How close you are to the lead ("2 pts behind Birch").
func _standing(me: Array) -> String:
	if me.is_empty() or results.is_empty():
		return ""
	var best: Array = []
	for row: Array in results:
		if int(row[0]) != int(me[0]) and (best.is_empty() or int(row[3]) > int(best[3])):
			best = row
	if best.is_empty():
		return ""
	var diff := int(best[3]) - int(me[3])
	if diff > 0:
		return "%d pt%s behind %s" % [diff, "" if diff == 1 else "s", str(best[1])]
	if diff == 0:
		return "level with %s on %d pts" % [str(best[1]), int(me[3])]
	return "you lead by %d pt%s" % [-diff, "" if diff == -1 else "s"]

static func _topples(n: int) -> String:
	return "no topples" if n == 0 else ("1 topple" if n == 1 else "%d topples" % n)

static func _cap(t: String) -> String:
	return t if t == "" else t[0].to_upper() + t.substr(1)

static func _ordinal(n: int) -> String:
	return "%d%s" % [n, ["TH", "ST", "ND", "RD"][n] if n < 4 else "TH"]

func order_rows() -> Array:
	var out: Array = []
	for id: int in order:
		if roster.has(id):
			var r: Dictionary = roster[id]
			out.append([id, name_of(id), color_of(id), int(r.points), id == last_loser, is_human_here(id) and not hotseat(), int(r.falls)])
	return out

# --- Host hooks (PullServer) -------------------------------------------------------------

func host_build(p_seed: int, layers: int) -> void:
	_end_local_turn()
	tower.set_dynamic(false)
	tower.build(p_seed, layers, PullStage.dress_block)
	tower.set_dynamic(true)
	tower.apply_state(PullTower.initial_state(tower.dims))
	_building = true
	_build_in = 0.0

func host_settled() -> PackedFloat32Array:
	_building = false
	var s := tower.state()
	tower.set_dynamic(false)
	return s

# --- Turns ---------------------------------------------------------------------------

func _begin_turn(t: int, who: int, limit: float, state: PackedFloat32Array) -> void:
	# The last turn ran out of time and nothing fell: its player passed (the
	# host gives a person one idle pass a round).
	if phase == PullServer.Phase.TURN and roster.has(current) and current != who and not clock_stopped and clock <= 0.05:
		hud.feed("%s ran out of time without touching a block: a pass (once a round)" % name_of(current), UiTheme.ACCENT_2)
		_settle_call(null)
	elif phase == PullServer.Phase.TURN:
		_settle_call(false)
	if server != null:
		_sync_roster_from_server()
	cur_turn = t
	current = who
	turn_limit = limit
	clock = limit
	clock_stopped = false
	_beeped = -1
	_snaps.clear()
	_spec_stage = PullTurn.Stage.SELECT
	_spec_sel = -1
	_spec_strain = 0.0
	_turns_seen += 1
	var cleared := 0
	for i in range(tower.count()):
		if PullTower.is_out(state, i) and not tower.gone[i]:
			cleared += 1
	if cleared > 0 and not _local:
		hud.feed("%d stray block%s cleared away" % [cleared, "" if cleared == 1 else "s"], UiTheme.MUTED)
	_turn_start = state
	_sway_from = state
	_downs_seen = 0
	_downs_now = 0
	tower.release_hold()
	_local = runs_turn_of(who)
	# A heads-up for whoever goes after this one (at a big table it's a wait).
	var wi := order.find(who)
	if wi >= 0 and order.size() > 2 and not hotseat():
		var nxt: int = order[(wi + 1) % order.size()]
		if is_human_here(nxt) and nxt != who:
			hud.feed("You're up next, after %s" % name_of(who), UiTheme.ACCENT_2)
	if _local:
		_streaming = true
		_stream_until = 0.0
		_done_sent = false
		turn.begin(state, limit, _spec_corner)
		input.clear()
		if is_human_here(who):
			_my_turns += 1
		if is_human_here(who) and not autopilot:
			if _my_turns == 1:
				print("[pull] first turn of yours at %.1f s" % (Time.get_ticks_msec() / 1000.0))
			bot = null
			Audio.flat("pull_turn", -4.0)
			hud.big("YOUR TURN" if not hotseat() else "%s, YOUR TURN" % name_of(who).to_upper(), color_of(who).lightened(0.2), 1.4)
		else:
			var skill := PullConfig.bot_skill() if not is_human_here(who) else 2
			bot = PullBot.new(skill, who * 131 + t)
			bot.brisk = PullBot.brisk_for(order.size())
	else:
		_streaming = false
		bot = null
		tower.set_dynamic(false)
		tower.apply_state(state)
		if not bool(roster.get(who, {}).get("bot", false)):
			Audio.flat("pull_tick", -14.0)

func _end_local_turn() -> void:
	_streaming = false
	_local = false
	bot = null
	tower.release_hold()

func _physics_process(delta: float) -> void:
	if _streaming and phase == PullServer.Phase.TURN or _streaming and phase == PullServer.Phase.FALL:
		var it := {}
		if not paused or bot != null:
			if bot != null:
				it = bot.intent(turn, delta)
			else:
				it = input.intent(turn, delta)
		turn.step(delta, it)
		_turn_events()
		_stream(delta)
	elif _building and server != null:
		_build_in -= delta
		if _build_in <= 0.0:
			_build_in = STREAM_INTERVAL
			_seq += 1
			Net.send_to_host([Proto.P_PULL, -1, _seq, PullTurn.Stage.SETTLE, -1, Vector2(_spec_corner, 0.0), 0.0, tower.state()], false)
	if server != null:
		server.tick(delta)

func _stream(delta: float) -> void:
	if turn.stage == PullTurn.Stage.DONE and not _done_sent:
		_done_sent = true
		_send([Proto.P_DONE, cur_turn, 0, tower.state()])
		# The tower keeps simulating here until the next turn hands it on.
		_streaming = false
		return
	if turn.stage == PullTurn.Stage.FALLING and not _done_sent:
		_done_sent = true
		_stream_until = turn.t_stage + PullTurn.FALL_STREAM
		_send([Proto.P_DONE, cur_turn, 1, tower.state()])
	if turn.stage == PullTurn.Stage.FALLING and turn.t_stage > PullTurn.FALL_STREAM:
		_streaming = false
		return
	_stream_in -= delta
	if _stream_in <= 0.0:
		_stream_in += STREAM_INTERVAL
		_seq += 1
		_send([Proto.P_PULL, cur_turn, _seq, int(turn.stage), turn.sel, Vector2(turn.corner, turn.focus_y()), tower.strain, tower.state()], false)

## The turn-taker's messages: this player straight to the host, a bot or
## guest through the loopback as itself.
func _send(msg: Array, reliable := true) -> void:
	if current == Net.local_id:
		Net.send_to_host(msg, reliable)
	else:
		Net.send_from(current, msg, reliable)

func _turn_events() -> void:
	for e: Array in turn.events:
		match str(e[0]):
			"select":
				if is_my_turn():
					Audio.flat("pull_tick", -16.0, 0.05, 1.3)
			"rotate":
				if is_my_turn():
					Audio.flat("pull_tick", -12.0, 0.05, 0.9)
			"grab":
				Audio.flat("pull_grab", -6.0, 0.08)
			"let_go":
				Audio.flat("pull_grab", -10.0, 0.08, 0.8)
			"free":
				Audio.flat("pull_free", -4.0, 0.05)
				if turn.sel >= 0 and turn.sel < tower.count():
					PullStage.emit_dust(self, tower.blocks[turn.sel].global_position, 10, 0.7)
			"slot":
				Audio.flat("pull_tick", -14.0, 0.05, 1.1)
			"place":
				Audio.flat("pull_place", -3.0, 0.06)
				cam.kick(0.08)
				if turn.sel >= 0 and turn.sel < tower.count():
					PullStage.emit_dust(self, tower.blocks[turn.sel].global_position - Vector3(0, PullTower.H * 0.45, 0), 12, 0.85)
			"stood":
				Audio.flat("pull_stood", -6.0)
				hud.big("IT STANDS", Color("#b4f08a"), 1.6)
			"time":
				if is_my_turn():
					hud.big("TIME!", UiTheme.ACCENT, 1.4)
			"fell":
				_slow_motion()
			"cleared":
				hud.feed("%d stray block%s cleared away" % [int(e[1]), "" if int(e[1]) == 1 else "s"], UiTheme.MUTED)
	turn.events.clear()
	_spec_corner = turn.corner

# --- Frame -------------------------------------------------------------------------------

var _seen_stage := -1

func _process(delta: float) -> void:
	_elapsed += delta
	if Settings.quit_after > 0.0 and _elapsed >= Settings.quit_after:
		_quit_summary()
	phase_left = maxf(0.0, phase_left - delta)
	# Once the next player takes hold, the last turn's callout gets out of the way.
	var now_stage := view_stage() if phase == PullServer.Phase.TURN else -1
	if now_stage == PullTurn.Stage.PULL and _seen_stage != PullTurn.Stage.PULL:
		hud.cut_bigs(0.15)
	_seen_stage = now_stage
	if phase == PullServer.Phase.TURN and not clock_stopped:
		clock = maxf(0.0, clock - delta)
		var n := int(ceil(clock))
		if n != _beeped and n >= 1 and n <= 5:
			_beeped = n
			Audio.flat("pull_tick", -2.0 if is_my_turn() else -10.0, 0.0, 1.6)
	if not _streaming and not (server != null and _building):
		_spectate()
	_count_downs()
	var vs := view_stage()
	if vs == PullTurn.Stage.PULL and _sway_stage != PullTurn.Stage.PULL:
		_sway_from = tower.state()
	_sway_stage = vs
	if _slow_until > 0:
		var left_ms := _slow_until - Time.get_ticks_msec()
		Engine.time_scale = 1.0 if left_ms <= 0 else lerpf(1.0, 0.3, clampf(float(left_ms) / 700.0, 0.0, 1.0))
		if left_ms <= 0:
			_slow_until = 0
	_camera(delta)
	_audio(delta)
	_highlight()

## Frozen tower: show the relayed stream SNAP_DELAY behind.
func _spectate() -> void:
	if _snaps.size() < 1:
		return
	var t := Net.now() - SNAP_DELAY
	while _snaps.size() > 2 and float(_snaps[1][0]) <= t:
		_snaps.pop_front()
	var a: Array = _snaps[0]
	var b: Array = _snaps[1] if _snaps.size() > 1 else a
	var span := maxf(0.001, float(b[0]) - float(a[0]))
	var k := clampf((t - float(a[0])) / span, 0.0, 1.0)
	tower.show_frames(a[1], b[1], k)

## The tower going over, on the machine that simulates it: a moment of slow
## motion (the stream carries it to everyone).
func _slow_motion() -> void:
	if DisplayServer.get_name() == "headless":
		return
	_slow_until = Time.get_ticks_msec() + 1600

## Blocks down this turn (TOPPLE_BLOCKS and the tower is down); a stray or two
## gets called out.
func _count_downs() -> void:
	if phase != PullServer.Phase.TURN or tower.count() == 0:
		return
	if _local:
		_downs_now = turn.downs.size()
	elif _spec_stage < PullTurn.Stage.CARRY and _turn_start.size() == tower.count() * PullTower.STRIDE:
		_downs_now = PullTower.came_down(_turn_start, tower.state(), _spec_sel).size()
	if _downs_now > _downs_seen:
		_downs_seen = _downs_now
		if _downs_now < PullTower.TOPPLE_BLOCKS:
			var more := PullTower.TOPPLE_BLOCKS - _downs_now
			hud.big("ONE OFF!" if _downs_now == 1 else "TWO OFF!", UiTheme.ACCENT_2, 1.6,
				"%s more and the tower's down" % ("One" if more == 1 else "Two"))
			Audio.flat("pull_clack", -2.0, 0.1, 0.8)

func view_downs() -> int:
	return _downs_now

func view_stage() -> int:
	return int(turn.stage) if _local else _spec_stage

func view_strain() -> float:
	return tower.strain if _local else _spec_strain

## 0..1: how much the tower is moving.
func view_sway() -> float:
	if _sway_from.size() != tower.count() * PullTower.STRIDE:
		return 0.0
	var skip := _view_sel()
	if _local and turn.taken >= 0:
		skip = turn.taken
	return clampf(PullTower.shift(_sway_from, tower.state(), skip) / PullTower.SWAY_FULL, 0.0, 1.0)

func _view_sel() -> int:
	return turn.sel if _local else _spec_sel

func view_sel() -> int:
	return _view_sel()

func _camera(delta: float) -> void:
	var stage := view_stage()
	var carrying := phase == PullServer.Phase.TURN and stage >= PullTurn.Stage.CARRY and stage <= PullTurn.Stage.LOWER
	tower.quiet = _view_sel() if carrying else -1
	var h := PullTower.height_of(tower.state(), tower.dims) if tower.count() > 0 else 15.0
	var ctx := {"corner": turn.corner if _local else _spec_corner, "height": h, "wobble": tower.wobble}
	var sel := _view_sel()
	if sel >= 0 and sel < tower.count():
		var b := tower.blocks[sel]
		ctx.sel_pos = b.global_position
		var bx := b.global_basis.x
		bx.y = 0.0
		bx = bx.normalized()
		var view := PullTurn.view_dir(int(ctx.corner))
		ctx.axis = bx if bx.dot(view) >= 0.0 else -bx
		ctx.top = b.global_position
	match phase:
		PullServer.Phase.LOBBY, PullServer.Phase.RESULTS:
			cam.mode = PullCam.Mode.ORBIT
		PullServer.Phase.BUILD:
			cam.mode = PullCam.Mode.ORBIT
		PullServer.Phase.FALL:
			cam.mode = PullCam.Mode.FALL
		PullServer.Phase.TURN:
			match stage:
				PullTurn.Stage.SELECT: cam.mode = PullCam.Mode.SELECT
				PullTurn.Stage.PULL: cam.mode = PullCam.Mode.PULL
				PullTurn.Stage.CARRY, PullTurn.Stage.PLACE, PullTurn.Stage.LOWER: cam.mode = PullCam.Mode.PLACE
				PullTurn.Stage.SETTLE, PullTurn.Stage.DONE: cam.mode = PullCam.Mode.SETTLE
				_: cam.mode = PullCam.Mode.FALL
	cam.follow(delta, ctx)

func _highlight() -> void:
	var sel := _view_sel()
	var stage := view_stage()
	var locked := turn.locked
	for i in range(tower.meshes.size()):
		var mi := tower.meshes[i]
		var g := 0.0
		if phase == PullServer.Phase.TURN and i == sel and stage <= PullTurn.Stage.LOWER:
			g = 1.0 if stage == PullTurn.Stage.SELECT else 0.45
		mi.set_instance_shader_parameter("glow", g)
		var dim := 1.0 if phase == PullServer.Phase.TURN and stage == PullTurn.Stage.SELECT and i in locked and is_my_turn() else 0.0
		mi.set_instance_shader_parameter("dim", dim)

func _audio(delta: float) -> void:
	var stage := view_stage()
	var slide := 0.0
	var strain := view_strain()
	if stage == PullTurn.Stage.PULL:
		var sel := _view_sel()
		if sel >= 0 and sel < tower.count():
			slide = tower.blocks[sel].linear_velocity.length() if _local else tower._last_v[sel].length()
			_dust_cd -= delta
			if slide > 0.25 and _dust_cd <= 0.0:
				_dust_cd = 0.22
				PullStage.emit_dust(self, tower.blocks[sel].global_position, 5, 0.45)
	var sway := view_sway()
	var s_target := -60.0 if slide < 0.03 else clampf(-26.0 + 22.0 * sqrt(slide / 1.5), -26.0, -4.0)
	_scrape.volume_db = lerpf(_scrape.volume_db, s_target, 1.0 - exp(-12.0 * delta))
	_scrape.pitch_scale = clampf(0.8 + slide * 0.35, 0.8, 1.5)
	var tension := 0.0
	if stage == PullTurn.Stage.PULL:
		tension = maxf(strain * strain, sway)
	elif stage >= PullTurn.Stage.CARRY and stage <= PullTurn.Stage.SETTLE:
		tension = sway
	var c_target := -60.0 if tension < 0.05 else clampf(-30.0 + 26.0 * tension, -30.0, -3.0)
	_creak.volume_db = lerpf(_creak.volume_db, c_target, 1.0 - exp(-6.0 * delta))
	_creak.pitch_scale = clampf(0.85 + 0.3 * strain - 0.1 * sway, 0.7, 1.3)
	Audio.muffle_music(clampf(tension * 0.8, 0.0, 0.7) if phase == PullServer.Phase.TURN else 0.0)
	_impact_t -= delta
	if _impact_t <= 0.0:
		_impact_t = 0.25
		_impacts = 0

func _on_impact(pos: Vector3, strength: float) -> void:
	_impacts += 1
	if _impacts > 6:
		return
	var vol := clampf(-28.0 + 6.0 * strength, -28.0, -2.0)
	var d := cam.global_position.distance_to(pos)
	vol -= clampf((d - 20.0) * 0.25, 0.0, 12.0)
	Audio.flat("pull_clack", vol, 0.14, clampf(1.3 - strength * 0.03, 0.75, 1.3))
	if strength > 6.0:
		cam.kick(clampf(strength * 0.01, 0.0, 0.2))

# --- Messages ------------------------------------------------------------------------------

func _take_welcome(state: Dictionary) -> void:
	setup = state.get("setup", setup)
	phase = int(state.get("phase", 0)) as PullServer.Phase
	phase_left = float(state.get("left", 0.0))
	_take_rows(state.get("roster", []))
	tower.build(int(setup.get("seed", 1)), int(setup.get("layers", 15)), PullStage.dress_block)
	var tw: PackedFloat32Array = state.get("tower", PackedFloat32Array())
	if tw.size() == tower.count() * PullTower.STRIDE:
		tower.apply_state(tw)
	cur_turn = int(state.get("turn", 0))
	current = int(state.get("current", -1))
	turn_limit = float(state.get("limit", 30.0))
	clock = phase_left
	clock_stopped = bool(state.get("stopped", false))

func _on_message(from: int, msg: Array) -> void:
	var kind: int = msg[0]
	if server != null and kind in Proto.FROM_CLIENT:
		server.handle(from, msg)
		if kind == Proto.HELLO or kind == Proto.LOOK:
			_sync_roster_from_server()
		return
	match kind:
		Proto.WELCOME:
			Net.send_to_host([Proto.LOOK, Settings.color_pref, 0])
		Proto.JOINED:
			var id := int(msg[1])
			if not roster.has(id):
				roster[id] = {"name": str(msg[2]), "color": int(msg[3]), "bot": bool(msg[4]), "points": 0, "pulls": 0, "falls": 0, "guest": false}
				order.append(id)
			if server != null:
				_sync_roster_from_server()
			if not bool(msg[4]) and not is_human_here(id):
				hud.feed("%s joined" % str(msg[2]), color_of(id))
		Proto.LEFT:
			var id := int(msg[1])
			if roster.has(id) and not bool(roster[id].bot):
				hud.feed("%s left" % name_of(id), UiTheme.MUTED)
			roster.erase(id)
			order.erase(id)
		Proto.LOOK_SET:
			var id := int(msg[1])
			if roster.has(id):
				roster[id].color = int(msg[2])
		Proto.P_SETUP:
			setup = msg[1]
			if server == null:
				tower.set_dynamic(false)
				tower.build(int(setup.seed), int(setup.layers), PullStage.dress_block)
			_snaps.clear()
			results.clear()
			last_loser = -1 if int(setup.get("round", 1)) == 1 else last_loser
			if int(setup.get("round", 1)) == 1:
				final = false
				for id: int in roster:
					roster[id].points = 0
					roster[id].pulls = 0
					roster[id].falls = 0
			if server != null:
				Lan.game_map = "round %d" % int(setup.round)
		Proto.P_TURN:
			if server != null:
				_sync_roster_from_server()
			_begin_turn(int(msg[1]), int(msg[2]), float(msg[3]), msg[4])
		Proto.P_SNAP:
			_on_snap(msg)
		Proto.P_FLOW:
			var p := int(msg[1]) as PullServer.Phase
			var left := float(msg[2])
			if p == PullServer.Phase.TURN and left < 0.0:
				clock_stopped = true
			else:
				phase_left = left
				if p == PullServer.Phase.TURN:
					clock = left
			_enter_phase(p)
		Proto.P_FELL:
			_on_fell(int(msg[1]), int(msg[2]), int(msg[3]))
		Proto.P_RESULTS:
			results = msg[1]
			final = bool(msg[2])
			_rounds_seen += 1
			for row: Array in results:
				var id := int(row[0])
				if roster.has(id):
					roster[id].points = int(row[3])
					roster[id].pulls = int(row[4])
					roster[id].falls = int(row[5])
			hud.show_results()
			_results_shown = Time.get_ticks_msec()
			var me := my_result()
			if final and not results.is_empty():
				_report_ladder()
				var won := not me.is_empty() and int(me[7]) == 1 and not hotseat()
				Audio.flat("pull_win" if won else "pull_round", -1.0 if won else -3.0)
				if won:
					cam.kick(0.2)
			else:
				Audio.flat("pull_round" if me.is_empty() or not bool(me[8]) else "pull_lose", -6.0)

func _enter_phase(p: PullServer.Phase) -> void:
	var old := phase
	phase = p
	if p == old:
		return
	match p:
		PullServer.Phase.BUILD:
			results.clear()
			if old != PullServer.Phase.LOBBY:
				hud.big("ROUND %d" % int(setup.get("round", 1)), PullHud.WOOD, 1.6, "A fresh tower")
			else:
				hud.big("STACK UP", PullHud.WOOD, 1.6, "Pull a block, put it on top. Don't topple it.")
			Audio.flat("pull_place", -6.0)
		PullServer.Phase.RESULTS:
			_end_local_turn()
		PullServer.Phase.LOBBY:
			_end_local_turn()

func _on_snap(msg: Array) -> void:
	var t := int(msg[1])
	var frames: PackedFloat32Array = msg[7]
	if frames.size() != tower.count() * PullTower.STRIDE:
		return
	if _streaming:
		return
	if t != cur_turn and t != -1:
		return
	_snaps_seen += 1
	_snaps.append([Net.now(), frames])
	if _snaps.size() > 12:
		_snaps.pop_front()
	_spec_stage = int(msg[3])
	_spec_sel = int(msg[4])
	var view: Vector2 = msg[5]
	_spec_corner = int(view.x)
	_spec_strain = float(msg[6])
	if t == -1:
		_spec_stage = PullTurn.Stage.SELECT
		_spec_sel = -1

func _on_fell(t: int, who: int, cause: int) -> void:
	_falls_seen += 1
	_settle_call(true if cause == PullServer.CAUSE_FELL else null)
	last_loser = who
	if _streaming and turn.stage < PullTurn.Stage.FALLING:
		_slow_motion()
		# The host saw it go first: keep streaming the fall.
		turn.result = 1
		turn.stage = PullTurn.Stage.FALLING
		turn.t_stage = 0.0
		_done_sent = true
		tower.release_hold()
	if not _streaming:
		_spec_stage = PullTurn.Stage.FALLING
	var name := name_of(who)
	if cause == PullServer.CAUSE_TIME:
		hud.big("TIME'S UP", UiTheme.ACCENT, 2.6, "%s took too long" % name if not is_human_here(who) or hotseat() else "You took too long")
		Audio.flat("pull_lose", -4.0)
	else:
		var sub := "%s toppled it" % name if not is_human_here(who) or hotseat() else "You toppled it"
		hud.big("TIMBER!", UiTheme.ACCENT, 2.8, sub)
		Audio.flat("pull_crash", -2.0)
		cam.kick(0.35)
		if is_human_here(who) and not hotseat():
			Audio.flat("pull_lose", -6.0)

func _on_peer_gone(id: int) -> void:
	if server != null:
		server.remove_player(id)
		_sync_roster_from_server()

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
	var pulling := is_my_turn() and _streaming and turn.stage == PullTurn.Stage.PULL
	if event.is_action_pressed("pause") and not pulling:
		hud.toggle_pause()
		get_viewport().set_input_as_handled()
		return
	if paused:
		return
	if is_my_turn() and _streaming:
		input.handle_event(event)
	elif can_call() and not event.is_echo():
		if event.is_action_pressed("ui_up") or (event is InputEventKey and (event as InputEventKey).pressed and (event as InputEventKey).physical_keycode == KEY_W):
			_make_call(1)
		elif event.is_action_pressed("ui_down") or (event is InputEventKey and (event as InputEventKey).pressed and (event as InputEventKey).physical_keycode == KEY_S):
			_make_call(-1)
	var accept := event.is_action_pressed("ui_accept") and not event.is_echo()
	if accept and server != null and phase == PullServer.Phase.LOBBY:
		server.skip_lobby()
	elif accept and phase == PullServer.Phase.RESULTS and Time.get_ticks_msec() - _results_shown > 800:
		get_viewport().set_input_as_handled()
		if server != null:
			server.skip_results()
		else:
			results.clear()

# --- Calling it (while someone else pulls) ------------------------------------------

## Your call on this turn: 1 it stands, -1 it falls, 0 none yet.
var my_call := 0
## Your calls this session: points (+1 a right "stands", +3 a right "falls"),
## right and made.
var call_points := 0
var calls_right := 0
var calls_made := 0
const CALL_STANDS := 1
const CALL_FALLS := 3

## A person watching someone else's turn can call it until the block is out.
func can_call() -> bool:
	return phase == PullServer.Phase.TURN and not is_my_turn() and not hotseat() and not autopilot \
		and is_human_here(Net.local_id) and my_call == 0 and view_stage() < PullTurn.Stage.CARRY \
		and roster.has(current) and current != Net.local_id

func _make_call(c: int) -> void:
	my_call = c
	calls_made += 1
	Audio.flat("ui_click", -8.0)
	hud.feed("You called it: %s" % ("IT STANDS" if c > 0 else "IT FALLS"), UiTheme.ACCENT_2)

## The turn called on is over: `fell`, or null for a pass (no score).
func _settle_call(fell: Variant) -> void:
	if my_call == 0:
		return
	if fell != null:
		var right := (my_call < 0) == bool(fell)
		if right:
			var pts := CALL_FALLS if my_call < 0 else CALL_STANDS
			calls_right += 1
			call_points += pts
			hud.big("CALLED IT!", Color("#8fd16a"), 1.2, "+%d  ·  %d call point%s" % [pts, call_points, "" if call_points == 1 else "s"])
		else:
			hud.feed("Wrong call", UiTheme.MUTED)
	my_call = 0

## A quick match against bots ended: tell the SkillLadder how the local
## player did (once a match; never in custom, LAN-with-people or party games).
var _ladder_match := -1

func _report_ladder() -> void:
	var m := int(setup.get("match", 1))
	if not PullConfig.quick or not Net.is_host() or not Net.members.is_empty() or Party.active() or hotseat() or _ladder_match == m:
		return
	_ladder_match = m
	var won := false
	for row: Array in results:
		if int(row[0]) == Net.local_id:
			won = int(row[7]) == 1
	var level := SkillLadder.report("pull", won)
	print("[pull] quick match %s: the ladder is at %d" % ["won" if won else "lost", level])

func _quit_summary() -> void:
	Settings.quit_after = 0.0
	print("[pull-summary] id %d phase %d turns_seen %d my_turns %d snaps %d falls_seen %d rounds_seen %d roster %d dropped %d fps %d" % [
		Net.local_id, phase, _turns_seen, _my_turns, _snaps_seen, _falls_seen, _rounds_seen, roster.size(),
		Net.dropped_messages, Engine.get_frames_per_second()])
	if server != null:
		print("[pull-host-summary] " + server.summary())
	_stop_loops()
	Audio.quit_game()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_stop_loops()
	if what == NOTIFICATION_WM_CLOSE_REQUEST and server != null:
		print("[pull-host] ", server.summary())
