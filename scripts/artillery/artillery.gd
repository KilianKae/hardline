extends Node2D
## The Arcline scene, the same on every peer (scenes/artillery.tscn). The host
## runs the turns (ArcServer + ArcSim); every peer, the host included, draws
## the battlefield from the messages: a round's landscape (A_ROUND), whose
## turn it is (A_TURN, which also resyncs the terrain), the active cannon's
## aim (A_AIMING) and each shot's record (A_SHOT), replayed on its own clock:
## the shell flies its segments, blasts cut the ground as they go off, the
## dirt settles, cannons fall and the camera follows the shell.
##
## On your turn: ←/→ (A/D, stick) swing the barrel, ↑/↓ (W/S) set the power,
## Shift for fine steps, Q/E (LB/RB, Tab, 1-4) pick the shell, Space / Enter /
## A fires. Pass-the-pad hot-seat: several players at this machine take turns
## on the same keys and pads.

const MENU := "res://scenes/artillery_menu.tscn"
const MUSIC := "arc_loop"
const AIM_SEND := 1.0 / 15.0
const FOLLOW_ZOOM := 1.45
const PASS_CARD := 2.2

## Tests: a virtual pad's left stick and left trigger ({"lx", "ly", "lt"},
## raw axis values, stick y down), read exactly like a connected pad's (a
## script can't connect a joypad; its button presses still arrive as real
## InputEventJoypadButton events).
static var test_pad := {}

var server: ArcServer
var view: ArcView
var sky: ArcSky
var hud: ArcHud
var cam: Camera2D
## id -> {name, color, bot, wins, seat, local}
var roster := {}
var seat_ids := PackedInt64Array()
var local_ids: Array[int] = []
var phase := ArcServer.Phase.WARMUP
var phase_left := 0.0
var round := 0
var need := 3
var match_no := 1
var last_winner := 0
var timer := 20.0
var simultaneous := false
var turn := 0
var active := -1
var wind := 0.0
var turn_left := 0.0
var round_name := ""
var results: Array = []
var paused := false

## seat -> [angle, power, shell] (this machine's players keep theirs).
var my_aims := {}
var _aim := [45.0, 60.0, 0]
var _watch := [45.0, 60.0, 0]
var _hold_l := 0.0
var _hold_p := 0.0
var _fired_turn := -1
var _aim_seq := 0
var _aim_in := 0.0
var _pass_left := 0.0
var _last_local_seat := -1
var _auto: ArcBot
var _auto_turn := -1

# Shot playback.
var _shot: Dictionary = {}
var _shot_t := 0.0
var _ev_i := 0
var _slow := 0.0
var _pending_turn: Array = []
var _pending_wait := 0.0
var _apex_played := {}
var _direct_called := false
## Turns seen this round (the flood warning).
var _round_turns := 0
var _marked := false
var _close_shown := false
var _trail_in := 0.0
var _last_boom := Vector2.ZERO
var _boom_hold := 0.0

# Camera.
var _cam_pos := Vector2(960, 540)
var _cam_zoom := 1.0
var _shake := 0.0
var _kick := 0.0

var _elapsed := 0.0
var _stats := {"shots": 0, "turns": 0, "booms": 0, "resyncs": 0, "rounds": 0, "results": 0, "close_ones": 0}

func _ready() -> void:
	ArcConfig.ensure()
	Settings.last_game = "artillery"
	if not Net.active():
		Net.host_lan(Settings.port)
	sky = ArcSky.new()
	var sky_layer := CanvasLayer.new()
	sky_layer.layer = -10
	add_child(sky_layer)
	sky_layer.add_child(sky)
	view = ArcView.new()
	add_child(view)
	cam = Camera2D.new()
	add_child(cam)
	cam.make_current()
	hud = ArcHud.new()
	hud.game = self
	add_child(hud)
	Audio.play_music(MUSIC)
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	Net.message.connect(_on_message)
	Net.session_ended.connect(_on_session_ended)
	Net.peer_gone.connect(_on_peer_gone)
	if Net.is_host():
		server = ArcServer.new(self)
		Lan.game_tag = "artillery"
		Lan.game_map = "first to %d" % server.need
		var guests := PackedStringArray()
		for i in range(1, ArcConfig.hotseat):
			guests.append("Player %d" % (i + 1))
		var ids: Array = server.add_local(Net.local_id, Settings.player_name, guests)
		local_ids.clear()
		for id: int in ids:
			local_ids.append(id)
		_on_setup(server.setup())
	else:
		local_ids = [Net.local_id]
	_preview_landscape()
	Net.set_dispatch(true)
	print("[arc] %s (%d at this machine)" % ["hosting" if Net.is_host() else "joined", local_ids.size()])

## Something to look at during the warm-up.
func _preview_landscape() -> void:
	var s := ArcSim.new()
	var st := randi() % 4
	s.generate(randi(), st, 1920.0)
	view.load_round({"style": st, "width": 1920.0, "tops": s.top, "cannons": []})
	sky.set_style(st, randi())
	_cam_pos = _overview_center()
	_cam_zoom = _overview_zoom()

func _exit_tree() -> void:
	Lan.game_tag = ""
	Lan.game_map = ""
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Net.set_dispatch(false)
	ArcConfig.hotseat = 1

# --- Roster helpers ----------------------------------------------------------------------

func seat_id(seat: int) -> int:
	return seat_ids[seat] if seat >= 0 and seat < seat_ids.size() else 0

