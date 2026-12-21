class_name ResultsScreen
extends Control
## The end of a match (the results phase, after the slow motion): who won,
## a podium with the top three (their bodies in their colours, hats, names
## and frags), the full ranking, and an award card for every player
## (MatchStats: everyone gets a moment), revealed one by one with the
## `award` sound. Laid out for 1280x720; nothing to press, so mouse,
## keyboard and gamepad players just watch (emotes still work: they pop up
## on the player's card).

const Preview = preload("res://scripts/ui/player_preview.gd")

const BG := Color(0.025, 0.03, 0.045, 0.88)
const W := 1240.0
const H := 700.0
const PODIUM_SCALE := 2.0
## Podium steps in the sprite (240x120): [centre x, top y] for 1st, 2nd, 3rd.
const STEPS := [Vector2(120, 26), Vector2(45, 50), Vector2(195, 68)]
const PODIUM_AT := Vector2(70, 222)
const FIGURE := 1.5
const CARD_GAP := 12.0
const REVEAL_START := 1.1
const REVEAL_STEP := 0.32
const GOLD := Color("#ffd24a")

var arena: Node
var _content: Control
var _backdrop: ColorRect
var _title: Label
var _timer: Label
var _party_hint: Label
var _podium: PodiumFx
var _ranking: VBoxContainer
var _cards: HBoxContainer
var _card_by_id := {}  # player id -> card
var _open := false
var _built_rows := -1
var _fade: Tween
var _reveal: Tween

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop = ColorRect.new()
	_backdrop.color = BG
	_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_backdrop)
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_content = Control.new()
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.size = Vector2(W, H)
	add_child(_content)
	visible = false

func is_open() -> bool:
	return _open

## Opens the screen for the RESULTS the loop holds (MatchLoop.results).
func open(winner: int) -> void:
	_open = true
	visible = true
	_build(winner)
	modulate.a = 0.0
	if _fade != null:
		_fade.kill()
	_fade = create_tween().set_ignore_time_scale(true)
	_fade.tween_property(self, "modulate:a", 1.0, 0.25)
	Audio.flat("results", -2.0)

func close() -> void:
	if not _open:
		return
	_open = false
	if _fade != null:
		_fade.kill()
	if _reveal != null:
		_reveal.kill()
	_fade = create_tween().set_ignore_time_scale(true)
	_fade.tween_property(self, "modulate:a", 0.0, 0.2)
	_fade.tween_callback(func() -> void: visible = false)

## RESULTS arrived (or changed) while open: rebuild.
func refresh() -> void:
	if _open:
		_build(int(arena.get("loop").get("winner")))

