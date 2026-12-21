extends Node2D
## The Keepline scene, the same on every peer (scenes/keep.tscn). The host
## runs the round (KeepServer + KeepSim) and draws it live; clients draw the
## host's snapshots a few frames behind (interpolated, so bounces stay
## exact) and play each event when their view reaches its host time. Every
## peer predicts its own ward: it slides at once and reports its position.
##
## The courtyard is turned so P1's keep sits at the bottom: the ward then
## slides left and right. A couch game puts 2-4 players at this machine
## (KeepLocal); everyone sees the whole courtyard on one screen.

const MENU := "res://scenes/keep_menu.tscn"
const STATE_INTERVAL := 1.0 / 30.0
## Clients draw this far behind the newest snapshot.
const INTERP := 0.06
const MUSIC := "keep_loop"
const MARGIN := 14.0

var server: KeepServer
var view: KeepView
var hud: KeepHud
var locals: Array[KeepLocal] = []
## id -> {name, color, bot, wins, seat}
var roster := {}
var seat_ids := PackedInt64Array([0, 0, 0, 0])
var queue_ids := PackedInt64Array()
var variant: int = KeepSim.Variant.CLASSIC
var phase := KeepServer.Phase.WARMUP
var phase_left := 0.0
var round := 0
var best_of := 3
var need := 2
var powerups := true
var last_winner := 0
var round_time := 0.0
var paused := false
var results: Array = []

var _seq := 0
var _state_in := 0.0
var _pred_off := 0.0
var _pred_seat := -1
var _clock_offset := 0.0
var _clock_ready := false
## Client snapshots: [host_time, seats, balls, orb, round_time]
var _snaps: Array = []
## Client events waiting for the view: [time, kind, seat, arg, pos]
var _pending: Array = []
var _rot := 0.0
var _rot_target := 0.0
var _rot_ready := false
var _shake := 0.0
var _elapsed := 0.0
var _snaps_seen := 0
var _events_seen := 0
var _crumbling := false
var _kos_seen := 0
## When the scene opened, and whether the local ward has touched a spark yet
## (the "[keep] first touch" line: time to the first fun).
var _opened_at := 0
var _touched := false

func _ready() -> void:
	Settings.last_game = "keep"
	_opened_at = Time.get_ticks_msec()
	# Test runs: --keep-quick plays as QUICK GAME (ladder bots, the first
	# spark at you); --keep-best-of=1 makes a one-round match (results soon).
	var best_of_arg := 0
	for arg in OS.get_cmdline_user_args():
		if arg == "--keep-quick":
			KeepServer.quick = true
		elif arg.begins_with("--keep-best-of="):
			best_of_arg = arg.get_slice("=", 1).to_int()
	if not Net.active():
		Net.host_lan(Settings.port)
	if Net.is_host():
		server = KeepServer.new(self)
		if best_of_arg > 0:
			server.best_of = best_of_arg
		Lan.game_tag = "keep"
		Lan.game_map = "best of %d" % server.best_of
	_make_locals()
	view = KeepView.new()
	view.keep = self
	add_child(view)
	hud = KeepHud.new()
	hud.keep = self
	add_child(hud)
	Audio.play_music(MUSIC)
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	Net.message.connect(_on_message)
	Net.session_ended.connect(_on_session_ended)
	Net.peer_gone.connect(_on_peer_gone)
	if server != null:
		var names := PackedStringArray()
		for i in range(1, locals.size()):
			names.append("Player %d" % (i + 1))
		var ids: Array = server.add_local(Net.local_id, Settings.player_name, names)
		for i in range(ids.size()):
			locals[i].id = int(ids[i])
		locals.resize(ids.size())
		_on_setup(server.setup())
	get_viewport().size_changed.connect(_place_view)
	Net.set_dispatch(true)
	print("[keep] %s (%d local player%s)" % ["hosting" if Net.is_host() else "joined", locals.size(), "" if locals.size() == 1 else "s"])

func _make_locals() -> void:
	locals.clear()
	var devices := Settings.couch_devices
	if Net.is_host() and devices.size() >= 2:
		for i in range(mini(devices.size(), 4)):
			locals.append(KeepLocal.new(i, devices[i]))
	else:
		locals.append(KeepLocal.new(0, ""))
	locals[0].id = Net.local_id