func seat_info(seat: int) -> Dictionary:
	return roster.get(seat_id(seat), {})

## "YOU" for your own cannon when you play alone at this machine (couch
## pass-the-pad keeps the real names), else the player's name.
func seat_name(seat: int) -> String:
	return name_of(seat_id(seat))

func is_you(id: int) -> bool:
	return local_ids.size() == 1 and local_ids.has(id)

func name_of(id: int) -> String:
	if is_you(id):
		return "YOU"
	return str((roster.get(id, {}) as Dictionary).get("name", "?"))

func seat_color(seat: int) -> Color:
	var info := seat_info(seat)
	if info.is_empty():
		return Color("#9aa3b2")
	return Player.COLORS[clampi(int(info.color), 0, Player.COLORS.size() - 1)]

func is_local_seat(seat: int) -> bool:
	return seat >= 0 and local_ids.has(seat_id(seat))

func my_seat() -> int:
	if simultaneous and active == ArcServer.ACTIVE_ALL:
		return seat_of(Net.local_id)
	return active

func my_turn() -> bool:
	if phase != ArcServer.Phase.AIM or _fired_turn == turn:
		return false
	if simultaneous and active == ArcServer.ACTIVE_ALL:
		var s := seat_of(Net.local_id)
		var c := view.sim.cannon(s)
		return s >= 0 and c != null and c.alive
	return is_local_seat(active)

func hotseat() -> bool:
	return local_ids.size() > 1

func aim() -> Array:
	return _aim if (is_local_seat(active) or (simultaneous and active == ArcServer.ACTIVE_ALL)) else _watch

# --- Camera ----------------------------------------------------------------------------------

func _vp() -> Vector2:
	return get_viewport().get_visible_rect().size

func _overview_zoom() -> float:
	var vp := _vp()
	return minf(vp.x / view.sim.width, vp.y / (ArcSim.H * 0.62))

func _overview_center() -> Vector2:
	var z := _overview_zoom()
	var half := _vp() / (2.0 * z)
	return Vector2(view.sim.width * 0.5, ArcSim.H + 18.0 - half.y)

func _clamp_cam(p: Vector2, z: float) -> Vector2:
	var half := _vp() / (2.0 * z)
	var w := view.sim.width
	if w <= half.x * 2.0:
		p.x = w * 0.5
	else:
		p.x = clampf(p.x, half.x, w - half.x)
	p.y = minf(p.y, ArcSim.H + 18.0 - half.y)
	return p

func _update_camera(delta: float) -> void:
	var z0 := _overview_zoom()
	var want_z := z0
	var want := _overview_center()
	var shells := view.shells
	if not shells.is_empty():
		var lead := Vector2.ZERO
		for s: Array in shells:
			lead += s[1] as Vector2
		lead /= shells.size()
		var base := _overview_center()
		var focus := Vector2(lead.x, lerpf(base.y, lead.y, 0.55))
		# Frame the shell and the cannon that fired it together: closer in
		# when they're near each other, never past FOLLOW_ZOOM, never out
		# past the overview (so you always see where it came from).
		want_z = z0 * FOLLOW_ZOOM
		want = focus
		var from: ArcSim.Cannon = view.sim.cannon(int(_shot.get("seat", -1))) if not _shot.is_empty() else null
		if from != null:
			var c := Vector2(from.x, view.cannon_y(from.seat, view.play_clock()) - 20.0)
			var box := Rect2(c, Vector2.ZERO).expand(focus).grow_individual(140.0, 160.0, 140.0, 90.0)
			var vp := _vp()
			var fit := minf(vp.x / box.size.x, vp.y / box.size.y)
			want_z = clampf(fit, z0, z0 * FOLLOW_ZOOM)
			want = box.get_center()
			if fit <= z0:
				# A shot higher than the overview shows: keep the ground (and
				# every cannon) in view; the shell comes back down into it.
				want = Vector2(box.get_center().x, base.y)
	elif _boom_hold > 0.0:
		want_z = z0 * 1.3
		want = _last_boom
	var k := minf(1.0, delta * (3.2 if not shells.is_empty() else 2.8))
	_cam_zoom = lerpf(_cam_zoom, want_z, k)
	_cam_pos = _cam_pos.lerp(_clamp_cam(want, want_z), k)
	_cam_pos = _clamp_cam(_cam_pos, _cam_zoom)
	_keep_in_view(_must_see())
	var zk := _cam_zoom * (1.0 + _kick * 0.035)
	cam.zoom = Vector2(zk, zk)
	var off := Vector2.ZERO
	if _shake > 0.0:
		off = Vector2(randf_range(-1, 1), randf_range(-1, 1)) * _shake * _shake * 16.0 * Settings.shake_strength / _cam_zoom
	cam.position = _cam_pos + off
	sky.cam_x = _cam_pos.x
	sky.world_w = view.sim.width

## What the camera must never cut off: your own cannon (each one, when you
## play alone here) and the one that fired the shell in the air.
func _must_see() -> Array:
	var pts: Array = []
	var t := view.play_clock()
	for c: ArcSim.Cannon in view.sim.cannons:
		if not c.alive:
			continue
		var shooter := not _shot.is_empty() and int(_shot.get("seat", -1)) == c.seat
		if shooter or (is_local_seat(c.seat) and not hotseat()):
			pts.append(Vector2(c.x, view.cannon_y(c.seat, t)))
	return pts

