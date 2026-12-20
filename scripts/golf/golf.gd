extends Node2D
## The Puttline scene, the same on every peer (scenes/golf.tscn). The host
## runs the match (GolfServer + GolfSim) and draws it live; clients draw the
## host's snapshots a little behind (interpolated between two, so knocks and
## bounces look exactly as the host rolled them) and play each event when
## their view reaches its host time. The pinwheels and gates move by the
## hole clock in the snapshots, so they line up with the balls on every
## screen.
##
## Aiming is local and instant: mouse (point), stick or keys (turn), hold
## to charge (the meter swings up and back), let go to putt. A client sends
## the putt as angle + power; it starts rolling when the host's snapshot
## says so (the club's tock plays at once).

const MENU := "res://scenes/golf_menu.tscn"
const INTERP := 0.1
const AIM_INTERVAL := 0.1
## Seconds for the meter to swing from empty to full (then back).
const CHARGE_TIME := 1.2
const TURN_SPEED := 1.9
const MUSIC := "golf_loop"

var server: GolfServer
var view: GolfView
var hud: GolfHud
## id -> {name, color, bot, scores: PackedInt32Array}
var roster := {}
## The match's holes (the host's own plan on the host, rebuilt from the
## wire on clients).
var plan: GolfPlan = GolfPlan.classic("pier", false)
## Warm-up on the practice green.
var practice := false
var hole_no := -1
var _hole_key := ""
## Holes whose geometry hash matched / did not match the host's.
var geo_ok := 0
var geo_bad := 0
var hole: GolfHole
var field: GolfField
var phase := GolfServer.Phase.WARMUP
var phase_left := 0.0
var match_no := 1
var hurried := false
var paused := false
var results: Array = []
## What the view draws: ball rows (see GolfServer.rows) and the hole clock.
var rows: Array = []
var hole_time := 0.0

# Local aim.
var aim := 0.0
var charging := false
var charge_t := 0.0
var power := 0.0
var _mouse_aim := true
var _last_mouse := Vector2(-1, -1)
var _pending_until := 0.0
var _pending_strokes := -1
var _was_rest := false
var _aim_seq := 0
var _aim_in := 0.0
var _auto: GolfBot

var _clock_offset := 0.0
var _clock_ready := false
## Client snapshots: [host_time, hole_time, rows]
var _snaps: Array = []
## Client events waiting for the view: [time, kind, id, arg, pos]
var _pending: Array = []
var _elapsed := 0.0
var _snaps_seen := 0
var _events_seen := 0
var _sunk_seen := 0
var _shots_sent := 0
var _sink_order := 0

var _in_party := false
## The first thing that happens to your ball on hole 1 ([golf-moment]): a
## knock, a near miss at the cup, a splash, a bumper, a sink.
var _moment_go := -1.0
var _first_logged := false

func _ready() -> void:
	_in_party = Party.active()
	Settings.last_game = "golf"
	GolfConfig.ensure()
	if GolfConfig.human != "":
		_hands = GolfHands.new(self, GolfConfig.human, GolfConfig.hands)
	if not Net.active():
		Net.host_lan(Settings.port)
	add_child(GolfView.Bay.new())
	view = GolfView.new()
	view.golf = self
	add_child(view)
	hud = GolfHud.new()
	hud.golf = self
	add_child(hud)
	Audio.play_music(MUSIC)
	Net.message.connect(_on_message)
	Net.session_ended.connect(_on_session_ended)
	Net.peer_gone.connect(_on_peer_gone)
	if Net.is_host():
		server = GolfServer.new(self)
		Lan.game_tag = "golf"
		Lan.game_map = server.plan.title() + (" (quick)" if server.plan.quick else "")
		server.add_local(Net.local_id, Settings.player_name)
		if GolfConfig.couch.size() >= 2:
			couch = GolfConfig.couch.duplicate()
			for i in range(1, couch.size()):
				var gid := server.add_guest("Player %d" % (i + 1))
				if gid != 0:
					var seat := GolfSeat.new(self, gid, couch[i], i)
					seats.append(seat)
					if GolfConfig.human != "":
						_seat_hands.append(GolfHands.new(self, GolfConfig.human, "keys", seat))
		_on_setup(server.setup())
		phase = server.phase
		phase_left = server.left
	get_viewport().size_changed.connect(_place_view)
	Net.set_dispatch(true)
	_place_view()
	print("[golf] %s" % ("hosting" if Net.is_host() else "joined"))

func _exit_tree() -> void:
	GolfConfig.couch = PackedStringArray()
	GolfConfig.quick_play = false
	if server != null:
		server.close()
	Lan.game_tag = ""
	Lan.game_map = ""
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Net.set_dispatch(false)
	Settings.save()

# --- Roster helpers -------------------------------------------------------------------

