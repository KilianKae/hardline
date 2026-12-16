class_name HowToPlay
extends HBoxContainer
## HOW TO PLAY: the controls (keyboard and mouse, gamepad, as keycaps) beside
## the goal of every mode and three survival tips. One builder for the main
## menu page and the pause menu's overlay, so both always agree.

## One row per action: [action, keyboard keys, gamepad buttons].
const CONTROLS := [
	["Move", ["W", "A", "S", "D"], ["L-STICK"]],
	["Aim", ["MOUSE"], ["R-STICK"]],
	["Shoot", ["LEFT CLICK"], ["RT"]],
	["Grenade", ["RIGHT CLICK", "G"], ["LT"]],
	["Dash", ["SPACE", "SHIFT"], ["A", "RB"]],
	["Reload", ["R"], ["X"]],
	["Weapons", ["1-7", "WHEEL", "Q"], ["Y", "LB"]],
	["Emote", ["T"], ["D-PAD ↓"]],
	["Scores", ["TAB"], ["VIEW"]],
	["Menu", ["ESC"], ["START"]],
]
const TIPS := [
	"Dash to dodge: the first moment of a dash ignores bullets.",
	"Crates stop bullets, not sight. Barrels explode.",
	"Firing gives you away in the fog for a second.",
]

## The goal of a mode in one line (limits from the mode's defaults).
static func mode_goal(mode: String) -> String:
	var limit := int(Settings.MODE_SCORE.get(mode, 0))
	match mode:
		"ffa": return "Everyone for themselves. First to %d frags, or the most when time runs out." % limit
		"tdm": return "Red against blue: first team to %d frags. Friendly fire is off." % limit
		"gun": return "Every kill hands you the next gun. Score a kill with the last one to win."
		"koth": return "Stand in the zone alone to score a point a second. It moves every 45 s. First to %d." % limit
	return ""

func _ready() -> void:
	add_theme_constant_override("separation", 22)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(controls_table())
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Wrapped text needs a width to measure against before the first layout.
	right.custom_minimum_size.x = 340
	right.add_theme_constant_override("separation", 8)
	right.add_child(UiTheme.section("MODES"))
	for m: String in Settings.MODES:
		right.add_child(_mode_row(m))
	var gap := Control.new()
	gap.custom_minimum_size.y = 4
	right.add_child(gap)
	right.add_child(UiTheme.section("TIPS"))
	for tip: String in TIPS:
		var l := UiTheme.label("•  " + tip, 13, UiTheme.MUTED)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		right.add_child(l)
	add_child(right)

## The controls as keycaps: action, keyboard and mouse, gamepad.
static func controls_table() -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	v.add_child(UiTheme.section("CONTROLS"))
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 6)
	for h in ["", "KEYBOARD · MOUSE", "GAMEPAD"]:
		grid.add_child(UiTheme.bold(h, 10, UiTheme.DIM))
	for r: Array in CONTROLS:
		var a := UiTheme.label(r[0], 14, UiTheme.MUTED)
		a.custom_minimum_size.x = 62
		a.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		grid.add_child(a)
		for keys: Array in [r[1], r[2]]:
			var h := HBoxContainer.new()
			h.add_theme_constant_override("separation", 4)
			for k: String in keys:
				h.add_child(UiTheme.keycap(k, 11))
			grid.add_child(h)
	v.add_child(grid)
	return v

func _mode_row(mode: String) -> Control:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UiTheme.box(Color(1, 1, 1, 0.035), Color(1, 1, 1, 0.07), 8, 1, 6))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	p.add_child(h)
	var icon := TextureRect.new()
	icon.texture = Fx.tex("mode_%s" % mode)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(34, 34)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(icon)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 0)
	v.add_child(UiTheme.bold(str(Settings.MODE_NAMES.get(mode, mode)).to_upper(), 14, UiTheme.TEXT))
	var goal := UiTheme.label(mode_goal(mode), 12, UiTheme.MUTED)
	goal.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(goal)
	h.add_child(v)
	return p
