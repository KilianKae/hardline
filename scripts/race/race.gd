extends Node2D
## The Skidline race scene, the same on every peer (scenes/race.tscn). Builds
## the track (TrackDefs) and turns the host's messages into cars, laps,
## items and screens. Owned cars (this peer's own, and on the host its bots)
## are simulated here and reported 30 times a second; the host's RaceServer
## receives every report through the Net loopback, like the shooter's
## MatchServer. Between races the world is rebuilt in place (change_track).
## A couch race puts 2-4 players at this machine (RaceLocal) on split
## screen: each pane is a SubViewport on the same world with its own camera
## and HUD; the extra players are host-driven guests, like bots.

const MENU := "res://scenes/race_menu.tscn"
const STATE_INTERVAL := 1.0 / 30.0
const RESET_GHOST := 1.5
## Cars pass through each other for this long after lights out (no grid
## pile-up), then the pack is solid: the first corner is a scrap.
const START_GHOST := 1.0
## Pressing throttle inside the final countdown beat grants a launch boost.
const START_BOOST_WINDOW := 1.25
const START_BOOST_TIME := 0.85
## How long a reset keeps its flag on the state messages (s).
const RESET_RESEND := 0.25
const MUSIC := ["race_loop_a", "race_loop_b"]

var track: RaceTrack
var track_id := ""
var view: RaceTrackView
var items: RaceItems
var fx: RaceFx
var hud: RaceHud
var camera: RaceCamera
var server: RaceServer
var cars := {}           # id -> RaceCar
var bots := {}           # id -> RaceBot (host)
## Local cars on autopilot (finished, or --bot test runs): id -> RaceBot.
## Kept apart from `bots` so a player's own car is theirs again next race.
var _autopilot := {}
var roster := {}         # id -> {name, color, body, bot, cup}
## The players at this machine (P1 first); local_car is P1's car.
var locals: Array[RaceLocal] = []
var local_car: RaceCar
var setup := {}
var phase := RaceServer.Phase.WARMUP
var phase_left := 0.0
var race_time := 0.0
var laps := 3
var mode := "race"
var collisions := true
var medals := PackedFloat32Array()
var paused := false

var _state_in := 0.0
var _seq := 0
var _reset_pending := {}
var _inp := CarPhysics.CarInput.new()
var _clock_offset := 0.0
var _clock_ready := false
## Ghost (Time Trial, P1): recording of the current lap and playback of the best.
var _rec := PackedVector3Array()
var _rec_t := 0.0
var _ghost := PackedVector3Array()
var _ghost_car: GhostCar
var _elapsed := 0.0
var _finishes_seen := 0
const LADDER_ID := "race"
var _ladder_done := false
## Time to first fun (logged once): scene open, lights out, first mini-turbo.
var _opened_ms := 0
var _go_logged := false
## When the lights went out, and whether your first bump was logged.
var _go_ms := 0
var _bump_logged := false
var _take_logged := false
var _grid_place := 0
var _first_turbo_logged := false
var _soak_in := 60.0
## Paint jobs unlocked when the race opened (new ones are announced).
var _paints_had: Array[int] = []
## Split screen: [container, subviewport, hud canvas, hud scale] per pane.
var _panes: Array = []
var _snaps := 0
var _music_i := 0

func _ready() -> void:
	_opened_ms = Time.get_ticks_msec()
	print("[race] timing: scene opened %.1f s after launch" % (_opened_ms / 1000.0))
	Settings.last_game = "race"
	if not Net.active():
		Net.host_lan(Settings.port)
	# Tests: race this session as a quick race on the ladder (never saved in
	# automated runs).
	if "--race-ladder" in OS.get_cmdline_user_args():
		RaceServer.ladder = true
	var welcome: Dictionary = Net.welcome_state if Net.is_client() else {}
	if Net.is_host():
		server = RaceServer.new(self)
		setup = server.setup
	else:
		setup = welcome.get("setup", {})
	_apply_setup_rules(setup)
	_make_locals()
	_paints_had = RaceRecords.unlocked_paints()
	_build_world(str(setup.get("track", "greenhill")))
	var tags := TagLayer.new()
	tags.race = self
	add_child(tags)
	camera = RaceCamera.new()
	add_child(camera)
	camera.make_current()
	camera.position = track.grid(0)[0]
	hud = RaceHud.new()
	hud.race = self
	add_child(hud)
	_build_views()
	_music_i = randi() % MUSIC.size()
	Audio.play_music(MUSIC[_music_i])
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
	Net.set_dispatch(true)
	print("[race] %s on %s (%s, %d laps, %d local player%s)" % ["hosting" if Net.is_host() else "joined", track_id, mode, laps, locals.size(), "" if locals.size() == 1 else "s"])

## P1, and on a couch host the guests (Settings.couch_devices, 2-4 devices;
## Time Trial stays solo).
func _make_locals() -> void:
	locals.clear()
	var devices := Settings.couch_devices
	if Net.is_host() and mode != "trial" and devices.size() >= 2:
		for i in range(mini(devices.size(), 4)):
			locals.append(RaceLocal.new(i, devices[i]))
	else:
		locals.append(RaceLocal.new(0, ""))
	locals[0].id = Net.local_id
	locals[0].spectate_id = Net.local_id

func is_split() -> bool:
	return locals.size() > 1

## The local player driving this car, or null.
func local_of(car: RaceCar) -> RaceLocal:
	if car == null or car.local_slot < 0 or car.local_slot >= locals.size():
		return null
	return locals[car.local_slot]

func is_local_id(id: int) -> bool:
	return _local_by_id(id) != null

func _local_by_id(id: int) -> RaceLocal:
	for lv: RaceLocal in locals:
		if lv.id == id:
			return lv
	return null

# --- Split screen -----------------------------------------------------------------------

func _build_views() -> void:
	if not is_split():
		locals[0].camera = camera
		hud.attach(locals[0])
		return
	var layer := CanvasLayer.new()
	layer.layer = 1
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)
	# Each pane listens for its own player; the hidden main view draws nothing.
	get_viewport().audio_listener_enable_2d = false
	var k := 0.85 if locals.size() == 2 else 0.62
	for lv: RaceLocal in locals:
		var cont := SubViewportContainer.new()
		cont.stretch = true
		cont.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_child(cont)
		var svp := SubViewport.new()
		svp.world_2d = get_viewport().world_2d
		svp.audio_listener_enable_2d = true
		svp.gui_disable_input = true
		svp.handle_input_locally = false
		cont.add_child(svp)
		var cam := RaceCamera.new()
		cam.view_scale = 0.84 if locals.size() == 2 else 0.64
		svp.add_child(cam)
		cam.make_current()
		cam.position = track.grid(lv.slot)[0]
		lv.camera = cam
		var hl := CanvasLayer.new()
		hl.layer = 10
		hl.scale = Vector2(k, k)
		svp.add_child(hl)
		var canvas := hud.make_pane(lv)
		hl.add_child(canvas)
		_panes.append([cont, svp, canvas, k])
	hud.attach(null)
	_layout_panes()
	get_viewport().size_changed.connect(_layout_panes)