func color_of(id: int) -> Color:
	var info: Dictionary = roster.get(id, {})
	if info.is_empty():
		return Color("#d8dde6")
	return Player.COLORS[clampi(int(info.color), 0, Player.COLORS.size() - 1)]

func name_of(id: int) -> String:
	return str((roster.get(id, {}) as Dictionary).get("name", "?"))

## What the board, feed, callouts and podium call someone: "YOU" for this
## machine's player, except on the couch, where everyone keeps a real name.
func label_of(id: int, fallback := "") -> String:
	if id == Net.local_id and couch.is_empty():
		return "YOU"
	if fallback != "" and not roster.has(id):
		return fallback
	return name_of(id)

## P1 is on a pad (on the couch the pads are the guests', so never).
func p1_pad() -> bool:
	return couch.is_empty() and Pad.using_pad

func is_me(id: int) -> bool:
	return id == Net.local_id

## Me or a couch guest at this screen.
func is_local(id: int) -> bool:
	return id == Net.local_id or seat_of(id) != null

func seat_of(id: int) -> GolfSeat:
	for s: GolfSeat in seats:
		if s.id == id:
			return s
	return null

## What the marker over a local ball says.
func local_tag(id: int) -> String:
	if seats.is_empty():
		return "YOU"
	var s := seat_of(id)
	return "P%d" % (s.slot + 1 if s != null else 1)

func my_row() -> Array:
	for r: Array in rows:
		if int(r[0]) == Net.local_id:
			return r
	return []

## Total strokes so far this match (holes finished), and against par.
func total_of(id: int) -> int:
	var t := 0
	for s in (roster.get(id, {}) as Dictionary).get("scores", PackedInt32Array()):
		if s > 0:
			t += s
	return t

func to_par_of(id: int) -> int:
	var scores: PackedInt32Array = (roster.get(id, {}) as Dictionary).get("scores", PackedInt32Array())
	var d := 0
	for i in range(mini(scores.size(), plan.count)):
		if scores[i] > 0:
			d += scores[i] - plan.par(i)
	return d

# --- View ---------------------------------------------------------------------------------

## Screen space the hole is fitted into (the scoreboard has the right column).
func play_rect() -> Rect2:
	var sz := get_viewport().get_visible_rect().size
	return Rect2(Vector2(18, 64), Vector2(sz.x - 18 - GolfHud.BOARD_W - 26, sz.y - 64 - 58))

## How a hole is fitted into the play area (no shake). Never closer than
## the whole 1000 x 620 frame fits: a compact hole looks compact, with its
## theme round it, and a ball is the same size on every hole (audit 4:
## every hole filled the screen, so all looked one scale).
func view_fit(h: GolfHole) -> Transform2D:
	var r := play_rect()
	var b := h.bounds.grow(24.0)
	var frame := Vector2(1000.0, 620.0) + Vector2(48.0, 48.0)
	var k := minf(minf(r.size.x / b.size.x, r.size.y / b.size.y), minf(r.size.x / frame.x, r.size.y / frame.y) * GolfConfig.ZOOM_CAP)
	return Transform2D(0.0, Vector2(k, k), 0.0, r.get_center() - b.get_center() * k)

func _place_view() -> void:
	if hole == null:
		return
	var t := view_fit(hole)
	if view.shake > 0.0:
		t.origin += Vector2(randf_range(-1, 1), randf_range(-1, 1)) * view.shake * 6.0 * Settings.shake_strength
	view.transform = t

func to_screen(p: Vector2) -> Vector2:
	return view.transform * p

func to_world(p: Vector2) -> Vector2:
	return view.transform.affine_inverse() * p

func _load_hole(n: int) -> void:
	var key := "%s/%d/%s/%d" % [plan.mode, plan.seed, plan.course, -1 if practice else n]
	if key == _hole_key and hole != null:
		return
	if server != null:
		hole = server.sim.hole
		field = server.field
	elif practice:
		hole = GolfServer._practice_green()
		field = GolfField.new(hole)
	else:
		var built := plan.build(clampi(n, 0, plan.count - 1))
		if built == null:
			return  # not laid out yet; the next setup brings it
		hole = built
		field = GolfField.new(hole)
	_hole_key = key
	hole_no = n
	if not practice:
		_check_geometry(n)
	GolfView.use_theme(plan.theme_id())
	view.set_hole(hole)
	if not practice and not _first_logged and plan.is_generated():
		_first_logged = true
		# One line a launch: the first course a newcomer sees differs every time.
		print("[golf-first] first course: seed %d, %s, hole %d \"%s\" (par %d)" % [plan.seed, plan.theme_id(), n + 1, hole.name, hole.par])
	_was_rest = false
	_sink_order = 0
	_place_view()

