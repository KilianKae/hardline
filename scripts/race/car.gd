class_name RaceCar
extends Node2D
## One car as this peer sees it. An *owned* car (this peer's own, or one of
## the host's bots) is simulated here with CarPhysics against the track and
## the other cars, and reported to the host 30 times a second. Every other
## car is drawn from the host's snapshots by dead reckoning: the last known
## position moved on by its velocity for the age of the sample, with the
## drawn car easing toward that estimate (racing needs cars where they are
## now, not 100 ms ago, so bumps line up with what you see).
##
## The node itself never rotates (name tags stay upright); the body is drawn
## turned by `rot`. Every car keeps a RaceTrack.Tracker on every peer, which
## gives the HUD its minimap, gaps and the bridge layer.

## Snapshot row: [id, pos, rot, vel, steer, flags, place, lap, dist]
const ROW := 9
const F_DRIFT := 1
const F_BOOST := 2
const F_AIR := 4
const F_SPIN := 8
const F_SHIELD := 16
const F_OFFROAD := 32
const F_BRAKE := 64
const F_GHOST := 128      # no collisions (just reset, finished, time trial)
const F_REVERSE := 256
const F_FINISHED := 512   # host-set
const F_OUT := 1024       # host-set: knocked out
const F_SLIP := 2048
const F_RESET := 4096     # put back on the road this update (host allows the jump)
const F_LEVEL_SHIFT := 13 # drift spark level in bits 13-14
const BODIES := ["Racer", "Buggy", "Coupe", "Truck"]
## Paint jobs, unlocked by playing (RaceRecords.paint_unlocked).
const PAINTS := ["Factory", "Twin Stripes", "Two-Tone", "Chequered", "Flames", "Lightning", "Neon Glow", "Gold Leaf"]
const GOLD := Color("#e6b43c")
const ENGINE_DB := -9.0

var race: Node  # race.gd
var id := 0
var pname := ""
var color_index := 0
var color := Color.WHITE
var body := 0
var paint := 0
var bot := false
var owned := false
var is_local := false
## This machine's player number (0 = P1), -1 for everyone else.
var local_slot := -1
var st := CarPhysics.CarState.new()
var tracker: RaceTrack.Tracker
var flags := 0
## Host's verdicts (snapshots).
var place := 0
var lap := 1
var dist := 0.0
var finished := false
var out := false
var finish_time := 0.0
## Shield up (host-confirmed through flags; the owner predicts it).
var shield := 0.0
var ghost_time := 0.0
## Local car: the item held (-1 none) and nitros left of a triple.
var item := -1
var item_count := 0
## Seconds this car has been still / slow while racing (bots and resets).
var stuck := 0.0
## Test summaries: hard wall hits (> 250 px/s), resets, seconds off the road, spins.
var stats := {"walls": 0, "resets": 0, "offroad": 0.0, "spins": 0}
var _on_bridge := false

# Remote (dead reckoning).
var _r_pos := Vector2.ZERO
var _r_vel := Vector2.ZERO
var _r_rot := 0.0
var _r_rot_rate := 0.0
var _r_age := 0.0
var _have_remote := false

# Effects.
var _skid_last := [Vector2.ZERO, Vector2.ZERO]
var _skidding := false
var _engine: AudioStreamPlayer2D
var _skid: AudioStreamPlayer2D
var _wheel_spin := 0.0
var _t := 0.0
var _hop := 0.0
## Drawn yaw into the corner while drifting (rad). The physics keep the
## travel direction on the nose, so without it a drift looks like grip.
var _slip_vis := 0.0
var _bump_cool := 0.0
var _slip_was := false
var _font: Font
## Set by the race each frame so name tags in a pack do not overlap: how
## far this tag is lifted (px) and how strongly it shows.
var tag_lift := 0.0
var tag_alpha := 1.0

func setup(r: Node, car_id: int, car_name: String, col: int, body_kind: int, is_bot: bool) -> RaceCar:
	race = r
	id = car_id
	pname = car_name
	bot = is_bot
	set_look(col, body_kind)
	_font = UiTheme.bold_font()
	return self

