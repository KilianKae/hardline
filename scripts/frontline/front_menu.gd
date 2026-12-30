extends Control
## Frontline's tavern title screen (scenes/frontline_menu.tscn):
## CAMPAIGN (three acts for one to four heroes, FrontWar), QUICK GAME (three rounds against one
## random rival), 4-faction deck picker with live 4-card parchment showcase, CLASSIC DUELS (six
## duels in a row, solo, FrontRun), CUSTOM GAME (2, 4, 6 or 8 seats, in duels), JOIN GAME, and
## visual HOW TO PLAY. TUTORIAL is a guided first duel (FrontLesson).

const TABLE := "res://scenes/frontline.tscn"
const Stepper = preload("res://scripts/ui/stepper.gd")
const PAGES := ["home", "campaign", "duels", "custom", "join", "howto"]
const SKILLS := ["Easy", "Normal", "Hard"]
const ACCENT := Color("#e29a3b")

## 4 signature cards shown per faction on the Home deck showcase.
const SHOWCASE := [
	[FrontCards.C_BREACHER, FrontCards.C_FRAG, FrontCards.C_SHOTGUNNER, FrontCards.C_ROCKET_TROOPER],
	[FrontCards.C_RECON_DRONE, FrontCards.C_TELEPORTER, FrontCards.C_LASER_SNIPER, FrontCards.C_GHOST_OP],
	[FrontCards.C_SMG_RUNNER, FrontCards.C_BURST_TROOPER, FrontCards.C_SQUAD_CAPTAIN, FrontCards.C_DROP_POD],
	[FrontCards.C_RIOT_GUARD, FrontCards.C_BUNKER_WALL, FrontCards.C_BOUNTY, FrontCards.C_JUGGERNAUT],
]

## The battlefield of the chosen deck, facing the next one along the burning front line.
class WarBg extends ColorRect:
	var mat := ShaderMaterial.new()
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		mat.shader = preload("res://assets/shaders/front_ground.gdshader")
		material = mat
	func _process(_delta: float) -> void:
		FrontView.dress(mat, 0, FrontConfig.deck)
		FrontView.dress(mat, 1, (FrontConfig.deck + 1) % 4)
		mat.set_shader_parameter("px", size)
		mat.set_shader_parameter("line_y", 62.0)

class DeckShowcase extends Control:
	var faction := 0
	var _t := 0.0
	func _process(delta: float) -> void:
		if not is_visible_in_tree():
			return
		_t += delta
		queue_redraw()
	func _draw() -> void:
		var s := size
		FrontPlate.plate(self, Rect2(Vector2.ZERO, s), FrontPlate.DARK.lerp(FrontCards.faction_color(faction), 0.14), FrontPlate.Rim.IRON)
		var cards: Array = SHOWCASE[clampi(faction, 0, 3)]
		var sc := clampf((s.y - 28.0) / FrontArt.CARD_H, 0.72, 1.05)
		var cw := FrontArt.CARD_W * sc
		var gap := minf(20.0, (s.x - 32.0 - cw * 4.0) / 3.0)
		var total_w := cw * 4.0 + gap * 3.0
		var sx := (s.x - total_w) * 0.5 + cw * 0.5
		var cy := s.y * 0.52
		for i in range(cards.size()):
			var bob := sin(_t * 1.8 + float(i) * 0.9) * 3.0
			var at := Vector2(sx + float(i) * (cw + gap), cy + bob)
			if i == 3:
				gild(self, at, sc, 0.8 + 0.2 * sin(_t * 1.8))
			FrontArt.draw_card(self, int(cards[i]), at, sc)

	## Golden light around the card that matters most.
	static func gild(on: CanvasItem, at: Vector2, sc: float, a := 1.0) -> void:
		var box := Vector2(FrontArt.CARD_W, FrontArt.CARD_H) * sc
		on.draw_texture_rect(FrontArt.fx("glow"), Rect2(at - box * 0.5, box).grow(46.0), false, Color(1.0, 0.72, 0.25, 0.42 * a))
		FrontPlate.glow(on, Rect2(at - box * 0.5, box), Color(1.0, 0.78, 0.32, a))

