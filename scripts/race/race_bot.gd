class_name RaceBot
extends RefCounted
## AI driver: turns the track's racing line and speed profile into the same
## CarInput a player gives (docs/research/racing_design.md, bots section).
##
## Steering arcs (pure pursuit) onto a point 70 + 0.26 * speed px ahead on
## the racing line (plus this bot's lane bias, room for cars in the way and
## oil slicks to miss); throttle and brakes hold the lowest target speed
## coming up within braking distance, scaled by skill. Normal and hard bots
## drift the bends, steering the slide to their aim point, and let go for
## the mini-turbo as the road straightens. Skill also sets a slow "form" wobble so bots are
## beatable some laps, and a bounded catch-up: easy and normal bots well
## behind you speed up to the line (CATCH_*), bots ahead ease off until the
## last fifth. A bot that stops moving reverses out, and
## after 4 s asks to be put back on the road.

const SKILL_SPEED := [0.74, 0.87, 0.985]
const SKILL_LINE := [0.55, 0.8, 1.0]
const SKILL_DRIFT := [false, true, true]
## How much a bot ahead of the best human eases off (share of top speed, at
## 3000 px ahead): easy and normal bots wait for you more than hard ones.
## Both stop near the end.
const RUBBER_AHEAD := [0.12, 0.07, 0.045]
## Hard bots behind the best human speed up a little (at 3000 px behind),
## until RUBBER_RELEASE.
const RUBBER_BEHIND := [0.0, 0.0, 0.045]
## Keeping a race (audit 4: easy bots trailed by 4-5 s a lap, so a 5-lap
## race put the back of the pack a lap down). An easy or normal bot more
## than CATCH_GAP px (about a second) behind the best human speeds up, by
## up to CATCH_BOOST at CATCH_GAP + CATCH_SPAN, to the line: they settle a
## few seconds back, and inside CATCH_GAP they get no help, so they never
## pass you on it. Hard bots race as before.
const CATCH_GAP := 480.0
const CATCH_SPAN := 1440.0
const CATCH_BOOST := [0.5, 0.32, 0.0]
## Share of the race after which bots stop easing off: easy bots wait a
## little longer, so a newcomer's late push can still pay.
const RUBBER_RELEASE := [0.9, 0.8, 0.8]
## How hard the road must turn in the next ~0.8 s, as a share of the
## drift's yaw rate at this speed, before a bot drifts.
const DRIFT_BEND := [9.0, 0.22, 0.18]
## How far (px) a bot alongside a human leans into them in the first
## ELBOWS_TIME seconds of a race.
const ELBOWS := [60.0, 45.0, 30.0]
const ELBOWS_TIME := 12.0

var car: RaceCar
var skill := 1
var inp := CarPhysics.CarInput.new()
var lane := 0.0
var _phase := 0.0
var _reverse := 0.0
var _drift_hold := 0.0
var _drift_cool := 0.0
var _item_wait := 0.0
var _t := 0.0
## Catch-up multiplier last applied (for tests).
var rubber := 1.0
## 0..1: how far into CATCH_SPAN this bot is behind (easy and normal only).
## A bot well behind also drives tidier: on the racing line, corners at the
## grip limit, and (easy) drifting the big bends for the mini-turbo.
var catch_help := 0.0

func _init(c: RaceCar, bot_skill: int) -> void:
	car = c
	skill = clampi(bot_skill, 0, 2)
	lane = randf_range(-22.0, 22.0)
	_phase = randf() * TAU
	_item_wait = randf_range(0.5, 2.0)

## Top speed multiplier this step (skill, form, catch-up).
func top_mult() -> float:
	var form := 1.0 + 0.025 * sin(_t * TAU / 100.0 + _phase)
	return SKILL_SPEED[skill] * form * rubber

## `leader_gap`: race distance of the best human minus this bot's
## (positive when the bot is behind); `progress` 0..1 of the race.
func update_rubber(leader_gap: float, progress: float) -> void:
	if leader_gap > CATCH_GAP and float(CATCH_BOOST[skill]) > 0.0:
		var help := clampf((leader_gap - CATCH_GAP) / CATCH_SPAN, 0.0, 1.0)
		catch_help = move_toward(catch_help, help, 0.004)
		rubber = move_toward(rubber, 1.0 + float(CATCH_BOOST[skill]) * help, 0.004)
		return
	catch_help = move_toward(catch_help, 0.0, 0.004)
	if progress > float(RUBBER_RELEASE[skill]):
		rubber = move_toward(rubber, 1.0, 0.01)
		return
	var k := float(RUBBER_BEHIND[skill]) if leader_gap > 0.0 else float(RUBBER_AHEAD[skill])
	var want := 1.0 + clampf(leader_gap / 3000.0, -1.0, 1.0) * k
	rubber = move_toward(rubber, want, 0.004)

