class_name MarbleFallCam
extends Control
## A rival going over the edge out of your view: a small picture-in-picture
## in the bottom-right corner (clear of your marble, the feed and the
## standings) that looks at where it went off for a moment, with its name
## on a plate. Audit 4: falls happened to bots out of view, so the danger
## never showed. A newer fall replaces the one showing.

const SHOW_FOR := 2.6
## A quarter of the screen's width at most, 16:9.
const SIZE := Vector2(384, 216)
const MARGIN := 18.0

var _cont: SubViewportContainer
## Drawn over the picture (a Control draws under its children).
var _over: Control
var _cam: MarbleCamera
var _left := 0.0
var _at := Vector3.ZERO
var _drop := Vector3.ZERO
var _text := ""
var _col := Color.WHITE

func setup(world: World3D) -> MarbleFallCam:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cont = SubViewportContainer.new()
	_cont.stretch = true
	_cont.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_cont)
	var svp := SubViewport.new()
	svp.world_3d = world
	svp.gui_disable_input = true
	svp.handle_input_locally = false
	svp.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	_cont.add_child(svp)
	_cam = MarbleCamera.new()
	svp.add_child(_cam)
	_cam.set_process(false)
	_cam.make_current()
	_over = Control.new()
	_over.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_over.set_anchors_preset(Control.PRESET_FULL_RECT)
	_over.draw.connect(_draw_over)
	add_child(_over)
	visible = false
	return self

## A marble (`who`, its colour) went over near `at` (where it was last on the ground).
func show_fall(who: String, col: Color, at: Vector3) -> void:
	_at = at
	_text = "%s GOES OVER!" % who.to_upper()
	_col = col
	_left = SHOW_FOR
	visible = true
	_drop = at

## Follows the marble while it drops (its position, or none once it's gone).
func step(delta: float, marble: Vector3, has_marble: bool) -> void:
	if _left <= 0.0:
		return
	_left -= delta
	if _left <= 0.0:
		visible = false
		return
	# The edge it left and the marble dropping away, both in frame (the
	# camera is set outright: its own easing can't keep up with a drop).
	# Past a 12 m drop it's a speck in the void: hold there.
	if has_marble and marble.y < _at.y - 0.2 and _at.y - marble.y < 12.0:
		_drop = marble
	var focus := _at.lerp(_drop, 0.6)
	var dy := _at.y - _drop.y
	_cam.size = clampf(8.0 + dy * 1.3, 8.0, 22.0)
	_cam.global_position = focus + _cam.global_basis.z * MarbleCamera.DISTANCE
	_over.queue_redraw()

func hide_now() -> void:
	_left = 0.0
	visible = false

func showing() -> bool:
	return _left > 0.0

func _process(_d: float) -> void:
	if not visible:
		return
	var sz := get_viewport_rect().size
	position = Vector2.ZERO
	size = sz
	var box := SIZE * minf(1.0, sz.x * 0.24 / SIZE.x)
	_cont.position = Vector2(sz.x - box.x - MARGIN, sz.y - box.y - MARGIN)
	_cont.size = box
	_over.size = sz

func _draw_over() -> void:
	var r := Rect2(_cont.position, _cont.size)
	var a := clampf(_left * 3.0, 0.0, 1.0)
	var bold := UiTheme.bold_font()
	var w := bold.get_string_size(_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
	var plate := Rect2(r.position.x + 8, r.position.y + 8, minf(w + 24.0, r.size.x - 16.0), 30)
	_over.draw_rect(r.grow(3.0), Color(UiTheme.HUD_EDGE, a), false, 3.0)
	_over.draw_style_box(UiTheme.box(Color(UiTheme.HUD_PANEL, 0.95 * a), Color(UiTheme.HUD_EDGE, a), 8, 1), plate)
	_over.draw_string(bold, plate.position + Vector2(12, 21), _text, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 40.0, 18, Color(_col.lightened(0.25), a))
