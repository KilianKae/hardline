extends Control
## Frontline's start-screen card vignette: two glowing tactical rows facing
## off, cards slamming down, and a rocket strike flashing across the board.

var _t := 0.0

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	var hot: bool = get_parent() != null and bool(get_parent().get("hot"))
	_t += delta * (1.0 if hot else 0.55)
	queue_redraw()

func _draw() -> void:
	var s := size
	var ttex := FrontArt.tex_table()
	if ttex != null:
		draw_texture_rect(ttex, Rect2(Vector2.ZERO, s), false)
	else:
		draw_rect(Rect2(Vector2.ZERO, s), FrontArt.WOOD_DARK)
		var felt := Rect2(6, 6, s.x - 12, s.y - 12)
		FrontArt.draw_round_rect(self, felt, FrontArt.FELT, 8, FrontArt.WOOD_TRIM, 2.0)
	draw_line(Vector2(s.x * 0.10, s.y * 0.49), Vector2(s.x * 0.90, s.y * 0.49), Color(1, 0.9, 0.62, 0.32), 1.5)

	var sc := clampf(s.y / 250.0, 0.45, 0.72)
	var k := fmod(_t, 3.2)
	var hit := k > 1.35 and k < 1.95
	var p1 := Vector2(s.x * 0.34, s.y * 0.27)
	var p2 := Vector2(s.x * 0.66, s.y * 0.27)
	FrontArt.draw_unit_token(self, {"id": FrontCards.C_JAMMER, "power": 3, "base": 3, "eff": 3, "shield": true}, p1, sc, false)
	FrontArt.draw_unit_token(self, {"id": FrontCards.C_LASER_SNIPER, "power": 4, "base": 4, "eff": 1 if hit else 4, "shield": false}, p2, sc, hit)

	var q1 := Vector2(s.x * 0.34, s.y * 0.72)
	var q2 := Vector2(s.x * 0.66, s.y * 0.72)
	FrontArt.draw_unit_token(self, {"id": FrontCards.C_RIOT_GUARD, "power": 4, "base": 4, "eff": 4, "shield": true}, q1, sc, false)
	var drop := clampf(k / 0.35, 0.0, 1.0)
	FrontArt.draw_unit_token(self, {"id": FrontCards.C_ROCKET_TROOPER, "power": 6, "base": 6, "eff": 6, "shield": false},
		q2 + Vector2(0, 26.0 * (1.0 - drop)), sc, false)

	if k > 0.95 and k < 1.55:
		var prog := clampf((k - 0.95) / 0.35, 0.0, 1.0)
		var tip := q2.lerp(p2, prog)
		draw_line(q2, tip, FrontArt.DMG_COL, 3.0)
		draw_circle(tip, 5.0, FrontArt.GOLD)
	if hit:
		var a := 1.0 - (k - 1.35) / 0.6
		draw_circle(p2, 16.0 * (1.0 - a * 0.4), Color(1.0, 0.35, 0.3, a * 0.45))
