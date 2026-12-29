extends SceneTree
## Bakes the plates, rims and medals of Frontline's menus (FrontPlate) from
## assets/shaders/front_plate_bake.gdshader. Needs a window (the GPU draws them):
##   tools/godot_quiet.sh --path . --resolution 320x180 -s res://tools/gen_frontline_plates.gd
##   $GODOT --headless --path . --import

const OUT := "res://assets/frontline/ui/"
## name: [kind in the shader, width, height] in drawing units, saved at twice that.
const PIECES := {
	"plate": [0, 384, 88], "slab": [0, 384, 304], "rim": [1, 128, 88], "rim_gold": [2, 128, 88], "rim_studs": [6, 128, 88],
	"halo": [3, 128, 88], "medal_ring": [4, 76, 76], "medal": [5, 76, 76],
}

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	for k: String in PIECES:
		var d: Array = PIECES[k]
		var size := Vector2(d[1], d[2])
		var vp := SubViewport.new()
		vp.size = Vector2i(size * 2.0)
		vp.transparent_bg = true
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		var r := ColorRect.new()
		r.size = vp.size
		var m := ShaderMaterial.new()
		m.shader = load("res://assets/shaders/front_plate_bake.gdshader")
		m.set_shader_parameter("kind", int(d[0]))
		m.set_shader_parameter("px", size)
		r.material = m
		vp.add_child(r)
		root.add_child(vp)
		await process_frame
		await process_frame
		var img := vp.get_texture().get_image()
		img.convert(Image.FORMAT_RGBA8)
		print(k, " ", error_string(img.save_png(OUT + k + ".png")))
		vp.queue_free()
	quit()
