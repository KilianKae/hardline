extends Control
## Frontline's tavern title screen (scenes/frontline_menu.tscn):
## QUICK GAME (three rounds against one random rival), 4-faction deck picker with live 4-card
## parchment showcase, CONQUEST (six duels in a row, solo),
## CUSTOM GAME (2, 4, 6 or 8 seats, in duels), JOIN GAME, and visual HOW TO PLAY.

const TABLE := "res://scenes/frontline.tscn"
const Stepper = preload("res://scripts/ui/stepper.gd")
const PAGES := ["home", "conquest", "warband", "custom", "join", "howto"]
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
		FrontArt.draw_round_rect(self, Rect2(Vector2.ZERO, s), Color(0.03, 0.02, 0.02, 0.66), 12, Color(0.95, 0.82, 0.48, 0.42), 1.6)
		var cards: Array = SHOWCASE[clampi(faction, 0, 3)]
		var sc := clampf((s.y - 28.0) / FrontArt.CARD_H, 0.72, 1.05)
		var cw := FrontArt.CARD_W * sc
		var gap := minf(20.0, (s.x - 32.0 - cw * 4.0) / 3.0)
		var total_w := cw * 4.0 + gap * 3.0
		var sx := (s.x - total_w) * 0.5 + cw * 0.5
		var cy := s.y * 0.52
		for i in range(cards.size()):
			var bob := sin(_t * 1.8 + float(i) * 0.9) * 3.0
			FrontArt.draw_card(self, int(cards[i]), Vector2(sx + float(i) * (cw + gap), cy + bob), sc, i == 3, true, i == 3)

class HowToCanvas extends Control:
	func _process(_delta: float) -> void:
		if is_visible_in_tree():
			queue_redraw()  # the card faces are painted a moment after opening
	func _draw() -> void:
		var s := size
		var font := UiTheme.bold_font()
		var reg := ThemeDB.fallback_font
		# Top card anatomy box
		var top_r := Rect2(0, 0, s.x, 224)
		FrontArt.draw_round_rect(self, top_r, Color(0.045, 0.035, 0.040, 0.90), 12, FrontArt.GOLD_DARK, 1.6)
		var c1 := Vector2(105, 112)
		FrontArt.draw_card(self, FrontCards.C_SHOTGUNNER, c1, 0.95, true, true, true)
		# Callouts beside card 1
		var cx := 196.0
		var cw := s.x - cx - 16.0
		draw_string(font, Vector2(cx, 34), "HOW A CARD WORKS", HORIZONTAL_ALIGNMENT_LEFT, cw, 16, FrontArt.GOLD)
		var notes := [
			[Color("#ff8a65"), "GEM (TOP LEFT) = POWER", "Adds directly to your round score. Highest total Power wins the round!"],
			[FrontArt.GOLD, "ONE CARD PER TURN", "Any card, any turn. Click it, then click a target if it needs one, or drag it there."],
			[FrontArt.ENERGY_LIGHT, "WORD UNDER THE NAME = WHAT IT DOES", "Strike damages enemy · Shield blocks 1st hit · Spy draws 2 · Keep stays next round."],
		]
		var ny := 62.0
		for item in notes:
			draw_circle(Vector2(cx + 6, ny - 4), 5.0, item[0])
			draw_string(font, Vector2(cx + 18, ny), item[1], HORIZONTAL_ALIGNMENT_LEFT, cw - 18, 12.5, FrontArt.PAPER)
			draw_string(reg, Vector2(cx + 18, ny + 17), item[2], HORIZONTAL_ALIGNMENT_LEFT, cw - 18, 11.5, FrontArt.PAPER_WARM)
			ny += 50.0

		# Bottom 3-step winning loop
		var bot_r := Rect2(0, 238, s.x, s.y - 238)
		FrontArt.draw_round_rect(self, bot_r, Color(0.045, 0.035, 0.040, 0.90), 12, FrontArt.GOLD_DARK, 1.6)
		draw_string(font, Vector2(18, 266), "HOW TO WIN", HORIZONTAL_ALIGNMENT_LEFT, s.x - 36, 15, FrontArt.GOLD)
		var steps := [
			"1. ONE HAND FOR 3 ROUNDS: 8 cards, then draw 1 and pick 1 before Rounds 2 & 3. One pick is a violet SPECIAL.",
			"2. PLAY 1 CARD OR PASS: Hover a card to see what it will do. In round 1 you may swap 2 cards [R].",
			"3. KNOW WHEN TO PASS: Ahead after your rival passed? Click WIN ROUND! [P] to take the Crown & save cards.",
			"4. FIRST TO 2 ROUNDS WINS. At a bigger table you duel a new rival each round: most rounds won wins.",
			"5. NO TIMER VS BOTS. Online, run out of time once and a card is played for you; twice and you pass.",
		]
		var sy := 294.0
		for st in steps:
			draw_string(reg, Vector2(18, sy), st, HORIZONTAL_ALIGNMENT_LEFT, s.x - 36, 12.5, FrontArt.PAPER)
			sy += 28.0

