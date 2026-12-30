class_name FrontCoach
extends Control
## The tutorial's voice on the table: a panel with the page of FrontLesson, and a light around
## what it talks about. FrontView hands it the mouse first.

const PANEL := Vector2(392, 118)

var view: FrontView
var game: Node
var _t := 0.0
var _page_t := 0.0     # since this page opened
var _title := ""
var _nudge := 0.0      # another move was tried: the panel jumps
var _next := Rect2()

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func nudge() -> void:
	_nudge = 1.0
	FrontSound.play("back")

## True if the click was meant for the coach.
func click(at: Vector2) -> bool:
	if game.lesson_page().is_empty() or not _next.has_point(at):
		return false
	game.lesson_next()
	return true

func _process(delta: float) -> void:
	if game.paused:
		return
	delta *= FrontConfig.speed
	_t += delta
	_page_t += delta
	_nudge = maxf(0.0, _nudge - delta * 3.0)
	var title := str(game.lesson_page().get("title", ""))
	if title != _title:
		_title = title
		_page_t = 0.0
	queue_redraw()

func _draw() -> void:
	_next = Rect2()
	var page: Dictionary = game.lesson_page()
	if page.is_empty():
		return
	var u := 1.0 - pow(1.0 - clampf(_page_t / 0.3, 0.0, 1.0), 3.0)
	if not game.aiming:
		_point_at(str(page.show), int(page.want), u)
	# In the corner of my Back row: the lesson's own units stand clear of it.
	var row := view.row_rect(true, 1)
	var r := Rect2(row.end - PANEL + Vector2(-4, 4), PANEL)
	r.position.y += 16.0 * (1.0 - u)
	r.position.x += sin(_nudge * 22.0) * 7.0 * _nudge
	FrontPlate.glow(self, r, Color(1.0, 0.8, 0.4, (0.45 + 0.4 * _nudge) * u))
	FrontPlate.plate(self, r, Color(FrontPlate.DARK, u), FrontPlate.Rim.GOLD, Color(FrontPlate.BRONZE, u))
	var bold := FrontArt.title_font()
	var body := FrontArt.body_font()
	FrontArt.badge(self, "book", r.position + Vector2(27, 26), 15.0, Color(FrontArt.GOLD, u), Color(FrontArt.GOLD_BRIGHT, u))
	FrontArt.text(self, bold, r.position + Vector2(50, 32), str(page.title), HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 62, 19, Color(FrontArt.GOLD_BRIGHT, u))
	var reads := int(page.want) == FrontLesson.NOTHING
	var lines := FrontArt.wrap(body, str(page.text), r.size.x - (130.0 if reads else 36.0), 15)
	for i in range(lines.size()):
		draw_string(body, r.position + Vector2(18, 58 + i * 17), lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(FrontArt.PAPER, u))
	if reads:
		_next = Rect2(r.end - Vector2(100, 52), Vector2(86, 40))
		var hot := _next.has_point(view._mouse)
		FrontPlate.plate(self, _next, FrontPlate.BURNISHED.lightened(0.16 if hot else 0.0), FrontPlate.Rim.GOLD)
		FrontArt.text(self, bold, _next.position + Vector2(0, 19), "Next", HORIZONTAL_ALIGNMENT_CENTER, _next.size.x, 16, FrontArt.PAPER)
		FrontArt.text(self, bold, _next.position + Vector2(0, 33), "Space", HORIZONTAL_ALIGNMENT_CENTER, _next.size.x, 11, FrontArt.PAPER_WARM, 2)

func _point_at(what: String, card: int, u: float) -> void:
	var spots: Array[Rect2] = []
	match what:
		"score":
			for mine: bool in [true, false]:
				spots.append(Rect2(view.hud.crest(mine) - Vector2.ONE * 64, Vector2.ONE * 128))
		"lead": spots.append(view.hud._lead_rect)
		"pass": spots.append(view._pass_rect)
		"hand":
			if not view._hand_rects.is_empty():
				spots.append(view._hand_rects[0].merge(view._hand_rects[-1]))
		"card":
			var idx: int = game.hand.find(card)
			if idx >= 0 and idx < view._hand_rects.size() and view._hover_hand != idx:
				spots.append(view._hand_rects[idx])
	var beat := 0.5 + 0.5 * sin(_t * 5.0)
	for r in spots:
		var box := r.grow(3.0 + 3.0 * beat)
		FrontPlate.glow(self, box, Color(1.0, 0.85, 0.4, (0.65 + 0.35 * beat) * u))
		if what in ["card", "pass"]:
			# An arrow above it that bobs.
			var tip := Vector2(r.get_center().x, r.position.y - 8.0 - 7.0 * beat)
			for k: Array in [[3.0, Color(0.05, 0.02, 0.01, u)], [0.0, Color(FrontArt.GOLD_BRIGHT, u)]]:
				var g: float = k[0]
				draw_colored_polygon(PackedVector2Array([tip + Vector2(0, g * 1.5), tip + Vector2(-13 - g * 1.4, -17 - g), tip + Vector2(13 + g * 1.4, -17 - g)]), k[1])
