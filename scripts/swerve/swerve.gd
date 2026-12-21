extends Node2D
## The Swerveline scene, the same on every peer (scenes/swerve.tscn). The
## host's SwerveServer steps the round; every peer draws it from the host's
## messages: SW_SETUP builds the arena, SW_TRAIL adds trail points, SW_SNAP
## moves the heads, SW_EVENT brings crashes, orbs and callouts. The host's
## view draws its own sim directly; a client draws a mirror (SwerveSim built
## from the messages) and predicts its own head from its inputs, replaying
## the ones the host has not used yet on every snapshot (Edgeline's scheme).
##
## Steering: A / D, ← / →, a pad's stick, d-pad or shoulders. A couch match
## gives each of 2-4 players at this machine a key pair or pad of their own.
## At a round's end the final crash plays again in slow motion.

const MENU := "res://scenes/swerve_menu.tscn"
const MUSIC := "sw_loop"
const SEND_REPEAT := 4
const HISTORY_KEEP := 240
const REPLAY_BEFORE := 72
const REPLAY_AFTER := 18
const REPLAY_SPEED := 0.55
const PANEL_W := SwerveHud.PANEL_W

var server: SwerveServer
var view: SwerveView
var hud: SwerveHud
var cam: Camera2D
var mirror := SwerveSim.new()
var locals: Array[SwerveLocal] = []
## id -> {name, color, bot, score, wins, in_round, guest}
var roster := {}
var slot_ids := PackedInt64Array()
var setup := {}
var phase := SwerveServer.Phase.WARMUP
var phase_left := 0.0
var round := 0
var target := 30
var paused := false
var last_winner := -1
var round_rows: Array = []
var results: Array = []
var alive_at_start := 0

# Prediction of this machine's head (clients).
var _seq := 0
var _inputs := {}
var _pred_pos := Vector2.ZERO
var _pred_ang := 0.0
var _pred_ok := false
var _offset := Vector2.ZERO
var _my_row: Array = []
# Remote heads (clients): slot -> [row, received at].
var _rows := {}
## Snapshot history: [tick, {slot: [pos, ang, alive, flags]}].
var _hist: Array = []
var _last_crash := [-1, Vector2.ZERO, -1]   # tick, pos, slot
## The round's last cut-off (tick, pos, victim, cutter): the replay shows it.
var _last_cut := [-1, Vector2.ZERO, -1, -1]
var _replay_t := -1.0
var _replay_from := 0
var _replay_to := 0
var _replay_fx := false
# Camera.
var _shake := 0.0
var _zoom := 1.0
var _focus := Vector2.ZERO
## Replay: the crash-to-survivor offset the shot must hold (zero: just the crash).
var _focus_span := Vector2.ZERO
var _focus_zoom := 1.0
# Test drivers.
var _human: SwerveHuman
var _human_keys := {}
var _auto: SwerveBot
var _elapsed := 0.0
var _round_t0 := 0.0
var _first_crash_seen := false
var _played := false
var _shots_taken := {}
var _stats := {"snaps": 0, "pieces": 0, "points": 0, "corrections": 0, "err_sum": 0.0, "err_max": 0.0, "events": 0,
	"rounds": 0, "results": 0, "replays": 0, "crashes_seen": 0, "hash_ok": 0, "hash_bad": 0, "first_crash": 0.0, "my_crashes": 0, "my_points": 0, "cuts": 0, "my_cuts": 0}

func _ready() -> void:
	SwerveConfig.ensure()
	Settings.last_game = "swerve"
	if not Net.active():
		Net.host_lan(Settings.port)
	_make_locals()
	view = SwerveView.new()
	add_child(view)
	cam = Camera2D.new()
	add_child(cam)
	cam.make_current()
	hud = SwerveHud.new()
	hud.game = self
	add_child(hud)
	PartyExitBar.attach(self, func() -> bool: return phase == SwerveServer.Phase.MATCH_END)
	Audio.play_music(MUSIC if ResourceLoader.exists("res://assets/music/sw_loop.wav") else "arc_loop")
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	Net.message.connect(_on_message)
	Net.session_ended.connect(_on_session_ended)
	Net.peer_gone.connect(_on_peer_gone)
	if Net.is_host():
		server = SwerveServer.new(self)
		var names := PackedStringArray()
		for i in range(1, locals.size()):
			names.append("Player %d" % (i + 1))
		var ids: Array = server.add_local(Net.local_id, Settings.player_name, names)
		for i in range(ids.size()):
			locals[i + 1].id = int(ids[i])
		_on_roster(server.roster_rows())
		_set_lan(true)
		# Something to look at before the first round: the warm-up arena.
		mirror.mirror_start(server.arena, 0)
		view.set_sim(mirror)
	else:
		var w: Dictionary = Net.welcome_state
		_on_welcome(w)
	var human := SwerveConfig.human
	if human != "" and server != null:
		var parts := human.split(":")
		_human = SwerveHuman.new(parts[0], parts[1] if parts.size() > 1 else "keys", randi())
		print("[swerve] a %s model plays on %s" % [_human.profile, _human.device])
	Net.set_dispatch(true)
	print("[swerve] %s (%d at this machine)" % ["hosting" if Net.is_host() else "joined", locals.size()])