class HowToCanvas extends Control:
	func _process(_delta: float) -> void:
		if is_visible_in_tree():
			queue_redraw()  # the card faces are painted a moment after opening
	func _draw() -> void:
		var s := size
		var font := FrontArt.title_font()
		var reg := FrontArt.body_font()
		# Top card anatomy box
		FrontPlate.plate(self, Rect2(0, 0, s.x, 194), FrontPlate.DARK, FrontPlate.Rim.STUDS)
		var c1 := Vector2(88, 97)
		DeckShowcase.gild(self, c1, 0.84)
		FrontArt.draw_card(self, FrontCards.C_SHOTGUNNER, c1, 0.84)
		# Callouts beside card 1
		var cx := 170.0
		var cw := s.x - cx - 22.0
		FrontArt.text(self, font, Vector2(cx, 34), "HOW A CARD WORKS", HORIZONTAL_ALIGNMENT_LEFT, cw, 19, FrontArt.GOLD)
		FrontPlate.rule(self, Vector2(cx + 232, 28), Vector2(s.x - 24, 28))
		var notes := [
			["", "GEM (TOP LEFT) = POWER", "Adds directly to your round score. Highest total Power wins the round!"],
			["cards", "ONE CARD PER TURN", "Any card, any turn. Click it, then click a target if it needs one, or drag it there."],
			["sword", "WORD UNDER THE NAME = WHAT IT DOES", "Strike damages enemy · Shield blocks 1st hit · Spy draws 2 · Keep stays next round."],
		]
		var ny := 69.0
		for item: Array in notes:
			var at := Vector2(cx + 18, ny)
			var gem := FrontFaces.gem(FrontCards.faction_color(0))
			if item[0] == "" and gem != null:
				draw_texture_rect(gem, Rect2(at - Vector2.ONE * 20, Vector2.ONE * 40), false)
				FrontArt.text(self, font, at + Vector2(-20, 7), "6", HORIZONTAL_ALIGNMENT_CENTER, 40, 20, Color.WHITE)
			elif item[0] != "":
				FrontArt.badge(self, item[0], at, 17.0, FrontArt.GOLD, FrontArt.PAPER)
			FrontArt.text(self, font, Vector2(cx + 48, ny - 3), item[1], HORIZONTAL_ALIGNMENT_LEFT, cw - 48, 15, FrontArt.GOLD_BRIGHT, 3)
			draw_string(reg, Vector2(cx + 48, ny + 15), item[2], HORIZONTAL_ALIGNMENT_LEFT, cw - 48, FrontArt.fit_size(reg, item[2], cw - 50, 14), FrontArt.PAPER_WARM)
			ny += 47.0

		# Bottom 5-step winning loop
		var top := 204.0
		FrontPlate.plate(self, Rect2(0, top, s.x, s.y - top), FrontPlate.DARK, FrontPlate.Rim.STUDS)
		FrontArt.text(self, font, Vector2(22, top + 32), "HOW TO WIN", HORIZONTAL_ALIGNMENT_LEFT, s.x - 36, 19, FrontArt.GOLD)
		FrontPlate.rule(self, Vector2(162, top + 26), Vector2(s.x - 24, top + 26))
		var steps := [
			["ONE HAND FOR 3 ROUNDS", "8 cards, then draw 1 and pick 1 before Rounds 2 & 3. One pick is a violet SPECIAL."],
			["PLAY 1 CARD OR PASS", "Hover a card to see what it will do. In round 1 you may swap 2 cards [R]."],
			["KNOW WHEN TO PASS", "Ahead after your rival passed? Click WIN ROUND! [P] to take the Crown & save cards."],
			["FIRST TO 2 ROUNDS WINS", "At a bigger table you duel a new rival each round: most rounds won wins."],
			["NO TIMER VS BOTS", "Online, run out of time once and a card is played for you; twice and you pass."],
		]
		var pitch := minf(50.0, (s.y - top - 58.0) / steps.size())
		for i in range(steps.size()):
			var at := Vector2(38, top + 46.0 + pitch * (i + 0.5))
			FrontPlate.medal(self, at, 15.0, Color("#7a2f1c"))
			FrontArt.text(self, font, at + Vector2(-15, 6), str(i + 1), HORIZONTAL_ALIGNMENT_CENTER, 30, 17, FrontArt.PAPER)
			FrontArt.text(self, font, at + Vector2(28, -3), steps[i][0], HORIZONTAL_ALIGNMENT_LEFT, s.x - 90, 15, FrontArt.GOLD_BRIGHT, 3)
			draw_string(reg, at + Vector2(28, 15), steps[i][1], HORIZONTAL_ALIGNMENT_LEFT, s.x - 90, 14, FrontArt.PAPER_WARM)

## The same for the campaign: what is different there, and what each stop on the map is.
class HowToCampaign extends Control:
	const RULES := [
		["shield", "ONE BOARD", "Every hero has a deck and a hand of their own, but your units stand and count together."],
		["bomb", "BREAK THEIR POWER", "Lieutenants and Warlords gather a power. Deal enough damage in time to break it."],
		["drum", "CALL THE WARCRY", "Helping each other fills it. Alone, felling units does. Each faction has its own."],
		["star", "KEEP THE OATH", "Each battle has one. Keep it for gold, and the next battle starts with the Warcry ready."],
		["coin", "GROW YOUR DECK", "A win pays gold and a card or an upgrade. Relics serve the whole warband."],
		["heart", "MIND YOUR LIVES", "A lost battle costs one, teaches you an upgrade, and the same foe waits again. The war is saved between battles."],
	]
	func _draw() -> void:
		var bold := FrontArt.title_font()
		var reg := FrontArt.body_font()
		var below := 172.0
		var h := size.y - below - 10.0
		FrontPlate.plate(self, Rect2(0, 0, size.x, h), FrontPlate.DARK, FrontPlate.Rim.STUDS)
		FrontArt.text(self, bold, Vector2(22, 34), "WHAT IS DIFFERENT IN A WAR", HORIZONTAL_ALIGNMENT_LEFT, size.x - 36, 19, FrontArt.GOLD)
		FrontPlate.rule(self, Vector2(338, 28), Vector2(size.x - 24, 28))
		var pitch := minf(50.0, (h - 58.0) / RULES.size())
		for i in range(RULES.size()):
			var at := Vector2(40, 46.0 + pitch * (i + 0.5))
			FrontArt.badge(self, RULES[i][0], at, 16.0, FrontArt.GOLD, FrontArt.PAPER)
			FrontArt.text(self, bold, at + Vector2(28, -3), RULES[i][1], HORIZONTAL_ALIGNMENT_LEFT, size.x - 92, 15, FrontArt.GOLD_BRIGHT, 3)
			var s: String = RULES[i][2]
			draw_string(reg, at + Vector2(28, 15), s, HORIZONTAL_ALIGNMENT_LEFT, size.x - 92, FrontArt.fit_size(reg, s, size.x - 94, 14), FrontArt.PAPER_WARM)
		var top := size.y - below
		FrontPlate.plate(self, Rect2(0, top, size.x, below), FrontPlate.DARK, FrontPlate.Rim.STUDS)
		FrontArt.text(self, bold, Vector2(22, top + 32), "STOPS ON THE MAP", HORIZONTAL_ALIGNMENT_LEFT, size.x - 36, 19, FrontArt.GOLD)
		FrontPlate.rule(self, Vector2(236, top + 26), Vector2(size.x - 24, top + 26))
		var half := (size.x - 36.0) * 0.5
		var rows := ceili(FrontCampaign.STOPS.size() * 0.5)
		for i in range(FrontCampaign.STOPS.size()):
			var stop: Dictionary = FrontCampaign.STOPS[i]
			var at := Vector2(38.0 + floori(float(i) / rows) * half, top + 58.0 + (i % rows) * 30.0)
			FrontArt.badge(self, FrontSaga.mark(i), at, 12.5, FrontArt.GOLD, FrontArt.PAPER)
			FrontArt.text(self, bold, at + Vector2(20, 5), str(stop.name), HORIZONTAL_ALIGNMENT_LEFT, 84, FrontArt.fit_size(bold, str(stop.name), 82, 14), FrontArt.GOLD_BRIGHT, 3)
			var lines := FrontArt.wrap(reg, str(stop.text), half - 126.0, 13)
			for k in range(mini(lines.size(), 2)):
				draw_string(reg, at + Vector2(106, 5.0 + k * 14.0 - (7.0 if lines.size() > 1 else 0.0)), lines[k], HORIZONTAL_ALIGNMENT_LEFT, half - 120, 13, FrontArt.PAPER_WARM)

