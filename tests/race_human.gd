extends Node
## A model of a human player for Skidline, driving the real race scene
## through real input events (keys W S A D SPACE E R, or a pad's left stick
## and triggers), so everything a player's input goes through is exercised:
## the input map, RaceLocal.read, keyboard steering ease, the drift rules.
## Loaded by tests/race_human_test.gd; see there for how to run it.
##
## What makes it human rather than a bot:
## - It sees the world REACT seconds late and only partly predicts ahead.
## - It decides at ~11 Hz and a key is held at least ~50 ms; on a keyboard
##   steering is on/off, so it taps (a duty cycle) for gentle turns.
## - It aims at a blend of the racing line and the middle of the road, with
##   a slowly wandering error, and brakes on its own sense of speed.
## - It drifts only corners it can see are big, by pressing a direction and
##   SPACE together, steers the drift with into/away keys, and lets go when
##   the road ahead straightens (late, by its reaction time) or the outside
##   edge comes close.
## - Items: fired after a moment's thought; a shield is kept for a rocket
##   warning (seen on the HUD after the reaction time), if the level knows to.

## Human levels: look-ahead (s of travel), reaction time (s), decision period (s), aim noise (px),
## racing-line share, speed confidence, corner size it drifts (rad, INF =
## never), holds a drift for the first spark, reacts to rocket warnings.
const LEVELS := {
	"novice": {"look": 0.65, "react": 0.30, "tick": 0.11, "noise": 34.0, "line": 0.35, "conf": 0.86, "drift": INF, "hold": false, "shield": false},
	"casual": {"look": 0.5, "react": 0.24, "tick": 0.10, "noise": 24.0, "line": 0.55, "conf": 0.92, "drift": 1.05, "hold": false, "shield": false},
	"good": {"look": 0.4, "react": 0.19, "tick": 0.09, "noise": 14.0, "line": 0.8, "conf": 0.97, "drift": 0.7, "hold": true, "shield": true},
}

var device := "keys"   # keys | pad
var level := "casual"
var p: Dictionary
var race: Node
var rng := RandomNumberGenerator.new()

var _t := 0.0
var _hist: Array = []          # perceived states, one per physics frame
var _tick_left := 0.0
var _steer_key := 0            # -1 A, +1 D, 0 none (keyboard)
var _steer_until := 0.0
var _stick := 0.0              # pad left stick x
var _stick_want := 0.0
var _gas := false
var _brake := false
var _brake_until := 0.0
var _drift_key := false
var _drift_since := 0.0
var _drift_cool := 0.0
var _wander := 0.0
var _item_at := -1.0
var _rocket_seen := -1.0
var _keys_down := {}
var _done := false
var _was_drifting := false
var _was_level := 0
var _was_spin := false
var _last_cross := 0
var _lap_start := 0.0
var _slow := 0.0
var _race_t := 0.0

var stats := {"laps": [], "drifts": 0, "turbos": [0, 0, 0], "drift_fails": 0, "rocket_hits": 0,
	"oil_hits": 0, "shield_used": 0, "items": 0, "resets": 0}

func setup(p_device: String, p_level: String, seed: int) -> void:
	device = p_device
	level = p_level
	p = LEVELS[level]
	rng.seed = seed

func _physics_process(dt: float) -> void:
	if race == null:
		race = get_tree().current_scene
		if race == null or not race.has_method("racing_now"):
			race = null
			return
	_t += dt
	var lv: RaceLocal = race.locals[0]
	var car: RaceCar = lv.car
	if car == null or race.track == null:
		return
	var st := car.st
	_hist.append({"pos": st.pos, "rot": st.rot, "vel": st.vel, "s": car.tracker.s if car.tracker else 0.0,
		"d": car.tracker.d if car.tracker else 0.0, "drifting": st.drifting, "level": st.drift_level})
	if _hist.size() > 90:
		_hist.pop_front()
	_watch(car)
	if _done:
		return
	if car.finished or car.flags & RaceCar.F_FINISHED != 0:
		_finish(car, "finished")
		return
	if race.phase != RaceServer.Phase.RACING:
		if _race_t > 0.0:
			_finish(car, "dnf")   # the race ended without us
			return
		_release_all()
		return
	_race_t += dt
	if _race_t > 300.0:
		_finish(car, "timeout")
		return
	_tick_left -= dt
	_drift_cool -= dt
	if _tick_left <= 0.0:
		_tick_left = p.tick * rng.randf_range(0.85, 1.15)
		_decide(lv, car)
	_apply()