## Zooms out (never past the overview) and slides so every point, with its
## name tag above and some ground below, is on screen this very frame: the
## smooth follow above can lag behind a fast shell.
func _keep_in_view(pts: Array) -> void:
	if pts.is_empty():
		return
	var box := Rect2(pts[0], Vector2.ZERO)
	for p: Vector2 in pts:
		box = box.expand(p)
	box = box.grow_individual(110.0, 120.0, 110.0, 40.0)
	var vp := _vp()
	var fit := minf(vp.x / box.size.x, vp.y / box.size.y)
	if _cam_zoom > fit:
		_cam_zoom = maxf(fit, _overview_zoom())
	var half := vp / (2.0 * _cam_zoom)
	if box.size.x <= half.x * 2.0:
		_cam_pos.x = clampf(_cam_pos.x, box.end.x - half.x, box.position.x + half.x)
	if box.size.y <= half.y * 2.0:
		_cam_pos.y = clampf(_cam_pos.y, box.end.y - half.y, box.position.y + half.y)
	_cam_pos = _clamp_cam(_cam_pos, _cam_zoom)

func shake(amount: float) -> void:
	_shake = clampf(maxf(_shake, amount), 0.0, 1.2)

func to_screen(world: Vector2) -> Vector2:
	return view.get_global_transform_with_canvas() * world

# --- Per frame --------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_elapsed += delta
	if Settings.quit_after > 0.0 and _elapsed >= Settings.quit_after:
		_quit_summary()
		return
	if server != null:
		server.tick(delta)

func _process(delta: float) -> void:
	if phase in [ArcServer.Phase.WARMUP, ArcServer.Phase.INTRO, ArcServer.Phase.ROUND_OVER, ArcServer.Phase.RESULTS, ArcServer.Phase.FLIGHT]:
		phase_left = maxf(0.0, phase_left - delta)
	if phase == ArcServer.Phase.AIM and _shot.is_empty():
		turn_left = maxf(0.0, turn_left - delta)
	_shake = maxf(0.0, _shake - delta * 1.8)
	_kick = maxf(0.0, _kick - delta * 3.0)
	_boom_hold = maxf(0.0, _boom_hold - delta)
	_pass_left = maxf(0.0, _pass_left - delta)
	if not _shot.is_empty():
		_advance_shot(delta)
	elif not _pending_turn.is_empty():
		_apply_turn(_pending_turn)
		_pending_turn = []
	if not _pending_turn.is_empty():
		_pending_wait += delta
		if _pending_wait > 4.0:
			_finish_shot()
	_steer(delta)
	sky.wind = wind
	var show_seat := my_seat() if (simultaneous and active == ArcServer.ACTIVE_ALL) else active
	view.active = show_seat if phase == ArcServer.Phase.AIM and _shot.is_empty() and show_seat >= 0 else -1
	view.aim = [] if view.active < 0 or _pass_left > 0.0 else [float(aim()[0]), float(aim()[1])]
	var l: ArcView.Look = view.looks.get(view.active)
	if l != null and view.active >= 0:
		l.angle = float(aim()[0])
	_update_camera(delta)

# --- Aiming ---------------------------------------------------------------------------------

func _axis() -> Vector2:
	var v := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		v.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		v.x += 1.0
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		v.y += 1.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
		v.y -= 1.0
	var pads: Array = Array(Input.get_connected_joypads())
	if not test_pad.is_empty():
		pads.append(-1)
	for p: int in pads:
		var sx := Input.get_joy_axis(p, JOY_AXIS_LEFT_X) if p >= 0 else float(test_pad.get("lx", 0.0))
		var sy := -Input.get_joy_axis(p, JOY_AXIS_LEFT_Y) if p >= 0 else -float(test_pad.get("ly", 0.0))
		var ry := -Input.get_joy_axis(p, JOY_AXIS_RIGHT_Y) if p >= 0 else 0.0
		if absf(sx) > 0.2:
			v.x += (absf(sx) - 0.2) / 0.8 * signf(sx)
		if absf(sy) > 0.2:
			v.y += (absf(sy) - 0.2) / 0.8 * signf(sy)
		if absf(ry) > 0.2:
			v.y += (absf(ry) - 0.2) / 0.8 * signf(ry) * 0.5
		if Input.is_joy_button_pressed(p, JOY_BUTTON_DPAD_LEFT):
			v.x -= 1.0
		if Input.is_joy_button_pressed(p, JOY_BUTTON_DPAD_RIGHT):
			v.x += 1.0
		if Input.is_joy_button_pressed(p, JOY_BUTTON_DPAD_UP):
			v.y += 1.0
		if Input.is_joy_button_pressed(p, JOY_BUTTON_DPAD_DOWN):
			v.y -= 1.0
	return v.clamp(Vector2(-1, -1), Vector2(1, 1))

func _fine() -> bool:
	if Input.is_physical_key_pressed(KEY_SHIFT):
		return true
	if float(test_pad.get("lt", 0.0)) > 0.4:
		return true
	for p in Input.get_connected_joypads():
		if Input.get_joy_axis(p, JOY_AXIS_TRIGGER_LEFT) > 0.4:
			return true
	return false

## Aim controls (tuning for people: see docs/playtest/arcline.md). A tap
## moves AIM_TAP; a hold starts moving after AIM_HOLD_DELAY and its speed
## (per second; x at first, y at full) ramps over AIM_RAMP seconds.
## (Static vars, not constants, so a test can compare other curves.)
static var AIM_TAP := 1.0
static var AIM_HOLD_DELAY := 0.3
static var AIM_RAMP := 1.4
static var AIM_ANGLE_RATE := Vector2(12.0, 48.0)
static var AIM_POWER_RATE := Vector2(10.0, 36.0)
## SHIFT / LT: degrees and power per second, from the first moment.
static var AIM_FINE := Vector2(7.0, 6.0)