## A plate button with a small medallion on its left. The button of the open page stays lit.
class IconButton extends Button:
	var mark := ""
	var mark_r := 13.0
	var open := false
	var main := false     # the big one: always bright, brighter still while its page is open
	var note := ""        # small words on the right
	func light(on: bool) -> void:
		if on == open:
			return
		open = on
		if main:
			queue_redraw()
			return
		FrontPlate.button_styles(self, Color("#7d4a20") if on else FrontPlate.LEATHER, FrontPlate.LEATHER_HOT, FrontPlate.LEATHER_DEEP,
			FrontPlate.Rim.GOLD if on else FrontPlate.Rim.IRON, FrontPlate.Rim.GOLD, 46.0)
		if on:
			add_theme_color_override("font_color", FrontArt.GOLD_BRIGHT)
		else:
			remove_theme_color_override("font_color")
		queue_redraw()
	func _draw() -> void:
		if mark == "":
			return
		var lit := (is_hovered() or has_focus() or open) and not disabled
		var c := Vector2(mark_r + 12.0, size.y * 0.5 + (1.0 if button_pressed else 0.0))
		var rim := FrontArt.GOLD if lit else FrontPlate.BRONZE.darkened(0.5 if disabled else 0.1)
		if open:
			FrontArt.badge(self, mark, c, mark_r, rim, Color("#fff6d8"), Color("#c07a1c"))
		else:
			FrontArt.badge(self, mark, c, mark_r, rim, FrontArt.GOLD_BRIGHT if lit else FrontArt.PAPER_WARM.darkened(0.45 if disabled else 0.0))
		if note != "":
			FrontArt.text(self, FrontArt.title_font(), Vector2(size.x - 138.0, size.y * 0.5 + 5.0), note, HORIZONTAL_ALIGNMENT_RIGHT, 120, 13, FrontArt.GOLD_BRIGHT, 4)

## A table found on the LAN: its host, its seats and who sits there, its address.
class TableButton extends IconButton:
	var seats := 2
	var players := 1
	var kind := ""
	var address := ""
	func _draw() -> void:
		super()
		var mid := size.y * 0.5
		var x := size.x * 0.44
		for i in range(seats):
			FrontPlate.medal(self, Vector2(x + i * 19.0, mid), 7.5, Color("#e0a52c") if i < players else Color("#1c1210"), Color.WHITE if i < players else Color(0.55, 0.5, 0.45))
		var w := size.x * 0.32
		FrontArt.text(self, FrontArt.title_font(), Vector2(size.x - w - 18.0, mid - 3), kind, HORIZONTAL_ALIGNMENT_RIGHT, w, 15, FrontArt.GOLD_BRIGHT, 4)
		draw_string(FrontArt.body_font(), Vector2(size.x - w - 18.0, mid + 15), address, HORIZONTAL_ALIGNMENT_RIGHT, w, 13, FrontArt.PAPER_WARM)

