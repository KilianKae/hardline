extends SceneTree
## Bakes Frontline's terrain (colour, and normal + glow + gloss) and its effect sprites
## from assets/shaders/front_bake.gdshader. Needs a window (the GPU draws them):
##   tools/godot_quiet.sh --path . --resolution 320x180 -s res://tools/gen_frontline_fx.gd
##   $GODOT --headless --path . --import
## `-- --only=stars` bakes one land and leaves the rest as it is.

const GROUNDS := ["suns", "tides", "leaves", "stars"]
const SPRITES := {
	"glow": [10, 128, 128], "streak": [11, 256, 64], "smoke": [12, 256, 256], "flame": [13, 128, 192],
	"glint": [14, 128, 128], "ring": [15, 256, 256], "slash": [16, 256, 256], "shard": [17, 64, 128],
	"snow": [18, 64, 64], "leaf": [19, 64, 64], "feather": [20, 64, 128], "scorch": [21, 256, 256],
	"cracks": [22, 256, 256], "rune": [23, 384, 384], "wisp": [24, 256, 128],
}
const OUT := "res://assets/frontline/"

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.substr(7)
	for i in range(4):
		if only != "" and only != GROUNDS[i]:
			continue
		await _bake(OUT + "ground/%s.png" % GROUNDS[i], i, 0, Vector2i(1792, 768), false)
		await _bake(OUT + "ground/%s_n.png" % GROUNDS[i], i, 1, Vector2i(1792, 768), true)
	for k: String in SPRITES:
		if only != "" and only != k:
			continue
		var d: Array = SPRITES[k]
		await _bake(OUT + "fx/%s.png" % k, int(d[0]), 0, Vector2i(int(d[1]), int(d[2])), true)
	quit()

func _bake(path: String, kind: int, pass_no: int, px: Vector2i, alpha: bool) -> void:
	var vp := SubViewport.new()
	vp.size = px
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	var r := ColorRect.new()
	r.size = px
	var m := ShaderMaterial.new()
	m.shader = load("res://assets/shaders/front_bake.gdshader")
	m.set_shader_parameter("kind", kind)
	m.set_shader_parameter("pass_no", pass_no)
	m.set_shader_parameter("px", Vector2(px))
	# The Stars' slabs carry their crest from the icon sheet (the design without outline).
	var sheet: Texture2D = load("res://assets/frontline/icons/fine_192.png")
	var grid := sheet.get_size() / 192.0
	var art: GDScript = load("res://scripts/frontline/front_art.gd")  # by path: autoloads are not up when this compiles
	var cols: int = art.ICON_COLS
	var at: int = (art.ICONS.size() + art.PARTS.find("emblem_stars")) * 2 + 1
	m.set_shader_parameter("crest", sheet)
	m.set_shader_parameter("crest_cell", Vector4(at % cols / grid.x, floorf(float(at) / cols) / grid.y, 1.0 / grid.x, 1.0 / grid.y))
	r.material = m
	vp.add_child(r)
	root.add_child(vp)
	await process_frame
	await process_frame
	var img := vp.get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8 if alpha else Image.FORMAT_RGB8)
	print(path, " ", error_string(img.save_png(path)))
	vp.queue_free()
