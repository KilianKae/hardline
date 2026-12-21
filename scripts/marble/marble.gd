extends Node3D
## The Dropline race scene, the same on every peer (scenes/marble.tscn).
## Builds the course (CourseDefs + MarbleView), the marbles, cameras and the
## HUD, and turns the host's messages into all of it.
##
## Who moves the marbles: the host's MarbleServer simulates every one (it
## is the only machine that may decide a knock). The host draws them
## straight from its own states. A client sends its pushes 60 times a
## second and predicts its own marble with the same MarblePhysics; when a
## snapshot says which input the host used last, the client rewinds its
## marble to the host's state there and replays the inputs since (knocking
## the other marbles where it estimates them), then eases the drawn marble
## over any difference. Other marbles are drawn by dead reckoning at the
## present moment, like Skidline's cars, so knocks line up with what you see.
## A couch race puts 2-4 players at the host on split screen: each pane is a
## SubViewport on the same 3D world with its own camera and HUD pane.

const MENU := "res://scenes/marble_menu.tscn"
const P := preload("res://scripts/marble/marble_physics.gd")
const SEND_REPEAT := 4
const HISTORY_KEEP := 180
const MUSIC := ["marble_loop", "race_loop_b"]

var course: MarbleCourse
var course_id := ""
var view: MarbleView
var server: MarbleServer
var hud: MarbleHud
var balls := {}          # id -> MarbleBall
var roster := {}         # id -> {name, color, pattern, bot, points}
var locals: Array[MarbleLocal] = []
var setup := {}
var phase := MarbleServer.Phase.WARMUP
var phase_left := 0.0
var race_time := 0.0
var paused := false
## Ids racing this course, with their host-given places (snapshots).
var places := {}
var main_camera: MarbleCamera

# Client prediction of this machine's marble.
var _seq := 0
var _history := {}       # seq -> [push, buttons]
var _pred: MarblePhysics.MarbleState
var _predicting := false
var _offset := Vector3.ZERO
var _snap_tick := 0
var _snap_ack := -1
var _snap_seq := 0
## Remote marbles (clients): id -> {st (host state), seq (our seq at arrival), shown, vel}.
var _remote := {}
var _tmp := MarblePhysics.MarbleState.new()
var _axes: Array = []
var _elapsed := 0.0
var _panes: Array = []
## Three players on split screen: the fourth quarter follows the leader.
var _watch_cam: MarbleCamera
var _watch_cont: SubViewportContainer
var _music_i := 0
var _roll: Array = []    # per local: AudioStreamPlayer
# Test stats.
var _snaps := 0
var _corrections := 0
var _worst := 0.0
var _err_sum := 0.0
var _reconciles := 0
var _finishes_seen := 0
var _cps_seen := 0
var _last_beep := -1

## Time to first fun (logged once: process seconds at the first GO and
## at your first knock).
var _went := false
var _first_knock := false
## Rivals going over the edge (made visible: a callout near you, the fall
## cam out of view). Per id: where it was last on the ground, and whether
## it is already over.
var fall_cam: MarbleFallCam
var _ground_at := {}
var _over := {}
var _fall_cam_id := -1
## Within this of your marble a rival's fall is in view: a callout instead.
const NEAR_FALL := 14.0
## This course's winner: [id, time] ([] until someone is home).
var _winner: Array = []

func _ready() -> void:
	print("[marble-time] race scene at %.1f s" % (Time.get_ticks_msec() / 1000.0))
	Settings.last_game = "marble"
	MarbleConfig.ensure()
	if not Net.active():
		Net.host_lan(Settings.port)
	_axes = MarbleCamera.screen_axes()
	var welcome: Dictionary = Net.welcome_state if Net.is_client() else {}
	if Net.is_host():
		server = MarbleServer.new(self)
		setup = server.setup
	else:
		setup = welcome.get("setup", {})
	_make_locals()
	_build_world(str(setup.get("course", CourseDefs.IDS[0])))
	main_camera = MarbleCamera.new()
	add_child(main_camera)
	main_camera.make_current()
	hud = MarbleHud.new()
	hud.race = self
	add_child(hud)
	_build_views()
	if not is_split():
		fall_cam = MarbleFallCam.new().setup(get_viewport().world_3d)
		hud.add_child(fall_cam)
		hud.move_child(fall_cam, 1)
	_check_geometry()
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
		for r: MarbleServer.Rec in server.players.values():
			roster[r.id] = {"name": r.name, "color": r.color, "pattern": r.pattern, "bot": r.bot, "points": r.points}
			_ball(r.id)
		_set_lan(course_id)
	for lv: MarbleLocal in locals:
		_roll.append(_roll_player())
	Net.set_dispatch(true)
	print("[marble] %s on %s (%d local player%s)" % ["hosting" if Net.is_host() else "joined", course_id, locals.size(), "" if locals.size() == 1 else "s"])

func _make_locals() -> void:
	locals.clear()
	var devices := Settings.couch_devices
	if Net.is_host() and devices.size() >= 2:
		for i in range(mini(devices.size(), 4)):
			locals.append(MarbleLocal.new(i, devices[i]))
	else:
		locals.append(MarbleLocal.new(0, ""))
	locals[0].id = Net.local_id
	locals[0].spectate_id = Net.local_id

func is_split() -> bool:
	return locals.size() > 1

func is_local_id(id: int) -> bool:
	return _local_by_id(id) != null

func _local_by_id(id: int) -> MarbleLocal:
	for lv: MarbleLocal in locals:
		if lv.id == id:
			return lv
	return null

## The rolling loops are this scene's own players, not Audio's pool: stop
## them before a quit, so the mixer lets go of them while Audio waits
## (a loop still playing at exit leaked its stream and playback).
func _stop_roll() -> void:
	for p: AudioStreamPlayer in _roll:
		p.stop()
		p.stream = null

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_stop_roll()

