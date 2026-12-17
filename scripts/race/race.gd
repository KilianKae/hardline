extends Node2D
## The Skidline race scene, the same on every peer (scenes/race.tscn). Builds
## the track (TrackDefs) and turns the host's messages into cars, laps,
## items and screens. Owned cars (this peer's own, and on the host its bots)
## are simulated here and reported 30 times a second; the host's RaceServer
## receives every report through the Net loopback, like the shooter's
## MatchServer. Between races the world is rebuilt in place (change_track).

const MENU := "res://scenes/race_menu.tscn"
const STATE_INTERVAL := 1.0 / 30.0
const RESET_GHOST := 1.5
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
var roster := {}         # id -> {name, color, body, bot, cup}
var local_car: RaceCar
var setup := {}
var phase := RaceServer.Phase.WARMUP
var phase_left := 0.0
var race_time := 0.0
var laps := 3
var mode := "race"
var collisions := true
## This peer's race: lap times, best, finish, medal targets, ghost.
var my_laps: Array = []
var my_best := 0.0
var my_finish := 0.0
var my_place := 0
var medals := PackedFloat32Array()
var spectate_id := -1
var paused := false

var _state_in := 0.0
var _seq := 0
var _reset_pending := {}
var _inp := CarPhysics.CarInput.new()
var _clock_offset := 0.0
var _clock_ready := false
var _wrong_way := 0.0
var _wrong_shown := false
var _final_lap_shown := false
## Ghost: recording of the current lap and playback of the best.
var _rec := PackedVector3Array()
var _rec_t := 0.0
var _lap_clock := 0.0
var _ghost := PackedVector3Array()
var _ghost_car: GhostCar
var _elapsed := 0.0
var _laps_seen := 0
var _finishes_seen := 0
var _snaps := 0
var _music_i := 0

func _ready() -> void:
	Settings.last_game = "race"
	if not Net.active():
		Net.host_lan(Settings.port)
	var welcome: Dictionary = Net.welcome_state if Net.is_client() else {}
	if Net.is_host():
		server = RaceServer.new(self)
		setup = server.setup
	else:
		setup = welcome.get("setup", {})
	_apply_setup_rules(setup)
	_build_world(str(setup.get("track", "greenhill")))
	camera = RaceCamera.new()
	add_child(camera)
	camera.make_current()
	camera.position = track.grid(0)[0]
	hud = RaceHud.new()
	hud.race = self
	add_child(hud)
	_music_i = randi() % MUSIC.size()
	Audio.play_music(MUSIC[_music_i])
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	Net.message.connect(_on_message)
	Net.bot_message.connect(_on_bot_message)
	Net.session_ended.connect(_on_session_ended)
	Net.peer_gone.connect(_on_peer_gone)
	if server != null:
		server.add_local(Net.local_id, Settings.player_name)
	Net.set_dispatch(true)
	print("[race] %s on %s (%s, %d laps)" % ["hosting" if Net.is_host() else "joined", track_id, mode, laps])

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
	var info: Dictionary = roster.get(id, {"name": "?", "color": 0, "body": 0, "bot": false})
	var car := RaceCar.new().setup(self, id, str(info.name), int(info.color), int(info.body), bool(info.bot))
	car.is_local = id == Net.local_id
	car.owned = car.is_local or (Net.is_host() and Net.is_bot(id))
	car.new_track(track, track.grid(0)[2])
	cars[id] = car
	add_child(car)
	if car.is_local:
		local_car = car
		spectate_id = id
	if car.owned and Net.is_host() and Net.is_bot(id):
		bots[id] = RaceBot.new(car, Settings.bot_skill)
	# Warm-up: owned cars drive at once from a free grid box. A host bot
	# that fills a seat mid-race waits for the next start like a human.
	var grid: PackedInt32Array = setup.get("grid", PackedInt32Array())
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
	var grid: PackedInt32Array = setup.get("grid", PackedInt32Array())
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
	_reset_pending[car.id] = true
	if car.is_local:
		Audio.flat("race_wrong_way", -14.0, 0.0, 1.6)

# --- Simulation ------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_elapsed += delta
	if Settings.quit_after > 0.0 and _elapsed >= Settings.quit_after:
		_quit_summary()
		return
	var frozen := phase == RaceServer.Phase.COUNTDOWN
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
			car.position = g[0]
	_state_in -= delta
	if _state_in <= 0.0:
		_state_in += STATE_INTERVAL
		_seq += 1
		for car: RaceCar in owned_cars():
			send_for(car, car.state_msg(_seq, _reset_pending.has(car.id)), false)
		_reset_pending.clear()
	if server != null:
		_update_rubber_bands()
		server.tick(delta)
	_local_checks(delta)

