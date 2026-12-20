class_name ModeHud
extends Control
## The game mode's part of the in-match HUD (hud.gd adds it): the mode
## banner, the team score bar flanking the clock (Team Deathmatch), your
## tier in stars and the leader's (Gun Game), hill points and status with
## an off-screen arrow to the live hill (King of the Hill), plus the goal
## line under the clock, the results title and the scoreboard sections
## (grouped by team, with the mode's score column). Reads ModeView.

const BAR_WIDTH := 120.0
const ARROW_MARGIN := 46.0
## Gun Game tier stars: size and gap in px (a hand-tuning knob, see docs/playtest/hardline.md).
const STAR_SIZE := 20.0
const STAR_GAP := 2

var arena: Node  # arena.gd
var hud: Node  # hud.gd (its scoreboard rows are reused)
var _mode := ""
var _banner_icon: TextureRect
var _banner_label: Label
var _info: PanelContainer
var _info_head: Label
var _stars: HBoxContainer
var _info_body: Label
var _info_status: Label
var _team_panels: Array[PanelContainer] = []
var _team_scores: Array[Label] = []
var _team_bars: Array[ProgressBar] = []
var _star_tex: Texture2D
var _flag_tex: Texture2D
var _t := 0.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_star_tex = Fx.tex("star")
	_flag_tex = Fx.tex("hill_flag")
	_mode = str(arena.get("mode"))
	_build_banner()
	_build_info()
	if _mode == "tdm":
		_build_team_bar()

func _view() -> ModeView:
	return arena.get("modes") as ModeView

## Global rects of its panels (banner, standing, team bars) for the
## gunfire chevrons to stay clear of.
func panel_rects() -> Array[Rect2]:
	var out: Array[Rect2] = []
	var nodes: Array[Control] = []
	if _banner_icon != null:
		nodes.append(_banner_icon.get_parent() as Control)
	if _info != null:
		nodes.append(_info)
	for p: PanelContainer in _team_panels:
		nodes.append(p)
	for c: Control in nodes:
		if c != null and c.is_visible_in_tree():
			out.append(c.get_global_rect())
	return out

## Sudden death after a tied finish (ModeView.overtime).
func in_overtime() -> bool:
	var view := _view()
	return view != null and view.overtime

## The mode id this HUD was built for ("ffa", "tdm", "gun", "koth").
func mode() -> String:
	return _mode

## Where the top-left column (the banner, then the info panel when shown)
## ends: other HUD parts stack below it.
func left_column_end() -> float:
	if _info != null and _info.visible:
		return _info.position.y + _info.size.y
	if _banner_icon != null:
		var banner := _banner_icon.get_parent() as Control
		return banner.position.y + banner.size.y
	return 0.0

# --- Building --------------------------------------------------------------------

func _build_banner() -> void:
	var h := HBoxContainer.new()
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_theme_constant_override("separation", 8)
	_banner_icon = TextureRect.new()
	_banner_icon.texture = Fx.tex("mode_%s" % _mode)
	_banner_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_banner_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_banner_icon.custom_minimum_size = Vector2(30, 30)
	h.add_child(_banner_icon)
	_banner_label = UiTheme.display(str(Settings.MODE_NAMES.get(_mode, _mode)).to_upper(), 16, UiTheme.TEXT, 4)
	_banner_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(_banner_label)
	add_child(h)
	h.position = Vector2(16, 36)

func _build_info() -> void:
	_info = PanelContainer.new()
	_info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := UiTheme.box(UiTheme.HUD_PANEL, UiTheme.HUD_EDGE, 8, 0, 7)
	box.content_margin_left = 12
	box.content_margin_right = 14
	box.border_width_left = 3
	box.border_color = Color(UiTheme.ACCENT_2, 0.8)
	_info.add_theme_stylebox_override("panel", box)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 3)
	_info.add_child(v)
	_info_head = UiTheme.display("", 18, UiTheme.ACCENT_2, 3)
	v.add_child(_info_head)
	_stars = HBoxContainer.new()
	_stars.add_theme_constant_override("separation", STAR_GAP)
	_stars.visible = _mode == "gun"
	v.add_child(_stars)
	_info_body = UiTheme.label("", 13, UiTheme.TEXT, 3)
	v.add_child(_info_body)
	_info_status = UiTheme.bold("", 14, UiTheme.TEXT, 3)
	v.add_child(_info_status)
	add_child(_info)
	_info.position = Vector2(16, 70)
	_info.visible = false