func is_couch() -> bool:
	return locals.size() > 1

func _exit_tree() -> void:
	Lan.game_tag = ""
	Lan.game_map = ""
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Net.set_dispatch(false)
	Settings.couch_devices = PackedStringArray()
	Settings.save()

# --- Roster helpers --------------------------------------------------------------------

func seat_color(seat: int) -> Color:
	if seat < 0 or seat >= 4:
		return KeepView.SPARK
	var id := seat_ids[seat]
	var info: Dictionary = roster.get(id, {})
	if info.is_empty():
		return Color("#8e97a8")
	return Player.COLORS[clampi(int(info.color), 0, Player.COLORS.size() - 1)]

func seat_name(seat: int) -> String:
	if seat < 0 or seat >= 4:
		return ""
	var info: Dictionary = roster.get(seat_ids[seat], {})
	return str(info.get("name", ""))

## "YOU" for the one local player (a couch keeps real names), else the name.
func display_name(id: int) -> String:
	if locals.size() == 1 and locals[0].id == id:
		return "YOU"
	return str(roster.get(id, {}).get("name", ""))

## The solo local player's id, or 0 (none, or a couch).
func solo_id() -> int:
	return locals[0].id if locals.size() == 1 else 0

## Where the solo player's keep fell this round: keeps still standing at
## that moment (2: the last to fall), or 0.
var my_fell_with := 0
var _falls := 0
## A newcomer who hasn't caught a spark gets a big hint at their keep at
## CATCH_HINT_AT into the first two rounds, then every CATCH_HINT_EVERY
## while their keep stands, until they catch one.
var _caught_once := false
var _hint_at := CATCH_HINT_AT
const CATCH_HINT_AT := 4.0
const CATCH_HINT_EVERY := 12.0

func local_seat(lv: KeepLocal) -> int:
	var info: Dictionary = roster.get(lv.id, {})
	return int(info.get("seat", -1))

func is_local_seat(seat: int) -> bool:
	for lv: KeepLocal in locals:
		if lv.seat == seat and seat >= 0:
			return true
	return false

## The seat P1's view is turned to (seat 0 when watching).
func home_seat() -> int:
	return locals[0].seat if locals[0].seat >= 0 else 0

# --- View --------------------------------------------------------------------------------

## Turn that puts `seat`'s corner at the bottom of the screen.
static func rot_for(seat: int) -> float:
	var half := Vector2(KeepSim.SIZE, KeepSim.SIZE) * 0.5
	var d := KeepSim.corner(seat) - half
	return PI * 0.5 - d.angle()

## A world point as drawn with the view turned by `rot` (unscaled, centred
## on the courtyard's middle): which way is "right" on screen.
static func screen_of(rot: float, p: Vector2) -> Vector2:
	return (p - Vector2(KeepSim.SIZE, KeepSim.SIZE) * 0.5).rotated(rot)

func view_scale() -> float:
	var sz := get_viewport().get_visible_rect().size
	var diag := KeepSim.SIZE * sqrt(2.0) + 60.0
	return minf((sz.y - MARGIN * 2.0) / diag, (sz.x - 560.0) / diag)

func _place_view() -> void:
	var sz := get_viewport().get_visible_rect().size
	var k := view_scale()
	var center := sz * 0.5
	if _shake > 0.0:
		center += Vector2(randf_range(-1, 1), randf_range(-1, 1)) * _shake * 14.0 * Settings.shake_strength
	var half := Vector2(KeepSim.SIZE, KeepSim.SIZE) * 0.5
	view.transform = Transform2D(_rot, Vector2(k, k), 0.0, center) * Transform2D(0.0, -half)

## World point -> screen point.
func to_screen(p: Vector2) -> Vector2:
	return view.transform * p

# --- Simulation and input ------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_elapsed += delta
	if Settings.quit_after > 0.0 and _elapsed >= Settings.quit_after:
		_quit_summary()
		return
	for lv: KeepLocal in locals:
		lv.seat = local_seat(lv)
	if server != null:
		for lv: KeepLocal in locals:
			if lv.seat < 0:
				continue
			var s := server.sim.seats[lv.seat]
			var inp := _input_of(lv)
			s.move = inp.x
			s.hold = inp.y > 0.5
		server.tick(delta)
	else:
		_predict(delta)