var _pages := {}
var _page := "home"
var _play: Button
var _status: Label
var _cancel: Button
var _heavy: Font
var _bold: Font
var _deck_btns: Array[Button] = []
var _showcase: DeckShowcase
var _lan_list: VBoxContainer
var _address_edit: LineEdit
var _port_edit: LineEdit
var _run_go: Button
var _run_drop: Button
var _war_go: Button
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
	var from_war := FrontConfig.warband and not Settings.auto_host
	if from_war:
		FrontConfig.warband = false
	theme = UiTheme.get_theme()
	_heavy = UiTheme.display_font()
	_bold = UiTheme.bold_font()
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
	_open_page("conquest" if from_run else "warband" if from_war else (Settings.menu_page if Settings.menu_page in PAGES else "home"))
	if from_run:
		if FrontConfig.run != null and FrontConfig.run.over:
			if FrontConfig.run.is_won():
				_set_status("You won the Conquest! Won so far: %d." % FrontConfig.conquests_won, FrontArt.GOLD)
			else:
				_set_status("The run ended at %s. A new one is waiting." % FrontRun.full_name(FrontConfig.run.rival()), UiTheme.ACCENT)
			FrontConfig.run = null
			_sync_run()
		_run_go.grab_focus.call_deferred()
	else:
		_play.grab_focus.call_deferred()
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
	_pages.conquest = _build_conquest()
	_pages.warband = _build_warband()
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

	var title := UiTheme.label("FRONTLINE", 44, FrontArt.GOLD)
	title.add_theme_font_override("font", _heavy)
	col.add_child(title)
	col.add_child(UiTheme.label("Fantasy Card Duel · 2–8 Players", 15, Color("#e8d9be")))

	var sp0 := Control.new()
	sp0.custom_minimum_size.y = 8
	col.add_child(sp0)

	_play = Button.new()
	_play.text = "QUICK GAME"
	_play.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_play.custom_minimum_size = Vector2(0, 76)
	_play.add_theme_font_override("font", _heavy)
	_play.add_theme_font_size_override("font_size", 26)
	for st in ["normal", "hover", "pressed", "focus"]:
		var bgc := Color("#6b3f16") if st == "normal" else (Color("#87511e") if st == "hover" else Color("#4f2d0e"))
		var sb := UiTheme.box(bgc, FrontArt.GOLD, 10, 3 if st == "focus" else 2, 10)
		sb.content_margin_left = 22
		_play.add_theme_stylebox_override(st, sb)
	_play.add_theme_color_override("font_color", FrontArt.PAPER)
	_play.pressed.connect(func() -> void:
		FrontSound.play("confirm")
		_quick_game())
	col.add_child(_play)

	var tag := UiTheme.label(SkillLadder.label(FrontConfig.LADDER_ID), 14, FrontArt.GOLD)
	tag.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	tag.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	tag.offset_right = -18
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_play.add_child(tag)

	var conquests := HBoxContainer.new()
	conquests.add_theme_constant_override("separation", 8)
	for b: Button in [_nav_btn("CONQUEST", "conquest"), _nav_btn("CO-OP CONQUEST", "warband")]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		conquests.add_child(b)
	col.add_child(conquests)
	col.add_child(_nav_btn("CUSTOM GAME", "custom"))
	col.add_child(_nav_btn("JOIN GAME", "join"))
	col.add_child(_nav_btn("HOW TO PLAY", "howto"))

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(spacer)

	var status_row := HBoxContainer.new()
	_status = UiTheme.label("", 14, Color("#e8d9be"))
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_row.add_child(_status)
	_cancel = _btn("Cancel", _cancel_session, 92)
	_cancel.visible = false
	status_row.add_child(_cancel)
	col.add_child(status_row)

	col.add_child(_btn("◂  ALL GAMES", _back_to_hub, 0))
	return col