# --- Per tick -------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_elapsed += delta
	if Settings.quit_after > 0.0 and _elapsed >= Settings.quit_after:
		_quit_summary()
		return
	if _moment_go >= 0.0 and _elapsed - _moment_go > 30.0:
		print("[golf-moment] hole 1: nothing happened to your ball in the first 30 s")
		_moment_go = -1.0
	if server != null:
		if server.phase == GolfServer.Phase.WARMUP:
			_warmup_tidy()
		server.tick(delta)

## Warm-up putts are practice: a sunk ball goes back to the tee, strokes reset.
func _warmup_tidy() -> void:
	for b: GolfPhysics.Ball in server.sim.balls.values():
		if b.state == GolfPhysics.State.REST:
			b.strokes = 0
		elif b.done():
			b.wait -= get_physics_process_delta_time()
			if b.wait < -1.4:
				b.pos = server.sim.free_spot(hole.tee_slot(int(server.sim.slots.get(b.id, 0))), b.id)
				b.state = GolfPhysics.State.REST
				b.strokes = 0
				b.wait = 0.0
				b.last_rest = b.pos

func _process(delta: float) -> void:
	if phase in [GolfServer.Phase.WARMUP, GolfServer.Phase.INTRO, GolfServer.Phase.PLAY, GolfServer.Phase.HOLE_OVER, GolfServer.Phase.RESULTS]:
		phase_left = maxf(0.0, phase_left - delta)
	if server != null:
		rows = server.rows()
		hole_time = server.sim.time
	else:
		_interpolate()
		var t := render_time()
		while not _pending.is_empty() and float(_pending[0][0]) <= t:
			_play_event(_pending.pop_front())
		if _pending.size() > 200:
			for ev: Array in _pending:
				_play_event(ev)
			_pending.clear()
	_aim_input(delta)
	for h: GolfHands in _seat_hands:
		h.tick(delta)
	for s: GolfSeat in seats:
		s.tick(delta)
	view.shake = maxf(0.0, view.shake - delta * 3.0)
	_place_view()

func render_time() -> float:
	return Net.now() + _clock_offset - INTERP

## Client: the balls as they were INTERP ago, between the two snapshots
## around that time.
func _interpolate() -> void:
	if _snaps.is_empty():
		return
	var t := render_time()
	var a: Array = _snaps[0]
	var b: Array = _snaps[0]
	for i in range(_snaps.size()):
		if float(_snaps[i][0]) <= t:
			a = _snaps[i]
			b = _snaps[mini(i + 1, _snaps.size() - 1)]
	var span := float(b[0]) - float(a[0])
	var f := clampf((t - float(a[0])) / span, 0.0, 1.0) if span > 0.0001 else 0.0
	hole_time = lerpf(float(a[1]), float(b[1]), f) if span > 0.0001 else float(a[1]) + clampf(t - float(a[0]), 0.0, 0.2)
	var by_id := {}
	for rb: Array in b[2]:
		by_id[int(rb[0])] = rb
	var out: Array = []
	for ra: Array in a[2]:
		var row: Array = ra.duplicate()
		var nb: Array = by_id.get(int(ra[0]), [])
		if not nb.is_empty():
			var pa: Vector2 = ra[1]
			var pb: Vector2 = nb[1]
			if pa.distance_to(pb) < 140.0:
				row[1] = pa.lerp(pb, f)
				row[2] = lerpf(float(ra[2]), float(nb[2]), f)
				row[5] = lerp_angle(float(ra[5]), float(nb[5]), f)
				row[6] = lerpf(float(ra[6]), float(nb[6]), f)
			elif f > 0.5:
				row = nb.duplicate()
			if f > 0.5:
				row[3] = nb[3]
				row[4] = nb[4]
		out.append(row)
	rows = out

# --- Aiming and putting ---------------------------------------------------------------------

## Whether the local ball may be putted now.
func can_putt() -> bool:
	if paused or hud.blocks_input() or hole == null:
		return false
	if not (phase == GolfServer.Phase.PLAY or phase == GolfServer.Phase.WARMUP):
		return false
	var r := my_row()
	if r.is_empty() or int(r[3]) != GolfPhysics.State.REST:
		return false
	if Net.now() < _pending_until and int(r[4]) == _pending_strokes:
		return false
	return true

