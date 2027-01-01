extends Node3D
## Feudline's menu (scenes/feud_menu.tscn). Behind it two bots fight a war. QUICK GAME starts a match
## at the SkillLadder's level, CHOOSE YOUR RIVAL at a fixed one, both alone; PLAY WITH OTHERS hosts a
## lobby on LAN or Steam (feud_lobby.gd) or joins one; HOW TO PLAY.

const D = preload("res://scripts/feud/feud_data.gd")
const GAME := "res://scenes/feud.tscn"
const Stepper = preload("res://scripts/ui/stepper.gd")
const PAGES := ["home", "custom", "others", "howto"]
const PORT_TRIES := 10
const GOLD := Color("#e8c37a")
const EDGE := Color("#6b5434")
const RIVALS := ["Builds slowly, keeps few masons and never raids. For learning.",
	"Collects its spoils, answers what you train and raids your farms.",
	"Thinks twice as fast, answers your army sharply, and its land gives a quarter more than yours."]
## The war behind the menu is played this far before it is shown.
const START_AT := 210.0

var _pages := {}
var _page := "home"
var _play: Button
var _status: Label
var _cancel: Button
var _busy := false
var _games: VBoxContainer
var _name: LineEdit
var _address: LineEdit
var _ui := Control.new()
var _sim: FeudSim
var _view: FeudView
var _bots: Array = []
var _cam := Camera3D.new()
var _veil := ColorRect.new()
var _acc := 0.0
var _t := 0.0
var _eye := Vector2(112, 72)

func _ready() -> void:
	FeudConfig.ensure()
	Settings.last_game = "feud"
	FeudConfig.quick = false
	FeudConfig.table = false
	FeudHost.carry = null
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if Pad.using_pad else Input.MOUSE_MODE_VISIBLE
	Audio.play_music("keep_menu_loop")
	add_child(_cam)
	_cam.fov = 38.0
	_cam.far = 420.0
	_new_war()
	_build()
	Net.session_started.connect(_go_to_game)
	Net.joined.connect(_go_to_game)
	Net.session_ended.connect(func(reason: String) -> void: _say(reason, UiTheme.ACCENT))
	Lan.games_changed.connect(_sync_games)
	if not Settings.auto_host and Settings.auto_join == "" and not Party.active():
		Lan.listen(true)
	_sync_games()
	if Settings.menu_notice != "":
		_say(Settings.menu_notice, UiTheme.ACCENT)
		Settings.menu_notice = ""
	_open_page(Settings.menu_page if Settings.menu_page in PAGES else "home")
	_play.grab_focus.call_deferred()
	if Settings.auto_host:
		Settings.auto_host = false
		_host.call_deferred(false)
	elif Settings.auto_join != "":
		_join.call_deferred(Settings.auto_join, Settings.port)
		Settings.auto_join = ""
	elif FeudConfig.play:
		FeudConfig.play = false
		_start.call_deferred(false)
	elif Settings.quick_play:
		Settings.quick_play = false
		_start.call_deferred(true)

func _exit_tree() -> void:
	Lan.listen(false)
	FeudConfig.save()
	Settings.save()

# --- The war behind the menu -------------------------------------------------------------

func _new_war() -> void:
	if _view != null:
		_view.queue_free()
		_view = null
	_sim = FeudSim.new()
	var luck := randi() % 10000
	_sim.start(luck)
	_bots = [FeudBot.new(0, 1, luck), FeudBot.new(1, 1, luck + 1)]
	_veil.color.a = 1.0

func _tick() -> void:
	for b: FeudBot in _bots:
		b.think(_sim)
	_sim.step()

