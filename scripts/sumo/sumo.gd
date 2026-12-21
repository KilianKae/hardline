extends Node3D
## The Edgeline match scene, the same on every peer (scenes/sumo.tscn).
## Builds the ring (SumoArena + SumoView), the marbles, the shared camera
## and the HUD, and turns the host's messages into all of it.
##
## Who moves the marbles (Dropline's pattern, marble.gd): the host's
## SumoServer simulates every one. The host draws them straight from its
## states. A client sends its pushes and dash presses 60 times a second and
## predicts its own marble with the same SumoPhysics; each snapshot says
## which input the host used last, so the client rewinds its marble to the
## host's state there and replays the inputs since (knocking the other
## marbles where it estimates them), then eases the drawn marble over the
## difference. Other marbles are dead-reckoned to the present moment.
## A couch match puts 2-4 players at the host on the one shared screen.

const MENU := "res://scenes/sumo_menu.tscn"
const P := preload("res://scripts/sumo/sumo_physics.gd")
const SEND_REPEAT := 4
const HISTORY_KEEP := 180
const MUSIC := ["sumo_loop", "marble_loop"]

var arena: SumoArena
var view: SumoView
var server: SumoServer
var hud: SumoHud
var camera: SumoCamera
var balls := {}          # id -> SumoBall
var roster := {}         # id -> {name, color, pattern, bot, wins, kos}
var locals: Array[SumoLocal] = []
var setup := {}
var _hash_ok := 0
var _hash_bad := 0
var _gen_ms_max := 0.0
var phase := SumoServer.Phase.WARMUP
var phase_left := 0.0
var round_time := 0.0
var paused := false
## Ids in this round (snapshot rows), and who is out.
var fighters := {}
var outs := {}
## When and in what place this machine's player went out this round (how_close).
var _my_out_at := {}
## round_time when this round came down to two (clients; the host's is server.duel_at).
var _duel_at := -1.0
var last_winner := -1

# Client prediction of this machine's marble.
var _seq := 0
var _history := {}
var _pred: SumoPhysics.SumoState
var _predicting := false
var _offset := Vector3.ZERO
var _snap_tick := 0
var _snap_ack := -1
var _snap_seq := 0
## Remote marbles (clients): id -> {st, seq, shown, fresh}.
var _remote := {}
var _tmp := SumoPhysics.SumoState.new()
var _axes: Array = []
var _elapsed := 0.0
var _music_i := 0
var _roll: Array = []
var _sent_by := {}
var _last_beep := -1
var _auto: Array = []
var _tag_alpha := 0.95
var _pickup_kind := 0
var _pickup_pos := Vector2.ZERO
var _tremor_cd := 0.0
const TREMOR_CD := 4.5
# Test stats.
var _snaps := 0
var _corrections := 0
var _worst := 0.0
var _err_sum := 0.0
var _reconciles := 0
var _outs_seen := 0
var _rounds_seen := 0
var _dashes_sent := 0

func _ready() -> void:
	_party = Party.active()
	Settings.last_game = "sumo"
	SumoConfig.ensure()
	if not Net.active():
		Net.host_lan(Settings.port)
	_axes = SumoCamera.screen_axes()
	var welcome: Dictionary = Net.welcome_state if Net.is_client() else {}
	_make_locals()
	camera = SumoCamera.new()
	add_child(camera)
	camera.make_current()
	if Net.is_host():
		server = SumoServer.new(self)
		setup = server.setup
		_set_arena(server.arena)
	else:
		setup = welcome.get("setup", {})
		var p := int(welcome.get("phase", 0))
		_set_arena(_arena_from(setup, p != SumoServer.Phase.WARMUP))
	hud = SumoHud.new()
	hud.game = self
	add_child(hud)
	_music_i = randi() % MUSIC.size()
	_play_music()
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
			locals[i + 1].id = int(ids[i])
		locals.resize(ids.size() + 1)
		for r: SumoServer.Rec in server.players.values():
			roster[r.id] = {"name": r.name, "color": r.color, "pattern": r.pattern, "bot": r.bot, "wins": r.wins, "kos": r.kos}
			_ball(r.id)
		_set_lan(true)
	for lv: SumoLocal in locals:
		_roll.append(_roll_player())
	Net.set_dispatch(true)
	print("[sumo] %s on %s (%d local player%s)" % ["hosting" if Net.is_host() else "joined", arena.variant, locals.size(), "" if locals.size() == 1 else "s"])

func _make_locals() -> void:
	locals.clear()
	var devices := Settings.couch_devices
	if Net.is_host() and devices.size() >= 2:
		for i in range(mini(devices.size(), 4)):
			locals.append(SumoLocal.new(i, devices[i]))
	else:
		locals.append(SumoLocal.new(0, ""))
	locals[0].id = Net.local_id

func is_couch() -> bool:
	return locals.size() > 1

func is_local_id(id: int) -> bool:
	return _local_by_id(id) != null

func _local_by_id(id: int) -> SumoLocal:
	for lv: SumoLocal in locals:
		if lv.id == id:
			return lv
	return null