func _exit_tree() -> void:
	_stop_roll()
	_set_lan("")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Net.set_dispatch(false)
	Settings.save()

## LAN discovery: a hosting marble scene says so in its beacon.
func _set_lan(id: String) -> void:
	if not Net.is_host() and id != "":
		return
	if "game_tag" in Lan:
		Lan.set("game_tag", "marble" if id != "" else "")
		Lan.set("game_map", id)

# --- World ----------------------------------------------------------------------------

func _build_world(id: String) -> void:
	course_id = id if CourseDefs.has(id) else CourseDefs.IDS[0]
	course = CourseDefs.build(course_id)
	if view != null:
		view.queue_free()
	view = MarbleView.new().setup(course)
	add_child(view)
	move_child(view, 0)
	for lv: MarbleLocal in locals:
		if lv.camera != null:
			lv.camera.snap()
	if main_camera != null:
		main_camera.snap()

## Host and peers: the next course.
func change_course(id: String) -> void:
	if id == course_id:
		return
	_build_world(id)
	if Net.is_host():
		_set_lan(id)

func _ball(id: int) -> MarbleBall:
	if balls.has(id):
		return balls[id]
	var info: Dictionary = roster.get(id, {"name": "?", "color": 0, "pattern": 0, "bot": false})
	var lv := _local_by_id(id)
	var b := MarbleBall.new().setup(id, str(info.name), int(info.color), int(info.get("pattern", 0)), lv.slot if lv != null else -1)
	b.show_tag(lv == null or is_split())
	b.visible = false
	add_child(b)
	balls[id] = b
	return b

func _remove_ball(id: int) -> void:
	var b: MarbleBall = balls.get(id)
	if b != null:
		b.queue_free()
	balls.erase(id)
	_remote.erase(id)
	places.erase(id)

# --- Split screen ------------------------------------------------------------------------

func _build_views() -> void:
	if not is_split():
		locals[0].camera = main_camera
		hud.attach_single(locals[0])
		return
	var layer := CanvasLayer.new()
	layer.layer = 1
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)
	# The main view sits under the panes: it draws nothing.
	main_camera.cull_mask = 0
	var k := 0.85 if locals.size() == 2 else 0.62
	for lv: MarbleLocal in locals:
		var cont := SubViewportContainer.new()
		cont.stretch = true
		cont.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_child(cont)
		var svp := SubViewport.new()
		svp.world_3d = get_viewport().world_3d
		svp.gui_disable_input = true
		svp.handle_input_locally = false
		cont.add_child(svp)
		var cam := MarbleCamera.new()
		# Two tall panes: a little more course across; quarters: a little closer.
		cam.view_scale = 1.15 if locals.size() == 2 else 0.8
		svp.add_child(cam)
		cam.make_current()
		lv.camera = cam
		var hl := CanvasLayer.new()
		hl.layer = 10
		hl.scale = Vector2(k, k)
		svp.add_child(hl)
		var pane := hud.make_pane(lv)
		hl.add_child(pane)
		_panes.append([cont, svp, pane, k])
	if locals.size() == 3:
		_watch_cont = SubViewportContainer.new()
		_watch_cont.stretch = true
		_watch_cont.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_child(_watch_cont)
		var wvp := SubViewport.new()
		wvp.world_3d = get_viewport().world_3d
		wvp.gui_disable_input = true
		wvp.handle_input_locally = false
		_watch_cont.add_child(wvp)
		_watch_cam = MarbleCamera.new()
		_watch_cam.view_scale = 1.15
		wvp.add_child(_watch_cam)
		_watch_cam.make_current()
	_layout_panes()
	get_viewport().size_changed.connect(_layout_panes)

func _layout_panes() -> void:
	var sz := get_viewport().get_visible_rect().size
	var rects: Array[Rect2] = preload("res://scripts/race/race.gd").pane_rects(locals.size(), sz)
	for i in range(_panes.size()):
		var cont: SubViewportContainer = _panes[i][0]
		var pane: Control = _panes[i][2]
		var k: float = _panes[i][3]
		cont.position = rects[i].position
		cont.size = rects[i].size
		pane.position = Vector2.ZERO
		pane.size = rects[i].size / k
	if _watch_cont != null and rects.size() > 3:
		_watch_cont.position = rects[3].position
		_watch_cont.size = rects[3].size

## The leader's quarter on a 3-player split (empty Rect2 otherwise).
func watch_rect() -> Rect2:
	if _watch_cont == null:
		return Rect2()
	return Rect2(_watch_cont.position, _watch_cont.size)

# --- Simulation ------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_elapsed += delta
	if Settings.quit_after > 0.0 and _elapsed >= Settings.quit_after:
		_quit_summary()
		return
	_seq += 1
	# Every local player's push goes to the host (P1 and couch guests through
	# the loopback on the host machine).
	for lv: MarbleLocal in locals:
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

func _input_for(lv: MarbleLocal) -> Array:
	if Settings.bot and lv.slot == 0:
		return _autopilot(lv)
	if paused or lv.id == 0:
		return [Vector2.ZERO, 0]
	var s := lv.stick()
	var push: Vector2 = _axes[0] * s.x + _axes[1] * s.y
	var buttons := (P.BTN_RESET if lv.reset_held() else 0) | (P.BTN_HOP if lv.hop_held() else 0)
	return [push.limit_length(1.0), buttons]

var _auto: MarbleBot
func _autopilot(lv: MarbleLocal) -> Array:
	if _auto == null:
		_auto = MarbleBot.new(2)
	var st := _state_of(lv.id)
	if st == null:
		return [Vector2.ZERO, 0]
	var others: Array = []
	for id: int in places:
		var o := _state_of(id)
		if o != null:
			others.append(o)
	return [_auto.think(st, course, others, P.DT, _course_clock()), 0]