func _input_for(car: RaceCar, dt: float, others: Array) -> CarPhysics.CarInput:
	if bots.has(car.id) or (car.is_local and (Settings.bot or car.finished or car.flags & RaceCar.F_FINISHED != 0)):
		var b: RaceBot = bots.get(car.id)
		if b == null:
			b = RaceBot.new(car, 2 if Settings.bot else 1)
			bots[car.id] = b
		var inp := b.think(dt, self, others)
		if racing_now() and car.item >= 0 and b.item_decision(dt, self, others):
			use_item(car)
		if car.flags & RaceCar.F_OUT != 0:
			inp.throttle *= 0.6
		return inp
	_inp.clear()
	if paused or hud.blocks_input():
		return _inp
	_inp.throttle = Input.get_action_strength("race_gas")
	_inp.brake = Input.get_action_strength("race_brake")
	if Settings.auto_gas and _inp.brake < 0.2:
		_inp.throttle = 1.0
	var steer := Input.get_action_strength("race_right") - Input.get_action_strength("race_left")
	_inp.analog = Pad.using_pad
	_inp.steer = steer
	_inp.drift = Input.is_action_pressed("race_drift")
	return _inp

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		hud.toggle_pause()
		get_viewport().set_input_as_handled()
		return
	if paused:
		return
	if event.is_action_pressed("race_item") and local_car != null and racing_now():
		use_item(local_car)
	elif event.is_action_pressed("race_reset") and local_car != null and phase in [RaceServer.Phase.RACING, RaceServer.Phase.WARMUP]:
		reset_car(local_car)
	elif event.is_action_pressed("race_horn") and local_car != null:
		Net.send_to_host([Proto.R_HORN, Settings.car_body % 3])
	elif event.is_action_pressed("ui_accept") and server != null and phase == RaceServer.Phase.WARMUP:
		server.skip_warmup()
	elif event.is_action_pressed("race_spectate_next") and _spectating():
		_cycle_spectate(1)
	elif event.is_action_pressed("race_spectate_prev") and _spectating():
		_cycle_spectate(-1)

func _spectating() -> bool:
	return local_car == null or not local_car.visible or local_car.flags & RaceCar.F_OUT != 0

func _cycle_spectate(dir: int) -> void:
	var ids: Array = []
	for car: RaceCar in cars.values():
		if car.visible and car.flags & RaceCar.F_OUT == 0:
			ids.append(car.id)
	if ids.is_empty():
		return
	ids.sort()
	var i := ids.find(spectate_id)
	spectate_id = ids[(i + dir + ids.size()) % ids.size()]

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
	if car.is_local:
		hud.item_used(kind)

func hazard_hit(car: RaceCar, kind: int) -> void:
	if car.shield > 0.0:
		car.shield = 0.0
		Audio.at("race_shield_pop", car.position, -2.0)
		return
	CarPhysics.spin_out(car.st, kind == RaceItems.SPIN_ROCKET)
	Audio.at("race_spin", car.position, -3.0)
	if car == local_car:
		camera.add_trauma(0.5)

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
		if car == null or car.is_local:
			continue
		var mine := car.tracker.distance()
		(bots[id] as RaceBot).update_rubber(best_human - mine, mine / maxf(1.0, laps * track.length))

## The local car's own checks: wrong way, final lap call, ghost recording.
func _local_checks(delta: float) -> void:
	if local_car == null or not local_car.visible:
		return
	var car := local_car
	if racing_now() and not car.finished:
		_lap_clock += delta
		var against := track.tangent_at(car.tracker.s).dot(car.st.vel) < -60.0
		_wrong_way = _wrong_way + delta if against else maxf(0.0, _wrong_way - delta * 2.0)
		if _wrong_way > 1.0 and not _wrong_shown:
			_wrong_shown = true
			Audio.flat("race_wrong_way", -6.0)
		elif _wrong_way <= 0.0:
			_wrong_shown = false
		if mode == "trial":
			_rec_t += delta
			if _rec_t >= 1.0 / RaceRecords.GHOST_RATE:
				_rec_t -= 1.0 / RaceRecords.GHOST_RATE
				_rec.append(Vector3(car.st.pos.x, car.st.pos.y, car.st.rot))
	_ghost_step()

func wrong_way() -> bool:
	return _wrong_way > 1.0

