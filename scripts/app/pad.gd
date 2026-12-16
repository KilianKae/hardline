extends Node
## Gamepad support (autoload `Pad`): which device the human is using right
## now, the hidden cursor in pad mode, and focus for pad menu navigation.
##
## Moving the mouse (or clicking, or typing) switches to mouse aim; touching
## a stick, trigger or button switches to pad aim. In pad mode PlayerInput
## reports its aim point here and the (hidden) mouse cursor is warped onto it
## every frame, so everything that follows the mouse (HUD crosshair, camera
## look-ahead) follows the stick without knowing about pads.

signal device_changed(pad: bool)

## Stick dead zone for "the player touched the pad" (PlayerInput uses its own).
const WAKE := 0.5
## Mouse travel (px) that switches back to mouse aim.
const MOUSE_WAKE := 14.0

var using_pad := false
var _aim_point := Vector2.ZERO
var _aim_msec := -100000
var _warped := Vector2(-100000, -100000)
var _mouse_travel := 0.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# After the scene (camera included) moved this frame.
	process_priority = 100

## PlayerInput's pad aim (a world point) for this frame.
func set_aim_point(world: Vector2) -> void:
	_aim_point = world
	_aim_msec = Time.get_ticks_msec()

func _set_pad(on: bool) -> void:
	if on == using_pad:
		return
	using_pad = on
	_mouse_travel = 0.0
	device_changed.emit(on)

func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton:
		if event.pressed:
			_set_pad(true)
	elif event is InputEventJoypadMotion:
		if absf((event as InputEventJoypadMotion).axis_value) >= WAKE:
			_set_pad(true)
	elif event is InputEventMouseMotion:
		if not using_pad:
			return
		var m := event as InputEventMouseMotion
		# Our own warp may come back as a motion event: ignore it.
		if m.position.distance_to(_warped) < 3.0:
			return
		_mouse_travel += m.relative.length()
		if _mouse_travel >= MOUSE_WAKE:
			_set_pad(false)
	elif event is InputEventMouseButton:
		if event.pressed:
			_set_pad(false)
	elif event is InputEventKey:
		if event.pressed and not event.is_echo():
			_set_pad(false)

func _process(delta: float) -> void:
	_mouse_travel = move_toward(_mouse_travel, 0.0, delta * 30.0)
	if not using_pad:
		return
	_focus_for_pad()
	var fresh := Time.get_ticks_msec() - _aim_msec < 250
	if not fresh or not DisplayServer.has_feature(DisplayServer.FEATURE_MOUSE):
		return
	if not get_window().has_focus() or get_viewport().gui_get_focus_owner() != null:
		return
	var vp := get_viewport()
	var target := vp.get_canvas_transform() * _aim_point
	var size := vp.get_visible_rect().size
	target = target.clamp(Vector2(2, 2), size - Vector2(2, 2))
	if vp.get_mouse_position().distance_to(target) > 0.5:
		vp.warp_mouse(target)
	_warped = target

## Pad navigation needs a focused control: when nothing has focus, give it
## to the first visible button of the scene (the HUD pause menu, dialogs).
func _focus_for_pad() -> void:
	var vp := get_viewport()
	if vp.gui_get_focus_owner() != null:
		return
	var frame := Engine.get_process_frames()
	if frame % 10 != 0:
		return  # a few times a second is plenty
	var scene := get_tree().current_scene
	if scene == null:
		return
	var b := _first_button(scene)
	if b != null:
		b.grab_focus()

## The world (Node2D branches) never holds buttons, so it is skipped.
func _first_button(node: Node) -> Button:
	for c in node.get_children():
		if c is Node2D or (c is CanvasItem and not (c as CanvasItem).visible):
			continue
		if c is CanvasLayer and not (c as CanvasLayer).visible:
			continue
		if c is Button:
			var b := c as Button
			if b.is_visible_in_tree() and not b.disabled and b.focus_mode != Control.FOCUS_NONE:
				return b
		var inner := _first_button(c)
		if inner != null:
			return inner
	return null