static func _aim_rate(held: float, rates: Vector2, fine_rate: float, fine: bool) -> float:
	if fine:
		return fine_rate
	if held < AIM_HOLD_DELAY:
		return 0.0
	return lerpf(rates.x, rates.y, clampf((held - AIM_HOLD_DELAY) / AIM_RAMP, 0.0, 1.0))

func _move_axis() -> float:
	var m := 0.0
	if Input.is_physical_key_pressed(KEY_Z) or Input.is_physical_key_pressed(KEY_COMMA):
		m -= 1.0
	if Input.is_physical_key_pressed(KEY_X) or Input.is_physical_key_pressed(KEY_PERIOD):
		m += 1.0
	for p: int in Input.get_connected_joypads():
		var rx := Input.get_joy_axis(p, JOY_AXIS_RIGHT_X)
		if absf(rx) > 0.25:
			m += (absf(rx) - 0.25) / 0.75 * signf(rx)
	return clampf(m, -1.0, 1.0)

const MOVE_SPEED := 70.0

func _steer(delta: float) -> void:
	if not my_turn():
		return
	var seat := my_seat()
	if Settings.bot:
		_autopilot(delta)
	elif not paused and not hud.blocks_input() and _pass_left <= 0.0:
		var ax := _axis()
		var fine := _fine()
		var before_a := float(_aim[0])
		# A tap moves exactly one step; holding moves on after AIM_HOLD_DELAY,
		# speeding up gently (AIM_RAMP). With SHIFT / LT: slow and steady.
		var on_l := absf(ax.x) > 0.05
		var on_p := absf(ax.y) > 0.05
		if on_l and _hold_l == 0.0 and not fine:
			_aim[0] = clampf(roundf(float(_aim[0]) - signf(ax.x) * AIM_TAP), 0.0, 180.0)
		if on_p and _hold_p == 0.0 and not fine:
			_aim[1] = clampf(roundf(float(_aim[1]) + signf(ax.y) * AIM_TAP), 0.0, 100.0)
		_hold_l = _hold_l + delta if on_l else 0.0
		_hold_p = _hold_p + delta if on_p else 0.0
		var ra := _aim_rate(_hold_l, AIM_ANGLE_RATE, AIM_FINE.x, fine)
		var rp := _aim_rate(_hold_p, AIM_POWER_RATE, AIM_FINE.y, fine)
		_aim[0] = clampf(float(_aim[0]) - ax.x * ra * delta, 0.0, 180.0)
		_aim[1] = clampf(float(_aim[1]) + ax.y * rp * delta, 0.0, 100.0)
		if int(before_a) != int(_aim[0]):
			Audio.flat("arc_tick", -24.0, 0.05, 1.4)
		# Per-turn cannon movement along the terrain slope (Z/X, ,/., right stick X).
		var mv := _move_axis()
		if absf(mv) > 0.05:
			var dx := mv * MOVE_SPEED * (0.45 if fine else 1.0) * delta
			var moved := server.local_move(seat, dx) if server != null else view.sim.move_cannon(seat, dx)
			if absf(moved) > 0.001:
				if server != null:
					view.sim.move_cannon(seat, moved)
				var vc := view.sim.cannon(seat)
				var vl: ArcView.Look = view.looks.get(seat)
				if vc != null and vl != null:
					vl.y = vc.y
					if randf() < delta * 12.0:
						view.fx.dust(Vector2(vc.x, vc.y), view.pal.strata[0])
	my_aims[seat] = _aim.duplicate()
	if server != null:
		server.local_aim(seat, float(_aim[0]), float(_aim[1]), int(_aim[2]))
	else:
		_aim_in -= delta
		if _aim_in <= 0.0:
			_aim_in = AIM_SEND
			_send_aim(seat, false)

## Client: this turn's aim and where the cannon has driven to.
func _send_aim(seat: int, reliable: bool) -> void:
	_aim_seq += 1
	var c := view.sim.cannon(seat)
	Net.send_to_host([Proto.A_AIM, _aim_seq, float(_aim[0]), float(_aim[1]), int(_aim[2]), c.x if c != null else 0.0], reliable)

## --bot test runs: a hard bot plays this machine's turns.
func _autopilot(delta: float) -> void:
	var seat := my_seat()
	if _auto == null or _auto_turn != turn:
		_auto_turn = turn
		_auto = ArcBot.new(seat, 2)
		var c := view.sim.cannon(seat)
		if c != null:
			c.angle = float(_aim[0])
			c.power = float(_aim[1])
		_auto.begin(view.sim)
	_auto.think(delta)
	_aim[0] = _auto.angle
	_aim[1] = _auto.power
	_aim[2] = _auto.shell if _auto.ready else 0
	if _auto.ready:
		_fire()

func cycle_shell(dir: int) -> void:
	if not my_turn():
		return
	var c := view.sim.cannon(my_seat())
	if c == null:
		return
	var k := int(_aim[2])
	for i in range(ArcSim.Shell.size()):
		k = posmod(k + dir, ArcSim.Shell.size())
		if c.ammo[k] != 0:
			break
	_set_shell(k)