## The picker of the custom game page, in gold; with the crest of the deck it shows.
class GoldStepper extends Stepper:
	var crests := false
	func _draw() -> void:
		var lit := has_focus() or is_hovered()
		var mid := size.y * 0.5
		for side: float in [-1.0, 1.0]:
			var x := 18.0 if side < 0.0 else size.x - 18.0
			var tip := PackedVector2Array([Vector2(x - side * 4.0, mid - 7), Vector2(x + side * 4.0, mid), Vector2(x - side * 4.0, mid + 7)])
			draw_polyline(tip, Color(0.04, 0.02, 0.02, 0.8), 6.0, true)
			draw_polyline(tip, FrontArt.GOLD_BRIGHT if lit else FrontArt.GOLD.darkened(0.15), 2.8, true)
		if crests:
			var w := get_theme_font("font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, get_theme_font_size("font_size")).x
			FrontPlate.crest(self, index, Vector2(size.x * 0.5 - w * 0.5 - 24.0, mid), 15.0)

## The table a custom game opens: my crest, and every rival across from their opponent.
class TablePreview extends Control:
	func _process(_delta: float) -> void:
		if is_visible_in_tree():
			queue_redraw()
	func _draw() -> void:
		var pairs := FrontConfig.seats / 2
		FrontPlate.plate(self, Rect2(Vector2.ZERO, size), FrontPlate.LEATHER.darkened(0.25), FrontPlate.Rim.STUDS)
		var c := size * 0.5
		draw_texture_rect(FrontArt.fx("glow"), Rect2(c - Vector2(c.x, c.x), Vector2.ONE * size.x), false, Color(FrontCards.faction_light(FrontConfig.deck), 0.16))
		var pitch := minf(80.0, (size.x - 36.0) / pairs)
		var r := minf(33.0, pitch * 0.42)
		var dy := size.y * 0.27
		for i in range(pairs):
			var x := c.x + (i - (pairs - 1) * 0.5) * pitch
			draw_line(Vector2(x, c.y - dy + r), Vector2(x, c.y + dy - r), Color(0.04, 0.02, 0.01, 0.55), 5.0, true)
			draw_line(Vector2(x, c.y - dy + r), Vector2(x, c.y + dy - r), FrontArt.GOLD_DARK, 1.5, true)
			FrontArt.icon(self, "blades", Vector2(x, c.y), r * 0.62, FrontArt.GOLD_BRIGHT if i == 0 else FrontArt.PAPER_WARM)
			_unknown(Vector2(x, c.y - dy), r)
			if i > 0:
				_unknown(Vector2(x, c.y + dy), r)
				continue
			var me := Vector2(x, c.y + dy)
			draw_texture_rect(FrontArt.fx("glow"), Rect2(me - Vector2.ONE * r * 2.2, Vector2.ONE * r * 4.4), false, Color(1.0, 0.78, 0.32, 0.6))
			FrontPlate.crest(self, FrontConfig.deck, me, r * 1.12)
	func _unknown(at: Vector2, r: float) -> void:
		FrontPlate.medal(self, at, r, Color("#43302a"), Color(0.72, 0.66, 0.6))
		FrontArt.text(self, FrontArt.title_font(), at + Vector2(-r, r * 0.36), "?", HORIZONTAL_ALIGNMENT_CENTER, r * 2.0, int(r), FrontArt.PAPER_WARM, 4)

## No table found yet: a call going out into the dark.
class QuietList extends Control:
	var _t := 0.0
	func _process(delta: float) -> void:
		if is_visible_in_tree():
			_t += delta
			queue_redraw()
	func _draw() -> void:
		FrontPlate.plate(self, Rect2(Vector2.ZERO, size), FrontPlate.DARK, FrontPlate.Rim.IRON, FrontPlate.BRONZE.darkened(0.3))
		var c := Vector2(size.x * 0.5, size.y * 0.42)
		for i in range(3):
			var u := fposmod(_t * 0.28 + i / 3.0, 1.0)
			draw_arc(c, 30.0 + u * 44.0, 0.0, TAU, 64, Color(FrontArt.GOLD, 0.5 * (1.0 - u) * minf(1.0, u * 6.0)), 1.8, true)
		FrontArt.badge(self, "echo", c, 28.0, FrontPlate.BRONZE, FrontArt.PAPER_WARM)
		FrontArt.text(self, FrontArt.title_font(), Vector2(0, size.y - 30.0), "No Frontline tables found on LAN yet.", HORIZONTAL_ALIGNMENT_CENTER, size.x, 16, FrontArt.PAPER_WARM, 4)

## One faction's deck: its crest, its enamel, and its emblem pressed into the leather.
class DeckButton extends Button:
	var faction := 0
	var _mark := Control.new()
	func _init() -> void:
		_mark.clip_contents = true
		_mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_mark.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 4)
		_mark.draw.connect(_draw_mark)
		add_child(_mark)
		# The words are drawn below, in two sizes.
		for st in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color", "font_outline_color"]:
			add_theme_color_override(st, Color.TRANSPARENT)
	func sync() -> void:
		var col := FrontCards.faction_color(faction)
		var on := faction == FrontConfig.deck
		FrontPlate.button_styles(self, _enamel(col, 0.82 if on else 0.36), _enamel(col, 0.92 if on else 0.60), _enamel(col, 0.30),
			FrontPlate.Rim.STUDS if on else FrontPlate.Rim.IRON, FrontPlate.Rim.STUDS if on else FrontPlate.Rim.GOLD, 78.0)
		if on:
			(get_theme_stylebox("normal") as FrontPlate).halo = Color(1.0, 0.80, 0.36, 0.95)
			(get_theme_stylebox("hover") as FrontPlate).halo = Color(1.0, 0.80, 0.36, 0.95)
		queue_redraw()
	static func _enamel(c: Color, k: float) -> Color:
		return Color(c.r * k, c.g * k, c.b * k)
	func _draw() -> void:
		_mark.queue_redraw()  # hover and focus change the crest too
	func _draw_mark() -> void:
		var on := faction == FrontConfig.deck
		var lit := 1.0 if on else (0.85 if is_hovered() or has_focus() else 0.55)
		var s := _mark.size
		var mid := s.y * 0.5
		var seal := Vector2(s.x - 30.0, mid - 12.0)  # clear of the long line below
		if on:
			_mark.draw_texture_rect(FrontArt.fx("glow"), Rect2(seal - Vector2.ONE * 44, Vector2.ONE * 88), false, Color(1.0, 0.78, 0.32, 0.45))
			FrontArt.emblem(_mark, faction, seal, 18.0, Color(1.0, 0.80, 0.36, 0.9))
		else:
			FrontArt.emblem(_mark, faction, seal + Vector2.ONE, 18.0, Color(FrontCards.faction_light(faction), 0.16))
			FrontArt.emblem(_mark, faction, seal, 18.0, Color(0.02, 0.01, 0.01, 0.55))
		FrontPlate.crest(_mark, faction, Vector2(41, mid), 28.0, lit)
		var f := FrontArt.title_font()
		var w := s.x - 80.0 - 10.0
		FrontArt.text(_mark, f, Vector2(80, mid - 3), str(FrontCards.FACTION_NAMES[faction]), HORIZONTAL_ALIGNMENT_LEFT, w, 22,
			FrontArt.GOLD_BRIGHT if on else FrontArt.PAPER_WARM, 5)
		var sub := str(FrontCards.FACTION_SUBS[faction])
		FrontArt.text(_mark, f, Vector2(80, mid + 19), sub, HORIZONTAL_ALIGNMENT_LEFT, w, FrontArt.fit_size(f, sub, w - 4, 15),
			FrontArt.PAPER if on else Color("#d8c9ab"), 4)

