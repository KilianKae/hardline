extends Node
## Times a newcomer's first seconds of Puttline, the way a person gets there:
## a click on the start screen's card, a look at the menu, a click on QUICK
## GAME, then the first putt (by the human-input model, through real key or
## mouse events). Run windowed so loading and drawing cost what they cost:
##   $GODOT --path . --resolution 1600x900 res://tests/golf_first_fun.tscn -- --golf-human=casual
## Prints one [golf-fun] line and quits. --fun-read=<s> is how long a person
## takes to find QUICK GAME on the menu (default 1.0 s).

const HUB := "res://scenes/games_hub.tscn"
const MENU := "res://scenes/golf_menu.tscn"
const GAME := "res://scenes/golf.tscn"

var stage := 0
var t0 := 0.0
var seen_at := 0.0
var marks := {}
var read_time := 1.0
var _last_phase := ""
var _timeline: Array = []

func _ready() -> void:
	if stage != 0:
		return  # the kept copy: just drive
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--fun-read="):
			read_time = float(arg.get_slice("=", 1))
	# Live above the scenes, so the scene changes don't take this node along.
	var keep := Node.new()
	keep.set_script(get_script())
	keep.set("stage", 1)
	keep.set("read_time", read_time)
	get_tree().root.add_child.call_deferred(keep)
	get_tree().change_scene_to_file.call_deferred(HUB)
	set_process(false)

func _now() -> float:
	return Time.get_ticks_msec() / 1000.0

func _scene() -> String:
	var s := get_tree().current_scene
	return s.scene_file_path if s != null else ""

func _process(_delta: float) -> void:
	if stage == 0:
		return
	var now := _now()
	match stage:
		1:  # the start screen: find the Puttline card
			if _scene() != HUB:
				return
			var card := _find_button(get_tree().current_scene, "PUTTLINE")
			if card == null or not card.is_visible_in_tree():
				return
			var shown := get_viewport().get_visible_rect().intersection(card.get_global_rect())
			if shown.size.y < 120.0 and scrolls < 40:
				# Below the fold: scroll like a person, a wheel notch at a time.
				_wheel(card)
				return
			if seen_at == 0.0:
				seen_at = now
			if now - seen_at < 0.6:
				return
			t0 = now
			print("[golf-fun] the Puttline card took %d wheel notches to scroll into view" % scrolls)
			_click(card)
			seen_at = 0.0
			stage = 2
		2:  # the game's menu: a person looks for QUICK GAME, then clicks it
			if _scene() != MENU:
				return
			var play := _find_button(get_tree().current_scene, "QUICK GAME", true)
			if play == null or not play.is_visible_in_tree():
				return
			if seen_at == 0.0:
				seen_at = now
				marks.menu = now - t0
			if now - seen_at < read_time:
				return
			marks.click = now - t0
			_click(play)
			stage = 3
		3:  # the game: the first putt that rolls
			if _scene() != GAME:
				return
			var g := get_tree().current_scene
			if not marks.has("game"):
				marks.game = now - t0
			var ph := "%s%d" % ["P" if bool(g.get("practice")) else "H", int(g.get("phase"))]
			if ph != _last_phase:
				_last_phase = ph
				_timeline.append("%s@%.1f" % [ph, now - t0])
			var hands = g.get("_hands")
			if hands == null:
				return
			if not marks.has("first") and int(hands.putts) > 0:
				marks.first = now - t0
				marks.first_where = "practice green" if bool(g.get("practice")) else "hole 1"
			var srv = g.get("server")
			if srv != null and not marks.has("hole") and not bool(g.get("practice")) and int(srv.phase) == GolfServer.Phase.PLAY:
				marks.hole = now - t0
				marks.hole_putts = int(hands.putts)
			if marks.has("hole") and not marks.has("hole_first") and int(hands.putts) > int(marks.hole_putts):
				marks.hole_first = now - t0
			if marks.has("hole_first") or now - t0 > 60.0:
				print("[golf-fun] card click -> menu %.1f s · QUICK GAME clicked %.1f s (%.1f s to find it) · game scene %.1f s · first putt %.1f s (%s) · hole 1 playable %.1f s · first putt on hole 1 %.1f s" % [
					float(marks.get("menu", -1)), float(marks.get("click", -1)), read_time, float(marks.get("game", -1)),
					float(marks.get("first", -1)), str(marks.get("first_where", "none")), float(marks.get("hole", -1)), float(marks.get("hole_first", -1))])
				print("[golf-fun] phases (P practice / H hole; 0 warm-up 1 intro 2 play): ", " ".join(_timeline))
				stage = 0
				preload("res://tests/test_quit.gd").now(get_tree())

func _find_button(n: Node, text: String, exact := false) -> Button:
	if n is Button:
		var b := n as Button
		if (b.text == text) if exact else _has_text(b, text):
			return b
	for c in n.get_children():
		var f := _find_button(c, text, exact)
		if f != null:
			return f
	return null

func _has_text(n: Node, text: String) -> bool:
	if n is Label and (n as Label).text.to_upper().contains(text):
		return true
	if n is Button and (n as Button).text.to_upper().contains(text):
		return true
	for c in n.get_children():
		if _has_text(c, text):
			return true
	return false

var _wheel_at := 0.0
var scrolls := 0

func _wheel(card: Control) -> void:
	if _now() - _wheel_at < 0.12:
		return
	_wheel_at = _now()
	scrolls += 1
	var p := get_viewport().get_visible_rect().get_center()
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_WHEEL_DOWN if card.get_global_rect().position.y > p.y else MOUSE_BUTTON_WHEEL_UP
		e.pressed = down
		e.factor = 1.0
		e.position = p
		e.global_position = p
		Input.parse_input_event(e)

func _click(b: Control) -> void:
	# The middle of what shows of it, in window pixels (the root scales the view).
	var r := get_viewport().get_visible_rect().intersection(b.get_global_rect())
	var p: Vector2 = get_tree().root.get_final_transform() * r.get_center()
	var m := InputEventMouseMotion.new()
	m.position = p
	m.global_position = p
	Input.parse_input_event(m)
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = p
		e.global_position = p
		Input.parse_input_event(e)