# --- Perception and decisions -----------------------------------------------------

func _seen() -> Dictionary:
	var lag := int(round(float(p.react) * 60.0))
	var i := maxi(0, _hist.size() - 1 - lag)
	var h: Dictionary = _hist[i].duplicate()
	# Partly predicts where the car is now from what it saw.
	var ahead := float(p.react) * 0.6
	h.pos += h.vel * ahead
	h.s += (h.vel as Vector2).length() * ahead
	if i > 0:
		var turn := wrapf(float(h.rot) - float(_hist[i - 1].rot), -PI, PI) * 60.0
		h.rot = float(h.rot) + turn * ahead
	return h

func _decide(lv: RaceLocal, car: RaceCar) -> void:
	var track: RaceTrack = race.track
	var h := _seen()
	var v := (h.vel as Vector2).length()
	var pos: Vector2 = h.pos
	var rot: float = h.rot
	var s: float = h.s
	_wander = clampf(_wander + rng.randf_range(-1.0, 1.0) * float(p.noise) * 0.35, -float(p.noise), float(p.noise))
	# Aim.
	var look := 60.0 + float(p.look) * v
	var ti := track.index_at(s + look)
	var lateral := track.line[ti] * float(p.line) + _wander
	lateral = clampf(lateral, -track.hw + 22.0, track.hw - 22.0)
	var target := track.at(s + look, lateral)
	var ang := wrapf((target - pos).angle() - rot, -PI, PI)
	var dist := maxf(pos.distance_to(target), 1.0)
	var yaw_aim := 2.0 * v * sin(ang) / dist
	var grip_yaw := CarPhysics.STEER_RATE * CarPhysics.steer_factor(v)
	var u := clampf(yaw_aim / grip_yaw * 1.1, -1.0, 1.0) if v > 120.0 and grip_yaw > 0.3 else clampf(ang * 2.5, -1.0, 1.0)
	var fwd := Vector2.from_angle(rot)
	if track.tangent_at(s).dot(fwd) < -0.2:
		u = 1.0 if ang > 0.0 else -1.0
	# Speed: its own sense of the corner speed coming up.
	var reach := int(clampf(v * v / 1600.0 / (track.length / track.count), 2.0, 60.0))
	var want := INF
	for k in range(reach):
		want = minf(want, track.line_speed[track.index_at(s + k * track.length / track.count)])
	want *= float(p.conf)
	_gas = true
	if v > want + 30.0 and not car.st.drifting:
		_brake = true
		_gas = false
		_brake_until = _t + 0.14
	elif v > want:
		_gas = false
	# Drift.
	var drifting: bool = car.st.drifting
	var base := CarPhysics.STEER_RATE * CarPhysics.DRIFT_STEER * CarPhysics.steer_factor(v)
	if _drift_key:
		var dir := float(car.st.drift_dir) if drifting else signf(u)
		var road := track.tangent_at(s + v * 0.1).angle_to(track.tangent_at(s + v * 0.55)) * dir
		var edge := absf(float(h.d)) > track.hw - 8.0
		var lvl: int = car.st.drift_level
		var keep := road > 0.1 or (bool(p.hold) and lvl == 0 and road > -0.02)
		if not drifting and _t - _drift_since > 0.3:
			keep = false   # it never caught, or a wall ended it
		if not keep or edge or _gas == false and v < 260.0:
			if OS.has_environment("SK_TRACE"):
				print("[drift-end] t %.2f held %.2f drifting %s lvl %d keep %s edge %s road %.2f d %.0f dir %d line %.0f v %.0f lean %.2f" % [_t, _t - _drift_since, drifting, lvl, keep, edge, road, float(h.d), int(dir), track.line[track.index_at(s)], v, car.st.drift_lean])
			_drift_key = false
			_drift_cool = 0.6
		elif drifting:
			# Pad: lean the stick about as much as the slide needs; keys: into,
			# away or hands off.
			var lean := CarPhysics.drift_lean_for(yaw_aim * dir / maxf(base, 0.01))
			if device == "pad":
				u = dir * lean
			else:
				u = dir * (1.0 if lean > 0.35 else (-1.0 if lean < -0.35 else 0.0))
	elif float(p.drift) < INF and _drift_cool <= 0.0 and v > 300.0 and car.st.surface == CarPhysics.Surface.ROAD:
		# At the turn-in: a big corner ahead, and the road right here
		# already starting to bend that way.
		var bend := track.tangent_at(s).angle_to(track.tangent_at(s + v * 0.9))
		var now := track.tangent_at(s).angle_to(track.tangent_at(s + v * 0.2))
		if absf(bend) > float(p.drift) and now * signf(bend) > 0.07 and signf(bend) == signf(u if absf(u) > 0.1 else bend):
			_drift_key = true
			_drift_since = _t
			u = signf(bend)
	# Steering output.
	if device == "pad":
		_stick_want = clampf(u + rng.randf_range(-0.06, 0.06), -1.0, 1.0)
	else:
		var a := absf(u)
		if a < 0.12:
			_steer_key = 0
		else:
			_steer_key = 1 if u > 0.0 else -1
			var hold := float(p.tick) if a > 0.8 else maxf(0.05, a * float(p.tick) * 1.25)
			_steer_until = _t + hold + rng.randf_range(-0.012, 0.012)
	# Items.
	if car.item >= 0:
		if car.item == RaceItems.SHIELD and bool(p.shield):
			var rk: Variant = race.hud.rocket_on(lv)
			if rk != null:
				if _rocket_seen < 0.0:
					_rocket_seen = _t
				if _t - _rocket_seen > float(p.react) + 0.1:
					_tap(KEY_E)
					stats.shield_used += 1
					_rocket_seen = -1.0
			else:
				_rocket_seen = -1.0
		else:
			if _item_at < 0.0:
				_item_at = _t + rng.randf_range(0.6, 2.2) + (2.5 if car.item == RaceItems.SHIELD else 0.0)
			if _t >= _item_at and not (car.item == RaceItems.ROCKET and car.place <= 1):
				_tap(KEY_E)
				stats.items += 1
				_item_at = -1.0
	else:
		_item_at = -1.0
	# Stuck: a human resets after a few seconds of going nowhere.
	_slow = _slow + float(p.tick) if v < 40.0 else 0.0
	if _slow > 2.5 + float(p.react) * 4.0:
		_tap(KEY_R)
		stats.resets += 1
		_slow = 0.0

