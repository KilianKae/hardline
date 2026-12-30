class_name BeltHud
extends CanvasLayer
## Beltline's screen furniture: both cores and the clock, your metal, the
## army with its orders, the build bar, a minimap, the coach's checklist,
## callouts, the factory's choice of bots, the lobby (sides, mode, START),
## the report after a war and the pause menu.

const D = preload("res://scripts/belt/belt_data.gd")
const K = D.K
const Stepper = preload("res://scripts/ui/stepper.gd")
const SLOT := 62.0
const MAP_W := 238.0
const MAP_H := MAP_W * BeltMap.H / BeltMap.W
const LIME := Color("#d3e04a")

## The coach's steps: [done key, what to do].
const COACH := [
	["fly", "Fly with WASD", "Your first smelter already feeds the core: plates in, metal out."],
	["factory", "Place a BOT FACTORY (4)", "Anywhere near your smelter."],
	["bot", "Drag from the SMELTER to the FACTORY", "A belt lays itself. Any machine to any machine works."],
	["miners", "Dig more: MINER (2) on ore", "Then drag from it to a smelter, or put it beside a running ore belt."],
	["tower", "Guard the core: SMELTER > AMMO PRESS (5) > GUN TOWER (6)", "Towers eat ammo. Put them in front of your base."],
	["attack", "Press F to attack with 6 bots or more", "Few at a time only feed the enemy."],
	["scrap", "Fly over the scrap where bots died", "It is build metal, for whoever takes it first."],
]

var game: Node
var _canvas: Canvas
var _pause: PanelContainer
var _pause_first: Button
var _gp: GamePause
var _heavy: Font
var _bold: Font
var _t := 0.0
var _feed: Array = []
var _call := []             # [title, color, sub, born]
var _tip := ""
var _tip_at := -9.0
var _bump := -9.0
var _marks: Array = []      # [world pos, born]
var _lobby: PanelContainer
var _lobby_cols: Array = []
var _lobby_opts: VBoxContainer
var _lobby_note: Label
var _start: Button
var _mode_step: Stepper
var _skill_step: Stepper
var _join_btns: Array = []
## Clickable places of the last drawn frame: [Rect2, Callable].
var _hot: Array = []
var _hover_slot := -1
var _coach_i := 0
var _coach_born := 0.0

func _ready() -> void:
	layer = 10
	_heavy = UiTheme.display_font()
	_bold = UiTheme.bold_font()
	_canvas = Canvas.new()
	_canvas.hud = self
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_canvas)
	_build_lobby()
	_build_pause()

func _process(delta: float) -> void:
	_t += delta
	_feed = _feed.filter(func(f: Array) -> bool: return _t - float(f[2]) < 5.0)
	_marks = _marks.filter(func(m: Array) -> bool: return _t - float(m[1]) < 3.0)
	_advance_coach()
	_canvas.queue_redraw()
	_lobby.visible = game.phase == BeltServer.Phase.LOBBY and not _pause.visible
	if _lobby.visible:
		_lobby.position = ((_canvas.size - _lobby.size) * 0.5).floor()

# --- Things the scene tells it ---------------------------------------------------------------------------

func feed(text: String, col: Color) -> void:
	_feed.append([text, col, _t])
	if _feed.size() > 4:
		_feed.pop_front()

func call_out(title: String, col: Color, sub := "") -> void:
	_call = [title, col, sub, _t]

func tip(text: String) -> void:
	_tip = text
	_tip_at = _t

func bump() -> void:
	_bump = _t

func mark(p: Vector2) -> void:
	if _marks.size() < 12:
		_marks.append([p, _t])

func war_starts() -> void:
	_feed.clear()
	_marks.clear()
	_coach_i = 0
	_coach_born = _t
	var where: String = "left" if game.my_team == 0 else "right"
	call_out("WRECK THE %s CORE" % D.TEAM_NAMES[1 - game.my_team], D.TEAM_COLORS[1 - game.my_team], "You hold the %s side of %s" % [where, game.sim().map.name])

func over_ui(at: Vector2) -> bool:
	for h: Array in _hot:
		if (h[0] as Rect2).has_point(at):
			return true
	return false

## True: the click was the HUD's.
func click(at: Vector2) -> bool:
	for i in range(_hot.size() - 1, -1, -1):
		var h: Array = _hot[i]
		if (h[0] as Rect2).has_point(at):
			(h[1] as Callable).call()
			return true
	return false

# --- The coach -----------------------------------------------------------------------------------------------

