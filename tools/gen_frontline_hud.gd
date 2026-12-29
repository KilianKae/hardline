extends SceneTree
## Bakes the metal of Frontline's table (score medals, crown sockets, lane plaques, panels,
## buttons) from assets/shaders/front_medal.gdshader. Needs a window (the GPU draws them):
##   tools/godot_quiet.sh --path . --resolution 320x180 -s res://tools/gen_frontline_hud.gd
##   $GODOT --headless --path . --import      (mipmaps/generate=true in their .import files)

const K := 3.0   # pixels per table unit
const GOLD := [Color("#3d1d06"), Color("#cf9226"), Color("#fff3b8")]
const BRONZE := [Color("#1a0e09"), Color("#80502f"), Color("#e0b083")]
const IRON := [Color("#0f0d10"), Color("#55504f"), Color("#b4aea9")]
const GREY := [Color(0.10, 0.10, 0.10), Color(0.66, 0.66, 0.66), Color(1, 1, 1)]
## name: [kind, size in table units, metal]
const PARTS := {
	"ring_gold": [0, Vector2(144, 144), GOLD], "ring_bronze": [0, Vector2(144, 144), BRONZE], "ring_iron": [0, Vector2(144, 144), IRON],
	"enamel": [1, Vector2(96, 96), GREY], "sheen": [2, Vector2(144, 144), GOLD],
	"socket": [3, Vector2(36, 36), BRONZE], "socket_won": [4, Vector2(36, 36), GOLD],
	"plaque": [5, Vector2(80, 124), BRONZE], "plaque_face": [6, Vector2(80, 124), GREY],
	"panel": [7, Vector2(64, 64), GREY], "panel_rim": [8, Vector2(64, 64), GREY],
	"chip": [9, Vector2(44, 44), GREY], "chip_rim": [10, Vector2(44, 44), GREY],
	"button": [11, Vector2(72, 72), GREY], "button_rim": [12, Vector2(72, 72), GREY],
	"dial": [13, Vector2(56, 56), BRONZE], "pip": [14, Vector2(30, 30), BRONZE], "pip_lit": [15, Vector2(24, 24), GOLD],
	"pip_now": [16, Vector2(36, 36), GOLD],
}
const OUT := "res://assets/frontline/hud/"

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	for n: String in PARTS:
		await _bake(n, PARTS[n])
	quit()

func _bake(part: String, d: Array) -> void:
	var px: Vector2 = d[1] * K
	var vp := SubViewport.new()
	vp.size = Vector2i(px)
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	var r := ColorRect.new()
	r.size = px
	var m := ShaderMaterial.new()
	m.shader = load("res://assets/shaders/front_medal.gdshader")
	m.set_shader_parameter("kind", int(d[0]))
	m.set_shader_parameter("px", px)
	m.set_shader_parameter("k", K)
	for i in range(3):
		var c: Color = d[2][i]
		m.set_shader_parameter(["lo", "mid", "hi"][i], Vector3(c.r, c.g, c.b))
	r.material = m
	vp.add_child(r)
	root.add_child(vp)
	await process_frame
	await process_frame
	var img := vp.get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8)
	print(part, " ", error_string(img.save_png(OUT + part + ".png")))
	vp.queue_free()
