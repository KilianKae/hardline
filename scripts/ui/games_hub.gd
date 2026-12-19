extends Control
## The GAMES hub: a card for every game in `Games.LIST`, reached from
## Hardline's main menu. Mouse, keyboard and gamepad; B/Esc goes back.

const MAIN := "res://scenes/main.tscn"
const COLUMNS := 4

var _cards: Array[Button] = []
var _t := 0.0

func _ready() -> void:
	theme = UiTheme.get_theme()
	var bg := ColorRect.new()
	bg.color = UiTheme.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 64)
	margin.add_theme_constant_override("margin_top", 40)
	margin.add_theme_constant_override("margin_bottom", 32)
	add_child(margin)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 18)
	margin.add_child(col)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 18)
	col.add_child(head)
	var back := UiTheme.button("◂  HARDLINE", _back, 170)
	head.add_child(back)
	var title := UiTheme.display("GAMES", 44)
	head.add_child(title)
	var sub := UiTheme.label("%d games on the same netcode: LAN, direct IP or Steam, with bots for empty seats." % Games.LIST.size(), 16, UiTheme.MUTED)
	sub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sub.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	head.add_child(sub)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = COLUMNS
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 14)
	scroll.add_child(grid)
	for g: Dictionary in Games.LIST:
		var card := _card(g)
		grid.add_child(card)
		_cards.append(card)

	var foot := UiTheme.label("Arrows / D-pad to choose  ·  Enter / A to open  ·  Esc / B back to Hardline", 14, UiTheme.MUTED)
	col.add_child(foot)

	back.focus_neighbor_bottom = back.get_path_to(_cards[0]) if not _cards.is_empty() else NodePath("")
	for i in range(mini(COLUMNS, _cards.size())):
		_cards[i].focus_neighbor_top = _cards[i].get_path_to(back)
	# Start on the game played last, if it is here.
	var focus_i := 0
	for i in range(Games.LIST.size()):
		if Games.LIST[i].id == Settings.last_game:
			focus_i = i
	if not _cards.is_empty():
		_cards[focus_i].grab_focus.call_deferred()

func _card(g: Dictionary) -> Button:
	var c := Color(str(g.color))
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, 150)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.clip_text = true
	b.add_theme_stylebox_override("normal", UiTheme.box(Color(c, 0.07), Color(c, 0.55), 10, 2, 14))
	b.add_theme_stylebox_override("hover", UiTheme.box(Color(c, 0.16), c, 10, 2, 14))
	b.add_theme_stylebox_override("pressed", UiTheme.box(Color(c, 0.26), c, 10, 3, 14))
	b.add_theme_stylebox_override("focus", UiTheme.box(Color(c, 0.12), Color.WHITE, 10, 3, 14))
	b.tooltip_text = str(g.blurb)
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 18
	v.offset_right = -14
	v.offset_top = 14
	v.offset_bottom = -12
	v.add_theme_constant_override("separation", 6)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(v)
	var name := UiTheme.display(str(g.title), 26, c)
	name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(name)
	var blurb := UiTheme.label(str(g.blurb), 15, UiTheme.TEXT)
	blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	blurb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	blurb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(blurb)
	var players := UiTheme.label("%s players" % g.players, 13, UiTheme.MUTED)
	players.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(players)
	b.pressed.connect(func() -> void: _open(g))
	b.mouse_entered.connect(func() -> void: Audio.flat("ui_hover", -18.0))
	b.focus_entered.connect(func() -> void: Audio.flat("ui_hover", -18.0))
	return b

func _open(g: Dictionary) -> void:
	Audio.flat("ui_click", -6.0)
	Settings.last_game = str(g.id)
	Settings.save()
	get_tree().change_scene_to_file.call_deferred(str(g.menu))

func _back() -> void:
	Settings.last_game = "shooter"
	Settings.save()
	get_tree().change_scene_to_file.call_deferred(MAIN)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_back()

func _process(delta: float) -> void:
	_t += delta
	if Settings.quit_after > 0.0 and Time.get_ticks_msec() / 1000.0 >= Settings.quit_after:
		Settings.quit_after = 0.0
		Audio.quit_game()