## Two players side by side; three or four in quarters (with three, the
## fourth quarter shows the whole field).
static func pane_rects(n: int, sz: Vector2) -> Array[Rect2]:
	var g := 3.0
	var out: Array[Rect2] = []
	var hw := (sz.x - g) * 0.5
	var hh := (sz.y - g) * 0.5
	if n == 2:
		out.append(Rect2(0, 0, hw, sz.y))
		out.append(Rect2(hw + g, 0, hw, sz.y))
	else:
		out.append(Rect2(0, 0, hw, hh))
		out.append(Rect2(hw + g, 0, hw, hh))
		out.append(Rect2(0, hh + g, hw, hh))
		out.append(Rect2(hw + g, hh + g, hw, hh))
	return out

func _layout_panes() -> void:
	var sz := get_viewport().get_visible_rect().size
	var rects := pane_rects(locals.size(), sz)
	for i in range(_panes.size()):
		var cont: SubViewportContainer = _panes[i][0]
		var canvas: Control = _panes[i][2]
		var k: float = _panes[i][3]
		cont.position = rects[i].position
		cont.size = rects[i].size
		canvas.position = Vector2.ZERO
		canvas.size = rects[i].size / k

func _exit_tree() -> void:
	Lan.race_track = ""
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Net.set_dispatch(false)
	Settings.save()

func _apply_setup_rules(s: Dictionary) -> void:
	laps = int(s.get("laps", 3))
	mode = str(s.get("mode", "race"))
	collisions = bool(s.get("collisions", true))

# --- World --------------------------------------------------------------------------

func _build_world(id: String) -> void:
	track_id = id
	if Net.is_host():
		Lan.race_track = id
	track = TrackDefs.build(id)
	var want := int(setup.get("shape", 0))
	if want != 0 and setup.get("track", "") == id and track.shape() != want:
		push_warning("[race] %s built differently here than on the host (%d, host %d)" % [id, track.shape(), want])
		print("[race] track shape differs from host: ", id)
	if view != null:
		view.queue_free()
	view = RaceTrackView.new().setup(track)
	add_child(view)
	move_child(view, 0)
	if fx == null:
		fx = RaceFx.new()
		add_child(fx)
	fx.setup_track(track)
	if items == null:
		items = RaceItems.new().setup(self)
		add_child(items)
	else:
		items.reset_track()
	medals = PackedFloat32Array()
	if mode == "trial":
		medals = RaceRecords.medal_times(track)
	_ghost = RaceRecords.load_ghost(track_id) if mode == "trial" else PackedVector3Array()
	if _ghost_car == null:
		_ghost_car = GhostCar.new()
		add_child(_ghost_car)
	_ghost_car.visible = false
	for car: RaceCar in cars.values():
		car.new_track(track, track.grid(0)[2])
	if camera != null:
		camera.position = track.grid(0)[0]

## Host and peers: the next race is on another track.
func change_track(id: String) -> void:
	if id == track_id:
		return
	_build_world(id)

# --- Cars ------------------------------------------------------------------------------

func _make_car(id: int) -> RaceCar:
	if cars.has(id):
		return cars[id]
	var info: Dictionary = roster.get(id, {"name": "?", "color": 0, "body": 0, "bot": false, "paint": 0})
	var lv := _local_by_id(id)
	var car := RaceCar.new()
	car.local_slot = lv.slot if lv != null else -1
	car.setup(self, id, str(info.name), int(info.color), int(info.body), bool(info.bot))
	car.set_look(int(info.color), int(info.body), int(info.get("paint", 0)))
	car.is_local = id == Net.local_id
	car.owned = car.is_local or (Net.is_host() and Net.is_bot(id))
	car.new_track(track, track.grid(0)[2])
	cars[id] = car
	add_child(car)
	if lv != null:
		lv.car = car
		lv.spectate_id = id
	if car.is_local:
		local_car = car
	if car.owned and Net.is_host() and Net.is_bot(id) and lv == null:
		bots[id] = RaceBot.new(car, bot_skill())
	# Warm-up: owned cars drive at once from a free grid box. A host bot
	# that fills a seat mid-race waits for the next start like a human.
	var grid: PackedInt64Array = setup.get("grid", PackedInt64Array())
	if car.owned and phase != RaceServer.Phase.WARMUP and not grid.has(id):
		car.visible = false
	elif car.owned:
		var slot := _grid_slot(id)
		var g: Array = track.grid(slot)
		car.place_at(g[0], g[1], g[2])
		car.ghost_time = RESET_GHOST
	else:
		car.visible = false
	return car

func _grid_slot(id: int) -> int:
	var grid: PackedInt64Array = setup.get("grid", PackedInt64Array())
	var i := grid.find(id)
	if i >= 0:
		return i
	var ids := cars.keys()
	ids.sort()
	return maxi(0, ids.find(id)) % 8

func _remove_car(id: int) -> void:
	var car: RaceCar = cars.get(id)
	if car != null:
		car.queue_free()
	cars.erase(id)
	bots.erase(id)
	_autopilot.erase(id)
	var lv := local_of(car)
	if lv != null:
		lv.car = null
	if car == local_car:
		local_car = null

func owned_cars() -> Array:
	var out: Array = []
	for car: RaceCar in cars.values():
		if car.owned and car.visible:
			out.append(car)
	return out

func racing_now() -> bool:
	return phase == RaceServer.Phase.RACING

## A message on behalf of an owned car (the local one, or a host bot).
func send_for(car: RaceCar, msg: Array, reliable := true) -> void:
	if car.is_local:
		Net.send_to_host(msg, reliable)
	elif Net.is_host() and Net.is_bot(car.id):
		Net.send_from(car.id, msg, reliable)

## Puts an owned car back on the road where it left it (R / stuck bots).
func reset_car(car: RaceCar) -> void:
	if not car.owned:
		return
	var s := car.tracker.s - 40.0
	car.place_at(track.at(s, 0.0), track.angle_at(s), s)
	car.ghost_time = RESET_GHOST
	car.stats.resets += 1
	_reset_pending[car.id] = RESET_RESEND
	if local_of(car) != null:
		Audio.flat("race_wrong_way", -14.0, 0.0, 1.6)

