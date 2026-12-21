extends Node3D
## The Tiltline scene (scenes/tilt.tscn), the same on every peer: a dim
## arcade with one machine per player standing in a row. Your own machine
## (and on the host its bots') is simulated here by TiltSim and reported 30
## times a second; the host's TiltServer receives every report through the
## Net loopback and keeps the score. Everyone else's machine is drawn from
## the host's snapshots.

const MENU := "res://scenes/tilt_menu.tscn"
const STATE_INTERVAL := 1.0 / 30.0
## Machines stand this far apart: the neighbours sit just outside your own
## view (they were half cut off under the HUD), and the arcade view shows the row.
const SPACING := 1.5
## The standing view's field of view: the playfield fills the screen's height.
const PLAYER_FOV := 37.0
const MUSIC := "tilt_loop"

enum Cam { PLAYER, CLOSE, ARCADE }
const CAM_NAMES := ["Standing view", "Close view", "Arcade view"]

var server: TiltServer
var hud: TiltHud
var camera: Camera3D
var cabinets := {}       # id -> TiltCabinet
var machines := {}       # id -> TiltSim (owned: this peer's own, the host's bots)
var bots := {}           # id -> TiltBot
## --tilt-no-jolts: rivals' stars don't bump your machine (measuring);
## --tilt-jolt=0.06: the kick's speed in m/s (TiltSim.jolt_speed).
## --tilt-no-frenzy: no double points in a round's last 30 s.
## --tilt-human=keys|pad: a model of a person plays this peer's machine
## through real key presses or stick motion (TiltHuman), for playtests.
var human: TiltHuman
var _human_kind := ""
var roster := {}         # id -> {name, color, bot, in_round, score, code, balls}
var setup := {}
var phase := TiltServer.Phase.WARMUP
var phase_left := 0.0
var round_left := 0.0
var seed := 1
## The board generator of this round (setup "gen": TiltBoard.GEN fresh, 1 classic).
var gen := TiltBoard.GEN
var paused := false
var cam_mode := Cam.PLAYER
var watch_id := 0
var practice_seed := 0

var _state_in := 0.0
var _seq := 0
var _elapsed := 0.0
var _snaps := 0
var _cam_pos := Vector3.ZERO
var _cam_look := Vector3.ZERO
var _cam_ready := false
var _motor: AudioStreamPlayer
var _roll: AudioStreamPlayer
var _last_beep := -1
var _inputs := {}        # id -> Vector2 (last stick inputs, for drawing)
var _sunk := 0
var _missed := 0

var _ready_t := 0.0
## Camera shake left from a jolt on the watched machine (0..1).
var _shake := 0.0
## Who last jolted each machine and when (msec): a ball lost inside
## KO_WINDOW of it was knocked out by that jolt.
var _jolted_by := {}
const KO_WINDOW := 3.0
## This round: your jolts that landed, and those that cost a ball.
var _my_jolts := 0
var _my_kos := 0
var _frenzy := false
## Near misses on your own machine: the rim it dipped into, and when the
## last "CLOSE ONE" was shown.
var _near_hole := -1
var _near_depth := 0.0
var _near_at := -9.0

func _ready() -> void:
	_ready_t = Time.get_ticks_msec() / 1000.0
	Settings.last_game = "tilt"
	if not Net.active():
		Net.host_lan(Settings.port)
	cam_mode = clampi(Settings.tilt_camera, 0, 2) as Cam
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--tilt-human="):
			_human_kind = a.get_slice("=", 1)
		if a == "--tilt-no-jolts":
			TiltServer.jolts = false
		if a.begins_with("--tilt-jolt="):
			TiltSim.jolt_speed = a.get_slice("=", 1).to_float()
		if a == "--tilt-no-frenzy":
			TiltServer.frenzy = false
	var welcome: Dictionary = Net.welcome_state if Net.is_client() else {}
	if Net.is_host():
		server = TiltServer.new(self)
		setup = server.setup
		if Settings.automated():
			server.left = 8.0
		Lan.tilt_round = 1
	else:
		setup = welcome.get("setup", {})
	_take_setup()
	_build_room()
	camera = Camera3D.new()
	camera.fov = 50.0
	camera.near = 0.02
	camera.far = 60.0
	add_child(camera)
	camera.make_current()
	hud = TiltHud.new()
	hud.scene = self
	add_child(hud)
	_motor = _loop_player("tilt_motor_loop")
	_roll = _loop_player("tilt_roll_loop")
	Audio.play_music(MUSIC)
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if Pad.using_pad else Input.MOUSE_MODE_VISIBLE
	Net.message.connect(_on_message)
	Net.session_ended.connect(_on_session_ended)
	Net.peer_gone.connect(_on_peer_gone)
	watch_id = Net.local_id
	if server != null:
		server.add_local(Net.local_id, Settings.player_name)
	Net.set_dispatch(true)
	print("[tilt] %s, seed %d" % ["hosting" if Net.is_host() else "joined", seed])

func _exit_tree() -> void:
	TiltServer.quick = false
	_stop_loops()
	Lan.tilt_round = 0
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Net.set_dispatch(false)
	Settings.save()

## The motor and roll loops are this scene's own players: stop them before
## Audio.quit_game's wait, or the quit frame leaks their playbacks (round 5:
## a windowed --verbose run leaked both loops' streams at exit).
func _stop_loops() -> void:
	for p: AudioStreamPlayer in [_motor, _roll]:
		if p != null:
			p.stop()
			p.stream = null

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_stop_loops()

