class_name NamePrompt
extends ColorRect
## "Who's playing?": the start screen's name picker. It is shown once on
## first launch (while the name is still the rolled PlayerNNN) and again on
## N / Select. Pad-friendly: a row of ready names to pick with A and a
## shuffle, so nobody needs a keyboard. Typing works from anywhere in the
## panel: the first letter jumps into the text box. Esc / B skips and keeps
## the name as it is.
##
##   var p := NamePrompt.new()
##   add_child(p)
##   p.done.connect(func(name: String, picked: bool) -> void: ...)
##   p.open(first_time)

## `name` is the cleaned name; `picked` is false when skipped (name unchanged).
signal done(name: String, picked: bool)

const NAMES := ["Comet", "Pebble", "Turbo", "Maple", "Ziggy", "Nova", "Biscuit", "Rocket",
	"Juniper", "Pixel", "Mango", "Echo", "Waffle", "Blaze", "Clover", "Orbit", "Noodle", "Sprout",
	"Domino", "Pepper", "Basil", "Hazel", "Jinx", "Kiwi", "Lumen", "Moss", "Nacho", "Opal",
	"Pickle", "Quill", "Rascal", "Saffron", "Tango", "Velvet", "Wisp", "Yeti", "Zephyr", "Fig",
	"Cobalt", "Dusty", "Ember", "Gizmo", "Honey", "Indigo", "Marble", "Pip", "Scout", "Taffy"]
const SUGGESTIONS := 4
const SteamTransport = preload("res://scripts/net/transport_steam.gd")

var edit: LineEdit
var play_button: Button
var skip_button: Button
var shuffle_button: Button
var pick_buttons: Array[Button] = []
var _title: Label
var _sub: Label
var _rng := RandomNumberGenerator.new()
var _steam_name := ""

func _init() -> void:
	color = Color(0.02, 0.025, 0.04, 0.86)
	z_index = 10  # over the cards' chips (z 2)
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	_rng.randomize()

var _inside: Control

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# While open, focus never leaves the panel (arrows from its edge
	# controls would reach the cards underneath).
	get_viewport().gui_focus_changed.connect(func(c: Control) -> void:
		if not visible:
			return
		if is_ancestor_of(c):
			_inside = c
		elif _inside != null and is_instance_valid(_inside):
			_inside.grab_focus.call_deferred())
	_steam_name = SteamTransport.persona_name().strip_edges() if Net.steam_available() else ""
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme.box(Color("#121725"), Color(UiTheme.ACCENT_2, 0.7), 14, 2, 28))
	panel.custom_minimum_size.x = 640
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	panel.add_child(v)
	_title = UiTheme.display("WHO'S PLAYING?", 34, Color.WHITE)
	v.add_child(_title)
	_sub = UiTheme.label("", 15, UiTheme.MUTED)
	_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_sub)

	edit = LineEdit.new()
	edit.max_length = 16
	edit.custom_minimum_size = Vector2(0, 52)
	edit.add_theme_font_size_override("font_size", 24)
	edit.placeholder_text = "Type a name"
	edit.text_changed.connect(func(_t: String) -> void: _sync_play())
	edit.text_submitted.connect(func(_t: String) -> void: _pick())
	v.add_child(edit)

	v.add_child(UiTheme.section("OR PICK ONE"))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	v.add_child(row)
	for i in range(SUGGESTIONS):
		var b := UiTheme.button("", func() -> void: pass, 0)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func() -> void:
			edit.text = b.text
			edit.caret_column = edit.text.length()
			_sync_play()
			play_button.grab_focus())
		row.add_child(b)
		pick_buttons.append(b)
	# Drawn, not the font's ↻ (about 14 px in this font: it read as a smudge).
	shuffle_button = UiTheme.button("", _shuffle, 64)
	shuffle_button.tooltip_text = "Other names"
	var icon := ShuffleIcon.new()
	icon.button = shuffle_button
	icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shuffle_button.add_child(icon)
	row.add_child(shuffle_button)

	var acts := HBoxContainer.new()
	acts.add_theme_constant_override("separation", 12)
	v.add_child(acts)
	play_button = UiTheme.button("PLAY", _pick, 0)
	play_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	play_button.add_theme_stylebox_override("normal", UiTheme.box(UiTheme.ACCENT_2.darkened(0.25), Color.TRANSPARENT, 8, 0, 10))
	play_button.add_theme_stylebox_override("hover", UiTheme.box(UiTheme.ACCENT_2.darkened(0.1), Color.TRANSPARENT, 8, 0, 10))
	play_button.add_theme_color_override("font_color", Color.BLACK)
	play_button.add_theme_color_override("font_hover_color", Color.BLACK)
	play_button.add_theme_color_override("font_focus_color", Color.BLACK)
	acts.add_child(play_button)
	skip_button = UiTheme.button("SKIP FOR NOW", _skip, 200)
	acts.add_child(skip_button)
	v.add_child(UiTheme.label("Type, or arrows / stick + Enter / A.   Esc / B: skip.   Change it later: N / Select.", 13, UiTheme.MUTED))