# --- Simulation ------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_elapsed += delta
	if Settings.quit_after > 0.0 and _elapsed >= Settings.quit_after:
		_quit_summary()
		return
	var frozen := phase == RaceServer.Phase.COUNTDOWN
	if is_split():
		_device_buttons()
	var others_all: Array = []
	for car: RaceCar in cars.values():
		if car.visible:
			others_all.append(car)
	for car: RaceCar in owned_cars():
		var others: Array = []
		if collisions:
			for o: RaceCar in others_all:
				if o != car:
					others.append(o)
		var inp := _input_for(car, delta, others)
		if frozen:
			var lv := local_of(car)
			if lv != null and not Settings.bot:
				var gas := inp.throttle > 0.3
				if Settings.auto_gas and lv.slot == 0:
					gas = Input.get_action_strength("race_gas") > 0.3
				if gas:
					if phase_left <= START_BOOST_WINDOW:
						if lv.start_boost == 0:
							lv.start_boost = 1
					else:
						lv.start_boost = -1
				else:
					lv.start_boost = 0
			car.st.vel = Vector2.ZERO
			inp.throttle = 0.0
		var top := 1.0
		if bots.has(car.id):
			top = (bots[car.id] as RaceBot).top_mult()
		car.simulate(delta, inp, others, top)
		if frozen:
			var g: Array = track.grid(_grid_slot(car.id))
			car.st.pos = g[0]
			car.st.rot = g[1]
			car.st.vel = Vector2.ZERO
			car.position = g[0]
	_state_in -= delta
	if _state_in <= 0.0:
		_state_in += STATE_INTERVAL
		_seq += 1
		for car: RaceCar in owned_cars():
			send_for(car, car.state_msg(_seq, _reset_pending.has(car.id)), false)
		# The reset flag rides on every state message for a moment: the
		# messages are unreliable, and the host refuses the jump without it.
		for id: int in _reset_pending.keys():
			_reset_pending[id] = float(_reset_pending[id]) - STATE_INTERVAL
			if float(_reset_pending[id]) <= 0.0:
				_reset_pending.erase(id)
	if server != null:
		_update_rubber_bands()
		server.tick(delta)
	_local_checks(delta)

## Split screen: each player's item, reset and horn buttons on their device.
func _device_buttons() -> void:
	for lv: RaceLocal in locals:
		var car := lv.car
		var item := lv.pressed("item")
		var reset := lv.pressed("reset")
		var horn := lv.pressed("horn")
		if car == null or not car.visible or paused or Settings.bot:
			continue
		if item and racing_now():
			use_item(car)
		if reset and phase in [RaceServer.Phase.RACING, RaceServer.Phase.WARMUP]:
			reset_car(car)
		if horn:
			send_for(car, [Proto.R_HORN, car.body % 3])

func _input_for(car: RaceCar, dt: float, others: Array) -> CarPhysics.CarInput:
	var lv := local_of(car)
	var auto: bool = bots.has(car.id) if lv == null else (Settings.bot or car.finished or car.flags & RaceCar.F_FINISHED != 0)
	if auto:
		var b: RaceBot = bots.get(car.id) if lv == null else _autopilot.get(car.id)
		if b == null:
			b = RaceBot.new(car, 2 if Settings.bot else 1)
			_autopilot[car.id] = b
		var inp := b.think(dt, self, others)
		if racing_now() and car.item >= 0 and b.item_decision(dt, self, others):
			use_item(car)
		if car.flags & RaceCar.F_OUT != 0:
			inp.throttle *= 0.6
		return inp
	_inp.clear()
	if paused or hud.blocks_input() or lv == null:
		return _inp
	lv.read(_inp)
	if Settings.auto_gas and lv.slot == 0 and _inp.brake < 0.2:
		_inp.throttle = 1.0
	return _inp

func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key != null and key.keycode == KEY_SHIFT and key.location == KEY_LOCATION_RIGHT:
		RaceLocal.right_shift = key.pressed

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		hud.toggle_pause()
		get_viewport().set_input_as_handled()
		return
	if paused:
		return
	if is_split():
		if event.is_action_pressed("ui_accept") and server != null and phase == RaceServer.Phase.WARMUP:
			server.skip_warmup()
		return
	if event.is_action_pressed("race_item") and local_car != null and racing_now():
		use_item(local_car)
	elif event.is_action_pressed("race_reset") and local_car != null and phase in [RaceServer.Phase.RACING, RaceServer.Phase.WARMUP]:
		reset_car(local_car)
	elif event.is_action_pressed("race_horn") and local_car != null:
		Net.send_to_host([Proto.R_HORN, Settings.car_body % 3])
	elif event.is_action_pressed("ui_accept") and server != null and phase == RaceServer.Phase.WARMUP:
		server.skip_warmup()
	elif event.is_action_pressed("race_spectate_next") and spectating(locals[0]):
		_cycle_spectate(1)
	elif event.is_action_pressed("race_spectate_prev") and spectating(locals[0]):
		_cycle_spectate(-1)

func spectating(lv: RaceLocal) -> bool:
	return lv.car == null or not lv.car.visible or lv.car.flags & RaceCar.F_OUT != 0

func _cycle_spectate(dir: int) -> void:
	var lv := locals[0]
	var ids: Array = []
	for car: RaceCar in cars.values():
		if car.visible and car.flags & RaceCar.F_OUT == 0:
			ids.append(car.id)
	if ids.is_empty():
		return
	ids.sort()
	var i := ids.find(lv.spectate_id)
	lv.spectate_id = ids[(i + dir + ids.size()) % ids.size()]

func use_item(car: RaceCar) -> void:
	if car.item < 0 or car.st.spin > 0.0:
		return
	var kind := car.item
	match kind:
		RaceItems.NITRO, RaceItems.TRIPLE:
			car.st.boost = maxf(car.st.boost, RaceItems.NITRO_TIME)
			fx_boost(car)
			if kind == RaceItems.TRIPLE:
				car.item_count -= 1
				if car.item_count <= 0:
					car.item = -1
			else:
				car.item = -1
		RaceItems.SHIELD:
			car.shield = RaceItems.SHIELD_TIME
			car.item = -1
		_:
			car.item = -1
	send_for(car, [Proto.R_USE, kind, car.st.pos, car.st.rot])
	var lv := local_of(car)
	if lv != null:
		hud.item_used(lv)

func hazard_hit(car: RaceCar, kind: int) -> void:
	if car.shield > 0.0:
		car.shield = 0.0
		Audio.at("race_shield_pop", car.position, -2.0)
		return
	if CarPhysics.spin_immune(car.st):
		return
	CarPhysics.spin_out(car.st, kind == RaceItems.SPIN_ROCKET)
	car.stats.spins += 1
	Audio.at("race_spin", car.position, -3.0)
	_trauma(car, 0.5)