func _make_locals() -> void:
	locals.clear()
	var devs := Settings.couch_devices
	if Net.is_host() and devs.size() >= 2:
		for i in range(mini(devs.size(), 4)):
			locals.append(SwerveLocal.new(i, devs[i]))
	else:
		locals.append(SwerveLocal.new(0, ""))
	locals[0].id = Net.local_id

func _exit_tree() -> void:
	if server != null:
		server.shutdown()
	_set_lan(false)
	_release_human_keys()
	SwerveLocal.test_pad = {}
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Net.set_dispatch(false)

func _set_lan(on: bool) -> void:
	if not Net.is_host() and on:
		return
	Lan.game_tag = "swerve" if on else ""
	Lan.game_map = ("first to %d · win by 2" % target) if on else ""

# --- Who is who ------------------------------------------------------------------------------

func is_couch() -> bool:
	return locals.size() > 1

func is_local_id(id: int) -> bool:
	for lv in locals:
		if lv.id == id:
			return true
	return false

## Your own head says YOU when you play alone here (a couch keeps names).
func is_you(id: int) -> bool:
	return not is_couch() and id == Net.local_id

func name_of(id: int) -> String:
	if is_you(id):
		return "YOU"
	if is_couch() and is_local_id(id):
		return "P%d" % (_local_index(id) + 1)
	return str((roster.get(id, {}) as Dictionary).get("name", "?"))

func slot_of(id: int) -> int:
	for i in range(slot_ids.size()):
		if int(slot_ids[i]) == id:
			return i
	return -1

func id_at(slot: int) -> int:
	return int(slot_ids[slot]) if slot >= 0 and slot < slot_ids.size() else 0

func color_of_id(id: int) -> Color:
	var info: Dictionary = roster.get(id, {})
	if info.is_empty():
		return Color("#9aa3b2")
	return SwerveView.PALETTE[clampi(int(info.color), 0, SwerveView.PALETTE.size() - 1)]

func local_slots() -> Array:
	var out: Array = []
	for lv in locals:
		var s := slot_of(lv.id)
		if s >= 0:
			out.append(s)
	return out

func my_slot() -> int:
	return slot_of(Net.local_id)

func watching() -> bool:
	return phase in [SwerveServer.Phase.COUNTDOWN, SwerveServer.Phase.PLAY] and local_slots().is_empty()

func draw_sim() -> SwerveSim:
	return view.sim

func to_screen(world: Vector2) -> Vector2:
	return view.get_global_transform_with_canvas() * world

# --- Per tick ----------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_elapsed += delta
	if Settings.quit_after > 0.0 and _elapsed >= Settings.quit_after:
		_quit_summary()
		return
	_steer()
	if server != null:
		server.tick_once()
		for i in range(server.fast_forward()):
			server.tick_once()

## Only bots still going, and the host is running the round fast.
func fast_forwarding() -> bool:
	if phase != SwerveServer.Phase.PLAY:
		return false
	if server != null:
		return server.bots_only_for > SwerveServer.FF_AFTER
	# A client works it out from the roster: nobody but bots still going.
	var sim := view.sim if view != null else null
	if sim == null:
		return false
	for id: int in roster:
		if bool((roster[id] as Dictionary).get("bot", false)):
			continue
		var slot := slot_of(id)
		var h := sim.head(slot) if slot >= 0 else null
		if h != null and (h.alive or h.spirit):
			return false
	return true

func _steer() -> void:
	var playing := phase == SwerveServer.Phase.PLAY or phase == SwerveServer.Phase.COUNTDOWN
	var turns := {}
	for lv in locals:
		var v := 0.0 if paused or hud.blocks_input() else lv.turn()
		turns[lv.id] = v
	if _human != null and server != null and (lv0_alive() or lv0_spirit()):
		_drive_human()
		turns[locals[0].id] = locals[0].turn()
	elif Settings.bot and playing:
		turns[locals[0].id] = _autopilot()
	if server != null:
		for id: int in turns:
			server.set_local_turn(id, float(turns[id]))
		return
	# Client: send this tick's turn (with the last few) and predict.
	var v := float(turns.get(Net.local_id, 0.0))
	_seq += 1
	_inputs[_seq] = v
	_inputs.erase(_seq - 120)
	var arr := PackedFloat32Array()
	for s in range(_seq - SEND_REPEAT + 1, _seq + 1):
		if _inputs.has(s):
			arr.append(float(_inputs[s]))
	Net.send_to_host([Proto.SW_INPUT, _seq, arr], false)
	if phase == SwerveServer.Phase.PLAY and _pred_ok:
		_predict_step(v)

## This machine's (first) player is in the round and still steering.
func lv0_alive() -> bool:
	var sim := view.sim if view != null else null
	if sim == null or phase != SwerveServer.Phase.PLAY:
		return false
	for slot: int in local_slots():
		var h := sim.head(slot)
		if h != null and h.alive:
			return true
	return false

## This machine's first player is steering a spirit.
func lv0_spirit() -> bool:
	var sim := view.sim if view != null else null
	if sim == null or phase != SwerveServer.Phase.PLAY or local_slots().is_empty():
		return false
	var h := sim.head(local_slots()[0])
	return h != null and h.spirit