## A section's name with a gold rule running out to the right.
class Heading extends Label:
	func _draw() -> void:
		var x := get_theme_font("font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, get_theme_font_size("font_size")).x + 16.0
		if x < size.x - 30.0:
			FrontPlate.rule(self, Vector2(x, size.y * 0.54), Vector2(size.x, size.y * 0.54))

var _pages := {}
var _page := "home"
var _play: Button
var _campaign: IconButton
var _lesson: IconButton
var _status: Label
var _cancel: Button
var _deck_btns: Array[DeckButton] = []
var _showcase: DeckShowcase
var _lan_list: VBoxContainer
var _lan_quiet: QuietList
var _connect: Button
var _deck_step: GoldStepper
var _nav := {}
var _address_edit: LineEdit
var _port_edit: LineEdit
var _run_go: Button
var _run_drop: Button
var _war_go: Button
var _war_steam: Button
var _war_drop: Button
var _war_note: Label
var _busy := false
var _elapsed := 0.0

func _process(delta: float) -> void:
	_elapsed += delta
	if Settings.quit_after > 0.0 and _elapsed >= Settings.quit_after:
		get_tree().quit()

func _ready() -> void:
	FrontConfig.quick = false
	FrontConfig.quick_match = false
	Settings.last_game = "frontline"
	FrontConfig.ensure()
	var from_run := FrontConfig.conquest
	FrontConfig.conquest = false
	var from_lesson := FrontConfig.lesson and not Settings.auto_host  # --front-lesson comes this way too
	if from_lesson:
		FrontConfig.lesson = false
	var from_war := FrontConfig.warband and not Settings.auto_host  # --front-war comes this way too
	if from_war:
		FrontConfig.warband = false
	FrontConfig.act_best = maxi(FrontConfig.act_best, FrontConfig.war.act if FrontConfig.war_going() else -1)
	theme = FrontPlate.make_theme()
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if Pad.using_pad else Input.MOUSE_MODE_VISIBLE
	Audio.play_music("front_menu_loop")
	_build()
	Net.session_started.connect(_go_to_game)
	Net.joined.connect(_go_to_game)
	Net.session_ended.connect(_on_session_ended)
	Lan.games_changed.connect(_sync_games)
	if not Settings.auto_host and Settings.auto_join == "":
		Lan.listen(true)
	_sync_games()
	if Settings.menu_notice != "":
		_set_status(Settings.menu_notice, UiTheme.ACCENT)
		Settings.menu_notice = ""
	elif Party.active():
		_set_status("Party of %d: pick your deck, then QUICK GAME starts Frontline for everyone." % Party.get_party().roster.size(), FrontArt.GOLD)
	if from_run:
		_back_from_duels()
	elif from_war:
		_back_from_war()
	elif from_lesson:
		if FrontConfig.lesson_done:
			_set_status("You know the basics! Pick a deck and try a QUICK GAME.", FrontArt.GOLD)
	elif FrontConfig.war_lost:
		_set_status("The saved campaign could not be read. A new one can begin.", UiTheme.ACCENT)
	FrontConfig.war_lost = false
	_open_page("duels" if from_run else "campaign" if from_war else (Settings.menu_page if Settings.menu_page in PAGES else FrontConfig.page))
	(_run_go if from_run else _war_go if from_war else (_play if FrontConfig.lesson_done else _lesson) if from_lesson else _campaign as Button).grab_focus.call_deferred()
	if Settings.auto_host:
		Settings.auto_host = false
		_host_lan.call_deferred()
	elif Settings.auto_join != "":
		var addr := Settings.auto_join
		Settings.auto_join = ""
		_join_address.call_deferred(addr, Settings.port)
	elif Settings.quick_play:
		Settings.quick_play = false
		_quick_game.call_deferred()

func _exit_tree() -> void:
	FrontPlate.clear()
	Lan.listen(false)
	FrontConfig.save()
	Settings.save()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if _page != "home":
			_open_page("home")
		else:
			_back_to_hub()
		get_viewport().set_input_as_handled()

# --- UI Building -------------------------------------------------------------------------

func _build() -> void:
	FrontFaces.bake(self)
	var bg := WarBg.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 98 if side in ["left", "right"] else 90)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(margin)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 32)
	margin.add_child(row)
	row.add_child(_build_left())

	var host := Control.new()
	host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_child(host)

	_pages.home = _build_home()
	_pages.campaign = _build_campaign()
	_pages.duels = _build_duels()
	_pages.custom = _build_custom()
	_pages.join = _build_join()
	_pages.howto = _build_howto()
	for k: String in PAGES:
		var p: Control = _pages[k]
		host.add_child(p)
		p.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		p.visible = false

func _build_left() -> Control:
	var col := VBoxContainer.new()
	col.custom_minimum_size.x = 352
	col.add_theme_constant_override("separation", 8)

	var title := UiTheme.label("FRONTLINE", 56, FrontArt.GOLD, 10)
	title.add_theme_constant_override("line_spacing", 0)
	var struck := ShaderMaterial.new()
	struck.shader = preload("res://assets/shaders/front_title.gdshader")
	struck.set_shader_parameter("top", 18.0)
	struck.set_shader_parameter("bottom", 58.0)
	title.material = struck
	title.position = Vector2(0, -8)
	var over := Control.new()  # the letters need less room than their line
	over.custom_minimum_size.y = 58
	over.add_child(title)
	col.add_child(over)
	col.add_child(UiTheme.label("Fantasy Card Battles · 1–8 Players", 15, Color("#e8d9be"), 4))

	var sp0 := Control.new()
	sp0.custom_minimum_size.y = 8
	col.add_child(sp0)

	_campaign = IconButton.new()
	_campaign.main = true
	_big(_campaign, "CAMPAIGN", "map", 80, 27, 23.0)
	_campaign.pressed.connect(func() -> void:
		FrontSound.play("page")
		_open_page("campaign")
		_war_go.grab_focus())
	_nav.campaign = _campaign
	col.add_child(_campaign)

	var play := IconButton.new()
	_play = play
	_big(play, "QUICK GAME", "blades", 56, 20, 17.0)
	FrontPlate.button_styles(play, Color("#7d4a20"), FrontPlate.LEATHER_HOT, FrontPlate.LEATHER_DEEP, FrontPlate.Rim.GOLD, FrontPlate.Rim.GOLD, 58.0)
	play.note = SkillLadder.label(FrontConfig.LADDER_ID)
	play.pressed.connect(func() -> void:
		FrontSound.play("confirm")
		_quick_game())
	col.add_child(play)

	_lesson = _btn("TUTORIAL", _play_lesson, 0, "book")
	_lesson.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_lesson.add_theme_font_size_override("font_size", 14)
	_lesson.note = "" if FrontConfig.lesson_done else "START HERE"
	col.add_child(_lesson)

	var more := GridContainer.new()
	more.columns = 2
	more.add_theme_constant_override("h_separation", 6)
	more.add_theme_constant_override("v_separation", 8)
	for b: Button in [_nav_btn("CLASSIC DUELS", "duels", "sword"), _nav_btn("CUSTOM GAME", "custom", "scales"),
			_nav_btn("JOIN GAME", "join", "flag"), _nav_btn("HOW TO PLAY", "howto", "eye")]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 14)
		more.add_child(b)
	col.add_child(more)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(spacer)

	var status_row := HBoxContainer.new()
	_status = UiTheme.label("", 14, Color("#e8d9be"), 4)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_row.add_child(_status)
	_cancel = _btn("Cancel", _cancel_session, 92)
	_cancel.visible = false
	status_row.add_child(_cancel)
	col.add_child(status_row)

	col.add_child(_btn("◂  ALL GAMES", _back_to_hub, 0))
	return col