func _set_shell(k: int) -> void:
	var c := view.sim.cannon(my_seat())
	if c == null or k < 0 or k >= ArcSim.Shell.size() or c.ammo[k] == 0:
		Audio.flat("denied", -10.0)
		return
	if k != int(_aim[2]):
		_aim[2] = k
		Audio.flat("arc_select", -6.0)
		hud.shell_changed()

func _fire() -> void:
	if not my_turn():
		return
	var seat := my_seat()
	_fired_turn = turn
	if server != null:
		server.local_fire(seat, float(_aim[0]), float(_aim[1]), int(_aim[2]))
	else:
		# The last stretch driven since the 15 Hz report: the host must fire
		# from where this player sees the cannon.
		_send_aim(seat, true)
		Net.send_to_host([Proto.A_FIRE, turn, float(_aim[0]), float(_aim[1]), int(_aim[2])])

func _unhandled_input(event: InputEvent) -> void:
	# The results in a party: ESC / B takes everyone back to the party view.
	if phase == ArcServer.Phase.RESULTS and Party.active() and not paused:
		var k := event as InputEventKey
		var jb := event as InputEventJoypadButton
		if (k != null and k.pressed and not k.echo and k.keycode == KEY_ESCAPE) or (jb != null and jb.pressed and jb.button_index == JOY_BUTTON_B):
			get_viewport().set_input_as_handled()
			leave_game()
			return
	if event.is_action_pressed("pause") or (event is InputEventKey and (event as InputEventKey).pressed and (event as InputEventKey).keycode == KEY_ESCAPE and not event.is_echo()):
		hud.toggle_pause()
		get_viewport().set_input_as_handled()
		return
	if paused:
		return
	var key := event as InputEventKey
	var pad := event as InputEventJoypadButton
	var accept := (key != null and key.pressed and not key.echo and key.physical_keycode in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]) \
		or (pad != null and pad.pressed and pad.button_index == JOY_BUTTON_A)
	if _pass_left > 0.0 and my_turn() and ((key != null and key.pressed and not key.echo) or (pad != null and pad.pressed)):
		_pass_left = 0.0
		get_viewport().set_input_as_handled()
		return
	if accept:
		if my_turn():
			_fire()
		elif server != null and phase in [ArcServer.Phase.WARMUP, ArcServer.Phase.RESULTS]:
			server.skip_warmup()
		elif phase == ArcServer.Phase.RESULTS:
			hud.hide_results()
		get_viewport().set_input_as_handled()
		return
	if key != null and key.pressed and not key.echo:
		match key.physical_keycode:
			KEY_Q: cycle_shell(-1)
			KEY_E, KEY_TAB: cycle_shell(1)
			KEY_1: _set_shell(0)
			KEY_2: _set_shell(1)
			KEY_3: _set_shell(2)
			KEY_4: _set_shell(3)
	if pad != null and pad.pressed:
		if pad.button_index == JOY_BUTTON_LEFT_SHOULDER:
			cycle_shell(-1)
		elif pad.button_index in [JOY_BUTTON_RIGHT_SHOULDER, JOY_BUTTON_Y]:
			cycle_shell(1)

# --- Messages -----------------------------------------------------------------------------

func _on_message(from: int, msg: Array) -> void:
	var kind: int = msg[0]
	if server != null and kind in Proto.FROM_CLIENT:
		server.handle(from, msg)
		return
	match kind:
		Proto.WELCOME: _on_welcome(msg[3])
		Proto.A_SETUP: _on_setup(msg[1])
		Proto.A_FLOW: _on_flow(int(msg[1]), float(msg[2]))
		Proto.A_ROUND: _on_round(msg[1])
		Proto.A_TURN:
			if not _shot.is_empty():
				_pending_turn = msg
				_pending_wait = 0.0
			else:
				_apply_turn(msg)
		Proto.A_AIMING:
			var aseat := int(msg[1])
			if aseat == active and not is_local_seat(active):
				_watch = [float(msg[2]), float(msg[3]), int(msg[4])]
				if msg.size() > 5:
					var ac := view.sim.cannon(aseat)
					var al: ArcView.Look = view.looks.get(aseat)
					if ac != null:
						ac.x = float(msg[5])
						ac.y = view.sim.rest_y(ac.x)
						if al != null:
							al.y = ac.y
		Proto.A_SHOT: _on_shot(int(msg[1]), msg[2])
		Proto.A_RESULTS:
			results = msg[1]
			_stats.results += 1
			hud.show_results(results)
			if not results.is_empty():
				var champ := int((results[0] as Array)[0])
				var ours := local_ids.has(champ)
				Audio.flat("arc_match_win" if ours else "arc_lose", 0.0 if ours else -4.0)
				print("[arc] match over: %s" % ("YOU WIN" if is_you(champ) else name_of(champ) + " wins"))
		Proto.LEFT:
			var info: Dictionary = roster.get(int(msg[1]), {})
			if not info.is_empty() and not bool(info.bot):
				hud.feed("%s left" % str(info.name), UiTheme.MUTED)

func _on_welcome(state: Dictionary) -> void:
	_on_setup(state.get("setup", {}))
	phase = int(state.get("phase", 0)) as ArcServer.Phase
	phase_left = float(state.get("left", 0.0))
	Net.send_to_host([Proto.A_LOOK, Settings.color_pref])
	if state.has("round"):
		_on_round(state.round)
		var t: Array = state.get("turn", [])
		if t.size() == 4:
			turn = int(t[0])
			active = int(t[1])
			wind = float(t[2])
			turn_left = float(t[3])
		if seat_of(Net.local_id) < 0:
			hud.banner("Round in progress: you get a cannon next round", UiTheme.ACCENT_2)