## --bot runs: a hard bot steers this machine's player.
func _autopilot() -> float:
	if _auto == null:
		_auto = SwerveBot.new(2, randi())
	var sim := server.sim if server != null else mirror
	var h := sim.head(my_slot())
	if h != null and h.spirit and phase == SwerveServer.Phase.PLAY:
		return _auto.spirit_think(sim, h, SwerveSim.DT)
	if h == null or not h.alive or phase != SwerveServer.Phase.PLAY:
		return 0.0
	if server == null and _pred_ok:
		# Plan from where this client thinks it is.
		var save_p := h.pos
		var save_a := h.ang
		h.pos = _pred_pos
		h.ang = _pred_ang
		var v := _auto.think(sim, h, SwerveSim.DT)
		h.pos = save_p
		h.ang = save_a
		return v
	return _auto.think(sim, h, SwerveSim.DT)

## The human model presses real keys (or moves the test pad's stick).
func _drive_human() -> void:
	var h := server.sim.head(my_slot())
	var v := _human.control(server.sim, h, SwerveSim.DT)
	if _human.device == "pad":
		SwerveLocal.test_pad = {"lx": _human.stick}
		return
	_set_key(KEY_A, v < -0.5)
	_set_key(KEY_D, v > 0.5)

func _set_key(k: int, down: bool) -> void:
	if bool(_human_keys.get(k, false)) == down:
		return
	_human_keys[k] = down
	var e := InputEventKey.new()
	e.physical_keycode = k
	e.keycode = k
	e.pressed = down
	Input.parse_input_event(e)

func _release_human_keys() -> void:
	for k: int in _human_keys.keys():
		if bool(_human_keys[k]):
			_set_key(k, false)

## The own head (or its spirit) one tick on.
static func steering_flags(flags: int) -> bool:
	return flags & (SwerveServer.F_ALIVE | SwerveServer.F_SPIRIT) != 0

func _predict_step(v: float) -> void:
	if _my_row.is_empty() or not steering_flags(int(_my_row[6])):
		return
	var flags := int(_my_row[6])
	var tv := -v if flags & SwerveServer.F_REVERSE != 0 else v
	_pred_ang = wrapf(_pred_ang + tv * SwerveSim.TURN * SwerveSim.DT, -PI, PI)
	var dir := Vector2.from_angle(_pred_ang)
	_pred_pos += dir * float(_my_row[3]) * SwerveSim.DT
	var wraps := flags & (SwerveServer.F_WRAP | SwerveServer.F_SPIRIT) != 0
	if wraps and mirror.arena != null and not mirror.arena.inside(_pred_pos):
		_pred_pos = mirror._wrap_point(_pred_pos, dir)

## Near misses waiting to be called: [slot, pos, when].
var _shaves: Array = []

func _call_shaves() -> void:
	while not _shaves.is_empty() and float((_shaves[0] as Array)[2]) <= _elapsed:
		var sh: Array = _shaves.pop_front()
		var nh: SwerveSim.Head = view.sim.head(int(sh[0])) if view != null and view.sim != null else null
		if nh != null and nh.alive and phase == SwerveServer.Phase.PLAY:
			hud.pop_at(nh.pos, "CLOSE SHAVE!", Color("#ffd24a"))

func _process(delta: float) -> void:
	_call_shaves()
	if server != null and phase == SwerveServer.Phase.WARMUP:
		target = server.planned_target()
	if phase in [SwerveServer.Phase.WARMUP, SwerveServer.Phase.COUNTDOWN, SwerveServer.Phase.ROUND_END, SwerveServer.Phase.MATCH_END]:
		phase_left = maxf(0.0, phase_left - delta)
	_shake = maxf(0.0, _shake - delta * 2.2)
	_offset = _offset.lerp(Vector2.ZERO, minf(1.0, delta * 10.0))
	_update_heads()
	_update_replay(delta)
	# Full strength for the whole countdown (from its first frame); they fade after GO.
	view.markers = 1.0 if phase == SwerveServer.Phase.COUNTDOWN else maxf(0.0, view.markers - delta * 1.6)
	_update_camera(delta)

## Heads to draw now: the host's own sim as is; on a client the own head
## where it is predicted, the rest a moment ahead of their last snapshot.
func _update_heads() -> void:
	view.tips.clear()
	if _replay_t >= 0.0:
		return
	view.heads_override.clear()
	var sim := view.sim
	if sim == null:
		return
	if server == null:
		var now := Time.get_ticks_msec() / 1000.0
		for slot: int in _rows:
			var pair: Array = _rows[slot]
			var row: Array = pair[0]
			var alive := int(row[6]) & SwerveServer.F_ALIVE != 0
			var pos: Vector2 = row[1]
			var ang := float(row[2])
			if slot == my_slot() and _pred_ok and steering_flags(int(row[6])):
				pos = _pred_pos + _offset
				ang = _pred_ang
			elif steering_flags(int(row[6])) and phase == SwerveServer.Phase.PLAY:
				var dt := minf(now - float(pair[1]), 0.12)
				var tv := float(row[4])
				ang += tv * SwerveSim.TURN * dt
				pos += Vector2.from_angle(ang) * float(row[3]) * dt
			view.heads_override[slot] = [pos, ang, alive, int(row[6])]
	# The bit of trail from the last point the host sent to the head.
	for h in sim.heads:
		if not h.alive or h.in_gap() or h.fx.has(SwerveSim.Orb.GHOST) or phase != SwerveServer.Phase.PLAY:
			continue
		var last := _last_point(sim, h.slot)
		if last.x == INF:
			continue
		var hp: Vector2 = h.pos
		if view.heads_override.has(h.slot):
			hp = (view.heads_override[h.slot] as Array)[0]
		if hp.distance_to(last) < 60.0:
			view.tips[h.slot] = PackedVector2Array([last, hp])

