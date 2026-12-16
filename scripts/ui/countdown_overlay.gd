class_name CountdownOverlay
extends Control
## The start of every match: "GET READY" with the map's name while the
## first countdown has more than 3 s, then a big 3-2-1 (sound `countdown`
## on each number) and GO! (sound `go`) when the host's FLOW says PLAYING.
## Players can already move; nobody fires until GO.

const Y := 0.30  # number centre, share of the screen height (above the local player)
const GO_COLOR := Color("#5ee06a")

var _left := 0.0
var _running := false
var _shown := -1
var _number: Label
var _sub: Label
var _ready_label: Label
var _go_tween: Tween

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_number = UiTheme.label("", 132, UiTheme.TEXT, 16)
	_number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_number.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(_number)
	_ready_label = UiTheme.label("GET READY", 54, UiTheme.ACCENT_2, 10)
	_ready_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_ready_label)
	_sub = UiTheme.label("", 24, UiTheme.TEXT, 6)
	_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_sub)
	visible = false

## Counts down `left` seconds (the host's COUNTDOWN phase) on `map_name`.
func start(left: float, map_name: String) -> void:
	_left = left
	_running = true
	_shown = -1
	if _go_tween != null:
		_go_tween.kill()
	_number.text = ""
	_number.modulate = Color.WHITE
	_sub.text = map_name.to_upper()
	_sub.modulate.a = 1.0
	_ready_label.modulate.a = 1.0
	visible = true
	_place()

## GO! The match is on.
func go() -> void:
	_running = false
	visible = true
	_ready_label.modulate.a = 0.0
	_number.text = "GO!"
	_number.add_theme_color_override("font_color", GO_COLOR)
	_number.reset_size()
	_place()
	_pop(1.7)
	Audio.flat("go", 0.0)
	if _go_tween != null:
		_go_tween.kill()
	_go_tween = create_tween().set_ignore_time_scale(true)
	_go_tween.tween_interval(0.55)
	_go_tween.tween_property(_number, "modulate:a", 0.0, 0.35)
	_go_tween.parallel().tween_property(_sub, "modulate:a", 0.0, 0.35)
	_go_tween.tween_callback(func() -> void: visible = false)

func hide_now() -> void:
	_running = false
	visible = false

func _place() -> void:
	var c := Vector2(size.x / 2.0, size.y * Y)
	_number.reset_size()
	_number.pivot_offset = _number.size / 2.0
	_number.position = c - _number.size / 2.0
	_ready_label.reset_size()
	_ready_label.position = Vector2(c.x - _ready_label.size.x / 2.0, c.y - _ready_label.size.y / 2.0)
	_sub.reset_size()
	_sub.position = Vector2(c.x - _sub.size.x / 2.0, c.y + 72.0)

func _pop(from: float) -> void:
	_number.scale = Vector2.ONE * from
	_number.modulate.a = 1.0
	var tw := _number.create_tween().set_ignore_time_scale(true)
	tw.tween_property(_number, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _process(delta: float) -> void:
	if not _running:
		if visible:
			queue_redraw()  # the GO fade
		return
	_left -= delta
	var n := ceili(_left)
	_ready_label.modulate.a = 1.0 if n > 3 else 0.0
	if n > 3 or n < 1:
		if n < 1:
			_number.modulate.a = move_toward(_number.modulate.a, 0.0, delta * 3.0)
		queue_redraw()
		return
	if n != _shown:
		_shown = n
		_number.text = str(n)
		_number.add_theme_color_override("font_color", UiTheme.ACCENT_2 if n > 1 else UiTheme.ACCENT)
		_place()
		_pop(2.1)
		Audio.flat("countdown", -2.0, 0.0, 1.0 + (3 - n) * 0.06)
	# Each number shrinks a little and fades toward the next.
	var frac := _left - floorf(_left)
	_number.modulate.a = 0.6 + 0.4 * smoothstep(0.0, 0.45, frac)
	queue_redraw()

## A soft dark disc behind the number and the map name (readable over any
## floor or wall).
func _draw() -> void:
	var a := _number.modulate.a if _number.text != "" else 0.0
	if a <= 0.01:
		return
	var c := Vector2(size.x / 2.0, size.y * Y + 24.0)
	for i in range(6):
		var k := 1.0 - i / 6.0
		draw_circle(c, 70.0 + 26.0 * i, Color(0.0, 0.0, 0.02, 0.085 * a * k))
