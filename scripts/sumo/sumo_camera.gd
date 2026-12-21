class_name SumoCamera
extends Camera3D
## One shared camera for the whole ring (a single arena reads best on one
## screen, couch players included): a fixed perspective view from the south,
## tilted down, that never turns, so "up" on the stick is always up the
## screen. It frames what is still standing and every marble on it, so it
## creeps in as the edge crumbles, and it shakes from big knocks.

const PITCH := -62.0
const FOV := 34.0
const MARGIN := 0.45
const MAX_SHAKE := 0.5
## World metres of the view's height kept for the HUD's top and bottom bars.
const HUD_ROOM := 0.75

var trauma := 0.0
var _punch := 0.0
var _focus := Vector3.ZERO
var _reach := 14.0
var _noise := FastNoiseLite.new()
var _t := 0.0
var _snap := true

func _ready() -> void:
	projection = PROJECTION_PERSPECTIVE
	fov = FOV
	near = 0.5
	far = 300.0
	rotation_degrees = Vector3(PITCH, 0.0, 0.0)
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 1.0

func add_trauma(amount: float) -> void:
	trauma = clampf(trauma + amount, 0.0, 1.0)

## Brief camera-zoom punch (e.g. on ring-out KOs).
func punch(amount := 1.0) -> void:
	_punch = clampf(maxf(_punch, amount), 0.0, 1.2)

func snap() -> void:
	_snap = true

## Stick axes in world xz: [right, up] for the screen's right and up.
static func screen_axes() -> Array:
	return [Vector2(1, 0), Vector2(0, -1)]

## Frames the ring (radius `ring`) and the marbles at `points` (on the ring).
func frame(ring: float, points: Array, delta: float) -> void:
	_t += delta
	var lo := Vector2(-ring, -ring)
	var hi := Vector2(ring, ring)
	for p: Vector3 in points:
		if p.y < -3.0:
			continue
		lo = lo.min(Vector2(p.x, p.z))
		hi = hi.max(Vector2(p.x, p.z))
	lo -= Vector2(MARGIN, MARGIN)
	hi += Vector2(MARGIN, MARGIN)
	var centre := (lo + hi) * 0.5
	var half := (hi - lo) * 0.5
	# Pull the centre most of the way back to the ring's middle: steady framing.
	centre = centre * 0.35
	var aspect := 16.0 / 9.0
	var vp := get_viewport()
	if vp != null:
		var sz := vp.get_visible_rect().size
		if sz.y > 0.0:
			aspect = sz.x / sz.y
	# Seen from above at PITCH, depth shrinks by sin(pitch) on screen.
	# Perspective draws the near half bigger, and the HUD's bars sit on the
	# top and bottom of the screen: leave room for both.
	# (Round 4: tighter, so the marbles read bigger; the ring's far edge
	# may tuck under the top panel's corners, never its middle.)
	var need := maxf(half.y * sin(deg_to_rad(-PITCH)) * 1.06 + HUD_ROOM, half.x / aspect)
	var reach := need / tan(deg_to_rad(FOV * 0.5))
	var want := Vector3(centre.x, 0.0, centre.y - half.y * 0.02)
	if _snap:
		_snap = false
		_focus = want
		_reach = reach
	_focus = _focus.lerp(want, 1.0 - exp(-2.0 * delta))
	_reach = lerpf(_reach, reach, 1.0 - exp(-1.5 * delta))
	_punch = maxf(0.0, _punch - delta * 3.6)
	var eff_reach := _reach * (1.0 - 0.075 * _punch * _punch)
	trauma = maxf(0.0, trauma - delta * 1.5)
	var shake := trauma * trauma * MAX_SHAKE * CameraRig.strength()
	var jitter := Vector3(_noise.get_noise_2d(_t * 30.0, 0.0), _noise.get_noise_2d(0.0, _t * 30.0), 0.0) * shake
	global_position = _focus + global_basis.z * eff_reach + global_basis * jitter