func _last_point(sim: SwerveSim, slot: int) -> Vector2:
	var best: SwerveSim.Stroke = null
	for i in range(sim.strokes.size() - 1, maxi(-1, sim.strokes.size() - 40), -1):
		var s := sim.strokes[i]
		if s.slot == slot:
			best = s
			break
	if best == null or best.closed or best.pts.is_empty():
		return Vector2(INF, INF)
	return best.pts[best.pts.size() - 1]

# --- Camera --------------------------------------------------------------------------------------

func _vp() -> Vector2:
	return get_viewport().get_visible_rect().size

func _update_camera(delta: float) -> void:
	var sim := view.sim
	if sim == null or sim.arena == null:
		return
	var vp := _vp()
	var a := sim.arena.size
	# The arena fills the play rect: the HUD lives in the column to the right
	# and the strip below, never over the arena.
	var play := SwerveHud.play_rect(vp)
	var z := minf(play.size.x / a.x, play.size.y / a.y)
	var center := a * 0.5 + (vp * 0.5 - play.get_center()) / z
	var want_z := z
	var want := center
	if _replay_t >= 0.0:
		# The replay's open screen: under its title, above the round card.
		var open := SwerveHud.replay_rect(vp)
		var need := _focus_span.abs() + Vector2(220.0, 180.0)
		want_z = minf(z * 1.7, minf(open.size.x / need.x, open.size.y / need.y))
		want_z = maxf(want_z, z * 0.8)
		# The crash (and the cutter) in the middle of that open screen.
		want = _focus + (vp * 0.5 - open.get_center()) / want_z
		var half := vp / (2.0 * want_z)
		# Keep the arena on screen where it can, but never so far that the
		# moment slides under the title or the card.
		var slack := 150.0 / want_z
		if a.x > half.x * 2.0:
			want.x = clampf(want.x, half.x - 40.0 - slack, a.x - half.x + 40.0 + SwerveHud.PANEL_W / want_z)
		if a.y > half.y * 2.0:
			want.y = clampf(want.y, half.y - 40.0 - slack, a.y - half.y + 40.0 + slack)
		# The span's box must sit inside the open rect: that wins.
		var box := Rect2(_focus - _focus_span.abs() * 0.5, _focus_span.abs()).grow(50.0)
		var lo := box.end - (open.end - vp * 0.5) / want_z
		var hi := box.position - (open.position - vp * 0.5) / want_z
		want.x = clampf(want.x, minf(lo.x, hi.x), maxf(lo.x, hi.x))
		want.y = clampf(want.y, minf(lo.y, hi.y), maxf(lo.y, hi.y))
	var k := minf(1.0, delta * 4.0)
	_zoom = lerpf(_zoom if _zoom > 0.01 else z, want_z, k)
	_focus_zoom = _zoom
	cam.position = cam.position.lerp(want, k) if cam.position != Vector2.ZERO else want
	cam.zoom = Vector2(_zoom, _zoom)
	if _shake > 0.0:
		cam.offset = Vector2(randf_range(-1, 1), randf_range(-1, 1)) * _shake * _shake * 18.0 * Settings.shake_strength / _zoom
	else:
		cam.offset = Vector2.ZERO

func shake(amount: float) -> void:
	_shake = clampf(maxf(_shake, amount), 0.0, 1.2)

# --- Replay ----------------------------------------------------------------------------------

func _start_replay() -> void:
	# A cut-off is the moment worth seeing again; else the final crash.
	var title := "REPLAY  ·  THE FINAL CRASH"
	if int(_last_cut[0]) >= 0:
		_last_crash = [_last_cut[0], _last_cut[1], _last_cut[2]]
		var cn := name_of(id_at(int(_last_cut[3]))).to_upper()
		var vn := name_of(id_at(int(_last_cut[2]))).to_upper()
		title = ("REPLAY  ·  %s CUT YOU OFF" % cn) if vn == "YOU" else "REPLAY  ·  %s CUT OFF %s" % [cn, vn]
	var t := int(_last_crash[0])
	if t < 0 or _hist.size() < 4 or view.sim == null:
		return
	hud.replay_title = title
	# The live beams are old news: the replay draws its own at the cut tick.
	view.cut_links.clear()
	_replay_from = maxi(int(_hist[0][0]), t - REPLAY_BEFORE)
	_replay_to = t + REPLAY_AFTER
	_replay_t = float(_replay_from)
	_replay_fx = false
	_focus = _last_crash[1]
	# Frame the survivor (or the cutter) too, when near enough to share the shot.
	_focus_span = Vector2.ZERO
	var cutter := int(_last_cut[3]) if int(_last_cut[0]) >= 0 else -1
	for h in view.sim.heads:
		if (h.alive and cutter < 0) or h.slot == cutter:
			var d: Vector2 = h.pos - _focus
			if d.length() < 520.0:
				_focus_span = d
				_focus += d * 0.5
			break
	_stats.replays += 1
	hud.replay(true)
	Audio.flat("sw_replay", -6.0)

func _stop_replay() -> void:
	if _replay_t < 0.0:
		return
	_replay_t = -1.0
	view.cutoff = -1
	view.heads_override.clear()
	view.trails_changed()
	hud.replay(false)

