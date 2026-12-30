class_name FrontSaga
extends Control
## The campaign at a glance on Frontline's menu. With a war under way: the act, the way
## taken through it, the Warlords, lives, relics and heroes. Without one: what awaits.

const TOP := 200.0
const GAP := 10.0
const NUMERALS := ["I", "II", "III"]
const PITCH := [["map", "Choose your road"], ["anvil", "Forge your deck"], ["spell", "Gather relics"], ["shield", "1 to 4 heroes"]]
const TALL := 422.0         # both looks take the same room

var _t := 0.0
var _tips: Array = []       # [Rect2, text], from the last drawing

func _init() -> void:
	custom_minimum_size.y = TALL
	mouse_filter = Control.MOUSE_FILTER_PASS

func _process(delta: float) -> void:
	if is_visible_in_tree():
		_t += delta
		queue_redraw()

func _get_tooltip(at: Vector2) -> String:
	for tip: Array in _tips:
		if (tip[0] as Rect2).has_point(at):
			return tip[1]
	return ""

func _draw() -> void:
	_tips.clear()
	if FrontConfig.war_going():
		_draw_war(FrontConfig.war)
	else:
		_draw_offer()

# --- No war yet ----------------------------------------------------------------------------------

func _draw_offer() -> void:
	var king: Dictionary = FrontRun.RIVALS[FrontRun.RIVALS.size() - 1]
	var w := _banner(int(king.face), "A CAMPAIGN IN THREE ACTS", "Take Back the Crown",
		"The Hollow King wears the one crown of four banners, and his Warlords hold every road to it. March alone or with friends.")
	FrontArt.text(self, FrontArt.title_font(), Vector2(28, TOP - 26), "No two wars take the same road.", HORIZONTAL_ALIGNMENT_LEFT, w, 16, FrontArt.GOLD_BRIGHT, 4)
	var acts := FrontCampaign.ACTS.size()
	var cw := (size.x - GAP * (acts - 1)) / acts
	var y := TOP + GAP
	var h := 166.0
	for a in range(acts):
		var r := Rect2(a * (cw + GAP), y, cw, h)
		FrontPlate.plate(self, r, FrontPlate.DARK, FrontPlate.Rim.IRON)
		var pool: Array = FrontCampaign.BOSSES[a]
		var names: Array[String] = []
		var pic := Rect2(r.position + Vector2(8, 8), Vector2(cw - 16, 88))
		var each := (pic.size.x - 3.0 * (pool.size() - 1)) / pool.size()
		for i in range(pool.size()):
			var foe: Dictionary = FrontRun.RIVALS[pool[i]]
			names.append(str(foe.name) if i == 0 else str(foe.name).replace("The ", "the "))
			_face(int(foe.face), Rect2(pic.position + Vector2(i * (each + 3.0), 0), Vector2(each, pic.size.y)), 0.92)
		FrontPlate.frame(self, pic.grow(2.0), FrontPlate.Rim.GOLD if a == acts - 1 else FrontPlate.Rim.IRON, FrontPlate.BRONZE.darkened(0.2))
		_numeral(a, pic.position + Vector2(17, 17), 17.0, true)
		var act: Dictionary = FrontCampaign.ACTS[a]
		_line(FrontArt.title_font(), r.position + Vector2(12, 121), str(act.name), cw - 24, 16, FrontArt.GOLD_BRIGHT)
		var foes := names[0] if names.size() == 1 else ", ".join(names.slice(0, -1)) + " or " + names[-1]
		var rows := FrontArt.wrap(FrontArt.body_font(), foes, cw - 24, 13)
		for i in range(mini(rows.size(), 2)):
			_line(FrontArt.body_font(), r.position + Vector2(12, 139 + i * 16), rows[i], cw - 20, 13, FrontArt.PAPER_WARM)
	y += h + 23.0
	var pw := size.x / PITCH.size()
	for i in range(PITCH.size()):
		FrontArt.badge(self, PITCH[i][0], Vector2(i * pw + 15, y), 14.0, FrontArt.GOLD, FrontArt.GOLD_BRIGHT)
		_line(FrontArt.title_font(), Vector2(i * pw + 36, y + 5), PITCH[i][1], pw - 42, 15, FrontArt.PAPER)