func _build_team_bar() -> void:
	for team in [GameMode.RED, GameMode.BLUE]:
		var panel := PanelContainer.new()
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var tint: Color = GameMode.TEAM_TINT[team]
		panel.add_theme_stylebox_override("panel", UiTheme.box(Color(tint.darkened(0.7), 0.75), Color(tint, 0.8), 8, 2, 6))
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 8)
		panel.add_child(h)
		var emblem := TextureRect.new()
		emblem.texture = Fx.tex("team_red" if team == GameMode.RED else "team_blue")
		emblem.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		emblem.custom_minimum_size = Vector2(32, 32)
		var score := UiTheme.display("0", 28, Color.WHITE, 5)
		score.custom_minimum_size.x = 44
		score.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var bar := ProgressBar.new()
		bar.custom_minimum_size = Vector2(BAR_WIDTH, 10)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.show_percentage = false
		bar.add_theme_stylebox_override("background", UiTheme.box(Color(0, 0, 0, 0.55), Color.TRANSPARENT, 4, 0, 0))
		bar.add_theme_stylebox_override("fill", UiTheme.box(tint, Color.TRANSPARENT, 4, 0, 0))
		if team == GameMode.BLUE:
			bar.fill_mode = ProgressBar.FILL_END_TO_BEGIN
			for c: Control in [bar, score, emblem]:
				h.add_child(c)
		else:
			for c: Control in [emblem, score, bar]:
				h.add_child(c)
		add_child(panel)
		panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
		panel.reset_size()
		var w := panel.get_combined_minimum_size().x
		panel.position = Vector2(size.x / 2.0 + (-80.0 - w if team == GameMode.RED else 80.0), 10.0)
		_team_panels.append(panel)
		_team_scores.append(score)
		_team_bars.append(bar)

# --- Frame -----------------------------------------------------------------------

func _process(delta: float) -> void:
	_t += delta
	var view := _view()
	if view == null:
		return
	var me: Player = arena.get("local_player")
	match _mode:
		"tdm": _update_teams(view, me)
		"gun": _update_gun(view, me)
		"koth": _update_koth(view, me)
		_: _update_ffa(view, me)
	_info_body.visible = _info_body.text != ""
	_info_status.visible = _info_status.text != ""
	_info.size = _info.get_combined_minimum_size()  # shrinks when a line goes
	queue_redraw()

func _update_teams(view: ModeView, me: Player) -> void:
	for i in range(_team_panels.size()):
		var panel := _team_panels[i]
		var w := panel.get_combined_minimum_size().x
		panel.position = Vector2(size.x / 2.0 + (-80.0 - w if i == 0 else 80.0), 10.0)
		_team_scores[i].text = str(view.team_score[i])
		_team_bars[i].value = 100.0 * clampf(float(view.team_score[i]) / maxf(1.0, view.limit), 0.0, 1.0)
		var mine := me != null and view.team_of(me.id) == i + 1
		panel.modulate = Color(1, 1, 1, 1.0 if mine or me == null else 0.85)
	_info.visible = me != null and view.team_of(me.id) != GameMode.NO_TEAM
	if _info.visible:
		var team := view.team_of(me.id)
		_info_head.text = "%s TEAM" % GameMode.TEAM_NAMES[team]
		_info_head.add_theme_color_override("font_color", GameMode.TEAM_TINT[team].lerp(Color.WHITE, 0.25))
		_info_body.text = "Friendly fire off · %d players" % view.team_players(team).size()
		_info_status.text = ""

func _update_ffa(view: ModeView, me: Player) -> void:
	_info.visible = me != null
	if not _info.visible:
		return
	var rank := 1
	for p: Player in arena.call("all_players"):
		if p != me and view.score_of(p) > view.score_of(me):
			rank += 1
	_info_head.text = "%d FRAG%s" % [me.kills, "" if absi(me.kills) == 1 else "S"]
	_info_body.text = "Place %d of %d · first to %d" % [rank, (arena.get("players") as Dictionary).size(), view.limit]
	_info_status.text = ""

func _update_gun(view: ModeView, me: Player) -> void:
	_info.visible = me != null and not view.tier_weapons.is_empty()
	if not _info.visible:
		return
	var tier := view.tier_of(me.id)
	var total := view.tier_weapons.size()
	_info_head.text = "TIER %d / %d · %s" % [tier + 1, total, Weapons.def(view.tier_weapon(tier)).name]
	_sync_stars(total, tier)
	var lead := _leader(view)
	var next := "Next: %s" % Weapons.def(view.tier_weapon(tier + 1)).name if tier < total - 1 else "Final weapon: a kill wins"
	_info_body.text = next
	if lead != null and lead != me:
		_info_status.text = "Leader: %s · tier %d" % [lead.player_name, view.tier_of(lead.id) + 1]
		_info_status.add_theme_color_override("font_color", UiTheme.MUTED)
	elif lead == me:
		_info_status.text = "You lead"
		_info_status.add_theme_color_override("font_color", ModeView.GOLD)
	else:
		_info_status.text = ""