func _update_replay(delta: float) -> void:
	if _replay_t < 0.0:
		return
	_replay_t += delta * 60.0 * REPLAY_SPEED
	if _replay_t >= _replay_to or phase != SwerveServer.Phase.ROUND_END:
		_stop_replay()
		return
	var tk := int(_replay_t)
	view.cutoff = tk
	view.trails_changed()
	# Heads where the snapshots had them (between the two nearest).
	var a: Array = []
	var b: Array = []
	for e: Array in _hist:
		if int(e[0]) <= tk:
			a = e
		else:
			b = e
			break
	if a.is_empty():
		return
	view.heads_override.clear()
	var f := 0.0 if b.is_empty() else clampf((_replay_t - float(a[0])) / maxf(1.0, float(b[0]) - float(a[0])), 0.0, 1.0)
	var ra: Dictionary = a[1]
	var rb: Dictionary = b[1] if not b.is_empty() else ra
	for slot: int in ra:
		var x: Array = ra[slot]
		var y: Array = rb.get(slot, x)
		var pos: Vector2 = x[0]
		if bool(y[2]) and (y[0] as Vector2).distance_to(pos) < 40.0:
			pos = pos.lerp(y[0], f)
		view.heads_override[slot] = [pos, float(x[1]), bool(x[2]), int(x[3])]
	if not _replay_fx and tk >= int(_last_crash[0]):
		_replay_fx = true
		var slot := int(_last_crash[2])
		view.crash_fx(_last_crash[1], view.color_of(slot), 1.3)
		var cutter := int(_last_cut[3]) if int(_last_cut[0]) == int(_last_crash[0]) else -1
		if cutter >= 0 and view.heads_override.has(cutter):
			view.cut_fx(cutter, (view.heads_override[cutter] as Array)[0], _last_crash[1], view.color_of(cutter))
		Audio.flat("sw_crash", -2.0, 0.05, 0.8)
		shake(0.6)
		_shot("replay", 0.45)

# --- Messages ----------------------------------------------------------------------------------

func _on_message(from: int, msg: Array) -> void:
	var kind: int = msg[0]
	if server != null and kind in Proto.FROM_CLIENT:
		server.handle(from, msg)
		return
	match kind:
		Proto.WELCOME: pass
		Proto.SW_SETUP: _on_setup(msg[1])
		Proto.SW_FLOW: _on_flow(int(msg[1]), float(msg[2]))
		Proto.SW_SNAP: _on_snap(int(msg[1]), msg[2])
		Proto.SW_TRAIL: _on_trail(msg[2])
		Proto.SW_EVENT: _on_event(int(msg[1]), int(msg[2]), int(msg[3]), msg[4], int(msg[5]))
		Proto.SW_ROSTER: _on_roster(msg[1])
		Proto.SW_ROUND: _on_round(msg[1], int(msg[2]), bool(msg[3]))
		Proto.SW_RESULTS: _on_results(msg[1])
		Proto.LEFT:
			var info: Dictionary = roster.get(int(msg[1]), {})
			if not info.is_empty() and not bool(info.bot):
				hud.feed("%s left" % str(info.name), UiTheme.MUTED)

func _on_welcome(w: Dictionary) -> void:
	Net.send_to_host([Proto.SW_LOOK, Settings.color_pref])
	_on_roster(w.get("roster", []))
	var s: Dictionary = w.get("setup", {})
	if not s.is_empty():
		_on_setup(s)
	_on_flow(int(w.get("phase", 0)), float(w.get("left", 0.0)))
	if phase in [SwerveServer.Phase.COUNTDOWN, SwerveServer.Phase.PLAY, SwerveServer.Phase.ROUND_END]:
		hud.banner("A round is on: you're watching. You play from the next one.", UiTheme.ACCENT_2, 6.0)
		print("[swerve] joined during round %d (%s): watching until the next one" % [round, SwerveServer.Phase.keys()[phase]])

func _on_setup(s: Dictionary) -> void:
	setup = s
	round = int(s.get("round", round))
	target = int(s.get("target", target))
	last_winner = int(s.get("last_winner", -1))
	var ids: Variant = s.get("slots", PackedInt64Array())
	slot_ids = ids if ids is PackedInt64Array else PackedInt64Array()
	var arena := SwerveArena.from_desc(s.get("arena", {}))
	if arena.geometry_hash() == str(s.get("hash", "")):
		_stats.hash_ok += 1
	else:
		_stats.hash_bad += 1
		print("[swerve] arena hash MISMATCH (%s vs %s)" % [arena.geometry_hash(), s.get("hash", "")])
	_stop_replay()
	_hist.clear()
	_rows.clear()
	_last_crash = [-1, Vector2.ZERO, -1]
	_last_cut = [-1, Vector2.ZERO, -1, -1]
	_first_crash_seen = false
	_pred_ok = false
	_my_row = []
	_inputs.clear()
	if server != null:
		view.set_sim(server.sim)
	else:
		mirror = SwerveSim.new()
		mirror.mirror_start(arena, slot_ids.size())
		view.set_sim(mirror)
		var me := my_slot()
		if me >= 0 and me < arena.spawns.size():
			_pred_pos = arena.spawns[me][0]
			_pred_ang = float(arena.spawns[me][1])
	_sync_view_roster()
	alive_at_start = slot_ids.size()
	_stats.rounds += 1
	if server == null and not _played and not local_slots().is_empty():
		_played = true
		print("[swerve] playing from round %d" % round)
	if server != null:
		Lan.game_map = "first to %d · win by 2" % target
	hud.round_setup(arena)
	Audio.flat("sw_round", -6.0)