func _aim_input(delta: float) -> void:
	if _hands != null:
		_hands.tick(delta)
	var r := my_row()
	var ok := can_putt()
	if ok and not _was_rest:
		_on_ready_to_putt(r)
	_was_rest = ok
	if not ok:
		if charging and (r.is_empty() or int(r[3]) != GolfPhysics.State.REST):
			charging = false
		power = 0.0 if not charging else power
		if _shown_charging and not charging:
			_send_aim(AIM_INTERVAL)  # others stop seeing a charging line
		_shown_charging = charging
		return
	_shown_charging = charging
	var ball: Vector2 = r[1]
	if _hands != null:
		pass  # the human model's keys are read below like anyone's
	elif Settings.bot:
		_autopilot(delta)
		return
	# Mouse: point at where you want it to go.
	var mp := get_viewport().get_mouse_position()
	if mp.distance_to(_last_mouse) > 2.0:
		if _last_mouse.x >= 0.0:
			_mouse_aim = true
		_last_mouse = mp
	if _mouse_aim and not p1_pad():
		var w := to_world(mp)
		if w.distance_to(ball) > 4.0:
			aim = (w - ball).angle()
	# Keys and pad: turn (Shift / the right stick for fine aim).
	var turn := 0.0
	var arrows := not GolfSeat.owns_key(couch, KEY_LEFT)
	if Input.is_physical_key_pressed(KEY_A) or (arrows and Input.is_physical_key_pressed(KEY_LEFT)):
		turn -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or (arrows and Input.is_physical_key_pressed(KEY_RIGHT)):
		turn += 1.0
	var fine := Input.is_physical_key_pressed(KEY_SHIFT)
	# On the couch the pads are the guests'.
	for p in (Input.get_connected_joypads() if couch.is_empty() else []):
		var st := Vector2(Input.get_joy_axis(p, JOY_AXIS_LEFT_X), Input.get_joy_axis(p, JOY_AXIS_LEFT_Y))
		if st.length() > 0.45:
			aim = lerp_angle(aim, st.angle(), minf(1.0, delta * 10.0))
			_mouse_aim = false
		var rx := Input.get_joy_axis(p, JOY_AXIS_RIGHT_X)
		if absf(rx) > 0.2:
			turn += rx * 0.3
		if Input.is_joy_button_pressed(p, JOY_BUTTON_DPAD_LEFT):
			turn -= 0.35
		if Input.is_joy_button_pressed(p, JOY_BUTTON_DPAD_RIGHT):
			turn += 0.35
	if turn != 0.0:
		_mouse_aim = false
		aim = wrapf(aim + turn * TURN_SPEED * (0.22 if fine else 1.0) * delta, -PI, PI)
	if charging:
		charge_t += delta
		var p := fmod(charge_t / CHARGE_TIME, 2.0)
		power = p if p <= 1.0 else 2.0 - p
	_send_aim(delta)

func _on_ready_to_putt(r: Array) -> void:
	charging = false
	power = 0.0
	if field != null and hole != null and (not _mouse_aim or p1_pad() or Settings.bot):
		var from: Vector2 = r[1]
		var q := field.ahead_of(from, 140.0)
		if q.distance_to(from) > 6.0:
			aim = (q - from).angle()
		else:
			aim = (hole.cup - from).angle()

func charge_pressed() -> void:
	if can_putt() and not charging:
		charging = true
		charge_t = 0.0
		power = 0.0
		Audio.flat("golf_charge", -14.0)

func charge_released() -> void:
	if not charging:
		return
	charging = false
	if not can_putt() or power < 0.015:
		power = 0.0
		return
	_putt(aim, power)

func charge_cancel() -> void:
	if charging:
		charging = false
		power = 0.0
		Audio.flat("ui_click", -10.0)

func _putt(angle: float, pw: float) -> void:
	var r := my_row()
	if r.is_empty():
		return
	_shots_sent += 1
	if server != null:
		server.shoot(Net.local_id, angle, pw)
	else:
		Net.send_to_host([Proto.G_SHOT, hole_no, int(r[4]), angle, pw])
		_pending_until = Net.now() + 0.8
		_pending_strokes = int(r[4])
		_putt_fx(Net.local_id, r[1], pw)
	power = 0.0

func _send_aim(delta: float) -> void:
	if server != null:
		server.local_aim(Net.local_id, aim, power, charging)
		return
	_aim_in -= delta
	if _aim_in <= 0.0:
		_aim_in = AIM_INTERVAL
		_aim_seq += 1
		Net.send_to_host([Proto.G_AIM, _aim_seq, aim, power, 1 if charging else 0], false)

## --bot runs: a hard bot putts for the local player (on clients too).
func _autopilot(delta: float) -> void:
	if _auto == null:
		_auto = GolfBot.new(Net.local_id, 2)
	var sim := _mirror_sim()
	var shot := _auto.think(sim, field, delta, 4000)
	aim = _auto.aim
	power = _auto.power
	charging = _auto.charging
	if not shot.is_empty():
		_putt(float(shot[0]), float(shot[1]))
	else:
		_send_aim(delta)

var _mirror: GolfSim
var _shown_charging := false
var _hands: GolfHands
## Couch guests at this screen (host only), and the devices they hold.
var seats: Array = []
var couch := PackedStringArray()
var _seat_hands: Array = []