# --- A war under way -------------------------------------------------------------------------------

func _draw_war(war: FrontWar) -> void:
	var act: Dictionary = FrontCampaign.ACTS[war.act]
	var stop := war.stop()
	var fight := not war.cleared and FrontCampaign.is_battle(int(stop.get("kind", -1)))
	var lord: Dictionary = FrontRun.RIVALS[FrontCampaign.boss_of(war.seed, war.act)]
	var foe: Dictionary = war.rival() if fight else lord
	var w := _banner(int(foe.face), "ACT %s OF %s" % [NUMERALS[war.act], NUMERALS[-1]], str(act.name), str(act.text))
	_line(FrontArt.title_font(), Vector2(28, 142), where(war), w, 16, FrontArt.GOLD_BRIGHT)
	var x := 38.0
	for i in range(war.max_lives()):
		FrontPlate.heart(self, Vector2(x, 170), 11.5, i < war.lives)
		x += 28.0
	_tips.append([Rect2(24, 156, x - 38.0, 28), "Lives: %d of %d. A lost battle costs one." % [war.lives, war.max_lives()]])
	x += 4.0
	var facts := "%s   ·   %d %s won" % [FrontWar.GRADES[war.grade], war.at, "battle" if war.at == 1 else "battles"]
	_line(FrontArt.title_font(), Vector2(x, 175), facts, w + 28.0 - x, 15, FrontArt.PAPER)
	_draw_road(war, Rect2(0, TOP + GAP, size.x, 92))
	var y := TOP + GAP * 2.0 + 92.0
	var h := TALL - y
	var cw := (size.x - GAP * 2.0) / 3.0
	_draw_lords(war, _box(Rect2(0, y, cw, h), "WARLORDS"))
	_draw_relics(war, _box(Rect2(cw + GAP, y, cw, h), "RELICS"))
	_draw_heroes(war, _box(Rect2((cw + GAP) * 2.0, y, cw, h), "HEROES" if war.heroes.size() > 1 else "HERO"))

## Where the warband stands, in words.
static func where(war: FrontWar) -> String:
	var stop := war.stop()
	if stop.is_empty():
		return "The march begins."
	if not war.cleared:
		if FrontCampaign.is_battle(int(stop.kind)):
			return "Next battle: %s" % FrontRun.full_name(war.rival())
		return "At the %s" % str(FrontCampaign.STOPS[stop.kind].name) if int(stop.kind) != FrontCampaign.Stop.EVENT else "Something waits on the road."
	var ways := war.roads.size()
	if war.trail.size() == FrontCampaign.LAYERS.size() - 1:
		return "%s is next." % FrontRun.full_name(FrontRun.RIVALS[FrontCampaign.boss_of(war.seed, war.act)])
	return "The road goes on." if ways < 2 else "%s ways lie ahead." % ["Two", "Three", "Four"][mini(ways, 4) - 2]