func _sync_stars(total: int, tier: int) -> void:
	while _stars.get_child_count() < total:
		var s := TextureRect.new()
		s.texture = _star_tex
		s.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		s.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		s.custom_minimum_size = Vector2(STAR_SIZE, STAR_SIZE)
		_stars.add_child(s)
	for i in range(_stars.get_child_count()):
		var s := _stars.get_child(i) as TextureRect
		s.visible = i < total
		if i < tier:
			s.modulate = Color(1, 1, 1, 1)
		elif i == tier:
			s.modulate = Color(1, 1, 1, 0.55 + 0.45 * sin(_t * 5.0))
		else:
			s.modulate = Color(0.3, 0.32, 0.38, 0.7)

func _update_koth(view: ModeView, me: Player) -> void:
	_info.visible = me != null
	if not _info.visible:
		return
	var mine := int(view.points.get(me.id, 0))
	_info_head.text = "HILL %d / %d" % [mine, view.limit]
	var lead := _leader(view)
	var body := "Hill moves in %d s" % ceili(view.hill_move_in())
	if lead != null and lead != me:
		body = "%s leads with %d · %s" % [lead.player_name, int(view.points.get(lead.id, 0)), body]
	_info_body.text = body
	var on := view.hill_rect().has_point(me.global_position) and me.alive
	var status := "Go to the hill"
	var color := ModeView.HILL_COLOR
	if view.holder == ModeKoth.CONTESTED:
		status = "CONTESTED" if on else "Hill contested"
		color = ModeView.CONTEST_COLOR
	elif view.holder == me.id:
		status = "HOLDING · +1 a second"
		color = ModeView.MINE_COLOR
	elif view.holder >= 0:
		status = "%s holds the hill" % arena.call("player_name", view.holder)
		color = UiTheme.ACCENT
	_info_status.text = status
	_info_status.add_theme_color_override("font_color", color)

## The best scorer (null while nobody has scored).
func _leader(view: ModeView) -> Player:
	var best: Player = null
	for p: Player in arena.call("all_players"):
		if best == null or view.score_of(p) > view.score_of(best) or (view.score_of(p) == view.score_of(best) and p.kills > best.kills):
			best = p
	return best if best != null and view.score_of(best) > 0 else null

## King of the Hill: an arrow at the screen edge toward the live hill
## when it is off screen.
func _draw() -> void:
	var view := _view()
	if view == null or _mode != "koth":
		return
	var r := view.hill_rect()
	if not r.has_area():
		return
	var xf: Transform2D = get_viewport().get_canvas_transform()
	var screen := Rect2(Vector2.ZERO, size)
	var at: Vector2 = xf * r.get_center()
	var on_screen := screen.grow(-20.0).intersects(Rect2(xf * r.position, xf.basis_xform(r.size)))
	if on_screen:
		return
	var centre := size / 2.0
	var dir := (at - centre).normalized()
	var inner := screen.grow(-ARROW_MARGIN)
	# Where the ray from the centre leaves the inner rect.
	var k := INF
	if absf(dir.x) > 0.001:
		k = minf(k, ((inner.end.x if dir.x > 0.0 else inner.position.x) - centre.x) / dir.x)
	if absf(dir.y) > 0.001:
		k = minf(k, ((inner.end.y if dir.y > 0.0 else inner.position.y) - centre.y) / dir.y)
	var p := centre + dir * k
	var pulse := 0.5 + 0.5 * sin(_t * 5.0)
	var c := ModeView.HILL_COLOR
	if view.holder == ModeKoth.CONTESTED:
		c = ModeView.CONTEST_COLOR
	var side := dir.orthogonal()
	var tip := p + dir * (14.0 + 4.0 * pulse)
	draw_colored_polygon(PackedVector2Array([tip, p - dir * 6.0 + side * 13.0, p - dir * 6.0 - side * 13.0]), Color(c, 0.95))
	var fs := _flag_tex.get_size() * 0.7
	draw_texture_rect(_flag_tex, Rect2(p - dir * 30.0 - fs / 2.0, fs), false)

# --- Text for hud.gd -------------------------------------------------------------

