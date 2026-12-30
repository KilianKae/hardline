class_name FrontLadder
extends Control
## The map of Classic Duels on Frontline's menu: the six rivals in order, what is behind you, who
## waits next, and the deck you bring.

const ROW := 62.0
const BEATEN := Color("#9dff8f")

var _t := 0.0

func _process(delta: float) -> void:
	if is_visible_in_tree():
		_t += delta
		queue_redraw()

func _draw() -> void:
	var run := FrontConfig.run
	var bold := FrontArt.title_font()
	var reg := FrontArt.body_font()
	var at := run.at if run != null else 0
	for i in range(FrontRun.RIVALS.size()):
		var d: Dictionary = FrontRun.RIVALS[i]
		var next := i == at and (run == null or not run.over)
		var beaten := run != null and i < at
		var boss := i == FrontRun.RIVALS.size() - 1
		var f := int(d.faction)
		var fc := FrontCards.faction_color(f)
		var r := Rect2(0, i * (ROW + 6.0), size.x, ROW)
		var dim := 1.0 if next or run == null else (0.62 if beaten else 0.88)
		var ground := fc.lerp(FrontPlate.DARK, 0.30 if next else (0.86 if beaten else 0.62)).darkened(0.30)
		if next:
			FrontPlate.glow(self, r, Color(1.0, 0.80, 0.36, 0.6 + 0.2 * sin(_t * 3.0)))
		FrontPlate.plate(self, r, ground, FrontPlate.Rim.STUDS if next else FrontPlate.Rim.IRON,
			Color("#b04a32") if boss else (Color("#6d5a45") if beaten else FrontPlate.BRONZE))
		# The rival's portrait, framed.
		var pic := Rect2(r.position + Vector2(10, 7), Vector2(76, ROW - 14))
		var art := FrontArt.tex_card(int(d.face))
		if art != null:
			var ts := art.get_size()
			var h := ts.x * pic.size.y / pic.size.x
			var tone := Color(dim, dim, dim) if not beaten else Color(0.42, 0.40, 0.38)
			draw_texture_rect_region(art, pic, Rect2(0, (ts.y - h) * 0.3, ts.x, h), tone)
		FrontPlate.frame(self, pic.grow(2.0), FrontPlate.Rim.GOLD if next or boss and not beaten else FrontPlate.Rim.IRON, FrontPlate.BRONZE.darkened(0.3 if beaten else 0.0))
		if beaten:
			FrontArt.badge(self, "crown", pic.get_center(), 16.0, FrontArt.GOLD, FrontArt.GOLD_BRIGHT)
		elif boss:
			FrontArt.badge(self, "skull", pic.position + Vector2(pic.size.x - 4, 6), 11.0, Color("#e0573c"), Color("#ffd9c4"))
		# Whose deck they play, on the right.
		FrontPlate.crest(self, f, Vector2(r.end.x - 34, r.get_center().y), 20.0, 1.0 if next else (0.25 if beaten else 0.75))
		var x := 102.0
		var w := r.size.x - x - 64.0
		FrontArt.text(self, bold, r.position + Vector2(x, 27), "%d.  %s" % [i + 1, FrontRun.full_name(d)], HORIZONTAL_ALIGNMENT_LEFT, w - 90.0, 19, Color(FrontArt.GOLD_BRIGHT if next else FrontArt.PAPER, dim), 4)
		draw_string(reg, r.position + Vector2(x, 47), str(d.line), HORIZONTAL_ALIGNMENT_LEFT, w, FrontArt.fit_size(reg, str(d.line), w, 15), Color(FrontArt.PAPER_WARM, dim))
		var tag := "Beaten" if beaten else ("Next" if next and run != null else ("Boss" if boss else FrontCards.faction_name(f).capitalize()))
		FrontArt.text(self, bold, r.position + Vector2(x + w - 100, 27), tag, HORIZONTAL_ALIGNMENT_RIGHT, 98, 15, BEATEN if beaten else (FrontArt.GOLD_BRIGHT if next and run != null else (Color("#ff9a7a") if boss else FrontCards.faction_light(f))), 4)
	var y := FrontRun.RIVALS.size() * (ROW + 6.0) + 20.0
	if run == null:
		FrontArt.text(self, reg, Vector2(2, y), "Win six duels with two lives. After each win, take a new card or upgrade one you have.", HORIZONTAL_ALIGNMENT_LEFT, size.x, 15, FrontArt.PAPER)
		return
	for i in range(FrontRun.LIVES):
		FrontPlate.heart(self, Vector2(14 + i * 30, y - 4), 11.5, i < run.lives)
	var gains: Array[String] = []
	for id in run.won:
		gains.append(str(FrontCards.get_card(id).name))
	var text := "%s deck, %d cards" % [FrontCards.faction_name(run.faction).capitalize(), run.deck.size()]
	if not gains.is_empty():
		text += ".  Won: " + ", ".join(gains)
	FrontArt.text(self, reg, Vector2(74, y), text, HORIZONTAL_ALIGNMENT_LEFT, size.x - 74, FrontArt.fit_size(reg, text, size.x - 78.0, 15), FrontArt.PAPER)