## An emote by `id`: a bubble on its card. False when it has no card here.
func emote(id: int, n: int) -> bool:
	var card: Control = _card_by_id.get(id)
	if not _open or card == null or not is_instance_valid(card):
		return false
	for c in card.get_children():
		if c.has_meta("emote"):
			c.queue_free()
	var b := TextureRect.new()
	b.texture = Emotes.texture(n)
	b.set_meta("emote", true)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.size = Vector2(56, 56)
	b.position = Vector2(card.size.x - 40, -30)
	b.pivot_offset = Vector2(10, 50)
	b.scale = Vector2.ZERO
	card.add_child(b)
	var tw := b.create_tween()
	tw.tween_property(b, "scale", Vector2.ONE * 1.15, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(b, "scale", Vector2.ONE, 0.08)
	tw.tween_interval(Emotes.SHOW_TIME - 0.45)
	tw.tween_property(b, "modulate:a", 0.0, 0.25)
	tw.tween_callback(b.queue_free)
	return true

# --- Building ------------------------------------------------------------------

func _rows() -> Array:
	var loop: Node = arena.get("loop")
	var rows: Array = loop.get("results") if loop != null else []
	if not rows.is_empty():
		return rows
	# No RESULTS yet: rank who is here by the mode's score, no awards.
	var view := _view()
	var list: Array = (arena.get("players") as Dictionary).values()
	list.sort_custom(func(a: Player, b: Player) -> bool:
		var sa := view.score_of(a) if view != null else a.kills
		var sb := view.score_of(b) if view != null else b.kills
		return sa > sb or (sa == sb and (a.kills > b.kills or (a.kills == b.kills and a.deaths < b.deaths))))
	var out := []
	for p: Player in list:
		var team := view.team_of(p.id) if view != null else GameMode.NO_TEAM
		var shade: int = int((view.teams.get(p.id, [0, 0]) as Array)[1]) if team != GameMode.NO_TEAM else p.color_index
		out.append([p.id, p.player_name, shade, p.hat, p.is_bot, p.kills, p.deaths, -1, 0.0, team,
			view.score_of(p) if view != null else p.kills])
	return out

func _view() -> ModeView:
	return arena.get("modes") as ModeView

func _mode() -> String:
	return str(arena.get("mode"))

func _build(winner: int) -> void:
	for c in _content.get_children():
		c.queue_free()
	_card_by_id.clear()
	if _reveal != null:
		_reveal.kill()
	var rows := _rows()
	var me := Net.local_id
	# Header: the mode's winner line (ModeHud: "RED TEAM WINS" in TDM).
	var view := _view()
	var win_team := _win_team(rows, winner)
	var title: String = arena.get("hud").call("winner_text", winner)
	var wcolor := UiTheme.TEXT
	if win_team != GameMode.NO_TEAM:
		wcolor = GameMode.TEAM_TINT[win_team].lerp(Color.WHITE, 0.15)
	else:
		for r: Array in rows:
			if int(r[0]) == winner:
				wcolor = _row_color(r).lerp(Color.WHITE, 0.2)
		if winner == me and winner >= 0 and _mode() != "tdm":
			title = "YOU WIN!"
	_title = _label(title, 52, wcolor, 10)
	_title.add_theme_font_override("font", UiTheme.display_font())
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.size = Vector2(W, 70)
	_title.position = Vector2(0, 4)
	var close := _close_line(rows, winner, me, view)
	_build_subtitle(view, close)
	if Settings.automated():
		print("[results] id=%d title=%s close=%s" % [me, title, close if close != "" else "-"])
	_timer = _label("", 17, UiTheme.ACCENT_2, 4)
	_timer.add_theme_font_override("font", UiTheme.bold_font())
	_timer.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_timer.size = Vector2(300, 26)
	_timer.position = Vector2(W - 310, 18)
	# In a party: the way back (the pause menu's leave button, Party.leave_game).
	_party_hint = _label("", 14, UiTheme.MUTED, 4)
	_party_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_party_hint.size = Vector2(300, 22)
	_party_hint.position = Vector2(W - 310, 44)
	_build_podium(rows)
	_build_ranking(rows, me)
	_build_cards(rows, me)
	_built_rows = rows.size()
	_layout()

func _label(text: String, size_px: int, color: Color, outline := 0) -> Label:
	var l := UiTheme.label(text, size_px, color, outline)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.add_child(l)
	return l

static func _color(i: int) -> Color:
	return Player.COLORS[posmod(i, Player.COLORS.size())]

## A row's colour: its team shade in team modes, else its palette colour.
static func _row_color(r: Array) -> Color:
	var team := int(r[9])
	if team != GameMode.NO_TEAM:
		return GameMode.team_color(team, int(r[2]))
	return _color(int(r[2]))

## The winning team (team modes), from the winner's row or the mode view.
func _win_team(rows: Array, winner: int) -> int:
	if _mode() != "tdm":
		return GameMode.NO_TEAM
	var view := _view()
	if view != null and view.win_team != GameMode.NO_TEAM:
		return view.win_team
	for r: Array in rows:
		if int(r[0]) == winner:
			return int(r[9])
	return GameMode.NO_TEAM

## On a loss, how close you came, for the end of the subtitle: "you 2nd ·
## 2 frags short of Vex" ("" when you won, drew or weren't in the match).
func _close_line(rows: Array, winner: int, me: int, view: ModeView) -> String:
	var place := -1
	for i in range(rows.size()):
		if int(rows[i][0]) == me:
			place = i
	if place < 0 or winner < 0 or winner == me:
		return ""
	var mine: Array = rows[place]
	if _mode() == "tdm":
		if view == null or int(mine[9]) == GameMode.NO_TEAM or int(mine[9]) == view.win_team:
			return ""
		var gap := int(view.team_score[view.win_team]) - int(view.team_score[int(mine[9])])
		return "your team lost by %d frag%s" % [gap, "" if gap == 1 else "s"] if gap > 0 else ""
	var top: Array = rows[0]
	for r: Array in rows:
		if int(r[0]) == winner:
			top = r
	var gap := int(top[10]) - int(mine[10])
	var unit: String = {"gun": "gun", "koth": "hill point"}.get(_mode(), "frag")
	var head := "you %s" % _ordinal(place + 1)
	if gap <= 0:
		return "%s · level with %s, lost on the tiebreak" % [head, str(top[1])]
	return "%s · %d %s%s short of %s" % [head, gap, unit, "" if gap == 1 else "s", str(top[1])]

static func _ordinal(n: int) -> String:
	var suffix := "th"
	if n % 100 < 11 or n % 100 > 13:
		suffix = {1: "st", 2: "nd", 3: "rd"}.get(n % 10, "th")
	return "%d%s" % [n, suffix]

## Mode · map · the goal, or the final team score in Team Deathmatch; on a
## loss, then how close you came (`close`, in the accent colour).
func _build_subtitle(view: ModeView, close := "") -> void:
	var mode := _mode()
	var m: MapData = arena.get("map")
	var limit := int(arena.get("frag_limit"))
	var parts := [["%s  ·  %s  ·  " % [Settings.MODE_NAMES.get(mode, mode), m.name if m else ""], UiTheme.MUTED]]
	match mode:
		"tdm":
			var score: Array = view.team_score if view != null else [0, 0]
			parts.append(["RED %d" % int(score[0]), GameMode.TEAM_TINT[GameMode.RED].lerp(Color.WHITE, 0.2)])
			parts.append(["  :  ", UiTheme.MUTED])
			parts.append(["%d BLUE" % int(score[1]), GameMode.TEAM_TINT[GameMode.BLUE].lerp(Color.WHITE, 0.2)])
		"gun": parts.append(["%d guns, a kill with each" % limit, UiTheme.MUTED])
		"koth": parts.append(["first to %d hill points" % limit, UiTheme.MUTED])
		_: parts.append(["first to %d frags" % limit, UiTheme.MUTED])
	if close != "":
		parts.append(["  ·  ", UiTheme.MUTED])
		parts.append([close, UiTheme.ACCENT_2])
	var line := HBoxContainer.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.alignment = BoxContainer.ALIGNMENT_CENTER
	line.add_theme_constant_override("separation", 0)
	line.size = Vector2(W, 26)
	line.position = Vector2(0, 74)
	for p: Array in parts:
		line.add_child(UiTheme.label(str(p[0]), 18 if p[1] != UiTheme.MUTED else 17, p[1], 4))
	_content.add_child(line)

## The line under a podium name: frags, the gun tier or hill points.
func _score_line(r: Array) -> String:
	var kills := int(r[5])
	var frags := "%d frag%s" % [kills, "" if kills == 1 else "s"]
	match _mode():
		"gun":
			var view := _view()
			var total := view.tier_weapons.size() if view != null else 0
			return "gun %d/%d  ·  %s" % [int(r[10]) + 1, total, frags]
		"koth":
			return "%d point%s  ·  %s" % [int(r[10]), "" if int(r[10]) == 1 else "s", frags]
	return frags

func _build_podium(rows: Array) -> void:
	_podium = PodiumFx.new()
	_podium.position = PODIUM_AT
	_podium.size = Vector2(240, 120) * PODIUM_SCALE
	_content.add_child(_podium)
	# Team Deathmatch: the winning team's best three.
	var loop: Node = arena.get("loop")
	var win_team := _win_team(rows, int(loop.get("winner")) if loop != null else -1)
	if win_team != GameMode.NO_TEAM:
		rows = rows.filter(func(r: Array) -> bool: return int(r[9]) == win_team)
	var colors := []
	for r: Array in rows.slice(0, 3):
		colors.append(_row_color(r))
	var order := [2, 1, 0]  # third, second, first drop in
	for k in range(order.size()):
		var place: int = order[k]
		if place >= rows.size():
			continue
		var r: Array = rows[place]
		var step: Vector2 = STEPS[place]
		var top := PODIUM_AT + step * PODIUM_SCALE
		var holder := Control.new()
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.size = Vector2(170, 150)
		holder.position = Vector2(top.x - 85, top.y - 150)
		_content.add_child(holder)
		var fig: Control = Preview.new()
		fig.set("color_index", int(r[2]) if int(r[9]) == GameMode.NO_TEAM else 0)
		if int(r[9]) != GameMode.NO_TEAM:
			fig.set("tint", _row_color(r))
		fig.set("hat", int(r[3]))
		fig.set("zoom", FIGURE)
		fig.set("show_ring", false)
		fig.size = Vector2(90, 76)
		fig.position = Vector2(40, 74)
		holder.add_child(fig)
		var col := _row_color(r).lerp(Color.WHITE, 0.3)
		var name_l := UiTheme.bold(str(r[1]), 20 if place == 0 else 18, col, 5)
		name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_l.clip_text = true
		name_l.size = Vector2(170, 26)
		name_l.position = Vector2(0, 32)
		holder.add_child(name_l)
		var frags := UiTheme.label(_score_line(r), 14, UiTheme.TEXT, 4)
		frags.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		frags.size = Vector2(170, 20)
		frags.position = Vector2(0, 56)
		holder.add_child(frags)
		if place == 0:
			var crown := TextureRect.new()
			crown.texture = Fx.tex("crown")
			crown.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			crown.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			crown.size = Vector2(44, 38)
			crown.position = Vector2(63, -6)
			holder.add_child(crown)
		# Drop in, bounce.
		holder.modulate.a = 0.0
		var home := holder.position
		holder.position = home + Vector2(0, -70)
		var tw := holder.create_tween().set_ignore_time_scale(true)
		tw.tween_interval(0.2 + k * 0.26)
		tw.tween_property(holder, "modulate:a", 1.0, 0.12)
		tw.parallel().tween_property(holder, "position", home, 0.42).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
		if place == 0:
			tw.tween_callback(func() -> void:
				if is_instance_valid(_podium):
					_podium.burst(colors))

func _build_ranking(rows: Array, me: int) -> void:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", UiTheme.box(Color(0.07, 0.08, 0.11, 0.92), UiTheme.PANEL_EDGE, 12, 1, 12))
	panel.position = Vector2(700, 112)
	panel.custom_minimum_size = Vector2(520, 0)
	_content.add_child(panel)
	_ranking = VBoxContainer.new()
	_ranking.add_theme_constant_override("separation", 2)
	panel.add_child(_ranking)
	# The mode's column (Gun Game tier, hill points) before frags and deaths.
	var mode := _mode()
	var extra := "TIER" if mode == "gun" else ("POINTS" if mode == "koth" else "")
	var view := _view()
	var tiers := view.tier_weapons.size() if view != null else 0
	var font := 18 if rows.size() <= 5 else (16 if rows.size() <= 7 else 15)
	var teams := mode == "tdm"
	_ranking.add_child(_rank_row("#", "PLAYER", extra, "FRAGS", "DEATHS", null, UiTheme.MUTED, false, false, 14))
	var team_order: Array = []
	if teams:
		for r: Array in rows:
			if not team_order.has(int(r[9])):
				team_order.append(int(r[9]))
	for team: int in (team_order if teams else [-1]):
		if teams:
			var score: Array = view.team_score if view != null else [0, 0]
			_ranking.add_child(_team_header(team, int(score[team - 1]) if team > 0 else 0))
		for i in range(rows.size()):
			var r: Array = rows[i]
			if teams and int(r[9]) != team:
				continue
			var award := int(r[7])
			var icon: Texture2D = Fx.tex(MatchStats.sprite(award)) if award >= 0 else null
			var extra_text := ""
			match mode:
				"gun": extra_text = "%d/%d" % [int(r[10]) + 1, tiers]
				"koth": extra_text = str(r[10])
			_ranking.add_child(_rank_row(str(i + 1), str(r[1]), extra_text, str(r[5]), str(r[6]), icon,
				_row_color(r).lerp(Color.WHITE, 0.3), int(r[0]) == me, bool(r[4]), font))

## Team Deathmatch: a team's name, emblem and score above its players.
func _team_header(team: int, score: int) -> Control:
	var h := HBoxContainer.new()
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_theme_constant_override("separation", 8)
	var emblem := TextureRect.new()
	emblem.texture = Fx.tex("team_red" if team == GameMode.RED else "team_blue")
	emblem.custom_minimum_size = Vector2(24, 24)
	emblem.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	emblem.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	h.add_child(emblem)
	var tint: Color = GameMode.TEAM_TINT[clampi(team, 0, 2)]
	var n := UiTheme.label("%s TEAM" % GameMode.TEAM_NAMES[clampi(team, 0, 2)], 17, tint.lerp(Color.WHITE, 0.2), 3)
	n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(n)
	var sc := UiTheme.label(str(score), 18, Color.WHITE, 3)
	sc.custom_minimum_size.x = 60
	sc.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h.add_child(sc)
	return h

func _rank_row(pos: String, pname: String, extra: String, frags: String, deaths: String, icon: Texture2D,
		color: Color, mine: bool, bot: bool, font: int) -> Control:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", UiTheme.box(Color(1, 1, 1, 0.09) if mine else Color.TRANSPARENT,
		UiTheme.ACCENT_2 if mine else Color.TRANSPARENT, 6, 1 if mine else 0, 2))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	panel.add_child(row)
	var header := color == UiTheme.MUTED
	var p := UiTheme.label(pos, font, UiTheme.MUTED if header else (GOLD if pos == "1" else UiTheme.TEXT))
	p.custom_minimum_size.x = 26
	row.add_child(p)
	var ic := TextureRect.new()
	ic.custom_minimum_size = Vector2(24, 24)
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ic.texture = icon
	row.add_child(ic)
	var n := UiTheme.label(pname, font, color)
	n.clip_text = true
	n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(n)
	if bot:
		var tag := UiTheme.label("BOT", 12, UiTheme.MUTED)
		tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(tag)
	var cols := [frags, deaths]
	if extra != "":
		cols.push_front(extra)
	for i in range(cols.size()):
		var gold := extra != "" and i == 0 and not header
		var l := UiTheme.label(str(cols[i]), font, UiTheme.MUTED if header else (ModeView.GOLD if gold else UiTheme.TEXT))
		l.custom_minimum_size.x = 70
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(l)
	return panel

