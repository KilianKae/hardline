extends CanvasLayer
## Contextual control hints during a match (Settings.show_hints): short,
## friendly prompts shown once per session, bottom-centre, fading in and
## out, and never under the crosshair. Gamepad wording while a pad is in use.
##
##   start       move / aim / shoot
##   first hit   dash through danger
##   30 s alive  grenade
##   empty mag   reload early
##
## Only watches the arena and the local player; changes nothing.

const SHOW_TIME := 5.0
const FADE := 0.35
const ALIVE_FOR_GRENADE := 30.0
## Each hint: [keyboard/mouse pairs, gamepad pairs]; a pair is [key, words].
const HINTS := {
	"start": [[["WASD", "move"], ["MOUSE", "aim"], ["CLICK", "shoot"]],
		[["L-STICK", "move"], ["R-STICK", "aim"], ["RT", "shoot"]]],
	"dash": [[["SPACE", "dash through danger"]], [["A", "dash through danger"]]],
	"grenade": [[["G / RIGHT-CLICK", "grenade"]], [["LT", "grenade"]]],
	"reload": [[["R", "reload early"]], [["X", "reload early"]]],
}

var arena: Node
var _box: PanelContainer
var _row: HBoxContainer
var _current := ""
var _current_pad := false
var _left := 0.0
var _alpha := 0.0
var _queue: Array[String] = []
var _start_delay := 1.2
var _last_hp := -1
var _last_armor := -1
var _last_life := -1
var _alive_time := 0.0

func _init(arena_node: Node = null) -> void:
	arena = arena_node

func _ready() -> void:
	layer = 9
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UiTheme.get_theme()
	add_child(root)
	_box = PanelContainer.new()
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.add_theme_stylebox_override("panel", UiTheme.box(Color(0.04, 0.05, 0.07, 0.78), Color(1, 1, 1, 0.1), 10, 1, 9))
	_row = HBoxContainer.new()
	_row.add_theme_constant_override("separation", 10)
	_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.add_child(_row)
	root.add_child(_box)
	_box.modulate.a = 0.0

func _seen(key: String) -> bool:
	return Settings.hints_seen.has(key)

func _want(key: String) -> void:
	if _seen(key) or key == _current or _queue.has(key):
		return
	_queue.append(key)

func _process(delta: float) -> void:
	if arena == null or not is_instance_valid(arena):
		return
	_watch(delta)
	var blocked: bool = arena.has_method("input_blocked") and bool(arena.call("input_blocked"))
	var playing: bool = not arena.has_method("match_running") or bool(arena.call("match_running"))
	var me: Player = arena.get("local_player")
	var can_show: bool = Settings.show_hints and not blocked and playing and me != null and me.alive
	if _current == "" and can_show and not _queue.is_empty():
		_current = _queue.pop_front()
		Settings.hints_seen[_current] = true
		_left = SHOW_TIME
		_build_row(_current)
	if _current != "":
		if Pad.using_pad != _current_pad:
			_build_row(_current)
		_left -= delta
		if _left <= 0.0 or not Settings.show_hints:
			_current = ""
	# Fade; dim right away while it would sit under the crosshair.
	var target := 1.0 if _current != "" and can_show else 0.0
	_layout()
	var cursor := _box.get_parent_control().get_local_mouse_position()
	if _box.get_global_rect().grow(36.0).has_point(cursor):
		target = 0.0
	_alpha = move_toward(_alpha, target, delta / FADE)
	_box.modulate.a = ease(_alpha, 0.6)
	_box.visible = _alpha > 0.0

## What happened to the local player since last frame.
func _watch(delta: float) -> void:
	if not Settings.show_hints:
		return
	var me: Player = arena.get("local_player")
	if me == null or me.bot != null:
		return
	if not me.alive:
		_last_hp = -1
		_alive_time = 0.0
		return
	if me.life != _last_life or _last_hp < 0:
		_last_life = me.life
		_last_hp = me.hp
		_last_armor = me.armor
		_alive_time = 0.0
	_start_delay -= delta
	if _start_delay <= 0.0:
		_want("start")
	if me.hp < _last_hp or me.armor < _last_armor:
		_want("dash")
		# Being shot matters more than the intro: cut it short.
		if _current == "start" and SHOW_TIME - _left > 2.0:
			_left = 0.0
	_last_hp = me.hp
	_last_armor = me.armor
	_alive_time += delta
	if _alive_time >= ALIVE_FOR_GRENADE and me.grenades > 0:
		_want("grenade")
	var w := me.weapon
	if w >= 0 and w < me.clip.size() and me.clip[w] == 0 and me.ammo[w] != 0:
		_want("reload")

func _build_row(key: String) -> void:
	_current_pad = Pad.using_pad
	for c in _row.get_children():
		c.queue_free()
	var pairs: Array = HINTS[key][1 if _current_pad else 0]
	for i in range(pairs.size()):
		if i > 0:
			var dot := UiTheme.label("·", 18, UiTheme.MUTED)
			dot.custom_minimum_size.x = 16
			dot.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			_row.add_child(dot)
		var cap := UiTheme.keycap(pairs[i][0], 14, UiTheme.ACCENT_2)
		cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_row.add_child(cap)
		_row.add_child(UiTheme.bold(pairs[i][1], 17, UiTheme.TEXT, 3))
	_box.reset_size()

func _layout() -> void:
	var view := _box.get_parent_control().size
	var s := _box.get_combined_minimum_size()
	_box.size = s
	_box.position = Vector2((view.x - s.x) / 2.0, view.y - s.y - 118.0)
	# Never over the local player (near the bottom edge of a map the camera
	# stops following): then the hint sits under the clock instead.
	var me: Player = arena.get("local_player")
	if me != null and me.is_inside_tree():
		var at := me.get_global_transform_with_canvas().origin
		if _box.get_rect().grow(56.0).has_point(at):
			_box.position.y = 128.0