## Each local player's own input history (repeated for loss).
var _sent_by := {}
func _input_msg(lv: MarbleLocal, inp: Array) -> Array:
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
	return [Proto.MB_INPUT, _seq, data]

## The best state this machine has of a marble (host: authoritative;
## client: own prediction, others' last snapshot).
func _state_of(id: int) -> MarblePhysics.MarbleState:
	if server != null:
		var r: MarbleServer.Rec = server.players.get(id)
		return r.st if r != null and r.in_race else null
	if id == Net.local_id and _predicting:
		return _pred
	var rm: Dictionary = _remote.get(id, {})
	return rm.get("st")

## Client: one predicted step of our marble at our current seq.
func _predict_step(inp: Array) -> void:
	var k := _seq
	var t := float(_snap_tick + (k - _snap_ack)) * P.DT
	P.step(_pred, inp[0], P.DT, course, t, int(inp[1]))
	_knock_remotes(k, true)
	_local_events(locals[0], _pred)

## A knock we predicted on a remote marble, until the host's snapshots
## include it: the remote is drawn (and knocked again) with this much
## extra velocity from our seq `kick_seq` on, so a rival you hit flies at
## once instead of a round trip later.
const KICK_HOLD := 0.4

## Our predicted marble against where the others are at our seq `k`.
## `live`: a new step (not a replay), so a knock is remembered as a kick.
func _knock_remotes(k: int, live := false) -> void:
	for id: int in _remote:
		var rm: Dictionary = _remote[id]
		var st: MarblePhysics.MarbleState = rm.st
		if not st.solid():
			continue
		var lead := clampf(float(k - _snap_ack) * P.DT, 0.0, 0.4)
		_tmp.pos = st.pos + st.vel * lead + _kick_offset(rm, k)
		_tmp.vel = st.vel + (rm.kick_dv as Vector3 if _kicked(rm, k) else Vector3.ZERO)
		_tmp.fall = -1.0
		_tmp.ghost = 0.0
		_tmp.frozen = false
		var v0 := _pred.vel
		var hit := P.knock(_pred, _tmp, true)
		if hit > 0.0 and live:
			# Equal masses: the remote gains what we lost.
			var dv := v0 - _pred.vel
			dv.y = 0.0
			rm.kick_dv = (rm.kick_dv as Vector3 if _kicked(rm, k) else Vector3.ZERO) + dv
			rm.kick_seq = k
			if hit >= MarbleServer.BUMP_LOUD:
				# Our own knocks spark now; the host's word on them comes later.
				rm.fx_at = _elapsed
				_bump_fx(Net.local_id, id, hit)

## A predicted kick still waiting for the host (its seq is after the last acknowledged input).
func _kicked(rm: Dictionary, k: int) -> bool:
	var ks := int(rm.get("kick_seq", -1))
	return ks >= 0 and ks > _snap_ack and k > ks and float(k - ks) * P.DT < KICK_HOLD

## How far a kick has carried the remote by our seq `k`.
func _kick_offset(rm: Dictionary, k: int) -> Vector3:
	if not _kicked(rm, k):
		return Vector3.ZERO
	return (rm.kick_dv as Vector3) * (float(k - int(rm.kick_seq)) * P.DT)

func _trim_history() -> void:
	if _history.size() <= HISTORY_KEEP:
		return
	var cut := _seq - HISTORY_KEEP
	for k: int in _history.keys():
		if k < cut:
			_history.erase(k)

## Host: events of this machine's marbles (sounds, callouts) after the tick.
func _host_local_events() -> void:
	for lv: MarbleLocal in locals:
		var r: MarbleServer.Rec = server.players.get(lv.id)
		if r != null and r.in_race:
			_local_events(lv, r.st)

func _local_events(lv: MarbleLocal, st: MarblePhysics.MarbleState) -> void:
	var ev := st.events
	if phase == MarbleServer.Phase.RACING and lv.close.step(st, course, _elapsed):
		Audio.flat("marble_close", -3.0, 0.06)
		hud.big_for(lv, "CLOSE ONE!", Color("#ffd166"), 1.0, 0.75)
		print("[marble] close call %d at %.1f s" % [lv.close.count, race_time])
	if ev == 0:
		return
	if ev & P.EV_FALL:
		Audio.flat("marble_fall", -4.0, 0.05)
		hud.big_for(lv, "FELL OFF!", UiTheme.ACCENT, 1.2)
		if lv.camera != null:
			lv.camera.add_trauma(0.25)
	if ev & P.EV_RESPAWN:
		Audio.flat("marble_respawn", -6.0)
		if lv.camera != null:
			lv.camera.snap()
	if ev & P.EV_HOP:
		Audio.flat("marble_land", -8.0, 0.05, 1.55)
	if ev & P.EV_LAND:
		Audio.flat("marble_land", clampf(-16.0 + st.impact, -16.0, -3.0), 0.08)
		if lv.camera != null:
			lv.camera.add_trauma(clampf(st.impact / 40.0, 0.05, 0.3))
	if ev & P.EV_CHECKPOINT and phase == MarbleServer.Phase.RACING:
		Audio.flat("marble_checkpoint", -4.0)
		hud.big_for(lv, "CHECKPOINT %d" % st.cp, Color("#5ee06a"), 1.2)
		lv.cp = maxi(lv.cp, st.cp)
		if lv.slot == 0:
			view.mark_passed(st.cp)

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
			roster[id] = {"name": str(msg[2]), "color": int(msg[3]), "pattern": 0, "bot": bool(msg[4]), "points": 0}
			if not bool(msg[4]):
				hud.feed("%s joined" % str(msg[2]), Player.COLORS[clampi(int(msg[3]), 0, 7)])
			_ball(id)
		Proto.LEFT:
			var id := int(msg[1])
			if roster.has(id) and not bool(roster[id].bot):
				hud.feed("%s left" % str(roster[id].name), UiTheme.MUTED)
			roster.erase(id)
			_remove_ball(id)
		Proto.MB_LOOK_SET:
			var id := int(msg[1])
			if roster.has(id):
				roster[id].color = int(msg[2])
				roster[id].pattern = int(msg[3])
			if balls.has(id):
				(balls[id] as MarbleBall).set_look(int(msg[2]), int(msg[3]))
		Proto.MB_SNAP: _on_snap(msg)
		Proto.MB_FLOW: _on_flow(int(msg[1]), float(msg[2]))
		Proto.MB_SETUP: _on_setup(msg[1])
		Proto.MB_CHECK:
			_cps_seen += 1
			var lv := _local_by_id(int(msg[1]))
			if lv != null:
				lv.cp = maxi(lv.cp, int(msg[2]))
		Proto.MB_FINISH: _on_finish(int(msg[1]), int(msg[2]), float(msg[3]))
		Proto.MB_RESULTS: _on_results(msg[1], msg[2], bool(msg[3]))
		Proto.MB_FALL:
			var id := int(msg[1])
			if not is_local_id(id) and balls.has(id):
				_sound_at("marble_fall", (balls[id] as MarbleBall).position, -8.0)
		Proto.MB_BUMP:
			var ida := int(msg[1])
			var idb := int(msg[2])
			# A client already sparked the knocks it predicted itself.
			if server == null and (ida == Net.local_id or idb == Net.local_id):
				var other: Dictionary = _remote.get(idb if ida == Net.local_id else ida, {})
				if _elapsed - float(other.get("fx_at", -10.0)) < 0.6:
					return
			_bump_fx(ida, idb, float(msg[3]))