func seat_of(id: int) -> int:
	return int((roster.get(id, {}) as Dictionary).get("seat", -1))

func _on_setup(s: Dictionary) -> void:
	var had := roster.keys()
	roster.clear()
	for row: Array in s.get("roster", []):
		var id := int(row[0])
		roster[id] = {"name": str(row[1]), "color": int(row[2]), "bot": bool(row[3]), "wins": int(row[4]), "seat": int(row[5]), "local": bool(row[6])}
		if not had.has(id) and not bool(row[3]) and not local_ids.has(id) and not had.is_empty():
			hud.feed("%s joined" % str(row[1]), Player.COLORS[clampi(int(row[2]), 0, 7)])
	seat_ids = s.get("seats", PackedInt64Array())
	round = int(s.get("round", round))
	need = int(s.get("need", need))
	match_no = int(s.get("match", match_no))
	last_winner = int(s.get("last_winner", 0))
	timer = float(s.get("timer", timer))
	simultaneous = bool(s.get("simultaneous", simultaneous))
	for i in range(seat_ids.size()):
		view.colors[i] = seat_color(i)
		view.names[i] = seat_name(i)

func _on_flow(p: int, left: float) -> void:
	var old := phase
	phase = p as ArcServer.Phase
	phase_left = left
	if phase == ArcServer.Phase.AIM and _shot.is_empty():
		turn_left = left
	if phase == old:
		return
	ArcConfig.mark(["warm-up", "intro", "first aim", "first flight", "round over", "results"][phase])
	if ArcConfig.boomshots != "" and phase in [ArcServer.Phase.ROUND_OVER, ArcServer.Phase.RESULTS]:
		for d: float in [0.6, 2.0]:
			get_tree().create_timer(d).timeout.connect(_boomshot)
	match phase:
		ArcServer.Phase.ROUND_OVER:
			hud.round_over(last_winner)
			var mine := local_ids.has(last_winner)
			Audio.flat("arc_win" if mine or (hotseat() and last_winner != 0) else "arc_lose", -3.0)
		ArcServer.Phase.WARMUP:
			hud.hide_results()
	hud.phase_changed(old, phase)

func _on_round(info: Dictionary) -> void:
	_finish_shot()
	_pending_turn = []
	_stats.rounds += 1
	_round_turns = 0
	round = int(info.get("round", round))
	round_name = str(info.get("name", ""))
	view.load_round(info)
	view.sim.heat = 1.0
	for i in range(seat_ids.size()):
		view.colors[i] = seat_color(i)
		view.names[i] = seat_name(i)
	sky.set_style(int(info.get("style", 0)), int(info.get("seed", 0)))
	wind = float(info.get("wind", 0.0))
	active = -1
	my_aims.clear()
	_last_local_seat = -1
	_cam_pos = _overview_center()
	_cam_zoom = _overview_zoom()
	hud.round_intro()
	Audio.flat("arc_round", -4.0)

func _apply_turn(msg: Array) -> void:
	_stats.turns += 1
	turn = int(msg[1])
	active = int(msg[2])
	wind = float(msg[3])
	turn_left = float(msg[4])
	var before := view.sim.top.duplicate()
	var was_alive := {}
	for c in view.sim.cannons:
		was_alive[c.seat] = c.alive
	var old_tide := view.sim.tide
	view.resync(msg[5], msg[6])
	view.sim.tide = float(msg[7])
	if old_tide >= ArcSim.NO_TIDE and view.sim.tide < ArcSim.NO_TIDE:
		hud.big("SUDDEN DEATH", UiTheme.ACCENT, 2.2)
		hud.banner("The water rises every turn. Low cannons go under first: stay high, dig rivals down.", UiTheme.ACCENT_2, 7.0)
	elif view.sim.tide >= ArcSim.NO_TIDE:
		# One full lap of turns before the tide: say it's coming.
		_round_turns += 1
		var n := view.sim.cannons.size()
		var heat_now := ArcSim.heat_for(_round_turns, n)
		if heat_now > view.sim.heat + 0.01 and n > 0:
			hud.feed("Shells hit harder now: ×%.2f damage" % heat_now, Color("#ffb35a"))
		view.sim.heat = heat_now
		if n > 0 and _round_turns == ArcSim.flood_turns(n) - n + 1:
			hud.banner("The flood comes after this lap of turns: the lowest cannon sinks first.", UiTheme.ACCENT_2, 6.0)
		Audio.flat("arc_round", -4.0, 0.0, 0.8)
	for c in view.sim.cannons:
		if bool(was_alive.get(c.seat, false)) and not c.alive:
			view.sink(c.seat)
			hud.feed("%s went under" % seat_name(c.seat), seat_color(c.seat))
			Audio.flat("arc_fall", -2.0, 0.0, 0.6)
			shake(0.4)
	if before.size() == (msg[5] as PackedFloat32Array).size() and before != msg[5]:
		_stats.resyncs += 1
	view.sim.wind = wind
	view.sim.refill_fuel()
	var focus_seat := my_seat()
	var c := view.sim.cannon(focus_seat)
	if is_local_seat(focus_seat) and (not simultaneous or (c != null and c.alive)):
		var saved: Array = my_aims.get(focus_seat, [])
		if saved.is_empty():
			_aim = [45.0 if c == null or c.x < view.sim.width * 0.5 else 135.0, 60.0, 0]
		else:
			_aim = saved.duplicate()
		if c != null and c.ammo[int(_aim[2])] == 0:
			_aim[2] = 0
		_hold_l = 0.0
		_hold_p = 0.0
		if hotseat() and _last_local_seat != focus_seat:
			_pass_left = PASS_CARD if _last_local_seat >= 0 else 0.0
		_last_local_seat = focus_seat
		Audio.flat("arc_turn", -2.0)
	else:
		var l: ArcView.Look = view.looks.get(active)
		_watch = [l.angle if l != null else 45.0, 50.0, 0]
		Audio.flat("arc_turn", -12.0)
	hud.turn_started()