func _sync_view_roster() -> void:
	view.colors.clear()
	view.names.clear()
	view.hints.clear()
	for i in range(slot_ids.size()):
		var id := int(slot_ids[i])
		view.colors[i] = color_of_id(id)
		if is_couch() and is_local_id(id):
			view.names[i] = "P%d" % (_local_index(id) + 1)
			view.hints[i] = SwerveLocal.device_name(locals[_local_index(id)].device).replace("KEYS  ", "")
		else:
			view.names[i] = name_of(id)
	view.locals = local_slots()

func _local_index(id: int) -> int:
	for i in range(locals.size()):
		if locals[i].id == id:
			return i
	return -1

func _on_roster(rows: Array) -> void:
	var had := roster.keys()
	roster.clear()
	for row: Array in rows:
		var id := int(row[0])
		roster[id] = {"name": str(row[1]), "color": int(row[2]), "bot": bool(row[3]), "score": int(row[4]), "wins": int(row[5]),
			"in_round": bool(row[6]), "guest": bool(row[7])}
		if not had.is_empty() and not had.has(id) and not bool(row[3]) and not is_local_id(id):
			hud.feed("%s joined" % str(row[1]), color_of_id(id))
	_sync_view_roster()

func _on_flow(p: int, left: float) -> void:
	var old := phase
	phase = p as SwerveServer.Phase
	phase_left = left
	if phase == old:
		return
	match phase:
		SwerveServer.Phase.COUNTDOWN:
			hud.countdown_start()
		SwerveServer.Phase.PLAY:
			_round_t0 = _elapsed
			hud.go()
			Audio.flat("sw_go", -2.0)
			SwerveConfig.mark("first GO")
		SwerveServer.Phase.ROUND_END:
			pass
		SwerveServer.Phase.WARMUP:
			hud.hide_results()
	hud.phase_changed(old, phase)

func _on_snap(tick: int, rows: Array) -> void:
	_stats.snaps += 1
	var now := Time.get_ticks_msec() / 1000.0
	var frame := {}
	var me := my_slot()
	for row: Array in rows:
		if row.size() < 9 or not (row[1] is Vector2) or not (row[8] is PackedFloat32Array):
			continue
		var slot := int(row[0])
		frame[slot] = [row[1], float(row[2]), int(row[6]) & SwerveServer.F_ALIVE != 0, int(row[6])]
		if server == null:
			mirror.apply_row(row)
			_rows[slot] = [row, now]
			if slot == me:
				_reconcile(row)
	_hist.append([tick, frame])
	if _hist.size() > HISTORY_KEEP:
		_hist.pop_front()

## The host's word on this machine's head: start from it, replay the inputs
## it has not used yet, and ease the drawn head over the difference.
func _reconcile(row: Array) -> void:
	var before := _pred_pos + _offset
	# Just turned into a spirit: nothing to compare with yet.
	var was := steering_flags(int(_my_row[6])) and (int(_my_row[6]) & SwerveServer.F_SPIRIT) == (int(row[6]) & SwerveServer.F_SPIRIT) if not _my_row.is_empty() else false
	_my_row = row
	_pred_pos = row[1]
	_pred_ang = float(row[2])
	var ack := int(row[7])
	var steering := steering_flags(int(row[6]))
	if phase == SwerveServer.Phase.PLAY and steering and ack >= 0:
		for s in range(ack + 1, _seq + 1):
			_predict_step(float(_inputs.get(s, 0.0)))
	var err := before.distance_to(_pred_pos)
	if not (steering and was):
		_offset = Vector2.ZERO
	elif _pred_ok and phase == SwerveServer.Phase.PLAY:
		_stats.corrections += 1
		_stats.err_sum = float(_stats.err_sum) + err
		_stats.err_max = maxf(float(_stats.err_max), err)
		_offset = before - _pred_pos if err < 30.0 else Vector2.ZERO
	_pred_ok = true

func _on_trail(pieces: Array) -> void:
	_stats.pieces += pieces.size()
	if server != null:
		view.trails_changed()
		return  # the host draws its own sim
	for pc: Variant in pieces:
		if pc is Array:
			mirror.apply_piece(pc)
			_stats.points += ((pc as Array)[3] as PackedVector2Array).size() if (pc as Array).size() > 3 and (pc as Array)[3] is PackedVector2Array else 0
	view.trails_changed()