func _loop_player(sound: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.bus = "SFX"
	var s: AudioStream = Audio.streams.get(sound)
	if s is AudioStreamWAV:
		var w := (s as AudioStreamWAV).duplicate() as AudioStreamWAV
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = int(w.get_length() * w.mix_rate)
		s = w
	p.stream = s
	p.volume_db = -60.0
	add_child(p)
	# Like Skidline's engine: the headless dummy driver never frees a
	# looping playback, so automated runs stay silent.
	if s != null and DisplayServer.get_name() != "headless":
		p.play()
	return p

# --- The room ---------------------------------------------------------------------------

func _build_room() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.012, 0.012, 0.02)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.32, 0.3, 0.45)
	env.ambient_light_energy = 0.35
	# Reflections (the chrome ball, the rod, the glass) see a soft room, not black.
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.22, 0.2, 0.3)
	sm.sky_horizon_color = Color(0.55, 0.45, 0.6)
	sm.ground_horizon_color = Color(0.3, 0.22, 0.3)
	sm.ground_bottom_color = Color(0.05, 0.04, 0.07)
	sm.sun_angle_max = 1.0
	sm.energy_multiplier = 3.0
	sky.sky_material = sm
	env.sky = sky
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.05
	env.glow_enabled = true
	env.glow_intensity = 0.55
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.3
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.ssao_enabled = true
	env.ssao_radius = 0.25
	env.ssao_intensity = 1.6
	env.fog_enabled = true
	env.fog_light_color = Color(0.06, 0.05, 0.1)
	env.fog_density = 0.04
	# The fog is for the room; the sky is only there to be mirrored.
	env.fog_sky_affect = 0.0
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.08
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	# Carpet, walls, ceiling.
	var floor_mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(24, 12)
	floor_mi.mesh = pm
	floor_mi.material_override = TiltCabinet.mat("carpet")
	floor_mi.position = Vector3(0, 0, 2.0)
	add_child(floor_mi)
	var wall := StandardMaterial3D.new()
	wall.albedo_color = Color(0.05, 0.045, 0.065)
	wall.roughness = 0.85
	_room_box(Vector3(24, 3.4, 0.2), Vector3(0, 1.7, -1.0), wall)
	_room_box(Vector3(24, 3.4, 0.2), Vector3(0, 1.7, 6.0), wall)
	_room_box(Vector3(24, 0.1, 12), Vector3(0, 3.4, 2.0), wall)
	# Neon strips on the back wall above the row, and a sign behind you.
	var cols := [Color(0.2, 0.9, 1.0), Color(1.0, 0.25, 0.7), Color(1.0, 0.75, 0.2)]
	for i in range(3):
		_room_box(Vector3(22, 0.025, 0.025), Vector3(0, 2.55 + i * 0.12, -0.88), TiltCabinet.emissive(cols[i], 3.5))
	var sign := Label3D.new()
	sign.text = "STARLIGHT ARCADE"
	sign.font = UiTheme.display_font()
	sign.font_size = 180
	sign.pixel_size = 0.004
	sign.modulate = Color(2.2, 0.6, 1.6)
	sign.shaded = false
	sign.position = Vector3(0, 2.5, 5.88)
	sign.rotation.y = PI
	add_child(sign)
	# Dim downlights along the row (no shadows: the machines' own lamps do that).
	for i in range(-4, 5):
		var l := OmniLight3D.new()
		l.position = Vector3(i * 1.6, 3.0, 0.9)
		l.light_color = Color(0.9, 0.7, 1.0)
		l.light_energy = 0.45
		l.omni_range = 3.2
		# Their mirror image on the glossy playfields was a glare blob over the holes.
		l.light_specular = 0.0
		add_child(l)
	var sign_light := OmniLight3D.new()
	sign_light.position = Vector3(0, 2.4, 5.2)
	sign_light.light_color = Color(1.0, 0.35, 0.8)
	sign_light.light_energy = 1.2
	sign_light.omni_range = 4.0
	add_child(sign_light)

