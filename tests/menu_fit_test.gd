extends SceneTree
## Does every page of every game's menu fit the screen (1280x720 canvas: the
## default 1600x900 window), and does a FitBox (scripts/ui/fit_box.gd) do the
## right thing with it? Opens each Games.LIST menu and shows each page:
## - a menu whose page holder is a FitBox: the page must keep scale 1.0 when
##   it fits, and get just the scale it needs when it does not;
## - a menu without one: reports what overflows as is, then slips a FitBox
##   into the holder (what `var host := FitBox.new()` would do) and checks
##   the same.
## Every page is also checked for text or buttons past the screen's edge, and
## for a scroll box that still hides content while FitBox could shrink the
## page further (a page in a scroll box scrolls, or is cut, instead of fitting).
##
##   $GODOT --path . --resolution 1600x900 -s res://tests/menu_fit_test.gd [-- --fit-games=race,marble]
##   (--fit-shots=<prefix>: a screenshot of every page; --fit-verbose)
##
## Exit code 1 on any failure.

const SLACK := 2.0

var failures: Array[String] = []
var _verbose := OS.get_cmdline_user_args().has("--fit-verbose")
var _shots := ""

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await _wait(0.5)
	var only := PackedStringArray()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--fit-games="):
			only = arg.get_slice("=", 1).split(",", false)
		if arg.begins_with("--fit-shots="):
			_shots = arg.get_slice("=", 1)
	for g: Dictionary in Games.LIST:
		var id := str(g.id)
		if not only.is_empty() and not only.has(id):
			continue
		var menu := str(g.menu)
		if menu == "res://scenes/main.tscn":
			continue  # the shooter's menu: pages built on demand, checked by hand
		change_scene_to_file(menu)
		await _wait(0.8)
		var scene := current_scene
		if scene == null or not scene.has_method("_open_page"):
			print("[fit]   %s: no _open_page, skipped" % id)
			continue
		var pages: Dictionary = scene.get("_pages") if scene.get("_pages") is Dictionary else {}
		if pages.is_empty():
			print("[fit]   %s: no pages, skipped" % id)
			continue
		var host := (pages.values()[0] as Control).get_parent() as Control
		var own := host is FitBox
		var before: Array[String] = []
		if not own:
			# As is (a plain holder): what runs off, or past the holder.
			for key: String in pages:
				scene.call("_open_page", key)
				await _wait(0.3)
				var over := _overflow(scene)
				var need := FitBox.need_of(pages[key] as Control)  # a scroll box's hidden part counts
				if over == "" and (need.x > host.size.x + SLACK or need.y > host.size.y + SLACK):
					over = "needs %dx%d in %dx%d" % [need.x, need.y, host.size.x, host.size.y]
				if over != "":
					before.append("%s %s" % [key, over])
			var box := FitBox.new()
			box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			var kids := host.get_children()
			host.add_child(box)
			for c in kids:
				c.reparent(box, false)
			host = box
		var box := host as FitBox
		var results: Array[String] = []
		var bad: Array[String] = []
		for key: String in pages:
			var page: Control = pages[key]
			scene.call("_open_page", key)
			await _wait(0.1)
			await _until(func() -> bool: return not box.busy(), 2.0)
			await _wait(0.1)
			var need := box.measured(page)
			var s := box.scale_of(page)
			var fits := need.x <= box.size.x + 0.5 and need.y <= box.size.y + 0.5
			var want := 1.0 if fits else maxf(FitBox.MIN_SCALE, minf(box.size.x / maxf(need.x, 1.0), box.size.y / maxf(need.y, 1.0)))
			if fits and s < 0.999:
				bad.append("%s fits (%dx%d in %dx%d) but was shrunk to %.2f" % [key, need.x, need.y, box.size.x, box.size.y, s])
			elif absf(s - minf(want, 1.0)) > 0.02:
				bad.append("%s needs %.2f, got %.2f" % [key, want, s])
			var over := _overflow(scene)
			if over != "" and s > FitBox.MIN_SCALE + 0.001:
				bad.append("%s still off screen: %s" % [key, over])
			# A scroll box on the page that still hides content while FitBox
			# could shrink further: the page scrolls (or is cut) instead of fitting.
			if s > FitBox.MIN_SCALE + 0.001:
				for n in page.find_children("*", "ScrollContainer", true, false):
					var sc := n as ScrollContainer
					var hid := FitBox.hidden(sc)
					if sc.is_visible_in_tree() and (hid.y > SLACK or hid.x > SLACK):
						bad.append("%s scrolls (%dx%d px hidden in %s) at scale %.2f: FitBox could shrink it" % [
							key, hid.x, hid.y, sc.name, s])
			results.append("%s %s" % [key, "1.00" if s >= 0.999 else "x%.2f" % s])
			if _verbose:
				print("[fit]     %s need=%s box=%s scale=%.3f" % [key, need, box.size, s])
			if _shots != "":
				root.get_texture().get_image().save_png("%s_%s_%s.png" % [_shots, id, key])
		var line := "%s (%s): %s" % [id, "FitBox in the menu" if own else "plain holder", ", ".join(results)]
		if not own:
			line += " | as is: %s" % ("fits" if before.is_empty() else "OVERFLOWS " + ", ".join(before))
		print("[fit]   " + line)
		for b in bad:
			failures.append("%s: %s" % [id, b])
	print("[fit] passed=%s failed=%d" % [failures.is_empty(), failures.size()])
	for f in failures:
		print("[fit] FAIL " + f)
	var audio = root.get_node("Audio")
	await audio.release_all()  # a quit while the menu loop plays leaves it "in use at exit"
	quit(0 if failures.is_empty() else 1)

## The worst visible text / control past the screen's right or bottom edge
## ("" when everything fits).
func _overflow(scene: Node) -> String:
	var vp := scene.get_viewport().get_visible_rect()
	var worst := 0.0
	var what := ""
	for n in scene.find_children("*", "Control", true, false):
		var c := n as Control
		if not (c is Label or c is Button or c is LineEdit or c is RichTextLabel):
			continue
		if not c.is_visible_in_tree() or _in_scroll(c, scene):
			continue
		var r := c.get_global_rect()
		var past := maxf(r.end.x - vp.end.x, r.end.y - vp.end.y)
		if past > SLACK and past > worst:
			worst = past
			var t: String = str(c.get("text")).strip_edges().left(24) if c.get("text") != null else str(c.name)
			what = "%dpx %s at '%s'" % [int(past), "right" if r.end.x - vp.end.x >= r.end.y - vp.end.y else "bottom", t]
	return what

func _in_scroll(c: Node, stop: Node) -> bool:
	var p := c.get_parent()
	while p != null and p != stop:
		if p is ScrollContainer:
			return true
		p = p.get_parent()
	return false

func _until(cond: Callable, limit: float) -> void:
	var t := 0.0
	while t < limit and not bool(cond.call()):
		await process_frame
		t += 1.0 / 60.0

func _wait(s: float) -> void:
	await create_timer(s).timeout
