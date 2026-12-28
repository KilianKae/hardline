class_name GamePause
extends CanvasLayer
## Shared pause controller for every game in the collection.
##
## - Local games (`Net.is_host() and Net.members.is_empty()`): opening the
##   pause menu truly freezes the scene tree (`get_tree().paused = true`),
##   pauses `Net.now()` so interpolation clocks do not jump, muffles music,
##   and (for real-time games) runs a short 3-2-1 countdown on resume.
## - Online games: opening the menu keeps the match running behind it, as
##   before. In a party, the party host also gets a PAUSE FOR EVERYONE button
##   that freezes every peer via `Proto.P_PAUSE`.
## - Auto-pauses local games when the window loses focus (skipped in headless
##   and automated test runs).

const LAYER := 92
const RESUME_STEP := 0.5  # 3 steps -> 1.5 s total
const LOCAL_NOTE := "Game paused."
const DEFAULT_ONLINE_NOTE := "The round keeps going behind this menu."

var _toggle_cb: Callable
var _note: Label
var _online_note := DEFAULT_ONLINE_NOTE
var _use_countdown := true
var _handles_unpause := false
var _local_open := false
var _frozen := false
var _counting := false
var _count_left := 0.0
var _last_digit := 0

var _party_btn: Button
var _count_panel: PanelContainer
var _count_num: Label
var _remote_panel: PanelContainer
var _remote_title: Label
var _remote_sub: Label
var _remote_btn: Button

## Attaches pause control under `parent` (a HUD or game scene).
## `pause_ui` is the game's pause panel (or HUD node) to mark PROCESS_MODE_ALWAYS.
## `toggle_cb` toggles the game's pause menu.
## `opts` keys (all optional):
##   - note: Label updated between "Game paused." and `online_note`
##   - online_note: String shown in online matches
##   - countdown: bool (default true; false for turn-based games)
##   - handles_unpause: bool (default false; true if the HUD itself handles ESC while paused)
##   - extra_ui: Array[Node] additional nodes to mark PROCESS_MODE_ALWAYS
##   - party_parent: Container where a "PAUSE FOR EVERYONE" button is inserted for party hosts
##   - sound: bool (default true; adds the volume sliders to `party_parent`,
##     false when the menu places SoundSliders itself)
##   - party_width: int button width (default 280)
static func attach(parent: Node, pause_ui: Node, toggle_cb: Callable, opts: Dictionary = {}) -> GamePause:
	var gp := GamePause.new()
	gp._toggle_cb = toggle_cb
	gp._note = opts.get("note") as Label
	gp._online_note = str(opts.get("online_note", DEFAULT_ONLINE_NOTE))
	gp._use_countdown = bool(opts.get("countdown", true))
	gp._handles_unpause = bool(opts.get("handles_unpause", false))
	if pause_ui != null:
		pause_ui.process_mode = Node.PROCESS_MODE_ALWAYS
	var extras: Array = opts.get("extra_ui", [])
	for n in extras:
		if n is Node:
			(n as Node).process_mode = Node.PROCESS_MODE_ALWAYS
	var party_parent := opts.get("party_parent") as Container
	if party_parent != null:
		if bool(opts.get("sound", true)):
			# Above the last button (LEAVE), under everything else.
			party_parent.add_child(SoundSliders.new())
			if party_parent.get_child_count() >= 2:
				party_parent.move_child(party_parent.get_child(-1), party_parent.get_child_count() - 2)
		var w := int(opts.get("party_width", 280))
		gp._party_btn = UiTheme.button("PAUSE FOR EVERYONE", gp._on_party_pause_btn, w)
		gp._party_btn.visible = false
		party_parent.add_child(gp._party_btn)
		# Place right before the last button (usually LEAVE) when possible.
		if party_parent.get_child_count() >= 2:
			party_parent.move_child(gp._party_btn, party_parent.get_child_count() - 2)
	parent.add_child(gp)
	return gp

## True when this machine is the only human (solo vs bots or local couch).
static func can_freeze() -> bool:
	return not Net.active() or (Net.is_host() and Net.members.is_empty())