func coach_on() -> bool:
	return BeltConfig.coach and game.phase == BeltServer.Phase.PLAY and _coach_i < COACH.size() and (not Settings.automated() or game.test_pointer.x != INF)

func _advance_coach() -> void:
	var s: BeltSim = game.sim()
	if s == null or game.phase != BeltServer.Phase.PLAY or _coach_i >= COACH.size():
		return
	if not _done(s, COACH[_coach_i][0]):
		return
	_coach_i += 1
	_coach_born = _t
	if BeltConfig.coach:
		Audio.flat("bl_scrap", -12.0, 0.0, 1.3)
	if _coach_i == COACH.size():
		if BeltConfig.coach:
			feed("That's all there is to know. H brings the coach back.", LIME)
		BeltConfig.coach = false
		BeltConfig.save()

func _done(s: BeltSim, key: String) -> bool:
	var t: int = game.my_team
	match key:
		"fly": return float(game.did.get("fly", 0.0)) > 0.8
		"bot": return int(s.stats[t][0]) > 0
		"attack": return game.did.has("attack")
		"scrap": return int(s.stats[t][3]) > 0
	var n := {}
	for b in s.list:
		if b.team == t:
			n[b.kind] = int(n.get(b.kind, 0)) + 1
	match key:
		"factory": return n.has(K.FACTORY)
		"miners": return int(n.get(K.MINER, 0)) >= 4
		"tower": return n.has(K.PRESS) and n.has(K.TURRET)
	return false

# --- Lobby ------------------------------------------------------------------------------------------------------

func _build_lobby() -> void:
	_lobby = PanelContainer.new()
	_lobby.theme = UiTheme.get_theme()
	_lobby.add_theme_stylebox_override("panel", UiTheme.box(Color(0.05, 0.06, 0.08, 0.96), Color(LIME, 0.5), 14, 1, 26))
	add_child(_lobby)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	v.custom_minimum_size.x = 720
	_lobby.add_child(v)
	var title := UiTheme.display("CHOOSE YOUR SIDE", 34, Color.WHITE)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 16)
	v.add_child(cols)
	for t in range(2):
		var p := PanelContainer.new()
		p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		p.custom_minimum_size = Vector2(340, 216)
		p.add_theme_stylebox_override("panel", UiTheme.box(Color(D.TEAM_COLORS[t], 0.10), Color(D.TEAM_COLORS[t], 0.7), 10, 2, 14))
		cols.add_child(p)
		var c := VBoxContainer.new()
		c.add_theme_constant_override("separation", 6)
		p.add_child(c)
		c.add_child(UiTheme.display(D.TEAM_NAMES[t], 24, D.TEAM_COLORS[t]))
		var rows := VBoxContainer.new()
		rows.size_flags_vertical = Control.SIZE_EXPAND_FILL
		c.add_child(rows)
		_lobby_cols.append(rows)
		var b := UiTheme.button("JOIN %s" % D.TEAM_NAMES[t], func() -> void: Net.send_to_host([Proto.BL_SEAT, t]))
		c.add_child(b)
		_join_btns.append(b)
	_lobby_opts = VBoxContainer.new()
	_lobby_opts.add_theme_constant_override("separation", 10)
	v.add_child(_lobby_opts)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	_lobby_opts.add_child(row)
	_mode_step = Stepper.new()
	_mode_step.setup(["VERSUS", "CO-OP v BOTS"], 0, 240.0)
	_mode_step.changed.connect(func(i: int) -> void:
		if game.server != null:
			game.server.set_mode(i == 1))
	row.add_child(_mode_step)
	_skill_step = Stepper.new()
	_skill_step.setup(["Easy bots", "Normal bots", "Hard bots"], 1, 240.0)
	_skill_step.changed.connect(func(i: int) -> void:
		if game.server != null:
			game.server.set_skill(i))
	row.add_child(_skill_step)
	_start = UiTheme.button("START THE WAR", func() -> void:
		if game.server != null:
			game.server.start_war())
	_start.custom_minimum_size = Vector2(0, 56)
	_start.add_theme_font_override("font", _heavy)
	_start.add_theme_font_size_override("font_size", 26)
	_lobby_opts.add_child(_start)
	_lobby_note = UiTheme.label("", 15, UiTheme.MUTED)
	_lobby_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_lobby_note)