## [move along the track, catch held]; a --bot run plays by itself.
func _input_of(lv: KeepLocal) -> Vector2:
	if paused or lv.seat < 0 or hud.blocks_input():
		return Vector2.ZERO
	if Settings.bot:
		return _autopilot(lv)
	return Vector2(KeepLocal.track_move(lv.direction(), _rot, lv.seat), 1.0 if lv.catching() else 0.0)

var _auto: KeepBot
var _auto_sim: KeepSim

## --bot test runs: a hard bot plays P1's ward (on a client too, from the
## snapshots it has).
func _autopilot(lv: KeepLocal) -> Vector2:
	var sim: KeepSim = server.sim if server != null else _mirror_sim()
	if _auto == null or _auto.seat != lv.seat:
		_auto = KeepBot.new(lv.seat, 2)
	var s := sim.seats[lv.seat]
	var save := [s.move, s.hold]
	_auto.think(sim, 1.0 / 60.0)
	var out := Vector2(s.move, 1.0 if s.hold else 0.0)
	s.move = save[0]
	s.hold = save[1]
	return out

## A client's KeepSim rebuilt from what it draws (for the --bot autopilot).
func _mirror_sim() -> KeepSim:
	if _auto_sim == null:
		_auto_sim = KeepSim.new(1)
	var sim := _auto_sim
	sim.time = round_time
	sim.running = phase == KeepServer.Phase.PLAY
	for i in range(KeepSim.SEATS):
		var row: Array = view.seats[i] if i < view.seats.size() else [0.0, 0, 0, 1.0, 0.0, 0.0]
		var s := sim.seats[i]
		s.off = _pred_off if i == _pred_seat else float(row[0])
		s.alive = int(row[2]) & KeepServer.S_ALIVE != 0
		s.active = int(row[2]) & KeepServer.S_ACTIVE != 0
		s.wide = 1.0 if int(row[2]) & KeepServer.S_WIDE != 0 else 0.0
		s.catch_cd = float(row[5])
		s.aim = float(row[4])
		s.bricks = int(row[1])
	sim.balls.clear()
	for b: Array in view.balls:
		var ball := KeepSim.Ball.new()
		ball.id = int(b[0])
		ball.pos = b[1]
		ball.vel = b[2]
		ball.held_by = int(b[3])
		ball.last = int(b[4])
		ball.wait = float(b[5])
		ball.pierce = int(b[6]) if b.size() > 6 else 0
		sim.balls.append(ball)
	return sim

## Client: P1's ward slides at once; its position goes to the host.
func _predict(delta: float) -> void:
	var lv := locals[0]
	if lv.seat != _pred_seat:
		_pred_seat = lv.seat
		_pred_off = 0.0
	if lv.seat < 0 or _snaps.is_empty():
		return
	var latest: Array = _snaps[_snaps.size() - 1]
	var row: Array = (latest[1] as Array)[lv.seat]
	var inp := _input_of(lv)
	var holding := false
	for b: Array in latest[2]:
		if int(b[3]) == lv.seat:
			holding = true
	var half := KeepSim.WARD_LEN * float(row[3]) * 0.5 / KeepSim.WARD_R
	var lim := maxf(0.0, PI * 0.25 - half)
	if holding:
		_pred_off = float(row[0])
	else:
		_pred_off += inp.x * KeepSim.WARD_SPEED * delta
	_pred_off = clampf(_pred_off, -lim, lim)
	_state_in -= delta
	if _state_in <= 0.0:
		_state_in += STATE_INTERVAL
		_seq += 1
		Net.send_to_host([Proto.K_STATE, _seq, _pred_off, inp.x, KeepServer.F_HOLD if inp.y > 0.5 else 0], false)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		hud.toggle_pause()
		get_viewport().set_input_as_handled()
		return
	if paused:
		return
	if event.is_action_pressed("ui_accept") and server != null and phase == KeepServer.Phase.WARMUP:
		server.skip_warmup()

func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key != null and key.keycode == KEY_SHIFT and key.location == KEY_LOCATION_RIGHT:
		KeepLocal.right_shift = key.pressed

# --- Messages ----------------------------------------------------------------------------

