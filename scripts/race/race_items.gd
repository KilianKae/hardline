class_name RaceItems
extends Node2D
## Item boxes, oil slicks and rockets as every peer sees them, plus the
## shared item rules (kinds, the position-weighted roll, the rocket's flight).
##
## Items only ever slow or spin a car, never wreck it (research: the
## "items" toggle should keep races about driving). Rolls favour cars at the
## back: leaders mostly get defence (oil, shield), the back of the pack
## nitro, triple nitro and rockets.
##
## Owned cars find their own box pickups and oil hits here (they know where
## their car is now) and tell the host (R_GRAB, R_HIT); the host decides the
## item and the rocket hits (race_server.gd). Rockets fly a deterministic
## path along the track (RaceItems.rocket_at), drawn from the R_FX event.

const NITRO := 0
const TRIPLE := 1
const OIL := 2
const ROCKET := 3
const SHIELD := 4
const COUNT := 5
const NAMES := ["NITRO", "TRIPLE NITRO", "OIL SLICK", "ROCKET", "SHIELD"]
const KEYS := ["nitro", "triple", "oil", "rocket", "shield"]
const COLORS := [Color("#3ae0ff"), Color("#27a8ff"), Color("#9a8cff"), Color("#ff5a4a"), Color("#7dffb0")]
## Weights per kind for the leader and for last place (linear in between).
const WEIGHTS_FRONT := [25.0, 0.0, 40.0, 5.0, 30.0]
const WEIGHTS_BACK := [20.0, 40.0, 0.0, 40.0, 0.0]
const WEIGHTS_MID := [32.0, 6.0, 20.0, 28.0, 14.0]

const FX_OIL := 0
const FX_ROCKET := 1
const FX_SHIELD := 2
const FX_NITRO := 3

const SPIN_OIL := 0
const SPIN_ROCKET := 1
const SPIN_BLOCKED := 2

const BOX_RADIUS := 26.0
const BOX_RESPAWN := 2.5
const NITRO_TIME := 1.3
const SHIELD_TIME := 7.0
const OIL_RADIUS := 30.0
const OIL_LIFE := 40.0
const ROCKET_SPEED := 980.0
const ROCKET_TURN := 340.0
const ROCKET_LIFE := 4.0
const ROCKET_HIT := 38.0

var race: Node
## box index -> ready
var box_ready: Array[bool] = []
## Owned cars' grabs waiting for the host: box -> time.
var _grab_sent := {}
## fid -> {pos, owner, born}
var oils := {}
## fid -> {s0, d0, owner, target, born, d, s}
var rockets := {}
var _t := 0.0
var _font: Font

func setup(r: Node) -> RaceItems:
	race = r
	z_index = -10
	z_as_relative = false
	_font = UiTheme.display_font()
	reset_track()
	return self

func reset_track() -> void:
	box_ready.clear()
	var t: RaceTrack = race.track
	for _b in t.boxes:
		box_ready.append(true)
	_grab_sent.clear()
	oils.clear()
	rockets.clear()
	queue_redraw()

# --- Rules (host and peers) ------------------------------------------------------

## Item for a car in `place` of `cars` (1 = leader).
static func roll(place: int, cars: int, rng: RandomNumberGenerator) -> int:
	var x := 0.5 if cars <= 1 else clampf(float(place - 1) / float(cars - 1), 0.0, 1.0)
	var w: Array = []
	for k in range(COUNT):
		var a: float = WEIGHTS_FRONT[k]
		var m: float = WEIGHTS_MID[k]
		var b: float = WEIGHTS_BACK[k]
		w.append(lerpf(a, m, x * 2.0) if x < 0.5 else lerpf(m, b, (x - 0.5) * 2.0))
	var total := 0.0
	for v: float in w:
		total += v
	var pick := rng.randf() * total
	for k in range(COUNT):
		pick -= float(w[k])
		if pick <= 0.0:
			return k
	return NITRO

## Rocket position after `age` s. It runs along the track from (s0, d0) and
## steers its lateral offset toward `target_d` at ROCKET_TURN px/s; `state`
## carries the running offset between calls (host and drawing each keep one).
static func rocket_step(rk: Dictionary, track: RaceTrack, dt: float, target_d: float) -> Vector2:
	rk.s = float(rk.s) + ROCKET_SPEED * dt
	rk.d = move_toward(float(rk.d), clampf(target_d, -track.hw + 15.0, track.hw - 15.0), ROCKET_TURN * dt)
	return track.at(float(rk.s), float(rk.d))

# --- Events from the host ------------------------------------------------------------

func on_box(box: int, ready: bool) -> void:
	if box >= 0 and box < box_ready.size():
		box_ready[box] = ready
		if ready:
			_grab_sent.erase(box)
		queue_redraw()

func on_fx(kind: int, fid: int, owner: int, pos: Vector2, rot: float, target: int) -> void:
	match kind:
		FX_OIL:
			# Track coordinates too, so bots can steer round it.
			var sd := race.track.project(pos, race.track.nearest(pos, -1)) as Vector2
			oils[fid] = {"pos": pos, "owner": owner, "born": _t, "rot": rot, "s": sd.x, "d": sd.y}
			Audio.at("race_oil_drop", pos, -4.0)
		FX_ROCKET:
			rockets[fid] = {"s": pos.x, "d": pos.y, "owner": owner, "target": target, "born": _t, "pos": race.track.at(pos.x, pos.y)}
			Audio.at("race_rocket_fire", race.track.at(pos.x, pos.y), -2.0)