## The act from left to right: the stops taken, where we stand, and its Warlord.
func _draw_road(war: FrontWar, r: Rect2) -> void:
	FrontPlate.plate(self, r, FrontPlate.LEATHER.darkened(0.25), FrontPlate.Rim.STUDS)
	var steps := FrontCampaign.LAYERS.size()
	var map := FrontCampaign.act_map(war.seed, war.act)
	var from := r.position + Vector2(46, r.size.y * 0.5 - 7.0)
	var pitch := (r.size.x - 46.0 - 58.0) / (steps - 1)
	var at := func(i: int) -> Vector2: return from + Vector2(i * pitch, 7.0 if i == steps - 1 else 0.0)
	for i in range(steps - 1):
		var taken := i + 1 < war.trail.size() or i + 1 == war.trail.size() and war.cleared
		var a: Vector2 = at.call(i) + Vector2(24, 0)
		var b: Vector2 = at.call(i + 1) - Vector2(38.0 if i == steps - 2 else 24.0, 0)
		b.y = a.y
		var n := maxi(2, int((b.x - a.x) / 11.0))
		for k in range(n):
			var u := a.lerp(b, (k + 0.2) / n)
			draw_line(u, a.lerp(b, (k + 0.75) / n), FrontArt.GOLD if taken else Color(FrontArt.PAPER_WARM, 0.28), 3.0 if taken else 2.0, true)
	for i in range(steps):
		var c: Vector2 = at.call(i)
		var here := i == war.trail.size() - 1
		var next := here and not war.cleared or i == war.trail.size() and (war.cleared or war.here < 0)
		if next:
			var g := 34.0 + 3.0 * sin(_t * 3.0)
			draw_texture_rect(FrontArt.fx("glow"), Rect2(c - Vector2.ONE * g * 1.5, Vector2.ONE * g * 3.0), false, Color(1.0, 0.72, 0.28, 0.75))
		if i == steps - 1:
			var lord: Dictionary = FrontRun.RIVALS[FrontCampaign.boss_of(war.seed, war.act)]
			var pic := Rect2(c - Vector2(32, 32), Vector2(64, 64))
			_face(int(lord.face), pic, 1.0)
			FrontPlate.frame(self, pic.grow(2.0), FrontPlate.Rim.GOLD, FrontPlate.BRONZE)
			FrontArt.badge(self, "crown", c + Vector2(-32, 26), 12.0, FrontArt.GOLD, FrontArt.GOLD_BRIGHT)
			_tips.append([pic, "%s ends this act." % FrontRun.full_name(lord)])
			continue
		if i >= war.trail.size():
			FrontPlate.medal(self, c, 13.0 if next else 9.0, Color("#6b4a22") if next else Color("#2a1b14"), Color(1.0, 0.9, 0.7) if next else Color(0.6, 0.52, 0.44))
			if next:
				FrontArt.icon(self, "boot", c, 7.0, FrontArt.PAPER)
				_caption(c, "Next", FrontArt.GOLD_BRIGHT, pitch)
			continue
		var stop: Dictionary = FrontCampaign.STOPS[map[war.trail[i]].kind]
		FrontArt.badge(self, mark(int(map[war.trail[i]].kind)), c, 20.0, FrontArt.GOLD, FrontArt.GOLD_BRIGHT if here else FrontArt.PAPER)
		var event := int(map[war.trail[i]].event)
		_tips.append([Rect2(c - Vector2.ONE * 22.0, Vector2.ONE * 44.0), str(FrontCampaign.EVENTS[event].title) if event >= 0 else str(stop.text)])
		_caption(c, "Event" if event >= 0 else str(stop.name), FrontArt.GOLD_BRIGHT if here else FrontArt.PAPER_WARM, pitch)

## The icon of a kind of stop, as the war map shows it.
static func mark(kind: int) -> String:
	return str(FrontCampaign.STOPS[kind].icon)

func _caption(c: Vector2, s: String, col: Color, pitch: float) -> void:
	var f := FrontArt.title_font()
	FrontArt.text(self, f, c + Vector2(-pitch * 0.5, 38), s, HORIZONTAL_ALIGNMENT_CENTER, pitch, FrontArt.fit_size(f, s, pitch - 6.0, 13), col, 4)

func _draw_lords(war: FrontWar, r: Rect2) -> void:
	var n := FrontCampaign.ACTS.size()
	var side := minf(r.size.y - 4.0, (r.size.x - 16.0) / n)
	var pitch := (r.size.x - side) / (n - 1)
	for a in range(n):
		var pic := Rect2(r.position + Vector2(a * pitch, (r.size.y - side) * 0.5), Vector2(side, side))
		# Only the Hollow King is known before his act.
		var known: bool = a <= war.act or FrontCampaign.BOSSES[a].size() == 1
		var beaten := a < war.act or a == war.act and war.cleared and int(war.stop().get("kind", -1)) == FrontCampaign.Stop.BOSS
		if not known:
			draw_rect(pic, Color("#17100f"))
			FrontArt.icon(self, "unknown", pic.get_center(), side * 0.24, Color("#8f7b62"))
			FrontPlate.frame(self, pic.grow(2.0), FrontPlate.Rim.IRON, FrontPlate.BRONZE.darkened(0.35))
			_tips.append([pic, "The Warlord of Act %s is not known yet." % NUMERALS[a]])
			continue
		var lord: Dictionary = FrontRun.RIVALS[FrontCampaign.boss_of(war.seed, a)]
		_face(int(lord.face), pic, 0.38 if beaten else (1.0 if a == war.act else 0.6))
		FrontPlate.frame(self, pic.grow(2.0), FrontPlate.Rim.GOLD if a == war.act else FrontPlate.Rim.IRON, FrontPlate.BRONZE.darkened(0.1))
		if beaten:
			FrontArt.badge(self, "crown", pic.get_center(), 15.0, FrontArt.GOLD, FrontArt.GOLD_BRIGHT)
		_tips.append([pic, FrontRun.full_name(lord) + (": beaten" if beaten else "")])