## Camera shake for whichever local player drives this car.
func _trauma(car: RaceCar, amount: float) -> void:
	var lv := local_of(car)
	if lv != null and lv.camera != null:
		lv.camera.add_trauma(amount)

func _punch(car: RaceCar, amount: float) -> void:
	var lv := local_of(car)
	if lv != null and lv.camera != null:
		lv.camera.punch(amount)

func _update_rubber_bands() -> void:
	if not racing_now() or laps <= 0 or mode != "race":
		return
	var best_human := -INF
	for car: RaceCar in cars.values():
		if not car.bot:
			best_human = maxf(best_human, car.tracker.distance() if car.owned else car.dist)
	if best_human == -INF:
		return
	for id: int in bots:
		var car: RaceCar = cars.get(id)
		if car == null or car.local_slot >= 0:
			continue
		var mine := car.tracker.distance()
		(bots[id] as RaceBot).update_rubber(best_human - mine, mine / maxf(1.0, laps * track.length))

## Each local car's own checks: lap clock, wrong way, ghost recording (P1).
func _local_checks(delta: float) -> void:
	for lv: RaceLocal in locals:
		var car := lv.car
		if car == null or not car.visible or not racing_now() or car.finished:
			continue
		lv.lap_clock += delta
		if lv.slot == 0 and not _take_logged and car.place > 0:
			if _grid_place == 0:
				_grid_place = car.place
			elif car.place < _grid_place:
				_take_logged = true
				print("[race] timing: first place gained (%d -> %d) %.1f s after lights out" % [_grid_place, car.place, (Time.get_ticks_msec() - _go_ms) / 1000.0])
		var against := track.tangent_at(car.tracker.s).dot(car.st.vel) < -60.0
		lv.wrong_way = lv.wrong_way + delta if against else maxf(0.0, lv.wrong_way - delta * 2.0)
		if lv.wrong_way > 1.0 and not lv.wrong_shown:
			lv.wrong_shown = true
			Audio.flat("race_wrong_way", -6.0)
		elif lv.wrong_way <= 0.0:
			lv.wrong_shown = false
		if mode == "trial" and lv.slot == 0:
			_rec_t += delta
			if _rec_t >= 1.0 / RaceRecords.GHOST_RATE:
				_rec_t -= 1.0 / RaceRecords.GHOST_RATE
				_rec.append(Vector3(car.st.pos.x, car.st.pos.y, car.st.rot))
	_ghost_step()

func _ghost_step() -> void:
	if _ghost.is_empty() or mode != "trial" or not racing_now() or local_car == null or local_car.tracker.crossings < 1:
		_ghost_car.visible = false
		return
	var f := locals[0].lap_clock * RaceRecords.GHOST_RATE
	var i := int(f)
	if i >= _ghost.size() - 1:
		_ghost_car.visible = false
		return
	var a := _ghost[i]
	var b := _ghost[i + 1]
	var k := f - i
	_ghost_car.visible = true
	_ghost_car.position = Vector2(a.x, a.y).lerp(Vector2(b.x, b.y), k)
	_ghost_car.rot = lerp_angle(a.z, b.z, k)

## Trial: start over from the grid (solo practice).
func restart_trial() -> void:
	if local_car == null or mode != "trial":
		return
	var g: Array = track.grid(0)
	local_car.place_at(g[0], g[1], g[2])
	local_car.ghost_time = 0.3
	_reset_pending[local_car.id] = RESET_RESEND
	locals[0].lap_clock = 0.0
	_rec.clear()

# --- Messages -------------------------------------------------------------------------

func _on_message(from: int, msg: Array) -> void:
	var kind: int = msg[0]
	if server != null and kind in Proto.FROM_CLIENT:
		server.handle(from, msg)
		return
	match kind:
		Proto.WELCOME: _on_welcome(msg[3])
		Proto.JOINED:
			roster[int(msg[1])] = {"name": str(msg[2]), "color": int(msg[3]), "body": 0, "bot": bool(msg[4]), "cup": 0, "paint": 0}
			if phase == RaceServer.Phase.WARMUP or (Net.is_host() and Net.is_bot(int(msg[1]))):
				_make_car(int(msg[1]))
			if not bool(msg[4]):
				hud.feed("%s joined" % str(msg[2]), Player.COLORS[clampi(int(msg[3]), 0, 7)])
		Proto.LEFT:
			var id := int(msg[1])
			if roster.has(id) and not bool(roster[id].bot):
				hud.feed("%s left" % str(roster[id].name), UiTheme.MUTED)
			roster.erase(id)
			_remove_car(id)
		Proto.R_LOOK_SET:
			var id := int(msg[1])
			if roster.has(id):
				roster[id].color = int(msg[2])
				roster[id].body = int(msg[3])
				roster[id].paint = int(msg[4])
			if cars.has(id):
				(cars[id] as RaceCar).set_look(int(msg[2]), int(msg[3]), int(msg[4]))
		Proto.R_SNAP: _on_snap(msg)
		Proto.R_FLOW: _on_flow(int(msg[1]), float(msg[2]))
		Proto.R_SETUP: _on_setup(msg[1])
		Proto.R_LAP: _on_lap(int(msg[1]), int(msg[2]), float(msg[3]), float(msg[4]))
		Proto.R_FINISH: _on_finish(int(msg[1]), int(msg[2]), float(msg[3]), float(msg[4]))
		Proto.R_RESULTS:
			_record_result(msg[2])
			hud.show_results(msg[1], msg[2])
		Proto.R_VOTES: hud.show_votes(msg[1], msg[2])
		Proto.R_BOX: items.on_box(int(msg[1]), bool(msg[2]))
		Proto.R_ITEM:
			if local_car != null:
				local_car.item = int(msg[1])
				local_car.item_count = 3 if local_car.item == RaceItems.TRIPLE else 1
				hud.item_rolled(locals[0], local_car.item)
		Proto.R_FX: _on_fx(msg)
		Proto.R_SPIN: _on_spin(int(msg[1]), int(msg[2]), int(msg[3]))
		Proto.R_GONE: items.on_gone(int(msg[1]), msg[2])
		Proto.R_HONK:
			var car: RaceCar = cars.get(int(msg[1]))
			if car != null:
				Audio.at("race_horn_%d" % (int(msg[2]) + 1), car.position, -2.0)
				hud.honk(car)
		Proto.R_OUT: _on_out(int(msg[1]), int(msg[2]))

func _on_bot_message(id: int, msg: Array) -> void:
	var car: RaceCar = cars.get(id)
	if car == null:
		return
	if int(msg[0]) == Proto.R_ITEM:
		car.item = int(msg[1])
		car.item_count = 3 if car.item == RaceItems.TRIPLE else 1
		var lv := local_of(car)
		if lv != null:
			hud.item_rolled(lv, car.item)