# --- Shot playback ---------------------------------------------------------------------------

func _on_shot(t: int, rec: Dictionary) -> void:
	if not _pending_turn.is_empty():
		_apply_turn(_pending_turn)
		_pending_turn = []
	_finish_shot()
	_stats.shots += 1
	_shot = rec
	_shot_t = 0.0
	_ev_i = 0
	_slow = 0.0
	_apex_played.clear()
	_direct_called = false
	_marked = false
	_close_shown = false
	turn = t
	if rec.has("volley"):
		for s: Array in rec.volley:
			var vseat := int(s[0])
			var vsh := int(s[3])
			view.muzzle(vseat, float(s[1]))
			var vc := view.sim.cannon(vseat)
			if vc != null and vc.ammo[vsh] > 0:
				vc.ammo[vsh] -= 1
		Audio.flat("arc_fire", -1.0, 0.06)
		shake(0.35)
		_kick = 0.6
		hud.shot_fired(int(rec.seat), int(rec.shell))
	else:
		var seat := int(rec.seat)
		view.muzzle(seat, float(rec.angle))
		var sh := int(rec.shell)
		Audio.flat("arc_fire", -1.0 if is_local_seat(seat) else -3.0, 0.06)
		shake(0.25)
		_kick = 0.5
		hud.shot_fired(seat, sh)
		var c := view.sim.cannon(seat)
		if c != null and c.ammo[sh] > 0:
			c.ammo[sh] -= 1

func _advance_shot(delta: float) -> void:
	var speed := 1.0
	if _slow > 0.0:
		_slow -= delta
		speed = 0.3
	_shot_t += delta * speed
	view.clock = _shot_t
	var events: Array = _shot.events
	while _ev_i < events.size() and float(events[_ev_i][0]) <= _shot_t:
		_play_event(events[_ev_i])
		_ev_i += 1
	view.shells.clear()
	_trail_in -= delta * speed
	var puff := _trail_in <= 0.0
	if puff:
		_trail_in = 0.022
	for s: Array in _shot.segs:
		var t0 := float(s[0])
		var t1 := float(s[1])
		if _shot_t < t0 or _shot_t >= t1:
			continue
		var dt := _shot_t - t0
		var p0: Vector2 = s[2]
		var v0: Vector2 = s[3]
		var a: Vector2 = s[4]
		var pos := p0 + v0 * dt + a * (0.5 * dt * dt)
		var vel := v0 + a * dt
		var kind := int(s[5])
		var id := int(s[6])
		view.shells.append([kind, pos, vel, id, bool(s[7])])
		if puff:
			var dirt := a == Vector2.ZERO
			view.fx.trail(pos - vel.normalized() * 6.0, Color(0.95, 0.93, 0.88, 0.3) if not dirt else Color(0.4, 0.3, 0.2, 0.4), wind)
		if vel.y > 0.0 and not _apex_played.has(id) and not bool(s[7]) and a != Vector2.ZERO:
			_apex_played[id] = true
			Audio.flat("arc_whistle", -9.0, 0.05)
	if _shot_t >= float(_shot.duration) + 0.55:
		_finish_shot()

## Ends playback at once (a late one gets every remaining event applied).
func _finish_shot() -> void:
	if _shot.is_empty():
		return
	var events: Array = _shot.events
	while _ev_i < events.size():
		_play_event(events[_ev_i], true)
		_ev_i += 1
	for seat: int in view.looks:
		var l: ArcView.Look = view.looks[seat]
		if not l.fall.is_empty():
			l.y = float(l.fall[3])
			l.fall = []
	view.shells.clear()
	_shot = {}
	view.clock = 0.0

