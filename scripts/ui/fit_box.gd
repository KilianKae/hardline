class_name FitBox
extends Container
## Keeps a menu page on screen: lays its children out over the whole box, and
## when one needs more room than the box has (a long How to Play, a tall
## course list, a wide home row), scales it down uniformly until it fits,
## instead of letting it run off the right or bottom edge. Never scales up.
## Input still works (Godot maps clicks through the scale).
##
## One line where a menu builds its page root, e.g. instead of
##     add_child(margin)
## write
##     add_child(FitBox.wrap(margin))
## (`margin` keeps its own margins and anchors; the box fills the parent).
## A page that is simply too long to shrink well (MIN_SCALE) should scroll
## instead: put it in a ScrollContainer.

## Below this the text gets hard to read; past it the page overflows as before.
const MIN_SCALE := 0.72

## How much the last layout shrank its content (1.0: it fit).
var fit_scale := 1.0

## A full-rect FitBox holding `content` (anchors on `content` are dropped:
## the box positions it).
static func wrap(content: Control) -> FitBox:
	var box := FitBox.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(content)
	return box

func _get_minimum_size() -> Vector2:
	return Vector2.ZERO  # never pushes its own parent bigger

## child id -> [box size, scale]: for one box size a child's scale only
## shrinks, so wrapped text (shorter when laid out wider) cannot make the
## layout flip between two scales forever.
var _fit := {}

func _notification(what: int) -> void:
	if what != NOTIFICATION_SORT_CHILDREN:
		return
	fit_scale = 1.0
	for child in get_children():
		var c := child as Control
		if c == null or not c.visible or c.top_level:
			continue
		var key := c.get_instance_id()
		var prev: Array = _fit.get(key, [])
		var s := 1.0 if prev.is_empty() or prev[0] != size else float(prev[1])
		for i in range(4):
			_place(c, s)
			var need := c.get_combined_minimum_size()
			var ns := s
			if size.x > 0.0 and need.x * s > size.x + 0.5:
				ns = minf(ns, size.x / need.x)
			if size.y > 0.0 and need.y * s > size.y + 0.5:
				ns = minf(ns, size.y / need.y)
			ns = maxf(ns, MIN_SCALE)
			if ns >= s - 0.001:
				break
			s = ns
		_place(c, s)
		_fit[key] = [size, s]
		fit_scale = minf(fit_scale, s)

## Lays `c` out in unscaled units over the whole box, then shrinks it by `s`.
func _place(c: Control, s: float) -> void:
	var need := c.get_combined_minimum_size()
	fit_child_in_rect(c, Rect2(Vector2.ZERO, Vector2(maxf(need.x, size.x / s), maxf(need.y, size.y / s))))
	c.pivot_offset = Vector2.ZERO
	c.scale = Vector2(s, s)