func _on_welcome(state: Dictionary) -> void:
	setup = state.get("setup", setup)
	_apply_setup_rules(setup)
	var tid := str(setup.get("track", track_id))
	if tid != track_id:
		_build_world(tid)
	for row: Array in state.get("roster", []):
		var id := int(row[0])
		roster[id] = {"name": str(row[1]), "color": int(row[2]), "body": int(row[3]), "bot": bool(row[4]), "cup": int(row[6]), "paint": int(row[7]) if row.size() > 7 else 0}
	var boxes: Array = state.get("boxes", [])
	for b in range(mini(boxes.size(), items.box_ready.size())):
		items.box_ready[b] = bool(boxes[b])
	phase = int(state.get("phase", 0)) as RaceServer.Phase
	phase_left = float(state.get("left", 0.0))
	race_time = float(state.get("race_time", 0.0))
	# Our own car joins the warm-up at once; mid-race we watch until the next start.
	if phase == RaceServer.Phase.WARMUP:
		for id: int in roster:
			_make_car(id)
	else:
		for id: int in roster:
			if Net.is_host() and Net.is_bot(id):
				_make_car(id)
	if local_car == null and phase != RaceServer.Phase.WARMUP:
		hud.banner("Race in progress: you join the next one", UiTheme.ACCENT_2)
	Net.send_to_host([Proto.R_LOOK, Settings.color_pref, Settings.car_body, RaceRecords.paint_to_use()])
	hud.rebuild()

func _on_snap(msg: Array) -> void:
	_snaps += 1
	var host_time := float(msg[2])
	var offset := host_time - Net.now()
	if not _clock_ready:
		_clock_offset = offset
		_clock_ready = true
	else:
		_clock_offset = maxf(offset, _clock_offset - 0.002)
	race_time = float(msg[4])
	var rtt := Net.ping_ms() / 1000.0 if Net.is_client() else 0.0
	for row: Array in msg[3]:
		var id := int(row[0])
		var car: RaceCar = cars.get(id)
		if car == null:
			if not roster.has(id):
				continue
			car = _make_car(id)
		car.visible = true
		car.apply_row(row, rtt * 0.5 + 0.017)
		var lv := local_of(car)
		if lv != null:
			lv.place = car.place

func _on_flow(p: int, left: float) -> void:
	var old := phase
	phase = p as RaceServer.Phase
	phase_left = left
	if phase == old:
		return
	match phase:
		RaceServer.Phase.COUNTDOWN:
			hud.hide_screens()
		RaceServer.Phase.RACING:
			if not _go_logged:
				_go_logged = true
				print("[race] timing: lights out %.1f s after the scene opened" % ((Time.get_ticks_msec() - _opened_ms) / 1000.0))
				_go_ms = Time.get_ticks_msec()
			Audio.flat("race_beep_go", -2.0)
			hud.go()
			for lv: RaceLocal in locals:
				lv.lap_clock = 0.0
				if lv.car != null and lv.car.owned and lv.start_boost == 1:
					lv.car.st.boost = maxf(lv.car.st.boost, START_BOOST_TIME)
					fx_boost(lv.car)
					hud.big_for(lv, "START BOOST!", UiTheme.DASH, 1.2)
				lv.start_boost = 0
			_rec.clear()
			for car: RaceCar in owned_cars():
				car.ghost_time = START_GHOST if collisions else 9999.0
		RaceServer.Phase.RESULTS:
			# The race ended before P1 crossed the line: a loss.
			if not locals.is_empty() and locals[0].car != null and not locals[0].car.finished:
				_ladder_result(false)
		RaceServer.Phase.VOTE:
			pass
	hud.phase_changed(old, phase)

## A new race: the track (maybe a new one), the rules, the grid.
func _on_setup(s: Dictionary) -> void:
	setup = s
	_ladder_done = false
	_apply_setup_rules(s)
	change_track(str(s.get("track", track_id)))
	items.reset_track()
	for lv: RaceLocal in locals:
		lv.reset_race()
	var grid: PackedInt64Array = s.get("grid", PackedInt64Array())
	for id: int in grid:
		if roster.has(id) and not cars.has(id):
			_make_car(id)
	for car: RaceCar in cars.values():
		car.finished = false
		car.out = false
		car.flags = 0
		car.item = -1
		car.shield = 0.0
		car.place = grid.find(car.id) + 1
		if car.owned:
			var g: Array = track.grid(_grid_slot(car.id))
			car.place_at(g[0], g[1], g[2])
			car.tracker.crossings = 0
			car.ghost_time = 0.0
			car.visible = grid.has(car.id)
	for lv: RaceLocal in locals:
		if lv.car != null:
			lv.spectate_id = lv.car.id
	if collisions == false:
		for car: RaceCar in owned_cars():
			car.ghost_time = 9999.0
	# A new song each race.
	_music_i = (_music_i + 1) % MUSIC.size()
	Audio.play_music(MUSIC[_music_i])
	hud.new_race()

func _on_lap(id: int, lap: int, lap_time: float, best: float) -> void:
	var car: RaceCar = cars.get(id)
	if car == null:
		return
	car.lap = lap
	var lv := local_of(car)
	if lv == null:
		return
	lv.laps_seen += 1
	var prev_best := lv.best
	lv.laps.append(lap_time)
	lv.best = best
	lv.lap_clock = 0.0
	# Records and ghosts are P1's (this machine's owner).
	var pb := RaceRecords.submit_lap(track_id, lap_time) if lv.slot == 0 else false
	if mode == "trial" and lv.slot == 0:
		if pb and _rec.size() > 10:
			RaceRecords.save_ghost(track_id, _rec)
			_ghost = _rec.duplicate()
		_rec.clear()
	hud.lap_done(lv, lap, lap_time, prev_best, pb)
	if pb and mode == "trial":
		_check_unlocks()
	if laps > 0 and lap == laps and not lv.final_lap_shown:
		lv.final_lap_shown = true
		Audio.flat("race_final_lap", -3.0)
		hud.big_for(lv, "FINAL LAP", UiTheme.ACCENT_2)
	elif laps <= 0 or lap <= laps:
		Audio.flat("race_best_lap" if pb else "race_lap", -4.0)