func set_look(col: int, body_kind: int, paint_job := -1) -> void:
	color_index = clampi(col, 0, Player.COLORS.size() - 1)
	color = Player.COLORS[color_index]
	body = clampi(body_kind, 0, BODIES.size() - 1)
	if paint_job >= 0:
		paint = clampi(paint_job, 0, PAINTS.size() - 1)
	queue_redraw()

func _ready() -> void:
	if race == null:
		_font = UiTheme.bold_font()
		return  # a menu preview: no sound
	z_as_relative = false
	_engine = _loop_player("race_engine_loop", ENGINE_DB)
	_skid = _loop_player("race_skid_loop", -80.0)

## The engine and skid loops are this car's own players, not Audio's pool:
## the race stops them before a quit, so the mixer lets go of them while
## Audio waits (still playing at exit, each leaked its stream and playback).
func stop_sounds() -> void:
	for p: AudioStreamPlayer2D in [_engine, _skid]:
		if p != null:
			p.stop()
			p.stream = null

func _loop_player(sound: String, db: float) -> AudioStreamPlayer2D:
	var p := AudioStreamPlayer2D.new()
	var s: AudioStream = Audio.streams.get(sound)
	if s is AudioStreamWAV:
		var w := (s as AudioStreamWAV).duplicate() as AudioStreamWAV
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = int(w.get_length() * w.mix_rate)
		s = w
	p.stream = s
	p.bus = "SFX"
	p.volume_db = db
	p.max_distance = 1500.0
	p.attenuation = 2.0
	add_child(p)
	if s != null and DisplayServer.get_name() != "headless":
		p.play(randf() * 0.9)
	return p

## Places an owned car (grid, reset): state cleared, tracker moved.
func place_at(pos: Vector2, rot: float, s: float) -> void:
	st = CarPhysics.CarState.new()
	st.pos = pos
	st.rot = rot
	position = pos
	if tracker == null:
		tracker = RaceTrack.Tracker.new(race.track, s)
	tracker.reset_to(s, 0.0)
	_r_pos = pos
	_r_rot = rot
	_r_vel = Vector2.ZERO
	_have_remote = false
	_skidding = false
	stuck = 0.0

func new_track(t: RaceTrack, s: float) -> void:
	tracker = RaceTrack.Tracker.new(t, s)

func forward() -> Vector2:
	return Vector2.from_angle(st.rot)

func speed() -> float:
	return st.vel.length()

func on_bridge() -> bool:
	return _on_bridge

func ghosted() -> bool:
	return flags & F_GHOST != 0 or flags & F_OUT != 0

# --- Owned simulation -------------------------------------------------------------