func _mirror_sim() -> GolfSim:
	if server != null:
		return server.sim
	if _mirror == null or _mirror.hole != hole:
		_mirror = GolfSim.new(hole)
	_mirror.open = true
	_mirror.time = hole_time + INTERP
	for r: Array in rows:
		var id := int(r[0])
		var b: GolfPhysics.Ball = _mirror.balls.get(id)
		if b == null:
			b = GolfPhysics.Ball.new()
			b.id = id
			_mirror.balls[id] = b
		b.pos = r[1]
		b.state = int(r[3]) as GolfPhysics.State
		b.strokes = int(r[4])
	return _mirror

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		charge_cancel()
		hud.toggle_pause()
		get_viewport().set_input_as_handled()
		return
	if paused:
		return
	var mb := event as InputEventMouseButton
	if mb != null:
		_mouse_aim = true
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				charge_pressed()
			else:
				charge_released()
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			charge_cancel()
		return
	var key := event as InputEventKey
	if key != null and GolfSeat.owns_key(couch, key.physical_keycode):
		return
	if not couch.is_empty() and (event is InputEventJoypadButton or event is InputEventJoypadMotion):
		return
	if key != null and not key.echo:
		if key.physical_keycode in [KEY_SPACE, KEY_W, KEY_UP]:
			if key.pressed:
				charge_pressed()
			else:
				charge_released()
			return
		if key.pressed and key.physical_keycode in [KEY_S, KEY_DOWN, KEY_BACKSPACE]:
			charge_cancel()
			return
		if key.pressed and key.physical_keycode in [KEY_ENTER, KEY_KP_ENTER] and server != null:
			server.skip()
			return
	var jb := event as InputEventJoypadButton
	if jb != null:
		if jb.button_index == JOY_BUTTON_A:
			if jb.pressed:
				charge_pressed()
			else:
				charge_released()
		elif jb.button_index == JOY_BUTTON_B and jb.pressed:
			charge_cancel()
		elif jb.button_index == JOY_BUTTON_X and jb.pressed and server != null:
			server.skip()
	var jm := event as InputEventJoypadMotion
	if jm != null and jm.axis == JOY_AXIS_TRIGGER_RIGHT:
		if jm.axis_value > 0.5 and not charging:
			charge_pressed()
		elif jm.axis_value < 0.3 and charging:
			charge_released()

# --- Messages ---------------------------------------------------------------------------------

func _on_message(from: int, msg: Array) -> void:
	var kind: int = msg[0]
	if server != null and kind in Proto.FROM_CLIENT:
		server.handle(from, msg)
		return
	match kind:
		Proto.WELCOME: _on_welcome(msg[3])
		Proto.G_SETUP: _on_setup(msg[1])
		Proto.G_FLOW: _on_flow(int(msg[1]), float(msg[2]), int(msg[3]) != 0)
		Proto.G_SNAP: _on_snap(msg)
		Proto.G_EVENT: _on_event_msg(msg)
		Proto.G_RESULTS:
			results = msg[1]
			hud.show_results(results)
			_record_round()
		Proto.LEFT:
			var info: Dictionary = roster.get(int(msg[1]), {})
			if not info.is_empty() and not bool(info.bot):
				hud.feed("%s left" % str(info.name), UiTheme.MUTED)

func _on_welcome(state: Dictionary) -> void:
	_on_setup(state.get("setup", {}))
	_on_flow(int(state.get("phase", 0)), float(state.get("left", 0.0)), hurried)
	Net.send_to_host([Proto.G_LOOK, Settings.color_pref])
	if phase != GolfServer.Phase.WARMUP:
		hud.banner("Joined mid-match: you took over a seat", UiTheme.ACCENT_2)

func _on_setup(s: Dictionary) -> void:
	var had := roster.keys()
	roster.clear()
	for row: Array in s.get("roster", []):
		var id := int(row[0])
		roster[id] = {"name": str(row[1]), "color": int(row[2]), "bot": bool(row[3]), "scores": row[4] as PackedInt32Array}
		if not had.has(id) and not bool(row[3]) and id != Net.local_id and not had.is_empty():
			hud.feed("%s joined" % str(row[1]), color_of(id))
	if server != null:
		plan = server.plan
	elif s.has("plan"):
		plan = GolfPlan.from_wire(s.plan)
		if plan.is_generated() and plan.version != GolfGen.VERSION:
			# A different generator would lay out different holes under the same seed.
			print("[golf-geo] the host lays courses out with v%d, this build with v%d: leaving" % [plan.version, GolfGen.VERSION])
			Net.leave()
			_on_session_ended("The host runs a different Puttline version: update both to play together.")
			return
	practice = bool(s.get("practice", false))
	match_no = int(s.get("match", match_no))
	hurried = bool(s.get("hurried", false))
	_load_hole(int(s.get("hole", 0)))

