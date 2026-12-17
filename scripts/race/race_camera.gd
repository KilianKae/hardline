class_name RaceCamera
extends Camera2D
## North-up race camera (research: rotating cameras disorient in a
## multiplayer top-down racer). It leads the car along its velocity (about
## 0.3 s ahead, capped), zooms out with speed so you see the next corner
## coming, and shakes from trauma (walls, bumps, rockets; Settings scale).

const LEAD := 0.32
const LEAD_CAP := 300.0
const ZOOM_SLOW := 1.08
const ZOOM_FAST := 0.80
const FOLLOW := 7.0
const MAX_SHAKE := 14.0

var trauma := 0.0
## Split screen: each pane sees less, so it zooms out a little (< 1).
var view_scale := 1.0
var _lead := Vector2.ZERO
var _zoom := ZOOM_SLOW
var _punch := 0.0
var _noise := FastNoiseLite.new()
var _t := 0.0

func _ready() -> void:
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 1.0
	position_smoothing_enabled = false
	zoom = Vector2.ONE * _zoom * view_scale

func add_trauma(amount: float) -> void:
	trauma = clampf(trauma + amount, 0.0, 1.0)

## Negative values zoom out briefly (boosts), positive in.
func punch(amount: float) -> void:
	_punch = amount if absf(amount) > absf(_punch) else _punch

func follow(car: Node2D, delta: float) -> void:
	_t += delta
	var vel: Vector2 = car.get("st").vel if car.get("st") != null else Vector2.ZERO
	var want_lead := (vel * LEAD).limit_length(LEAD_CAP)
	_lead = _lead.lerp(want_lead, 1.0 - exp(-3.0 * delta))
	var target := car.position + _lead
	if position.distance_to(target) > 1500.0:
		position = target
	else:
		position = position.lerp(target, 1.0 - exp(-FOLLOW * delta))
	var speed_k := clampf(vel.length() / CarPhysics.MAX_SPEED, 0.0, 1.2)
	var want_zoom := lerpf(ZOOM_SLOW, ZOOM_FAST, speed_k)
	_zoom = lerpf(_zoom, want_zoom, 1.0 - exp(-1.5 * delta))
	_punch = move_toward(_punch, 0.0, delta * 0.25)
	zoom = Vector2.ONE * (_zoom * (1.0 + _punch) * view_scale)
	trauma = maxf(0.0, trauma - delta * 1.1)
	var shake := trauma * trauma * MAX_SHAKE * CameraRig.strength()
	offset = Vector2(_noise.get_noise_2d(_t * 30.0, 0.0), _noise.get_noise_2d(0.0, _t * 30.0)) * shake