func _on_message(from: int, msg: Array) -> void:
	var kind: int = msg[0]
	if server != null and kind in Proto.FROM_CLIENT:
		server.handle(from, msg)
		return
	match kind:
		Proto.WELCOME: _on_welcome(msg[3])
		Proto.K_SETUP: _on_setup(msg[1])
		Proto.K_FLOW: _on_flow(int(msg[1]), float(msg[2]))
		Proto.K_SNAP: _on_snap(msg)
		Proto.K_EVENT: _on_event_msg(msg)
		Proto.K_RESULTS:
			results = msg[1]
			hud.show_results(results)
		Proto.LEFT:
			var id := int(msg[1])
			var info: Dictionary = roster.get(id, {})
			if not info.is_empty() and not bool(info.bot):
				hud.feed("%s left" % str(info.name), UiTheme.MUTED)

func _on_welcome(state: Dictionary) -> void:
	_on_setup(state.get("setup", {}))
	phase = int(state.get("phase", 0)) as KeepServer.Phase
	phase_left = float(state.get("left", 0.0))
	Net.send_to_host([Proto.K_LOOK, Settings.color_pref])
	if phase in [KeepServer.Phase.PLAY, KeepServer.Phase.COUNTDOWN] and locals[0].seat < 0:
		hud.banner("Match in progress: you get a keep next round", UiTheme.ACCENT_2)

func _on_setup(s: Dictionary) -> void:
	var had := roster.keys()
	roster.clear()
	for row: Array in s.get("roster", []):
		var id := int(row[0])
		roster[id] = {"name": str(row[1]), "color": int(row[2]), "bot": bool(row[3]), "wins": int(row[4]), "seat": int(row[5])}
		if not had.has(id) and not bool(row[3]) and id != Net.local_id and not had.is_empty():
			hud.feed("%s joined" % str(row[1]), Player.COLORS[clampi(int(row[2]), 0, 7)])
	var seats: PackedInt64Array = s.get("seats", PackedInt64Array([0, 0, 0, 0]))
	if seats.size() == 4:
		seat_ids = seats
	queue_ids = s.get("queue", PackedInt64Array())
	variant = int(s.get("variant", KeepSim.Variant.CLASSIC))
	if view != null:
		view.variant = variant
	round = int(s.get("round", round))
	best_of = int(s.get("best_of", best_of))
	need = int(s.get("need", need))
	powerups = bool(s.get("powerups", powerups))
	last_winner = int(s.get("last_winner", 0))
	for lv: KeepLocal in locals:
		lv.seat = local_seat(lv)
		lv.name = str((roster.get(lv.id, {}) as Dictionary).get("name", ""))
	_rot_target = rot_for(home_seat())
	if not _rot_ready:
		_rot = _rot_target
		_rot_ready = true

func _on_flow(p: int, left: float) -> void:
	var old := phase
	phase = p as KeepServer.Phase
	phase_left = left
	if phase == old:
		return
	match phase:
		KeepServer.Phase.COUNTDOWN:
			_crumbling = false
			my_fell_with = 0
			_falls = 0
			_hint_at = CATCH_HINT_AT
			hud.countdown(left)
		KeepServer.Phase.PLAY:
			hud.go()
		KeepServer.Phase.ROUND_OVER:
			hud.round_over(last_winner)
			var info: Dictionary = roster.get(last_winner, {})
			var mine := false
			for lv: KeepLocal in locals:
				mine = mine or lv.id == last_winner
			Audio.flat("keep_round_win" if mine or (not info.is_empty() and locals.size() > 1) else "keep_round_lose", 0.0 if mine else -3.0)
			if mine and locals.size() == 1:
				Audio.flat("keep_match_win", -6.0)  # a louder cheer on top
				_shake = maxf(_shake, 0.5)
		KeepServer.Phase.WARMUP:
			pass
	hud.phase_changed(old, phase)

func _on_snap(msg: Array) -> void:
	if server != null:
		return  # the host draws its live round
	_snaps_seen += 1
	var host_time := float(msg[2])
	var offset := host_time - Net.now()
	if not _clock_ready:
		_clock_offset = offset
		_clock_ready = true
	else:
		_clock_offset = maxf(offset, _clock_offset - 0.002)
	_snaps.append([host_time, msg[3], msg[4], msg[5], float(msg[6])])
	if _snaps.size() > 40:
		_snaps.pop_front()

func _on_event_msg(msg: Array) -> void:
	_events_seen += 1
	var ev := [float(msg[5]), int(msg[1]), int(msg[2]), int(msg[3]), msg[4]]
	if server != null:
		_play_event(ev)
	else:
		_pending.append(ev)