func refresh_lobby() -> void:
	if _lobby == null or game.lobby.is_empty():
		return
	var info: Dictionary = game.lobby
	var host: bool = game.server != null
	var coop: bool = info.coop
	for t in range(2):
		var rows: VBoxContainer = _lobby_cols[t]
		for c in rows.get_children():
			c.queue_free()
		var n := 0
		for r: Array in info.players:
			if int(r[2]) == t:
				n += 1
				var me := int(r[0]) == Net.local_id
				rows.add_child(UiTheme.bold(str(r[1]) + ("  (you)" if me else ""), 18, Color.WHITE if me else UiTheme.TEXT))
		if n == 0:
			rows.add_child(UiTheme.bold("%s bot commander" % BeltConfig.SKILL_NAMES[int(info.skill)], 18, UiTheme.MUTED))
		var b: Button = _join_btns[t]
		b.disabled = coop or game.my_team == t
		b.text = "YOUR SIDE" if game.my_team == t else ("BOTS ONLY" if coop else "JOIN %s" % D.TEAM_NAMES[t])
	_lobby_opts.visible = host
	_mode_step.set_index(1 if coop else 0)
	_skill_step.set_index(int(info.skill))
	_lobby_note.text = "Friends on your network find this war in their JOIN list. A side without people gets a bot commander." if host \
		else "Waiting for the host to start the war…"
	if host and int(info.phase) == BeltServer.Phase.LOBBY and not _start.has_focus() and _canvas.get_viewport().gui_get_focus_owner() == null:
		_start.grab_focus.call_deferred()

# --- Pause ----------------------------------------------------------------------------------------------------------