func _draw_relics(war: FrontWar, r: Rect2) -> void:
	if war.relics.is_empty():
		_line(FrontArt.body_font(), r.position + Vector2(0, 20), "None yet. Lieutenants, shrines", r.size.x, 14, FrontArt.PAPER_WARM)
		_line(FrontArt.body_font(), r.position + Vector2(0, 38), "and Warlords give them up.", r.size.x, 14, FrontArt.PAPER_WARM)
		return
	if war.relics.size() <= 3:
		var step := minf(24.0, r.size.y / 3.0)
		for i in range(war.relics.size()):
			var relic: Dictionary = FrontWarband.RELICS[war.relics[i]]
			var c := r.position + Vector2(9, step * (i + 0.5))
			FrontArt.badge(self, str(relic.icon), c, 10.0, FrontArt.SPECIAL, FrontArt.SPECIAL_BRIGHT)
			_line(FrontArt.title_font(), c + Vector2(17, 5), str(relic.name), r.size.x - 26.0, 15, FrontArt.PAPER)
			_tips.append([Rect2(r.position.x, c.y - step * 0.5, r.size.x, step), "%s: %s" % [relic.name, relic.text]])
		return
	var per := maxi(6, ceili(war.relics.size() * 0.5))
	var rows := ceili(float(war.relics.size()) / per)
	var rad := minf(minf(15.0, r.size.y / rows * 0.5 - 1.0), r.size.x / per * 0.5 - 1.0)
	for i in range(war.relics.size()):
		var relic: Dictionary = FrontWarband.RELICS[war.relics[i]]
		var c := r.position + Vector2(rad + (i % per) * (r.size.x - rad * 2.0) / (per - 1), (floori(float(i) / per) + 0.5) * r.size.y / rows)
		FrontArt.badge(self, str(relic.icon), c, rad, FrontArt.SPECIAL, FrontArt.SPECIAL_BRIGHT)
		_tips.append([Rect2(c - Vector2.ONE * rad, Vector2.ONE * rad * 2.0), "%s: %s" % [relic.name, relic.text]])

func _draw_heroes(war: FrontWar, r: Rect2) -> void:
	var f := FrontArt.title_font()
	var step := minf(24.0, r.size.y / war.heroes.size())
	for i in range(war.heroes.size()):
		var h: Dictionary = war.heroes[i]
		var run: FrontRun = h.run
		var y := r.position.y + step * (i + 0.5)
		FrontPlate.crest(self, run.faction, Vector2(r.position.x + 9, y), minf(10.0, step * 0.5))
		var px := 15 if step > 18.0 else 13
		var gold := str(int(h.gold))
		FrontArt.text(self, f, Vector2(r.end.x - 42, y + 5), gold, HORIZONTAL_ALIGNMENT_RIGHT, 24, FrontArt.fit_size(f, gold, 24, px), FrontArt.GOLD_BRIGHT, 4)
		FrontArt.icon(self, "coin", Vector2(r.end.x - 7, y), 7.0, FrontArt.GOLD)
		var cards := "%d cards" % run.deck.size()
		FrontArt.text(self, f, Vector2(r.end.x - 110, y + 5), cards, HORIZONTAL_ALIGNMENT_RIGHT, 62, 13, FrontArt.PAPER_WARM, 4)
		_line(f, Vector2(r.position.x + 25, y + 5), str(h.name), r.size.x - 138.0, px, FrontArt.PAPER)
		_tips.append([Rect2(r.position.x, y - step * 0.5, r.size.x, step), "%s, %s deck of %d cards, %d gold" % [h.name, FrontCards.faction_name(run.faction).capitalize(), run.deck.size(), int(h.gold)]])

