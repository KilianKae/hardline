class_name PullInput
extends RefCounted
## A person's hands for PullTurn: keyboard, gamepad and mouse together (a
## hot-seat game passes the same devices round).
##
## Choosing: arrows / WASD / D-pad / left stick move the cursor, Q E or the
## shoulder buttons turn the tower a corner, Space / Enter / A take hold;
## the mouse picks the block under it and a click takes hold. Pulling: S or
## Down pulls toward you, W or Up pushes (held keys ease in: a tap is a
## nudge), the left stick sets the speed (its square: fine near the
## middle), or hold the mouse button and drag down. Esc / Backspace / B or
## the right button lets go. Placing: left / right choose the slot (the
## mouse too), Space / Enter / A or a click sets it down.

const REPEAT_FIRST := 0.32
const REPEAT := 0.11
const DEAD := 0.22
## Keyboard pull: starting speed of a held key, full speed after RAMP s.
const KEY_START := 0.18
const RAMP := 1.6
## Mouse pull: pixels of drag before it moves, and more for full speed.
const DRAG_DEAD := 10.0
const DRAG_FULL := 260.0

var camera: Camera3D
var tower: PullTower
var _held_dir := Vector2i.ZERO
var _repeat := 0.0
var _key_t := 0.0
var _mouse_drag := false
## Where the button went down: the drag's distance from it sets the speed.
var drag_from := Vector2.ZERO
var _mouse_rate := 0.0
## Pads seen sending events (a connected pad, or one a test feeds).
var _pads := {}
var _mouse_moved := false
var _mouse_pos := Vector2.ZERO
var _queued := {}

## Edge-triggered presses arrive as events (the scene forwards them).
func handle_event(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k != null and k.pressed and not k.echo:
		match k.physical_keycode:
			KEY_SPACE, KEY_ENTER, KEY_KP_ENTER:
				_queued.confirm = true
			KEY_ESCAPE, KEY_BACKSPACE:
				_queued.back = true
			KEY_Q:
				_queued.rotate = -1
			KEY_E:
				_queued.rotate = 1
	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		_pads[event.device] = true
	var jb := event as InputEventJoypadButton
	if jb != null and jb.pressed:
		match jb.button_index:
			JOY_BUTTON_A:
				_queued.confirm = true
			JOY_BUTTON_B:
				_queued.back = true
			JOY_BUTTON_LEFT_SHOULDER:
				_queued.rotate = -1
			JOY_BUTTON_RIGHT_SHOULDER:
				_queued.rotate = 1
	var mb := event as InputEventMouseButton
	if mb != null:
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_queued.click = true
				_mouse_drag = true
				drag_from = mb.position
			else:
				_mouse_drag = false
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			_queued.back = true
		_mouse_pos = mb.position
	var mm := event as InputEventMouseMotion
	if mm != null:
		_mouse_moved = true
		_mouse_pos = mm.position

func clear() -> void:
	_queued.clear()
	_mouse_drag = false
	_mouse_rate = 0.0

## Connected pads and any that sent an event.
func _joys() -> Array:
	var out: Array = Input.get_connected_joypads()
	for d: int in _pads:
		if not d in out:
			out.append(d)
	return out

## While dragging to pull: 0..1 of the way to full speed (for the HUD's band).
func drag_amount() -> float:
	return _mouse_rate if _mouse_drag else 0.0

func dragging() -> bool:
	return _mouse_drag

func mouse_pos() -> Vector2:
	return _mouse_pos

func intent(turn: PullTurn, dt: float) -> Dictionary:
	var out := {}
	var q := _queued
	_queued = {}
	var dir := _dir()
	match turn.stage:
		PullTurn.Stage.SELECT:
			var step := _repeat_step(dir, dt)
			if step != Vector2i.ZERO:
				out.nav = step
			if q.has("rotate"):
				out.rotate = int(q.rotate)
			if _mouse_moved:
				out.pick = _pick()
			if q.get("confirm", false):
				out.grab = true
			elif q.get("click", false):
				var p := _pick()
				if p >= 0:
					out.pick = p
					out.grab = p == turn.sel or turn.is_candidate(p)
		PullTurn.Stage.PULL:
			out.pull = _pull_rate(dt)
			if q.get("back", false):
				out.release = true
		PullTurn.Stage.PLACE:
			var step2 := _repeat_step(dir, dt)
			if step2.x != 0:
				out.slot = step2.x
			if _mouse_moved:
				var sp := _slot_under_mouse(turn)
				if sp >= 0:
					out.slot_pick = sp
			if q.get("confirm", false) or q.get("click", false):
				out.drop = true
	_mouse_moved = false
	return out

## Held direction from keys, D-pad and stick (y up = +1).
func _dir() -> Vector2:
	var v := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_LEFT) or Input.is_physical_key_pressed(KEY_A):
		v.x -= 1.0
	if Input.is_physical_key_pressed(KEY_RIGHT) or Input.is_physical_key_pressed(KEY_D):
		v.x += 1.0
	if Input.is_physical_key_pressed(KEY_UP) or Input.is_physical_key_pressed(KEY_W):
		v.y += 1.0
	if Input.is_physical_key_pressed(KEY_DOWN) or Input.is_physical_key_pressed(KEY_S):
		v.y -= 1.0
	for joy in _joys():
		if Input.is_joy_button_pressed(joy, JOY_BUTTON_DPAD_LEFT):
			v.x -= 1.0
		if Input.is_joy_button_pressed(joy, JOY_BUTTON_DPAD_RIGHT):
			v.x += 1.0
		if Input.is_joy_button_pressed(joy, JOY_BUTTON_DPAD_UP):
			v.y += 1.0
		if Input.is_joy_button_pressed(joy, JOY_BUTTON_DPAD_DOWN):
			v.y -= 1.0
		var s := Vector2(Input.get_joy_axis(joy, JOY_AXIS_LEFT_X), -Input.get_joy_axis(joy, JOY_AXIS_LEFT_Y))
		if s.length() > DEAD:
			v += s
	return v.limit_length(1.0)