func _on_finish(id: int, place: int, time: float, best: float) -> void:
	var car: RaceCar = cars.get(id)
	if car == null:
		return
	car.finished = true
	car.finish_time = time
	_finishes_seen += 1
	fx.confetti(car.position)
	hud.feed("%s finished %s" % [hud.who(id, car.pname), RaceHud.ordinal(place)], car.color)
	var lv := local_of(car)
	if lv != null:
		lv.finish = time
		lv.place = place
		# 1st gets the long fanfare and cheer: the moment you win.
		var sound := "race_win" if place == 1 and mode != "trial" else ("race_finish" if place <= 3 else "race_finish_lose")
		Audio.flat(sound, -2.0)
		if place == 1 and mode != "trial":
			_trauma(car, 0.35)
			fx.confetti(car.position + Vector2(60, 0))
			fx.confetti(car.position - Vector2(60, 0))
		hud.finished(lv, place, time)
		if lv.slot == 0:
			if Settings.automated():
				var gaps: Array = []
				for c: RaceCar in cars.values():
					if c != car:
						gaps.append("%s %.1f s%s" % [c.pname, (car.tracker.distance() - c.dist) / 480.0, " LAPPED" if car.tracker.distance() - c.dist > track.length else ""])
				print("[race] at your finish, behind you: " + ", ".join(gaps))
			_ladder_result(place == 1)
			var old := RaceRecords.best_race(track_id)
			if old > 0.0 and time < old:
				lv.finished_text += "  ·  NEW BEST RACE, %.2f s faster" % (old - time)
			RaceRecords.submit_race(track_id, time, place)
			_check_unlocks()

## A cup won by P1 counts towards the Gold Leaf paint.
func _record_result(cup_standings: Array) -> void:
	var rounds := int(setup.get("rounds", 1))
	if rounds > 1 and int(setup.get("round", 1)) >= rounds and not cup_standings.is_empty():
		if int(cup_standings[0][0]) == Net.local_id:
			RaceRecords.add_cup_win()
	_check_unlocks()

## Announces paint jobs this race unlocked (records are P1's).
func _check_unlocks() -> void:
	var now := RaceRecords.unlocked_paints()
	for p: int in now:
		if not _paints_had.has(p):
			var paint_name: String = RaceCar.PAINTS[p]
			hud.big_for(locals[0], "NEW PAINT: %s" % paint_name.to_upper(), UiTheme.ACCENT_2, 2.6)
			hud.feed("%s paint unlocked: pick it in the GARAGE" % paint_name, UiTheme.ACCENT_2)
			Audio.flat("race_best_lap", -4.0)
	_paints_had = now

func _on_fx(msg: Array) -> void:
	var kind := int(msg[1])
	var owner: RaceCar = cars.get(int(msg[3]))
	match kind:
		RaceItems.FX_OIL, RaceItems.FX_ROCKET:
			items.on_fx(kind, int(msg[2]), int(msg[3]), msg[4], float(msg[5]), int(msg[6]))
		RaceItems.FX_SHIELD:
			if owner != null:
				Audio.at("race_shield_up", owner.position, -3.0)
				if not owner.owned:
					owner.shield = RaceItems.SHIELD_TIME
		RaceItems.FX_NITRO:
			if owner != null and not owner.owned:
				Audio.at("race_boost", owner.position, -4.0)

func _on_spin(victim: int, by: int, kind: int) -> void:
	var car: RaceCar = cars.get(victim)
	if car == null:
		return
	var who: RaceCar = cars.get(by)
	if kind == RaceItems.SPIN_BLOCKED:
		car.shield = 0.0
		Audio.at("race_shield_pop", car.position, -2.0)
		return
	if kind == RaceItems.SPIN_ROCKET:
		fx.explosion(car.position)
		Audio.at("race_rocket_hit", car.position, -1.0)
		if car.owned:
			hazard_hit(car, kind)
		_trauma(car, 0.8)
	if who != null and who != car:
		var what := "rocketed" if kind == RaceItems.SPIN_ROCKET else "oiled"
		hud.feed("%s %s %s" % [hud.who(who.id, who.pname), what, hud.who(car.id, car.pname)], who.color)
		var lv := local_of(who)
		if lv != null:
			hud.big_for(lv, "GOTCHA!", UiTheme.ACCENT_2)
		# The one who spun hears who did it.
		var hit_lv := local_of(car)
		if hit_lv != null:
			hud.big_for(hit_lv, "%s BY %s" % [what.to_upper(), who.pname.to_upper()], who.color.lightened(0.2), 2.0)

func _on_out(id: int, value: int) -> void:
	if id < 0:
		hud.big("KNOCKOUT IN %d" % value, UiTheme.ACCENT, false)
		return
	var car: RaceCar = cars.get(id)
	if car == null:
		return
	car.out = true
	car.flags |= RaceCar.F_OUT
	car.ghost_time = 9999.0
	Audio.flat("race_knockout", -3.0)
	hud.feed("%s %s knocked out (%s)" % [hud.who(id, car.pname), "are" if hud.who(id, car.pname) == "YOU" else "is", RaceHud.ordinal(value)], UiTheme.ACCENT)
	var lv := local_of(car)
	if lv != null:
		hud.big_for(lv, "KNOCKED OUT", UiTheme.ACCENT)

func _on_peer_gone(id: int) -> void:
	if server != null:
		server.remove_player(id)

func _on_session_ended(reason: String) -> void:
	Settings.menu_notice = reason
	get_tree().change_scene_to_file.call_deferred(MENU)

## The level new bots drive at: the quick-race ladder's, else the picked one.
func bot_skill() -> int:
	return SkillLadder.quick_skill(LADDER_ID) if ladder_on() else Settings.bot_skill

## A solo quick race against bots, hosted here, outside any party: the only
## races that move the SkillLadder.
func ladder_on() -> bool:
	if not RaceServer.ladder or not Net.is_host() or Party.active() or mode != "race":
		return false
	for id: int in roster:
		if not bool(roster[id].get("bot", false)) and id != Net.local_id:
			return false
	return true

## Once per race, for P1: a win steps the next quick race up, two losses in
## a row step it down. The bots already racing take the new level at once.
func _ladder_result(won: bool) -> void:
	if _ladder_done or not ladder_on():
		return
	_ladder_done = true
	var was := SkillLadder.quick_skill(LADDER_ID)
	var now := SkillLadder.report(LADDER_ID, won)
	print("[race] ladder: %s, level %d -> %d" % ["won" if won else "lost", was, now])
	var next := SkillLadder.label(LADDER_ID)
	if now > was:
		hud.ladder_text = "You beat them: %s next race" % next
	elif now < was:
		hud.ladder_text = "Next race: %s" % next
	elif won:
		hud.ladder_text = "You beat %s, the toughest field" % next
	else:
		hud.ladder_text = "Next race: %s again. Win one to step up" % next
	if now != was:
		for b: RaceBot in bots.values():
			b.skill = now
		hud.feed("Next race: %s" % next, UiTheme.ACCENT_2)