func _ghost_step() -> void:
	if _ghost.is_empty() or mode != "trial" or not racing_now() or local_car == null or local_car.tracker.crossings < 1:
		_ghost_car.visible = false
		return
	var f := _lap_clock * RaceRecords.GHOST_RATE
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
	_reset_pending[local_car.id] = true
	_lap_clock = 0.0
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
			roster[int(msg[1])] = {"name": str(msg[2]), "color": int(msg[3]), "body": 0, "bot": bool(msg[4]), "cup": 0}
			if phase == RaceServer.Phase.WARMUP or (Net.is_host() and Net.is_bot(int(msg[1]))):
				_make_car(int(msg[1]))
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
			if cars.has(id):
				(cars[id] as RaceCar).set_look(int(msg[2]), int(msg[3]))
		Proto.R_SNAP: _on_snap(msg)
		Proto.R_FLOW: _on_flow(int(msg[1]), float(msg[2]))
		Proto.R_SETUP: _on_setup(msg[1])
		Proto.R_LAP: _on_lap(int(msg[1]), int(msg[2]), float(msg[3]), float(msg[4]))
		Proto.R_FINISH: _on_finish(int(msg[1]), int(msg[2]), float(msg[3]), float(msg[4]))
		Proto.R_RESULTS:
			_record_result()
			hud.show_results(msg[1], msg[2])
		Proto.R_VOTES: hud.show_votes(msg[1], msg[2])
		Proto.R_BOX: items.on_box(int(msg[1]), bool(msg[2]))
		Proto.R_ITEM:
			if local_car != null:
				local_car.item = int(msg[1])
				local_car.item_count = 3 if local_car.item == RaceItems.TRIPLE else 1
				hud.item_rolled(local_car.item)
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

func _on_welcome(state: Dictionary) -> void:
	setup = state.get("setup", setup)
	_apply_setup_rules(setup)
	var tid := str(setup.get("track", track_id))
	if tid != track_id:
		_build_world(tid)
	for row: Array in state.get("roster", []):
		var id := int(row[0])
		roster[id] = {"name": str(row[1]), "color": int(row[2]), "body": int(row[3]), "bot": bool(row[4]), "cup": int(row[6])}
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
	Net.send_to_host([Proto.R_LOOK, Settings.color_pref, Settings.car_body])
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
		if car == local_car:
			my_place = car.place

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
			Audio.flat("race_beep_go", -2.0)
			hud.go()
			_lap_clock = 0.0
			_rec.clear()
			for car: RaceCar in owned_cars():
				car.ghost_time = 2.5 if collisions else 9999.0
		RaceServer.Phase.RESULTS:
			pass
		RaceServer.Phase.VOTE:
			pass
	hud.phase_changed(old, phase)

## A new race: the track (maybe a new one), the rules, the grid.
func _on_setup(s: Dictionary) -> void:
	setup = s
	_apply_setup_rules(s)
	change_track(str(s.get("track", track_id)))
	items.reset_track()
	my_laps.clear()
	my_best = 0.0
	my_finish = 0.0
	_final_lap_shown = false
	_laps_seen = 0
	var grid: PackedInt32Array = s.get("grid", PackedInt32Array())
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
	if local_car != null:
		spectate_id = local_car.id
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
	if car != local_car:
		return
	_laps_seen += 1
	var prev_best := my_best
	my_laps.append(lap_time)
	my_best = best
	_lap_clock = 0.0
	var pb := RaceRecords.submit_lap(track_id, lap_time) if not Net.is_client() or true else false
	if mode == "trial":
		if pb and _rec.size() > 10:
			RaceRecords.save_ghost(track_id, _rec)
			_ghost = _rec.duplicate()
		_rec.clear()
	hud.lap_done(lap, lap_time, prev_best, pb)
	if laps > 0 and lap == laps and not _final_lap_shown:
		_final_lap_shown = true
		Audio.flat("race_final_lap", -3.0)
		hud.big("FINAL LAP", UiTheme.ACCENT_2)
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
	hud.feed("%s finished %s" % [car.pname, RaceHud.ordinal(place)], car.color)
	if car == local_car:
		my_finish = time
		my_place = place
		Audio.flat("race_finish" if place <= 3 else "race_finish_lose", -2.0)
		hud.finished(place, time, best)
		RaceRecords.submit_race(track_id, time, place)

func _record_result() -> void:
	pass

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
		if car == local_car:
			camera.add_trauma(0.8)
	if who != null and who != car:
		var what := "rocketed" if kind == RaceItems.SPIN_ROCKET else "oiled"
		hud.feed("%s %s %s" % [who.pname, what, car.pname], who.color)
		if who == local_car:
			hud.big("GOTCHA!", UiTheme.ACCENT_2, false)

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
	hud.feed("%s is knocked out (%s)" % [car.pname, RaceHud.ordinal(value)], UiTheme.ACCENT)
	if car == local_car:
		hud.big("KNOCKED OUT", UiTheme.ACCENT)

func _on_peer_gone(id: int) -> void:
	if server != null:
		server.remove_player(id)

func _on_session_ended(reason: String) -> void:
	Settings.menu_notice = reason
	get_tree().change_scene_to_file.call_deferred(MENU)