func think(dt: float, race: Node, others: Array) -> CarPhysics.CarInput:
	_t += dt
	var track: RaceTrack = race.track
	inp.clear()
	inp.analog = true
	var st := car.st
	var v := st.speed()
	var tr := car.tracker
	# Stuck: back out, then ask for a reset.
	if car.stuck > 4.0:
		race.reset_car(car)
		return inp
	if _reverse > 0.0:
		_reverse -= dt
		inp.brake = 1.0
		var to_line := track.at(tr.s + 120.0, 0.0) - st.pos
		inp.steer = -clampf(wrapf(to_line.angle() - st.rot, -PI, PI) * 2.0, -1.0, 1.0)
		return inp
	if car.stuck > 1.1 and st.spin <= 0.0:
		_reverse = 0.9
		car.stuck = 0.0
		return inp
	# Aim point on the racing line.
	# (Short enough that the chord to it does not cut the apex onto the grass.)
	var look := 70.0 + 0.26 * maxf(v, 0.0)
	var ti := track.index_at(tr.s + look)
	var follow: float = lerpf(SKILL_LINE[skill], 1.0, catch_help) if skill < 2 else SKILL_LINE[skill]
	var lateral: float = track.line[ti] * follow + lane * (1.0 - follow * 0.5)
	# Make room: a slower car ahead in our path pushes the aim aside.
	var f := car.forward()
	for o: RaceCar in others:
		if o.ghosted():
			continue
		var to: Vector2 = o.position - st.pos
		var dd := to.length()
		if dd < 170.0 and dd > 1.0 and f.dot(to / dd) > 0.7:
			var their_d: float = o.tracker.d if o.tracker != null else 0.0
			var side := 1.0 if their_d < lateral else -1.0
			if absf(their_d - lateral) < 60.0:
				lateral += side * (60.0 - absf(their_d - lateral)) * 1.4
	lateral = _elbows(race, others, lateral)
	lateral = _dodge_oil(race, lateral)
	lateral = clampf(lateral, -track.hw + 24.0, track.hw - 24.0)
	var target := track.at(tr.s + look, lateral)
	var ang := wrapf((target - st.pos).angle() - st.rot, -PI, PI)
	# Pure pursuit: the yaw rate that arcs the car onto the aim point, as a
	# share of what the steering gives at this speed (slow: just point at it).
	var dist := maxf(st.pos.distance_to(target), 1.0)
	var yaw_aim := 2.0 * maxf(v, 0.0) * sin(ang) / dist
	var grip_yaw := CarPhysics.STEER_RATE * CarPhysics.steer_factor(v)
	if v > 120.0 and grip_yaw > 0.3:
		inp.steer = clampf(yaw_aim / grip_yaw * 1.15, -1.0, 1.0)
	else:
		inp.steer = clampf(ang * 2.8, -1.0, 1.0)
	# Wrong way (after a spin): turn round on the spot.
	if track.tangent_at(tr.s).dot(f) < -0.2:
		inp.steer = 1.0 if ang > 0.0 else -1.0
		inp.throttle = 0.6
		return inp
	# Speed: the lowest target within braking reach.
	var reach := int(clampf(v * v / (2.0 * 800.0) / (track.length / track.count), 2.0, 60.0))
	var want := INF
	for k in range(0, reach + 1, 2):
		want = minf(want, track.line_speed[(tr.idx + k) % track.count])
	# Easy and normal catch-up is for the straights: corners stay at the
	# grip limit at most.
	want *= (top_mult() if skill == 2 else minf(top_mult(), 1.0) * lerpf(0.97, 1.0, catch_help))
	if st.surface == CarPhysics.Surface.ICE:
		want *= 0.85
	if v > want * 1.04:
		inp.brake = clampf((v - want) / 140.0, 0.25, 1.0)
	else:
		inp.throttle = 1.0
	# Drift the bends (normal, hard). A drift turns at its own rate
	# (CarPhysics.drift_amount: 0.08-0.75 of the drift yaw, following the stick), so the bot
	# works out the yaw that arcs it onto its aim point and steers the slide
	# to match. It drifts where the road's own turn sits well inside that
	# range, and lets go when the slide would turn tighter than the road
	# (the mini-turbo fires on release).
	_drift_cool = maxf(0.0, _drift_cool - dt)
	var drifts: bool = SKILL_DRIFT[skill] or catch_help > 0.6
	if drifts and st.surface != CarPhysics.Surface.ICE and st.air <= 0.0 and v > CarPhysics.DRIFT_KEEP_SPEED:
		var base := CarPhysics.STEER_RATE * CarPhysics.DRIFT_STEER * CarPhysics.steer_factor(v)
		if st.drifting:
			_drift_hold += dt
			var dir := float(st.drift_dir)
			var amount := yaw_aim * dir / maxf(base, 0.01)
			var level_goal := 2 if skill == 2 else 1
			var road := _bend(track, tr.s + v * 0.15, maxf(v, 300.0) * 0.4) * dir
			# Hold on while the slide can follow the aim, the road still bends
			# our way (or a spark level is nearly there) and not for ever.
			# Nearly at the next spark level: worth holding a moment longer.
			var near := st.drift_level < level_goal and st.drift_time > float(CarPhysics.DRIFT_LEVELS[st.drift_level]) - 0.35
			var can := amount > CarPhysics.DRIFT_WIDE * 0.4 or _drift_hold < 0.3 or (near and amount > 0.0)
			var keep := can and (road > 0.06 or (near and road > -0.1)) and _drift_hold < 4.0
			inp.drift = keep
			if keep:
				inp.steer = dir * CarPhysics.drift_lean_for(amount)
			else:
				_drift_cool = 0.7
		elif _drift_cool <= 0.0 and v > CarPhysics.DRIFT_MIN_SPEED + 60.0:
			var bend := _bend(track, tr.s, maxf(v, 300.0) * 0.8)
			var need := absf(bend) / 0.8 / maxf(base, 0.01)
			if need > float(DRIFT_BEND[maxi(skill, 1)]) and yaw_aim * signf(bend) > 0.0:
				inp.drift = true
				inp.steer = signf(bend) * maxf(absf(inp.steer), 0.5)
				_drift_hold = 0.0
		if inp.drift:
			inp.brake = 0.0
			inp.throttle = 1.0
	return inp