## Shows the prompt. `first` words it as a welcome (else as a rename).
func open(first: bool) -> void:
	_title.text = "WHO'S PLAYING?" if first else "CHANGE YOUR NAME"
	_sub.text = ("Pick a name your friends will know. It shows in every game's results and on the party list." if first
		else "Your name shows in every game's results and on the party list.")
	var current := Settings.player_name
	edit.text = "" if is_default(current) else current
	if first and edit.text == "" and _steam_name != "":
		edit.text = Settings.clean_name(_steam_name)
	edit.placeholder_text = "Type a name" if is_default(current) else current
	skip_button.text = "SKIP FOR NOW" if first else "CANCEL"
	_shuffle()
	visible = true
	_inside = pick_buttons[0] if Pad.using_pad else edit
	if Pad.using_pad:
		pick_buttons[0].grab_focus.call_deferred()
	else:
		edit.grab_focus.call_deferred()
		edit.select_all.call_deferred()

## True for a name nobody picked: the rolled "PlayerNNN" (or "Player").
static func is_default(n: String) -> bool:
	var s := n.strip_edges()
	return s == "" or (s.begins_with("Player") and (s.substr(6).is_valid_int() or s.length() == 6))

func _shuffle() -> void:
	var pool: Array = NAMES.duplicate()
	var out: Array[String] = []
	if _steam_name != "":
		out.append(Settings.clean_name(_steam_name))
	while out.size() < SUGGESTIONS and not pool.is_empty():
		out.append(str(pool.pop_at(_rng.randi() % pool.size())))
	for i in range(pick_buttons.size()):
		pick_buttons[i].text = out[i] if i < out.size() else ""
	_sync_play()

func _chosen() -> String:
	var t := edit.text.strip_edges()
	return Settings.clean_name(t) if t != "" else ""

func _sync_play() -> void:
	var n := _chosen()
	play_button.text = ("PLAY AS %s" % n.to_upper()) if n != "" else ("KEEP %s" % Settings.player_name.to_upper())

func _pick() -> void:
	var n := _chosen()
	visible = false
	if n == "":
		done.emit(Settings.player_name, false)
	else:
		done.emit(n, true)

func _skip() -> void:
	visible = false
	done.emit(Settings.player_name, false)

func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		Audio.flat("ui_click", -6.0)
		_skip()
		return
	# Down out of the text box (a LineEdit may keep the arrow for its caret).
	if edit.has_focus() and event.is_action_pressed("ui_down"):
		get_viewport().set_input_as_handled()
		pick_buttons[0].grab_focus()
		return
	# Typing from a button: the letter goes into the name (space stays a press).
	var k := event as InputEventKey
	if k != null and k.pressed and not k.echo and k.unicode > 32 and not edit.has_focus() \
			and not (k.ctrl_pressed or k.meta_pressed or k.alt_pressed):
		get_viewport().set_input_as_handled()
		edit.grab_focus()
		if edit.text.length() < edit.max_length:
			edit.insert_text_at_caret(char(k.unicode))
		_sync_play()

## The "other names" button's circular arrow, in the button's text colour.
class ShuffleIcon extends Control:
	var button: Button

	func _ready() -> void:
		for sig: Signal in [button.mouse_entered, button.mouse_exited, button.focus_entered, button.focus_exited]:
			sig.connect(queue_redraw)

	func _draw() -> void:
		var col := button.get_theme_color("font_hover_color" if button.is_hovered() or button.has_focus() else "font_color")
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.27
		var w := maxf(3.0, r * 0.26)
		# Most of a circle, open at the top right, with the head on its end.
		var a0 := -PI * 0.28
		var a1 := a0 + PI * 1.62
		draw_arc(c, r, a0, a1, 32, col, w, true)
		var tip := c + Vector2(cos(a1), sin(a1)) * r
		var along := Vector2(-sin(a1), cos(a1))  # the way the arc runs at its end
		var out := Vector2(cos(a1), sin(a1))
		var h := w * 2.2
		draw_colored_polygon(PackedVector2Array([tip + along * h, tip - out * h * 0.9, tip + out * h * 0.9]), col)