func leave_race() -> void:
	if Party.leave_game():
		return
	Net.leave()
	Settings.menu_notice = ""
	get_tree().change_scene_to_file.call_deferred(MENU)

# --- Effects (called by cars and items) ------------------------------------------------

func skid(a: Vector2, b: Vector2, alpha: float, surface: int) -> void:
	fx.skid(a, b, alpha, surface)

func car_fx_tick(car: RaceCar, _dt: float, sliding: bool, lateral: float) -> void:
	if not _on_screen(car.position):
		return
	var back := car.position - car.forward() * 18.0
	var sp := car.st.vel.length()
	if car.flags & RaceCar.F_OFFROAD != 0 and sp > 120.0 and randf() < 0.6:
		var dust := Color("#c8b48a") if track.theme in ["desert", "harbor"] else (Color("#f4f8ff") if track.theme == "snow" else Color("#7a6a4a"))
		fx.smoke(back, -car.st.vel * 0.15, Color(dust, 0.55), 9.0, 0.6)
	elif sliding and sp > 150.0 and randf() < clampf(lateral / 500.0, 0.2, 0.8):
		fx.smoke(back, -car.st.vel * 0.1, Color(0.85, 0.85, 0.88, 0.35), 8.0, 0.7)
	if car.flags & RaceCar.F_DRIFT != 0 and sp > 180.0:
		var lvl := (car.flags >> RaceCar.F_LEVEL_SHIFT) & 3
		if lvl > 0 and randf() < 0.6:
			var sc: Color = [Color("#4ad8ff"), Color("#ffa02a"), Color("#d05cff")][clampi(lvl - 1, 0, 2)]
			var side := Vector2(-car.forward().y, car.forward().x) * (10.0 if randf() < 0.5 else -10.0)
			var sv := -car.forward() * randf_range(160.0, 280.0) + side * randf_range(4.0, 10.0)
			fx.add(back + side, sv, randf_range(0.14, 0.24), randf_range(2.2, 3.6), sc, 3.0, 0.6, RaceFx.KIND_SPARK)
	if car.flags & RaceCar.F_BOOST != 0 and randf() < 0.7:
		fx.add(back - car.forward() * 6.0, -car.forward() * 220.0 + car.st.vel * 0.5, 0.25, 4.0, Color(1.0, 0.7, 0.2, 0.9), 4.0, 0.3)
	if car.flags & RaceCar.F_SLIP != 0 and randf() < 0.5:
		var r := Vector2(-car.forward().y, car.forward().x)
		fx.add(car.position + r * randf_range(-20, 20), -car.forward() * 300.0 + car.st.vel, 0.2, 2.0, Color(1, 1, 1, 0.6), 1.0, 1.0)

func _on_screen(p: Vector2) -> bool:
	for lv: RaceLocal in locals:
		if lv.camera != null and lv.camera.position.distance_squared_to(p) < 1400.0 * 1400.0:
			return true
	return false

func cast_vote(option: int) -> void:
	Net.send_to_host([Proto.R_VOTE, option])
	# Couch guests go along with P1's pick.
	for lv: RaceLocal in locals:
		if lv.slot > 0 and lv.id != 0:
			Net.send_from(lv.id, [Proto.R_VOTE, option])

func fx_boost(car: RaceCar) -> void:
	Audio.at("race_boost", car.position, -3.0 if car.local_slot >= 0 else -8.0)
	_punch(car, -0.05)

func fx_jump(car: RaceCar) -> void:
	Audio.at("race_jump", car.position, -4.0)

func fx_land(car: RaceCar) -> void:
	Audio.at("race_land", car.position, -3.0)
	fx.burst(car.position, 10, 160.0, 0.5, 7.0, Color(0.8, 0.75, 0.65, 0.6))
	_trauma(car, 0.25)

func fx_slip(car: RaceCar) -> void:
	if car.local_slot >= 0:
		Audio.flat("race_slipstream", -6.0)

func fx_miniturbo(car: RaceCar, level: int) -> void:
	if car.local_slot == 0 and not _first_turbo_logged:
		_first_turbo_logged = true
		print("[race] timing: first mini-turbo %.1f s after the scene opened (%s)" % [(Time.get_ticks_msec() - _opened_ms) / 1000.0, RaceServer.Phase.keys()[phase]])
	Audio.at("race_miniturbo", car.position, -2.0 if car.local_slot >= 0 else -8.0)
	var c: Color = [Color("#4ad8ff"), Color("#ffa02a"), Color("#d05cff")][clampi(level - 1, 0, 2)]
	fx.burst(car.position - car.forward() * 20.0, 10 + level * 4, 260.0, 0.35, 3.5, c, 1.2, car.st.rot + PI, 3.0, RaceFx.KIND_SPARK)
	_punch(car, -0.03 * level)

func fx_drift_level(car: RaceCar, level: int) -> void:
	if car.local_slot >= 0:
		Audio.flat("race_drift_charge_%d" % clampi(level, 1, 3), -6.0)

func fx_wall(car: RaceCar, impact: float) -> void:
	Audio.at("race_wall", car.position, clampf(-14.0 + impact / 40.0, -14.0, 0.0))
	fx.burst(car.position, int(clampf(impact / 25.0, 4.0, 18.0)), 260.0, 0.3, 2.5, Color(1.0, 0.85, 0.4), TAU, 0.0, 3.0, RaceFx.KIND_SPARK)
	_trauma(car, clampf(impact / 900.0, 0.05, 0.45))

func fx_bump(car: RaceCar, other: RaceCar, impact: float) -> void:
	var mid := (car.position + other.position) * 0.5
	if _go_ms > 0 and not _bump_logged and (car.local_slot == 0 or other.local_slot == 0):
		_bump_logged = true
		print("[race] timing: first bump %.1f s after lights out" % ((Time.get_ticks_msec() - _go_ms) / 1000.0))
	Audio.at("race_bump", mid, clampf(-12.0 + impact / 40.0, -12.0, 0.0))
	fx.burst(mid, 6, 200.0, 0.25, 2.5, Color(1, 1, 1, 0.9), TAU, 0.0, 3.0, RaceFx.KIND_SPARK)
	_trauma(car, clampf(impact / 800.0, 0.05, 0.4))

func fx_box(pos: Vector2, car: RaceCar) -> void:
	fx.burst(pos, 16, 260.0, 0.45, 4.0, Color.from_hsv(randf(), 0.5, 1.0))
	var lv := local_of(car)
	if lv != null:
		hud.item_rolling(lv)

func fx_rocket_trail(a: Vector2, _b: Vector2) -> void:
	if randf() < 0.7:
		fx.smoke(a, Vector2.ZERO, Color(0.8, 0.8, 0.85, 0.45), 6.0, 0.5)

func fx_explosion(pos: Vector2) -> void:
	fx.explosion(pos)

