class_name HudFx
extends Control
## HUD feedback layer (full screen, ignores the mouse): punchy centre
## callouts with a stinger, damage direction indicators around the local
## player, and a full-screen flash. hud.gd forwards its public API here.

## Callouts never sit on your own soldier: they go to the upper band, or
## to the lower one while the camera lead puts you in the top half (older
## ones step away from you), on a dark plate, at most MAX_CALLOUTS at once
## (the newest replaces the oldest).
const CALLOUT_Y := 0.3  # callout centre, share of the screen height
const CALLOUT_LOW := 0.68  # the lower band (clear of the bottom HUD panels)
const CALLOUT_GAP := 0.45  # seconds between queued callouts
const CALLOUT_HOLD := 1.1
const MAX_CALLOUTS := 2
const PLATE := Color(0.035, 0.04, 0.06, 0.8)
const INDICATOR_RADIUS := 118.0
const INDICATOR_TIME := 1.0
const MAX_INDICATORS := 6

var arena: Node  # arena.gd
var _queue: Array = []        # [text, color, big]
var _wait := 0.0
var _active: Array[Label] = []
var _indicators: Array = []   # [angle, life]
var _flash: ColorRect
var _dir_tex: Texture2D

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dir_tex = Fx.tex("damage_dir")
	_flash = ColorRect.new()
	_flash.color = Color(1, 1, 1, 0)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_flash)
	_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

## The lower band while your soldier is on screen in the top half.
func _low_band() -> bool:
	var me: Node2D = arena.get("local_player") if arena != null else null
	if me == null or not is_instance_valid(me) or not me.visible:
		return false
	return me.get_global_transform_with_canvas().origin.y < size.y * 0.5

## Big animated centre text (scale pop, shake, fade) with a stinger sound.
## Generic: streaks, multi-kills, bounties, objectives... Queued so several
## at once read one after another.
func callout(text: String, color: Color, big := true) -> void:
	_queue.append([text, color, big])

## A red wedge around the local player pointing toward `angle` (world
## radians, toward the attacker); refreshes one already pointing there.
func damage_from(angle: float) -> void:
	for ind: Array in _indicators:
		if absf(angle_difference(float(ind[0]), angle)) < 0.35:
			ind[0] = angle
			ind[1] = INDICATOR_TIME
			return
	_indicators.append([angle, INDICATOR_TIME])
	if _indicators.size() > MAX_INDICATORS:
		_indicators.pop_front()

func screen_flash(alpha: float, time: float) -> void:
	_flash.color.a = alpha
	var tw := _flash.create_tween().set_ignore_time_scale(true)
	tw.tween_property(_flash, "color:a", 0.0, time).set_ease(Tween.EASE_OUT)

func _show_callout(text: String, color: Color, big: bool) -> void:
	var l := UiTheme.display(text, 58 if big else 30, color, 12 if big else 7)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var plate := UiTheme.box(PLATE, Color(color, 0.35), 10, 1, 0)
	plate.content_margin_left = 22
	plate.content_margin_right = 22
	plate.content_margin_top = 0
	plate.content_margin_bottom = 0
	l.add_theme_stylebox_override("normal", plate)
	add_child(l)
	l.reset_size()
	l.pivot_offset = l.size / 2.0
	var low := _low_band()
	var center := Vector2(size.x / 2.0, size.y * (CALLOUT_LOW if low else CALLOUT_Y))
	l.position = center - l.size / 2.0
	l.set_meta("home", l.position)
	l.set_meta("shake", 0.28)
	l.set_meta("low", low)
	if Settings.automated():
		var me: Node2D = arena.get("local_player") if arena != null else null
		print("[callout] %s band=%s you_y=%s" % [text, "low" if low else "high",
			"%.0f/%.0f" % [me.get_global_transform_with_canvas().origin.y, size.y] if me != null and me.visible else "-"])
	# Older ones in the same band step away from you and shrink, clearing
	# the new one (label boxes carry about a fifth of line padding, hence
	# the 0.8).
	for old in _active:
		if is_instance_valid(old) and bool(old.get_meta("low", false)) == low:
			var home: Vector2 = old.get_meta("home")
			var old_h: float = old.size.y * minf(old.scale.y, 1.0) * 0.72
			home.y += ((l.size.y + old_h) * 0.5 * 0.8 + 4.0) * (1.0 if low else -1.0)
			old.set_meta("home", home)
			old.create_tween().tween_property(old, "scale", old.scale * 0.72, 0.15)
	_active.append(l)
	while _active.size() > MAX_CALLOUTS:
		var gone: Label = _active.pop_front()
		if is_instance_valid(gone):
			gone.queue_free()
	l.scale = Vector2.ONE * (2.4 if big else 1.8)
	l.modulate.a = 0.0
	var tw := l.create_tween().set_ignore_time_scale(true)
	tw.tween_property(l, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(l, "modulate:a", 1.0, 0.07)
	tw.tween_interval(CALLOUT_HOLD if big else CALLOUT_HOLD * 0.8)
	tw.tween_property(l, "modulate:a", 0.0, 0.35)
	tw.tween_callback(func() -> void:
		_active.erase(l)
		l.queue_free())
	Audio.flat("stinger_big" if big else "stinger_small", -4.0 if big else -9.0)

func _process(delta: float) -> void:
	_wait = maxf(0.0, _wait - delta)
	if _wait <= 0.0 and not _queue.is_empty():
		var c: Array = _queue.pop_front()
		_show_callout(c[0], c[1], c[2])
		_wait = CALLOUT_GAP
	for l in _active:
		if not is_instance_valid(l):
			continue
		var home: Vector2 = l.get_meta("home")
		var shake: float = l.get_meta("shake")
		shake = maxf(0.0, shake - delta)
		l.set_meta("shake", shake)
		var amp := shake / 0.28 * 7.0
		var jitter := Vector2(Fx.rng.randf_range(-amp, amp), Fx.rng.randf_range(-amp, amp))
		l.position = l.position.lerp(home, 1.0 - exp(-18.0 * delta)) + jitter * 0.5
	if not _indicators.is_empty():
		var i := 0
		while i < _indicators.size():
			_indicators[i][1] = float(_indicators[i][1]) - delta
			if float(_indicators[i][1]) <= 0.0:
				_indicators.remove_at(i)
			else:
				i += 1
		queue_redraw()

func _draw() -> void:
	if _indicators.is_empty():
		return
	var center := size / 2.0
	var me: Player = arena.get("local_player") if arena != null else null
	if me != null and me.alive:
		center = me.get_global_transform_with_canvas().origin
	var half := _dir_tex.get_size() / 2.0
	for ind: Array in _indicators:
		var a := float(ind[0])
		var life := float(ind[1]) / INDICATOR_TIME
		var pop := 1.0 + maxf(0.0, life - 0.8) * 1.2
		draw_set_transform(center + Vector2.RIGHT.rotated(a) * INDICATOR_RADIUS, a, Vector2.ONE * pop)
		draw_texture(_dir_tex, -half, Color(1, 1, 1, minf(1.0, life * 1.6)))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
