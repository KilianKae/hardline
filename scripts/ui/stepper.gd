extends Button
## A "‹ value ›" picker that works the same with mouse, keyboard and pad:
## left/right (D-pad, stick, arrow keys) step through the options, a click
## on the left part steps back, anywhere else (or accept) steps forward.

signal changed(index: int)

var options: Array = []
var index := 0
var wrap := true

func setup(opts: Array, current: int, min_width := 240.0) -> void:
	options = opts
	index = clampi(current, 0, maxi(0, opts.size() - 1))
	custom_minimum_size = Vector2(min_width, 44)
	focus_mode = Control.FOCUS_ALL
	alignment = HORIZONTAL_ALIGNMENT_CENTER
	clip_text = true
	_refresh()
	mouse_entered.connect(func() -> void: Audio.flat("ui_hover", -18.0))

## Replaces the options (the custom game page narrows them per mode).
func set_options(opts: Array, current: int) -> void:
	options = opts
	index = clampi(current, 0, maxi(0, opts.size() - 1))
	_refresh()

func set_index(i: int, emit := false) -> void:
	if options.is_empty():
		return
	i = posmod(i, options.size()) if wrap else clampi(i, 0, options.size() - 1)
	if i == index:
		return
	index = i
	_refresh()
	if emit:
		changed.emit(index)

func step(dir: int) -> void:
	var before := index
	set_index(index + dir, true)
	Audio.flat("ui_click", -10.0 if index != before else -16.0, 0.0)

func _refresh() -> void:
	text = str(options[index]) if index < options.size() else ""
	queue_redraw()

func _gui_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_left", true):
		step(-1)
		accept_event()
	elif event.is_action_pressed("ui_right", true) or event.is_action_pressed("ui_accept"):
		step(1)
		accept_event()
	elif event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			grab_focus()
			step(-1 if mb.position.x < size.x * 0.3 else 1)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			step(-1)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			step(1)
			accept_event()

func _draw() -> void:
	var lit := has_focus() or is_hovered()
	var col := UiTheme.ACCENT_2 if has_focus() else (Color.WHITE if lit else UiTheme.MUTED)
	var mid := size.y / 2.0
	var s := 6.0
	var can_back := wrap or index > 0
	var can_fwd := wrap or index < options.size() - 1
	if can_back:
		var x := 16.0
		draw_polyline(PackedVector2Array([Vector2(x + s, mid - s), Vector2(x, mid), Vector2(x + s, mid + s)]), col, 2.5, true)
	if can_fwd:
		var x := size.x - 16.0
		draw_polyline(PackedVector2Array([Vector2(x - s, mid - s), Vector2(x, mid), Vector2(x - s, mid + s)]), col, 2.5, true)