func _ready() -> void:
	layer = LAYER
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_overlays()
	if Net != null:
		Net.accepted.connect(_on_peer_accepted)
	var p := Party.get_party()
	if p != null:
		p.pause_changed.connect(_on_party_pause_changed)
	if Party.is_party_paused():
		_apply_party_pause(true, Party.paused_by_name())
	_refresh_ui()

func _exit_tree() -> void:
	if Net != null and Net.accepted.is_connected(_on_peer_accepted):
		Net.accepted.disconnect(_on_peer_accepted)
	var p := Party.get_party()
	if p != null and p.pause_changed.is_connected(_on_party_pause_changed):
		p.pause_changed.disconnect(_on_party_pause_changed)
	_unfreeze_now()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if _can_auto_pause():
			_toggle_cb.call()

func _can_auto_pause() -> bool:
	if _local_open or _counting or not _toggle_cb.is_valid():
		return false
	if not can_freeze():
		return false
	if DisplayServer.get_name() == "headless":
		return false
	if AudioServer.get_driver_name() == "Dummy":
		return false
	if Settings.automated():
		return false
	return true

## Called by the game's `toggle_pause()` with the new open/closed state.
func sync(is_open: bool) -> void:
	_local_open = is_open
	if is_open:
		_cancel_countdown()
		if can_freeze() or Party.is_party_paused():
			_freeze_now()
		_refresh_ui()
	else:
		if Party.is_party_paused():
			# Party is still paused by host: keep frozen and show banner.
			_refresh_ui()
			return
		if _frozen:
			if _use_countdown and DisplayServer.get_name() != "headless":
				_start_countdown()
			else:
				_unfreeze_now()
		_refresh_ui()

## Immediately unfreezes without a countdown (e.g. when leaving or skipping).
func force_resume() -> void:
	_cancel_countdown()
	_unfreeze_now()
	_refresh_ui()

func is_frozen() -> bool:
	return _frozen

func is_counting() -> bool:
	return _counting

func _freeze_now() -> void:
	_frozen = true
	if is_inside_tree():
		get_tree().paused = true
	Net.set_clock_paused(true)
	Audio.set_pause_muffle(true)

func _unfreeze_now() -> void:
	_counting = false
	_count_left = 0.0
	_last_digit = 0
	if _count_panel != null:
		_count_panel.visible = false
	if _frozen:
		_frozen = false
		if is_inside_tree():
			get_tree().paused = false
		Net.set_clock_paused(false)
		Audio.set_pause_muffle(false)

func _start_countdown() -> void:
	_counting = true
	_count_left = RESUME_STEP * 3.0
	_last_digit = 3
	_count_num.text = "3"
	_count_panel.visible = true
	Audio.flat("ui_click", -10.0)

func _cancel_countdown() -> void:
	_counting = false
	_count_left = 0.0
	_last_digit = 0
	if _count_panel != null:
		_count_panel.visible = false

func _process(delta: float) -> void:
	if _counting:
		_count_left -= delta
		if _count_left <= 0.0:
			_unfreeze_now()
			_refresh_ui()
			return
		var digit := clampi(int(ceilf(_count_left / RESUME_STEP)), 1, 3)
		if digit != _last_digit:
			_last_digit = digit
			_count_num.text = str(digit)
			Audio.flat("ui_click", -10.0)

func _unhandled_input(event: InputEvent) -> void:
	if not _frozen and not _counting:
		return
	if not _is_pause_event(event):
		return
	if _counting:
		_cancel_countdown()
		if _toggle_cb.is_valid():
			_toggle_cb.call()
		get_viewport().set_input_as_handled()
		return
	if _local_open and not _handles_unpause:
		if _toggle_cb.is_valid():
			_toggle_cb.call()
		get_viewport().set_input_as_handled()
		return
	if not _local_open and Party.is_party_paused():
		if _toggle_cb.is_valid():
			_toggle_cb.call()
		get_viewport().set_input_as_handled()

static func _is_pause_event(event: InputEvent) -> bool:
	if event.is_action_pressed("pause"):
		return true
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo and key.physical_keycode == KEY_ESCAPE:
		return true
	var btn := event as InputEventJoypadButton
	if btn != null and btn.pressed and btn.button_index == JOY_BUTTON_START:
		return true
	return false