func leave_race() -> void:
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
	if car.flags & RaceCar.F_BOOST != 0 and randf() < 0.7:
		fx.add(back - car.forward() * 6.0, -car.forward() * 220.0 + car.st.vel * 0.5, 0.25, 4.0, Color(1.0, 0.7, 0.2, 0.9), 4.0, 0.3)
	if car.flags & RaceCar.F_SLIP != 0 and randf() < 0.5:
		var r := Vector2(-car.forward().y, car.forward().x)
		fx.add(car.position + r * randf_range(-20, 20), -car.forward() * 300.0 + car.st.vel, 0.2, 2.0, Color(1, 1, 1, 0.6), 1.0, 1.0)

func _on_screen(p: Vector2) -> bool:
	return camera.position.distance_squared_to(p) < 1400.0 * 1400.0

func fx_boost(car: RaceCar) -> void:
	Audio.at("race_boost", car.position, -3.0 if car.is_local else -8.0)
	if car.is_local:
		camera.punch(-0.05)

func fx_jump(car: RaceCar) -> void:
	Audio.at("race_jump", car.position, -4.0)

func fx_land(car: RaceCar) -> void:
	Audio.at("race_land", car.position, -3.0)
	fx.burst(car.position, 10, 160.0, 0.5, 7.0, Color(0.8, 0.75, 0.65, 0.6))
	if car.is_local:
		camera.add_trauma(0.25)

func fx_slip(car: RaceCar) -> void:
	if car.is_local:
		Audio.flat("race_slipstream", -6.0)

func fx_miniturbo(car: RaceCar, level: int) -> void:
	Audio.at("race_miniturbo", car.position, -2.0 if car.is_local else -8.0)
	var c: Color = [Color("#4ad8ff"), Color("#ffa02a"), Color("#d05cff")][clampi(level - 1, 0, 2)]
	fx.burst(car.position - car.forward() * 20.0, 10 + level * 4, 260.0, 0.35, 3.5, c, 1.2, car.st.rot + PI)
	if car.is_local:
		camera.punch(-0.03 * level)

func fx_drift_level(car: RaceCar, level: int) -> void:
	if car.is_local:
		Audio.flat("race_drift_charge_%d" % clampi(level, 1, 3), -6.0)

func fx_wall(car: RaceCar, impact: float) -> void:
	Audio.at("race_wall", car.position, clampf(-14.0 + impact / 40.0, -14.0, 0.0))
	fx.burst(car.position, int(clampf(impact / 25.0, 4.0, 18.0)), 260.0, 0.3, 2.5, Color(1.0, 0.85, 0.4))
	if car.is_local:
		camera.add_trauma(clampf(impact / 900.0, 0.05, 0.45))

func fx_bump(car: RaceCar, other: RaceCar, impact: float) -> void:
	var mid := (car.position + other.position) * 0.5
	Audio.at("race_bump", mid, clampf(-12.0 + impact / 40.0, -12.0, 0.0))
	fx.burst(mid, 6, 200.0, 0.25, 2.5, Color(1, 1, 1, 0.9))
	if car.is_local:
		camera.add_trauma(clampf(impact / 800.0, 0.05, 0.4))

func fx_box(pos: Vector2, car: RaceCar) -> void:
	fx.burst(pos, 16, 260.0, 0.45, 4.0, Color.from_hsv(randf(), 0.5, 1.0))
	if car.is_local:
		hud.item_rolling()

func fx_rocket_trail(a: Vector2, _b: Vector2) -> void:
	if randf() < 0.7:
		fx.smoke(a, Vector2.ZERO, Color(0.8, 0.8, 0.85, 0.45), 6.0, 0.5)

func fx_explosion(pos: Vector2) -> void:
	fx.explosion(pos)

# --- Per frame ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	if phase in [RaceServer.Phase.WARMUP, RaceServer.Phase.COUNTDOWN, RaceServer.Phase.RESULTS, RaceServer.Phase.VOTE]:
		phase_left = maxf(0.0, phase_left - delta)
	elif phase == RaceServer.Phase.RACING and (mode == "trial" or phase_left > 0.0):
		phase_left = maxf(0.0, phase_left - delta)
	var target: RaceCar = cars.get(spectate_id)
	if target == null or not target.visible:
		target = _leader()
		if target != null:
			spectate_id = target.id
	if target != null:
		camera.follow(target, delta)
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
	var line := "[race-summary] id %d track %s mode %s phase %d snaps %d laps_seen %d finishes_seen %d place %d best %.2f dropped %d" % [
		Net.local_id, track_id, mode, phase, _snaps, _laps_seen, _finishes_seen, my_place, my_best, Net.dropped_messages]
	print(line)
	if server != null:
		print("[race-host-summary] " + server.summary())
	var places: Array = []
	for car: RaceCar in standings():
		places.append("%d.%s%s lap%d d%.0f v%.0f" % [car.place, car.pname, "(bot)" if car.bot else "", car.lap, car.dist, car.st.vel.length()])
	print("[race-places] " + ", ".join(places))
	Audio.quit_game()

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