func _process(delta: float) -> void:
	delta = minf(delta, 0.1)
	_t += delta
	if _view == null:
		# Get the war going a few milliseconds a frame, behind a veil.
		var until := Time.get_ticks_msec() + 14
		while Time.get_ticks_msec() < until and _sim.time < START_AT and _sim.winner < 0:
			_tick()
		if _sim.time >= START_AT or _sim.winner >= 0:
			_view = FeudView.new()
			add_child(_view)
			move_child(_view, 0)
			_view.setup(_sim)
			_eye = _busiest()
	else:
		_veil.color.a = move_toward(_veil.color.a, 0.0, delta * 2.0)
		_acc = minf(_acc + delta, 0.3)
		while _acc >= FeudSim.DT:
			_acc -= FeudSim.DT
			_view.before_step()
			_tick()
			_view.after_step()
		_view.frame(delta, _acc / FeudSim.DT)
		_eye = _eye.lerp(_busiest(), 1.0 - exp(-delta * 0.25))
		if _sim.winner >= 0:
			_new_war()
	var at := Vector3(_eye.x - 12.0, 0, _eye.y)   # right of the menu's column
	var turn := sin(_t * 0.05) * 0.25
	_cam.position = at + Vector3(sin(turn) * 34.0, 32.0, cos(turn) * 34.0)
	_cam.look_at(at)
	if Settings.quit_after > 0.0 and Time.get_ticks_msec() / 1000.0 >= Settings.quit_after:
		Settings.quit_after = 0.0
		Audio.quit_game()

## Where the fighting is, else where the soldiers are.
func _busiest() -> Vector2:
	var sum := Vector2.ZERO
	var n := 0.0
	for c: FeudSim.Unit in _sim.units.values():
		var w := 6.0 if c.fighting > 0.0 else (0.1 if D.is_soldier(c.type) else 0.0)
		sum += c.pos * w
		n += w
	return sum / n if n > 0.0 else FeudMap.SIZE * 0.5

# --- Layout ------------------------------------------------------------------------------

func _build() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_veil.color = Color(0.05, 0.04, 0.03, 1.0)
	_veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_veil)
	_veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var grad := Gradient.new()
	grad.set_color(0, Color(0.05, 0.035, 0.02, 0.94))
	grad.set_color(1, Color(0.05, 0.035, 0.02, 0.0))
	grad.set_offset(1, 0.62)
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	var tr := TextureRect.new()
	tr.texture = gt
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(tr)
	tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui.theme = UiTheme.get_theme()
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_ui)
	_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 56 if side in ["left", "right"] else 40)
	_ui.add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 44)
	margin.add_child(row)
	row.add_child(_build_left())
	var host := FitBox.new()
	host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_child(host)
	_pages.home = Control.new()   # the war itself
	(_pages.home as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pages.custom = _build_custom()
	_pages.others = _build_others()
	_pages.howto = _build_howto()
	for key: String in PAGES:
		var p: Control = _pages[key]
		host.add_child(p)
		p.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		p.visible = false

func _build_left() -> Control:
	var col := VBoxContainer.new()
	col.custom_minimum_size.x = 400
	col.add_theme_constant_override("separation", 6)
	var title := UiTheme.display("FEUDLINE", 66, Color("#fff1d6"), 10)
	title.add_theme_color_override("font_outline_color", Color("#4a2a10"))
	col.add_child(title)
	col.add_child(UiTheme.bold("GROW FARMS  ·  RAISE ARMIES  ·  TAKE THE SPOILS", 14, GOLD))
	col.add_child(_gap(18))
	_play = Button.new()
	_play.text = "START FOR THE PARTY" if Party.active() else "QUICK GAME"
	_play.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_play.custom_minimum_size = Vector2(0, 80)
	_play.add_theme_font_override("font", UiTheme.display_font())
	_play.add_theme_font_size_override("font_size", 36)
	for st in ["normal", "hover", "pressed", "focus"]:
		var base := Color("#7a4a1c")
		var bg := base if st == "normal" else (base.lightened(0.15) if st == "hover" else (base.darkened(0.3) if st == "pressed" else Color.TRANSPARENT))
		var s := UiTheme.box(bg, UiTheme.ACCENT_2 if st != "normal" else GOLD, 10, 3 if st == "focus" else 0, 10)
		s.skew = Vector2(0.12, 0)
		s.content_margin_left = 26
		_play.add_theme_stylebox_override(st, s)
	for c in ["font_color", "font_focus_color", "font_hover_color"]:
		_play.add_theme_color_override(c, Color.WHITE)
	_play.pressed.connect(func() -> void:
		Audio.flat("ui_click", -4.0)
		_start(true))
	col.add_child(_play)
	col.add_child(UiTheme.bold("1 v 1 up to 3 v 3: choose sides in the lobby" if _crowd() else "You against one rival  ·  %s" % SkillLadder.label(FeudConfig.LADDER_ID).replace("BOTS", "BOT"), 13, UiTheme.MUTED))
	col.add_child(_gap(8))
	if not _crowd():
		col.add_child(_nav("CHOOSE YOUR RIVAL", "custom"))
	if not Party.active():
		col.add_child(_nav("PLAY WITH OTHERS", "others"))
	col.add_child(_nav("HOW TO PLAY", "howto"))
	var picture := FeudLook.picker(260.0)
	picture.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	picture.changed.connect(func(_i: int) -> void:
		if _view != null:
			_view.redress())
	col.add_child(picture)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(spacer)
	col.add_child(UiTheme.label("Wars won: %d" % FeudConfig.wins if FeudConfig.wins > 0 else "Best with a mouse. A war takes 10 to 20 minutes.", 14, UiTheme.MUTED))
	var row := HBoxContainer.new()
	_status = UiTheme.label("", 15, UiTheme.MUTED)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_status)
	_cancel = UiTheme.button("Cancel", _give_up, 96)
	_cancel.visible = false
	row.add_child(_cancel)
	col.add_child(row)
	var back := _nav("◂  BACK TO THE PARTY" if Party.active() else "◂  ALL GAMES", "", _back)
	back.add_theme_color_override("font_color", UiTheme.ACCENT)
	col.add_child(back)
	col.add_child(_nav("QUIT", "", func() -> void: Audio.quit_game()))
	return col