## A knock between two marbles: sound, sparks, flashes, a shake for the players in it.
func _bump_fx(ida: int, idb: int, speed: float) -> void:
	var a: MarbleBall = balls.get(ida)
	var b: MarbleBall = balls.get(idb)
	if a == null or b == null or not a.visible or not b.visible:
		return
	var mid := (a.position + b.position) * 0.5
	_sound_at("marble_knock", mid, clampf(-14.0 + speed * 1.2, -14.0, 0.0))
	view.burst(mid, a.color.lerp(b.color, 0.5), speed)
	var along := b.position - a.position
	a.hit(speed, along)
	b.hit(speed, along)
	if not _first_knock and (is_local_id(ida) or is_local_id(idb)):
		_first_knock = true
		print("[marble-time] first knock with you at %.1f s (%s)" % [Time.get_ticks_msec() / 1000.0, MarbleServer.Phase.keys()[phase]])
	for lv: MarbleLocal in locals:
		if (lv.id == ida or lv.id == idb) and lv.camera != null:
			lv.camera.add_trauma(clampf(speed / 30.0, 0.08, 0.4))

func _on_welcome(state: Dictionary) -> void:
	setup = state.get("setup", setup)
	var cid := str(setup.get("course", course_id))
	if cid != course_id:
		_build_world(cid)
	_check_geometry()
	for row: Array in state.get("roster", []):
		var id := int(row[0])
		roster[id] = {"name": str(row[1]), "color": int(row[2]), "pattern": int(row[3]), "bot": bool(row[4]), "points": int(row[6])}
		_ball(id)
	phase = int(state.get("phase", 0)) as MarbleServer.Phase
	phase_left = float(state.get("left", 0.0))
	race_time = float(state.get("race_time", 0.0))
	_snap_tick = int(state.get("tick", 0))
	if phase != MarbleServer.Phase.WARMUP:
		hud.feed("Race in progress: you roll in the next course", UiTheme.ACCENT_2)
	Net.send_to_host([Proto.MB_LOOK, Settings.color_pref, MarbleConfig.pattern])

func _on_snap(msg: Array) -> void:
	_snaps += 1
	_snap_tick = int(msg[1])
	race_time = float(msg[2])
	var seen := {}
	var mine: Array = []
	for row: Array in msg[3]:
		var id := int(row[0])
		if not roster.has(id):
			continue
		seen[id] = int(row[9])
		var lv := _local_by_id(id)
		if lv != null:
			lv.place = int(row[9])
		if server != null:
			continue
		if id == Net.local_id:
			mine = row
			continue
		var rm: Dictionary = _remote.get(id, {})
		if rm.is_empty():
			rm = {"st": MarblePhysics.MarbleState.new(), "shown": row[1], "fresh": true, "kick_dv": Vector3.ZERO, "kick_seq": -1}
			_remote[id] = rm
		MarbleServer.apply_row(rm.st, row)
		rm.seq = _seq
	places = seen
	if server != null:
		return
	for id: int in _remote.keys():
		if not seen.has(id):
			_remote.erase(id)
	if mine.is_empty():
		_predicting = false
		return
	_reconcile(mine)

## Rewind to the host's state at our acknowledged input, replay the rest.
func _reconcile(row: Array) -> void:
	var ack := int(row[8])
	_snap_ack = ack
	_snap_seq = _seq
	var before := _pred.pos if _predicting and _pred != null else Vector3.INF
	if _pred == null:
		_pred = MarblePhysics.MarbleState.new()
	MarbleServer.apply_row(_pred, row)
	_pred.slot = _grid_slot(Net.local_id)
	_predicting = true
	if ack >= 0:
		for k in range(ack + 1, _seq + 1):
			var inp: Array = _history.get(k, [Vector2.ZERO, 0])
			var t := float(_snap_tick + (k - ack)) * P.DT
			P.step(_pred, inp[0], P.DT, course, t, int(inp[1]))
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

func _grid_slot(id: int) -> int:
	var grid: PackedInt64Array = setup.get("grid", PackedInt64Array())
	var i := grid.find(id)
	return maxi(0, i)

