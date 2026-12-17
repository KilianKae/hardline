extends SceneTree
## Renders the boot splash (assets/splash.png) from the generated logo
## (assets/sprites/logo.svg, made by tools/gen_sprites.py): the logo centred
## on a transparent 1920x1080 canvas, which project.godot scales to the
## window (stretch mode Keep) over the menu's dark background colour.
## Re-run after changing the logo:
##   $GODOT --headless --path . -s res://tools/make_splash.gd

const SRC := "res://assets/sprites/logo.svg"
const OUT := "res://assets/splash.png"
const CANVAS := Vector2i(1920, 1080)
## The logo is 720 px wide; 1.4 makes it about half the screen width.
const SCALE := 1.4

func _init() -> void:
	var svg := FileAccess.get_file_as_string(SRC)
	var img := Image.new()
	var err := img.load_svg_from_string(svg, SCALE)
	if err != OK:
		push_error("could not render %s (%d)" % [SRC, err])
		quit(1)
		return
	img.convert(Image.FORMAT_RGBA8)
	var canvas := Image.create_empty(CANVAS.x, CANVAS.y, false, Image.FORMAT_RGBA8)
	var at := (CANVAS - img.get_size()) / 2 - Vector2i(0, 20)
	canvas.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), at)
	err = canvas.save_png(OUT)
	print("splash ", canvas.get_size(), " -> ", OUT, " (", error_string(err), ")")
	quit(0 if err == OK else 1)