## The hole built here against the host's fingerprint of it.
func _check_geometry(n: int) -> void:
	var e := plan.entry(n)
	if not e.has("hash"):
		return
	var mine := GolfJudge.geo_hash(hole)
	if mine == int(e.hash):
		geo_ok += 1
		print("[golf-geo] seed %d v%d hole %d %s: hash %x matches the host" % [plan.seed, plan.version, n + 1, hole.name, mine])
	else:
		geo_bad += 1
		push_warning("[golf-geo] seed %d v%d hole %d: hash %x, host has %x" % [plan.seed, plan.version, n + 1, mine, int(e.hash)])
		print("[golf-geo] seed %d v%d hole %d %s: hash %x MISMATCH (host %x)" % [plan.seed, plan.version, n + 1, hole.name, mine, int(e.hash)])

func _on_flow(p: int, left: float, hurry: bool) -> void:
	var old := phase
	phase = p as GolfServer.Phase
	phase_left = left
	if hurry and not hurried and phase == GolfServer.Phase.PLAY:
		hud.sub_big("HURRY! %d SECONDS" % int(GolfServer.HURRY), UiTheme.ACCENT_2)
	hurried = hurry
	if phase == old:
		return
	match phase:
		GolfServer.Phase.INTRO:
			results.clear()
			hud.intro()
			Audio.flat("golf_intro", -6.0)
		GolfServer.Phase.PLAY:
			hud.go()
			Audio.flat("golf_go", -4.0)
			if not practice and hole_no == 0:
				_moment_go = _elapsed
		GolfServer.Phase.HOLE_OVER:
			Audio.flat("golf_hole_over", -6.0)
	hud.phase_changed(old, phase)

func _on_snap(msg: Array) -> void:
	if server != null:
		return
	_snaps_seen += 1
	var host_time := float(msg[2])
	var offset := host_time - Net.now()
	if not _clock_ready:
		_clock_offset = offset
		_clock_ready = true
	else:
		_clock_offset = maxf(offset, _clock_offset - 0.002)
	_snaps.append([host_time, float(msg[3]), msg[4]])
	if _snaps.size() > 40:
		_snaps.pop_front()

func _on_event_msg(msg: Array) -> void:
	_events_seen += 1
	var ev := [float(msg[5]), int(msg[1]), int(msg[2]), int(msg[3]), msg[4]]
	if server != null:
		_play_event(ev)
	else:
		_pending.append(ev)