## One physics step for an owned car. `others` are the cars it can hit.
func simulate(dt: float, inp: CarPhysics.CarInput, others: Array, top_mult := 1.0) -> void:
	var track: RaceTrack = race.track
	_bump_cool = maxf(0.0, _bump_cool - dt)
	ghost_time = maxf(0.0, ghost_time - dt)
	shield = maxf(0.0, shield - dt)
	# Surface under the car, boost pads and ramps.
	var sd := Vector2(tracker.s, tracker.d)
	if st.air <= 0.0:
		st.surface = track.surface(sd.x, sd.y) as CarPhysics.Surface
		if track.on_boost(sd.x, sd.y):
			if st.boost < 0.3:
				race.fx_boost(self)
			st.boost = maxf(st.boost, 1.0)
		if track.on_jump(sd.x) and CarPhysics.launch(st):
			race.fx_jump(self)
	# Slipstream: close behind another car going the same way.
	var slip_now := false
	if st.speed() > 300.0 and st.air <= 0.0:
		var f := forward()
		for o: RaceCar in others:
			var to: Vector2 = o.position - st.pos
			var dlen := to.length()
			if dlen < 230.0 and dlen > 40.0 and f.dot(to / dlen) > 0.94 and f.dot(o.forward()) > 0.8:
				slip_now = true
				break
	if slip_now:
		st.slip = minf(st.slip + dt, CarPhysics.SLIP_CHARGE + 1.5)
	else:
		st.slip = maxf(0.0, st.slip - dt * (3.0 if st.slip < CarPhysics.SLIP_CHARGE else 1.0))
	var slipping := st.slip >= CarPhysics.SLIP_CHARGE
	if slipping and not _slip_was:
		race.fx_slip(self)
	_slip_was = slipping
	CarPhysics.step(st, inp, dt, top_mult)
	if st.drift_boost_fired > 0:
		race.fx_miniturbo(self, st.drift_boost_fired)
	if st.level_up > 0:
		race.fx_drift_level(self, st.level_up)
	if st.landed:
		race.fx_land(self)
	tracker.update(st.pos)
	_on_bridge = track.on_bridge(tracker.s)
	# Walls (both body circles).
	var limit := (track.hw + 26.0 - CarPhysics.CIRCLE_R) if _on_bridge else track.wall_limit()
	var hit := 0.0
	for c in st.circles():
		var i := track.nearest(c, tracker.idx)
		var p := track.project(c, i)
		if absf(p.y) > limit:
			var inward := -track.rights[i] * signf(p.y)
			hit = maxf(hit, CarPhysics.hit_wall(st, inward, absf(p.y) - limit))
	if hit > 90.0:
		race.fx_wall(self, hit)
	if hit > 250.0:
		stats.walls += 1
	if st.surface == CarPhysics.Surface.OFFROAD or st.surface == CarPhysics.Surface.MUD:
		stats.offroad += dt
	# Other cars (same level of a bridge crossing, nobody ghosted).
	if not ghosted() and ghost_time <= 0.0 and st.air <= 0.0:
		for o: RaceCar in others:
			if o.ghosted() or o.ghost_time > 0.0 or o.on_bridge() != _on_bridge or o.st.air > 0.0:
				continue
			if o.position.distance_squared_to(st.pos) > 70.0 * 70.0:
				continue
			var share := 0.5 if o.owned else 1.0
			var impact := CarPhysics.bump(st, o.position, o.st.rot if o.owned else o._r_rot, o.st.vel if o.owned else o._r_vel, share)
			if impact > 60.0 and _bump_cool <= 0.0:
				_bump_cool = 0.25
				race.fx_bump(self, o, impact)
	position = st.pos
	_track_stuck(dt)
	_update_flags()

func _track_stuck(dt: float) -> void:
	if st.vel.length() < 40.0 and st.spin <= 0.0:
		stuck += dt
	else:
		stuck = maxf(0.0, stuck - dt * 2.0)

func _update_flags() -> void:
	var f := 0
	if st.drifting: f |= F_DRIFT
	if st.boost > 0.0: f |= F_BOOST
	if st.air > 0.0: f |= F_AIR
	if st.spin > 0.0: f |= F_SPIN
	if shield > 0.0: f |= F_SHIELD
	if st.surface == CarPhysics.Surface.OFFROAD or st.surface == CarPhysics.Surface.MUD: f |= F_OFFROAD
	if st.braking: f |= F_BRAKE
	if ghost_time > 0.0: f |= F_GHOST
	if st.reversing: f |= F_REVERSE
	if st.slip >= CarPhysics.SLIP_CHARGE: f |= F_SLIP
	f |= (st.drift_level & 3) << F_LEVEL_SHIFT
	# Host-set bits survive.
	f |= flags & (F_FINISHED | F_OUT)
	flags = f

## The state message for the host.
func state_msg(seq: int, reset := false) -> Array:
	var f := flags | (F_RESET if reset else 0)
	return [Proto.R_STATE, seq, st.pos, st.rot, st.vel, st.steer, f]

# --- Remote (snapshots) --------------------------------------------------------------