func _big(b: IconButton, label: String, mark: String, h: float, px: int, r: float) -> void:
	b.text = label
	b.mark = mark
	b.mark_r = r
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(0, h)
	b.add_theme_font_size_override("font_size", px)
	b.add_theme_constant_override("outline_size", 6)
	b.add_theme_color_override("font_color", FrontArt.PAPER)
	FrontPlate.button_styles(b, FrontPlate.BURNISHED, FrontPlate.BURNISHED.lightened(0.16), FrontPlate.BURNISHED.darkened(0.4),
		FrontPlate.Rim.STUDS, FrontPlate.Rim.STUDS, r * 2.0 + 22.0)

func _build_home() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)

	box.add_child(_heading("CHOOSE YOUR FACTION DECK"))

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	box.add_child(grid)

	_deck_btns.clear()
	for f in range(4):
		var b := DeckButton.new()
		b.faction = f
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(220, 82)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.text = "%s\n%s" % [FrontCards.FACTION_NAMES[f], FrontCards.FACTION_SUBS[f]]
		b.add_theme_font_size_override("font_size", 15)
		b.pressed.connect(func() -> void:
			FrontConfig.deck = f
			FrontConfig.save()
			FrontSound.play(FrontSound.LANDS[f])
			_refresh_deck_buttons())
		grid.add_child(b)
		_deck_btns.append(b)

	box.add_child(_heading("SIGNATURE CARDS IN THIS DECK", 14, FrontArt.PAPER_WARM))

	_showcase = DeckShowcase.new()
	_showcase.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_showcase.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_showcase.custom_minimum_size = Vector2(0, 224)
	box.add_child(_showcase)
	_refresh_deck_buttons()

	var rec := UiTheme.label("Record: %d match wins · %d round crowns  ·  3 rounds against a random rival" % [FrontConfig.matches_won, FrontConfig.rounds_won],
		14, FrontArt.PAPER_WARM, 4)
	box.add_child(rec)
	return box

func _refresh_deck_buttons() -> void:
	for b in _deck_btns:
		b.sync()
	if _showcase != null:
		_showcase.faction = FrontConfig.deck
		_showcase.queue_redraw()

## The mark and the name of a setting; its control goes to the right.
func _setting(mark: String, label: String) -> HBoxContainer:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", 12)
	r.add_child(_medallion(mark, 15.0))
	var l := UiTheme.label(label, 17, FrontArt.PAPER)
	l.custom_minimum_size.x = 104
	r.add_child(l)
	return r

func _medallion(mark: String, r: float) -> Control:
	var m := Control.new()
	m.custom_minimum_size.x = r * 2.0
	m.draw.connect(func() -> void: FrontArt.badge(m, mark, m.size * 0.5, r, FrontArt.GOLD, FrontArt.GOLD_BRIGHT))
	return m

func _stepper_row(mark: String, label: String, opts: Array, current: int, cb: Callable) -> HBoxContainer:
	var r := _setting(mark, label)
	var st := GoldStepper.new()
	st.setup(opts, current, 240.0)
	st.changed.connect(cb)
	r.add_child(st)
	return r

func _build_duels() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	box.add_child(_heading("CLASSIC DUELS"))
	var ladder := FrontLadder.new()
	ladder.custom_minimum_size.y = FrontRun.RIVALS.size() * (FrontLadder.ROW + 6.0) + 28.0
	box.add_child(ladder)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	_run_go = _btn("", _play_duels, 330)
	_burnish(_run_go)
	actions.add_child(_run_go)
	_run_drop = _btn("", _drop_run, 170)
	actions.add_child(_run_drop)
	box.add_child(actions)
	_sync_run()
	return box

func _sync_run() -> void:
	var run := FrontConfig.run
	_run_drop.visible = run != null
	_ask_drop(_run_drop, false)
	_run_go.text = "CONTINUE: DUEL %d" % (run.at + 1) if run != null else "START WITH THE %s DECK" % FrontCards.faction_name(FrontConfig.deck)

func _play_duels() -> void:
	if _busy:
		return
	if Party.active():
		_set_status("Classic Duels are for one player. With friends, choose CAMPAIGN.", UiTheme.ACCENT)
		return
	if FrontConfig.run == null:
		FrontConfig.run = FrontRun.start(FrontConfig.deck)
	FrontConfig.conquest = true
	_host_lan()
	if not _busy:
		FrontConfig.conquest = false  # no port: still here

func _play_lesson() -> void:
	if _busy:
		return
	if Party.active():
		_set_status("The tutorial is for one player. Leave the party to play it.", UiTheme.ACCENT)
		return
	FrontConfig.lesson = true
	_host_lan()
	if not _busy:
		FrontConfig.lesson = false  # no port: still here

## The first click asks, the second gives up.
func _drop_run() -> void:
	if not _sure(_run_drop):
		return
	FrontConfig.run = null
	FrontConfig.save()
	_sync_run()
	_run_go.grab_focus()

const DROP := "GIVE UP"
const DROP_SURE := "REALLY GIVE UP?"

func _sure(b: Button) -> bool:
	if b.text == DROP:
		_ask_drop(b, true)
		return false
	return true

## Turns red while it waits for the second click.
func _ask_drop(b: Button, sure: bool) -> void:
	b.text = DROP_SURE if sure else DROP
	var tint := Color("#7a2416") if sure else FrontPlate.LEATHER
	FrontPlate.button_styles(b, tint, Color("#a03320") if sure else FrontPlate.LEATHER_HOT, FrontPlate.LEATHER_DEEP,
		FrontPlate.Rim.GOLD if sure else FrontPlate.Rim.IRON, FrontPlate.Rim.GOLD, 16.0)

func _back_from_duels() -> void:
	var run := FrontConfig.run
	if run == null or not run.over:
		return
	if run.is_won():
		_set_status("You won all six Classic Duels! Won so far: %d." % FrontConfig.conquests_won, FrontArt.GOLD)
	else:
		_set_status("The run ended at %s. A new one is waiting." % FrontRun.full_name(run.rival()), UiTheme.ACCENT)
	FrontConfig.run = null
	_sync_run()