func render_time() -> float:
	return Net.now() + _clock_offset - INTERP

## Sound, particles and callouts for one KeepSim event.
func _play_event(ev: Array) -> void:
	var kind := int(ev[1])
	var seat := int(ev[2])
	var arg := int(ev[3])
	var pos: Vector2 = ev[4]
	var at := to_screen(pos)
	if not _touched and kind in [KeepSim.Ev.WARD, KeepSim.Ev.CATCH] and is_local_seat(seat):
		_touched = true
		print("[keep] first touch %.1f s after the scene opened" % ((Time.get_ticks_msec() - _opened_at) / 1000.0))
	match kind:
		KeepSim.Ev.WALL:
			Audio.at("keep_wall", at, -10.0, 0.1)
			view.wall_hit(pos)
		KeepSim.Ev.WARD:
			Audio.at("keep_ward", at, -4.0 if is_local_seat(seat) else -7.0, 0.08)
			view.ward_hit(seat, pos)
		KeepSim.Ev.BRICK:
			Audio.at("keep_brick", at, -4.0, 0.12)
			view.brick_broken(seat, arg)
			if is_local_seat(seat):
				_shake = maxf(_shake, 0.25)
		KeepSim.Ev.CRUMBLE:
			Audio.at("keep_crumble", at, -9.0, 0.15)
			view.brick_broken(seat, arg)
			if not _crumbling:
				_crumbling = true
				Audio.flat("keep_rumble", -3.0)
				var anyone := false
				for lv: KeepLocal in locals:
					anyone = anyone or (local_seat(lv) >= 0 and view.alive(local_seat(lv)))
				if round_time < KeepSim.CRUMBLE_AT and not anyone:
					hud.big("THE KEEPS CRUMBLE", UiTheme.ACCENT, 3.0, "everyone's out: fast finish")
				else:
					hud.big("THE KEEPS CRUMBLE", UiTheme.ACCENT)
		KeepSim.Ev.HEART:
			_kos_seen += 1
			Audio.flat("keep_heart", -1.0)
			view.heart_broken(seat)
			_shake = 1.0
			var solo := locals.size() == 1
			var mine := solo and is_local_seat(seat)
			if mine:
				my_fell_with = view.active_count() - _falls
			_falls += 1
			var victim := "YOUR" if mine else seat_name(seat) + "'s"
			if arg >= 0 and arg != seat:
				var by := "YOU" if solo and is_local_seat(arg) else seat_name(arg)
				hud.feed("%s broke %s keep" % [by, victim], seat_color(arg))
			else:
				hud.feed("%s keep fell" % victim, seat_color(seat))
			if is_local_seat(seat):
				hud.big_at(seat, "KEEP FALLEN", UiTheme.ACCENT)
			elif is_local_seat(arg):
				hud.big_at(arg, "KEEP BROKEN!", UiTheme.ACCENT_2)
		KeepSim.Ev.CATCH:
			Audio.at("keep_catch", at, -3.0)
			if is_local_seat(seat):
				_caught_once = true
		KeepSim.Ev.RELEASE:
			Audio.at("keep_release", at, -2.0)
			view.ring(pos, 8.0, 260.0, 0.3, seat_color(seat), 4.0)
			if is_local_seat(seat):
				_shake = maxf(_shake, 0.2)  # your power shot kicks
		KeepSim.Ev.LAUNCH:
			Audio.flat("keep_launch", -7.0)
			view.ring(pos, 10.0, 300.0, 0.4, KeepView.SPARK, 3.0)
		KeepSim.Ev.MULTI:
			Audio.flat("keep_multi", -3.0)
			hud.big("%s SPARK!" % ["", "", "SECOND", "THIRD", "FOURTH"][clampi(arg, 0, 4)], UiTheme.ACCENT_2)
		KeepSim.Ev.HOT:
			Audio.flat("keep_hot", -3.0)
			hud.big("SPARKS BURN HOT", KeepView.HOT, 3.2, "every spark now smashes through a brick")
		KeepSim.Ev.SHRINK:
			Audio.flat("keep_rumble", -6.0)
			hud.big("WARDS SHRINK", UiTheme.TEXT, 3.2, "every ward gets shorter from now on")
		KeepSim.Ev.ORB:
			if arg >= 0:
				Audio.flat("keep_orb", -8.0)
				view.ring(pos, 6.0, 120.0, 0.5, KeepView.ORB_COLORS[arg % KeepView.ORB_COLORS.size()], 3.0)
		KeepSim.Ev.POWER:
			Audio.flat("keep_power", -3.0)
			var pcol: Color = KeepView.ORB_COLORS[arg % KeepView.ORB_COLORS.size()]
			view.burst(pos, 24, 320.0, 0.6, 4.0, pcol)
			view.ring(pos, 14.0, 260.0, 0.45, pcol, 4.0)
			# Named at the keep that got it (bigger when it is yours), not in
			# the corner feed.
			hud.big_at(seat, KeepSim.POWER_NAMES[arg % KeepSim.POWER_NAMES.size()], pcol, 1.8, 30 if is_local_seat(seat) else 20)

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

