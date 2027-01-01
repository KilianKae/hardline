class_name FeudLook
extends RefCounted
## How rich Feudline's picture is: three presets (FeudConfig.quality), and what they switch in the
## window's 3D picture, the light and the grass. The HUD is always drawn at full resolution.

const NAMES := ["Fast", "Balanced", "Beautiful"]
const Stepper = preload("res://scripts/ui/stepper.gd")
const TIPS := ["For small laptops: fewer pixels, no grass, no soft shade in the corners.",
	"Grass and smooth edges. Large screens draw the field a little coarser, the panels stay sharp.",
	"Up to 2160 lines, the smoothest edges and thick grass. For strong graphics cards."]
## lines: at most this many lines of the picture are really drawn, the rest is scaled up.
const LEVELS := [
	{"lines": 1080.0, "msaa": Viewport.MSAA_DISABLED, "ssao": false, "glow": false, "grass": 0, "shadow": RenderingServer.SHADOW_QUALITY_HARD},
	{"lines": 1350.0, "msaa": Viewport.MSAA_2X, "ssao": true, "glow": true, "grass": 1000, "shadow": RenderingServer.SHADOW_QUALITY_SOFT_LOW},
	{"lines": 2160.0, "msaa": Viewport.MSAA_4X, "ssao": true, "glow": true, "grass": 1900, "shadow": RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM},
]
const BLOCK := 16.0          # metres of grass drawn or left out together
const GRASS_SEEN := 95.0     # farther away a blade is smaller than a pixel

static func level() -> Dictionary:
	return LEVELS[clampi(FeudConfig.quality, 0, LEVELS.size() - 1)]

## The setting, for the menu and the pause panel. It holds for every war from now on.
static func picker(width: float) -> Stepper:
	var s := Stepper.new()
	s.setup(NAMES.map(func(n: String) -> String: return "Picture: " + n), FeudConfig.quality, width)
	s.tooltip_text = TIPS[FeudConfig.quality]
	s.changed.connect(func(i: int) -> void:
		FeudConfig.quality = i
		s.tooltip_text = TIPS[i]
		FeudConfig.save())
	return s

## The window is shared by all games: give_back() when the valley goes.
static func dress(vp: Viewport) -> void:
	var l := level()
	vp.msaa_3d = l.msaa
	var lines := float(vp.get_window().size.y) if vp is Window else vp.get_visible_rect().size.y
	vp.scaling_3d_scale = clampf(float(l.lines) / maxf(lines, 1.0), 0.4, 1.0)
	RenderingServer.directional_soft_shadow_filter_set_quality(l.shadow)

static func give_back(vp: Viewport) -> void:
	vp.msaa_3d = ProjectSettings.get_setting("rendering/anti_aliasing/quality/msaa_3d")
	vp.scaling_3d_scale = ProjectSettings.get_setting("rendering/scaling_3d/scale")
	RenderingServer.directional_soft_shadow_filter_set_quality(ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/soft_shadow_filter_quality"))

## A low, warm sun over the player's left shoulder, so that he sees the lit side of everything, under a clear sky.
static func light(env: Environment, sun: DirectionalLight3D) -> void:
	var paint := ProceduralSkyMaterial.new()
	paint.sky_top_color = Color("#8fa9c4")
	paint.sky_horizon_color = Color("#dcdad2")
	paint.ground_bottom_color = Color("#4d5238")
	paint.ground_horizon_color = Color("#a8a68c")
	var sky := Sky.new()
	sky.sky_material = paint
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	sky.process_mode = Sky.PROCESS_MODE_QUALITY   # drawn once, it never changes
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#8fa6b0")
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 1.0
	env.ambient_light_energy = 0.9
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.05
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.12
	env.adjustment_contrast = 1.1
	env.ssao_radius = 2.2
	env.ssao_intensity = 2.4
	env.ssao_power = 1.6
	env.glow_intensity = 0.35
	env.glow_hdr_threshold = 1.2
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_density = 0.3
	env.fog_light_color = Color("#b4c2c6")
	env.fog_sky_affect = 0.0
	sun.rotation_degrees = Vector3(-42, -62, 0)
	sun.light_color = Color("#ffd6a0")
	sun.light_energy = 1.75
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.shadow_blur = 1.0
	var l := level()
	env.ssao_enabled = l.ssao
	env.glow_enabled = l.glow
	see(env, sun, 50.0, 0.0)

## Shadows and haze reach as far as the picture does from `dist` metres (`high`: 1 seen from high above).
static func see(env: Environment, sun: DirectionalLight3D, dist: float, high: float) -> void:
	sun.directional_shadow_max_distance = maxf(40.0, dist * lerpf(1.7, 1.4, high) + 8.0)
	env.fog_depth_begin = dist * 1.1
	env.fog_depth_end = dist * 3.2

## One tuft: five bent blades. UV.y runs up a blade.
static func tuft() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 5:
		var a := i * TAU / 5.0
		var foot := Vector3(cos(a), 0, sin(a)) * 0.13
		var side := Vector3(-sin(a * 2.0), 0, cos(a * 2.0)) * 0.065
		for p: Array in [[foot - side, Vector2(0, 0)], [foot + side, Vector2(1, 0)], [foot * 1.8 + Vector3(0, 0.34 + 0.09 * (i % 3), 0), Vector2(0.5, 1)]]:
			st.set_uv(p[1])
			st.set_normal(Vector3.UP)
			st.add_vertex(p[0])
	return st.commit()
