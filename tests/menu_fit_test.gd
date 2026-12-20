extends SceneTree
## Does every page of every game's menu fit the screen (1280x720 canvas: the
## default 1600x900 window)? Opens each Games.LIST menu, shows each of its
## pages, and reports text or buttons past the right or bottom edge. Then it
## swaps the page holder for a FitBox (scripts/ui/fit_box.gd), as a menu would
## with one word, and checks the same page again.
##
##   $GODOT --path . --resolution 1600x900 -s res://tests/menu_fit_test.gd [-- --fit-games=race,marble]
##
## Exit code 1 when a page still overflows inside a FitBox.

const SLACK := 2.0

var failures: Array[String] = []
var notes: Array[String] = []
var _verbose := OS.get_cmdline_user_args().has("--fit-verbose")
## --fit-shots=<prefix>: a screenshot of every page the FitBox shrank.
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
		if not only.is_empty() and not only.has(str(g.id)):
			continue
		var menu := str(g.menu)
		if menu == "res://scenes/main.tscn":
			continue  # the shooter's menu: pages built on demand, checked by hand
		print("[fit] opening %s" % menu)
		change_scene_to_file(menu)
		await _wait(0.8)
		var scene := current_scene
		if scene == null or not scene.has_method("_open_page"):
			notes.append("%s: no _open_page, skipped" % g.id)
			print("[fit]   %s: no _open_page, skipped" % g.id)
			continue
		var pages: Dictionary = scene.get("_pages") if scene.get("_pages") is Dictionary else {}
		var before: Array[String] = []
		var after: Array[String] = []
		var scales: Array[String] = []
		for key: String in pages:
			if _verbose:
				print("[fit]     page %s" % key)
			scene.call("_open_page", key)
			await _wait(0.25)
			var over := _overflow(scene)
			if over != "":
				before.append("%s %s" % [key, over])
		# One word in the menu: `var host := FitBox.new()` instead of Control.
		var host := (pages.values()[0] as Control).get_parent() if not pages.is_empty() else null
		# (Here: a full-rect FitBox inside the holder, the pages moved into it;
		# nothing the menu holds on to is freed.)
		if host != null and not (host is FitBox):
			var box := FitBox.new()
			box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			var kids := host.get_children()
			host.add_child(box)
			for c in kids:
				c.reparent(box, false)
			host = box
			if _verbose:
				print("[fit]     wrapped in a FitBox")
		for key: String in pages:
			scene.call("_open_page", key)
			await _wait(0.25)
			var over := _overflow(scene)
			if over != "":
				after.append("%s %s" % [key, over])
			if host is FitBox and (host as FitBox).fit_scale < 0.999:
				scales.append("%s x%.2f" % [key, (host as FitBox).fit_scale])
				if _shots != "":
					await _wait(0.3)
					root.get_texture().get_image().save_png("%s_%s_%s.png" % [_shots, g.id, key])
		var line := "%s: %s" % [g.id, "fits" if before.is_empty() else "overflows (" + ", ".join(before) + ")"]
		if not before.is_empty():
			line += " -> FitBox: %s" % ("fits" if after.is_empty() else "STILL " + ", ".join(after))
		if not scales.is_empty():
			line += " [" + ", ".join(scales) + "]"
		notes.append(line)
		print("[fit]   " + line)
		if not after.is_empty():
			failures.append("%s: %s" % [g.id, ", ".join(after)])
	print("[fit] passed=%s failed=%d" % [failures.is_empty(), failures.size()])
	for f in failures:
		print("[fit] FAIL " + f)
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
			var t: String = str(c.get("text")).strip_edges().left(24) if c.get("text") != null else c.name
			what = "%dpx %s at '%s'" % [int(past), "right" if r.end.x - vp.end.x >= r.end.y - vp.end.y else "bottom", t]
	return what

func _in_scroll(c: Node, stop: Node) -> bool:
	var p := c.get_parent()
	while p != null and p != stop:
		if p is ScrollContainer:
			return true
		p = p.get_parent()
	return false

func _wait(s: float) -> void:
	await create_timer(s).timeout