# --- The campaign ----------------------------------------------------------------------------

func _build_campaign() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	box.add_child(FrontSaga.new())
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	_war_go = _btn("", _play_war.bind(false), 300)
	_burnish(_war_go)
	actions.add_child(_war_go)
	_war_steam = _btn("HOST ON STEAM", _play_war.bind(true), 178)
	actions.add_child(_war_steam)
	_war_drop = _btn("", _drop_war, 184)
	actions.add_child(_war_drop)
	box.add_child(actions)
	_war_note = UiTheme.label("", 14, FrontArt.PAPER, 4)
	_war_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_war_note)
	_sync_war()
	return box

func _sync_war() -> void:
	var going := FrontConfig.war_going()
	var party := Party.active()
	_war_go.text = ("CONTINUE THE WAR" if going else "BEGIN THE WAR") + (" TOGETHER" if party else "")
	_war_steam.visible = not party
	_war_drop.visible = going
	_ask_drop(_war_drop, false)
	_campaign.note = "ACT %s" % FrontSaga.NUMERALS[FrontConfig.war.act] if going else "1-4 HEROES"
	_campaign.queue_redraw()
	var notes: Array[String] = []
	if FrontConfig.wars_won > 0:
		notes.append("Wars won: %d%s." % [FrontConfig.wars_won, "" if FrontConfig.war_best < 0 else ", the hardest on %s" % FrontWar.GRADES[FrontConfig.war_best]])
	elif FrontConfig.act_best > 0:
		notes.append("Furthest so far: Act %s." % FrontSaga.NUMERALS[FrontConfig.act_best])
	notes.append("The whole party marches with you." if party else "Friends can join your warcamp from JOIN GAME.")
	_war_note.text = "  ".join(notes)

func _play_war(steam: bool) -> void:
	if _busy:
		return
	if Party.active() and Party.get_party().roster.size() > FrontWar.MAX_HEROES:
		_set_status("A warband has room for %d heroes, and your party is bigger." % FrontWar.MAX_HEROES, UiTheme.ACCENT)
		return
	FrontConfig.warband = true
	if steam:
		_host_steam()
	else:
		_host_lan()
	if not _busy:
		FrontConfig.warband = false  # no port or no Steam: still here

func _drop_war() -> void:
	if not _sure(_war_drop):
		return
	FrontConfig.war = null
	FrontConfig.save()
	_sync_war()
	_war_go.grab_focus()

func _back_from_war() -> void:
	var war := FrontConfig.war
	if FrontConfig.war_going():
		if _status.text == "":
			_set_status("Your war is saved. Come back any time.", FrontArt.GOLD)
	elif war != null and war.over:
		if war.is_won():
			_set_status("The Hollow King has fallen, and the crown is yours! Wars won: %d." % FrontConfig.wars_won, FrontArt.GOLD)
		else:
			_set_status("The war was lost in Act %s, after %d %s won. A new one can begin." % [FrontSaga.NUMERALS[war.act], war.at,
				"battle" if war.at == 1 else "battles"], UiTheme.ACCENT)
		FrontConfig.war = null
		_sync_war()

func _build_custom() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	box.add_child(_heading("CUSTOM TABLE"))
	var panel := PanelContainer.new()
	box.add_child(panel)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 12)
	var halves := HBoxContainer.new()
	halves.add_theme_constant_override("separation", 20)
	panel.add_child(halves)
	halves.add_child(rows)
	var preview := TablePreview.new()
	preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	halves.add_child(preview)

	rows.add_child(_stepper_row("merge", "Seats", ["2", "4", "6", "8"], FrontConfig.seats / 2 - 1,
		func(i: int) -> void: FrontConfig.seats = i * 2 + 2))
	var deck_row := _stepper_row("cards", "Your Deck", FrontCards.FACTION_NAMES, FrontConfig.deck,
		func(i: int) -> void:
			FrontConfig.deck = i
			_refresh_deck_buttons())
	_deck_step = deck_row.get_child(2)
	_deck_step.crests = true
	rows.add_child(deck_row)
	rows.add_child(_stepper_row("skull", "Bot Skill", SKILLS, FrontConfig.skill,
		func(i: int) -> void: FrontConfig.skill = i))
	rows.add_child(_stepper_row("hourglass", "Turn Timer", FrontConfig.PACE_NAMES, FrontConfig.pace,
		func(i: int) -> void: FrontConfig.pace = i))

	var port_row := _setting("echo", "LAN Port")
	_port_edit = LineEdit.new()
	_port_edit.text = str(Settings.port)
	_port_edit.custom_minimum_size = Vector2(120, 40)
	port_row.add_child(_port_edit)
	rows.add_child(port_row)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	var host := _btn("HOST LAN", _host_lan, 190)
	_burnish(host)
	actions.add_child(host)
	actions.add_child(_btn("HOST STEAM LOBBY", _host_steam, 190))
	box.add_child(actions)
	return box

func _build_join() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	box.add_child(_heading("JOIN A FRONTLINE TABLE"))

	var ip_row := HBoxContainer.new()
	ip_row.add_theme_constant_override("separation", 8)
	ip_row.add_child(_medallion("target", 17.0))
	_address_edit = LineEdit.new()
	_address_edit.placeholder_text = "127.0.0.1"
	_address_edit.text = Settings.last_address
	_address_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ip_row.add_child(_address_edit)
	_connect = _btn("CONNECT", func() -> void:
		var a := _address_edit.text.strip_edges()
		if a == "":
			a = "127.0.0.1"
		Settings.last_address = a
		_join_address(a, Settings.port), 130)
	_burnish(_connect)
	ip_row.add_child(_connect)
	box.add_child(ip_row)

	box.add_child(_heading("Tables on your LAN:", 16, FrontArt.PAPER_WARM))
	_lan_list = VBoxContainer.new()
	_lan_list.add_theme_constant_override("separation", 8)
	box.add_child(_lan_list)
	_lan_quiet = QuietList.new()
	_lan_quiet.custom_minimum_size.y = 230
	box.add_child(_lan_quiet)
	# The text field keeps left and right for its cursor, so the way to CONNECT is down.
	_address_edit.focus_neighbor_bottom = _address_edit.get_path_to(_connect)
	_connect.focus_neighbor_top = _connect.get_path_to(_address_edit)
	return box