## A snapshot row for a car this peer does not simulate. `age` is how old
## the sample is (seconds) by the time it arrives.
func apply_row(row: Array, age: float) -> void:
	place = int(row[6])
	lap = int(row[7])
	dist = float(row[8])
	if owned:
		# Our own car: only the host's verdicts.
		flags = (flags & ~(F_FINISHED | F_OUT)) | (int(row[5]) & (F_FINISHED | F_OUT))
		return
	var pos: Vector2 = row[1]
	var rot: float = row[2]
	if _have_remote:
		var dr := wrapf(rot - _r_rot, -PI, PI)
		_r_rot_rate = clampf(dr / 0.05, -12.0, 12.0) * 0.5 + _r_rot_rate * 0.5
	_r_pos = pos
	_r_rot = rot
	_r_vel = row[3]
	_r_age = clampf(age, 0.0, 0.3)
	st.steer = float(row[4])
	flags = int(row[5])
	if not _have_remote or position.distance_to(pos) > 400.0:
		position = pos + _r_vel * _r_age
		st.rot = rot
		st.pos = position
		_have_remote = true
		# Jumped (first sample, reset): find its stretch near the reported distance.
		if tracker != null:
			var t: RaceTrack = tracker.track
			var hint := t.index_at(wrapf(dist, 0.0, t.length))
			tracker.idx = t.nearest(pos, hint)
			tracker.s = t.project(pos, tracker.idx).x

func _remote_step(dt: float) -> void:
	if not _have_remote:
		return
	_r_age = minf(_r_age + dt, 0.35)
	var spin := flags & F_SPIN != 0
	var predicted := _r_pos + _r_vel * _r_age
	position += _r_vel * dt
	var err := predicted - position
	position += err * (1.0 - exp(-9.0 * dt))
	var target_rot := _r_rot + (_r_rot_rate if spin else _r_rot_rate * 0.6) * minf(_r_age, 0.12)
	st.rot = lerp_angle(st.rot, target_rot, 1.0 - exp(-14.0 * dt))
	st.pos = position
	st.vel = _r_vel
	st.drifting = flags & F_DRIFT != 0
	st.drift_level = (flags >> F_LEVEL_SHIFT) & 3
	if flags & F_AIR != 0:
		if st.air <= 0.0:
			st.air_total = 0.55
			st.air = 0.55
		st.air = maxf(0.01, st.air - dt)
	else:
		st.air = 0.0
	if tracker != null:
		tracker.update(position)
		_on_bridge = race.track.on_bridge(tracker.s)

# --- Per frame: effects, sound, drawing -------------------------------------------------

func _process(delta: float) -> void:
	_t += delta
	if race == null:
		_wheel_spin += delta * 2.0
		queue_redraw()
		return
	if not owned:
		_remote_step(delta)
	z_index = 16 if _on_bridge else 2
	var sp := st.vel.length()
	_wheel_spin += sp * delta * 0.08
	var hop := CarPhysics.air_height(st)
	_hop = hop
	_slip_vis = lerpf(_slip_vis, _slip_target(), 1.0 - exp(-9.0 * delta))
	# Slide amount: sideways speed share.
	var f := forward()
	var lateral := absf(st.vel.dot(Vector2(-f.y, f.x)))
	var sliding := st.air <= 0.0 and (lateral > 110.0 or (st.drifting and sp > 150.0) or flags & F_SPIN != 0)
	_emit_skids(sliding)
	if race.has_method("car_fx_tick"):
		race.car_fx_tick(self, delta, sliding, lateral)
	# Engine pitch by speed and throttle; skid volume by slide.
	if _engine != null and _engine.playing:
		var rev := clampf(sp / CarPhysics.MAX_SPEED, 0.0, 1.35)
		var gear := fmod(rev * 3.2, 1.0) * 0.18
		_engine.pitch_scale = 0.72 + rev * 1.35 + gear
		_engine.volume_db = ENGINE_DB + (4.0 if local_slot >= 0 else 0.0) - (8.0 if flags & F_OUT != 0 else 0.0)
	if _skid != null and _skid.playing:
		var want := -80.0
		if sliding and sp > 120.0:
			want = -16.0 + clampf(lateral / 400.0, 0.0, 1.0) * 10.0
		_skid.volume_db = lerpf(_skid.volume_db, want, 1.0 - exp(-12.0 * delta))
	queue_redraw()