# --- Per frame ------------------------------------------------------------------------------

func _process(delta: float) -> void:
	if phase in [KeepServer.Phase.WARMUP, KeepServer.Phase.COUNTDOWN, KeepServer.Phase.ROUND_OVER, KeepServer.Phase.RESULTS]:
		phase_left = maxf(0.0, phase_left - delta)
	_shake = maxf(0.0, _shake - delta * 2.5)
	_rot = lerp_angle(_rot, _rot_target, minf(1.0, delta * 4.0))
	_place_view()
	if not _caught_once and phase == KeepServer.Phase.PLAY and locals.size() == 1 and self.round <= 2 and round_time > _hint_at:
		_hint_at = round_time + CATCH_HINT_EVERY
		var s := local_seat(locals[0])
		if s >= 0 and view.alive(s):
			hud.big_at(s, "HOLD %s TO CATCH" % ("A" if Pad.using_pad else "SPACE"), UiTheme.ACCENT_2, 3.5, 28)
	if server != null:
		var rows := server.view_rows()
		view.seats = rows[0]
		view.balls = rows[1]
		view.orb = rows[2]
		view.variant = server.sim.variant
		round_time = server.sim.time
	else:
		_interpolate()
		var now := render_time()
		while not _pending.is_empty() and float(_pending[0][0]) <= now:
			_play_event(_pending.pop_front())
		if _pending.size() > 200:
			for ev: Array in _pending:
				_play_event(ev)
			_pending.clear()
	view.round_time = round_time

## Client: the round as it was INTERP ago, between the two snapshots around
## that time (own ward from the prediction).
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
	var seats: Array = []
	var sa: Array = a[1]
	var sb: Array = b[1]
	for i in range(mini(sa.size(), sb.size())):
		var row: Array = (sa[i] as Array).duplicate()
		row[0] = lerpf(float(sa[i][0]), float(sb[i][0]), f)
		if i == _pred_seat and _pred_seat >= 0:
			row[0] = _pred_off
		seats.append(row)
	var by_id := {}
	for bb: Array in b[2]:
		by_id[int(bb[0])] = bb
	var balls: Array = []
	for ba: Array in a[2]:
		var row: Array = ba.duplicate()
		var nb: Array = by_id.get(int(ba[0]), [])
		if not nb.is_empty() and (nb[1] as Vector2).distance_to(ba[1]) < 160.0:
			row[1] = (ba[1] as Vector2).lerp(nb[1], f)
		elif span <= 0.0001 and float(ba[5]) <= 0.0 and int(ba[3]) < 0:
			# Past the newest snapshot: carry on a little.
			row[1] = (ba[1] as Vector2) + (ba[2] as Vector2) * clampf(t - float(a[0]), 0.0, 0.08)
		balls.append(row)
	view.seats = seats
	view.balls = balls
	view.orb = a[3]
	round_time = lerpf(float(a[4]), float(b[4]), f)

func _quit_summary() -> void:
	Settings.quit_after = 0.0
	print("[keep-summary] id %d seat %d phase %d round %d snaps %d events %d kos_seen %d roster %d dropped %d fps %d" % [
		Net.local_id, locals[0].seat, phase, round, _snaps_seen, _events_seen, _kos_seen, roster.size(), Net.dropped_messages, Engine.get_frames_per_second()])
	if server != null:
		print("[keep-host-summary] " + server.summary())
	Audio.quit_game()