func _on_event(kind: int, slot: int, arg: int, pos: Vector2, tk: int) -> void:
	_stats.events += 1
	var sim := view.sim
	match kind:
		SwerveSim.Ev.CRASH:
			_on_crash(slot, arg, pos, tk)
		SwerveSim.Ev.CUT:
			_on_cut(slot, arg, pos)
		SwerveSim.Ev.SPIRIT:
			if local_slots().has(slot):
				Audio.flat("sw_wrap", -6.0, 0.0, 0.7)
				_shot("spirit", 2.6)
		SwerveSim.Ev.BURST:
			if local_slots().has(slot):
				Audio.flat("sw_orb_spawn", -8.0, 0.0, 0.6)
		SwerveSim.Ev.ORB_SPAWN:
			if server == null:
				mirror.mirror_orb(arg, slot, pos)
			Audio.flat("sw_orb_spawn", -14.0, 0.05)
		SwerveSim.Ev.ORB_GONE:
			if server == null:
				mirror.remove_orb(arg)
		SwerveSim.Ev.ORB_TAKE:
			if server == null:
				mirror.remove_orb(tk)
			_on_orb(slot, arg, pos)
		SwerveSim.Ev.WIPE:
			if server == null:
				mirror.wipe()
			view.wipe_fx()
			view.trails_changed()
			shake(0.5)
			hud.big("WIPED CLEAN!", SwerveView.ALL_COL, 1.4)
			Audio.flat("sw_wipe", -2.0)
		SwerveSim.Ev.DUEL:
			hud.duel()
			Audio.flat("sw_duel", -2.0)
			_shot("duel", 0.4)
		SwerveSim.Ev.NEAR:
			if local_slots().has(slot) and not is_couch():
				# Said a beat later, and only if you lived through it.
				_shaves.append([slot, pos, _elapsed + 0.45])
				Audio.flat("sw_near", -8.0, 0.08)
		SwerveSim.Ev.SQUEEZE:
			if local_slots().has(slot):
				hud.pop_at(pos, "THREADED IT!" if not is_couch() else "P%d THREADED IT!" % (local_slots().find(slot) + 1), Color("#7cf8ff"), true)
				Audio.flat("sw_squeeze", -4.0)
				view.spark_line(pos, Color("#7cf8ff"))
			elif sim != null:
				view.spark_line(pos, view.color_of(slot))
		SwerveSim.Ev.WRAP_JUMP:
			view.spark_line(pos, SwerveView.SELF_COL)
			if local_slots().has(slot):
				Audio.flat("sw_wrap", -8.0)
	if sim != null and server == null:
		view.trails_changed()

func _on_crash(slot: int, by: int, pos: Vector2, tk: int) -> void:
	_stats.crashes_seen += 1
	_last_crash = [tk, pos, slot]
	var id := id_at(slot)
	var col := view.color_of(slot)
	view.crash_at[slot] = pos
	view.crash_fx(pos, col)
	var mine := local_slots().has(slot)
	shake(0.9 if mine else 0.45)
	Audio.at("sw_crash", to_screen(pos), 0.0 if mine else -3.0, 0.08)
	if not _first_crash_seen:
		_first_crash_seen = true
		var t := _elapsed - _round_t0
		_stats.first_crash = float(_stats.first_crash) + t
		SwerveConfig.mark("first crash")
		_shot("crash", 0.18)
	var who := name_of(id)
	var what := ""
	match by:
		-2: what = "the wall"
		-3: what = "an obstacle"
		-4: what = ""
		_:
			if by == slot:
				what = "their own trail" if who != "YOU" else "your own trail"
			else:
				what = "%s trail" % ("YOUR" if is_you(id_at(by)) else name_of(id_at(by)) + "'s")
	if by == -4:
		hud.feed("%s left the round" % who, col)
	elif by >= 0 and by != slot:
		var cutter := name_of(id_at(by))
		hud.feed("%s cut off %s" % [cutter, who] if who != "YOU" else "%s cut YOU off" % cutter, view.color_of(by))
	else:
		hud.feed("%s hit %s" % [who, what], col)
	var alive := 0
	for h in view.sim.heads:
		if h.alive:
			alive += 1
	if mine:
		_stats.my_crashes += 1
		var place := alive + 1
		var pts := 0
		var h := view.sim.head(slot)
		if h != null:
			pts = h.points
		var sub := "%s  ·  %s of %d  ·  +%d" % ["into " + what if what != "" else "", RaceHud.ordinal(place).to_lower(), alive_at_start, pts]
		if by < 0 or by == slot:
			hud.big("CRASHED!" if not is_couch() else "P%d CRASHED" % (local_slots().find(slot) + 1), SwerveView.RIVAL_COL, 1.8, sub.trim_prefix("  ·  "))
		Audio.flat("sw_out", -4.0)
	elif by >= 0 and by != slot:
		pass  # a cut-off: _on_cut says it
	elif local_slots().size() > 0 and alive > 0:
		var me := view.sim.head(local_slots()[0])
		if me != null and me.alive and not is_couch():
			hud.point_pop()
			Audio.flat("sw_point", -10.0, 0.0, 1.0 + 0.05 * (alive_at_start - alive))

## Somebody's trail took somebody out: the loudest moment in the game.
## Everyone sees a beam from the cutter to the crash, a shared callout, a
## shake, and the cutter's +1 bonus.
func _on_cut(cutter: int, victim: int, pos: Vector2) -> void:
	_stats.cuts += 1
	_last_cut = [_last_crash[0], pos, victim, cutter]
	var ch := view.sim.head(cutter) if view.sim != null else null
	var from := ch.pos if ch != null else pos
	var col := view.color_of(cutter)
	view.cut_fx(cutter, from, pos, col)
	shake(0.7)
	var cn := name_of(id_at(cutter))
	var vn := name_of(id_at(victim))
	var spirit := ch != null and not ch.alive
	var title := "%s CUT OFF %s!" % [cn.to_upper(), vn.to_upper()]
	if is_you(id_at(cutter)) and not is_couch():
		title = "YOU CUT OFF %s!" % vn.to_upper()
	elif is_you(id_at(victim)) and not is_couch():
		title = "%s CUT YOU OFF!" % cn.to_upper()
	var sub := "+%d bonus to %s%s" % [SwerveSim.CUT_BONUS, "you" if is_you(id_at(cutter)) and not is_couch() else cn,
		" · from beyond!" if spirit else ""]
	hud.cut(title, col, sub)
	if local_slots().has(cutter):
		_stats.my_cuts += 1
	Audio.flat("sw_squeeze", -1.0, 0.0, 0.8)
	Audio.flat("sw_point", -3.0, 0.0, 1.25)
	_shot("cut", 0.25)