## Sound, effects and callouts for one GolfPhysics event.
func _play_event(ev: Array) -> void:
	var kind := int(ev[1])
	var id := int(ev[2])
	var arg := int(ev[3])
	var pos: Vector2 = ev[4]
	var at := to_screen(pos)
	var mine := is_me(id)
	if _moment_go >= 0.0 and phase == GolfServer.Phase.PLAY:
		var what := ""
		match kind:
			GolfPhysics.Ev.KNOCK: what = "knock" if mine or is_me(arg) else ""
			GolfPhysics.Ev.LIP: what = "near miss at the cup" if mine else ""
			GolfPhysics.Ev.SINK: what = "sink" if mine else ""
			GolfPhysics.Ev.SPLASH: what = "splash" if mine else ""
			GolfPhysics.Ev.BUMPER: what = "bumper" if mine else ""
			GolfPhysics.Ev.TUNNEL_OUT: what = "pipe" if mine else ""
			GolfPhysics.Ev.JUMP: what = "jump" if mine else ""
		if what != "":
			print("[golf-moment] hole 1: first thing to your ball %.1f s after PUTT!: %s" % [_elapsed - _moment_go, what])
			_moment_go = -1.0
	match kind:
		GolfPhysics.Ev.SHOT:
			if not (mine and server == null):
				_putt_fx(id, pos, 0.5)
		GolfPhysics.Ev.WALL:
			Audio.at("golf_rail", at, clampf(-16.0 + arg / 60.0, -16.0, -3.0), 0.12)
			view.spark(pos, color_of(id), arg)
		GolfPhysics.Ev.BLOCKER:
			Audio.at("golf_blocker", at, -5.0, 0.1)
			view.spark(pos, Color.WHITE, arg)
		GolfPhysics.Ev.BUMPER:
			Audio.at("golf_bumper", at, -4.0, 0.08)
			view.ring(pos, 14.0, 60.0, 0.3, Color("#ffd24a"), 4.0)
		GolfPhysics.Ev.KNOCK:
			Audio.at("golf_knock", at, -4.0, 0.1)
			view.ring(pos, 6.0, 34.0, 0.25, Color.WHITE, 3.0)
			if mine or is_me(arg):
				view.shake = maxf(view.shake, 0.25)
		GolfPhysics.Ev.SINK:
			_on_sink(id, arg, pos)
		GolfPhysics.Ev.LIP:
			Audio.at("golf_lip", at, -2.0, 0.05)
			view.ring(hole.cup, 10.0, 30.0, 0.35, Color.WHITE, 3.0)
			if mine:
				hud.big("LIPPED OUT!", UiTheme.ACCENT_2, 1.3)
		GolfPhysics.Ev.SPLASH:
			Audio.at("golf_splash", at, -2.0, 0.08)
			view.splash(pos)
			if mine:
				hud.big("SPLASH! +1" if arg > 0 else "SPLASH! (no penalty)", Color("#5fd3ff"), 1.5)
		GolfPhysics.Ev.OUT:
			_on_out(id, arg, pos, false)
		GolfPhysics.Ev.TIMEOUT:
			_on_out(id, arg, pos, true)
		GolfPhysics.Ev.SAND:
			Audio.at("golf_sand", at, -7.0, 0.1)
			view.puff(pos)
		GolfPhysics.Ev.TUNNEL_IN:
			Audio.at("golf_tunnel", at, -5.0, 0.05)
		GolfPhysics.Ev.TUNNEL_OUT:
			Audio.at("golf_pop", at, -6.0, 0.08)
			view.ring(pos, 6.0, 30.0, 0.3, color_of(id), 3.0)
		GolfPhysics.Ev.LOOP:
			Audio.at("golf_loop_whoosh", at, -3.0, 0.05)
			if mine:
				hud.big("ROUND THE WHEEL!", UiTheme.ACCENT_2, 1.2)
		GolfPhysics.Ev.LOOP_FAIL:
			Audio.at("golf_rail", at, -8.0, 0.1)
			if mine:
				hud.big("NOT ENOUGH!", UiTheme.MUTED, 1.2)
		GolfPhysics.Ev.JUMP:
			Audio.at("golf_jump", at, -3.0, 0.08)
		GolfPhysics.Ev.LAND:
			Audio.at("golf_land", at, -6.0, 0.1)
			view.ring(pos, 5.0, 26.0, 0.25, Color(1, 1, 1, 0.6), 2.0)
		GolfPhysics.Ev.RESET:
			Audio.at("golf_pop", at, -10.0, 0.1)
			view.ring(pos, 4.0, 24.0, 0.3, color_of(id), 2.0)

func _putt_fx(id: int, pos: Vector2, pw: float) -> void:
	Audio.at("golf_putt", to_screen(pos), -6.0 + pw * 5.0 if is_me(id) else -9.0, 0.08)
	view.ring(pos, 8.0, 22.0 + pw * 20.0, 0.22, color_of(id), 2.5)

func _on_sink(id: int, strokes: int, pos: Vector2) -> void:
	_sunk_seen += 1
	if phase == GolfServer.Phase.WARMUP:
		view.sink(id, pos, color_of(id), false)
		Audio.flat("golf_cup", -4.0 if is_me(id) else -10.0)
		if is_me(id):
			hud.big("IN!", UiTheme.TEXT, 1.0)
		return
	_sink_order += 1
	var par := hole.par
	var title := GolfConfig.score_name(strokes, par)
	var good := strokes <= par
	view.sink(id, pos, color_of(id), strokes == 1 or strokes <= par - 1)
	Audio.flat("golf_cup", -1.0 if is_me(id) else -6.0)
	if strokes == 1:
		Audio.flat("golf_ace", -1.0)
	elif strokes <= par - 1:
		Audio.flat("golf_cheer", -4.0 if is_me(id) else -9.0)
	if is_me(id):
		var under := par - strokes
		var col := Color("#ffd24a") if strokes == 1 or under >= 2 else (UiTheme.ACCENT if under == 1 else UiTheme.TEXT)
		# The better the score, the bigger the moment: an ace fills the screen.
		var size := 1.6 if strokes == 1 else (1.35 if under >= 2 else (1.15 if under == 1 else (1.0 if under == 0 else 0.8)))
		hud.big(title + "!" if good else title, col, 3.0 if under >= 1 else 2.2, size)
		hud.sub_big("%d stroke%s  ·  %s in" % [strokes, "" if strokes == 1 else "s", _ordinal(_sink_order)], col)
		view.shake = maxf(view.shake, 1.0 if strokes == 1 else (0.6 if under >= 1 else (0.35 if good else 0.2)))
		if under >= 1:
			# Others still putting: rings round the cup and a light flash, no
			# confetti over their balls (round 5: nothing covers live play).
			var others := false
			for r: Array in rows:
				var st := int(r[3])
				if int(r[0]) != id and st != GolfPhysics.State.SUNK and st != GolfPhysics.State.OUT:
					others = true
			hud.flash(col, (0.9 if strokes == 1 else 0.5) * (0.45 if others else 1.0))
			view.cheer(pos, col, strokes == 1, not others)
	var line := "%s: %s (%d)" % [label_of(id), title.capitalize() if strokes != 1 else "HOLE IN ONE!", strokes]
	hud.feed(line, color_of(id))
	if not is_me(id) and strokes < par:
		hud.shout("%s: %s!" % [label_of(id).to_upper(), "HOLE IN ONE" if strokes == 1 else title.to_upper()], color_of(id))