func _room_box(size: Vector3, pos: Vector3, m: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = m
	mi.position = pos
	add_child(mi)

# --- Machines ---------------------------------------------------------------------------

func is_owned(id: int) -> bool:
	return machines.has(id)

func _add_player(id: int, info: Dictionary) -> void:
	roster[id] = info
	if cabinets.has(id):
		(cabinets[id] as TiltCabinet).set_player(str(info.name), _color(id))
		return
	var cab := TiltCabinet.new(id == Net.local_id, _color(id), str(info.name))
	add_child(cab)
	cabinets[id] = cab
	if _frenzy:
		cab.frenzy(true)
	var owned := id == Net.local_id or (Net.is_host() and Net.is_bot(id))
	if owned:
		var sim := TiltSim.new(seed, gen)
		var in_round := bool(info.get("in_round", false)) and phase != TiltServer.Phase.WARMUP
		sim.reset(seed if in_round else practice_seed, not in_round, gen)
		machines[id] = sim
		if id == Net.local_id:
			_name_board(0.8)
		if id == Net.local_id and _human_kind != "":
			human = TiltHuman.new(sim, TiltHuman.Kind.PAD if _human_kind == "pad" else TiltHuman.Kind.KEYS, id + seed)
		elif id != Net.local_id or Settings.bot:
			bots[id] = TiltBot.new(sim, TiltServer.bot_skill() if id != Net.local_id else 2, id * 31 + seed)
		cab.set_board(sim.board)
	else:
		var code := int(info.get("code", 17))
		cab.set_board(TiltBoard.make(_seed_for(id), maxi(1, code / 16), gen))
		cab.set_target(code % 16)
	_layout()

func _remove_player(id: int) -> void:
	roster.erase(id)
	machines.erase(id)
	bots.erase(id)
	if cabinets.has(id):
		(cabinets[id] as Node).queue_free()
		cabinets.erase(id)
	if watch_id == id:
		watch_id = Net.local_id
	_jolted_by.erase(id)
	_layout()
	hud.rebuild()

func _color(id: int) -> Color:
	var info: Dictionary = roster.get(id, {})
	return Player.COLORS[clampi(int(info.get("color", 0)), 0, 7)]

## Your machine in the middle, everyone else to either side in join order.
func _layout() -> void:
	var others: Array = []
	for id: int in cabinets:
		if id != Net.local_id:
			others.append(id)
	others.sort()
	var slots := {Net.local_id: 0}
	for i in range(others.size()):
		var n := i / 2 + 1
		slots[others[i]] = n if i % 2 == 0 else -n
	for id: int in cabinets:
		var cab: TiltCabinet = cabinets[id]
		var x := float(slots.get(id, 0)) * SPACING
		if cab.position == Vector3.ZERO and id != Net.local_id:
			cab.position = Vector3(x, 0, 0)
		else:
			var tw := create_tween()
			tw.tween_property(cab, "position", Vector3(x, 0, 0), 0.6).set_trans(Tween.TRANS_CUBIC)

## Every machine at this peer starts the round on the round's board.
func _reset_owned(practice: bool) -> void:
	for id: int in machines:
		var sim: TiltSim = machines[id]
		sim.reset(practice_seed if practice else seed, practice, gen)
		(cabinets[id] as TiltCabinet).set_board(sim.board)
		var b: TiltBot = bots.get(id)
		if b != null:
			b.path = PackedVector2Array()

# --- Tick -------------------------------------------------------------------------------

func playing_now() -> bool:
	return phase == TiltServer.Phase.PLAYING or phase == TiltServer.Phase.WARMUP

func _physics_process(delta: float) -> void:
	_elapsed += delta
	if Settings.quit_after > 0.0 and _elapsed >= Settings.quit_after:
		_quit_summary()
		return
	var run := playing_now()
	if human != null and run and not paused:
		if human.sim != machines.get(Net.local_id):
			human = TiltHuman.new(machines[Net.local_id], human.kind, Net.local_id + seed)
		human.emit(delta)
	for id: int in machines:
		var sim: TiltSim = machines[id]
		var inp := Vector2.ZERO
		if run:
			inp = _input_for(id, delta)
			sim.step(delta, inp.x, inp.y)
		_inputs[id] = inp
		_handle_events(id, sim)
	_state_in -= delta
	if _state_in <= 0.0:
		_state_in += STATE_INTERVAL
		_seq += 1
		for id: int in machines:
			var sim: TiltSim = machines[id]
			_send_for(id, [Proto.T_STATE, _seq, Vector2(sim.left, sim.right), sim.ball_pos(), sim.ball, sim.code(), sim.vs], false)
	if server != null:
		server.tick(delta)

## The first 30 seconds (ROUND3): seconds since launch to the first lift of
## the ball (5 cm up the board) and the first star sunk, printed once.
var _fun_t: Array[float] = []

func _time_to_fun(sim: TiltSim) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if _fun_t.is_empty() and sim.ball == TiltSim.Ball.ON_BAR and sim.ball_pos().y > 0.1:
		_fun_t.append(now)
		print("[tilt-time] scene ready %.1f s, first lift %.1f s after launch" % [_ready_t, now])
	for e: Array in sim.events:
		if str(e[0]) == "target" and _fun_t.size() == 1:
			_fun_t.append(now)
			print("[tilt-time] first star %.1f s after launch" % now)

## The ball dipped deep into a wrong hole's rim and rolled out again:
## "CLOSE ONE!" (at most every 4 s).
func _near_miss(sim: TiltSim) -> void:
	if sim.ball != TiltSim.Ball.ON_BAR:
		_near_hole = -1
		return
	var h := sim.rim_hole
	if h >= 0 and sim.board.kinds[h] != sim.target:
		if h != _near_hole:
			_near_hole = h
			_near_depth = 0.0
		_near_depth = maxf(_near_depth, sim.rim_depth)
	elif _near_hole >= 0:
		var now := _elapsed
		if _near_depth > 0.45 and now - _near_at > 4.0 and phase == TiltServer.Phase.PLAYING:
			_near_at = now
			hud.toast("CLOSE ONE!")
			print("[tilt] close one at %.1f s after launch" % (Time.get_ticks_msec() / 1000.0))
			Audio.flat("tilt_clack", -10.0, 0.0, 0.7)
		_near_hole = -1

## Keyboard: how long each side's key has been held, and last frame's keys.
var _key_held := Vector2.ZERO
var _key_was := Vector2.ZERO

func _input_for(id: int, dt: float) -> Vector2:
	var b: TiltBot = bots.get(id)
	if b != null:
		return b.update(dt)
	if id != Net.local_id or paused or hud.blocks_input():
		return Vector2.ZERO
	var l := Input.get_action_strength("tilt_left_up") - Input.get_action_strength("tilt_left_down")
	var r := Input.get_action_strength("tilt_right_up") - Input.get_action_strength("tilt_right_down")
	if Pad.using_pad:
		return Vector2(l, r)
	var keys := Vector2(signf(l), signf(r))
	_key_held.x = _key_held.x + dt if keys.x != 0.0 and keys.x == _key_was.x else 0.0
	_key_held.y = _key_held.y + dt if keys.y != 0.0 and keys.y == _key_was.y else 0.0
	_key_was = keys
	var sim: TiltSim = machines.get(id)
	if sim == null:
		return TiltSim.keys_drive(keys, _key_held)
	return TiltSim.keys_drive(keys, _key_held, sim.left - sim.right, sim.vs if sim.ball == TiltSim.Ball.ON_BAR else 0.0)

func _send_for(id: int, msg: Array, reliable := true) -> void:
	if id == Net.local_id:
		Net.send_to_host(msg, reliable)
	else:
		Net.send_from(id, msg, reliable)

func _handle_events(id: int, sim: TiltSim) -> void:
	if id == Net.local_id and _fun_t.size() < 2:
		_time_to_fun(sim)
	if id == Net.local_id:
		_near_miss(sim)
	if sim.events.is_empty():
		return
	var mine := id == Net.local_id
	var heard := id == watch_id
	for e: Array in sim.events:
		match str(e[0]):
			"drop":
				_near_hole = -1
				if heard:
					Audio.flat("tilt_drop", -3.0, 0.04)
			"wall":
				if heard:
					Audio.flat("tilt_clack", linear_to_db(clampf(float(e[1]) * 4.0, 0.15, 1.0)) - 4.0, 0.06)
			"target":
				_sunk += 1
				if not sim.practice and phase == TiltServer.Phase.PLAYING:
					_send_for(id, [Proto.T_EVENT, 0, int(e[4]), int(e[2]), e[5]])
				if heard:
					Audio.flat("tilt_star", -2.0, 0.0, pow(2.0, (int(e[1]) - 1) / 12.0))
				if mine:
					hud.callout("STAR %d" % int(e[1]), ("+%s" % TiltHud.thousands(int(e[3])) + ("  ·  ×2 FRENZY" if sim.mult > 1 else "")) if not sim.practice else "practice", TiltHud.GOLD)
			"miss":
				_missed += 1
				if not sim.practice and phase == TiltServer.Phase.PLAYING:
					_send_for(id, [Proto.T_EVENT, 1, int(e[3]), 0, e[4]])
				if heard:
					Audio.flat("tilt_miss", -3.0)
				if mine:
					if sim.practice:
						hud.callout("MISSED", "practice: the ball comes back", UiTheme.ACCENT)
					elif int(e[2]) > 0:
						hud.callout("BALL LOST", "%d left" % int(e[2]), UiTheme.ACCENT)
			"clear":
				if heard:
					Audio.flat("tilt_clear", -1.0)
				if mine:
					var nb := "next: board %d, %s" % [int(e[1]), sim.board.board_name()]
					hud.callout("BOARD CLEAR!", "+%s  ·  extra ball  ·  %s" % [TiltHud.thousands(TiltSim.CLEAR_BONUS), nb] if not sim.practice else nb, TiltHud.GOLD, 3.0)
				(cabinets[id] as TiltCabinet).set_board(sim.board)
			"over":
				if heard:
					Audio.flat("tilt_over", -2.0)
				if mine:
					hud.callout("GAME OVER", TiltHud.thousands(sim.score) + " points", UiTheme.ACCENT, 3.0)
			"fed":
				if heard:
					Audio.flat("tilt_feed", -6.0, 0.05)
	sim.events.clear()

func _process(delta: float) -> void:
	phase_left = maxf(0.0, phase_left - delta)
	if phase == TiltServer.Phase.PLAYING:
		round_left = maxf(0.0, round_left - delta)
	_update_frenzy()
	# Draw owned machines exactly as simulated.
	for id: int in machines:
		var inp: Vector2 = _inputs.get(id, Vector2.ZERO)
		(cabinets[id] as TiltCabinet).show_sim(machines[id], inp.x, inp.y)
	_update_watch()
	_update_camera(delta)
	_update_loops(delta)
	if phase == TiltServer.Phase.COUNTDOWN:
		var n := int(ceil(phase_left))
		if n >= 1 and n <= 3 and n != _last_beep:
			_last_beep = n
			Audio.flat("race_beep_low", -4.0)
		if n > 3:
			_last_beep = -1

## While your own game runs, the camera stays at your machine.
func _update_watch() -> void:
	if not cabinets.has(watch_id):
		watch_id = Net.local_id
	if can_watch_others():
		return
	watch_id = Net.local_id

func can_watch_others() -> bool:
	var sim: TiltSim = machines.get(Net.local_id)
	if sim == null:
		return true
	if phase == TiltServer.Phase.PLAYING:
		return sim.ball == TiltSim.Ball.OVER or sim.practice
	return phase == TiltServer.Phase.RESULTS or phase == TiltServer.Phase.WARMUP

func cycle_watch(dir: int) -> void:
	if not can_watch_others():
		return
	var ids: Array = cabinets.keys()
	ids.sort_custom(func(a: int, b: int) -> bool:
		return (cabinets[a] as TiltCabinet).position.x < (cabinets[b] as TiltCabinet).position.x)
	var i := ids.find(watch_id)
	watch_id = ids[posmod(i + dir, ids.size())]
	Audio.flat("ui_click", -10.0)

func _update_camera(delta: float) -> void:
	var cab: TiltCabinet = cabinets.get(watch_id)
	if cab == null or cab.field == null:
		return
	var by := TiltSim.H * 0.45
	var sim: TiltSim = machines.get(watch_id)
	if sim != null:
		by = sim.ball_pos().y
	elif cab._goal_ball != Vector2.ZERO:
		by = cab._goal_ball.y
	var origin := cab.global_position
	var pos: Vector3
	var look: Vector3
	var fov := 50.0
	var breathe := Vector3(sin(_elapsed * 0.53) * 0.004, sin(_elapsed * 0.81) * 0.003, 0.0)
	_shake = maxf(0.0, _shake - delta * 2.5)
	if _shake > 0.0:
		var s := _shake * _shake * 0.012
		breathe += Vector3(sin(_elapsed * 71.0) * s, sin(_elapsed * 53.0) * s * 0.7, 0.0)
	match cam_mode:
		Cam.PLAYER:
			# The whole playfield fills the screen's height (audit 3: it was a
			# narrow column on black); it barely follows the ball, so the board
			# stays put under the HUD. The live rival boards use the sides.
			var fy := lerpf(TiltSim.H * 0.47, clampf(by, 0.0, TiltSim.H), 0.06)
			look = cab.world_point(Vector2(TiltSim.W * 0.5, fy))
			pos = origin + Vector3(0.0, 1.62, 1.32) + breathe
			fov = PLAYER_FOV
		Cam.CLOSE:
			var bx := sim.ball_pos().x if sim != null else (cab._goal_ball.x if cab._goal_ball != Vector2.ZERO else TiltSim.W * 0.5)
			# Lean toward the lit star, so you see where the ball is going
			# (the view is about half the board tall: the ball stays in it).
			var tp := cab.board.target_pos(cab.target) if cab.board != null else Vector2(bx, by)
			var fx := lerpf(TiltSim.W * 0.5, lerpf(bx, tp.x, 0.35), 0.5)
			var fy := by + clampf((tp.y - by) * 0.5, -0.1, 0.16)
			var f := cab.world_point(Vector2(fx, clampf(fy, 0.2, TiltSim.H - 0.2)))
			var n := cab.field.global_transform.basis.z.normalized()
			look = f
			pos = f + n * 0.62 + Vector3(0, 0.06, 0) + breathe
			fov = 46.0
		Cam.ARCADE:
			# Back from the row and a little to the side: your machine in the
			# middle, the neighbours (SPACING apart) whole on either side.
			look = origin + Vector3(0.0, 1.3, -0.1)
			pos = origin + Vector3(-0.45, 1.9, 3.4) + breathe
			fov = 50.0
	if not _cam_ready:
		_cam_pos = pos
		_cam_look = look
		_cam_ready = true
	var k := 1.0 - exp(-delta * 4.0)
	_cam_pos = _cam_pos.lerp(pos, k)
	_cam_look = _cam_look.lerp(look, 1.0 - exp(-delta * 5.0))
	camera.fov = lerpf(camera.fov, fov, k)
	camera.look_at_from_position(_cam_pos, _cam_look, Vector3.UP)

func set_cam_mode(m: int) -> void:
	cam_mode = posmod(m, 3) as Cam
	Settings.tilt_camera = cam_mode
	hud.toast(CAM_NAMES[cam_mode])

## The motors hum and the ball rumbles on the rod (the watched machine).
func _update_loops(_delta: float) -> void:
	var sim: TiltSim = machines.get(watch_id)
	var cab: TiltCabinet = cabinets.get(watch_id)
	var motor := 0.0
	var roll := 0.0
	if sim != null:
		motor = (absf(sim.v_left) + absf(sim.v_right)) / (2.0 * TiltSim.MOTOR_SPEED)
		roll = absf(sim.vs) if sim.ball == TiltSim.Ball.ON_BAR else 0.0
	elif cab != null:
		roll = absf(cab._speed)
		motor = 0.5 * (absf(cab._in_l) + absf(cab._in_r))
	_motor.volume_db = linear_to_db(clampf(motor, 0.0, 1.0) * 0.6 + 0.0001) - 6.0
	_motor.pitch_scale = 0.85 + motor * 0.3
	_roll.volume_db = linear_to_db(clampf(roll * 6.0, 0.0, 1.0) + 0.0001) - 6.0
	_roll.pitch_scale = 0.7 + clampf(roll * 3.0, 0.0, 0.9)

# --- Input ------------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause") or event.is_action_pressed("ui_cancel") and not paused:
		hud.toggle_pause()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_released("scoreboard"):
		hud.show_board(false)
	if paused:
		return
	if event.is_action_pressed("tilt_camera"):
		set_cam_mode(cam_mode + 1)
	elif event.is_action_pressed("tilt_start") and server != null:
		server.skip_wait()
	elif event.is_action_pressed("tilt_watch_next"):
		cycle_watch(1)
	elif event.is_action_pressed("tilt_watch_prev"):
		cycle_watch(-1)
	elif event.is_action_pressed("scoreboard"):
		hud.show_board(true)

# --- Messages ---------------------------------------------------------------------------

func _on_message(from: int, msg: Array) -> void:
	var kind: int = msg[0]
	if server != null and kind in Proto.FROM_CLIENT:
		server.handle(from, msg)
		return
	match kind:
		Proto.WELCOME: _on_welcome(msg[3])
		Proto.JOINED:
			var id := int(msg[1])
			_add_player(id, {"name": str(msg[2]), "color": int(msg[3]), "bot": bool(msg[4]), "in_round": phase == TiltServer.Phase.COUNTDOWN, "score": 0, "code": 17, "balls": TiltSim.BALLS})
			if not bool(msg[4]):
				hud.feed("%s walked up to a machine" % str(msg[2]), _color(id))
			# Audit 4: the bots showed in the rival boards but not the standings.
			hud.rebuild()
		Proto.LEFT:
			var id := int(msg[1])
			if roster.has(id) and not bool(roster[id].bot):
				hud.feed("%s left" % str(roster[id].name), UiTheme.MUTED)
			_remove_player(id)
		Proto.T_SNAP: _on_snap(msg)
		Proto.T_FLOW: _on_flow(int(msg[1]), float(msg[2]))
		Proto.T_SETUP: _on_setup(msg[1])
		Proto.T_SCORE: _on_score(msg)
		Proto.T_RESULTS:
			hud.show_results(msg[1])
			_ladder(msg[1])

func _on_welcome(state: Dictionary) -> void:
	setup = state.get("setup", setup)
	_take_setup()
	phase = int(state.get("phase", 0)) as TiltServer.Phase
	phase_left = float(state.get("left", 0.0))
	for row: Array in state.get("roster", []):
		var id := int(row[0])
		_add_player(id, {"name": str(row[1]), "color": int(row[2]), "bot": bool(row[3]), "in_round": bool(row[4]),
			"score": int(row[5]), "code": int(row[6]), "balls": int(row[7])})
	if phase == TiltServer.Phase.PLAYING:
		hud.banner("A round is on: practise until the next one starts", UiTheme.ACCENT_2)
	hud.rebuild()

func _on_snap(msg: Array) -> void:
	_snaps += 1
	if phase == TiltServer.Phase.PLAYING:
		round_left = float(msg[4])
	for row: Array in msg[3]:
		var id := int(row[0])
		if not roster.has(id):
			continue
		var info: Dictionary = roster[id]
		info.score = int(row[6])
		info.balls = int(row[5])
		var code := int(row[4])
		var cab: TiltCabinet = cabinets.get(id)
		if cab == null or machines.has(id):
			info.code = code
			continue
		if code != int(info.get("code", 17)) or cab.board == null or cab.board.number != code / 16 or cab.board.seed != _seed_for(id):
			if cab.board == null or cab.board.number != code / 16 or cab.board.seed != _seed_for(id):
				cab.set_board(TiltBoard.make(_seed_for(id), maxi(1, code / 16), gen))
			cab.set_target(code % 16)
		info.code = code
		cab.show_row(row[1], row[2], int(row[3]), float(row[7]))
		cab.set_display(int(row[6]), cab.estimated_bonus(), code % 16, int(row[5]))

## Players in the round play the round's seed; the rest practise.
func _seed_for(id: int) -> int:
	var info: Dictionary = roster.get(id, {})
	var in_round := bool(info.get("in_round", false)) and phase != TiltServer.Phase.WARMUP
	return seed if in_round else practice_seed

func _on_flow(p: int, left: float) -> void:
	var old := phase
	phase = p as TiltServer.Phase
	phase_left = left
	if phase == old:
		return
	match phase:
		TiltServer.Phase.COUNTDOWN:
			hud.hide_results()
			_my_jolts = 0
			_my_kos = 0
			_jolted_by.clear()
		TiltServer.Phase.PLAYING:
			round_left = left
			Audio.flat("race_beep_go", -2.0)
			hud.big("GO!", TiltHud.GOLD)
		TiltServer.Phase.RESULTS:
			Audio.flat("tilt_clear", -4.0)
	hud.rebuild()

## Seed and generator from the host's setup. A host on a newer build may
## send a generator this one does not have: say so (the boards would differ).
func _take_setup() -> void:
	seed = int(setup.get("seed", seed))
	gen = int(setup.get("gen", 1))
	if gen > TiltBoard.GEN:
		push_warning("Tiltline: host boards are generator %d, this build has %d" % [gen, TiltBoard.GEN])
		gen = TiltBoard.GEN
	practice_seed = seed + 7777
	TiltBoard.prefetch(seed, 1, gen)
	TiltBoard.prefetch(practice_seed, 1, gen)

func _on_setup(s: Dictionary) -> void:
	setup = s
	_take_setup()
	for id: int in roster:
		var info: Dictionary = roster[id]
		info.in_round = true
		info.score = 0
		info.code = 17
		info.balls = TiltSim.BALLS
	phase = TiltServer.Phase.COUNTDOWN
	_reset_owned(false)
	for id: int in cabinets:
		if not machines.has(id):
			var cab: TiltCabinet = cabinets[id]
			cab.set_board(TiltBoard.make(seed, 1, gen))
			cab.set_target(1)
	Audio.flat("tilt_coin", -3.0)
	hud.big("ROUND %d" % int(s.get("round", 1)), TiltHud.GOLD)
	hud.rebuild()
	_name_board(1.3)

## The board's name in the middle of the screen, after `delay` seconds.
func _name_board(delay := 0.0) -> void:
	var sim := local_sim()
	if sim == null:
		return
	var b := sim.board
	var sub := "board %d  ·  %s stars%s" % [b.number, TiltBoard.PATTERNS[b.pattern].to_lower() if b.gen >= 2 else "classic", "  ·  practice" if sim.practice else ""]
	if delay <= 0.0:
		hud.callout(b.board_name(), sub, TiltHud.GOLD, 2.6)
		return
	get_tree().create_timer(delay).timeout.connect(func() -> void:
		if is_inside_tree() and local_sim() == sim:
			hud.callout(b.board_name(), sub, TiltHud.GOLD, 2.6))

func _on_score(msg: Array) -> void:
	var id := int(msg[1])
	var score := int(msg[2])
	var code := int(msg[3])
	var balls := int(msg[4])
	var ev := int(msg[5])
	if ev == TiltServer.EV_JOLT or ev == TiltServer.EV_HEAVY_JOLT:
		_on_jolt(id, int(msg[6]), ev == TiltServer.EV_HEAVY_JOLT)
		return
	var before_rank := _rank_of(Net.local_id)
	var info: Dictionary = roster.get(id, {})
	if not info.is_empty():
		info.score = score
		info.code = code
		info.balls = balls
	var sim: TiltSim = machines.get(id)
	if sim != null:
		var before := sim.board
		sim.apply_authority(score, code, balls)
		if sim.board != before:
			(cabinets[id] as TiltCabinet).set_board(sim.board)
	if ev == TiltServer.EV_MISS or ev == TiltServer.EV_OVER:
		_knockout(id, balls)
	if id != Net.local_id and not info.is_empty():
		var who := str(info.get("name", "?"))
		match ev:
			TiltServer.EV_CLEAR:
				hud.feed("%s cleared a board!" % who, TiltHud.GOLD)
			TiltServer.EV_OVER:
				hud.feed("%s is out of balls (%s)" % [who, TiltHud.thousands(score)], UiTheme.MUTED)
	if phase == TiltServer.Phase.PLAYING and (ev == TiltServer.EV_TARGET or ev == TiltServer.EV_CLEAR) and roster.size() > 1:
		_overtakes(id, before_rank)
	hud.rebuild()

## "Name", or "YOU" for the player at this screen.
func name_of(id: int) -> String:
	if id == Net.local_id:
		return "YOU"
	return str((roster.get(id, {}) as Dictionary).get("name", "?"))

## Place in the standings (1 = first), 0 if not there.
func _rank_of(id: int) -> int:
	var i := 1
	for r: Dictionary in standings():
		if int(r.id) == id:
			return i
		i += 1
	return 0

## Someone's star changed the order: tell the player at this screen when
## they passed someone, or were passed.
func _overtakes(id: int, before: int) -> void:
	var now := _rank_of(Net.local_id)
	if before == 0 or now == before:
		return
	var rows := standings()
	if id == Net.local_id and now < before:
		var passed := name_of(int(rows[now].id)) if now < rows.size() else "?"
		if now == 1:
			hud.banner("YOU TAKE THE LEAD! (past %s)" % passed, TiltHud.GOLD)
		else:
			hud.banner("YOU PASSED %s: now %s" % [passed.to_upper(), TiltHud.ordinal(now)], TiltHud.GOLD)
	elif id != Net.local_id and now > before:
		var by := name_of(id)
		hud.banner("%s PASSED YOU: now %s" % [by.to_upper(), TiltHud.ordinal(now)], UiTheme.ACCENT)

## A rival's star bumped cabinet `id` (TiltServer._jolt_from): every peer
## shakes it; the peer that owns it kicks the ball.
func _on_jolt(id: int, from_signed: int, heavy := false) -> void:
	var from := absi(from_signed)
	var dir := 1.0 if from_signed > 0 else -1.0
	var cab: TiltCabinet = cabinets.get(id)
	if cab != null:
		cab.jolt(dir)
	var sim: TiltSim = machines.get(id)
	if sim != null and phase == TiltServer.Phase.PLAYING:
		sim.jolt(dir, 1.6 if heavy else 1.0)
	if id == watch_id:
		_shake = 1.4 if heavy else 1.0
	if phase == TiltServer.Phase.PLAYING:
		_jolted_by[id] = [from, Time.get_ticks_msec()]
	if id == Net.local_id:
		Audio.flat("tilt_jolt", 1.5 if heavy else 0.0, 0.05)
		if heavy:
			hud.callout("STREAK JOLT!", "%s's 3-star streak rocked your machine" % name_of(from), UiTheme.ACCENT, 1.6)
		else:
			hud.callout("JOLTED!", "%s's star bumped your machine" % name_of(from), UiTheme.ACCENT, 1.4)
	elif from == Net.local_id:
		# Your moment: a gold spark flies from your board to theirs, it lands
		# with a slap, and their machine shakes (TiltRivals).
		_my_jolts += 1
		hud.toast(("STREAK JOLT -> %s!" if heavy else "YOU JOLTED %s!") % name_of(id).to_upper())
		get_tree().create_timer(TiltRivals.ZAP_TIME).timeout.connect(func() -> void:
			Audio.flat("tilt_hit", -1.0 if heavy else -2.0, 0.04))
	else:
		hud.feed("%s %s %s" % [name_of(from), "streak-jolted" if heavy else "jolted", name_of(id)], UiTheme.MUTED)
	hud.rivals_jolt(id, from, dir)

## A ball lost within KO_WINDOW of a jolt: the jolt gets the credit.
func _knockout(id: int, balls_left: int) -> void:
	var j: Array = _jolted_by.get(id, [])
	if j.is_empty() or phase != TiltServer.Phase.PLAYING:
		return
	_jolted_by.erase(id)
	if (Time.get_ticks_msec() - int(j[1])) / 1000.0 > KO_WINDOW:
		return
	var from := int(j[0])
	var nm := func(x: int) -> String: return str((roster.get(x, {}) as Dictionary).get("name", "?"))
	print("[tilt-ko] %s's jolt cost %s a ball" % [nm.call(from), nm.call(id)])
	if from == Net.local_id:
		_my_kos += 1
		Audio.flat("tilt_ko", -1.0)
		hud.callout("KNOCKOUT!", "your jolt cost %s a ball" % name_of(id), TiltHud.GOLD, 2.2)
		hud.rivals_knockout(id, TiltHud.GOLD)
	elif id == Net.local_id:
		if balls_left > 0:
			hud.callout("BALL LOST", "%d left  ·  %s's jolt did it" % [balls_left, name_of(from)], UiTheme.ACCENT)
	else:
		hud.feed("%s's jolt cost %s a ball" % [name_of(from), name_of(id)], UiTheme.MUTED)
		hud.rivals_knockout(id, UiTheme.ACCENT)

## Your jolts this round: landed, and how many cost a ball.
func my_jolts() -> Vector2i:
	return Vector2i(_my_jolts, _my_kos)

## FRENZY: the round's last TiltServer.FRENZY seconds, stars count double
## on every machine this peer runs; gold lights chase up every cabinet's rails.
func _update_frenzy() -> void:
	var on := TiltServer.frenzy and phase == TiltServer.Phase.PLAYING and round_left > 0.0 and round_left <= TiltServer.FRENZY
	for sim: TiltSim in machines.values():
		sim.mult = 2 if on and not sim.practice else 1
	if on == _frenzy:
		return
	_frenzy = on
	for cab: TiltCabinet in cabinets.values():
		cab.frenzy(on)
	if on:
		Audio.flat("tilt_frenzy", -1.0)
		hud.callout("FRENZY!", "last 30 s  ·  every star counts double", TiltHud.GOLD, 2.6)

func in_frenzy() -> bool:
	return _frenzy

func _on_peer_gone(id: int) -> void:
	if server != null:
		server.remove_player(id)

func _on_session_ended(reason: String) -> void:
	Settings.menu_notice = reason
	get_tree().change_scene_to_file.call_deferred(MENU)

func leave() -> void:
	if Party.leave_game():
		return
	Net.leave()
	Settings.menu_notice = ""
	get_tree().change_scene_to_file.call_deferred(MENU)

## QUICK PLAY alone against bots: the round's result moves SkillLadder, and
## the bots play the next round at the new level. Never with other people
## in the arcade or in a party.
func _ladder(rows: Array) -> void:
	if not TiltServer.quick or not Net.is_host() or Party.active() or rows.size() < 2:
		return
	for row: Array in rows:
		var id := int(row[0])
		if id != Net.local_id and not Net.is_bot(id):
			return
	var won := int(rows[0][0]) == Net.local_id
	var level := SkillLadder.report("tilt", won)
	for b: TiltBot in bots.values():
		if b != human_bot():
			b.skill = level
	print("[tilt] quick play %s: next round on %s" % ["won" if won else "lost", SkillLadder.label("tilt")])

## The bot that plays the local machine (--bot test runs), or null.
func human_bot() -> TiltBot:
	return bots.get(Net.local_id)

## Rows for the HUD: best score first.
func standings() -> Array:
	var rows: Array = []
	for id: int in roster:
		var info: Dictionary = roster[id]
		rows.append({"id": id, "name": str(info.name), "color": _color(id), "bot": bool(info.bot),
			"score": int(info.get("score", 0)), "code": int(info.get("code", 17)), "balls": int(info.get("balls", 0)),
			"in_round": bool(info.get("in_round", false))})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.score != b.score:
			return a.score > b.score
		return a.code > b.code)
	return rows