func _build_howto() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 12)
	box.add_child(tabs)
	var sheets: Array[Control] = [HowToCanvas.new(), HowToCampaign.new()]
	var show := func(i: int) -> void:
		for k in range(sheets.size()):
			sheets[k].visible = k == i
			(tabs.get_child(k) as IconButton).light(k == i)
	for i in range(sheets.size()):
		var b := _btn(["THE DUEL", "THE CAMPAIGN"][i], show.bind(i), 0, ["blades", "map"][i])
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 40
		tabs.add_child(b)
		sheets[i].size_flags_vertical = Control.SIZE_EXPAND_FILL
		box.add_child(sheets[i])
	show.call(0)
	return box

func _heading(text: String, px := 23, col := FrontArt.GOLD) -> Heading:
	var h := Heading.new()
	h.text = text
	h.add_theme_font_size_override("font_size", px)
	h.add_theme_color_override("font_color", col)
	h.add_theme_constant_override("outline_size", 6)
	return h

func _nav_btn(label: String, key: String, mark := "") -> Button:
	var b := _btn(label, func() -> void: _open_page(key), 0, mark)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_nav[key] = b
	return b

func _btn(label: String, cb: Callable, min_w: int, mark := "") -> Button:
	var b := IconButton.new()
	b.text = label
	b.mark = mark
	b.custom_minimum_size = Vector2(min_w, 46)
	if mark != "":
		FrontPlate.button_styles(b, FrontPlate.LEATHER, FrontPlate.LEATHER_HOT, FrontPlate.LEATHER_DEEP, FrontPlate.Rim.IRON, FrontPlate.Rim.GOLD, 46.0)
	b.pressed.connect(func() -> void:
		FrontSound.play("tick", 3.0)
		cb.call())
	return b

## The one button a page is about.
func _burnish(b: Button) -> void:
	FrontPlate.button_styles(b, FrontPlate.BURNISHED, FrontPlate.BURNISHED.lightened(0.16), FrontPlate.BURNISHED.darkened(0.4),
		FrontPlate.Rim.GOLD, FrontPlate.Rim.GOLD, 16.0)
	b.add_theme_color_override("font_color", FrontArt.PAPER)

func _open_page(key: String) -> void:
	_page = key
	FrontConfig.page = key
	for k: String in PAGES:
		(_pages[k] as Control).visible = (k == key)
		if _nav.has(k):
			(_nav[k] as IconButton).light(k == key)
	if key == "duels":
		_sync_run()
	elif key == "campaign":
		_sync_war()
	elif key == "custom":
		_deck_step.set_index(FrontConfig.deck)

# --- Session actions ---------------------------------------------------------------------

func _quick_game() -> void:
	if _busy:
		return
	FrontConfig.page = "home"
	FrontConfig.quick = not Party.active()
	FrontConfig.quick_match = true
	FrontConfig.save()
	_host_lan()

func _host_lan() -> void:
	if _busy:
		return
	_busy = true
	var port := _port_edit.text.to_int() if _port_edit != null and _port_edit.text.is_valid_int() else Settings.port
	if port <= 0:
		port = Settings.port
	Settings.port = port
	FrontConfig.save()
	if Net.host_lan(port) != OK:
		_busy = false
		_set_status("Could not open port %d." % port, FrontArt.DMG_COL)

func _host_steam() -> void:
	if _busy:
		return
	_busy = true
	FrontConfig.save()
	if Net.host_steam() != OK:
		_busy = false
		_set_status("Could not open Steam lobby.", FrontArt.DMG_COL)

func _join_address(addr: String, port: int) -> void:
	if _busy:
		return
	_busy = true
	_cancel.visible = true
	_set_status("Connecting to %s:%d…" % [addr, port], FrontArt.ENERGY_LIGHT)
	if Net.join_lan(addr, port) != OK:
		_busy = false
		_cancel.visible = false
		_set_status("Connection failed.", FrontArt.DMG_COL)

func _cancel_session() -> void:
	if Net.active() and not Party.active():
		Net.leave()
	_busy = false
	_cancel.visible = false
	_set_status("", UiTheme.MUTED)

func _sync_games() -> void:
	if _lan_list == null:
		return
	var held := ""  # the table in focus keeps it
	for ch in _lan_list.get_children():
		if (ch as Control).has_focus():
			held = (ch as TableButton).address
		_lan_list.remove_child(ch)
		ch.queue_free()
	for g: Dictionary in Lan.games.values():
		if str(g.get("mode", "")) != "frontline":
			continue
		var b := TableButton.new()
		b.text = str(g.get("name", "Table"))
		b.kind = str(g.get("map", ""))
		b.address = "%s:%d" % [str(g.address), int(g.port)]
		var coop := not b.kind.left(1).is_valid_int()
		b.mark = "shield" if coop else "crown"
		b.mark_r = 17.0
		b.seats = clampi(FrontWar.MAX_HEROES if coop else b.kind.to_int(), 2, 8)
		b.players = int(g.get("players", 1))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size.y = 56
		FrontPlate.button_styles(b, FrontPlate.LEATHER, FrontPlate.LEATHER_HOT, FrontPlate.LEATHER_DEEP, FrontPlate.Rim.IRON, FrontPlate.Rim.GOLD, 60.0)
		b.pressed.connect(func() -> void:
			FrontSound.play("tick", 3.0)
			_join_address(str(g.address), int(g.port)))
		_lan_list.add_child(b)
		if b.address == held:
			b.grab_focus()
	_lan_quiet.visible = _lan_list.get_child_count() == 0

func _go_to_game() -> void:
	get_tree().change_scene_to_file(TABLE)

func _on_session_ended(reason: String) -> void:
	_busy = false
	_cancel.visible = false
	_set_status(reason, FrontArt.DMG_COL)

func _set_status(text: String, col: Color) -> void:
	if _status != null:
		_status.text = text
		_status.add_theme_color_override("font_color", col)

func _back_to_hub() -> void:
	FrontConfig.page = "home"
	get_tree().change_scene_to_file(Games.START)