func _build_home() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)

	var hdr := UiTheme.label("CHOOSE YOUR FACTION DECK", 22, FrontArt.GOLD)
	hdr.add_theme_font_override("font", _heavy)
	box.add_child(hdr)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	box.add_child(grid)

	_deck_btns.clear()
	for f in range(4):
		var b := Button.new()
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(220, 82)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.text = "%s\n%s" % [FrontCards.FACTION_NAMES[f], FrontCards.FACTION_SUBS[f]]
		b.add_theme_font_override("font", _bold)
		b.add_theme_font_size_override("font_size", 15)
		b.pressed.connect(func() -> void:
			FrontConfig.deck = f
			FrontConfig.save()
			FrontSound.play(FrontSound.LANDS[f])
			_refresh_deck_buttons())
		grid.add_child(b)
		_deck_btns.append(b)

	var sub := UiTheme.label("SIGNATURE CARDS IN THIS DECK", 13, FrontArt.PAPER_WARM)
	sub.add_theme_font_override("font", _bold)
	box.add_child(sub)

	_showcase = DeckShowcase.new()
	_showcase.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_showcase.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_showcase.custom_minimum_size = Vector2(0, 224)
	box.add_child(_showcase)
	_refresh_deck_buttons()

	var rec := UiTheme.label("Record: %d match wins · %d round crowns  ·  3 rounds against a random rival" % [FrontConfig.matches_won, FrontConfig.rounds_won],
		14, Color("#d4e6db"))
	box.add_child(rec)
	return box

func _refresh_deck_buttons() -> void:
	for f in range(_deck_btns.size()):
		var b := _deck_btns[f]
		var col: Color = FrontCards.FACTION_COLORS[f]
		var sel := f == FrontConfig.deck
		var sb := UiTheme.box(col.darkened(0.55 if sel else 0.78), FrontArt.GOLD if sel else col.darkened(0.15), 10, 3 if sel else 1, 12)
		b.add_theme_stylebox_override("normal", sb)
		b.add_theme_stylebox_override("hover", UiTheme.box(col.darkened(0.45), FrontArt.GOLD, 10, 2, 12))
		b.add_theme_stylebox_override("focus", UiTheme.box(col.darkened(0.50), FrontArt.GOLD, 10, 3, 12))
		b.add_theme_color_override("font_color", FrontArt.PAPER if sel else Color("#d8e3dc"))
	if _showcase != null:
		_showcase.faction = FrontConfig.deck
		_showcase.queue_redraw()

func _stepper_row(label: String, opts: Array, current: int, cb: Callable) -> HBoxContainer:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", 12)
	var l := UiTheme.label(label, 15, FrontArt.PAPER)
	l.custom_minimum_size.x = 140
	r.add_child(l)
	var st := Stepper.new()
	st.setup(opts, current, 260.0)
	st.changed.connect(cb)
	r.add_child(st)
	return r

func _build_conquest() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	var ladder := FrontLadder.new()
	ladder.custom_minimum_size.y = FrontRun.RIVALS.size() * (FrontLadder.ROW + 6.0) + 28.0
	box.add_child(ladder)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	_run_go = _btn("", _play_conquest, 330)
	actions.add_child(_run_go)
	_run_drop = _btn("GIVE UP RUN", _drop_run, 160)
	actions.add_child(_run_drop)
	box.add_child(actions)
	_sync_run()
	return box

func _sync_run() -> void:
	var run := FrontConfig.run
	_run_drop.visible = run != null
	_run_drop.text = "GIVE UP RUN"
	_run_go.text = "CONTINUE: DUEL %d" % (run.at + 1) if run != null else "START WITH THE %s DECK" % FrontCards.faction_name(FrontConfig.deck)