func on_gone(fid: int, pos: Vector2) -> void:
	if rockets.erase(fid):
		race.fx_explosion(pos)
	oils.erase(fid)

# --- Per frame -----------------------------------------------------------------------

func _process(delta: float) -> void:
	_t += delta
	var track: RaceTrack = race.track
	# Rockets fly on every peer (drawing only; the host decides hits).
	for fid: int in rockets.keys():
		var rk: Dictionary = rockets[fid]
		var tgt: RaceCar = race.cars.get(int(rk.target))
		var td: float = tgt.tracker.d if tgt != null and tgt.tracker != null and track.ds(float(rk.s), tgt.tracker.s) < 900.0 else float(rk.d)
		var p := rocket_step(rk, track, delta, td)
		if p.distance_to(rk.pos) > 0.1:
			race.fx_rocket_trail(rk.pos, p)
		rk.pos = p
		if _t - float(rk.born) > ROCKET_LIFE + 1.0:
			rockets.erase(fid)
	for fid: int in oils.keys():
		if _t - float(oils[fid].born) > OIL_LIFE:
			oils.erase(fid)
	_owned_checks()
	queue_redraw()

## The local car and the host's bots: drive-through boxes and oil.
func _owned_checks() -> void:
	if not race.racing_now():
		return
	var boxes: Array = race.track.boxes
	for car: RaceCar in race.owned_cars():
		if car.ghosted() or car.st.air > 0.0 or car.finished:
			continue
		for b in range(boxes.size()):
			if not box_ready[b] or _grab_sent.has(b):
				continue
			if (boxes[b].pos as Vector2).distance_to(car.position) < BOX_RADIUS + 18.0:
				_grab_sent[b] = _t
				box_ready[b] = false
				race.send_for(car, [Proto.R_GRAB, b])
				Audio.at("race_item_box", car.position, -2.0)
				race.fx_box(boxes[b].pos, car)
		for fid: int in oils.keys():
			var o: Dictionary = oils[fid]
			if (o.pos as Vector2).distance_to(car.position) < OIL_RADIUS + 14.0 and car.st.spin <= 0.0:
				oils.erase(fid)
				race.send_for(car, [Proto.R_HIT, fid])
				race.hazard_hit(car, SPIN_OIL)
	# Unanswered grabs come back after a while (the host said no).
	for b: int in _grab_sent.keys():
		if _t - float(_grab_sent[b]) > 3.5:
			_grab_sent.erase(b)

func _draw() -> void:
	var boxes: Array = race.track.boxes
	for b in range(boxes.size()):
		if not box_ready[b]:
			continue
		var p: Vector2 = boxes[b].pos
		var bob := sin(_t * 3.0 + b) * 3.0
		var ang := _t * 1.4 + b
		draw_circle(p + Vector2(6, 9), 18.0, Color(0, 0, 0, 0.25))
		var pts := PackedVector2Array()
		for k in range(4):
			pts.append(p + Vector2(0, bob) + Vector2.from_angle(ang + k * PI * 0.5) * 22.0)
		var hue := fmod(_t * 0.25 + b * 0.13, 1.0)
		draw_colored_polygon(pts, Color.from_hsv(hue, 0.55, 1.0, 0.85))
		pts.append(pts[0])
		draw_polyline(pts, Color(1, 1, 1, 0.9), 3.0)
		if _font != null:
			draw_string(_font, p + Vector2(-7, 9 + bob), "?", HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color.WHITE)
	for fid: int in oils:
		var o: Dictionary = oils[fid]
		var p: Vector2 = o.pos
		var age := _t - float(o.born)
		var grow := clampf(age * 4.0, 0.3, 1.0)
		var fade := clampf((OIL_LIFE - age) / 3.0, 0.0, 1.0)
		draw_circle(p, OIL_RADIUS * grow, Color(0.05, 0.05, 0.07, 0.9 * fade))
		draw_circle(p + Vector2(10, 6) * grow, OIL_RADIUS * 0.6 * grow, Color(0.05, 0.05, 0.07, 0.9 * fade))
		draw_circle(p + Vector2(-6, -8) * grow, 7.0 * grow, Color(0.6, 0.45, 1.0, 0.45 * fade))
		draw_circle(p + Vector2(8, -3) * grow, 4.0 * grow, Color(0.3, 0.9, 1.0, 0.4 * fade))
	for fid: int in rockets:
		var rk: Dictionary = rockets[fid]
		var p: Vector2 = rk.pos
		var dir: Vector2 = race.track.tangent_at(float(rk.s))
		var r := Vector2(-dir.y, dir.x)
		draw_circle(p, 16.0, Color(1.0, 0.4, 0.2, 0.25))
		draw_colored_polygon(PackedVector2Array([p + dir * 16.0, p + r * 6.0 - dir * 8.0, p - r * 6.0 - dir * 8.0]), Color("#ff5a4a"))
		draw_circle(p - dir * 9.0, 5.0 + sin(_t * 40.0) * 1.5, Color(1.0, 0.85, 0.4))
