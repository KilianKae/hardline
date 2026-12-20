extends SceneTree
## Time to first fun, by real input: from clicking Slapline's card on the
## start screen to the first card a player can slap.
##   $GODOT --path . --resolution 1280x720 --disable-vsync --max-fps 60 -s res://tests/slap_first_fun.gd -- --port=24846 [--runs=3]
## A "player" clicks the card 0.6 s after the hub shows, then presses Enter
## (PLAY has focus) 0.8 s after the menu shows. Prints the time to the menu,
## to the table, to the first flip and to the first slappable flip. Saves
## test-output/slap_fun_menu.png (the menu with the bot level).

var _t := 0.0
var _clicked := -1.0
var _menu_at := -1.0
var _played := false
var _table_at := -1.0
var _flip_at := -1.0
var _fun_at := -1.0
var _shot := false
var _scrolled := false

func _initialize() -> void:
	change_scene_to_file("res://scenes/games_hub.tscn")

func _process(delta: float) -> bool:
	_t += delta
	var sc := current_scene
	if sc == null:
		return false
	var path := sc.scene_file_path
	if path.ends_with("games_hub.tscn") and _clicked < 0.0 and _t > 0.5:
		var card: Dictionary = (sc.get("_cards") as Dictionary).get("slap", {})
		if not card.is_empty():
			var b: Control = card.button
			if not _scrolled:
				_scrolled = true
				(sc.get("_scroll") as ScrollContainer).ensure_control_visible(b)
			elif _t > 0.6:
				_click(b.get_global_rect().get_center())
				_clicked = _t
	elif path.ends_with("slap_menu.tscn"):
		if _menu_at < 0.0:
			_menu_at = _t
		if not _shot and _t - _menu_at > 0.5:
			_shot = true
			root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://test-output/slap_fun_menu.png"))
		if not _played and _t - _menu_at > 0.8:
			_played = true
			_key(KEY_ENTER)
	elif path.ends_with("slap.tscn"):
		if _table_at < 0.0:
			_table_at = _t
		var k := int(sc.get("flip")) - int(sc.get("deal_flip"))
		if k > 0 and _flip_at < 0.0:
			_flip_at = _t
		if k > 0 and _fun_at < 0.0 and SlapRules.matches(sc.get("up"), int(sc.get("rules"))) != 0:
			_fun_at = _t
			print("[slap-fun] click->menu %.2f s, ->table %.2f s, ->first flip %.2f s, ->first slappable %.2f s (flip %d)" % [
				_menu_at - _clicked, _table_at - _clicked, _flip_at - _clicked, _fun_at - _clicked, k])
			preload("res://tests/test_quit.gd").now(self, 0)
	if _t > 90.0:
		print("[slap-fun] no slappable card in 90 s (scene %s, clicked %.1f, menu %.1f, table %.1f, flip %.1f)" % [path, _clicked, _menu_at, _table_at, _flip_at])
		preload("res://tests/test_quit.gd").now(self, 1)
	return false

func _click(at: Vector2) -> void:
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = at
		e.global_position = at
		Input.parse_input_event(e)

func _key(code: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.pressed = down
		Input.parse_input_event(e)