func _exit_tree() -> void:
	_stop_own_sounds()
	if server != null:
		server.shutdown()
	_set_lan(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Net.set_dispatch(false)
	Settings.save()

## Seconds into this scene of the local player's first hard knock (-1: none yet).
var _first_shove := -1.0

## Whether this match is a party's.
var _party := false

## LAN discovery: a hosting sumo scene says so in its beacon.
func _set_lan(on: bool) -> void:
	if not Net.is_host() and on:
		return
	if "game_tag" in Lan:
		Lan.set("game_tag", "sumo" if on else "")
		Lan.set("game_map", (arena.name if arena.variant == SumoArena.GEN else arena.variant) if on and arena != null else "")

# --- World ----------------------------------------------------------------------------

func _set_arena(a: SumoArena) -> void:
	arena = a
	if view != null:
		view.queue_free()
	view = SumoView.new().setup(arena)
	add_child(view)
	move_child(view, 0)
	camera.snap()

## Host (SumoServer) and clients (SU_SETUP): the next round's ring.
func change_arena(a: SumoArena) -> void:
	_set_arena(a)
	if Net.is_host():
		_set_lan(true)

## A name tag that would overlap one already drawn hides (never your own):
## the nearer marble's name wins, and a hidden one waits for a clear margin
## so a shuffling pack doesn't blink its names.
func _declutter_tags() -> void:
	if camera == null or not camera.is_inside_tree():
		return
	var vh := camera.get_viewport().get_visible_rect().size.y
	# Measured at 720 px: about 22 px tall and 13 px a letter.
	var line := vh * 0.030
	var letter := vh * 0.018
	var order: Array = []
	for id: int in balls:
		var b: SumoBall = balls[id]
		if b.visible and b.tag_shown():
			order.append(id)
	# Yours first, then the tags showing now, then nearest the camera.
	order.sort_custom(func(x: int, y: int) -> bool:
		var bx: SumoBall = balls[x]
		var by: SumoBall = balls[y]
		var kx := [0 if _local_by_id(x) != null else 1, 1 if bx.crowded else 0, -bx.position.z]
		var ky := [0 if _local_by_id(y) != null else 1, 1 if by.crowded else 0, -by.position.z]
		for i in range(3):
			if kx[i] != ky[i]:
				return kx[i] < ky[i]
		return x < y)
	var drawn: Array[Rect2] = []
	# The marbles themselves: a tag never covers someone else's marble.
	var discs := {}
	var tan_half := tan(deg_to_rad(camera.fov) * 0.5)
	for id: int in balls:
		var b: SumoBall = balls[id]
		if not b.visible or camera.is_position_behind(b.global_position):
			continue
		var d := maxf(1.0, (b.global_position - camera.global_position).dot(-camera.global_basis.z))
		var rad := MarblePhysics.RADIUS * SumoBall.RIM_SCALE * vh / (2.0 * d * tan_half)
		var c := camera.unproject_position(b.global_position)
		discs[id] = Rect2(c - Vector2(rad, rad), Vector2(rad, rad) * 2.0)
	for id: int in order:
		var b: SumoBall = balls[id]
		var at := b.tag_point()
		if camera.is_position_behind(at):
			b.crowded = false
			continue
		var p := camera.unproject_position(at)
		var w := letter * (b.pname.length() + 1.5)
		var r := Rect2(p.x - w * 0.5, p.y - line * 0.6, w, line * 1.2)
		var test := r.grow_individual(w * 0.25, line * 0.3, w * 0.25, line * 0.3) if b.crowded else r
		var hit := false
		if _local_by_id(id) == null:
			for o: Rect2 in drawn:
				if o.intersects(test):
					hit = true
					break
			if not hit:
				for other: int in discs:
					if other != id and (discs[other] as Rect2).intersects(test):
						hit = true
						break
		b.crowded = hit
		if not hit:
			drawn.append(r)

func _ball(id: int) -> SumoBall:
	if balls.has(id):
		return balls[id]
	var info: Dictionary = roster.get(id, {"name": "?", "color": 0, "pattern": 0, "bot": false})
	var lv := _local_by_id(id)
	var b := SumoBall.new().setup_sumo(id, str(info.name), int(info.color), int(info.get("pattern", 0)), lv.slot if lv != null else -1, is_couch())
	b.show_tag(lv == null)
	b.visible = false
	add_child(b)
	balls[id] = b
	return b

func _remove_ball(id: int) -> void:
	var b: SumoBall = balls.get(id)
	if b != null:
		b.queue_free()
	balls.erase(id)
	_remote.erase(id)
	fighters.erase(id)

# --- Simulation ------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_elapsed += delta
	if Settings.quit_after > 0.0 and _elapsed >= Settings.quit_after:
		_quit_summary()
		return
	_seq += 1
	if SumoConfig.human != "":
		_human_drive()
	for lv: SumoLocal in locals:
		var inp := _input_for(lv)
		var msg := _input_msg(lv, inp)
		if lv.slot == 0:
			Net.send_to_host(msg, false)
			_history[_seq] = inp
			if _predicting:
				_predict_step(inp)
		elif Net.is_host():
			Net.send_from(lv.id, msg, false)
	if server != null:
		server.tick_once(delta)
		_host_local_events()
	_trim_history()

func _input_for(lv: SumoLocal) -> Array:
	if Settings.bot and lv.slot == 0:
		return _autopilot(lv)
	if paused or lv.id == 0:
		return [Vector2.ZERO, 0]
	var s := lv.stick()
	var push: Vector2 = _axes[0] * s.x + _axes[1] * s.y
	var buttons := P.BTN_DASH if lv.pressed("dash", lv.dash_held()) else 0
	if buttons:
		if lv.out and phase == SumoServer.Phase.FIGHT and _tremor_cd <= 0.0:
			_tremor_cd = TREMOR_CD
			if view != null:
				view.trigger_tremor()
			camera.add_trauma(0.14)
			Audio.flat("marble_land", -10.0, 0.05)
		else:
			_dashes_sent += 1
	return [push.limit_length(1.0), buttons]

## --bot: a SumoBot drives the local player (tests).
func _autopilot(lv: SumoLocal) -> Array:
	while _auto.size() <= lv.slot:
		_auto.append(SumoBot.new(Settings.self_skill if Settings.self_skill >= 0 else 1))
	var st := state_of(lv.id)
	if st == null:
		return [Vector2.ZERO, 0]
	var rivals := {}
	for id: int in fighters:
		if id != lv.id:
			var o := state_of(id)
			if o != null:
				rivals[id] = o
	var out: Array = (_auto[lv.slot] as SumoBot).think(st, arena, rivals, arena_clock(), P.DT)
	if int(out[1]) != 0:
		_dashes_sent += 1
	return out

# --- --sumo-human: a person-like player through real input events ---------------

const HUMAN_LATE := 12
var _human: SumoBot
var _human_seen: Array = []
var _human_down := {}
var _human_dash := 0
var _human_rng := RandomNumberGenerator.new()
var human_events := 0
var human_rolled := 0.0
var human_secs := 0.0

## Sees the ring HUMAN_LATE ticks late, wants what a normal bot wants, and
## says so with keys (8 ways, all or nothing) or a stick (a little shaky),
## through Input.parse_input_event: the game reads it like anyone's input.
func _human_drive() -> void:
	if locals.is_empty():
		return
	var lv: SumoLocal = locals[0]
	if _human == null:
		_human = SumoBot.new(1, 4242)
		_human.lag = 0.0
		_human.wild = false
		_human.floor_read = 0.8
		_human_rng.seed = 99
		if SumoConfig.human == "pad":
			lv.device = "pad:0"
	var push := Vector2.ZERO
	var dash := false
	var st := state_of(lv.id)
	if st != null and st.alive() and not st.frozen:
		human_rolled += Vector2(st.vel.x, st.vel.z).length() * P.DT
		human_secs += P.DT
	if st != null and st.alive() and arena != null and not paused:
		var snap := {}
		for id: int in fighters:
			var o := state_of(id)
			if o != null:
				var c := P.SumoState.new()
				c.copy_from(o)
				snap[id] = c
		_human_seen.append(snap)
		while _human_seen.size() > HUMAN_LATE + 1:
			_human_seen.pop_front()
		var seen: Dictionary = _human_seen[0]
		if seen.has(lv.id):
			var me: P.SumoState = seen[lv.id]
			me.dash_cd = st.dash_cd
			me.frozen = st.frozen
			var rivals := {}
			for id: int in seen:
				if id != lv.id:
					rivals[id] = seen[id]
			var out: Array = _human.think(me, arena, rivals, arena_clock() - HUMAN_LATE * P.DT, P.DT)
			push = out[0]
			dash = int(out[1]) != 0
	var sx := push.dot(_axes[0])
	var sy := push.dot(_axes[1])
	if SumoConfig.human == "pad":
		var j := Vector2(_human_rng.randf_range(-0.06, 0.06), _human_rng.randf_range(-0.06, 0.06))
		_human_axis(JOY_AXIS_LEFT_X, clampf(sx + j.x, -1.0, 1.0))
		_human_axis(JOY_AXIS_LEFT_Y, clampf(-sy + j.y, -1.0, 1.0))
	else:
		_human_key(KEY_D, sx > 0.38)
		_human_key(KEY_A, sx < -0.38)
		_human_key(KEY_W, sy > 0.38)
		_human_key(KEY_S, sy < -0.38)
	# A tap: down for 4 ticks, then up (the game wants a fresh press).
	if dash and _human_dash == 0:
		_human_dash = 8
	if _human_dash > 0:
		_human_dash -= 1
	var held := _human_dash > 4
	if SumoConfig.human == "pad":
		_human_button(JOY_BUTTON_A, held)
	else:
		_human_key(KEY_SPACE, held)

func _human_key(k: int, down: bool) -> void:
	if bool(_human_down.get(k, false)) == down:
		return
	_human_down[k] = down
	var e := InputEventKey.new()
	e.keycode = k as Key
	e.physical_keycode = k as Key
	e.pressed = down
	Input.parse_input_event(e)
	human_events += 1

func _human_axis(axis: int, v: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.device = 0
	e.axis = axis as JoyAxis
	e.axis_value = v
	Input.parse_input_event(e)
	human_events += 1

func _human_button(b: int, down: bool) -> void:
	if bool(_human_down.get(-b - 1, false)) == down:
		return
	_human_down[-b - 1] = down
	var e := InputEventJoypadButton.new()
	e.device = 0
	e.button_index = b as JoyButton
	e.pressed = down
	Input.parse_input_event(e)
	human_events += 1

func _input_msg(lv: SumoLocal, inp: Array) -> Array:
	var list: Array = _sent_by.get(lv.slot, [])
	list.append(inp)
	if list.size() > SEND_REPEAT:
		list.pop_front()
	_sent_by[lv.slot] = list
	var data := PackedFloat32Array()
	for e: Array in list:
		var v: Vector2 = e[0]
		data.append(v.x)
		data.append(v.y)
		data.append(float(int(e[1])))
	return [Proto.SU_INPUT, _seq, data]

## The best state this machine has of a marble (host: authoritative;
## client: own prediction, others' last snapshot).
func state_of(id: int) -> SumoPhysics.SumoState:
	if server != null:
		var r: SumoServer.Rec = server.players.get(id)
		return r.st if r != null and r.in_round else null
	if id == Net.local_id and _predicting:
		return _pred
	var rm: Dictionary = _remote.get(id, {})
	return rm.get("st")

func _predict_step(inp: Array) -> void:
	var k := _seq
	var t := float(_snap_tick + (k - _snap_ack)) * P.DT
	_pred.frozen = phase == SumoServer.Phase.COUNTDOWN
	P.step(_pred, inp[0], P.DT, arena, t, int(inp[1]) if phase != SumoServer.Phase.COUNTDOWN else 0)
	_knock_remotes(k)
	_local_events(locals[0], _pred)

func _knock_remotes(k: int) -> void:
	for id: int in _remote:
		var rm: Dictionary = _remote[id]
		var st: SumoPhysics.SumoState = rm.st
		if not st.solid() or st.out:
			continue
		var lead := clampf(float(k - _snap_ack) * P.DT, 0.0, 0.4)
		_tmp.pos = st.pos + st.vel * lead
		_tmp.vel = st.vel
		_tmp.fall = -1.0
		_tmp.ghost = 0.0
		_tmp.frozen = false
		_tmp.ram = st.ram
		_tmp.push = Vector2.ZERO
		P.knock(_pred, _tmp, true, sudden_share())

func _trim_history() -> void:
	if _history.size() <= HISTORY_KEEP:
		return
	var cut := _seq - HISTORY_KEEP
	for k: int in _history.keys():
		if k < cut:
			_history.erase(k)

func _host_local_events() -> void:
	for lv: SumoLocal in locals:
		var r: SumoServer.Rec = server.players.get(lv.id)
		if r != null and r.in_round:
			_local_events(lv, r.st)

## Sounds and shake for this machine's own marbles.
func _local_events(lv: SumoLocal, st: SumoPhysics.SumoState) -> void:
	var ev := st.events
	if ev == 0:
		return
	if ev & P.EV_DASH:
		Audio.flat("sumo_dash", -4.0, 0.06)
		camera.add_trauma(0.08)
	if ev & P.EV_LAND:
		Audio.flat("marble_land", clampf(-16.0 + st.impact, -16.0, -4.0), 0.08)

# --- Messages ----------------------------------------------------------------------------

func _on_message(from: int, msg: Array) -> void:
	var kind: int = msg[0]
	if server != null and kind in Proto.FROM_CLIENT:
		server.handle(from, msg)
		return
	match kind:
		Proto.WELCOME: _on_welcome(msg[3])
		Proto.JOINED:
			var id := int(msg[1])
			roster[id] = {"name": str(msg[2]), "color": int(msg[3]), "pattern": 0, "bot": bool(msg[4]), "wins": 0, "kos": 0}
			if not bool(msg[4]):
				hud.feed("%s joined" % str(msg[2]), color_of(id))
			_ball(id)
		Proto.LEFT:
			var id := int(msg[1])
			if roster.has(id) and not bool(roster[id].bot):
				hud.feed("%s left" % str(roster[id].name), UiTheme.MUTED)
			roster.erase(id)
			_remove_ball(id)
		Proto.SU_LOOK_SET:
			var id := int(msg[1])
			if roster.has(id):
				roster[id].color = int(msg[2])
				roster[id].pattern = int(msg[3])
			if balls.has(id):
				(balls[id] as SumoBall).set_look(int(msg[2]), int(msg[3]))
		Proto.SU_SNAP: _on_snap(msg)
		Proto.SU_FLOW: _on_flow(int(msg[1]), float(msg[2]))
		Proto.SU_SETUP: _on_setup(msg[1])
		Proto.SU_OUT: _on_out(int(msg[1]), int(msg[2]), int(msg[3]))
		Proto.SU_ROUND: _on_round(int(msg[1]), msg[2], bool(msg[3]))
		Proto.SU_RESULTS: hud.show_podium(msg[1])
		Proto.SU_DASH:
			var id := int(msg[1])
			if not is_local_id(id) and balls.has(id):
				_sound_at("sumo_dash", (balls[id] as SumoBall).position, -10.0)
		Proto.SU_BOING:
			view.pulse_bumper(int(msg[1]))
			_sound_at("sumo_boing", view.bumper_pos(int(msg[1])), -4.0)
			var lv := _local_by_id(int(msg[2]))
			if lv != null:
				camera.add_trauma(0.15)
		Proto.SU_BUMP:
			var a: SumoBall = balls.get(int(msg[1]))
			var b: SumoBall = balls.get(int(msg[2]))
			if a != null and b != null:
				var mid := (a.position + b.position) * 0.5
				var speed := float(msg[3])
				var ram := int(msg[4]) >= 0
				_sound_at("sumo_ram" if ram else "sumo_knock", mid, clampf(-14.0 + speed * 1.3, -14.0, 0.0) + (2.0 if ram else 0.0))
				hud.spark(mid, speed, color_of(int(msg[4])) if ram else Color.WHITE)
				var mine := is_local_id(a.id) or is_local_id(b.id)
				if mine and _first_shove < 0.0:
					# Time to first fun: the first real knock you're in.
					_first_shove = _elapsed
					print("[sumo] first shove %.1f s after the scene opened (%.1f s after launch, phase %d)" % [_elapsed, Time.get_ticks_msec() / 1000.0, phase])
				camera.add_trauma(clampf(speed / (22.0 if mine else 40.0), 0.04, 0.45) + (0.12 if ram and mine else 0.0))

func color_of(id: int) -> Color:
	return Player.COLORS[clampi(int(roster.get(id, {}).get("color", 0)), 0, Player.COLORS.size() - 1)]

func name_of(id: int) -> String:
	return str(roster.get(id, {}).get("name", "?"))

## The name the screen shows: YOU for the one player on this machine (a
## couch game keeps everyone's real names). `fallback` for ids that have
## left the roster (the podium).
func shown_name(id: int, fallback := "") -> String:
	if not is_couch() and not locals.is_empty() and (locals[0] as SumoLocal).id == id:
		return "YOU"
	return name_of(id) if roster.has(id) or fallback == "" else fallback

## After a round you lost: how close it was ("" if you weren't in it).
func how_close() -> String:
	if is_couch() or locals.is_empty():
		return ""
	var lv: SumoLocal = locals[0]
	if not _my_out_at.has("t") or not fighters.has(lv.id):
		return ""
	var gap := maxf(0.0, round_time - float(_my_out_at.t))
	var place := int(_my_out_at.place)
	if place == 2:
		# Your fall ended the round: the duel is what was close.
		var duel := float(_my_out_at.get("duel", -1.0))
		var who := name_of(last_winner).to_upper() if last_winner >= 0 else "THEM"
		if duel >= 1.0:
			return "SO CLOSE: YOU LOST A %d s FINAL DUEL TO %s" % [roundi(duel), who]
		return "SO CLOSE: YOU LOST THE FINAL DUEL TO %s" % who
	return "YOU: %s, out %.1f s before the end" % [RaceHud.ordinal(place).to_upper(), gap]

## After a match you lost: your round wins against the champion's.
func match_close(rows: Array) -> String:
	if is_couch() or locals.is_empty():
		return ""
	var me := (locals[0] as SumoLocal).id
	for i in range(rows.size()):
		var row: Array = rows[i]
		if int(row[0]) == me:
			var need := int(setup.get("need", 5))
			if int(row[4]) == need - 1:
				return "SO CLOSE: YOU had %d of %d rounds, one short" % [int(row[4]), need]
			return "YOU: %s, %d of %d rounds" % [RaceHud.ordinal(i + 1).to_upper(), int(row[4]), need]
	return ""

func _on_welcome(state: Dictionary) -> void:
	setup = state.get("setup", setup)
	for row: Array in state.get("roster", []):
		var id := int(row[0])
		roster[id] = {"name": str(row[1]), "color": int(row[2]), "pattern": int(row[3]), "bot": bool(row[4]), "wins": int(row[6]), "kos": int(row[7])}
		_ball(id)
	phase = int(state.get("phase", 0)) as SumoServer.Phase
	phase_left = float(state.get("left", 0.0))
	round_time = float(state.get("round_time", 0.0))
	_snap_tick = int(state.get("tick", 0))
	if phase != SumoServer.Phase.WARMUP:
		hud.feed("Match in progress: you roll in next round", UiTheme.ACCENT_2)
	Net.send_to_host([Proto.SU_LOOK, Settings.color_pref, SumoConfig.pattern])

func _on_snap(msg: Array) -> void:
	_snaps += 1
	_snap_tick = int(msg[1])
	round_time = float(msg[2])
	if msg.size() > 4 and msg[4] is Array and (msg[4] as Array).size() >= 3:
		var pa: Array = msg[4]
		_pickup_kind = int(pa[0])
		_pickup_pos = Vector2(float(pa[1]), float(pa[2]))
	var seen := {}
	var mine: Array = []
	for row: Array in msg[3]:
		var id := int(row[0])
		if not roster.has(id):
			continue
		seen[id] = true
		if server != null:
			continue
		if id == Net.local_id:
			mine = row
			continue
		var rm: Dictionary = _remote.get(id, {})
		if rm.is_empty():
			rm = {"st": SumoPhysics.SumoState.new(), "shown": row[1], "fresh": true}
			_remote[id] = rm
		SumoServer.apply_row(rm.st, row)
		rm.seq = _seq
	fighters = seen
	if server != null:
		return
	for id: int in _remote.keys():
		if not seen.has(id):
			_remote.erase(id)
	if mine.is_empty():
		_predicting = false
		return
	_reconcile(mine)

func _reconcile(row: Array) -> void:
	var ack := int(row[6])
	_snap_ack = ack
	_snap_seq = _seq
	var before := _pred.pos if _predicting and _pred != null else Vector3.INF
	if _pred == null:
		_pred = SumoPhysics.SumoState.new()
	SumoServer.apply_row(_pred, row)
	_predicting = true
	if ack >= 0:
		for k in range(ack + 1, _seq + 1):
			var inp: Array = _history.get(k, [Vector2.ZERO, 0])
			var t := float(_snap_tick + (k - ack)) * P.DT
			P.step(_pred, inp[0], P.DT, arena, t, int(inp[1]))
			_knock_remotes(k)
		for k: int in _history.keys():
			if k <= ack:
				_history.erase(k)
	_pred.events = 0
	if before != Vector3.INF:
		var err := before.distance_to(_pred.pos)
		_reconciles += 1
		_err_sum += err
		if err > 0.05:
			_corrections += 1
		_worst = maxf(_worst, err)
		if err < 3.0:
			_offset += before - _pred.pos
		else:
			_offset = Vector3.ZERO

func _on_flow(p: int, left: float) -> void:
	var old := phase
	phase = p as SumoServer.Phase
	phase_left = left
	if phase == old:
		return
	match phase:
		SumoServer.Phase.FIGHT:
			Audio.flat("sumo_go", -2.0)
			hud.go()
			if alive_count() == 2:
				_duel_at = round_time
		SumoServer.Phase.COUNTDOWN:
			hud.hide_podium()

## Client: rebuilds the host's ring from its setup (variant, seed, size, generator
## version) and checks the geometry hash the host sent.
func _arena_from(s: Dictionary, crumble: bool) -> SumoArena:
	var id := str(s.get("arena", "stone"))
	var ver := int(s.get("gen", SumoGen.VERSION))
	if id == SumoArena.GEN and ver != SumoGen.VERSION:
		push_warning("[sumo] the host's ring generator is v%d, ours is v%d" % [ver, SumoGen.VERSION])
	var t0 := Time.get_ticks_usec()
	# The host says which generator attempt passed: build it straight away.
	var a := SumoArena.make(id, int(s.get("seed", 0)), crumble, int(s.get("size", 1)), int(s.get("attempt", -1)) if ver == SumoGen.VERSION else -1)
	_gen_ms_max = maxf(_gen_ms_max, (Time.get_ticks_usec() - t0) / 1000.0)
	var want := str(s.get("hash", ""))
	if want != "":
		var got := a.geometry_hash()
		if got == want:
			_hash_ok += 1
		else:
			_hash_bad += 1
			push_warning("[sumo] ring hash MISMATCH: host %s, here %s (%s seed %d)" % [want, got, id, int(s.get("seed", 0))])
		print("[sumo] ring \"%s\" seed %d hash %s %s" % [a.name, a.arena_seed, got, "ok" if got == want else "MISMATCH"])
	return a

## A new round: the ring, the round number, the start order.
func _on_setup(s: Dictionary) -> void:
	setup = s
	if server == null:
		change_arena(_arena_from(s, bool(s.get("crumble", true))))
	outs.clear()
	_my_out_at = {}
	_duel_at = -1.0
	last_winner = -1
	for lv: SumoLocal in locals:
		lv.out = false
		lv.place = 0
	var spawn: PackedInt64Array = s.get("spawn", PackedInt64Array())
	fighters = {}
	for id in spawn:
		fighters[id] = true
	if server == null and spawn.has(Net.local_id):
		if _pred == null:
			_pred = SumoPhysics.SumoState.new()
		P.place(_pred, arena.spawn(spawn.find(Net.local_id), spawn.size()))
		_pred.frozen = true
		_offset = Vector3.ZERO
		_predicting = true
	_remote.clear()
	hud.new_round()
	if int(s.get("round", 1)) == 1:
		_music_i = (_music_i + 1) % MUSIC.size()
		_play_music()

func _on_out(id: int, by: int, place: int) -> void:
	if phase != SumoServer.Phase.FIGHT and place == 0:
		# A warm-up tumble: back in a moment.
		if is_local_id(id):
			Audio.flat("marble_fall", -8.0, 0.05)
		return
	_outs_seen += 1
	var duel_was := duel_time()
	outs[id] = place
	if server == null and alive_count() == 2 and _duel_at < 0.0:
		_duel_at = round_time
	var col := color_of(id)
	if by >= 0:
		if roster.has(by):
			roster[by].kos = int(roster[by].get("kos", 0)) + 1
		hud.feed("%s  ▸  %s" % [shown_name(by), shown_name(id)], color_of(by), col)
	else:
		hud.feed("%s fell" % shown_name(id), col)
	var lv := _local_by_id(id)
	if balls.has(id):
		var bpos := (balls[id] as SumoBall).position
		_sound_at("sumo_out", bpos, -3.0)
		if view != null:
			view.ko_shockwave(bpos, color_of(by) if by >= 0 else col)
	camera.punch(1.0 if by >= 0 else 0.55)
	if lv != null:
		lv.out = true
		lv.place = place
		if lv.slot == 0:
			_my_out_at = {"t": round_time, "place": place, "duel": duel_was, "by": by}
		Audio.flat("marble_fall", -4.0, 0.05)
		hud.big_for(lv, "OUT!  %s" % RaceHud.ordinal(place).to_upper(), UiTheme.ACCENT, 1.8)
		camera.add_trauma(0.3)
	var klv := _local_by_id(by)
	if klv != null:
		hud.big_for(klv, "KNOCKOUT!", Color("#ffd23f"), 1.2)
		if klv.slot == 0:
			SumoConfig.add_stat("kos")

func _on_round(winner: int, standings: Array, over: bool) -> void:
	_rounds_seen += 1
	last_winner = winner
	for st: Array in standings:
		var id := int(st[0])
		if roster.has(id):
			roster[id].wins = int(st[4])
			roster[id].kos = int(st[5])
	hud.round_over(winner, over)
	var lv := _local_by_id(winner)
	if lv != null:
		# The win moment: a fanfare (the match's is bigger) and a jolt.
		Audio.flat("sumo_champ" if over else "sumo_win", 0.0 if over else -1.0)
		camera.add_trauma(0.35)
	elif not is_couch() and not locals.is_empty() and fighters.has((locals[0] as SumoLocal).id) and winner >= 0:
		Audio.flat("sumo_lose", -3.0)
	else:
		Audio.flat("sumo_round", -2.0)
	if lv != null and lv.slot == 0:
		SumoConfig.add_stat("rounds")
		if over:
			SumoConfig.add_stat("matches")

func _on_peer_gone(id: int) -> void:
	if server != null:
		server.remove_player(id)

func _on_session_ended(reason: String) -> void:
	Settings.menu_notice = reason
	# From a party, back to the party view (the party has already closed
	# itself by now, so ask what it was when the match began).
	get_tree().change_scene_to_file.call_deferred(Party.START if _party else MENU)

func leave_match() -> void:
	if Party.leave_game():
		return
	Net.leave()
	Settings.menu_notice = ""
	get_tree().change_scene_to_file.call_deferred(MENU)

func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		SumoLocal.note_key(event)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		hud.toggle_pause()
		get_viewport().set_input_as_handled()
		return
	if paused:
		return
	if event.is_action_pressed("ui_accept") and server != null and (phase == SumoServer.Phase.WARMUP or phase == SumoServer.Phase.MATCH_END):
		server.skip()

# --- Drawing ------------------------------------------------------------------------------

func _process(delta: float) -> void:
	phase_left = maxf(0.0, phase_left - delta)
	_tremor_cd = maxf(0.0, _tremor_cd - delta)
	if server != null:
		phase_left = server.left
		round_time = server.round_time
		setup = server.setup
		_snap_tick = server.tick
		_pickup_kind = server.pickup_kind
		_pickup_pos = server.pickup_pos
	var clock := arena_clock()
	view.set_pickup(_pickup_kind, _pickup_pos)
	view.update_clock(clock, delta)
	# Once the shoving starts the names go (your arrow stays): the colours
	# and the board say who is who, eight names in a scrum are a blur, and
	# no half-faded text sits over the play (round 4).
	var fighting := phase == SumoServer.Phase.FIGHT and round_time > SumoServer.COUNTDOWN_TIME + 2.5
	var want_tags := 0.0 if fighting else 1.0
	_tag_alpha = lerpf(_tag_alpha, want_tags, 1.0 - exp(-3.0 * delta))
	_offset *= exp(-10.0 * delta)
	var points: Array = []
	for id: int in balls:
		var b: SumoBall = balls[id]
		var shown := _draw_state(id, delta)
		b.visible = not shown.is_empty() and (shown[0] as Vector3).y > -30.0
		if shown.is_empty():
			continue
		b.show_sumo(shown[0], shown[1], shown[2], shown[3], shown[4], shown[5], delta, float(shown[6]))
		b.place_labels(camera)
		var mine := _local_by_id(id) != null
		var a := _tag_alpha
		b.tag_alpha(0.0 if shown[3] or (b.crowded and not mine) else a)
		if not shown[3]:
			points.append(shown[0])
	_declutter_tags()
	camera.frame(arena.safe_radius(clock) + SumoArena.TILE * 0.5, points, delta)
	for i in range(locals.size()):
		_roll_sound(i, locals[i])
	if phase == SumoServer.Phase.COUNTDOWN:
		var n := int(ceil(phase_left))
		if n >= 1 and n <= 3 and n != _last_beep:
			_last_beep = n
			Audio.flat("race_beep_low", -4.0)
	else:
		_last_beep = -1

## The arena clock as this machine shows it: the host's own; a client's
## runs as far ahead as its predicted marble.
## The sudden-death share of knocks now, as the host has it (the round came
## down to two at _duel_at; clients learn it from the outs).
func sudden_share() -> float:
	if server != null:
		return server.sudden_share()
	if phase != SumoServer.Phase.FIGHT or _duel_at < 0.0:
		return 0.0
	return P.sudden(round_time - _duel_at)

## Seconds the final duel has run (-1: no duel).
func duel_time() -> float:
	if server != null:
		return server.round_time - server.duel_at if server.duel_at >= 0.0 and phase == SumoServer.Phase.FIGHT else -1.0
	return round_time - _duel_at if _duel_at >= 0.0 and phase == SumoServer.Phase.FIGHT else -1.0

func arena_clock() -> float:
	if server != null:
		return float(_snap_tick) * P.DT
	if _predicting:
		return float(_snap_tick + (_seq - _snap_ack)) * P.DT
	return float(_snap_tick + (_seq - _snap_seq)) * P.DT + Net.ping_ms() / 2000.0

## [pos, vel, ghost, falling, dash_cd, ram, iron] to draw a marble at, or [].
func _draw_state(id: int, delta: float) -> Array:
	if server != null:
		var r: SumoServer.Rec = server.players.get(id)
		if r == null or not r.in_round:
			return []
		return [r.st.pos, r.st.vel, r.st.ghost, not r.st.alive(), r.st.dash_cd, r.st.ram, r.st.iron]
	if id == Net.local_id and _predicting:
		return [_pred.pos + _offset, _pred.vel, _pred.ghost, not _pred.alive(), _pred.dash_cd, _pred.ram, _pred.iron]
	var rm: Dictionary = _remote.get(id, {})
	if rm.is_empty():
		return []
	var st: SumoPhysics.SumoState = rm.st
	var lead := clampf(float(_seq - _snap_ack) * P.DT if _predicting else float(_seq - int(rm.seq)) * P.DT + Net.ping_ms() / 2000.0, 0.0, 0.35)
	var want := st.pos + st.vel * lead
	if st.grounded and st.alive():
		want.y = maxf(want.y, st.pos.y - 0.2)
	var shown: Vector3 = rm.shown
	if bool(rm.get("fresh", false)) or shown.distance_to(want) > 4.0:
		shown = want
		rm.fresh = false
	else:
		shown = shown.lerp(want, 1.0 - exp(-14.0 * delta))
	rm.shown = shown
	return [shown, st.vel, st.ghost, not st.alive(), st.dash_cd, st.ram, st.iron]

## Live board: [id, name, colour, wins, kos, out, local] by wins.
func board() -> Array:
	var rows: Array = []
	for id: int in roster:
		var info: Dictionary = roster[id]
		var st := state_of(id)
		var gone := outs.has(id) or (st != null and st.out) or not fighters.has(id)
		rows.append([id, shown_name(id), int(info.color), int(info.get("wins", 0)), int(info.get("kos", 0)), gone, is_local_id(id), bool(info.bot)])
	rows.sort_custom(func(a: Array, b: Array) -> bool:
		if a[3] != b[3]:
			return a[3] > b[3]
		return a[0] < b[0])
	return rows

func alive_count() -> int:
	var n := 0
	for id: int in fighters:
		if not outs.has(id):
			n += 1
	return n

# --- Sound ----------------------------------------------------------------------------------

func _play_music() -> void:
	var track: String = MUSIC[_music_i]
	if not ResourceLoader.exists("res://assets/music/%s.wav" % track):
		track = "marble_loop"
	Audio.play_music(track)

func _sound_at(sound: String, pos: Vector3, db: float) -> void:
	# One screen for everyone: a little quieter towards the far side.
	var att := clampf(pos.length() / 6.0, 0.0, 4.0)
	Audio.flat(sound, db - att, 0.06)

func _roll_player() -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	var s: AudioStream = Audio.streams.get("marble_roll_loop")
	if s is AudioStreamWAV:
		var w := (s as AudioStreamWAV).duplicate() as AudioStreamWAV
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = int(w.get_length() * w.mix_rate)
		s = w
	p.stream = s
	p.bus = "SFX"
	p.volume_db = -80.0
	add_child(p)
	if s != null and DisplayServer.get_name() != "headless":
		p.play()
	return p

## Our own looping players (Audio.release_all only knows its own): stopped
## and emptied before a quit, or the mixer still holds their stream and its
## playback at exit (round 5: "2 ObjectDB instances leaked" after long runs).
func _stop_own_sounds() -> void:
	for p: AudioStreamPlayer in _roll:
		if is_instance_valid(p):
			p.stop()
			p.stream = null

func _roll_sound(i: int, lv: SumoLocal) -> void:
	if i >= _roll.size():
		return
	var p: AudioStreamPlayer = _roll[i]
	if not is_instance_valid(p) or not p.playing:
		return
	var st := state_of(lv.id)
	var want := -80.0
	if st != null and st.grounded and st.alive():
		var sp := Vector2(st.vel.x, st.vel.z).length()
		if sp > 0.4:
			want = -26.0 + clampf(sp / 14.0, 0.0, 1.0) * 14.0 - (5.0 if is_couch() else 0.0)
		p.pitch_scale = 0.7 + clampf(sp / 16.0, 0.0, 1.2) * 0.7
	p.volume_db = lerpf(p.volume_db, want, 0.2)

# --- Tests ------------------------------------------------------------------------------------

func _quit_summary() -> void:
	Settings.quit_after = 0.0
	var avg := _err_sum / maxf(1.0, _reconciles)
	var lv := locals[0]
	print("[sumo-summary] id %d arena %s phase %d snaps %d outs_seen %d rounds_seen %d dashes_sent %d out %s corrections %d/%d avg_err %.3f worst %.2f dropped %d fps %d rings_hash_ok %d/%d gen_ms_max %.0f" % [
		Net.local_id, arena.variant, phase, _snaps, _outs_seen, _rounds_seen, _dashes_sent, str(lv.out), _corrections, _reconciles, avg, _worst,
		Net.dropped_messages, Engine.get_frames_per_second(), _hash_ok, _hash_ok + _hash_bad, _gen_ms_max])
	if SumoConfig.human != "":
		print("[sumo-human] %s: %d input events sent, %d dashes reached the game, rolled %.0f m in %.0f s on the ring (%.1f m/s)" % [
			SumoConfig.human, human_events, _dashes_sent, human_rolled, human_secs, human_rolled / maxf(1.0, human_secs)])
	if server != null:
		print("[sumo-host-summary] " + server.summary())
		var line := []
		for row: Array in server.standings_now():
			line.append("%s%s %d (%d KO)" % [row[1], "(bot)" if row[3] else "", row[4], row[5]])
		print("[sumo-standings] " + ", ".join(line))
	_stop_own_sounds()
	Audio.quit_game()