func _build_cards(rows: Array, me: int) -> void:
	_cards = HBoxContainer.new()
	_cards.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cards.alignment = BoxContainer.ALIGNMENT_CENTER
	_cards.add_theme_constant_override("separation", int(CARD_GAP))
	_cards.size = Vector2(W, 226)
	_cards.position = Vector2(0, 468)
	_content.add_child(_cards)
	var n := maxi(1, rows.size())
	var w := minf(178.0, (W - (n - 1) * CARD_GAP) / n)
	_reveal = create_tween().set_ignore_time_scale(true)
	_reveal.tween_interval(REVEAL_START)
	for i in range(rows.size()):
		var r: Array = rows[i]
		var card := _card(r, w, int(r[0]) == me)
		_cards.add_child(card)
		_card_by_id[int(r[0])] = card
		card.modulate.a = 0.0
		card.pivot_offset = Vector2(w / 2.0, 113)
		card.scale = Vector2.ONE * 0.6
		var pitch := 1.0 + i * 0.05
		_reveal.tween_callback(func() -> void:
			if not is_instance_valid(card):
				return
			var tw := card.create_tween().set_ignore_time_scale(true)
			tw.tween_property(card, "modulate:a", 1.0, 0.12)
			tw.parallel().tween_property(card, "scale", Vector2.ONE, 0.32).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			Audio.flat("award", -5.0, 0.0, pitch))
		_reveal.tween_interval(REVEAL_STEP)