## How far the body is drawn turned into a drift: about 16-24 degrees, more
## when steering into it. Remote cars only send the drift flag, so their
## side comes from how their heading turns.
func _slip_target() -> float:
	if st.air > 0.0 or flags & F_SPIN != 0:
		return 0.0
	if owned:
		if not st.drifting:
			return 0.0
		return st.drift_dir * (0.28 + 0.14 * clampf(st.steer * st.drift_dir, 0.0, 1.0))
	if flags & F_DRIFT == 0:
		return 0.0
	var side := signf(_r_rot_rate) if absf(_r_rot_rate) > 0.3 else signf(st.steer)
	return side * 0.33

## The angle the body is drawn at.
func draw_rot() -> float:
	return st.rot + _slip_vis

func _emit_skids(sliding: bool) -> void:
	var f := Vector2.from_angle(draw_rot())
	var r := Vector2(-f.y, f.x)
	var rear := position - f * 13.0
	var wheels := [rear + r * 9.0, rear - r * 9.0]
	if sliding and race.has_method("skid"):
		if _skidding:
			var alpha := 0.35 if st.surface == CarPhysics.Surface.ROAD else 0.22
			for k in range(2):
				race.skid(_skid_last[k], wheels[k], alpha, st.surface)
		_skidding = true
	else:
		_skidding = false
	_skid_last = wheels

func _draw() -> void:
	var hop := _hop
	var scale_k := 1.0 + hop * 0.28
	var out_alpha := 0.35 if flags & F_OUT != 0 else (0.55 if ghosted() or ghost_time > 0.0 else 1.0)
	# Shadow (drops away during a jump).
	var rot := draw_rot()
	draw_set_transform(Vector2(5.0 + hop * 26.0, 7.0 + hop * 30.0), rot, Vector2.ONE * (1.0 - hop * 0.15))
	_rounded(Rect2(-23, -13, 46, 26), 8.0, Color(0, 0, 0, 0.3 * out_alpha))
	draw_set_transform(Vector2(0, -hop * 10.0), rot, Vector2.ONE * scale_k)
	_draw_body(out_alpha)
	draw_set_transform_matrix(Transform2D.IDENTITY)
	# Shield bubble.
	if flags & F_SHIELD != 0 or shield > 0.0:
		var pulse := 0.5 + 0.5 * sin(_t * 8.0)
		draw_circle(Vector2.ZERO, 34.0, Color(0.4, 0.8, 1.0, 0.12 + 0.06 * pulse))
		draw_arc(Vector2.ZERO, 34.0, 0, TAU, 32, Color(0.6, 0.9, 1.0, 0.7), 3.0)
	# Name tags and your own car's chevron: race.gd's TagLayer, over everything.
	if local_slot >= 0 and ghost_time > 0.0:
		draw_arc(Vector2.ZERO, 30.0, 0, TAU * ghost_time / 1.5, 24, Color(1, 1, 1, 0.6), 3.0)

## Draws this car's name tag (others; every car in split screen, its own
## players as P1-P4) or, solo, the chevron over your own car, onto `n`
## (the race's tag layer, above every car and tree).
func draw_tag(n: Node2D) -> void:
	if not visible or flags & F_OUT != 0 or _font == null or race == null:
		return
	var p := position + Vector2(0, -_hop * 10.0)
	if local_slot < 0 or race.is_split():
		var tag := tag_text()
		var w := _font.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		var at := p + Vector2(-w * 0.5, -36.0 - tag_lift)
		n.draw_string_outline(_font, at, tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 4, Color(0, 0, 0, 0.7 * tag_alpha))
		n.draw_string(_font, at, tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(color.lightened(0.25), tag_alpha))
	else:
		# Your own car: a chevron in your colour, so you find yourself in a pack.
		var y := p.y - 34.0
		var tri := PackedVector2Array([Vector2(p.x - 9, y - 10), Vector2(p.x + 9, y - 10), Vector2(p.x, y)])
		n.draw_polyline(PackedVector2Array([tri[0], tri[1], tri[2], tri[0]]), Color(0, 0, 0, 0.75), 4.0)
		n.draw_colored_polygon(tri, color.lightened(0.35))