func _on_orb(slot: int, kind: int, pos: Vector2) -> void:
	var col := SwerveView.orb_color(kind)
	view.pickup_fx(pos, col)
	var mine := local_slots().has(slot)
	var who := name_of(id_at(slot))
	var nm: String = SwerveSim.ORB_SHORT[kind]
	var for_ := int(SwerveSim.ORB_FOR[kind])
	if mine:
		hud.big(nm + "!", col, 1.2, "for you" if for_ == 0 else ("on everyone else" if for_ == 1 else ""))
		Audio.flat("sw_good" if for_ != 1 else "sw_bad", -3.0)
	elif for_ == 1 and not local_slots().is_empty():
		var text := {SwerveSim.Orb.RIVAL_FAST: "%s SPED YOU UP!", SwerveSim.Orb.RIVAL_FAT: "%s MADE YOU FAT!",
			SwerveSim.Orb.RIVAL_REVERSE: "%s REVERSED YOU!"}.get(kind, "%s GOT YOU!") as String
		hud.big(text % who.to_upper(), col, 1.4)
		Audio.flat("sw_bad", -3.0)
	else:
		hud.feed("%s grabbed %s" % [who, nm], view.color_of(slot))
		Audio.at("sw_good", to_screen(pos), -12.0)

func _on_round(rows: Array, winner: int, match_over: bool) -> void:
	round_rows = rows
	last_winner = winner
	for row: Array in rows:
		var info: Dictionary = roster.get(int(row[0]), {})
		if not info.is_empty():
			info.score = int(row[2])
	if not match_over:
		_start_replay()
	_shot("round", 0.6)
	var mine := is_local_id(winner)
	for row: Array in rows:
		if is_local_id(int(row[0])):
			_stats.my_points = int(_stats.my_points) + int(row[1])
	hud.round_over(rows, winner)
	if mine and not is_couch():
		Audio.flat("sw_win", -1.0)
	elif winner > 0:
		Audio.flat("sw_round_end", -5.0)

func _on_results(rows: Array) -> void:
	results = rows
	_stats.results += 1
	_stop_replay()
	hud.show_results(rows)
	var champ := int((rows[0] as Array)[0]) if not rows.is_empty() else -1
	var ours := is_local_id(champ)
	Audio.flat("sw_champ" if ours else "sw_lose", 0.0 if ours else -4.0)
	if ours and not is_couch():
		SwerveConfig.add_stat("matches")
	print("[swerve] match over: %s" % ("YOU WIN" if is_you(champ) else name_of(champ) + " wins"))
	_shot("podium", 1.5)

# --- Input -------------------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if phase == SwerveServer.Phase.MATCH_END and Party.active() and not paused:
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
	if accept:
		if server != null and phase in [SwerveServer.Phase.WARMUP, SwerveServer.Phase.MATCH_END, SwerveServer.Phase.ROUND_END]:
			server.skip()
			_stop_replay()
		elif phase == SwerveServer.Phase.ROUND_END:
			_stop_replay()
		elif phase == SwerveServer.Phase.MATCH_END:
			hud.hide_results()
		get_viewport().set_input_as_handled()

# --- Screens for review --------------------------------------------------------------------------

func _shot(what: String, delay: float) -> void:
	if SwerveConfig.shots == "" or _shots_taken.has(what):
		return
	_shots_taken[what] = true
	get_tree().create_timer(delay).timeout.connect(func() -> void:
		var path := "%s_%s.png" % [SwerveConfig.shots.get_basename(), what]
		get_viewport().get_texture().get_image().save_png(path)
		print("[swerve] saved %s" % path))

# --- Session -------------------------------------------------------------------------------------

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
	var n := maxi(1, int(_stats.corrections))
	print("[swerve-summary] id %d phase %d round %d snaps %d pieces %d points %d events %d crashes %d replays %d results %d corrections %d err_avg %.2f err_max %.2f hash_ok %d hash_bad %d first_crash %.1f my_crashes %d my_points %d roster %d dropped %d fps %d" % [
		Net.local_id, phase, round, _stats.snaps, _stats.pieces, _stats.points, _stats.events, _stats.crashes_seen, _stats.replays, _stats.results,
		_stats.corrections, float(_stats.err_sum) / n, float(_stats.err_max), _stats.hash_ok, _stats.hash_bad,
		float(_stats.first_crash) / maxf(1.0, _stats.rounds), _stats.my_crashes, _stats.my_points, roster.size(), Net.dropped_messages, Engine.get_frames_per_second()])
	if server != null:
		print("[swerve-host-summary] " + server.summary())
		var st: Array = []
		for r: SwerveServer.Rec in server._standings():
			st.append("%s%s %d" % [r.name, "(bot)" if r.bot else "", r.score])
		print("[swerve-standings] " + ", ".join(st))
	Audio.quit_game()
