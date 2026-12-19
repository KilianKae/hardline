class_name PitStage
extends RefCounted
## The room every Pitline board sits in: a dark oak workbench, a warm
## workshop panorama (two bright windows and a lamp, so the steel ball has
## something to reflect), the low sun through the windows and a fill lamp.
## Everything is generated here, no image files.

static var _sky: Texture2D

## Adds the environment, lights and the bench to `root` (a Node3D).
static func build(root: Node3D, bench_size := Vector2(4.0, 2.0)) -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var pano := PanoramaSkyMaterial.new()
	pano.panorama = sky_texture()
	pano.energy_multiplier = 1.0
	sky.sky_material = pano
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.55
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.05
	env.tonemap_white = 6.0
	env.ssao_enabled = true
	env.ssao_radius = 0.02
	env.ssao_intensity = 1.6
	env.ssao_power = 1.4
	env.ssao_detail = 0.8
	env.glow_enabled = true
	env.glow_intensity = 0.35
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.4
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.05
	env.adjustment_contrast = 1.04
	var we := WorldEnvironment.new()
	we.environment = env
	root.add_child(we)
	# The sun through the left window: long soft shadows across the board.
	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.9, 0.76)
	sun.light_energy = 1.7
	sun.shadow_enabled = true
	sun.shadow_bias = 0.002
	sun.shadow_normal_bias = 0.6
	sun.shadow_blur = 1.4
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 3.0
	sun.light_angular_distance = 1.2
	sun.rotation = Vector3(deg_to_rad(-48.0), deg_to_rad(-38.0), 0.0)
	root.add_child(sun)
	var fill := OmniLight3D.new()
	fill.light_color = Color(1.0, 0.82, 0.6)
	fill.light_energy = 0.5
	fill.omni_range = 4.0
	fill.position = Vector3(0.6, 1.4, 0.9)
	root.add_child(fill)
	var bench := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = bench_size
	bench.mesh = plane
	bench.position = Vector3(bench_size.x * 0.5 - 0.6, PitBoardView.BOX_BOTTOM, 0.0)
	bench.material_override = PitBoardView.table_material()
	root.add_child(bench)

## An HDR equirectangular workshop: warm walls, a darker floor, two bright
## windows on the left, a lamp overhead to the right.
static func sky_texture() -> Texture2D:
	if _sky != null:
		return _sky
	var w := 512
	var h := 256
	var img := Image.create(w, h, false, Image.FORMAT_RGBH)
	for y in range(h):
		var el := (0.5 - (y + 0.5) / h) * PI  # elevation, +up
		var base: Color
		if el > 0.0:
			base = Color(0.2, 0.16, 0.12).lerp(Color(0.32, 0.27, 0.22), clampf(el / 1.2, 0.0, 1.0))
		else:
			base = Color(0.12, 0.09, 0.07).lerp(Color(0.05, 0.04, 0.03), clampf(-el / 1.0, 0.0, 1.0))
		for x in range(w):
			var az := (x + 0.5) / w * TAU  # azimuth
			var c := base * (0.85 + 0.15 * cos(az * 2.0))
			# Windows: two panes with mullions, low on the walls.
			for centre: float in [2.2, 2.85]:
				var dx := absf(az - centre)
				if dx < 0.22 and el > 0.12 and el < 0.62:
					var mull := absf(dx - 0.0) < 0.012 or absf(el - 0.37) < 0.012
					if not mull:
						c = Color(3.2, 3.0, 2.7) * (0.85 + 0.15 * (el - 0.12) / 0.5)
			# Lamp: a warm bright disc.
			var la := Vector2((az - 5.2) * cos(el), el - 0.95)
			var ld := la.length()
			if ld < 0.09:
				c = Color(5.0, 3.6, 2.2)
			elif ld < 0.3:
				c += Color(0.5, 0.35, 0.2) * (1.0 - ld / 0.3)
			img.set_pixel(x, y, c)
	_sky = ImageTexture.create_from_image(img)
	return _sky