## A party with more people in it than this one.
func _crowd() -> bool:
	return Party.active() and Party.get_party().members().size() > 1

func _gap(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size.y = h
	return c

func _nav(text: String, key: String, action := Callable()) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(0, 40)
	b.add_theme_font_size_override("font_size", 20)
	b.add_theme_font_override("font", UiTheme.bold_font())
	for st in ["normal", "hover", "pressed", "focus"]:
		var s := UiTheme.box(Color(1, 1, 1, 0.0 if st == "normal" else 0.07), Color.TRANSPARENT, 4, 0, 6)
		s.border_color = GOLD if st != "normal" else Color.TRANSPARENT
		s.border_width_left = 4
		s.content_margin_left = 22
		b.add_theme_stylebox_override(st, s)
	b.add_theme_color_override("font_color", Color("#f6ead2"))
	b.add_theme_color_override("font_focus_color", Color.WHITE)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.pressed.connect(func() -> void:
		Audio.flat("ui_click", -6.0)
		if action.is_valid():
			action.call()
		else:
			_open_page(key, true))
	b.mouse_entered.connect(func() -> void: Audio.flat("ui_hover", -18.0))
	return b

func _frame(title: String) -> Array:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme.box(Color(0.075, 0.06, 0.045, 0.96), EDGE, 14, 1, 24))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)
	v.add_child(UiTheme.display(title, 28, GOLD))
	var wrap := VBoxContainer.new()
	wrap.add_child(panel)
	return [wrap, v]