func _on_flow(p: int, left: float) -> void:
	var old := phase
	phase = p as MarbleServer.Phase
	phase_left = left
	if phase == old:
		return
	match phase:
		MarbleServer.Phase.RACING:
			Audio.flat("race_beep_go", -2.0)
			hud.go()
			if not _went:
				_went = true
				print("[marble-time] first GO at %.1f s (%.1f s of game time in the race scene)" % [Time.get_ticks_msec() / 1000.0, _elapsed])
		MarbleServer.Phase.COUNTDOWN:
			hud.hide_results()

## A new course: the course (maybe new), the round, the grid.
func _on_setup(s: Dictionary) -> void:
	setup = s
	# A new match starts everyone on 0 (the host reset its points; ours
	# would show the old match's until the first results).
	if int(s.get("round", 1)) == 1:
		for id: int in roster:
			roster[id].points = 0
	change_course(str(s.get("course", course_id)))
	_check_geometry()
	view.mark_passed(0)
	_winner = []
	for lv: MarbleLocal in locals:
		lv.reset_course()
		if lv.camera != null:
			lv.camera.snap()
	var grid: PackedInt64Array = s.get("grid", PackedInt64Array())
	places = {}
	for i in range(grid.size()):
		places[grid[i]] = i + 1
	# Our marble waits on the grid, held, until the host lets go.
	if server == null and grid.has(Net.local_id):
		if _pred == null:
			_pred = MarblePhysics.MarbleState.new()
		var slot := grid.find(Net.local_id)
		P.place(_pred, course, course.grid(slot), slot)
		_pred.frozen = true
		_offset = Vector3.ZERO
		_predicting = true
	_remote.clear()
	hud.hide_results()
	_music_i = (_music_i + 1) % MUSIC.size()
	_play_music()

## A client: did we build the host's course? (the same id must give the
## same geometry; a mismatch means a different generator build).
func _check_geometry() -> void:
	if server != null or not setup.has("geo"):
		return
	var mine := course.geometry_hash()
	var theirs := str(setup.geo)
	print("[marble] course %s geometry %s, host %s: %s" % [course_id, mine, theirs, "match" if mine == theirs else "MISMATCH"])
	if mine != theirs:
		push_warning("Dropline: course %s differs from the host's (generator %s here, %s there)" % [course_id, CourseGen.VERSION, setup.get("gen", "?")])
		hud.feed("This course differs from the host's: update the game", Color("#ff6f61"))

func _on_finish(id: int, place: int, time: float) -> void:
	_finishes_seen += 1
	var name_s := display_name(id)
	var col: Color = Player.COLORS[clampi(int(roster.get(id, {}).get("color", 0)), 0, 7)]
	hud.feed("%s finished %s" % [name_s, MarbleHud.ordinal(place)], col)
	if place == 1:
		_winner = [id, time]
	var lv := _local_by_id(id)
	if lv == null:
		return
	lv.finish = time
	lv.finish_place = place
	lv.cp = course.gate_count()
	if place == 1:
		# The win: loud, gold, with confetti on the marble.
		Audio.flat("marble_win", -1.0)
		hud.big_for(lv, "YOU WIN!" if name_s == "YOU" else "%s WINS!" % name_s.to_upper(), UiTheme.ACCENT_2, 3.0, 1.5)
		if balls.has(id):
			var b: MarbleBall = balls[id]
			view.burst(b.position, Color("#ffd166"), 12.0)
			view.burst(b.position + Vector3(0, 0.6, 0), b.color, 9.0)
		if lv.camera != null:
			lv.camera.add_trauma(0.3)
	else:
		Audio.flat("marble_finish" if place <= 3 else "race_finish_lose", -2.0)
		hud.big_for(lv, "%s PLACE" % MarbleHud.ordinal(place).to_upper(), UiTheme.ACCENT_2, 2.4)
		# How close it was.
		if not _winner.is_empty():
			hud.big_for(lv, "%.2f s behind %s" % [time - float(_winner[1]), display_name(int(_winner[0]))], UiTheme.TEXT, 2.4, 0.6)
		print("[marble] you finished %s, %.2f s behind the winner" % [MarbleHud.ordinal(place), time - float(_winner[1]) if not _winner.is_empty() else 0.0])
	# Personal bests on the classic courses only (a fresh course is raced once).
	if lv.slot == 0 and CourseDefs.is_classic(course_id) and MarbleConfig.submit_time(course_id, time):
		hud.big_for(lv, "NEW BEST %s" % MarbleHud.clock(time), Color("#5ee06a"), 2.2)

func _on_results(rows: Array, standings: Array, final: bool) -> void:
	for st: Array in standings:
		var id := int(st[0])
		if roster.has(id):
			roster[id].points = int(st[3])
	hud.show_results(rows, standings, final)
	if final and not standings.is_empty():
		var winner := int(standings[0][0])
		var lv := _local_by_id(winner)
		Audio.flat("marble_win" if lv != null else "race_final_lap", -1.0 if lv != null else -2.0)
		if lv != null and lv.slot == 0:
			MarbleConfig.add_match_win()
		print("[marble] match winner %s" % str(standings[0][1]))
		_report_ladder(winner)

## A QUICK RACE match against bots alone has ended: the bots' level for the
## next quick race steps up after a win, down after two losses. Never for a
## race with other people, couch races, parties or a picked skill.
func _report_ladder(winner: int) -> void:
	if server == null or not MarbleConfig.quick or not MarbleConfig.adapting() or Party.active() or locals.size() != 1:
		return
	var bots := 0
	for id: int in roster:
		if bool(roster[id].get("bot", false)):
			bots += 1
		elif not is_local_id(id):
			return
	if bots == 0:
		return
	var won := winner == locals[0].id
	var was := SkillLadder.quick_skill(MarbleConfig.LADDER_ID)
	var level := SkillLadder.report(MarbleConfig.LADDER_ID, won)
	var names := ["easy", "normal", "hard"]
	print("[marble] quick match %s: bots now %s" % ["won" if won else "lost", names[level]])
	if level != was:
		hud.feed("Next match: %s bots" % names[level], UiTheme.ACCENT_2)