## The opening seconds: a bot side by side with a human leans into them,
## so the start is a scrap, not a procession. Pushes only (bumps never
## wreck a car), and over once the field spreads out.
func _elbows(race: Node, others: Array, lateral: float) -> float:
	# Stand-in races (reference laps, tests) have no clock and no rivals.
	if not ("race_time" in race) or float(race.race_time) > ELBOWS_TIME or not race.racing_now():
		return lateral
	var tr := car.tracker
	var len: float = race.track.length
	for o: RaceCar in others:
		if o.bot or o.ghosted() or o.tracker == null:
			continue
		var along := wrapf(o.tracker.s - tr.s, -len * 0.5, len * 0.5)
		var across: float = o.tracker.d - tr.d
		if absf(along) < 80.0 and absf(across) < 110.0:
			return lateral + signf(across) * float(ELBOWS[skill])
	return lateral

## Signed heading change of the road from s over the next `span` px
## (positive turns right, like the steering).
func _bend(track: RaceTrack, s: float, span: float) -> float:
	return track.tangent_at(s).angle_to(track.tangent_at(s + span))

## Oil slicks coming up on our line push the aim aside (easy bots miss
## some of them; a slick is only dodged once it is close enough to see).
func _dodge_oil(race: Node, lateral: float) -> float:
	# The offline reference lap (RaceRecords.SimRace) has no items.
	var items := race.get("items") as RaceItems
	if items == null or items.oils.is_empty():
		return lateral
	var track: RaceTrack = race.track
	var clear := RaceItems.OIL_RADIUS + 40.0
	for fid: int in items.oils:
		var o: Dictionary = items.oils[fid]
		if not o.has("s") or (skill == 0 and fid % 2 == 0):
			continue
		var ahead := track.ds(car.tracker.s, float(o.s))
		if ahead < 0.0 or ahead > 480.0:
			continue
		var off := lateral - float(o.d)
		if absf(off) < clear:
			var side := signf(off) if absf(off) > 4.0 else (1.0 if float(o.d) < 0.0 else -1.0)
			# Dodge to whichever side has room.
			if absf(float(o.d) + side * clear) > track.hw - 24.0:
				side = -side
			lateral = float(o.d) + side * clear
	return lateral

## Item use: called every step while the bot holds one.
func item_decision(dt: float, race: Node, others: Array) -> bool:
	_item_wait -= dt
	if _item_wait > 0.0 or car.item < 0:
		return false
	var f := car.forward()
	var ahead := false
	var behind := false
	for o: RaceCar in others:
		if o.ghosted():
			continue
		var to: Vector2 = o.position - car.position
		var dd := to.length()
		if dd < 900.0 and f.dot(to / maxf(dd, 1.0)) > 0.75:
			ahead = true
		if dd < 400.0 and f.dot(to / maxf(dd, 1.0)) < -0.6:
			behind = true
	var use := false
	match car.item:
		RaceItems.NITRO, RaceItems.TRIPLE:
			var track: RaceTrack = race.track
			use = absf(track.curv[(car.tracker.idx + 20) % track.count]) < 0.0012 and car.st.speed() > 250.0
		RaceItems.OIL:
			use = behind or randf() < 0.004
		RaceItems.ROCKET:
			use = ahead or randf() < 0.003
		RaceItems.SHIELD:
			use = true
	if use:
		_item_wait = randf_range(0.6, 1.8) / (1.0 + skill * 0.5)
	return use
