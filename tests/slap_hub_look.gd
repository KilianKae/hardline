extends SceneTree
## The start screen's Slapline card, as a player sees it:
##   $GODOT --path . --resolution 1600x900 -s res://tests/slap_hub_look.gd
## Opens the games hub, scrolls the Slapline card into view, hovers it (its
## picture plays faster), and saves test-output/slap_hub_<n>.png. Exits 1
## if the card has no Slapline picture.

var _f := 0
var _n := 0
var _ok := false

func _initialize() -> void:
	change_scene_to_file("res://scenes/games_hub.tscn")

func _process(_d: float) -> bool:
	_f += 1
	var hub := current_scene
	if _f == 30 and hub != null:
		var card: Dictionary = (hub.get("_cards") as Dictionary).get("slap", {})
		if not card.is_empty():
			var b: Control = card.button
			(hub.get("_scroll") as ScrollContainer).ensure_control_visible(b)
			var pic: Control = card.preview
			for c in pic.get_children():
				var sc: Script = c.get_script()
				_ok = _ok or (sc != null and sc.resource_path.ends_with("slap_preview.gd"))
			pic.set("hot", true)
	if _f in [60, 140, 220]:
		_n += 1
		root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://test-output/slap_hub_%d.png" % _n))
	if _f > 230:
		print("[slap-hub] slapline picture %s" % ("shown" if _ok else "MISSING"))
		preload("res://tests/test_quit.gd").now(self, 0 if _ok else 1)
	return false