func _on_peer_accepted(id: int) -> void:
	if id == Net.local_id:
		return
	# A remote player joined while we were locally paused: unfreeze so they
	# don't land in a frozen match (unless the host explicitly party-paused).
	if _frozen and not Party.is_party_paused():
		_unfreeze_now()
	_refresh_ui()

func _on_party_pause_btn() -> void:
	if not Party.can_pause_party():
		return
	var next := not Party.is_party_paused()
	Party.set_party_paused(next)
	if not next and _local_open and _toggle_cb.is_valid():
		_toggle_cb.call()

func _on_party_pause_changed(on: bool, by: String) -> void:
	_apply_party_pause(on, by)

func _apply_party_pause(on: bool, by: String) -> void:
	if on:
		_cancel_countdown()
		_freeze_now()
		_remote_title.text = "PAUSED BY %s" % (by.to_upper() if by != "" else "HOST")
		_remote_sub.text = "Press Resume when everyone is ready." if Party.can_pause_party() else "Waiting for %s to resume…  ·  Esc: menu" % (by if by != "" else "the host")
		_remote_btn.visible = Party.can_pause_party()
	else:
		if _local_open and can_freeze():
			pass  # stay locally paused
		elif _frozen:
			if _use_countdown and DisplayServer.get_name() != "headless":
				_start_countdown()
			else:
				_unfreeze_now()
	_refresh_ui()

func _refresh_ui() -> void:
	if _note != null:
		if Party.is_party_paused():
			var by := Party.paused_by_name()
			_note.text = "Paused for everyone by %s." % (by if by != "" else "the host")
		elif can_freeze():
			_note.text = LOCAL_NOTE
		else:
			_note.text = _online_note
	if _party_btn != null:
		_party_btn.visible = Party.can_pause_party()
		_party_btn.text = "RESUME FOR EVERYONE" if Party.is_party_paused() else "PAUSE FOR EVERYONE"
	if _remote_panel != null:
		_remote_panel.visible = Party.is_party_paused() and not _local_open and not _counting
		if _remote_panel.visible and _remote_btn.visible:
			_remote_btn.grab_focus.call_deferred()

func _build_overlays() -> void:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# Resume countdown badge (3 - 2 - 1)
	_count_panel = PanelContainer.new()
	_count_panel.add_theme_stylebox_override("panel", UiTheme.box(Color(0.03, 0.04, 0.06, 0.92), UiTheme.ACCENT_2, 16, 2, 24))
	_count_panel.set_anchors_preset(Control.PRESET_CENTER)
	_count_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_count_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_count_panel.visible = false
	root.add_child(_count_panel)
	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", 4)
	cv.alignment = BoxContainer.ALIGNMENT_CENTER
	_count_panel.add_child(cv)
	var clbl := UiTheme.bold("RESUMING", 16, UiTheme.MUTED)
	clbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cv.add_child(clbl)
	_count_num = UiTheme.display("3", 64, UiTheme.ACCENT_2, 6)
	_count_num.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_count_num.custom_minimum_size = Vector2(140, 0)
	cv.add_child(_count_num)

	# Party host pause banner (when paused by host and local menu is closed)
	_remote_panel = PanelContainer.new()
	_remote_panel.add_theme_stylebox_override("panel", UiTheme.box(Color(0.04, 0.05, 0.08, 0.94), UiTheme.ACCENT, 14, 2, 26))
	_remote_panel.set_anchors_preset(Control.PRESET_CENTER)
	_remote_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_remote_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_remote_panel.visible = false
	root.add_child(_remote_panel)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 10)
	rv.alignment = BoxContainer.ALIGNMENT_CENTER
	_remote_panel.add_child(rv)
	_remote_title = UiTheme.display("PAUSED BY HOST", 30, UiTheme.TEXT, 4)
	_remote_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rv.add_child(_remote_title)
	_remote_sub = UiTheme.label("", 15, UiTheme.MUTED)
	_remote_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rv.add_child(_remote_sub)
	_remote_btn = UiTheme.button("RESUME FOR EVERYONE", func() -> void: Party.set_party_paused(false), 280)
	_remote_btn.visible = false
	rv.add_child(_remote_btn)
