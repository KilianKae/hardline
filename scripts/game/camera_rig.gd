class_name CameraRig
extends Camera2D
## The match camera (purely cosmetic). Follows the local player with a lead
## toward the mouse, shakes from trauma (noise × trauma², decaying, capped
## and scaled by Settings), kicks opposite the aim on the player's own shots,
## punches the zoom on own kills, and can focus a point for the match-end
## slow motion. Numbers follow docs/research/game_feel.md (W = 1280 px).
##
## Shake, kick, roll and zoom punch never move the player's aim:
## `stable_mouse()` gives the world point under the mouse without them.

## Camera lead: target = player + (mouse - player) * LEAD, capped (~25 % W).
const LEAD := 0.3
const LEAD_CAP := 320.0
## Follow smoothing: 1 - exp(-FOLLOW * dt).
const FOLLOW := 10.0
## Shake at trauma 1: offset (~1.25 % W) and roll (1 deg).
const MAX_OFFSET := 16.0
const MAX_ROLL := 0.0175
## Trauma lost per second.
const DECAY := 0.8
const NOISE_SPEED := 32.0
## Directional kick: decay rate (1/s) and cap (px).
const KICK_RETURN := 14.0
const KICK_CAP := 40.0
## Zoom punch decay rate (1/s).
const PUNCH_RETURN := 7.0

var trauma := 0.0
var _kick := Vector2.ZERO
var _punch := 0.0
var _noise := FastNoiseLite.new()
var _t := 0.0
var _base_zoom := 1.0
var _focus := false
var _focus_pos := Vector2.ZERO
var _focus_zoom := 1.0
var _applied := Vector2.ZERO

func _ready() -> void:
	ignore_rotation = false
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 1.0
	_noise.seed = randi()

## 0..1 shake scale from the settings (the on/off switch and the slider).
static func strength() -> float:
	return clampf(Settings.shake_strength, 0.0, 1.0) if Settings.screen_shake else 0.0

## Adds shake trauma (0..1); the visible shake grows with trauma².
func add_trauma(amount: float) -> void:
	trauma = clampf(trauma + amount, 0.0, 1.0)

## Pushes the view `px` pixels along `dir` (springs back).
func kick(dir: Vector2, px: float) -> void:
	_kick = (_kick + dir * px).limit_length(KICK_CAP)

## Brief zoom-in, e.g. 0.06 for +6 %.
func punch(amount: float) -> void:
	_punch = maxf(_punch, amount)

## Glide toward `pos` and zoom to `zoom_to` until release().
func focus(pos: Vector2, zoom_to: float) -> void:
	_focus = true
	_focus_pos = pos
	_focus_zoom = zoom_to

func release() -> void:
	_focus = false

## Per frame from the arena; `target` is the local player or null.
func follow(target: Node2D, delta: float) -> void:
	_t += delta
	var goal := position
	if _focus:
		goal = _focus_pos
	elif target != null:
		var look := stable_mouse()
		if Settings.bot and target is Player:
			# An AI-driven test player looks where it aims, not at the OS mouse.
			look = target.global_position + Vector2.RIGHT.rotated((target as Player).aim) * 300.0
		var lead := (look - target.global_position) * LEAD
		goal = target.global_position + lead.limit_length(LEAD_CAP)
	var k := 1.0 - exp(-(FOLLOW * 0.6 if _focus else FOLLOW) * delta)
	position = position.lerp(goal, k)
	_base_zoom = lerpf(_base_zoom, _focus_zoom if _focus else 1.0, 1.0 - exp(-6.0 * delta))
	trauma = maxf(0.0, trauma - DECAY * delta)
	_kick = _kick * exp(-KICK_RETURN * delta)
	_punch = _punch * exp(-PUNCH_RETURN * delta)
	var s := strength()
	var shake := trauma * trauma * s
	var n := Vector2(_noise.get_noise_2d(1.0, _t * NOISE_SPEED), _noise.get_noise_2d(57.0, _t * NOISE_SPEED))
	_applied = n * MAX_OFFSET * shake + _kick * s
	offset = _applied
	rotation = _noise.get_noise_2d(113.0, _t * NOISE_SPEED) * MAX_ROLL * shake
	zoom = Vector2.ONE * _base_zoom * (1.0 + _punch * s)

## World point under the mouse as if the camera had no shake, kick, roll
## or zoom punch (aim input uses this, so juice never changes the aim).
func stable_mouse() -> Vector2:
	var actual := get_global_mouse_position()
	var vp := get_viewport()
	if vp == null:
		return actual
	var s := vp.get_mouse_position() - vp.get_visible_rect().size / 2.0
	return actual - _applied - (s / zoom.x).rotated(rotation) + s / _base_zoom

## The aim point for `node`'s viewport: the rig's stable mouse when the
## current camera is a CameraRig, else the plain global mouse position.
static func mouse_world(node: CanvasItem) -> Vector2:
	var cam := node.get_viewport().get_camera_2d()
	if cam is CameraRig:
		return (cam as CameraRig).stable_mouse()
	return node.get_global_mouse_position()