## What this car's name tag says.
func tag_text() -> String:
	return "P%d" % (local_slot + 1) if local_slot >= 0 else pname

func _rounded(r: Rect2, radius: float, col: Color) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(int(radius))
	sb.anti_aliasing = true
	draw_style_box(sb, r)

## The paint job over the body's colour (r: the body's flat top).
func _paint(a: float, r: Rect2) -> void:
	var white := Color(1, 1, 1, 0.85 * a)
	match paint:
		1:  # Twin Stripes, nose to tail.
			draw_rect(Rect2(r.position.x, -r.size.y * 0.22 - 1.0, r.size.x, 2.0), white)
			draw_rect(Rect2(r.position.x, r.size.y * 0.22 - 1.0, r.size.x, 2.0), white)
		2:  # Two-Tone: a dark tail.
			draw_rect(Rect2(r.position.x, r.position.y, r.size.x * 0.42, r.size.y), Color(color.darkened(0.55), a))
			draw_line(Vector2(r.position.x + r.size.x * 0.42, r.position.y), Vector2(r.position.x + r.size.x * 0.42, r.end.y), white, 1.5)
		3:  # Chequered tail.
			var cell := maxf(3.0, r.size.y / 4.0)
			var x := r.position.x
			var col_i := 0
			while x < r.position.x + r.size.x * 0.4:
				var y := r.position.y
				var row_i := 0
				while y < r.end.y - 0.1:
					var hgt := minf(cell, r.end.y - y)
					var dark := (col_i + row_i) % 2 == 0
					draw_rect(Rect2(x, y, cell, hgt), Color(0.05, 0.05, 0.06, 0.85 * a) if dark else white)
					y += cell
					row_i += 1
				x += cell
				col_i += 1
		4:  # Flames licking back from the nose.
			var nose := r.end.x - 1.0
			for k in range(3):
				var y := lerpf(r.position.y + r.size.y * 0.2, r.end.y - r.size.y * 0.2, k / 2.0)
				var reach := r.size.x * (0.55 if k == 1 else 0.42)
				var w := r.size.y * 0.16
				draw_colored_polygon(PackedVector2Array([Vector2(nose, y - w), Vector2(nose - reach, y), Vector2(nose, y + w)]), Color(1.0, 0.45, 0.08, 0.95 * a))
				draw_colored_polygon(PackedVector2Array([Vector2(nose, y - w * 0.5), Vector2(nose - reach * 0.6, y), Vector2(nose, y + w * 0.5)]), Color(1.0, 0.9, 0.3, a))
		5:  # Lightning bolts down both flanks.
			for side: float in [-1.0, 1.0]:
				var y0 := side * (r.size.y * 0.5 - 1.6)
				var y1 := side * (r.size.y * 0.5 - 4.0)
				var pts := PackedVector2Array()
				var n := 6
				for k in range(n + 1):
					pts.append(Vector2(lerpf(r.end.x - 2.0, r.position.x + 2.0, k / float(n)), y0 if k % 2 == 0 else y1))
				draw_polyline(pts, Color(1.0, 0.92, 0.25, a), 1.8)
		6:  # Neon Glow: a bright rim.
			draw_rect(r.grow(-0.5), Color(color.lightened(0.55), 0.9 * a), false, 1.2)
		7:  # Gold Leaf: a shine across the body.
			draw_colored_polygon(PackedVector2Array([Vector2(r.position.x + r.size.x * 0.55, r.position.y), Vector2(r.position.x + r.size.x * 0.68, r.position.y), Vector2(r.position.x + r.size.x * 0.48, r.end.y), Vector2(r.position.x + r.size.x * 0.35, r.end.y)]), Color(1, 1, 0.9, 0.45 * a))