# --- Pieces ------------------------------------------------------------------------------------------

## The picture across the top, with a title on its dark side. Returns the width there is for text.
func _banner(face: int, over: String, title: String, text: String) -> float:
	var r := Rect2(0, 0, size.x, TOP)
	FrontPlate.plate(self, r, FrontPlate.DARK, FrontPlate.Rim.NONE)
	var pw := minf(size.x * 0.52, 400.0)
	var pic := Rect2(r.end.x - pw - 5.0, 5, pw, TOP - 10.0)
	_face(face, pic, 1.0, 0.12)
	var dark := Color("#1a1213")
	var fade := pic.size.x * 0.62
	draw_polygon(PackedVector2Array([pic.position - Vector2(1, 0), pic.position + Vector2(fade, 0), pic.position + Vector2(fade, pic.size.y), pic.position + Vector2(-1, pic.size.y)]),
		PackedColorArray([dark, Color(dark, 0.0), Color(dark, 0.0), dark]))
	draw_rect(Rect2(5, 5, pic.position.x - 5.0, TOP - 10.0), dark)
	FrontPlate.frame(self, r, FrontPlate.Rim.STUDS)
	var w := size.x - pw * 0.72 - 28.0
	var bold := FrontArt.title_font()
	_line(bold, Vector2(28, 38), over, w, 14, FrontArt.GOLD)
	_line(bold, Vector2(28, 72), title, w + 40.0, 31, FrontArt.PAPER)
	var rows := FrontArt.wrap(FrontArt.body_font(), text, w + 24.0, 15)
	for i in range(mini(rows.size(), 4)):
		_line(FrontArt.body_font(), Vector2(28, 97 + i * 19), rows[i], w + 30.0, 15, FrontArt.PAPER_WARM)
	return w

## A titled plate; returns the room left inside.
func _box(r: Rect2, title: String) -> Rect2:
	FrontPlate.plate(self, r, FrontPlate.DARK, FrontPlate.Rim.IRON)
	var f := FrontArt.title_font()
	_line(f, r.position + Vector2(14, 23), title, r.size.x - 28, 13, FrontArt.GOLD)
	var x := r.position.x + 24.0 + f.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	FrontPlate.rule(self, Vector2(x, r.position.y + 18), Vector2(r.end.x - 12, r.position.y + 18), 0.7)
	return Rect2(r.position + Vector2(14, 31), r.size - Vector2(28, 39))

## A picture cut to fit, never stretched. `top`: how much of what is cut off goes at the top.
func _face(card: int, r: Rect2, light: float, top := 0.25) -> void:
	var t := FrontArt.tex_card(card)
	if t == null:
		return
	var ts := t.get_size()
	var part := Vector2(ts.x, ts.x * r.size.y / r.size.x) if r.size.x * ts.y > r.size.y * ts.x else Vector2(ts.y * r.size.x / r.size.y, ts.y)
	draw_texture_rect_region(t, r, Rect2((ts - part) * Vector2(0.5, top), part), Color(light, light, light))

func _numeral(a: int, c: Vector2, r: float, lit: bool) -> void:
	FrontPlate.medal(self, c, r, Color("#7a2f1c") if lit else Color("#3a2620"), Color.WHITE if lit else Color(0.6, 0.55, 0.5))
	FrontArt.text(self, FrontArt.title_font(), c + Vector2(-r, r * 0.36), NUMERALS[a], HORIZONTAL_ALIGNMENT_CENTER, r * 2.0, int(r), FrontArt.PAPER, 4)

## One line that shrinks before it is cut off.
func _line(f: Font, at: Vector2, s: String, w: float, px: int, col: Color) -> void:
	FrontArt.text(self, f, at, s, HORIZONTAL_ALIGNMENT_LEFT, w, FrontArt.fit_size(f, s, w - 2.0, px), col, 4)
