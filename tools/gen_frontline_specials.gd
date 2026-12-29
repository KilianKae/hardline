extends SceneTree
## Makes the pictures of Frontline's special cards: a glowing sigil over the softened scenery of
## its faction. They stand in for paintings: put a 256x256 painting at
## assets/frontline/cards/card_<id>.png and drop its line here to replace one. Needs a window:
##   tools/godot_quiet.sh --path . -s res://tools/gen_frontline_specials.gd

const N := 256
## Card id: [card whose painting is the backdrop, symbol].
const PICTURES := {
	40: [0, "drum"], 41: [3, "bird"], 42: [8, "flame"], 43: [5, "blades"],
	44: [17, "wave"], 45: [13, "mirror"], 46: [18, "hand"], 47: [14, "hook"],
	48: [25, "seed"], 49: [20, "paw"], 50: [22, "echo"], 51: [24, "merge"],
	52: [31, "bell"], 53: [36, "tower"], 54: [33, "star"], 55: [38, "scales"],
}
const GLOW := [Color(1.0, 0.45, 0.1), Color(0.25, 0.65, 1.0), Color(0.45, 1.0, 0.35), Color(1.0, 0.8, 0.3)]
const FACE := [Color("#ffe3b0"), Color("#e2f4ff"), Color("#e9ffd2"), Color("#fff3cc")]

class Picture extends Control:
	var back: Texture2D
	var symbol := ""
	var f := 0
	var art: GDScript
	func _symbol(at: Vector2, r: float, col: Color) -> void:
		art.icon(self, "spell" if symbol == "star" else symbol, at, r, col)
	func _draw() -> void:
		var c := Vector2.ONE * N * 0.5
		draw_texture_rect(back, Rect2(0, 0, N, N), false, Color(0.62, 0.60, 0.70))
		draw_texture_rect(art.fx("glow"), Rect2(-60, -60, N + 120, N + 120), false, Color(GLOW[f], 0.55))
		draw_texture_rect(art.fx("rune"), Rect2(c - Vector2.ONE * 108, Vector2.ONE * 216), false, Color(GLOW[f].lightened(0.35), 0.55))
		draw_circle(c, 78, Color(0.03, 0.02, 0.05, 0.42), true, -1.0, true)
		draw_circle(c, 78, Color(FACE[f], 0.75), false, 2.5, true)
		for i in range(5):
			_symbol(c, 50.0 + i * 1.6, Color(GLOW[f], 0.10))
		_symbol(c + Vector2(3, 5), 50, Color(0.05, 0.02, 0.05, 0.8))
		_symbol(c + Vector2(0, 1.5), 50, GLOW[f].darkened(0.35))
		_symbol(c + Vector2(0, -1.0), 49, FACE[f])
		for i in range(14):
			var a := i * 2.399 + f
			var p := c + Vector2.from_angle(a) * (62.0 + fmod(i * 37.0, 58.0))
			draw_circle(p, 1.2 + fmod(i * 1.7, 1.8), Color(FACE[f], 0.7), true, -1.0, true)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	# Loaded late: it needs the autoloads, which a script run with -s starts before.
	var art: GDScript = load("res://scripts/frontline/front_art.gd")
	for id: int in PICTURES:
		var src := Image.load_from_file("res://assets/frontline/cards/card_%d.png" % int(PICTURES[id][0]))
		src.flip_x()
		src.resize(26, 26, Image.INTERPOLATE_LANCZOS)
		src.resize(N, N, Image.INTERPOLATE_CUBIC)
		var vp := SubViewport.new()
		vp.size = Vector2i(N, N)
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		var p := Picture.new()
		p.back = ImageTexture.create_from_image(src)
		p.art = art
		p.symbol = PICTURES[id][1]
		p.f = (id - 40) / 4
		vp.add_child(p)
		root.add_child(vp)
		for _i in range(2):
			await RenderingServer.frame_post_draw
		var img := vp.get_texture().get_image()
		img.convert(Image.FORMAT_RGB8)
		img.save_png("res://assets/frontline/cards/card_%d.png" % id)
		vp.queue_free()
	quit()
