class_name FitBox
extends Container
## Keeps a menu page on screen: lays its children out over the whole box, and
## when one needs more room than the box has (a long How to Play, a tall
## course list, a wide home row), scales it down uniformly until it fits,
## instead of letting it run off the right or bottom edge. A page that fits
## keeps scale 1.0. Never scales up. Input still works (Godot maps clicks
## through the scale).
##
## One word where a menu builds its page holder:
##     var host := FitBox.new()        # was Control.new()
## or, around one page root:
##     add_child(FitBox.wrap(margin))
## A page that is simply too long to shrink well (MIN_SCALE) may also scroll:
## a ScrollContainer inside the page is counted at its content's full size, so
## FitBox shrinks first and the scroll box only takes over below MIN_SCALE.
## (A scroll box reports a tiny minimum size whatever it holds; measured
## plainly, a page in one always "fits" and scrolls instead of shrinking.)
##
## How it measures: a page's minimum size is only right once its wrapped
## labels have been laid out at their real width, which takes a frame or two
## (on the very first pass a wrapped label is one word wide and thousands of
## pixels tall). So the scale is never decided inside a layout pass: when the
## box resizes, a page shows, the theme changes or a page's content changes,
## FitBox lays the page out at scale 1.0 over the box, lets it settle for two
## frames, reads its minimum size, and only then picks the scale.

## Below this the text gets hard to read; past it the page overflows as before.
const MIN_SCALE := 0.72

## The smallest scale among the visible children (1.0: all fit).
var fit_scale := 1.0

var _scale := {}     # child id -> scale in use
var _need := {}      # child id -> its settled minimum size at scale 1.0
var _after := {}     # child id -> its minimum size right after the fit (content-change check)
var _fitting := false
var _queued := false
var _again := false

## A full-rect FitBox holding `content`.
static func wrap(content: Control) -> FitBox:
	var box := FitBox.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(content)
	return box

## What `child` needs at scale 1.0, as last measured (ZERO before the first fit).
func measured(child: Control) -> Vector2:
	return _need.get(child.get_instance_id(), Vector2.ZERO)

## The scale `child` is shown at.
func scale_of(child: Control) -> float:
	return _scale.get(child.get_instance_id(), 1.0)

## True while a fit is being measured (tests wait for it).
func busy() -> bool:
	return _fitting or _queued

func _init() -> void:
	child_entered_tree.connect(func(n: Node) -> void:
		if n.get_parent() == self and n is Control and not (n as Control).visibility_changed.is_connected(refit):
			(n as Control).visibility_changed.connect(refit))
	resized.connect(refit)

func _get_minimum_size() -> Vector2:
	return Vector2.ZERO  # never pushes its own parent bigger

func _notification(what: int) -> void:
	match what:
		NOTIFICATION_SORT_CHILDREN:
			_layout()
		NOTIFICATION_ENTER_TREE, NOTIFICATION_THEME_CHANGED:
			refit()

## Lays every child out at its current scale (decides nothing).
func _layout() -> void:
	fit_scale = 1.0
	for c in _children():
		var id := c.get_instance_id()
		var s: float = _scale.get(id, 1.0)
		_place(c, s)
		fit_scale = minf(fit_scale, s)
		# The page's content changed since it was fitted (a list filled in, a
		# page rebuilt): fit it again. Any growth past the box counts, however
		# small; other changes from 6 px (wrapped text jitters by a pixel or two).
		if not _fitting and _after.has(id):
			var now := need_of(c)
			var was: Vector2 = _after[id]
			# (At the floor a page may overflow or scroll by design.)
			var over := s > MIN_SCALE + 0.001 and (now.x * s > size.x + 0.5 or now.y * s > size.y + 0.5)
			if over or absf(now.x - was.x) > 6.0 or absf(now.y - was.y) > 6.0:
				_after.erase(id)
				refit()

## Measure and pick the scales again (soon, once).
func refit() -> void:
	if _fitting:
		_again = true
		return
	if _queued:
		return
	_queued = true
	_fit.call_deferred()

func _fit() -> void:
	_queued = false
	if not is_inside_tree():
		return
	_fitting = true
	var kids := _children()
	for c in kids:
		_scale[c.get_instance_id()] = 1.0
	queue_sort()
	await _settle()
	for c in kids:
		if not is_instance_valid(c):
			continue
		var need := need_of(c)
		var s := 1.0
		if size.x > 0.0 and need.x > size.x + 0.5:
			s = minf(s, size.x / need.x)
		if size.y > 0.0 and need.y > size.y + 0.5:
			s = minf(s, size.y / need.y)
		var id := c.get_instance_id()
		_need[id] = need
		_scale[id] = maxf(s, MIN_SCALE)
	queue_sort()
	await _settle()
	for c in kids:
		if is_instance_valid(c):
			_after[c.get_instance_id()] = need_of(c)
	_fitting = false
	if _again:
		_again = false
		refit()

## What `c` needs to show whole, laid out as it is now: its minimum size,
## or, when a scroll box in it hides content, its size plus the most any one
## scroll box hides (per axis; a scroll box inside another counts through
## the outer one).
static func need_of(c: Control) -> Vector2:
	var need := c.get_combined_minimum_size()
	var extra := Vector2.ZERO
	for n in c.find_children("*", "ScrollContainer", true, false):
		var sc := n as ScrollContainer
		if not sc.is_visible_in_tree() or _inside_scroll(sc, c):
			continue
		var hid := hidden(sc)
		extra = Vector2(maxf(extra.x, hid.x), maxf(extra.y, hid.y))
	# A scroll box stretches to fill the page, so the page needs its laid-out
	# size plus what the box hides (its minimum size knows nothing of either).
	if extra.x > 0.0:
		need.x = maxf(need.x, c.size.x + extra.x)
	if extra.y > 0.0:
		need.y = maxf(need.y, c.size.y + extra.y)
	return need

## How much of a scroll box's content it hides (0 on an axis it doesn't scroll).
static func hidden(sc: ScrollContainer) -> Vector2:
	var out := Vector2.ZERO
	for k in sc.get_children():
		var content := k as Control
		if content == null or not content.visible or k is ScrollBar:
			continue
		var m := content.get_combined_minimum_size()
		if sc.vertical_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED:
			out.y = maxf(out.y, m.y - sc.size.y)
		if sc.horizontal_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED:
			out.x = maxf(out.x, m.x - sc.size.x)
	return Vector2(maxf(out.x, 0.0), maxf(out.y, 0.0))

static func _inside_scroll(n: Node, stop: Node) -> bool:
	var p := n.get_parent()
	while p != null and p != stop:
		if p is ScrollContainer:
			return true
		p = p.get_parent()
	return false

func _settle() -> void:
	for i in range(2):
		if not is_inside_tree():
			return
		await get_tree().process_frame

func _children() -> Array[Control]:
	var out: Array[Control] = []
	for child in get_children():
		var c := child as Control
		if c != null and c.visible and not c.top_level:
			out.append(c)
	return out

## Lays `c` out in unscaled units over the whole box, then shrinks it by `s`.
func _place(c: Control, s: float) -> void:
	var need := c.get_combined_minimum_size()
	fit_child_in_rect(c, Rect2(Vector2.ZERO, Vector2(maxf(need.x, size.x / s), maxf(need.y, size.y / s))))
	c.pivot_offset = Vector2.ZERO
	c.scale = Vector2(s, s)