func _text(s: String, size := 16, color := UiTheme.TEXT) -> Label:
	var l := UiTheme.label(s, size, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

func _build_custom() -> Control:
	var f := _frame("CHOOSE YOUR RIVAL")
	var v: VBoxContainer = f[1]
	var note := _text(RIVALS[FeudConfig.skill], 16, UiTheme.MUTED)
	var pick := Stepper.new()
	pick.setup(FeudConfig.SKILL_NAMES, FeudConfig.skill, 260.0)
	pick.changed.connect(func(i: int) -> void:
		FeudConfig.skill = i
		note.text = RIVALS[i])
	v.add_child(pick)
	v.add_child(note)
	v.add_child(UiTheme.label("The valley", 16, UiTheme.MUTED))
	var names := ["Any valley"]
	for d: Dictionary in FeudMap.VALLEYS:
		names.append(d.name)
	var where := Stepper.new()
	var about := func(i: int) -> String: return "A different one each war." if i == 0 else str(FeudMap.VALLEYS[i - 1].tip)
	var tip := _text(about.call(FeudConfig.valley), 16, UiTheme.MUTED)
	where.setup(names, FeudConfig.valley, 260.0)
	where.changed.connect(func(i: int) -> void:
		FeudConfig.valley = i
		tip.text = about.call(i))
	v.add_child(where)
	v.add_child(tip)
	var fog := CheckBox.new()
	fog.text = "Fog of war: you see only what your men see"
	fog.button_pressed = FeudConfig.fog
	fog.toggled.connect(func(on: bool) -> void: FeudConfig.fog = on)
	v.add_child(fog)
	var help := CheckBox.new()
	help.text = "Show the first steps"
	help.button_pressed = FeudConfig.guide
	help.toggled.connect(func(on: bool) -> void: FeudConfig.guide = on)
	v.add_child(help)
	v.add_child(UiTheme.button("START THE WAR", func() -> void: _start(false), 260))
	return f[0]

func _build_others() -> Control:
	var f := _frame("PLAY WITH OTHERS")
	var v: VBoxContainer = f[1]
	v.add_child(_text("1 v 1, 2 v 2 or 3 v 3. Friends on one side share what they see and win or lose together. Bots hold the seats nobody takes, so two friends can also stand together against bots."))
	_name = LineEdit.new()
	_name.text = Settings.player_name
	_name.max_length = 16
	_name.custom_minimum_size = Vector2(240, 40)
	var who := HBoxContainer.new()
	who.add_theme_constant_override("separation", 14)
	who.add_child(UiTheme.label("Your name", 16, UiTheme.MUTED))
	who.add_child(_name)
	v.add_child(who)
	v.add_child(UiTheme.bold("Host a war", 17, GOLD))
	var hosts := HBoxContainer.new()
	hosts.add_theme_constant_override("separation", 10)
	hosts.add_child(UiTheme.button("ON YOUR NETWORK", _host.bind(false), 230))
	var steam := UiTheme.button("ON STEAM", _host.bind(true), 230)
	if not Net.steam_available():
		steam.disabled = true
		steam.tooltip_text = "Steam is not running"
	hosts.add_child(steam)
	v.add_child(hosts)
	v.add_child(UiTheme.bold("Join a war", 17, GOLD))
	_games = VBoxContainer.new()
	_games.add_theme_constant_override("separation", 8)
	v.add_child(_games)
	v.add_child(_text("Or type the host's address. Steam friends join from a Steam invite.", 15, UiTheme.MUTED))
	var direct := HBoxContainer.new()
	direct.add_theme_constant_override("separation", 10)
	_address = LineEdit.new()
	_address.placeholder_text = "192.168.1.20 or 192.168.1.20:24690"
	_address.text = Settings.last_address
	_address.custom_minimum_size = Vector2(340, 42)
	_address.text_submitted.connect(func(_t: String) -> void: _join_direct())
	direct.add_child(_address)
	direct.add_child(UiTheme.button("CONNECT", _join_direct, 140))
	v.add_child(direct)
	return f[0]

func _build_howto() -> Control:
	var f := _frame("HOW TO PLAY")
	var v: VBoxContainer = f[1]
	for part: Array in [
			["The aim", "Bring down the enemy Lord, the crowned rider. Lose yours and you lose the war. He is all you start with: he builds, brings in a little iron and food, and is your strongest fighter, so every use of him is a risk. Once a side's last house is gone, its Lord is seen from everywhere."],
			["Iron and food", "Iron comes from mines on ore veins, and pays for things once. Food comes from farms and also feeds the army: a big host needs more fields. A farm ploughs up to eight fields around itself, and dark green soil yields almost three times as much."],
			["Hands", "Builders do the work: more masons on one site finish it sooner, and use up the stores sooner. Yards train by themselves; masons sent to a yard speed it up."],
			["Spoils", "The fallen leave 60% of their iron on the field, wrecks half. Whoever holds the ground sends masons to collect it. Win a fight near your own land and you can push back with their iron."],
			["Who beats whom", "Spearmen beat riders, riders beat archers, archers beat axemen, axemen beat spearmen. Riders also burn fields, and axemen break houses."],
			["The fight", "Every soldier is his own man. A blow from behind hurts a third more. Shields stop arrows from the front only. Arrows fly to where a man was going: turn, and they miss. A horse at a gallop throws men down, but a spearman who stands still is braced, and it falls on his point."],
			["Skills", "Each kind has one, always on the same key: shield wall, rain of arrows, spur, throwing axe, challenge, pavise, charge, fire pot, sanctuary. A right click on its button (or Alt and the key) lets them use it of themselves. Get out of red circles."],
			["The Castle", "Tier 2. Men-at-arms hold a ford alone, bolts go through mail and into the next man, knights ride down a whole line unless it is spears, monks heal, trebuchets outrange every wall. It also lets you dig mines deeper (three times the iron) and turn farms into manors. A market trades the store that runs over for the one that is empty. A smithy improves blades, arrows and mail for everybody."],
			["Veterans", "A man who fells three times his own price earns a chevron, and hits and holds better for each. The wounded are patched up beside a yard, for much less than a new man, or by a monk in the field."],
			["Fog of war", "You see only what your men and houses see. Riders and watchtowers look furthest. Siege engines need somebody to see the target for them."],
			["Allies", "In 2 v 2 and 3 v 3 everyone leads a realm of his own, with his own stores. Allies share their sight, and their builders can help on each other's sites. A realm whose Lord has fallen fights on; a side has lost when all its Lords have fallen. Alt and a click shows your allies a place."],
			["Great Works", "Tier 3. A Walking Keep, War Elephants or the Warwolf, raised in a Great Yard. A bell warns both sides. Each has a cheap answer: men-at-arms and trebuchets, spears, riders."]]:
		v.add_child(UiTheme.bold(part[0], 17, GOLD))
		v.add_child(_text(part[1]))
	v.add_child(UiTheme.bold("Controls", 17, GOLD))
	var g := GridContainer.new()
	g.columns = 4
	g.add_theme_constant_override("h_separation", 14)
	g.add_theme_constant_override("v_separation", 5)
	for k: Array in [["Left drag", "select"], ["Right click", "go, attack, help, collect"], ["Q E R T G B H N J K", "build, train, or skills"], ["U", "collect: click or draw a circle"], ["Shift", "line up several orders"], ["Shift + click again", "take it off the line"], ["Hold Space", "do this order next"],
			["Hold right, draw", "a battle line"], ["F", "march and fight"], ["V", "the Lord's great blow"], ["X", "stop"], ["C", "all soldiers"], ["Tab", "next idle builder"],
			["WASD, edges", "look around"], ["Wheel", "zoom"], ["Ctrl + 1-9", "make a group"], ["Tap Space", "go to the last alert"]]:
		g.add_child(UiTheme.keycap(k[0], 13, GOLD))
		var l := UiTheme.label(k[1], 15, UiTheme.TEXT)
		l.custom_minimum_size.x = 190
		g.add_child(l)
	v.add_child(g)
	return f[0]

func _open_page(key: String, focus := false) -> void:
	_page = key if _pages.has(key) else "home"
	for k: String in _pages:
		(_pages[k] as Control).visible = k == _page
	if focus:
		for n in (_pages[_page] as Control).find_children("*", "BaseButton", true, false):
			(n as Control).grab_focus()
			break

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if _busy:
			_give_up()
		elif _page != "home":
			_open_page("home")
			_play.grab_focus()

# --- With others -------------------------------------------------------------------------

func _sync_games() -> void:
	if _games == null:
		return
	for c in _games.get_children():
		_games.remove_child(c)
		c.queue_free()
	for g: Dictionary in Lan.list():
		if str(g.get("mode", "")) != "feud":
			continue
		var row := HBoxContainer.new()
		var l := UiTheme.label("%s  ·  %s  ·  %d here" % [g.name, g.map, int(g.players)], 16, UiTheme.TEXT)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		var join := UiTheme.button("JOIN", _join.bind(str(g.address), int(g.port)), 96)
		join.disabled = not Lan.compatible(g) or int(g.players) >= Games.max_players("feud")
		if not Lan.compatible(g):
			join.tooltip_text = "Another version of the game"
		row.add_child(join)
		_games.add_child(row)
	if _games.get_child_count() == 0:
		_games.add_child(UiTheme.label("No war on your network yet. A friend's shows up here by itself.", 15, UiTheme.MUTED))

func _keep_name() -> void:
	Settings.player_name = Settings.clean_name(_name.text)
	_name.text = Settings.player_name
	Settings.save()

func _host(steam: bool) -> void:
	if _busy:
		return
	_keep_name()
	FeudConfig.quick = false
	FeudConfig.table = true
	if steam:
		if Net.host_steam() != OK:
			_say("Steam is not available (is Steam running?)", UiTheme.ACCENT)
		else:
			_wait("Creating a Steam lobby…")
		return
	for i in PORT_TRIES:
		var probe := PacketPeerUDP.new()
		var free := probe.bind(Settings.port + i, "*") == OK
		probe.close()
		if free and Net.host_lan(Settings.port + i) == OK:
			return
	_say("Could not host: the ports are busy.", UiTheme.ACCENT)

func _join_direct() -> void:
	var text := _address.text.strip_edges()
	if text == "":
		_say("Enter the host's address.", UiTheme.ACCENT)
		return
	Settings.last_address = text
	var colon := text.rfind(":") if text.count(":") == 1 else -1
	_join(text if colon < 0 else text.left(colon), Settings.port if colon < 0 else text.substr(colon + 1).to_int())

func _join(address: String, port: int) -> void:
	if _busy:
		return
	_keep_name()
	if Net.join_lan(address, port) != OK:
		_say("Could not start joining.", UiTheme.ACCENT)
		return
	_wait("Connecting to %s…" % address)

func _give_up() -> void:
	if Net.active() and not Party.active():
		Net.leave()
	_say("Cancelled", UiTheme.MUTED)

func _wait(text: String) -> void:
	_say(text, UiTheme.ACCENT_2)
	_busy = true
	_cancel.visible = true

func _say(text: String, color: Color) -> void:
	_busy = false
	_cancel.visible = false
	_status.text = text
	_status.add_theme_color_override("font_color", color)

## Hosting or welcomed: the welcome says which game the host plays.
func _go_to_game() -> void:
	set_process(false)
	var id := str(Net.welcome_state.get("game", "feud")) if Net.is_client() else "feud"
	var scene := Games.scene_for(id)
	get_tree().change_scene_to_file.call_deferred(scene if scene != "" else "res://scenes/arena.tscn")

func _start(quick: bool) -> void:
	FeudConfig.quick = quick
	if Party.active():
		Party.get_party().start("feud")
		return
	get_tree().change_scene_to_file.call_deferred(GAME)

func _back() -> void:
	if _busy:
		_give_up()
	get_tree().change_scene_to_file.call_deferred(Party.START if Party.active() else Games.START)