func _build_pause() -> void:
	_pause = PanelContainer.new()
	_pause.theme = UiTheme.get_theme()
	_pause.add_theme_stylebox_override("panel", UiTheme.box(Color(0.05, 0.06, 0.09, 0.96), UiTheme.PANEL_EDGE, 14, 1, 26))
	_pause.visible = false
	add_child(_pause)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	v.custom_minimum_size = Vector2(360, 0)
	_pause.add_child(v)
	var title := UiTheme.display("PAUSED", 30, UiTheme.TEXT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	var note := UiTheme.label("The war goes on behind this menu.", 14, UiTheme.MUTED)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(note)
	_pause_first = UiTheme.button("RESUME", toggle_pause)
	v.add_child(_pause_first)
	v.add_child(UiTheme.button("INVITE STEAM FRIENDS", func() -> void: Net.invite_friends()))
	v.add_child(UiTheme.button(Party.leave_label("LEAVE WAR"), func() -> void: game.leave_game()))
	_gp = GamePause.attach(self, _pause, toggle_pause, {
		"note": note,
		"online_note": "The war goes on behind this menu.",
		"countdown": true,
		"party_parent": v,
		"party_width": 360,
	})

func toggle_pause() -> void:
	_pause.visible = not _pause.visible
	game.paused = _pause.visible
	if _pause.visible:
		_gp.sync(true)
		_pause.reset_size()
		_pause.position = (_canvas.size - _pause.size) * 0.5
		_pause_first.grab_focus()
	else:
		_gp.sync(false)

# --- Drawing ---------------------------------------------------------------------------------------------------------

class Canvas extends Control:
	var hud: BeltHud

	func _text(t: String, at: Vector2, px: int, col: Color, heavy := false, align := HORIZONTAL_ALIGNMENT_LEFT, w := -1.0) -> void:
		var f: Font = hud._heavy if heavy else hud._bold
		draw_string_outline(f, at, t, align, w, px, 5, Color(0, 0, 0, 0.85 * col.a))
		draw_string(f, at, t, align, w, px, col)

	func _w(t: String, px: int, heavy := false) -> float:
		return (hud._heavy if heavy else hud._bold).get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x

	func _panel(r: Rect2, a := 0.86, edge := Color(1, 1, 1, 0.12), radius := 10, border := 1) -> void:
		draw_style_box(UiTheme.box(Color(0.045, 0.055, 0.075, a), edge, radius, border, 0), r)

	func _icon(t: Texture2D, r: Rect2, col := Color.WHITE) -> void:
		var s := t.get_size()
		var k := minf(r.size.x / s.x, r.size.y / s.y)
		draw_texture_rect(t, Rect2(r.get_center() - s * k * 0.5, s * k), false, col)

	func _kind_icon(kind: int, team: int, r: Rect2, col := Color.WHITE) -> void:
		if kind == K.BELT:
			var q := r.grow(-r.size.x * 0.06)
			draw_style_box(UiTheme.box(Color("#1d2128") * col, D.TEAM_COLORS[team] * col, 5, 2, 0), Rect2(q.position + Vector2(0, q.size.y * 0.14), Vector2(q.size.x, q.size.y * 0.72)))
			for k in range(3):
				var c := q.position + Vector2(q.size.x * (0.22 + 0.27 * k), q.size.y * 0.5)
				var h := q.size.y * 0.16
				draw_polyline(PackedVector2Array([c + Vector2(-h * 0.5, -h), c + Vector2(h * 0.5, 0), c + Vector2(-h * 0.5, h)]), Color("#aeb9c8") * col, 3.0, true)
			return
		_icon(BeltView.kind_tex(team, kind), r, col)
		if kind == K.TURRET:
			_icon(BeltView.team_tex(team, "gun"), r.grow(-r.size.x * 0.05), col)
		elif kind == K.MINER:
			_icon(BeltView.tex("drill"), r.grow(-r.size.x * 0.22), col)
		elif kind == K.FACTORY:
			_icon(BeltView.team_tex(team, BeltView.BOT_TEX[hud.game.recipe]), r.grow(-r.size.x * 0.3), col)

	func _draw() -> void:
		hud._hot.clear()
		var g: Node = hud.game
		var s: BeltSim = g.sim()
		if s == null:
			draw_rect(Rect2(Vector2.ZERO, size), Color("#14171c"))
			return
		if g.phase == BeltServer.Phase.LOBBY:
			draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.03, 0.04, 0.6))
			return
		_draw_top(s)
		_draw_metal(s)
		_draw_army(s)
		_draw_map(s)
		_draw_bar(s)
		_draw_choice(s)
		_draw_feed()
		if hud.coach_on():
			_draw_coach()
		_draw_callout()
		if g.phase == BeltServer.Phase.OVER and not g.report.is_empty():
			_draw_report(s)
		elif Pad.using_pad and g.aim.x != INF:
			var p: Vector2 = g.get_viewport().get_canvas_transform() * g.aim
			draw_arc(p, 13, 0, TAU, 24, Color(0, 0, 0, 0.7), 5.0, true)
			draw_arc(p, 13, 0, TAU, 24, Color.WHITE, 2.5, true)

	func _draw_top(s: BeltSim) -> void:
		var cx := size.x * 0.5
		var w := 250.0
		for t in range(2):
			var x := cx - 58.0 - w if t == 0 else cx + 58.0
			var r := Rect2(x, 12, w, 46)
			_panel(r, 0.86, Color(D.TEAM_COLORS[t], 0.9 if t == hud.game.my_team else 0.35), 9, 2 if t == hud.game.my_team else 1)
			var hp := s.core(t).hp / float(D.HP[0])
			var bar := Rect2(x + 10, 38, w - 20, 11)
			draw_rect(bar, Color(0, 0, 0, 0.7))
			var fill := bar
			fill.size.x *= hp
			if t == 0:
				fill.position.x = bar.end.x - fill.size.x
			draw_rect(fill, D.TEAM_COLORS[t] if hp > 0.3 or fmod(hud._t, 0.5) < 0.25 else Color.WHITE)
			var who := PackedStringArray()
			for row: Array in hud.game.lobby.get("players", []):
				if int(row[2]) == t:
					who.append("YOU" if int(row[0]) == Net.local_id else str(row[1]))
			var label := ", ".join(who) if not who.is_empty() else hud.game.name_of(-1 - t) as String
			var px := 15
			while px > 10 and _w(label, px) > w - 74.0:
				px -= 1
			_text(label.left(40), Vector2(x + 10, 31), px, (D.TEAM_COLORS[t] as Color).lightened(0.45), false, HORIZONTAL_ALIGNMENT_LEFT if t == 0 else HORIZONTAL_ALIGNMENT_RIGHT, w - 20)
			_text("%d%%" % ceili(hp * 100.0), Vector2(x + 10, 31), 15, Color.WHITE, false, HORIZONTAL_ALIGNMENT_RIGHT if t == 0 else HORIZONTAL_ALIGNMENT_LEFT, w - 20)
		_panel(Rect2(cx - 50, 12, 100, 46), 0.9)
		var sec := s.seconds()
		_text("%d:%02d" % [sec / 60, sec % 60], Vector2(cx - 50, 45), 27, Color("#ffd23f") if s.overdrive() else Color.WHITE, true, HORIZONTAL_ALIGNMENT_CENTER, 100)
		if s.overdrive():
			_text("OVERDRIVE  ·  BOT DAMAGE x%.1f" % (D.fury(s.tick) / 100.0), Vector2(cx - 200, 78), 14, Color("#ffd23f"), false, HORIZONTAL_ALIGNMENT_CENTER, 400)

	func _draw_metal(s: BeltSim) -> void:
		var r := Rect2(14, 12, 216, 62)
		var hop := maxf(0.0, 1.0 - (hud._t - hud._bump) * 4.0)
		_panel(r, 0.9, Color(1, 1, 1, 0.12).lerp(Color("#ffe27a"), hop), 10, 1 if hop <= 0.0 else 2)
		_icon(BeltView.tex("item_2"), Rect2(24, 24, 38, 38).grow(hop * 5.0))
		_text(str(int(s.metal[hud.game.my_team])), Vector2(72, 46), 30, Color.WHITE, true)
		_text("METAL   +%d a minute" % hud.game.income(), Vector2(73, 65), 13, Color("#b9c4d2"))

	func _draw_army(s: BeltSim) -> void:
		var t: int = hud.game.my_team
		var at_flag := [0, 0, 0]
		var away := 0
		for u in s.bots:
			if u.team == t:
				if u.order == 0:
					at_flag[u.kind] += 1
				else:
					away += 1
		var home: int = at_flag[0] + at_flag[1] + at_flag[2]
		var y := 84.0
		_panel(Rect2(14, y, 216, 102))
		_text("AT THE FLAG", Vector2(24, y + 18), 12, Color("#b9c4d2"))
		_text("%d marching" % away if away > 0 else "", Vector2(24, y + 18), 12, Color("#ffd23f"), false, HORIZONTAL_ALIGNMENT_RIGHT, 196)
		for k in range(3):
			var x := 24.0 + k * 66.0
			_icon(BeltView.team_tex(t, BeltView.BOT_TEX[k]), Rect2(x, y + 25, 30, 26), Color(1, 1, 1, 1.0 if at_flag[k] > 0 else 0.35))
			_text(str(at_flag[k]), Vector2(x + 34, y + 45), 18, Color.WHITE if at_flag[k] > 0 else Color("#6d7685"))
		var pad := Pad.using_pad
		_button(Rect2(22, y + 60, 122, 34), "%s ATTACK" % ("Y" if pad else "F"), home > 0, Color("#ff7a4a") if home >= 6 else Color("#c9d2de"), hud.game.attack)
		_button(Rect2(150, y + 60, 72, 34), "%s HOLD" % ("▾" if pad else "G"), away > 0, Color("#c9d2de"), hud.game.retreat)

	func _button(r: Rect2, text: String, on: bool, col: Color, cb: Callable) -> void:
		var hov := r.has_point(hud.game.pointer()) and on
		draw_style_box(UiTheme.box(Color(col, (0.3 if hov else 0.16) if on else 0.05), Color(col, 0.9 if on else 0.2), 7, 2 if on else 1, 0), r)
		_text(text, Vector2(r.position.x, r.position.y + r.size.y * 0.5 + 6), 15, Color(1, 1, 1, 1.0 if on else 0.35), false, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
		hud._hot.append([r, cb if on else func() -> void: pass])

	func _draw_map(s: BeltSim) -> void:
		var r := Rect2(size.x - MAP_W - 14, size.y - MAP_H - 14, MAP_W, MAP_H)
		_panel(r.grow(5), 0.92)
		var k := MAP_W / BeltMap.W
		if hud._map_seed != s.map.seed or hud._map_tex == null:
			hud._map_seed = s.map.seed
			var img := Image.create(BeltMap.W, BeltMap.H, false, Image.FORMAT_RGBA8)
			for y in range(BeltMap.H):
				for x in range(BeltMap.W):
					img.set_pixel(x, y, [Color("#3b342c"), Color("#6b635a"), Color("#6f8aa5"), Color("#b56a35")][s.map.at(x, y)])
			hud._map_tex = ImageTexture.create_from_image(img)
		draw_texture_rect(hud._map_tex, r, false)
		for b in s.list:
			var n: int = D.SIZE[b.kind]
			draw_rect(Rect2(r.position + Vector2(b.x, b.y) * k, Vector2(n, n) * k), Color(D.TEAM_COLORS[b.team], 0.55) if b.kind != K.CORE else Color.WHITE)
		for c in s.scraps:
			draw_circle(r.position + Vector2(c.x, c.y) / D.U * k, 2.4, Color("#ffe14d"))
		for u in s.bots:
			draw_rect(Rect2(r.position + Vector2(u.x, u.y) / D.U * k - Vector2(1.5, 1.5), Vector2(3, 3)), (D.TEAM_COLORS[u.team] as Color).lightened(0.4))
		for d in s.drones:
			if d.down == 0:
				draw_circle(r.position + Vector2(d.x, d.y) / D.U * k, 3.2, Color.WHITE if d.pid == Net.local_id else D.TEAM_COLORS[d.team])
		for m: Array in hud._marks:
			var a := fmod(hud._t - float(m[1]), 0.6) / 0.6
			draw_arc(r.position + (m[0] as Vector2) / BeltView.TILE * k, 3.0 + 9.0 * a, 0, TAU, 20, Color(1, 0.35, 0.25, 1.0 - a), 2.0, true)
		var v: Rect2 = hud.game.view.view_rect
		var vr := Rect2(r.position + v.position / BeltView.TILE * k, v.size / BeltView.TILE * k).intersection(r)
		draw_rect(vr, Color(1, 1, 1, 0.55), false, 1.5)
		hud._hot.append([r.grow(5), func() -> void: pass])

	func _draw_bar(s: BeltSim) -> void:
		var tools: Array = hud.game.TOOLS
		var n := tools.size()
		var team: int = hud.game.my_team
		var x0 := size.x * 0.5 - n * SLOT * 0.5
		x0 = minf(x0, size.x - MAP_W - 36 - n * SLOT)
		var y := size.y - SLOT - 30
		var mouse: Vector2 = hud.game.pointer()
		_panel(Rect2(x0 - 8, y - 8, n * SLOT + 16, SLOT + 30), 0.9)
		hud._hot.append([Rect2(x0 - 8, y - 8, n * SLOT + 16, SLOT + 30), func() -> void: pass])
		var show := int(hud.game.tool)
		for i in range(n):
			var kind: int = tools[i]
			var r := Rect2(x0 + i * SLOT + 2, y, SLOT - 4, SLOT - 4)
			var on: bool = hud.game.tool == i
			var rich := int(s.metal[team]) >= int(D.COST[kind])
			var hov := r.has_point(mouse) and not Pad.using_pad
			if hov:
				show = i
			draw_style_box(UiTheme.box(Color(LIME, 0.22) if on else Color(1, 1, 1, 0.10 if hov else 0.04), LIME if on else Color(1, 1, 1, 0.14), 8, 2 if on else 1, 0), r)
			_kind_icon(kind, team, r.grow(-9), Color.WHITE if rich else Color(1, 1, 1, 0.38))
			_text(str((i + 1) % 10), r.position + Vector2(5, 15), 13, LIME if on else Color("#c9d2de"))
			_text(str(D.COST[kind]), Vector2(r.position.x, r.end.y + 15), 14, Color("#ffe27a") if rich else Color("#ff7a5c"), false, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
			hud._hot.append([r, hud.game.pick.bind(i)])
		var line := ""
		if show >= 0:
			var kind: int = tools[show]
			line = str(D.ABOUT[kind])
			_plate("%s" % D.NAMES[kind], line, Vector2(x0 + n * SLOT * 0.5, y - 18))
		elif hud.game.view.hover != null:
			var b: BeltSim.Building = hud.game.view.hover
			_plate(D.NAMES[b.kind], hud.describe(b), Vector2(x0 + n * SLOT * 0.5, y - 18))
		if hud._t - hud._tip_at < 1.6:
			_text(hud._tip, Vector2(0, y - 92), 22, Color("#ff9a7a", clampf((1.6 - hud._t + hud._tip_at) * 3.0, 0.0, 1.0)), false, HORIZONTAL_ALIGNMENT_CENTER, size.x)

	func _plate(title: String, text: String, at: Vector2) -> void:
		var w := _w(title, 16) + 14.0 + _w(text, 15) + 28.0
		var r := Rect2(at.x - w * 0.5, at.y - 32, w, 32)
		_panel(r, 0.92)
		_text(title, r.position + Vector2(14, 22), 16, LIME)
		_text(text, r.position + Vector2(28 + _w(title, 16), 22), 15, UiTheme.TEXT)

	## What the chosen factory builds.
	func _draw_choice(s: BeltSim) -> void:
		var b: BeltSim.Building = s.buildings.get(hud.game.view.selected)
		if b == null or b.kind != K.FACTORY or b.team != hud.game.my_team:
			return
		var top: Vector2 = hud.game.get_viewport().get_canvas_transform() * (Vector2(b.x + 1.5, b.y) * BeltView.TILE)
		var w := 176.0
		var o := Vector2(clampf(top.x - w * 1.5 - 8, 240.0, size.x - w * 3 - 30), clampf(top.y - 142, 92.0, size.y - 260.0))
		_panel(Rect2(o, Vector2(w * 3 + 16, 130)), 0.95, Color(LIME, 0.5))
		hud._hot.append([Rect2(o, Vector2(w * 3 + 16, 130)), func() -> void: pass])
		for k in range(3):
			var r := Rect2(o + Vector2(8 + k * w + 2, 8), Vector2(w - 4, 114))
			var on := b.recipe == k
			var hov := r.has_point(hud.game.pointer())
			draw_style_box(UiTheme.box(Color(LIME, 0.18) if on else Color(1, 1, 1, 0.09 if hov else 0.03), LIME if on else Color(1, 1, 1, 0.15), 8, 2 if on else 1, 0), r)
			_icon(BeltView.team_tex(b.team, BeltView.BOT_TEX[k]), Rect2(r.position + Vector2(8, 8), Vector2(46, 46)))
			_text(D.BOT_NAMES[k], r.position + Vector2(62, 26), 16, Color.WHITE)
			_text("%d s" % (int(D.BOT_TICKS[k]) / D.TPS), r.position + Vector2(62, 46), 13, Color("#b9c4d2"))
			var x := r.position.x + 10
			for item: int in [2, 3]:
				var n := int(D.BOT_IRON[k]) if item == 2 else int(D.BOT_COPPER[k])
				if n > 0:
					_icon(BeltView.tex("item_%d" % item), Rect2(x, r.position.y + 62, 20, 20))
					_text(str(n), Vector2(x + 24, r.position.y + 78), 15, Color.WHITE)
					x += 56
			draw_multiline_string(hud._bold, r.position + Vector2(10, 98), D.BOT_ABOUT[k], HORIZONTAL_ALIGNMENT_LEFT, w - 22, 12, 2, Color("#b9c4d2"))
			hud._hot.append([r, hud.game.set_recipe.bind(b, k)])

	func _draw_feed() -> void:
		var y := 30.0
		for f: Array in hud._feed:
			var a := clampf((5.0 - hud._t + float(f[2])) * 2.0, 0.0, 1.0)
			_text(f[0], Vector2(size.x - 420, y), 15, Color(f[1] as Color, a), false, HORIZONTAL_ALIGNMENT_RIGHT, 406)
			y += 21.0

	func _draw_coach() -> void:
		var step: Array = COACH[hud._coach_i]
		var w := 262.0
		var h1 := hud._bold.get_multiline_string_size(step[1], HORIZONTAL_ALIGNMENT_LEFT, w - 28, 16).y
		var h2 := hud._bold.get_multiline_string_size(step[2], HORIZONTAL_ALIGNMENT_LEFT, w - 28, 13).y
		var r := Rect2(14, 200, w, 42 + h1 + h2 + 14)
		var fresh := clampf(1.0 - (hud._t - hud._coach_born) * 1.2, 0.0, 1.0)
		_panel(r, 0.92, Color(LIME, 0.55 + 0.45 * fresh), 10, 2)
		_text("COACH  %d/%d" % [hud._coach_i + 1, COACH.size()], r.position + Vector2(14, 22), 13, LIME)
		_text("H: hide", r.position + Vector2(14, 22), 12, Color("#8e97a8"), false, HORIZONTAL_ALIGNMENT_RIGHT, w - 28)
		draw_multiline_string(hud._bold, r.position + Vector2(14, 44), step[1], HORIZONTAL_ALIGNMENT_LEFT, w - 28, 16, -1, Color.WHITE)
		draw_multiline_string(hud._bold, r.position + Vector2(14, 46 + h1), step[2], HORIZONTAL_ALIGNMENT_LEFT, w - 28, 13, -1, Color("#b9c4d2"))

	func _draw_callout() -> void:
		if hud._call.is_empty():
			return
		var age: float = hud._t - float(hud._call[3])
		if age > 3.4:
			return
		var a := clampf(minf(age * 6.0, (3.4 - age) * 2.5), 0.0, 1.0)
		var col: Color = hud._call[1]
		var px := 34
		var w := maxf(_w(hud._call[0], px, true), _w(hud._call[2], 17)) + 60.0
		var has_sub: bool = str(hud._call[2]) != ""
		var r := Rect2(size.x * 0.5 - w * 0.5, 96, w, 82 if has_sub else 56)
		_panel(r, 0.86 * a, Color(col, a), 10, 2)
		_text(hud._call[0], Vector2(r.position.x, r.position.y + 40), px, Color(col.lightened(0.25), a), true, HORIZONTAL_ALIGNMENT_CENTER, w)
		if has_sub:
			_text(hud._call[2], Vector2(r.position.x, r.position.y + 68), 17, Color(1, 1, 1, a), false, HORIZONTAL_ALIGNMENT_CENTER, w)

	func _draw_report(s: BeltSim) -> void:
		var rep: Dictionary = hud.game.report
		var win := int(rep.winner)
		var t: int = hud.game.my_team
		draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.35))
		var r := Rect2(size.x * 0.5 - 330, size.y * 0.5 - 220, 660, 400)
		var col: Color = Color("#ffd23f") if win == t else (UiTheme.MUTED if win == 2 else UiTheme.ACCENT)
		_panel(r, 0.96, col, 14, 2)
		_text("VICTORY" if win == t else ("A DRAW" if win == 2 else "DEFEAT"), r.position + Vector2(0, 66), 54, col, true, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
		var sec := int(rep.seconds)
		var how := "The %s core fell after %d:%02d" % [D.TEAM_NAMES[1 - win], sec / 60, sec % 60] if win < 2 and s.core(1 - win).hp <= 0 else "Time is up: the side that broke more takes it"
		_text(how, r.position + Vector2(0, 96), 17, UiTheme.TEXT, false, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
		var y := r.position.y + 136
		_text("BLUE", Vector2(r.position.x + 330, y), 18, D.TEAM_COLORS[0], true, HORIZONTAL_ALIGNMENT_CENTER, 130)
		_text("RED", Vector2(r.position.x + 480, y), 18, D.TEAM_COLORS[1], true, HORIZONTAL_ALIGNMENT_CENTER, 130)
		var rows := [["Bots built", 0], ["Bots destroyed", 2], ["Buildings razed", 5], ["Metal from the belts", 4], ["Metal from scrap", 3]]
		for row: Array in rows:
			y += 34
			draw_rect(Rect2(r.position.x + 40, y - 23, 580, 30), Color(1, 1, 1, 0.045))
			_text(row[0], Vector2(r.position.x + 54, y), 17, UiTheme.TEXT)
			var a := int(rep.stats[0][row[1]])
			var b := int(rep.stats[1][row[1]])
			_text(str(a), Vector2(r.position.x + 330, y), 19, Color.WHITE if a >= b else UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, 130)
			_text(str(b), Vector2(r.position.x + 480, y), 19, Color.WHITE if b >= a else UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, 130)
		y = r.end.y - 58
		if hud.game.server != null:
			_button(Rect2(r.position.x + 70, y, 300, 42), "%s  NEXT WAR" % ("A" if Pad.using_pad else "SPACE"), true, LIME, hud.game.server.rematch)
			_button(Rect2(r.position.x + 390, y, 200, 42), "%s  SIDES" % ("X" if Pad.using_pad else "L"), true, Color("#c9d2de"), hud.game.server.to_lobby)
		else:
			_text("The host starts the next war", Vector2(r.position.x, y + 28), 17, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)

var _map_tex: ImageTexture
var _map_seed := -1

## A machine in a line: what it has, what it lacks.
func describe(b: BeltSim.Building) -> String:
	if b.team != game.my_team:
		return "%s  ·  %d / %d hp" % [D.TEAM_NAMES[b.team], b.hp, D.HP[b.kind]]
	match b.kind:
		K.MINER: return "%s, %d%% ore%s" % [D.ITEM_NAMES[b.recipe], b.n * 25, "  ·  nowhere to put it: lay a belt beside it" if b.out[b.recipe] >= D.OUT_CAP else ""]
		K.SMELTER: return "%d ore waiting, %d plates%s" % [b.inv[0] + b.inv[1], b.out[2] + b.out[3], "  ·  full: drag a belt out of it" if b.out[2] + b.out[3] >= D.OUT_CAP else "  ·  drag from here to where the plates should go"]
		K.PRESS: return "%d iron plates in, %d ammo ready  ·  drag to a GUN TOWER" % [b.inv[2], b.out[4]]
		K.FACTORY: return "%s  ·  %d/%d iron  %s ·  click or R: another bot" % [D.BOT_NAMES[b.recipe], b.inv[2], D.BOT_IRON[b.recipe], "%d/%d copper " % [b.inv[3], D.BOT_COPPER[b.recipe]] if int(D.BOT_COPPER[b.recipe]) > 0 else ""]
		K.TURRET: return "%d / %d shots" % [b.n, D.TURRET_SHOTS]
		K.TESLA: return "%d / %d zaps" % [b.n, D.TESLA_CAP]
		K.CORE: return "%d / %d hp  ·  a plate is 1 metal, two ore are 1" % [b.hp, D.HP[0]]
	return str(D.ABOUT[b.kind])
