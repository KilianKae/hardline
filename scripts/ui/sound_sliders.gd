class_name SoundSliders
extends VBoxContainer
## The Master / Music / Effects volume sliders (Audio.VOLUMES), shared by every
## game's pause menu (GamePause adds them) and the start screen's SOUND panel.
## A change is heard at once; it is saved when a drag ends or the menu closes.
## Mouse, or arrows / D-pad: up and down pick a slider, left and right set it.

## Least time between two effect previews while a slider moves.
const PREVIEW_MSEC := 90

## id -> [HSlider, Label]
var rows := {}
var _dirty := false
var _preview_msec := 0

func _init() -> void:
	theme = UiTheme.get_theme()  # some pause panels set none
	add_theme_constant_override("separation", 4)
	for id: String in Audio.VOLUMES:
		_add_row(id)

func _add_row(id: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var l := UiTheme.label(str(Audio.VOLUMES[id]), 15, UiTheme.MUTED)
	l.custom_minimum_size.x = 64
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.05
	s.value = Audio.volume(id)
	s.focus_mode = Control.FOCUS_ALL
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.custom_minimum_size = Vector2(120, 24)
	row.add_child(s)
	var pct := UiTheme.bold("", 14, UiTheme.TEXT)
	pct.custom_minimum_size.x = 46
	pct.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(pct)
	add_child(row)
	rows[id] = [s, pct]
	_show_value(id)
	s.value_changed.connect(func(x: float) -> void: _changed(id, x))
	s.drag_ended.connect(func(_c: bool) -> void: _save())

func _show_value(id: String) -> void:
	(rows[id][1] as Label).text = "%d%%" % roundi((rows[id][0] as HSlider).value * 100.0)

func _changed(id: String, x: float) -> void:
	Audio.set_volume(id, x)
	_dirty = true
	_show_value(id)
	# Music is heard as it plays; the others need a sound to judge by.
	var now := Time.get_ticks_msec()
	if id != "music" and now - _preview_msec >= PREVIEW_MSEC:
		_preview_msec = now
		Audio.flat("ui_click", -6.0)

func _save() -> void:
	if _dirty:
		_dirty = false
		Settings.save()

func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		if is_visible_in_tree():
			# Another menu may have changed them since.
			for id: String in rows:
				(rows[id][0] as HSlider).set_value_no_signal(Audio.volume(id))
				_show_value(id)
		else:
			_save()
	elif what == NOTIFICATION_EXIT_TREE:
		_save()