func _play_conquest() -> void:
	if _busy:
		return
	if Party.active():
		_set_status("This Conquest is for one player. With friends, choose CO-OP CONQUEST.", UiTheme.ACCENT)
		return
	if FrontConfig.run == null:
		FrontConfig.run = FrontRun.start(FrontConfig.deck)
	FrontConfig.conquest = true
	_host_lan()
	if not _busy:
		FrontConfig.conquest = false  # no port: still here

## The first click asks, the second gives up.
func _drop_run() -> void:
	if _run_drop.text == "GIVE UP RUN":
		_run_drop.text = "REALLY GIVE UP?"
		return
	FrontConfig.run = null
	FrontConfig.save()
	_sync_run()
	_run_go.grab_focus()

func _build_warband() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	var hdr := UiTheme.label("CO-OP CONQUEST", 22, FrontArt.GOLD)
	hdr.add_theme_font_override("font", _heavy)
	box.add_child(hdr)
	box.add_child(UiTheme.label("One to four heroes share one side of the table against the six Warlords.", 16, FrontArt.PAPER))
	for e: Array in [
		["ONE BOARD", "Every hero has their own deck and hand, but all your units stand and count together."],
		["PLAY TOGETHER", "You all play in the same turn, in any order. Then the Warlord answers."],
		["BREAK THEIR POWER", "Each Warlord gathers a power. Deal enough damage together to break it in time."],
		["CALL THE WARCRY", "Helping each other fills it. Any hero can spend it, and each faction's is different."],
		["CHOOSE THE ROAD", "After a win, take your own reward, then vote on the way ahead."],
		["EVERY HERO COUNTS", "The Warlords grow stronger with every hero. Bots can fill empty seats."],
	]:
		var row := PanelContainer.new()
		row.add_theme_stylebox_override("panel", UiTheme.box(Color(0.045, 0.035, 0.040, 0.88), FrontArt.GOLD_DARK, 9, 1, 8))
		var v := HBoxContainer.new()
		v.add_theme_constant_override("separation", 12)
		row.add_child(v)
		var t := UiTheme.label(e[0], 14, FrontArt.GOLD_BRIGHT)
		t.add_theme_font_override("font", _bold)
		t.custom_minimum_size.x = 172
		v.add_child(t)
		var l := UiTheme.label(e[1], 14, FrontArt.PAPER_WARM)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.add_child(l)
		box.add_child(row)
	_war_note = UiTheme.label("", 14, FrontArt.PAPER)
	box.add_child(_war_note)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	_war_go = _btn("", _play_warband.bind(false), 300)
	actions.add_child(_war_go)
	actions.add_child(_btn("HOST ON STEAM", _play_warband.bind(true), 190))
	(actions.get_child(1) as Button).visible = not Party.active()
	box.add_child(actions)
	return box

func _sync_war() -> void:
	var war := FrontConfig.war
	var going := war != null and war.begun and not war.over
	_war_go.text = "PLAY WITH THE PARTY" if Party.active() else ("CONTINUE THE WAR" if going else "GATHER A WARBAND")
	_war_note.text = "Your war: battle %d of %d, %d %s left. " % [war.at + 1, FrontRun.RIVALS.size(), war.lives, "life" if war.lives == 1 else "lives"] if going else ""
	if FrontConfig.wars_won > 0:
		_war_note.text += "Wars won: %d%s. " % [FrontConfig.wars_won, "" if FrontConfig.war_best < 0 else ", hardest on %s" % FrontWar.GRADES[FrontConfig.war_best]]
	if not Party.active():
		_war_note.text += "Friends join from JOIN GAME, or start from a party."

func _play_warband(steam: bool) -> void:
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

