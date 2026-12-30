extends Node
## See frontline_menu.gd.

const MENU := "res://scenes/frontline_menu.tscn"
const LIMIT := 60.0
const Look := preload("res://tests/frontline_look_driver.gd")

## Script errors anywhere fail the test, also those in _draw.
class Ear extends Logger:
	var heard: Array[String] = []
	func _log_error(_function: String, file: String, line: int, code: String, rationale: String, _editor: bool, kind: int, _traces: Array[ScriptBacktrace]) -> void:
		if kind == ERROR_TYPE_SCRIPT:
			heard.append("%s:%d %s %s" % [file, line, code, rationale])

var _fails := 0
var _checks := 0
var _t := 0.0
var _ear := Ear.new()

func _ready() -> void:
	OS.add_logger(_ear)
	_run.call_deferred()

func _process(delta: float) -> void:
	_t += delta
	if _t > LIMIT:
		_check(false, "timed out")
		_finish()

func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_fails += 1
		printerr("[frontline_menu] FAIL: %s" % what)

func _finish() -> void:
	OS.remove_logger(_ear)
	_check(_ear.heard.is_empty(), "script errors: %s" % "; ".join(_ear.heard.slice(0, 5)))
	print("[frontline_menu] %s, %d checks, %.0f s" % ["ALL PASSED" if _fails == 0 else "%d FAILURES" % _fails, _checks, _t])
	set_process(false)
	get_tree().quit(1 if _fails > 0 else 0)

func _until(what: Callable) -> void:
	while not what.call():
		await get_tree().process_frame

func _frames(n := 3) -> void:
	for _i in range(n):
		await get_tree().process_frame

func _in_menu() -> bool:
	var s := get_tree().current_scene
	return s != null and s.scene_file_path == MENU and s.is_node_ready()

func _on_table() -> bool:
	var s := get_tree().current_scene
	return s != null and s.has_method("seat_state") and s.server != null

## The menu again, as after a table.
func _reopen() -> Control:
	get_tree().change_scene_to_file(MENU)
	await _frames(2)
	await _until(_in_menu)
	await _frames()
	return get_tree().current_scene

## Through a real file, as saving and starting the game again would.
func _again(change := Callable()) -> void:
	var path := OS.get_temp_dir().path_join("frontline_menu_test_%d.cfg" % OS.get_process_id())
	var cfg := ConfigFile.new()
	FrontConfig.write(cfg)
	if change.is_valid():
		change.call(cfg)
	_check(cfg.save(path) == OK, "could not write %s" % path)
	FrontConfig.war = null
	FrontConfig.war_lost = false
	var back := ConfigFile.new()
	_check(back.load(path) == OK, "could not read %s" % path)
	FrontConfig.read(back)
	DirAccess.remove_absolute(path)