# --- Output ----------------------------------------------------------------------

func _apply() -> void:
	if _brake and _t > _brake_until:
		_brake = false
	if device == "pad":
		_stick = move_toward(_stick, _stick_want, 8.0 / 60.0)   # a thumb is not instant
		_axis(JOY_AXIS_LEFT_X, _stick)
		_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0 if _gas else 0.0)
		_axis(JOY_AXIS_TRIGGER_LEFT, 1.0 if _brake else 0.0)
		_button(JOY_BUTTON_RIGHT_SHOULDER, _drift_key)
		return
	var steer := _steer_key if _t < _steer_until else 0
	_set_key(KEY_A, steer < 0)
	_set_key(KEY_D, steer > 0)
	_set_key(KEY_W, _gas)
	_set_key(KEY_S, _brake)
	_set_key(KEY_SPACE, _drift_key)

func _set_key(code: int, down: bool) -> void:
	if bool(_keys_down.get(code, false)) == down:
		return
	_keys_down[code] = down
	var e := InputEventKey.new()
	e.physical_keycode = code as Key
	e.keycode = code as Key
	e.pressed = down
	Input.parse_input_event(e)
	Input.flush_buffered_events()

func _tap(code: int) -> void:
	if device == "pad":
		var b := JOY_BUTTON_LEFT_SHOULDER if code == KEY_E else JOY_BUTTON_Y
		_button(b, true)
		_button(b, false)
		return
	_set_key(code, true)
	_set_key(code, false)