func _on_peer_gone(id: int) -> void:
	if server != null:
		server.remove_player(id)

func _on_session_ended(reason: String) -> void:
	Settings.menu_notice = reason
	get_tree().change_scene_to_file.call_deferred(MENU)

func leave_race() -> void:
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
	if event.is_action_pressed("ui_accept") and server != null and phase == MarbleServer.Phase.WARMUP:
		server.skip_warmup()

# --- Drawing ------------------------------------------------------------------------------

func _process(delta: float) -> void:
	if phase != MarbleServer.Phase.RACING or phase_left > 0.0:
		phase_left = maxf(0.0, phase_left - delta)
	if server != null:
		# The phase itself follows the FLOW messages (they trigger GO and the rest).
		phase_left = server.left
		race_time = server.race_time
		setup = server.setup
		_snap_tick = server.tick
	view.update_clock(_course_clock())
	_offset *= exp(-10.0 * delta)
	var in_now := {}
	for id: int in balls:
		var b: MarbleBall = balls[id]
		var shown := _draw_state(id, delta)
		b.visible = not shown.is_empty()
		if shown.is_empty():
			continue
		in_now[id] = true
		var gy := -INF
		if course != null:
			var st := _state_of(id)
			var idx := st.idx if st != null else course.nearest(shown[0], 0, 20, 20)
			gy = course.floor_at(idx)
		b.show_state(shown[0], shown[1], shown[2], shown[3], delta, gy)
	_declutter_tags(in_now)
	_watch_falls(delta)
	for i in range(locals.size()):
		var lv: MarbleLocal = locals[i]
		var target := lv.id if in_now.has(lv.id) else _spectate(lv)
		var b: MarbleBall = balls.get(target)
		if b != null and lv.camera != null:
			var st := _state_of(target)
			var falling := st != null and st.falling()
			lv.camera.follow(b.position, st.vel if st != null else Vector3.ZERO, falling, delta)
		elif lv.camera != null and course != null:
			lv.camera.follow(course.grid(0), Vector3.ZERO, false, delta)
		_roll_sound(i, lv)
	if _watch_cam != null:
		var lead := _leader()
		var lb: MarbleBall = balls.get(lead)
		var lst := _state_of(lead)
		if lb != null and lb.visible:
			_watch_cam.follow(lb.position, lst.vel if lst != null else Vector3.ZERO, lst != null and lst.falling(), delta)
		elif course != null:
			_watch_cam.follow(course.grid(0), Vector3.ZERO, false, delta)
	if is_split():
		main_camera.global_position = Vector3(0, -1000, 0)
	if phase == MarbleServer.Phase.COUNTDOWN:
		var n := int(ceil(phase_left))
		if n >= 1 and n <= 3 and n != _last_beep:
			_last_beep = n
			Audio.flat("race_beep_low", -4.0)
	else:
		_last_beep = -1

## The course clock as this machine shows it: the host's own; a client's
## runs as far ahead as its predicted marble (the sweepers it can hit).
func _course_clock() -> float:
	if server != null:
		return float(_snap_tick) * P.DT
	if _predicting:
		return float(_snap_tick + (_seq - _snap_ack)) * P.DT
	return float(_snap_tick + (_seq - _snap_seq)) * P.DT + Net.ping_ms() / 2000.0

## [pos, vel, ghost, falling] to draw a marble at, or [] (not racing).
func _draw_state(id: int, delta: float) -> Array:
	if server != null:
		var r: MarbleServer.Rec = server.players.get(id)
		if r == null or not r.in_race:
			return []
		return [r.st.pos, r.st.vel, r.st.ghost, r.st.falling()]
	if id == Net.local_id and _predicting:
		return [_pred.pos + _offset, _pred.vel, _pred.ghost, _pred.falling()]
	var rm: Dictionary = _remote.get(id, {})
	if rm.is_empty():
		return []
	var st: MarblePhysics.MarbleState = rm.st
	# Dead reckoning to the present: as far ahead as our own marble runs.
	var lead := clampf(float(_seq - _snap_ack) * P.DT if _predicting else float(_seq - int(rm.seq)) * P.DT + Net.ping_ms() / 2000.0, 0.0, 0.35)
	var want := st.pos + st.vel * lead + _kick_offset(rm, _seq)
	if st.grounded and not st.falling():
		want.y = maxf(want.y, st.pos.y - 0.2)
	var shown: Vector3 = rm.shown
	if bool(rm.get("fresh", false)) or shown.distance_to(want) > 4.0:
		shown = want
		rm.fresh = false
	else:
		shown = shown.lerp(want, 1.0 - exp(-14.0 * delta))
	rm.shown = shown
	return [shown, st.vel, st.ghost, st.falling()]

## Rivals that go over the edge: about 0.4 s after leaving it (2 m under
## the line: a jump never dips that far), a callout if it's near your
## marble, else the fall cam in the corner. Bots and other players alike.
func _watch_falls(delta: float) -> void:
	if course == null:
		return
	for id: int in balls:
		var st := _state_of(id)
		if st == null or is_local_id(id):
			continue
		var floor_y := course.floor_at(st.idx)
		if st.grounded:
			_ground_at[id] = st.pos
		if st.pos.y > floor_y - 0.6:
			_over.erase(id)
			continue
		if _over.has(id) or st.finished or phase != MarbleServer.Phase.RACING:
			continue
		# Over the side and under the deck (caught early, to see it go), or
		# well under the line anywhere (a jump never dips 2 m).
		var k := clampi(st.idx, 0, course.path.size() - 1)
		var d := course.dirs[k]
		var off := absf((st.pos - course.path[k]).dot(Vector3(-d.z, 0.0, d.x).normalized()))
		var over_side := not st.grounded and off > course.widths[k] * 0.5 + 0.3 and st.pos.y < floor_y - 0.8
		if not over_side and st.pos.y > floor_y - 2.0:
			continue
		_over[id] = true
		_rival_fell(id, _ground_at.get(id, st.pos))
	if fall_cam != null and fall_cam.showing() and phase != MarbleServer.Phase.RACING:
		fall_cam.hide_now()
	if fall_cam != null and fall_cam.showing():
		var b: MarbleBall = balls.get(_fall_cam_id)
		fall_cam.step(delta, b.position if b != null else Vector3.ZERO, b != null and b.visible)