func _run() -> void:
	get_window().size = Vector2i(1280, 720)  # without a screen it would be a square
	await _until(_in_menu)
	await _frames()
	var menu := get_tree().current_scene

	# No war yet.
	_check(FrontConfig.war == null and menu._page == "home", "the menu starts at home without a war")
	menu._campaign.pressed.emit()
	await _frames()
	_check(menu._page == "campaign" and menu._war_go.has_focus(), "CAMPAIGN opens its page")
	_check(menu._war_go.text == "BEGIN THE WAR" and not menu._war_drop.visible and menu._war_steam.visible, "without a war there is nothing to give up")
	await _fits(menu)

	# Every way a war can look: each act, several stops, one to four heroes.
	for act in range(FrontCampaign.ACTS.size()):
		for heroes in range(1, 5):
			var stops := (act * 2 + heroes) % FrontCampaign.LAYERS.size()
			FrontConfig.war = Look.demo_war(act, stops, heroes, act, 11 + heroes)
			_check(FrontConfig.war.act == act and FrontConfig.war.trail.size() == stops, "demo war %d/%d stands at %d/%d" % [act, stops, FrontConfig.war.act, FrontConfig.war.trail.size()])
			menu._open_page("campaign")
			await _frames(2)
			_check(menu._war_go.text == "CONTINUE THE WAR" and menu._war_drop.visible, "a war can be continued or given up")
			_check(menu._campaign.note == "ACT %s" % FrontSaga.NUMERALS[act], "the big button should say Act %d" % (act + 1))
			_check(FrontSaga.where(FrontConfig.war) != "", "where are we?")
			var had := FrontConfig.war.to_dict()
			_again()
			_check(FrontConfig.war != null and FrontConfig.war.to_dict().recursive_equal(had, 8), "act %d with %d heroes should come back from a file as it was" % [act, heroes])
	await _fits(menu)

	# Records.
	FrontConfig.wars_won = 3
	FrontConfig.war_best = 2
	FrontConfig.act_best = 2
	_again()
	menu._open_page("campaign")
	_check(FrontConfig.wars_won == 3 and FrontConfig.war_best == 2 and FrontConfig.act_best == 2, "the records come back")
	_check("Wars won: 3" in menu._war_note.text and "Heroic" in menu._war_note.text, "the records are shown: %s" % menu._war_note.text)

	# Giving up takes two clicks, and looking elsewhere takes the first one back.
	menu._war_drop.pressed.emit()
	_check(FrontConfig.war != null and menu._war_drop.text == menu.DROP_SURE, "the first click only asks")
	menu._open_page("home")
	menu._open_page("campaign")
	_check(menu._war_drop.text == menu.DROP, "leaving the page takes the question back")
	menu._war_drop.pressed.emit()
	menu._war_drop.pressed.emit()
	_check(FrontConfig.war == null and menu._war_go.text == "BEGIN THE WAR" and not menu._war_drop.visible, "the second click gives up")
	_again()
	_check(FrontConfig.war == null and not FrontConfig.war_lost, "a war given up is not saved")

	# Damaged saves are left out, say so once, and take nothing else with them.
	var spoils := {
		"no dictionary": func(cfg: ConfigFile) -> void: cfg.set_value("war", "war", "gone"),
		"no heroes": func(cfg: ConfigFile) -> void: _spoil(cfg, "heroes", []),
		"a hero of the wrong kind": func(cfg: ConfigFile) -> void: _spoil(cfg, "heroes", [7]),
		"a trail off the map": func(cfg: ConfigFile) -> void: _spoil(cfg, "trail", [99]),
		"an act too many": func(cfg: ConfigFile) -> void: _spoil(cfg, "act", 9),
		"lives as text": func(cfg: ConfigFile) -> void: _spoil(cfg, "lives", "two"),
		"an unknown relic": func(cfg: ConfigFile) -> void: _spoil(cfg, "relics", [999]),
	}
	for what: String in spoils:
		FrontConfig.war = Look.demo_war(1, 3, 2)
		FrontConfig.wars_won = 4
		_again(spoils[what])
		_check(FrontConfig.war == null and FrontConfig.war_lost and FrontConfig.wars_won == 4, "%s: the war should be left out, the records not" % what)
	menu = await _reopen()
	_check("could not be read" in menu._status.text and not FrontConfig.war_lost, "a damaged save is told: %s" % menu._status.text)
	menu._open_page("campaign")
	_check(menu._war_go.text == "BEGIN THE WAR", "and a new war can begin")

	# From before the campaign had a map.
	FrontConfig.war = Look.demo_war(0, 0, 2)
	_again(func(cfg: ConfigFile) -> void:
		var d: Dictionary = cfg.get_value("war", "war")
		for key: String in ["seed", "act", "here", "trail", "cleared", "tale", "roads"]:
			d.erase(key)
		d.at = 3
		d.path = [0, 2, 1]
		cfg.set_value("war", "war", d))
	_check(FrontConfig.war != null and FrontConfig.war.act == 1 and FrontConfig.war.heroes.size() == 2, "an old war goes on in its second act")

	# To the warcamp and back.
	FrontConfig.war = null
	FrontConfig.act = 1
	FrontConfig.seed = 77
	var fresh := FrontConfig.new_war()
	_check(fresh.act == 1 and fresh.seed == 77 and not fresh.roads.is_empty() and not fresh.begun, "--front-act and --front-seed shape a new war")
	FrontConfig.act = 0
	FrontConfig.seed = 0
	FrontConfig.war = Look.demo_war(1, 2, 1)
	menu._open_page("campaign")
	var war := FrontConfig.war
	menu._war_go.pressed.emit()
	await _until(_on_table)
	_check(FrontConfig.warband and FrontConfig.war == war, "the table plays the saved war")
	await _frames(5)
	get_tree().current_scene._leave()
	await _until(_in_menu)
	await _frames()
	menu = get_tree().current_scene
	_check(menu._page == "campaign" and not FrontConfig.warband and menu._war_go.has_focus(), "back on the campaign's page")
	_check("saved" in menu._status.text and menu._war_go.text == "CONTINUE THE WAR", "the war waits: %s" % menu._status.text)

	# Coming back from the end of a war.
	for won: bool in [true, false]:
		FrontConfig.war = Look.demo_war(2 if won else 1, 6 if won else 1, 1)
		var rng := RandomNumberGenerator.new()
		for _i in range(40):
			if FrontConfig.war.over:
				break
			Look.step(FrontConfig.war, [0], rng, won)
		_check(FrontConfig.war.over and FrontConfig.war.is_won() == won, "the war should be over")
		FrontConfig.warband = true
		menu = await _reopen()
		_check(menu._page == "campaign" and ("has fallen" if won else "was lost in Act II") in menu._status.text, "the end of the war is told: %s" % menu._status.text)
		_check(FrontConfig.war == null and menu._war_go.text == "BEGIN THE WAR", "and it is over")
	_finish()

func _spoil(cfg: ConfigFile, key: String, value: Variant) -> void:
	var d: Dictionary = cfg.get_value("war", "war")
	d[key] = value
	cfg.set_value("war", "war", d)

## No page may need more room than it has, and no button may be cut off.
func _fits(menu: Control) -> void:
	var was: String = menu._page
	for page: String in menu.PAGES:
		menu._open_page(page)
		await _frames(2)
		var p: Control = menu._pages[page]
		var room: Vector2 = (p.get_parent() as Control).size
		var need := p.get_combined_minimum_size()
		_check(need.x <= room.x + 0.5 and need.y <= room.y + 0.5, "%s needs %s of %s" % [page, need, room])
		_check(menu.size.x >= menu.get_combined_minimum_size().x and room.y <= 541.0, "the window of this test should be 1280x720, the room is %s" % room)
		for b: Node in menu.find_children("*", "Button", true, false):
			if (b as Button).is_visible_in_tree():
				_check(Rect2(Vector2.ZERO, menu.size).encloses((b as Button).get_global_rect()), "%s: %s is cut off" % [page, (b as Button).text])
	menu._open_page(was)