func _wheel(at: Vector2, steer: float, size: Vector2, a: float) -> void:
	var tr := Transform2D(steer, at)
	var pts := PackedVector2Array([Vector2(-size.x, -size.y), Vector2(size.x, -size.y), Vector2(size.x, size.y), Vector2(-size.x, size.y)])
	draw_colored_polygon(tr * pts, Color(0.08, 0.08, 0.1, a))
	# Tread lines roll with speed.
	var ph := fmod(_wheel_spin, 1.0)
	for k in range(2):
		var x := lerpf(-size.x, size.x, fmod(ph + k * 0.5, 1.0))
		draw_line(tr * Vector2(x, -size.y), tr * Vector2(x, size.y), Color(0.3, 0.3, 0.34, a), 1.5)

func _draw_body(a: float) -> void:
	var base := GOLD if paint == 7 else color
	var c := Color(base, a)
	var dark := Color(base.darkened(0.45), a)
	if paint == 6:
		# Neon Glow: an underglow in the car's colour.
		var pulse := 0.75 + 0.25 * sin(_t * 5.0)
		draw_circle(Vector2.ZERO, 30.0, Color(color, 0.10 * a * pulse))
		draw_circle(Vector2.ZERO, 22.0, Color(color.lightened(0.3), 0.16 * a * pulse))
	var glass := Color(0.12, 0.16, 0.24, 0.92 * a)
	var steer := st.steer * 0.45
	var lights := Color(1, 0.15, 0.1, a) if flags & F_BRAKE != 0 else Color(0.5, 0.08, 0.06, a)
	match body:
		1:  # Buggy: open frame, big wheels.
			_wheel(Vector2(14, -13), steer, Vector2(7, 4.5), a)
			_wheel(Vector2(14, 13), steer, Vector2(7, 4.5), a)
			_wheel(Vector2(-13, -14), 0.0, Vector2(8, 5.5), a)
			_wheel(Vector2(-13, 14), 0.0, Vector2(8, 5.5), a)
			draw_colored_polygon(PackedVector2Array([Vector2(22, -5), Vector2(22, 5), Vector2(-18, 9), Vector2(-20, -9)]), dark)
			draw_colored_polygon(PackedVector2Array([Vector2(20, -4), Vector2(20, 4), Vector2(-16, 7.5), Vector2(-18, -7.5)]), c)
			_paint(a, Rect2(-16, -3.5, 34, 7))
			draw_circle(Vector2(-3, 0), 6.5, Color(0.1, 0.1, 0.12, a))
			draw_circle(Vector2(-3, 0), 4.0, c.lightened(0.3))
			draw_line(Vector2(6, -9), Vector2(6, 9), Color(0.85, 0.85, 0.9, a), 2.5)
			draw_line(Vector2(-12, -9), Vector2(-12, 9), Color(0.85, 0.85, 0.9, a), 2.5)
		2:  # Coupe: rounded and smooth.
			_wheel(Vector2(13, -11), steer, Vector2(5.5, 3.5), a)
			_wheel(Vector2(13, 11), steer, Vector2(5.5, 3.5), a)
			_wheel(Vector2(-13, -11), 0.0, Vector2(5.5, 3.5), a)
			_wheel(Vector2(-13, 11), 0.0, Vector2(5.5, 3.5), a)
			_rounded(Rect2(-22, -11.5, 45, 23), 10.0, dark)
			_rounded(Rect2(-21, -10.5, 43, 21), 9.0, c)
			_paint(a, Rect2(-18, -8.5, 38, 17))
			_rounded(Rect2(-8, -8.5, 18, 17), 6.0, glass)
			_rounded(Rect2(-4, -7, 8, 14), 3.0, c.lightened(0.15))
			draw_line(Vector2(-21, -6), Vector2(-21, 6), lights, 3.0)
		3:  # Truck: boxy pickup.
			_wheel(Vector2(15, -12), steer, Vector2(6, 4), a)
			_wheel(Vector2(15, 12), steer, Vector2(6, 4), a)
			_wheel(Vector2(-14, -12), 0.0, Vector2(6, 4), a)
			_wheel(Vector2(-14, 12), 0.0, Vector2(6, 4), a)
			draw_rect(Rect2(-24, -12.5, 49, 25), dark)
			draw_rect(Rect2(-23, -11.5, 47, 23), c)
			_paint(a, Rect2(-22, -10.5, 45, 21))
			draw_rect(Rect2(4, -10, 13, 20), glass)
			draw_rect(Rect2(-21, -9, 20, 18), c.darkened(0.25))
			draw_line(Vector2(-21, -5), Vector2(-3, -5), Color(0, 0, 0, 0.25 * a), 1.5)
			draw_line(Vector2(-21, 5), Vector2(-3, 5), Color(0, 0, 0, 0.25 * a), 1.5)
			draw_line(Vector2(-23.5, -8), Vector2(-23.5, 8), lights, 3.0)
		_:  # Racer: wedge with a wing.
			_wheel(Vector2(14, -11), steer, Vector2(5.5, 3.5), a)
			_wheel(Vector2(14, 11), steer, Vector2(5.5, 3.5), a)
			_wheel(Vector2(-13, -12), 0.0, Vector2(6.5, 4), a)
			_wheel(Vector2(-13, 12), 0.0, Vector2(6.5, 4), a)
			var outline := PackedVector2Array([Vector2(25, -4), Vector2(25, 4), Vector2(12, 10), Vector2(-20, 10.5), Vector2(-21, -10.5), Vector2(12, -10)])
			draw_colored_polygon(outline, dark)
			var inner := PackedVector2Array([Vector2(23.5, -3.2), Vector2(23.5, 3.2), Vector2(11, 9), Vector2(-19, 9.3), Vector2(-19.5, -9.3), Vector2(11, -9)])
			draw_colored_polygon(inner, c)
			_paint(a, Rect2(-19, -8.2, 40, 16.4))
			draw_colored_polygon(PackedVector2Array([Vector2(9, -7), Vector2(9, 7), Vector2(-5, 7.5), Vector2(-5, -7.5)]), glass)
			draw_rect(Rect2(-23, -12, 4, 24), dark)
			draw_line(Vector2(23, 0), Vector2(-19, 0), Color(1, 1, 1, 0.55 * a), 3.0)
			draw_line(Vector2(-22, -6), Vector2(-22, 6), lights, 2.0)
	# Boost flame out the back.
	if flags & F_BOOST != 0 or st.boost > 0.0:
		var flick := 0.7 + 0.3 * sin(_t * 47.0)
		var len := 16.0 + 10.0 * flick
		draw_colored_polygon(PackedVector2Array([Vector2(-22, -5), Vector2(-22 - len, 0), Vector2(-22, 5)]), Color(1.0, 0.55, 0.1, 0.9 * a))
		draw_colored_polygon(PackedVector2Array([Vector2(-22, -3), Vector2(-22 - len * 0.6, 0), Vector2(-22, 3)]), Color(1.0, 0.95, 0.6, a))
	# Drift sparks colour by level.
	var lvl := st.drift_level if owned else (flags >> F_LEVEL_SHIFT) & 3
	if (st.drifting or flags & F_DRIFT != 0) and lvl > 0:
		var sc: Color = [Color("#4ad8ff"), Color("#ffa02a"), Color("#d05cff")][lvl - 1]
		for side: float in [-1.0, 1.0]:
			for k in range(3):
				var ang := randf_range(-0.6, 0.6)
				var p0 := Vector2(-18, side * 12)
				draw_line(p0, p0 + Vector2(-randf_range(6, 16), side * randf_range(0, 6)).rotated(ang * 0.3), sc, 2.0)