func _play_event(e: Array, quiet := false) -> void:
	var kind := int(e[1])
	var pos: Vector2 = e[4]
	match kind:
		ArcSim.Ev.BOOM:
			_stats.booms += 1
			ArcConfig.mark("first blast")
			var r := float(e[5])
			view.apply_cut(pos, r)
			if quiet:
				return
			view.boom(pos, r, int(e[2]))
			if not _marked:
				_marked = true
				view.last_hit[int(_shot.seat)] = pos
			_last_boom = pos
			_boom_hold = 0.9
			var big := r >= 35.0
			Audio.at("arc_boom" if big else "arc_boom_small", to_screen(pos), -1.0 if big else -5.0, 0.08)
			Audio.at("arc_dirt", to_screen(pos), -10.0, 0.1)
			shake(0.75 if big else 0.4)
			# Just outside the blast of your own cannon: a near miss to feel.
			for c: ArcSim.Cannon in view.sim.cannons:
				if c.alive and is_local_seat(c.seat) and int(_shot.seat) != c.seat:
					var d := pos.distance_to(Vector2(c.x, view.cannon_y(c.seat, view.play_clock()) - 10.0))
					if d > r and d < r + 60.0 and not _close_shown:
						_close_shown = true
						hud.big("CLOSE ONE!" if not hotseat() else "CLOSE ONE, %s!" % seat_name(c.seat).to_upper(), Color("#ffd24a"), 1.4)
						shake(1.0)
						_stats.close_ones += 1
			_kick = 1.0 if big else 0.5
			if ArcConfig.boomshots != "":
				for d: float in [0.05, 0.25, 0.6]:
					get_tree().create_timer(d).timeout.connect(_boomshot)
		ArcSim.Ev.DIG:
			view.apply_cut(pos, float(e[5]))
			if not quiet:
				view.dig(pos, float(e[5]))
				if randf() < 0.5:
					Audio.at("arc_dig", to_screen(pos), -9.0, 0.15)
				shake(0.18)
		ArcSim.Ev.BOUNCE:
			if not quiet:
				view.fx.flash(pos, 16.0, Color(0.7, 1.0, 0.7), 0.1)
				view.dig(pos, 10.0)
				Audio.at("arc_bounce", to_screen(pos), -4.0, 0.08)
		ArcSim.Ev.SPLIT:
			if not quiet:
				view.fx.flash(pos, 26.0, Color(1.0, 0.85, 0.4), 0.12)
				view.fx.ring(pos, 4.0, 60.0, 0.3, Color(1.0, 0.85, 0.4), 3.0)
				Audio.at("arc_split", to_screen(pos), -3.0, 0.05)
		ArcSim.Ev.FIZZLE:
			if not quiet:
				hud.pop_text(pos, "MISS", UiTheme.MUTED)
		ArcSim.Ev.DIRECT:
			if not quiet:
				view.ding(pos, int(e[2]))
				Audio.flat("arc_hit", -2.0 if not _direct_called else -8.0)
				if not _direct_called:
					_direct_called = true
					_slow = 0.09
					hud.big("DIRECT HIT!", UiTheme.ACCENT_2)
		ArcSim.Ev.DAMAGE:
			var seat := int(e[2])
			var dmg := int(e[5])
			var l: ArcView.Look = view.looks.get(seat)
			if l != null:
				l.hp = maxi(0, l.hp - dmg)
				l.hurt = 1.0
			var c := view.sim.cannon(seat)
			if c != null:
				c.hp = maxi(0, c.hp - dmg)
			if is_local_seat(seat) and dmg > 0:
				# Hurt after all (a bomblet, a fall): no "close one".
				_close_shown = true
				hud.drop_big("CLOSE ONE")
			if not quiet and c != null:
				var at := Vector2(c.x, view.cannon_y(seat, _shot_t) - 30.0)
				hud.pop_damage(seat, at, dmg, float(e[6]) > 0.5)
				if float(e[6]) > 0.5:
					Audio.at("arc_fall", to_screen(at), -4.0, 0.1)
					shake(0.35)
		ArcSim.Ev.FALL:
			var seat := int(e[2])
			var l: ArcView.Look = view.looks.get(seat)
			if l != null:
				l.fall = [float(e[0]), float(e[6]), pos.y, float(e[5])]
				l.y = float(e[5])
			var c := view.sim.cannon(seat)
			if c != null:
				c.y = float(e[5])
		ArcSim.Ev.DEATH:
			var seat := int(e[2])
			var by := int(e[3])
			var c := view.sim.cannon(seat)
			if c != null:
				c.alive = false
			if quiet:
				var l: ArcView.Look = view.looks.get(seat)
				if l != null:
					l.dead = true
				return
			view.death(seat)
			_slow = 0.14
			shake(1.0)
			_kick = 1.2
			Audio.flat("arc_death", 0.0)
			if by >= 0 and by != seat:
				hud.feed("%s knocked out %s" % [seat_name(by), seat_name(seat)], seat_color(by))
			else:
				hud.feed("YOU knocked yourself out" if seat_name(seat) == "YOU" else "%s knocked themselves out" % seat_name(seat), seat_color(seat))
			if is_local_seat(seat) and not hotseat():
				hud.big("KNOCKED OUT", UiTheme.ACCENT)
			elif is_local_seat(by) and by != seat:
				hud.big("KNOCKOUT!", UiTheme.ACCENT_2)
			else:
				hud.big("%s IS OUT" % seat_name(seat).to_upper(), seat_color(seat))

var _boomshot_n := 0

func _boomshot() -> void:
	if ArcConfig.boomshots == "":
		return
	_boomshot_n += 1
	var path := "%s_%02d.png" % [ArcConfig.boomshots.get_basename(), _boomshot_n]
	get_viewport().get_texture().get_image().save_png(path)

# --- Session ---------------------------------------------------------------------------------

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

func _quit_summary() -> void:
	Settings.quit_after = 0.0
	var alive := 0
	for c in view.sim.cannons:
		if c.alive:
			alive += 1
	print("[arc-summary] id %d phase %d round %d turns %d shots %d booms %d resyncs %d results %d close %d roster %d alive %d dropped %d fps %d" % [
		Net.local_id, phase, round, _stats.turns, _stats.shots, _stats.booms, _stats.resyncs, _stats.results, _stats.close_ones, roster.size(), alive,
		Net.dropped_messages, Engine.get_frames_per_second()])
	if server != null:
		print("[arc-host-summary] " + server.summary())
	ArcConfig.boomshots = ""  # no screenshot readback while the sound winds down
	Audio.quit_game()