func _card(r: Array, w: float, mine: bool) -> Control:
	var award := int(r[7])
	var col := _row_color(r)
	var wrap := Control.new()
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.custom_minimum_size = Vector2(w, 226)
	wrap.size = Vector2(w, 226)
	var card := PanelContainer.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(card)
	card.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var style := UiTheme.box(Color(0.075, 0.085, 0.115, 0.97), UiTheme.ACCENT_2 if mine else col.darkened(0.15), 12, 3 if mine else 2, 8)
	style.shadow_color = Color(0, 0, 0, 0.45)
	style.shadow_size = 6
	card.add_theme_stylebox_override("panel", style)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 3)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	card.add_child(v)
	var icon := TextureRect.new()
	icon.texture = Fx.tex(MatchStats.sprite(award if award >= 0 else MatchStats.Award.TRIED))
	icon.custom_minimum_size = Vector2(0, 70)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	v.add_child(icon)
	var title_text: String = MatchStats.title(award).to_upper() if award >= 0 else "—"
	# The widest titles (SHARPSHOOTER) step down a size to fit the card
	# (its content width is w less 2 x 12 margin and the border).
	var title_px := 15 if w > 150 else 13
	while title_px > 10 and UiTheme.display_font().get_string_size(title_text, HORIZONTAL_ALIGNMENT_LEFT, -1, title_px).x > w - 34.0:
		title_px -= 1
	var title := UiTheme.display(title_text, title_px, GOLD, 3)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.clip_text = true
	v.add_child(title)
	var pname := UiTheme.bold(str(r[1]), 17 if w > 150 else 15, col.lerp(Color.WHITE, 0.3), 3)
	pname.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pname.clip_text = true
	v.add_child(pname)
	var stat := UiTheme.label(MatchStats.stat_text(award, float(r[8])) if award >= 0 else "", 15 if w > 150 else 14, UiTheme.TEXT)
	stat.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stat.clip_text = true
	v.add_child(stat)
	var blurb := UiTheme.label(MatchStats.blurb(award) if award >= 0 else "", 12, UiTheme.MUTED)
	blurb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	blurb.custom_minimum_size = Vector2(w - 20, 0)
	v.add_child(blurb)
	if mine:
		var tag := PanelContainer.new()
		tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tag.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.ACCENT_2, Color.TRANSPARENT, 5, 0, 1))
		tag.add_child(UiTheme.bold("YOU", 12, Color(0.08, 0.08, 0.1)))
		tag.position = Vector2(-6, -10)
		wrap.add_child(tag)
	return wrap