func _repeat_step(dir: Vector2, dt: float) -> Vector2i:
	var d := Vector2i.ZERO
	if absf(dir.x) > 0.5 and absf(dir.x) >= absf(dir.y):
		d.x = int(signf(dir.x))
	elif absf(dir.y) > 0.5:
		d.y = int(signf(dir.y))
	if d == Vector2i.ZERO:
		_held_dir = d
		return d
	if d != _held_dir:
		_held_dir = d
		_repeat = REPEAT_FIRST
		return d
	_repeat -= dt
	if _repeat <= 0.0:
		_repeat = REPEAT
		return d
	return Vector2i.ZERO

## -1 push .. 1 pull toward you.
func _pull_rate(dt: float) -> float:
	# Stick: its square, so the middle of its travel is fine control.
	var stick := 0.0
	for joy in _joys():
		var y := -Input.get_joy_axis(joy, JOY_AXIS_LEFT_Y)
		var ry := -Input.get_joy_axis(joy, JOY_AXIS_RIGHT_Y)
		for a: float in [y, ry]:
			if absf(a) > DEAD and absf(a) > absf(stick):
				stick = a
	if stick != 0.0:
		var m := (absf(stick) - DEAD) / (1.0 - DEAD)
		_key_t = 0.0
		return -signf(stick) * m * m
	# Keys: down pulls, up pushes, easing in while held.
	var k := 0.0
	if Input.is_physical_key_pressed(KEY_DOWN) or Input.is_physical_key_pressed(KEY_S):
		k += 1.0
	if Input.is_physical_key_pressed(KEY_UP) or Input.is_physical_key_pressed(KEY_W):
		k -= 1.0
	for joy in _joys():
		if Input.is_joy_button_pressed(joy, JOY_BUTTON_DPAD_DOWN):
			k += 1.0
		if Input.is_joy_button_pressed(joy, JOY_BUTTON_DPAD_UP):
			k -= 1.0
	if k != 0.0:
		_key_t += dt
		var e := clampf(_key_t / RAMP, 0.0, 1.0)
		return signf(k) * lerpf(KEY_START, 1.0, e * e)
	_key_t = 0.0
	# Mouse: hold the button and draw the mouse down to pull (up to push):
	# like a rubber band, the further from where you pressed, the faster.
	if _mouse_drag:
		var dy := _mouse_pos.y - drag_from.y
		var m := clampf((absf(dy) - DRAG_DEAD) / DRAG_FULL, 0.0, 1.0)
		_mouse_rate = signf(dy) * m * m
		return _mouse_rate
	_mouse_rate = 0.0
	return 0.0

## The block under the mouse, or -1.
func _pick() -> int:
	if camera == null or tower == null or not camera.is_inside_tree():
		return -1
	var from := camera.project_ray_origin(_mouse_pos)
	var to := from + camera.project_ray_normal(_mouse_pos) * 200.0
	var q := PhysicsRayQueryParameters3D.create(from, to)
	var hit := camera.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or hit.collider == null:
		return -1
	return int((hit.collider as Node).get_meta("block", -1))

## The drop slot nearest the mouse on screen, or -1.
func _slot_under_mouse(turn: PullTurn) -> int:
	if camera == null or turn.slots.is_empty():
		return -1
	var best := -1
	var best_d := 1e9
	for k in range(turn.slots.size()):
		var t: Transform3D = turn.slots[k]
		if camera.is_position_behind(t.origin):
			continue
		var d := camera.unproject_position(t.origin).distance_to(_mouse_pos)
		if d < best_d:
			best_d = d
			best = k
	return best if best_d < 220.0 else -1