# --- Per frame ---------------------------------------------------------------------------

## Name tags in a pack: the lower car's tag keeps its place, a tag that
## would overlap one already placed moves up a row (up to three), then fades.
func _layout_tags() -> void:
	var list: Array = []
	for car: RaceCar in cars.values():
		if car.visible:
			list.append(car)
	list.sort_custom(func(a: RaceCar, b: RaceCar) -> bool: return a.position.y > b.position.y)
	var placed: Array[Rect2] = []
	for car: RaceCar in list:
		var w := 8.0 * car.tag_text().length() + 6.0
		var lift := 0.0
		var alpha := 1.0
		var r := Rect2(car.position.x - w * 0.5, car.position.y - 50.0, w, 16.0)
		for step in range(4):
			var hit := false
			for q: Rect2 in placed:
				if q.intersects(r):
					hit = true
					break
			if not hit:
				break
			if step == 3:
				alpha = 0.3
				break
			lift += 16.0
			r.position.y -= 16.0
		car.tag_lift = lift
		car.tag_alpha = alpha
		placed.append(r)

func _process(delta: float) -> void:
	_layout_tags()
	# Automated runs: a line a minute to spot leaks (nodes, objects, memory).
	if Settings.automated():
		_soak_in -= delta
		if _soak_in <= 0.0:
			_soak_in = 60.0
			print("[race-soak] t %d s  nodes %d  objects %d  orphans %d  mem %.1f MB  track %s" % [
				int((Time.get_ticks_msec() - _opened_ms) / 1000.0), Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
				Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT),
				Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, track_id])
	if phase in [RaceServer.Phase.WARMUP, RaceServer.Phase.COUNTDOWN, RaceServer.Phase.RESULTS, RaceServer.Phase.VOTE]:
		phase_left = maxf(0.0, phase_left - delta)
	elif phase == RaceServer.Phase.RACING and (mode == "trial" or phase_left > 0.0):
		phase_left = maxf(0.0, phase_left - delta)
	for lv: RaceLocal in locals:
		var target: RaceCar = cars.get(lv.spectate_id)
		if lv.car != null and lv.car.visible and lv.car.flags & RaceCar.F_OUT == 0:
			target = lv.car
		elif target == null or not target.visible:
			target = _leader()
			if target != null:
				lv.spectate_id = target.id
		if target != null and lv.camera != null:
			lv.camera.follow(target, delta)
	if is_split():
		# The main view sits under the panes: park its camera off the map
		# so it draws (almost) nothing.
		camera.position = Vector2(-1.0e6, -1.0e6)
	if phase == RaceServer.Phase.COUNTDOWN:
		_countdown_beeps()

var _last_beep := -1

func _countdown_beeps() -> void:
	# Lights at 3, 2, 1 seconds left (RaceServer.COUNTDOWN_TIME 4 s).
	var n := int(ceil(phase_left))
	if n >= 1 and n <= 3 and n != _last_beep:
		_last_beep = n
		Audio.flat("race_beep_low", -4.0)
	if n > 3:
		_last_beep = -1

func _leader() -> RaceCar:
	var best: RaceCar = null
	for car: RaceCar in cars.values():
		if not car.visible or car.flags & RaceCar.F_OUT != 0:
			continue
		if best == null or (car.place > 0 and (best.place <= 0 or car.place < best.place)):
			best = car
	return best

## Every visible car, best place first (HUD standings, minimap).
func standings() -> Array:
	var list: Array = []
	for car: RaceCar in cars.values():
		if car.visible:
			list.append(car)
	list.sort_custom(func(a: RaceCar, b: RaceCar) -> bool:
		var pa := a.place if a.place > 0 else 99
		var pb := b.place if b.place > 0 else 99
		return pa < pb)
	return list

func _quit_summary() -> void:
	Settings.quit_after = 0.0
	var line := "[race-summary] id %d track %s mode %s phase %d snaps %d laps_seen %d finishes_seen %d place %d best %.2f dropped %d fps %d" % [
		Net.local_id, track_id, mode, phase, _snaps, locals[0].laps_seen, _finishes_seen, locals[0].place, locals[0].best, Net.dropped_messages, Engine.get_frames_per_second()]
	print(line)
	for lv: RaceLocal in locals:
		if lv.slot > 0:
			print("[race-guest] P%d %s id %d laps_seen %d place %d best %.2f finish %.2f" % [lv.slot + 1, lv.device, lv.id, lv.laps_seen, lv.place, lv.best, lv.finish])
	if server != null:
		print("[race-host-summary] " + server.summary())
	var places: Array = []
	for car: RaceCar in standings():
		places.append("%d.%s%s lap%d d%.0f v%.0f" % [car.place, car.pname, "(bot)" if car.bot else "", car.lap, car.dist, car.st.vel.length()])
	print("[race-places] " + ", ".join(places))
	# Driving stats of the cars this peer simulates (bots and its own).
	var rows: Array = []
	for car: RaceCar in owned_cars():
		rows.append("%s walls %d resets %d offroad %.1fs spins %d" % [car.pname, car.stats.walls, car.stats.resets, car.stats.offroad, car.stats.spins])
	print("[race-driving] " + ", ".join(rows))
	_stop_sounds()
	Audio.quit_game()

## Cars' own loops stop before any quit (Audio only stops its own pool).
func _stop_sounds() -> void:
	for car: RaceCar in cars.values():
		car.stop_sounds()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_stop_sounds()

## Name tags and the own-car chevron, above every car, bridge and tree.
class TagLayer extends Node2D:
	var race: Node
	func _ready() -> void:
		z_index = 40
		z_as_relative = false
	func _process(_d: float) -> void:
		queue_redraw()
	func _draw() -> void:
		for car: RaceCar in race.cars.values():
			car.draw_tag(self)

## The translucent best-lap car in Time Trial.
class GhostCar extends Node2D:
	var rot := 0.0
	func _ready() -> void:
		z_index = 1
		z_as_relative = false
	func _process(_d: float) -> void:
		queue_redraw()
	func _draw() -> void:
		draw_set_transform(Vector2.ZERO, rot, Vector2.ONE)
		var c := Color(0.75, 0.9, 1.0, 0.38)
		draw_colored_polygon(PackedVector2Array([Vector2(24, -4), Vector2(24, 4), Vector2(11, 10), Vector2(-20, 10), Vector2(-20, -10), Vector2(11, -10)]), c)
		draw_polyline(PackedVector2Array([Vector2(24, -4), Vector2(24, 4), Vector2(11, 10), Vector2(-20, 10), Vector2(-20, -10), Vector2(11, -10), Vector2(24, -4)]), Color(1, 1, 1, 0.55), 2.0)
