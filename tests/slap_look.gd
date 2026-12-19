extends SceneTree
## Slapline's generated deck on one sheet, windowed (art review):
##   $GODOT --path . -s res://tests/slap_look.gd -- --shot=test-output/slap_deck.png
## Every face by suit and rank, the back and the hand (tinted per player).

var _frames := 0
var _shot := "test-output/slap_deck.png"

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			_shot = a.get_slice("=", 1)
	var bg := ColorRect.new()
	bg.color = Color("#0f3b33")
	bg.size = Vector2(1280, 720)
	root.add_child(bg)
	var w := 86.0
	for s in range(4):
		for r in range(13):
			var sp := Sprite2D.new()
			sp.texture = load("res://assets/slap/card_%d.svg" % (s * 13 + r))
			sp.scale = Vector2.ONE * (w / sp.texture.get_width())
			sp.position = Vector2(50 + r * (w + 7), 66 + s * 124)
			root.add_child(sp)
	var back := Sprite2D.new()
	back.texture = load("res://assets/slap/card_back.svg")
	back.position = Vector2(80, 618)
	back.scale = Vector2.ONE * 0.4
	root.add_child(back)
	for i in range(4):
		var h := Sprite2D.new()
		h.texture = load("res://assets/slap/hand.svg")
		h.modulate = [Color("#ff5a4a"), Color("#4aa8ff"), Color("#5ee06a"), Color("#ffc93a")][i]
		h.position = Vector2(220 + i * 150, 620)
		h.scale = Vector2.ONE * 0.5
		root.add_child(h)
	var big := Sprite2D.new()
	big.texture = load("res://assets/slap/card_24.svg")
	big.position = Vector2(910, 600)
	big.scale = Vector2.ONE * 0.5
	root.add_child(big)
	var big2 := Sprite2D.new()
	big2.texture = load("res://assets/slap/card_51.svg")
	big2.position = Vector2(1080, 600)
	big2.scale = Vector2.ONE * 0.5
	root.add_child(big2)

func _process(_d: float) -> bool:
	_frames += 1
	if _frames == 5:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://" + _shot.get_base_dir()))
		root.get_texture().get_image().save_png(_shot)
		print("[slap-look] saved ", _shot)
		return true
	return false