func _layout() -> void:
	_content.position = ((size - Vector2(W, H)) / 2.0).floor()

func _process(_delta: float) -> void:
	if not visible:
		return
	_layout()
	var loop: Node = arena.get("loop")
	if _timer != null and loop != null and int(arena.get("phase")) == MatchServer.Phase.ENDED:
		_timer.text = "MAP VOTE IN %d" % ceili(float(loop.get("phase_left")))
	elif _timer != null:
		_timer.text = ""
	if _party_hint != null:
		_party_hint.text = "%s · %s" % ["START" if Pad.using_pad else "ESC", Party.leave_label("")] if Party.active() else ""

## The podium sprite and a confetti burst over the winner.
class PodiumFx extends Control:
	var _bits: Array = []  # [pos, vel, color, spin, angle, life]
	var _tex: Texture2D = Fx.tex("podium")

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func burst(colors: Array) -> void:
		var rng := Fx.rng
		var palette: Array = colors.duplicate()
		palette.append(Color("#ffd24a"))
		palette.append(Color.WHITE)
		var origin := Vector2(120, 10) * ResultsScreen.PODIUM_SCALE
		for i in range(70):
			var a := rng.randf_range(-PI * 0.95, -PI * 0.05)
			_bits.append([origin + Vector2(rng.randf_range(-30, 30), 0), Vector2.RIGHT.rotated(a) * rng.randf_range(160, 520),
				palette[rng.randi() % palette.size()], rng.randf_range(-12, 12), rng.randf() * TAU, rng.randf_range(1.6, 2.6)])
		Audio.flat("kill_pop", -10.0)

	func _process(delta: float) -> void:
		var i := 0
		while i < _bits.size():
			var b: Array = _bits[i]
			b[5] = float(b[5]) - delta
			if float(b[5]) <= 0.0:
				_bits.remove_at(i)
				continue
			var v: Vector2 = b[1]
			v.y += 520.0 * delta
			v *= 1.0 - 1.6 * delta
			b[1] = v
			b[0] = (b[0] as Vector2) + v * delta
			b[4] = float(b[4]) + float(b[3]) * delta
			i += 1
		queue_redraw()

	func _draw() -> void:
		draw_texture_rect(_tex, Rect2(Vector2.ZERO, size), false)
		for b: Array in _bits:
			var c: Color = b[2]
			draw_set_transform(b[0], float(b[4]), Vector2(1.0, 0.55 + 0.45 * absf(sin(float(b[4]) * 2.0))))
			draw_rect(Rect2(-4, -3, 8, 6), Color(c, clampf(float(b[5]), 0.0, 1.0)))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