func local_sim() -> TiltSim:
	return machines.get(Net.local_id)

func _quit_summary() -> void:
	Settings.quit_after = 0.0
	var sim := local_sim()
	print("[tilt-summary] id %d phase %d snaps %d score %d code %d balls %d sunk %d missed %d dropped %d fps %d" % [
		Net.local_id, phase, _snaps, sim.score if sim else -1, sim.code() if sim else -1, sim.balls if sim else -1,
		_sunk, _missed, Net.dropped_messages, Engine.get_frames_per_second()])
	if server != null:
		print("[tilt-host-summary] " + server.summary())
	# Geometry proof: every peer prints the same hashes for the same seed.
	var geo := PackedStringArray()
	for n in range(1, 4):
		var b := TiltBoard.make(seed, n, gen)
		geo.append("b%d %s %s" % [n, b.style_name(), b.geo_hex()])
	if sim != null:
		geo.append("mine b%d %s" % [sim.board.number, sim.board.geo_hex()])
	print("[tilt-geo] seed %d gen %d %s" % [seed, gen, ", ".join(geo)])
	var line := PackedStringArray()
	for r: Dictionary in standings():
		line.append("%s%s=%d(b%d s%d)" % [r.name, "(bot)" if r.bot else "", r.score, r.code / 16, r.code % 16])
	print("[tilt-scores] " + ", ".join(line))
	_stop_loops()
	Audio.quit_game()