func _build_custom() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	var hdr := UiTheme.label("CUSTOM TABLE", 22, FrontArt.GOLD)
	hdr.add_theme_font_override("font", _heavy)
	box.add_child(hdr)

	box.add_child(_stepper_row("Seats", ["2", "4", "6", "8"], FrontConfig.seats / 2 - 1,
		func(i: int) -> void: FrontConfig.seats = i * 2 + 2))
	box.add_child(_stepper_row("Your Deck", FrontCards.FACTION_NAMES, FrontConfig.deck,
		func(i: int) -> void:
			FrontConfig.deck = i
			_refresh_deck_buttons()))
	box.add_child(_stepper_row("Bot Skill", SKILLS, FrontConfig.skill,
		func(i: int) -> void: FrontConfig.skill = i))
	box.add_child(_stepper_row("Turn Timer", FrontConfig.PACE_NAMES, FrontConfig.pace,
		func(i: int) -> void: FrontConfig.pace = i))

	var port_row := HBoxContainer.new()
	port_row.add_theme_constant_override("separation", 12)
	var pl := UiTheme.label("LAN Port", 15, FrontArt.PAPER)
	pl.custom_minimum_size.x = 140
	port_row.add_child(pl)
	_port_edit = LineEdit.new()
	_port_edit.text = str(Settings.port)
	_port_edit.custom_minimum_size = Vector2(120, 36)
	port_row.add_child(_port_edit)
	box.add_child(port_row)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	actions.add_child(_btn("HOST LAN", _host_lan, 160))
	actions.add_child(_btn("HOST STEAM LOBBY", _host_steam, 190))
	box.add_child(actions)
	return box

func _build_join() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	var hdr := UiTheme.label("JOIN A FRONTLINE TABLE", 22, FrontArt.GOLD)
	hdr.add_theme_font_override("font", _heavy)
	box.add_child(hdr)

	var ip_row := HBoxContainer.new()
	ip_row.add_theme_constant_override("separation", 8)
	_address_edit = LineEdit.new()
	_address_edit.placeholder_text = "127.0.0.1"
	_address_edit.text = Settings.last_address
	_address_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ip_row.add_child(_address_edit)
	ip_row.add_child(_btn("CONNECT", func() -> void:
		var a := _address_edit.text.strip_edges()
		if a == "":
			a = "127.0.0.1"
		Settings.last_address = a
		_join_address(a, Settings.port), 130))
	box.add_child(ip_row)

	box.add_child(UiTheme.label("Tables on your LAN:", 15, Color("#d4e6db")))
	_lan_list = VBoxContainer.new()
	_lan_list.add_theme_constant_override("separation", 8)
	box.add_child(_lan_list)
	return box

func _build_howto() -> Control:
	var c := HowToCanvas.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return c

func _nav_btn(label: String, key: String) -> Button:
	var b := _btn(label, func() -> void: _open_page(key), 0)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	return b

func _btn(label: String, cb: Callable, min_w: int) -> Button:
	var b := Button.new()
	b.text = label
	b.custom_minimum_size = Vector2(min_w, 46)
	b.add_theme_font_override("font", _bold)
	b.add_theme_font_size_override("font_size", 16)
	for st in ["normal", "hover", "pressed", "focus"]:
		var bgc := Color("#2a190d") if st == "normal" else (Color("#3f2614") if st == "hover" else Color("#1f1208"))
		var sb := UiTheme.box(bgc, FrontArt.GOLD if st in ["hover", "focus"] else FrontArt.WOOD_TRIM, 8, 2 if st == "focus" else 1, 10)
		b.add_theme_stylebox_override(st, sb)
	b.add_theme_color_override("font_color", FrontArt.PAPER)
	b.pressed.connect(func() -> void:
		FrontSound.play("tick", 3.0)
		cb.call())
	return b

func _open_page(key: String) -> void:
	_page = key
	for k: String in PAGES:
		(_pages[k] as Control).visible = (k == key)
	if key == "conquest":
		_sync_run()
	elif key == "warband":
		_sync_war()

# --- Session actions ---------------------------------------------------------------------

func _quick_game() -> void:
	if _busy:
		return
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
	for ch in _lan_list.get_children():
		ch.queue_free()
	var found := 0
	for g: Dictionary in Lan.games.values():
		if str(g.get("mode", "")) != "frontline":
			continue
		found += 1
		var b := _btn("%s  (%s · %s:%d)" % [str(g.get("name", "Table")), str(g.get("map", "")), str(g.address), int(g.port)],
			func() -> void: _join_address(str(g.address), int(g.port)), 0)
		_lan_list.add_child(b)
	if found == 0:
		_lan_list.add_child(UiTheme.label("No Frontline tables found on LAN yet.", 14, Color("#b5ccb9")))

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
	get_tree().change_scene_to_file(Games.START)