## The line under the clock.
func goal_text() -> String:
	var view := _view()
	if view == null:
		return ""
	if view.overtime:
		return "OVERTIME · %s" % view.overtime_rule()
	match _mode:
		"tdm":
			var diff: int = view.team_score[0] - view.team_score[1]
			var lead := "Teams tied" if diff == 0 else "%s leads by %d" % ["Red" if diff > 0 else "Blue", absi(diff)]
			return "First team to %d · %s" % [view.limit, lead]
		"gun":
			var last := view.tier_weapon(view.tier_weapons.size() - 1)
			return "%d guns · a %s kill wins" % [view.tier_weapons.size(), str(Weapons.def(last).name).to_lower()]
		"koth":
			return "First to %d hill points · hold the zone alone" % view.limit
	var lead := _leader(view)
	if lead == null:
		return "First to %d frags" % view.limit
	if lead == arena.get("local_player"):
		return "First to %d frags · you lead with %d" % [view.limit, lead.kills]
	return "First to %d frags · %s leads with %d" % [view.limit, lead.player_name, lead.kills]

func winner_text(winner: int) -> String:
	var view := _view()
	if view != null and _mode == "tdm":
		if view.win_team == GameMode.NO_TEAM:
			return "DRAW"
		return "%s TEAM WINS" % GameMode.TEAM_NAMES[view.win_team]
	var wname: String = arena.call("player_name", winner) if winner >= 0 else "Nobody"
	return "%s WINS THE MATCH" % wname.to_upper()

# --- Scoreboard ------------------------------------------------------------------

## Fills the scoreboard: one section per team in Team Deathmatch, players
## sorted by the mode's score, with its column (tier, hill points) first.
func fill_scoreboard(rows: VBoxContainer) -> void:
	var view := _view()
	var list: Array = (arena.get("players") as Dictionary).values()
	var extra := ""
	match _mode:
		"gun": extra = "TIER"
		"koth": extra = "POINTS"
	list.sort_custom(func(a: Player, b: Player) -> bool:
		var sa := view.score_of(a) if view != null else a.kills
		var sb := view.score_of(b) if view != null else b.kills
		return sa > sb or (sa == sb and (a.kills > b.kills or (a.kills == b.kills and a.deaths < b.deaths))))
	if _mode == "tdm" and view != null:
		for team in [GameMode.RED, GameMode.BLUE]:
			rows.add_child(_team_header(team, view.team_score[team - 1]))
			rows.add_child(_row_for(null, "", view))
			for p: Player in list:
				if view.team_of(p.id) == team:
					rows.add_child(_row_for(p, "", view))
		return
	rows.add_child(_row_for(null, extra, view))
	for p: Player in list:
		rows.add_child(_row_for(p, extra, view))

func _team_header(team: int, score: int) -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	var emblem := TextureRect.new()
	emblem.texture = Fx.tex("team_red" if team == GameMode.RED else "team_blue")
	emblem.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	h.add_child(emblem)
	var name_label := UiTheme.display("%s TEAM" % GameMode.TEAM_NAMES[team], 20, GameMode.TEAM_TINT[team].lerp(Color.WHITE, 0.2))
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(name_label)
	h.add_child(UiTheme.display(str(score), 22, Color.WHITE))
	return h

## A header row (p == null) or a player's row from hud.gd's builder, with
## the mode's column inserted after the name and crown/bounty icons.
func _row_for(p: Player, extra: String, view: ModeView) -> Control:
	var me: Player = arena.get("local_player")
	var row: Control
	if p == null:
		row = hud.call("_score_row", "PLAYER", "FRAGS", "DEATHS", UiTheme.MUTED, false)
	else:
		row = hud.call("_score_row", p.player_name, str(p.kills), str(p.deaths), p.color.lerp(Color.WHITE, 0.3), p == me)
		if p.is_bot:
			hud.call("_tag_bot", row)
	var line: HBoxContainer = row.get_child(0)
	if extra != "":
		var text := extra
		if p != null:
			text = "%d/%d" % [view.tier_of(p.id) + 1, view.tier_weapons.size()] if _mode == "gun" else str(view.score_of(p))
		var l := UiTheme.bold(text, 11 if p == null else 17, UiTheme.DIM if p == null else ModeView.GOLD)
		l.custom_minimum_size.x = 84
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		line.add_child(l)
		line.move_child(l, line.get_child_count() - 3)
	if p != null and view != null:
		var f := view.flags_of(p.id)
		for pair: Array in [[Proto.FLAG_LEADER, "crown"], [Proto.FLAG_BOUNTY, "bounty"]]:
			if f & int(pair[0]):
				var icon := TextureRect.new()
				icon.texture = Fx.tex(pair[1])
				icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				icon.custom_minimum_size = Vector2(22, 22)
				line.add_child(icon)
				line.move_child(icon, 1)
	return row