func _rival_fell(id: int, at: Vector3) -> void:
	var who := display_name(id)
	var col: Color = Player.COLORS[clampi(int(roster.get(id, {}).get("color", 0)), 0, 7)]
	hud.feed("%s fell off" % who, col)
	var near := false
	for lv: MarbleLocal in locals:
		var mine := _state_of(lv.id)
		if mine != null and mine.pos.distance_to(at) < NEAR_FALL:
			near = true
			hud.big_for(lv, "%s FELL!" % who.to_upper(), col.lightened(0.3), 1.2, 0.6)
	if not near and fall_cam != null:
		fall_cam.show_fall(who, col, at)
		_fall_cam_id = id
	print("[marble] %s went over (%s) at %.1f s" % [who, "near you" if near else "fall cam", race_time])

## The match so far, best first: [rank, name, colour, points, mine] (the
## panel before a race: a grid order with "points now" read oddly).
func match_rows() -> Array:
	var ids: Array = places.keys() if not places.is_empty() else roster.keys()
	ids = ids.filter(func(id: int) -> bool: return roster.has(id))
	ids.sort_custom(func(a: int, b: int) -> bool:
		var pa := int(roster[a].get("points", 0))
		var pb := int(roster[b].get("points", 0))
		return pa > pb if pa != pb else display_name(a) < display_name(b))
	var rows: Array = []
	for i in range(ids.size()):
		var id: int = ids[i]
		rows.append([i + 1, display_name(id), int(roster[id].color), int(roster[id].get("points", 0)), is_local_id(id)])
	return rows

## A marble's name as this screen shows it: "YOU" for the one local
## player (couch races keep everyone's names). `fallback`: the name to use
## when the roster has none.
func display_name(id: int, fallback := "?") -> String:
	if locals.size() == 1 and is_local_id(id):
		return "YOU"
	return str(roster.get(id, {}).get("name", fallback))

## The results' headline: [text, it's good news for this screen]. Who won,
## and for the one local player how close it was.
func verdict(rows: Array, standings: Array, final: bool) -> Array:
	var solo := locals.size() == 1
	if final and not standings.is_empty():
		var top: Array = standings[0]
		if is_local_id(int(top[0])):
			return ["YOU WIN THE MATCH!" if solo else "%s WINS THE MATCH!" % str(top[1]).to_upper(), true]
		if solo:
			for i in range(standings.size()):
				if is_local_id(int(standings[i][0])):
					var behind := int(top[3]) - int(standings[i][3])
					return ["%s wins the match · you're %s, %d point%s behind" % [str(top[1]), MarbleHud.ordinal(i + 1).to_lower(), behind, "" if behind == 1 else "s"], false]
		return ["%s wins the match" % str(top[1]), false]
	if rows.is_empty():
		return ["", false]
	var first: Array = rows[0]
	if is_local_id(int(first[0])):
		var gap := ""
		if rows.size() > 1 and not bool(rows[1][6]):
			gap = " · %.2f s ahead of %s" % [float(rows[1][5]) - float(first[5]), str(rows[1][1])]
		return [("YOU WON THIS COURSE" if solo else "%s WON THIS COURSE" % str(first[1]).to_upper()) + gap, true]
	if solo:
		for rw: Array in rows:
			if is_local_id(int(rw[0])):
				if bool(rw[6]):
					return ["%s won · you didn't make it home" % str(first[1]), false]
				return ["%s won · you were %s, %.2f s behind" % [str(first[1]), MarbleHud.ordinal(int(rw[4])).to_lower(), float(rw[5]) - float(first[5])], false]
	return ["%s won this course" % str(first[1]), false]

func _spectate(lv: MarbleLocal) -> int:
	if places.has(lv.spectate_id) and balls.has(lv.spectate_id):
		return lv.spectate_id
	lv.spectate_id = _leader()
	return lv.spectate_id

