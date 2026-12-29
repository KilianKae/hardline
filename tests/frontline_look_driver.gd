extends Node
## See frontline_look.gd.

var _t := 0.0
var _at: Array[float] = [3.0]
var _out := "/tmp/look"
var _page := ""
var _n := 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--at="):
			_at.clear()
			for s in a.substr(5).split(","):
				_at.append(float(s))
		elif a.begins_with("--out="):
			_out = a.substr(6)
		elif a.begins_with("--page="):
			_page = a.substr(7)

func _process(delta: float) -> void:
	_t += delta
	var s := get_tree().current_scene
	if _page != "" and _t > 1.0 and s != null and s.has_method("_open_page"):
		s._open_page(_page)
		_page = ""
	draw_anyway()
	if _n < _at.size() and _t >= _at[_n]:
		save(get_viewport(), "%s_%02d.png" % [_out, _n])
		_n += 1
		if _n == _at.size():
			get_tree().quit()

static var _drawn := -1

## Call once per frame.
static func draw_anyway() -> void:
	if Engine.get_frames_drawn() == _drawn:
		RenderingServer.force_draw(false)
	_drawn = Engine.get_frames_drawn()

static func save(vp: Viewport, path: String) -> void:
	var img := vp.get_texture().get_image()
	if vp.use_hdr_2d:
		img.linear_to_srgb()
	img.convert(Image.FORMAT_RGB8)
	if path.ends_with(".jpg"):
		img.save_jpg(path, 0.88)
	else:
		img.save_png(path)