func _axis(axis: int, value: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.device = 0
	e.axis = axis as JoyAxis
	e.axis_value = value
	Input.parse_input_event(e)
	Input.flush_buffered_events()

func _button(b: int, down: bool) -> void:
	var key := 1000 + b
	if bool(_keys_down.get(key, false)) == down and down:
		return
	_keys_down[key] = down
	var e := InputEventJoypadButton.new()
	e.device = 0
	e.button_index = b as JoyButton
	e.pressed = down
	Input.parse_input_event(e)
	Input.flush_buffered_events()

func _release_all() -> void:
	_gas = false
	_brake = false
	_drift_key = false
	_steer_key = 0
	_stick_want = 0.0
	_apply()

# --- Bookkeeping -------------------------------------------------------------------

func _watch(car: RaceCar) -> void:
	var st := car.st
	if st.drifting and not _was_drifting:
		stats.drifts += 1
	if st.drift_boost_fired > 0:
		stats.turbos[st.drift_boost_fired - 1] += 1
	elif _was_drifting and not st.drifting and _was_level == 0:
		stats.drift_fails += 1
	if OS.get_environment("SK_TRACE") == "2" and (st.drifting or _was_drifting) and _hist.size() > 2 and Engine.get_physics_frames() % 4 == 0:
		var tr: RaceTrack = race.track
		var yaw := wrapf(st.rot - float(_hist[_hist.size() - 2].rot), -PI, PI) * 60.0
		var sv: float = car.tracker.s
		var road := tr.tangent_at(sv - 20.0).angle_to(tr.tangent_at(sv + 20.0)) / 40.0 * st.vel.length()
		print("[dtrace] t %.2f drift %s dir %d d %.0f line %.0f yaw %.2f road_yaw %.2f lean %.2f steer %.2f key %s v %.0f" % [_t, st.drifting, st.drift_dir, car.tracker.d, tr.line[tr.index_at(sv)], yaw, road, st.drift_lean, st.steer, _drift_key, st.vel.length()])
	if OS.get_environment("SK_TRACE") == "3" and _race_t > 0.0 and _race_t < 16.0 and Engine.get_physics_frames() % 6 == 0:
		var tr: RaceTrack = race.track
		print("[ktrace] t %5.2f s %5.0f d %4.0f line %4.0f steer %5.2f keyA %s keyD %s v %3.0f surf %d" % [_race_t, car.tracker.s, car.tracker.d, tr.line[tr.index_at(car.tracker.s)], st.steer, _keys_down.get(KEY_A, false), _keys_down.get(KEY_D, false), st.vel.length(), st.surface])
	_was_drifting = st.drifting
	_was_level = st.drift_level
	var spin := st.spin > 0.0
	if spin and not _was_spin:
		if st.spin_turns > 1.5:
			stats.rocket_hits += 1
		else:
			stats.oil_hits += 1
	_was_spin = spin
	if car.tracker != null and car.tracker.crossings != _last_cross:
		if car.tracker.crossings > _last_cross and _last_cross >= 1:
			stats.laps.append(snappedf(_race_t - _lap_start, 0.01))
		_last_cross = car.tracker.crossings
		_lap_start = _race_t

func _finish(car: RaceCar, how: String) -> void:
	_done = true
	_release_all()
	var places: Array = []
	for c: RaceCar in race.standings():
		places.append("%d:%s%s%s" % [c.place, c.pname, "*" if c == car else "", " %.1f" % c.finish_time if c.finished and c.finish_time > 0.0 else ""])
	print("[human] %s %s track %s %s place %d/%d time %.2f laps %s drifts %d turbos %s fails %d offroad %.1f walls %d resets %d spins %d rocket_hits %d oil_hits %d shields %d items %d" % [
		device, level, race.track_id, how, car.place, race.standings().size(), _race_t, str(stats.laps),
		stats.drifts, str(stats.turbos), stats.drift_fails, float(car.stats.offroad), int(car.stats.walls),
		int(car.stats.resets), int(car.stats.spins), stats.rocket_hits, stats.oil_hits, stats.shield_used, stats.items])
	print("[human-places] ", " ".join(places))
	var want := int(get_meta("want", 0))
	var ok := how == "finished" and (want <= 0 or car.place <= want)
	if not ok:
		print("[human] FAIL: %s, place %d (wanted %s)" % [how, car.place, str(want) if want > 0 else "a finish"])
	# --human-linger=<s>: stay on a while (screenshots of the finish plates).
	var linger := maxf(0.3, float(get_meta("linger", 0.0)))
	get_tree().create_timer(linger).timeout.connect(func() -> void:
		race._stop_sounds()
		preload("res://tests/test_quit.gd").now(get_tree(), 0 if ok else 1))