## A marble right next to one placed ahead of it (not your own): its tag fades.
## Name tags that would overprint one already drawn fade out (a start
## grid or a pack shows a few readable names, not a mush). Tags are
## placed in order: your own marbles, then by place, so the leader of a
## clump keeps its name. Measured on the screen of the first camera:
## tags keep their size on screen, so the world distance that overlaps
## depends on the zoom.
func _declutter_tags(shown: Dictionary) -> void:
	var cam: Camera3D = main_camera
	if is_split() and not locals.is_empty() and locals[0].camera != null:
		cam = locals[0].camera
	if cam == null or not cam.is_inside_tree():
		return
	var vh := cam.get_viewport().get_visible_rect().size.y
	# A tag at 900 px: about 20 px tall and 12 px a letter (measured).
	var line := vh * 0.026
	var letter := vh * 0.0135
	var order: Array = []
	for id: int in shown:
		var b: MarbleBall = balls[id]
		if b.tag_shown():
			order.append(id)
	# Tags showing now go before hidden ones (then by place), so two marbles
	# swapping places in a pack don't swap which name shows every frame.
	order.sort_custom(func(a: int, c: int) -> bool:
		var ka := _tag_rank(a)
		var kc := _tag_rank(c)
		return ka < kc if ka != kc else a < c)
	# Every marble on screen, as a square round its disc: a tag over some
	# other marble reads as that marble's name (audit 3: "Glint" sat on the
	# purple marble, "Cobalt" on your own), so such a tag fades too.
	var discs := {}
	var cam_right := cam.global_basis.x
	for id: int in balls:
		var b: MarbleBall = balls[id]
		if not b.visible or cam.is_position_behind(b.global_position):
			continue
		var c := cam.unproject_position(b.global_position)
		var rr := c.distance_to(cam.unproject_position(b.global_position + cam_right * MarblePhysics.RADIUS))
		discs[id] = Rect2(c - Vector2(rr, rr), Vector2(rr, rr) * 2.0)
	var drawn: Array[Rect2] = []
	for id: int in order:
		var b: MarbleBall = balls[id]
		var at := b.tag_point()
		if cam.is_position_behind(at):
			b.crowded = false
			continue
		var p := cam.unproject_position(at)
		# With a gap round it: tags that just touch read as one word.
		var w := letter * (b.pname.length() + 2.5)
		var r := Rect2(p.x - w * 0.5, p.y - line * 0.8, w, line * 1.6)
		# A tag that's already hidden waits until it's clear by a margin, so
		# a shuffling pack doesn't blink its names on and off.
		var test := r.grow_individual(w * 0.25, line * 0.3, w * 0.25, line * 0.3) if b.crowded else r
		var hit := false
		if b.local_slot < 0:
			for o: Rect2 in drawn:
				if o.intersects(test):
					hit = true
					break
			if not hit:
				for oid: int in discs:
					if oid != id and (discs[oid] as Rect2).intersects(test):
						hit = true
						break
		b.crowded = hit
		if not hit:
			drawn.append(r)

func _tag_rank(id: int) -> int:
	var b: MarbleBall = balls[id]
	if b.local_slot >= 0:
		return -1
	return int(places.get(id, 99)) + (100 if b.crowded else 0)

## The marble in first place now (-1: none).
func _leader() -> int:
	var best := -1
	var bp := 99
	for id: int in places:
		if int(places[id]) < bp and balls.has(id):
			bp = int(places[id])
			best = id
	return best

func spectate_name(lv: MarbleLocal) -> String:
	var id := _spectate(lv)
	return str(roster.get(id, {}).get("name", ""))

## This local player has a marble in the current course.
func racing_local(lv: MarbleLocal) -> bool:
	return places.has(lv.id)

func racer_count() -> int:
	return places.size()

## The standings panel: [place, name, colour, match points, mine, finished-or-out].
func live_rows() -> Array:
	var rows: Array = []
	var ids: Array = places.keys()
	ids.sort_custom(func(a: int, b: int) -> bool: return int(places[a]) < int(places[b]))
	for id: int in ids:
		var info: Dictionary = roster.get(id, {})
		if info.is_empty():
			continue
		var st := _state_of(id)
		rows.append([int(places[id]), display_name(id), int(info.color), int(info.get("points", 0)), is_local_id(id), st != null and st.finished])
	return rows

# --- Sound ----------------------------------------------------------------------------------

func _play_music() -> void:
	var track: String = MUSIC[_music_i]
	if not ResourceLoader.exists("res://assets/music/%s.wav" % track):
		track = "race_loop_a"
	Audio.play_music(track)

## A sound from somewhere on the course: quieter the further it is from
## the nearest local player's marble.
func _sound_at(sound: String, pos: Vector3, db: float) -> void:
	var near := INF
	for lv: MarbleLocal in locals:
		var b: MarbleBall = balls.get(lv.id)
		if b != null and b.visible:
			near = minf(near, b.position.distance_to(pos))
		elif lv.camera != null:
			near = minf(near, 18.0)
	if near == INF:
		near = 18.0
	var att := clampf(near / 3.0, 0.0, 24.0)
	if att < 24.0:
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

func _roll_sound(i: int, lv: MarbleLocal) -> void:
	if i >= _roll.size():
		return
	var p: AudioStreamPlayer = _roll[i]
	if not p.playing:
		return
	var st := _state_of(lv.id)
	var want := -80.0
	if st != null and st.grounded and not st.falling():
		var sp := Vector2(st.vel.x, st.vel.z).length()
		if sp > 0.4:
			want = -24.0 + clampf(sp / 14.0, 0.0, 1.0) * 16.0 - (6.0 if is_split() else 0.0)
		p.pitch_scale = 0.7 + clampf(sp / 16.0, 0.0, 1.2) * 0.7
	p.volume_db = lerpf(p.volume_db, want, 0.2)

# --- Tests ------------------------------------------------------------------------------------

func _quit_summary() -> void:
	Settings.quit_after = 0.0
	var lv := locals[0]
	var avg := _err_sum / maxf(1.0, _reconciles)
	print("[marble-summary] id %d course %s phase %d snaps %d cps_seen %d finishes_seen %d place %d finish %.2f corrections %d/%d avg_err %.3f worst %.2f dropped %d fps %d" % [
		Net.local_id, course_id, phase, _snaps, _cps_seen, _finishes_seen, lv.place, lv.finish, _corrections, _reconciles, avg, _worst,
		Net.dropped_messages, Engine.get_frames_per_second()])
	for g: MarbleLocal in locals:
		if g.slot > 0:
			print("[marble-guest] P%d %s id %d place %d finish %.2f" % [g.slot + 1, g.device, g.id, g.place, g.finish])
	if server != null:
		print("[marble-host-summary] " + server.summary())
		var line := []
		for row: Array in server.standings_now():
			line.append("%s%s %d" % [row[1], "(bot)" if row[4] else "", row[3]])
		print("[marble-standings] " + ", ".join(line))
	_stop_roll()
	Audio.quit_game()
