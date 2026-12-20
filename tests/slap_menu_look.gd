extends SceneTree
## Every Slapline menu page, as a screenshot, and a check that none overflows:
##   $GODOT --path . --resolution 1600x900 -s res://tests/slap_menu_look.gd
## Saves test-output/slap_page_<page>_<width>.png. Exit 1 if a page's panel
## reaches past the bottom of the window.

const PAGES := ["home", "custom", "couch", "join", "howto"]
var _f := 0
var _i := 0
var _bad: Array = []

func _initialize() -> void:
	change_scene_to_file("res://scenes/slap_menu.tscn")

func _process(_d: float) -> bool:
	_f += 1
	var sc := current_scene
	if sc == null or _f < 20:
		return false
	if (_f - 20) % 30 == 0:
		if _i >= PAGES.size():
			print("[slap-menu] %s" % ("all pages fit" if _bad.is_empty() else "OVERFLOW: " + ", ".join(_bad)))
			preload("res://tests/test_quit.gd").now(self, 0 if _bad.is_empty() else 1)
			return false
		sc.call("_open_page", PAGES[_i])
	if (_f - 20) % 30 == 20:
		var w := root.get_visible_rect().size
		# The page panel: the deepest visible PanelContainer's bottom edge.
		var low := 0.0
		for n in sc.find_children("*", "PanelContainer", true, false):
			var c := n as Control
			if c.is_visible_in_tree():
				low = maxf(low, c.get_global_rect().end.y)
		if low > w.y - 4.0:
			_bad.append("%s (%.0f of %.0f)" % [PAGES[_i], low, w.y])
		root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://test-output/slap_page_%s_%d.png" % [PAGES[_i], int(w.x)]))
		_i += 1
	return false
