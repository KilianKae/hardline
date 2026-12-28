class_name FrontLadder
extends Control
## Conquest's map on Frontline's menu: the six rivals in order, what is behind you, who
## waits next, and the deck you bring.

const ROW := 62.0
const BEATEN := Color("#9dff8f")

func _process(_delta: float) -> void:
	if is_visible_in_tree():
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
		var fc := FrontCards.faction_color(int(d.faction))
		var r := Rect2(0, i * (ROW + 6.0), size.x, ROW)
		FrontArt.draw_round_rect(self, r, Color(fc.darkened(0.72), 0.94), 10, FrontArt.GOLD if next else Color(fc.darkened(0.2), 0.8), 2.6 if next else 1.2)
		var dim := 1.0 if next or run == null else (0.62 if beaten else 0.85)
		var art := FrontArt.tex_card(int(d.face))
		var pic := Rect2(r.position + Vector2(5, 5), Vector2(74, ROW - 10))
		if art != null:
			var ts := art.get_size()
			var h := ts.x * pic.size.y / pic.size.x
			draw_texture_rect_region(art, pic, Rect2(0, (ts.y - h) * 0.3, ts.x, h), Color(dim, dim, dim))
		var x := 92.0
		var w := r.size.x - x - 118.0
		FrontArt.text(self, bold, r.position + Vector2(x, 25), "%d.  %s" % [i + 1, FrontRun.full_name(d)], HORIZONTAL_ALIGNMENT_LEFT, w, 18, Color(FrontArt.GOLD_BRIGHT if next else FrontArt.PAPER, dim), 3)
		draw_string(reg, r.position + Vector2(x, 47), str(d.line), HORIZONTAL_ALIGNMENT_LEFT, w + 100.0, FrontArt.fit_size(reg, str(d.line), w + 100.0, 15), Color(FrontArt.PAPER_WARM, dim))
		var tag := "Beaten" if beaten else ("Next" if next and run != null else ("Boss" if i == FrontRun.RIVALS.size() - 1 else FrontCards.faction_name(int(d.faction)).capitalize()))
		FrontArt.text(self, bold, r.position + Vector2(r.size.x - 116, 25), tag, HORIZONTAL_ALIGNMENT_RIGHT, 102, 15, BEATEN if beaten else (FrontArt.GOLD_BRIGHT if next and run != null or tag == "Boss" else fc.lightened(0.5)), 3)
	var y := FrontRun.RIVALS.size() * (ROW + 6.0) + 20.0
	if run == null:
		draw_string(reg, Vector2(2, y), "Win six duels with two lives. After each win, take a new card or upgrade one you have.", HORIZONTAL_ALIGNMENT_LEFT, size.x, 15, FrontArt.PAPER)
		return
	for i in range(FrontRun.LIVES):
		FrontArt.icon(self, "heart", Vector2(12 + i * 28, y - 5), 10.0, Color("#ff5a48") if i < run.lives else Color(1, 0.9, 0.7, 0.16))
	var gains: Array[String] = []
	for id in run.won:
		gains.append(str(FrontCards.get_card(id).name))
	var text := "%s deck, %d cards" % [FrontCards.faction_name(run.faction).capitalize(), run.deck.size()]
	if not gains.is_empty():
		text += ".  Won: " + ", ".join(gains)
	draw_string(reg, Vector2(66, y), text, HORIZONTAL_ALIGNMENT_LEFT, size.x - 66, FrontArt.fit_size(reg, text, size.x - 70.0, 15), FrontArt.PAPER)
