class_name MarbleCamera
extends Camera3D
## The isometric camera: orthographic, turned 45° and looking down at the
## classic iso angle, so the course's height steps read at a glance. It
## follows its marble a little ahead of the roll, eases in height, holds
## still while the marble falls (you watch it drop away), and shakes from
## knocks (Settings scale). The yaw never turns, so "up" on the stick is
## always up the screen (screen_axes).

const PITCH := -35.0
const YAW := 45.0
const DISTANCE := 60.0
const SIZE := 18.5
const LEAD := 0.4
const LEAD_CAP := 5.5
const FOLLOW := 6.0
const MAX_SHAKE := 0.45

var trauma := 0.0
## Split screen: a pane shows a little less (> 1 zooms out).
var view_scale := 1.0
var _target := Vector3.ZERO
var _lead := Vector3.ZERO
var _height := 0.0
var _noise := FastNoiseLite.new()
var _t := 0.0
var _snap := true

func _ready() -> void:
	projection = PROJECTION_ORTHOGONAL
	size = SIZE * view_scale
	near = 1.0
	far = 200.0
	rotation_degrees = Vector3(PITCH, YAW, 0.0)
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 1.0

func add_trauma(amount: float) -> void:
	trauma = clampf(trauma + amount, 0.0, 1.0)

## Jump straight to the next target (new course, respawn far away).
func snap() -> void:
	_snap = true

## Stick axes in world xz: [right, up] for the screen's right and up.
static func screen_axes() -> Array:
	var b := Basis.from_euler(Vector3(deg_to_rad(PITCH), deg_to_rad(YAW), 0.0))
	var right := Vector2(b.x.x, b.x.z).normalized()
	var fwd := Vector2(-b.z.x, -b.z.z).normalized()
	return [right, fwd]

func follow(pos: Vector3, vel: Vector3, falling: bool, delta: float) -> void:
	_t += delta
	var hv := Vector3(vel.x, 0.0, vel.z)
	var want_lead := (hv * LEAD).limit_length(LEAD_CAP)
	if falling:
		want_lead = Vector3.ZERO
	_lead = _lead.lerp(want_lead, 1.0 - exp(-2.5 * delta))
	if _snap:
		_snap = false
		_target = Vector3(pos.x, 0.0, pos.z)
		_height = pos.y
		_lead = Vector3.ZERO
	var flat := Vector3(pos.x, 0.0, pos.z) + _lead
	if not falling:
		_target = _target.lerp(flat, 1.0 - exp(-FOLLOW * delta))
		_height = lerpf(_height, pos.y, 1.0 - exp(-3.0 * delta))
	if _target.distance_to(flat) > 40.0 and not falling:
		_target = flat
		_height = pos.y
	trauma = maxf(0.0, trauma - delta * 1.4)
	var shake := trauma * trauma * MAX_SHAKE * CameraRig.strength()
	var jitter := Vector3(_noise.get_noise_2d(_t * 30.0, 0.0), 0.0, _noise.get_noise_2d(0.0, _t * 30.0)) * shake
	var focus := Vector3(_target.x, _height, _target.z) + jitter
	global_position = focus + global_basis.z * DISTANCE
	size = SIZE * view_scale
