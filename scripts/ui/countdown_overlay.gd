class_name CountdownOverlay
extends Control
## The start of every match: "GET READY" with the map's name while the
## first countdown has more than 3 s, then a big 3-2-1 (sound `countdown`
## on each number) and GO! (sound `go`) when the host's FLOW says PLAYING.
## Players can already move; nobody fires until GO. Under the number: the
## map's name and the mode with its goal.

const Y := 0.30  # number centre, share of the screen height (above the local player)
## ... or below it, while the camera lead puts you in the top half (players
## can move during the countdown: the block never sits on your soldier).
const LOW_Y := 0.58
const GO_COLOR := Color("#5ee06a")

var arena: Node  # arena.gd (the mode's goal line, through its HUD)
var _left := 0.0
var _running := false
var _shown := -1
var _number: Label
var _sub: Label
var _goal: Label
var _ready_label: Label
var _go_tween: Tween
var _y := Y

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_number = UiTheme.display("", 132, UiTheme.TEXT, 16)
	_number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_number.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(_number)
	_ready_label = UiTheme.display("GET READY", 54, UiTheme.ACCENT_2, 10)
	_ready_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_ready_label)
	_sub = UiTheme.display("", 26, UiTheme.TEXT, 6)
	_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_sub)
	_goal = UiTheme.bold("", 15, UiTheme.ACCENT_2, 5)
	_goal.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_goal)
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
	_goal.text = _goal_text()
	_goal.modulate.a = 1.0
	_ready_label.modulate.a = 1.0
	visible = true
	_y = Y
	_pick_band()
	_place()

## The band clear of your soldier (a little hysteresis, so it doesn't hop
## while you stand mid-screen); checked as each number shows.
func _pick_band() -> void:
	var me: Node2D = arena.get("local_player") if arena != null else null
	if me == null or not is_instance_valid(me) or not me.visible:
		return
	var y := me.get_global_transform_with_canvas().origin.y / maxf(size.y, 1.0)
	if y < 0.45:
		_y = LOW_Y
	elif y > 0.55:
		_y = Y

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
	_go_tween.parallel().tween_property(_goal, "modulate:a", 0.0, 0.35)
	_go_tween.tween_callback(func() -> void: visible = false)

func hide_now() -> void:
	_running = false
	visible = false

func _place() -> void:
	var c := Vector2(size.x / 2.0, size.y * _y)
	_number.reset_size()
	_number.pivot_offset = _number.size / 2.0
	_number.position = c - _number.size / 2.0
	_ready_label.reset_size()
	_ready_label.position = Vector2(c.x - _ready_label.size.x / 2.0, c.y - _ready_label.size.y / 2.0)
	_sub.reset_size()
	_sub.position = Vector2(c.x - _sub.size.x / 2.0, c.y + 70.0)
	_goal.reset_size()
	_goal.position = Vector2(c.x - _goal.size.x / 2.0, c.y + 104.0)

## "DEATHMATCH · First to 25 frags" (the mode's line under the clock).
func _goal_text() -> String:
	if arena == null:
		return ""
	var mode := str(arena.get("mode"))
	var hud: Node = arena.get("hud")
	# Only the goal itself ("First to 25 frags"), not the live standing after it.
	# (Gun Game's line has no standing: "19 guns · a rocket launcher kill wins".)
	var goal: String = str(hud.call("goal_text")) if hud != null else ""
	if mode != "gun":
		goal = goal.get_slice(" · ", 0)
	var mode_name := str(Settings.MODE_NAMES.get(mode, mode)).to_upper()
	return mode_name if goal == "" else "%s  ·  %s" % [mode_name, goal]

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
		# The mode's state may land after start() (the limit then is ModeView's default).
		_goal.text = _goal_text()
		_pick_band()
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
	var c := Vector2(size.x / 2.0, size.y * _y + 34.0)
	for i in range(7):
		var k := 1.0 - i / 7.0
		draw_circle(c, 70.0 + 28.0 * i, Color(0.0, 0.0, 0.02, 0.09 * a * k))
