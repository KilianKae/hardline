class_name PullCam
extends Camera3D
## Timberline's camera, the same on every screen: everyone watches the turn
## from where the turn-taker looks. It orbits the tower while choosing (a
## corner view shows two faces, so every layer has an end toward you),
## comes in close beside the block while it slides out, breathing a little,
## rises to the top to set it down, and pulls back to watch a fall. Shake
## follows the tower's sway.

enum Mode { ORBIT, SELECT, PULL, PLACE, SETTLE, FALL }

var mode := Mode.ORBIT
var yaw := deg_to_rad(45.0)
var focus := Vector3(0.0, 7.0, 0.0)
var dist := 34.0
var pitch := deg_to_rad(12.0)
var shake := 0.0
var _t := 0.0
var _kick := 0.0
var _noise := FastNoiseLite.new()
## Where the focus sits across the screen, -1 left edge .. 1 right edge (0 the
## middle). The menu sets it so the tower stays clear of its left column.
var frame_x := 0.0

func _ready() -> void:
	fov = 46.0
	near = 0.2
	far = 900.0
	_noise.frequency = 1.6
	_noise.seed = 9

## A knock (a block dropped, the tower fell): the camera jolts.
func kick(amount: float) -> void:
	_kick = maxf(_kick, amount)

## ctx: corner, height (tower top), sel_pos, axis (the pull end's direction),
## top (where the block goes), wobble.
func follow(dt: float, ctx: Dictionary) -> void:
	_t += dt
	var h := float(ctx.get("height", 15.0))
	var want_yaw := PullTurn.yaw_of(int(ctx.get("corner", 0)))
	var want_focus := Vector3(0.0, h * 0.5, 0.0)
	var want_dist := 34.0
	var want_pitch := deg_to_rad(12.0)
	var rate := 2.2
	match mode:
		Mode.ORBIT:
			want_yaw = yaw + dt * 0.12
			want_focus = Vector3(0.0, h * 0.48, 0.0)
			want_dist = 30.0 + h * 0.6
			want_pitch = deg_to_rad(10.0)
			rate = 1.0
		Mode.SELECT:
			var sp: Vector3 = ctx.get("sel_pos", want_focus)
			want_focus = Vector3(0.0, clampf(sp.y, 3.5, maxf(3.5, h - 2.0)), 0.0)
			want_dist = 27.0
			want_pitch = deg_to_rad(9.0)
		Mode.PULL:
			var p: Vector3 = ctx.get("sel_pos", want_focus)
			var ax: Vector3 = ctx.get("axis", Vector3.RIGHT)
			# Beside the end that comes out, a quarter turn off its axis, toward
			# the side the view was on.
			var view := PullTurn.view_dir(int(ctx.get("corner", 0)))
			var side := ax.cross(Vector3.UP)
			if side.dot(view) < 0.0:
				side = -side
			var dir := (ax * 0.78 + side * 0.62).normalized()
			want_yaw = atan2(dir.x, dir.z)
			want_focus = p + ax * 2.2
			want_dist = 15.5
			# Low blocks: look down onto them rather than along the stump top.
			want_pitch = deg_to_rad(7.0 + 3.0 * sin(_t * 0.6) + 3.2 * maxf(0.0, 4.0 - p.y))
			rate = 2.6
		Mode.PLACE:
			var top: Vector3 = ctx.get("top", Vector3(0, h, 0))
			want_focus = top + Vector3.UP * 0.5
			want_dist = 20.0
			want_pitch = deg_to_rad(24.0)
		Mode.SETTLE:
			want_focus = Vector3(0.0, h * 0.62, 0.0)
			want_dist = 27.0 + h * 0.25
			want_pitch = deg_to_rad(14.0)
			rate = 1.6
		Mode.FALL:
			want_yaw = yaw + dt * 0.08
			want_focus = Vector3(0.0, maxf(2.0, h * 0.3), 0.0)
			want_dist = 46.0
			want_pitch = deg_to_rad(20.0)
			rate = 1.2
	var k := 1.0 - exp(-rate * dt)
	yaw = lerp_angle(yaw, want_yaw, k)
	focus = focus.lerp(want_focus, k)
	dist = lerpf(dist, want_dist, k)
	pitch = lerp_angle(pitch, want_pitch, k)
	var w := float(ctx.get("wobble", 0.0))
	shake = lerpf(shake, clampf(w * 0.012, 0.0, 0.35), 1.0 - exp(-6.0 * dt))
	_kick = maxf(0.0, _kick - dt * 1.8)
	var j := shake + _kick
	var off := Vector3(_noise.get_noise_2d(_t * 9.0, 0.0), _noise.get_noise_2d(0.0, _t * 9.0), _noise.get_noise_2d(_t * 9.0, 50.0)) * j
	# A slow breath while the block slides: the tension of holding still.
	var breath := Vector3(0.0, sin(_t * 1.3) * 0.06, 0.0) if mode == Mode.PULL else Vector3.ZERO
	var eye := focus + Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * dist
	eye.y = maxf(eye.y, 0.6)
	look_at_from_position(eye + off + breath, focus + off * 0.4, Vector3.UP)
	# Slide the image sideways (h_offset moves the lens, not the aim).
	var vp := get_viewport()
	var aspect := 16.0 / 9.0
	if vp != null and vp.get_visible_rect().size.y > 0.0:
		aspect = vp.get_visible_rect().size.x / vp.get_visible_rect().size.y
	h_offset = -frame_x * dist * tan(deg_to_rad(fov) * 0.5) * aspect