func _on_out(id: int, score: int, pos: Vector2, timed: bool) -> void:
	view.ring(pos, 6.0, 30.0, 0.4, UiTheme.MUTED, 3.0)
	if is_me(id):
		hud.big("TIME!  +%d" % score if timed else "PICKED UP  ·  %d" % score, UiTheme.ACCENT, 2.0)
		Audio.flat("golf_out", -4.0)
	elif not timed:
		hud.feed("%s picked up (%d)" % [label_of(id), score], UiTheme.MUTED)

static func _ordinal(n: int) -> String:
	if n % 100 in [11, 12, 13]:
		return "%dth" % n
	return "%d%s" % [n, ["th", "st", "nd", "rd", "th", "th", "th", "th", "th", "th"][n % 10]]

func _record_round() -> void:
	if results.is_empty():
		return
	_report_ladder()
	for r: Array in results:
		if int(r[0]) == Net.local_id:
			if plan.is_generated():
				# Courses change every match: the record is the best score against par.
				var gkey := "gen" + ("_quick" if plan.quick else "")
				if GolfConfig.record(gkey, int(r[5]) + 1000):
					hud.feed("New best round against par: %s" % GolfConfig.to_par_text(int(r[5])), Color("#ffd24a"))
			else:
				var key := plan.course + ("_quick" if plan.quick else "")
				if GolfConfig.record(key, int(r[4])):
					hud.feed("New best round on this course: %d" % int(r[4]), Color("#ffd24a"))

## A quick game against bots only (this machine hosts, no other humans, no
## couch, no party): how it went moves SkillLadder, once per match.
var _ladder_match := -1

func _report_ladder() -> void:
	if not GolfConfig.quick_play or server == null or Party.active() or not seats.is_empty():
		return
	if server.humans() != 1 or _ladder_match == match_no:
		return
	_ladder_match = match_no
	var best := int(results[0][4])
	var mine := -1
	for r: Array in results:
		if int(r[0]) == Net.local_id:
			mine = int(r[4])
	var won := mine >= 0 and mine <= best  # a tie for first counts
	var before := SkillLadder.quick_skill("golf")
	var after := SkillLadder.report("golf", won)
	print("[golf-ladder] match %d %s: %s -> %s" % [match_no, "won" if won else "lost", ["easy", "normal", "hard"][before], ["easy", "normal", "hard"][after]])
	if after != before:
		hud.feed("Next match: %s" % SkillLadder.label("golf").to_lower(), Color("#ffd24a"))

func _on_peer_gone(id: int) -> void:
	if server != null:
		server.remove_player(id)

func _on_session_ended(reason: String) -> void:
	Settings.menu_notice = reason
	# From a party, back to the start screen / party view (the party has
	# closed itself by now: ask what it was when the game began).
	get_tree().change_scene_to_file.call_deferred(Party.START if _in_party else MENU)

func leave_game() -> void:
	if Party.leave_game():
		return
	Net.leave()
	Settings.menu_notice = ""
	get_tree().change_scene_to_file.call_deferred(MENU)

func _quit_summary() -> void:
	Settings.quit_after = 0.0
	print("[golf-summary] id %d phase %d hole %d snaps %d events %d sunk_seen %d shots_sent %d roster %d dropped %d fps %d geo_ok %d geo_bad %d course %s seed %d" % [
		Net.local_id, phase, hole_no + 1, _snaps_seen, _events_seen, _sunk_seen, _shots_sent, roster.size(), Net.dropped_messages, Engine.get_frames_per_second(),
		geo_ok, geo_bad, plan.mode, plan.seed])
	if server != null:
		print("[golf-host-summary] " + server.summary())
	if _hands != null:
		var mine: PackedInt32Array = (roster.get(Net.local_id, {}) as Dictionary).get("scores", PackedInt32Array())
		print("[golf-human] %s scores %s to_par %s" % [_hands.summary(), Array(mine), GolfConfig.to_par_text(to_par_of(Net.local_id))])
	for h: GolfHands in _seat_hands:
		var sc: PackedInt32Array = (roster.get(h.seat.id, {}) as Dictionary).get("scores", PackedInt32Array())
		print("[golf-human] %s scores %s to_par %s" % [h.summary(), Array(sc), GolfConfig.to_par_text(to_par_of(h.seat.id))])
	Audio.quit_game()
