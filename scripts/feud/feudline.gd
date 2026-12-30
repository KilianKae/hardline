extends Node3D
## Feudline's match (scenes/feud.tscn): one person against one bot on one map, the playable core of
## docs/research/medieval_rts_design.md. Runs the FeudSim at its fixed step, moves the camera, and
## turns clicks and keys into the sim's orders. Local only: it opens no network session.

const D = preload("res://scripts/feud/feud_data.gd")
const MENU := "res://scenes/feud_menu.tscn"
const NEAR := 20.0
const FAR := 120.0
const IDLE_GRACE := 1.0        # game seconds without work before a builder counts as idle

var sim: FeudSim
var view: FeudView
var hud: FeudHud
var me := 0
var blend := 0.0
var pings: Array = []       # [where, seconds shown] for the small map
var history: Array = []     # iron in soldiers, both sides, every 10 s
var _bots: Array = []
var _acc := 0.0
var _cam := Camera3D.new()
var _focus := Vector2.ZERO
var _dist := 50.0
var _want_dist := 50.0
var _placing := -1
var _fight := false
var _blow := false                 # choosing where the Lord strikes
var _gather := false               # choosing what the builders collect
var _cast := -1                    # or where men of this kind use their skill
var _shake := 0.0
var _drag := Vector2.INF
var _panning := false
var _line := PackedVector2Array()  # the battle line being drawn, on the ground
var _line_from := Vector2.INF      # where the button went down, on the screen
var _groups := {}
var _idle: Array = []              # your builders with nothing to do, looked up once a frame
var _idle_since := {}              # unit id -> game time its work ran out
var _last_alert := Vector2.INF
var _quiet := {}            # alert kind -> time it may sound again
var _heard := {}            # sound -> msec it was last played
var _ended := false
var _last_click := 0
var _last_group := [0, 0]          # the group key pressed last, and when
var _quick := false
var _mouse_at := Vector2(-1, -1)   # the pointer, from its events
var hover: FeudSim.Building        # the half-built site a click would send the builders to

func _ready() -> void:
	FeudConfig.ensure()
	Settings.last_game = "feud"
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Audio.play_music("keep_loop")
	_quick = FeudConfig.quick
	sim = FeudSim.new()
	var luck := FeudConfig.seed if FeudConfig.seed != 0 else randi() % 100000 + 1
	sim.start(luck, FeudConfig.pick_valley(luck))
	if FeudConfig.fog:
		sim.hide()
	_bots.append(FeudBot.new(1, FeudConfig.rival_skill(), luck))
	if FeudConfig.watch or FeudConfig.skip > 0.0:
		_bots.append(FeudBot.new(0, FeudConfig.rival_skill(), luck + 9))
	while sim.time < FeudConfig.skip * 60.0 and sim.winner < 0:
		_think_and_step()
	if not FeudConfig.watch and _bots.size() > 1:
		_bots.pop_back()
	view = FeudView.new()
	add_child(view)
	view.setup(sim)
	if FeudConfig.fog and not FeudConfig.watch:
		view.cover(me)
	add_child(_cam)
	_cam.fov = 38.0
	_cam.far = 420.0
	_cam.make_current()
	_focus = FeudMap.center(FeudMap.base(me)) + Vector2(6, 0)
	if FeudConfig.look != Vector3.ZERO:
		_focus = Vector2(FeudConfig.look.x, FeudConfig.look.y)
		_dist = FeudConfig.look.z
		_want_dist = _dist
	_aim_camera()
	hud = FeudHud.new()
	hud.game = self
	add_child(hud)
	PartyExitBar.attach(self, func() -> bool: return _ended)
	if not FeudConfig.watch:
		var lord := sim.lord(me)
		if lord != null:
			view.selected[lord.id] = true

func _think_and_step() -> void:
	for b: FeudBot in _bots:
		b.think(sim)
	sim.step()
	if sim.ticks % 100 == 1:
		history.append(Vector2(sim.army_iron(0), sim.army_iron(1)))

func _process(delta: float) -> void:
	delta = minf(delta, 0.1)
	_acc = minf(_acc + delta * FeudConfig.speed, 0.5)
	while _acc >= FeudSim.DT:
		_acc -= FeudSim.DT
		if sim.winner < 0:
			view.before_step()
			_think_and_step()
			view.after_step()
			_react()
	blend = _acc / FeudSim.DT if sim.winner < 0 else 1.0
	for id: int in view.selected.keys():
		if not sim.units.has(id) and not sim.buildings.has(id) or sim.units.has(id) and not view.shows(sim.units[id]):
			view.selected.erase(id)
	for i in range(pings.size() - 1, -1, -1):
		pings[i][1] += delta
		if pings[i][1] > 5.0:
			pings.remove_at(i)
	_find_idle()
	_move_camera(delta)
	_show_ghost()
	view.frame(delta, blend)
	hud.refresh(delta)
	if sim.winner >= 0 and not _ended:
		_finish()
	if Settings.quit_after > 0.0 and Time.get_ticks_msec() / 1000.0 >= Settings.quit_after:
		Settings.quit_after = 0.0
		print("[feud-summary] time %.0f winner %d units %d buildings %d fields %d piles %d fps %d" % [
			sim.time, sim.winner, sim.units.size(), sim.buildings.size(), sim.fields.size(), sim.spoils.size(), Engine.get_frames_per_second()])
		Audio.quit_game()

func _finish() -> void:
	_ended = true
	cancel_aim()
	view.uncover()
	view.selected.clear()
	var won := sim.winner == me
	var note := "The enemy Lord fell after %d:%02d." % [int(sim.time) / 60, int(sim.time) % 60] if won else "The war lasted %d:%02d." % [int(sim.time) / 60, int(sim.time) % 60]
	if not FeudConfig.watch and FeudConfig.skip <= 0.0:
		if won:
			FeudConfig.wins += 1
			FeudConfig.guide = false
			FeudConfig.save()
		if _quick:
			var before := SkillLadder.quick_skill(FeudConfig.LADDER_ID)
			var now := SkillLadder.report(FeudConfig.LADDER_ID, won)
			if now != before:
				note += "  Next quick game: %s." % SkillLadder.label(FeudConfig.LADDER_ID)
	Audio.flat("front_match_win" if won else "front_match_loss", -3.0)
	await get_tree().create_timer(1.6).timeout
	if is_inside_tree():
		hud.show_result(won, note, history)

func again() -> void:
	get_tree().paused = false
	get_tree().reload_current_scene.call_deferred()

func leave_game() -> void:
	get_tree().paused = false
	if Party.leave_game():
		return
	get_tree().change_scene_to_file.call_deferred(MENU)

# --- What the player hears and is told ---------------------------------------------------

func _hear(sound: String, at: Vector2, volume := 0.0, gap := 90) -> void:
	var now := Time.get_ticks_msec()
	if now - int(_heard.get(sound, -9999)) < gap:
		return
	var far := at.distance_to(_focus) / (35.0 + _dist * 0.6)
	if far > 1.6:
		return
	_heard[sound] = now
	Audio.flat(sound, volume - far * 14.0 - _dist * 0.05, 0.08)

func _react() -> void:
	for e: Array in sim.events:
		if e[1] is Vector2 and not view.shows_spot(e[1]) and not (int(e[0]) == FeudSim.Ev.BELL or int(e[0]) == FeudSim.Ev.TRAINED):
			continue
		match int(e[0]):
			FeudSim.Ev.CLASH:
				_hear("front_hit_blade_%d" % (randi() % 3 + 1) if e[3] else "keep_brick", e[1], -13.0, 110)
				if int(e[2]) != me:
					_warn("fight", e[1], "")
			FeudSim.Ev.VOLLEY: _hear("throw", e[1], -11.0, 80)
			FeudSim.Ev.CHARGE: _hear("front_land_heavy", e[1], -6.0, 200)
			FeudSim.Ev.TOSS: _hear("front_land_heavy", e[1], -10.0, 140)
			FeudSim.Ev.RAIN: _hear("throw", e[2], -7.0, 60)
			FeudSim.Ev.CAST:
				if int(e[2]) == me or int(e[3]) == D.Unit.KNIGHTS:
					_hear("front_turn", e[1], -7.0, 250)
			FeudSim.Ev.RAISE: _hear("front_turn", e[1], -2.0, 200)
			FeudSim.Ev.BLOW:
				_hear("front_land_heavy", e[1], 4.0, 100)
				_hear("keep_crumble", e[1], -2.0, 100)
				if (e[1] as Vector2).distance_to(_focus) < 40.0:
					_shake = 0.35
			FeudSim.Ev.SHOT: _hear("keep_brick" if e[3] < 6.0 else "keep_crumble", e[1], 1.0, 120)
			FeudSim.Ev.FALL: _hear("front_destroy_%d" % (randi() % 2 + 1), e[1], -17.0, 160)
			FeudSim.Ev.COLLECT:
				if int(e[2]) == me:
					_hear("pickup", e[1], -12.0, 200)
			FeudSim.Ev.CLEARED:
				if int(e[2]) == me:
					_hear("keep_brick" if int(e[4]) == FeudMap.ROCK else "pull_crash", e[1], -8.0 if int(e[4]) == FeudMap.ROCK else -16.0, 250)
			FeudSim.Ev.PLACED:
				if int(e[2]) == me:
					_hear("pull_place", e[1], -6.0)
			FeudSim.Ev.BUILT:
				if int(e[2]) == me:
					_hear("front_confirm", e[1], -6.0)
					hud.alert("%s finished" % D.BUILDS[int(e[3])].name)
			FeudSim.Ev.BELL:
				var mine := int(e[2]) == me
				hud.alert("The bell rings: %s %s" % ["you begin the" if mine else "THE ENEMY BEGINS", str(D.UNITS[int(e[3])].name).trim_prefix("The ").to_upper()], FeudHud.GOLD if mine else FeudHud.BAD)
				Audio.flat("front_rival", -2.0)
				Audio.flat("front_confirm", -2.0)
				if not mine:
					pings.append([e[1], 0.0])
					_last_alert = e[1]
			FeudSim.Ev.RANK:
				if int(e[2]) == me:
					_hear("front_confirm", e[1], -8.0, 400)
			FeudSim.Ev.WILD:
				hud.alert("The elephants run wild!", FeudHud.GOLD)
				_hear("front_land_heavy", e[1], 3.0)
			FeudSim.Ev.CRAFT:
				if int(e[2]) == me:
					Audio.flat("front_confirm", -4.0)
					hud.alert("The smith is done: %s %s" % [D.CRAFTS[int(e[3])].name, D.NUMERALS[int(e[4])]], FeudHud.GOLD)
			FeudSim.Ev.TRAINED:
				if D.UNITS[int(e[3])].has("great"):
					hud.alert("%s: the %s is ready" % ["YOURS" if int(e[2]) == me else "THE ENEMY", str(D.UNITS[int(e[3])].name).trim_prefix("The ")], FeudHud.GOLD if int(e[2]) == me else FeudHud.BAD)
					Audio.flat("front_rival", -2.0)
				elif int(e[2]) == me:
					Audio.flat("front_pick", -12.0)
			FeudSim.Ev.BURNT:
				_hear("front_burn", e[1], -3.0, 300)
				if int(e[2]) == me:
					_warn("burn", e[1], "Riders are burning your fields!")
			FeudSim.Ev.WRECK:
				_hear("keep_crumble", e[1], 0.0, 200)
				if int(e[3]) < 0:
					_shake = 0.5 if (e[1] as Vector2).distance_to(_focus) < 50.0 else 0.0
				elif int(e[2]) == me:
					_warn("wreck", e[1], "%s lost" % D.BUILDS[int(e[3])].name)
	var lord := sim.lord(me)
	if lord != null and lord.fighting > 0.5 and lord.hp < lord.hp_max * 0.6:
		_warn("lord", lord.pos, "YOUR LORD IS IN DANGER!")
	for b: FeudSim.Building in sim.buildings.values():
		if b.side == me and b.hurt > 3.8:
			_warn("walls", b.pos, "%s under attack" % b.data().name)

func _warn(kind: String, at: Vector2, text: String) -> void:
	if FeudConfig.watch or sim.time < float(_quiet.get(kind, 0.0)):
		return
	_quiet[kind] = sim.time + 12.0
	_last_alert = at
	pings.append([at, 0.0])
	if text != "":
		hud.alert(text, FeudHud.BAD)
		Audio.flat("front_rival", -7.0)

# --- Camera ------------------------------------------------------------------------------

func _aim_camera() -> void:
	var pitch := lerpf(0.82, 1.08, zoom_out())
	var at := Vector3(_focus.x, 0, _focus.y)
	_cam.position = at + Vector3(0, sin(pitch), cos(pitch)) * _dist
	_cam.look_at(at)
	if _shake > 0.0:
		_cam.position += Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * _shake * _shake * 3.0

## 0 close to the men, 1 high above.
func zoom_out() -> float:
	return clampf((_dist - NEAR) / (FAR - NEAR), 0.0, 1.0)

func _move_camera(delta: float) -> void:
	var move := Vector2.ZERO
	if not hud.paused and not _ended:
		move.x = float(Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT)) - float(Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT))
		move.y = float(Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN)) - float(Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP))
		if get_window().has_focus() and not Settings.automated() and _drag == Vector2.INF and _line_from == Vector2.INF:
			var m := get_viewport().get_mouse_position()
			var size := get_viewport().get_visible_rect().size
			if Rect2(Vector2(-2, -2), size + Vector2(4, 4)).has_point(m):
				move.x += float(m.x > size.x - 4.0) - float(m.x < 4.0)
				move.y += float(m.y > size.y - 4.0) - float(m.y < 4.0)
	_focus += move.limit_length(1.0) * delta * (18.0 + _dist * 0.85)
	_focus = _focus.clamp(Vector2(8, 8), FeudMap.SIZE - Vector2(8, 2))
	_shake = maxf(0.0, _shake - delta)
	_dist = lerpf(_dist, _want_dist, 1.0 - exp(-delta * 12.0))
	_aim_camera()

func to_screen(p: Vector2, y := 0.0) -> Vector2:
	var at := Vector3(p.x, y, p.y)
	return _cam.unproject_position(at) if not _cam.is_position_behind(at) else Vector2(-999, -999)

func to_ground(screen: Vector2) -> Vector2:
	var from := _cam.project_ray_origin(screen)
	var dir := _cam.project_ray_normal(screen)
	if dir.y > -0.01:
		return _focus
	var hit := from - dir * (from.y / dir.y)
	return Vector2(hit.x, hit.z)

func seen_ground() -> PackedVector2Array:
	var s := get_viewport().get_visible_rect().size
	return PackedVector2Array([to_ground(Vector2.ZERO), to_ground(Vector2(s.x, 0)), to_ground(s), to_ground(Vector2(0, s.y))])

func look_at_spot(p: Vector2) -> void:
	_focus = p

# --- Choosing ----------------------------------------------------------------------------

func selection() -> Array:
	return view.selected.keys()

func _mine(builders := false, soldiers := false) -> Array:
	var out := []
	for id: int in view.selected:
		var c: FeudSim.Unit = sim.units.get(id)
		if c != null and c.side == me and (not builders or float(c.data().labour) > 0.0) and (not soldiers or float(c.data().labour) == 0.0):
			out.append(id)
	return out

func _yard() -> FeudSim.Building:
	for id: int in view.selected:
		var b: FeudSim.Building = sim.buildings.get(id)
		if b != null and b.side == me and (D.TRAINS.has(b.type) or b.type == D.Build.SMITHY) and b.done():
			return b
	return null

func select(ids: Array, add := false) -> void:
	if not add:
		view.selected.clear()
	for id: int in ids:
		view.selected[id] = true
	if not ids.is_empty():
		Audio.flat("ui_toggle", -14.0)

## The Lord and the masons who have had nothing to do for a moment.
func idle_builders() -> Array:
	return _idle

func _find_idle() -> void:
	_idle = []
	var since := {}
	if sim.winner < 0:
		for c: FeudSim.Unit in sim.side_units(me):
			if c.labour > 0.0 and c.orders.is_empty() and not c.working and not c.moving and c.inside == 0 and c.foe == 0:
				since[c.id] = _idle_since.get(c.id, sim.time)
				if sim.time - float(since[c.id]) >= IDLE_GRACE:
					_idle.append(c)
	_idle_since = since

## The next idle builder, or all of them.
func select_idle(all := false) -> void:
	var list := idle_builders()
	if list.is_empty():
		return
	if all:
		select(list.map(func(c: FeudSim.Unit) -> int: return c.id))
		var screen := get_viewport().get_visible_rect()
		if not list.any(func(c: FeudSim.Unit) -> bool: return screen.has_point(to_screen(c.pos))):
			look_at_spot((list[0] as FeudSim.Unit).pos)
		return
	var i := 0
	for k in list.size():
		if view.selected.has((list[k] as FeudSim.Unit).id):
			i = (k + 1) % list.size()
	select([(list[i] as FeudSim.Unit).id])
	look_at_spot((list[i] as FeudSim.Unit).pos)

## The unit or building under the pointer, units first. 0: none.
func _under(screen: Vector2) -> int:
	var best := 0
	var near := INF
	for c: FeudSim.Unit in sim.units.values():
		if c.inside != 0 or not view.shows(c):
			continue
		var p := view.unit_pos(c.id, blend)
		var mid := to_screen(p, 1.2)
		var r := maxf(15.0, mid.distance_to(to_screen(p + Vector2(float(c.data().radius) + 0.4, 0), 1.2)) * (1.0 if c.side == me else 1.25))
		var d := mid.distance_to(screen)
		if c.data().has("tall") or c.type == D.Unit.LORD:
			d = minf(d, to_screen(p, c.data().get("tall", 5.2)).distance_to(screen) + r - 16.0)
		if d < r and d < near:
			near = d
			best = c.id
	if best != 0:
		return best
	var g := to_ground(screen)
	for b: FeudSim.Building in sim.buildings.values():
		if not view.shows_house(b):
			continue
		if b.gap(g) <= 0.6 or b.gap(to_ground(screen + Vector2(0, 22))) <= 0.0:
			return b.id
	return 0

## An own building under the pointer that is not finished, whoever stands in front of it.
func _site(screen: Vector2) -> FeudSim.Building:
	var g := to_ground(screen)
	var low := to_ground(screen + Vector2(0, 22))
	for b: FeudSim.Building in sim.buildings.values():
		if b.side == me and not b.done() and (b.gap(g) <= 0.6 or b.gap(low) <= 0.0):
			return b
	return null

## The site a click would go on with while a new building is being placed.
func _site_placing(screen: Vector2) -> FeudSim.Building:
	return null if sim.why_not(me, _placing, sim.snap(_placing, to_ground(screen))) == "" else _site(screen)

func _find_hover() -> FeudSim.Building:
	if _mine(true).is_empty() or get_viewport().gui_get_hovered_control() != null:
		return null
	if _placing >= 0:
		return _site_placing(_mouse_at)
	if aiming() or _drag != Vector2.INF or drawing():
		return null
	var id := _under(_mouse_at)
	if sim.units.has(id) and (sim.units[id] as FeudSim.Unit).side != me:
		return null
	return _site(_mouse_at)

func drag_rect() -> Rect2:
	if _drag == Vector2.INF:
		return Rect2()
	return Rect2(_drag, _mouse_at - _drag).abs()

func aiming() -> bool:
	return _fight or _blow or _gather or _placing >= 0 or _cast >= 0

func cancel_aim() -> void:
	_blow = false
	_fight = false
	_gather = false
	_line_from = Vector2.INF
	_placing = -1
	_cast = -1

func cursor_hint() -> String:
	if hover != null:
		return "%s: go on building the %s (%d%%).  Shift: add it to the chain" % ["Click" if _placing >= 0 else "Right click", D.BUILDS[hover.type].name, int(hover.progress * 100.0)]
	if _placing >= 0:
		var at := sim.snap(_placing, to_ground(_mouse_at))
		var no := sim.why_not(me, _placing, at)
		if no != "":
			return no
		if _placing == D.Build.FARM:
			var sum := 0.0
			for f in sim.farm_plan(at):
				sum += sim.field_yield(f)
			return "Grows to +%.1f food a second.  Green: rich soil.  Right click: cancel" % sum
		return "Click to build the %s.  Shift: several.  Right click: cancel" % D.BUILDS[_placing].name
	if _blow:
		return "Click where the Lord strikes.  Right click: cancel"
	if _cast >= 0:
		return "%s: click where.  Right click: cancel" % D.SKILL[_cast].name
	if _fight:
		return "Click where to fight, or hold and draw a line.  Right click: cancel"
	if drawing():
		var p := plan()
		if not p.has("middle"):
			return "They form up along the line"
		var worth := sim.worth(me, p.middle, p.radius, p.what)
		var gains := []
		if worth.x > 0.0:
			gains.append("+%d iron" % int(worth.x))
		if worth.y > 0.0:
			gains.append("+%d food" % int(worth.y))
		return "%s:  %s" % [{D.Take.TREES: "Fell all trees in here", D.TAKE_IRON: "Collect all stones and spoils in here"}.get(p.what, "Collect everything in here"), ",  ".join(gains) if not gains.is_empty() else "nothing"]
	if _gather:
		return "Click a tree, a rock or spoils, or hold and draw a circle.  Shift: several.  Right click: cancel"
	return ""

# --- Orders from the player --------------------------------------------------------------

func start_placing(type: int) -> void:
	if not _mine(true).is_empty():
		cancel_aim()
		_placing = type

func start_fight() -> void:
	if not _mine().is_empty():
		cancel_aim()
		_fight = true

## The builders collect what the player clicks, or all in the circle he draws from its middle.
func start_gather() -> void:
	if not _mine(true).is_empty():
		cancel_aim()
		_gather = true

## The Lord's great blow: aim it, he walks up and strikes.
func start_blow() -> void:
	var lord := sim.lord(me)
	if lord == null or not view.selected.has(lord.id):
		return
	if lord.rest > 0.0 or sim.sides[me].food < D.BLOW_FOOD:
		hud.alert("The Lord must rest: %d s" % ceili(lord.rest) if lord.rest > 0.0 else "The great blow takes %d food" % int(D.BLOW_FOOD), FeudHud.BAD)
		Audio.flat("denied", -8.0)
		return
	cancel_aim()
	_blow = true

## The skill of one kind of chosen men: at once, or after a click where it shall fall.
func use_skill(type: int) -> void:
	var ids := of_kind(type)
	if ids.is_empty():
		return
	if ids.all(func(id: int) -> bool: return (sim.units[id] as FeudSim.Unit).hush > 0.0):
		hud.alert("%s: not yet" % D.SKILL[type].name, FeudHud.BAD)
		Audio.flat("denied", -8.0)
		return
	cancel_aim()
	if D.SKILL[type].at == "ground":
		_cast = type
	elif sim.order_cast(ids, type) == 0:
		Audio.flat("denied", -8.0)
	else:
		Audio.flat("front_confirm", -8.0)

func of_kind(type: int) -> Array:
	return _mine().filter(func(id: int) -> bool: return (sim.units[id] as FeudSim.Unit).type == type)

func toggle_auto(type: int) -> void:
	sim.order_auto(me, type, not sim.sides[me].auto[type])
	Audio.flat("ui_toggle", -8.0)

## For the marks: {type, at, ids} while a skill is being aimed.
func skill_aim() -> Dictionary:
	return {"type": _cast, "at": to_ground(_mouse_at), "ids": of_kind(_cast)} if _cast >= 0 else {}

## Only the men of this kind stay chosen (or all but them).
func narrow(type: int, away := false) -> void:
	select(selection().filter(func(id: int) -> bool: return sim.units.has(id) and ((sim.units[id] as FeudSim.Unit).type == type) != away))

func blow_aim() -> Vector2:
	return to_ground(_mouse_at) if _blow else Vector2.INF

func stop() -> void:
	sim.order_stop(_mine())

## `loop`: it goes back on the list each time it comes out.
func train(type: int, loop := false) -> void:
	var y := _yard()
	if y != null and sim.train(y.id, type, loop):
		if Input.is_key_pressed(KEY_SHIFT) and type < D.SMITH:
			for i in 4:
				sim.train(y.id, type, loop)
		Audio.flat("ui_click", -8.0)
	else:
		Audio.flat("denied", -10.0)

## The yard goes through its list again and again.
func repeat() -> void:
	var y := _yard()
	if y != null:
		sim.set_again(y.id, not y.again)
		Audio.flat("ui_toggle", -8.0)

func cancel_training(id: int, index: int) -> void:
	sim.untrain(id, index)

func tear_down() -> void:
	for id: int in view.selected.keys():
		var b: FeudSim.Building = sim.buildings.get(id)
		if b != null and b.side == me:
			view.before_step()
			sim.raze_own(id)
			view.after_step()

func map_click(p: Vector2, right: bool) -> void:
	if _fight and not right:
		_order_fight(p)
	elif right and not _mine().is_empty():
		sim.order_move(_mine(), p, false, Input.is_key_pressed(KEY_SHIFT))
		Audio.flat("ui_click", -10.0)
	elif not right:
		look_at_spot(p)

func _order_fight(p: Vector2) -> void:
	sim.order_move(_mine(), p, true, Input.is_key_pressed(KEY_SHIFT))
	Audio.flat("front_turn", -10.0)
	if not Input.is_key_pressed(KEY_SHIFT):
		_fight = false

func _show_ghost() -> void:
	if _placing >= 0 and _mine(true).is_empty():
		_placing = -1
	if _cast >= 0 and of_kind(_cast).is_empty():
		_cast = -1
	if _gather and _mine(true).is_empty():
		cancel_aim()
	var at := Vector2i.ZERO
	var ok := false
	if _placing >= 0:
		at = sim.snap(_placing, to_ground(_mouse_at))
		ok = sim.why_not(me, _placing, at) == ""
	hover = _find_hover()
	view.ghost(_placing if hover == null else -1, at, ok)

func _place(screen: Vector2) -> void:
	var site := _site_placing(screen)
	if site != null:   # one that stands half built: go on with it
		_go_on(site, Input.is_key_pressed(KEY_SHIFT))
		if not Input.is_key_pressed(KEY_SHIFT):
			_placing = -1
		return
	var at := sim.snap(_placing, to_ground(screen))
	if sim.why_not(me, _placing, at) != "":
		Audio.flat("denied", -8.0)
		return
	var more := Input.is_key_pressed(KEY_SHIFT)
	sim.order_build(_mine(true), _placing, at, more)
	Audio.flat("pull_grab", -8.0)
	if not more:
		_placing = -1

func _go_on(site: FeudSim.Building, more: bool) -> void:
	sim.order_help(_mine(true), site.id, more)
	Audio.flat("pull_grab", -8.0)

## A drawn line: soldiers form up along it. For builders alone it is a circle to collect in, from its middle out.
func _begin_line(screen: Vector2) -> void:
	_line_from = screen
	_line = PackedVector2Array([to_ground(screen)])

func drawing() -> bool:
	if _gather:
		return _line_from != Vector2.INF and _mouse_at.distance_to(_line_from) > 12.0
	return _line_from != Vector2.INF and _line_length() > 5.0 and _mouse_at.distance_to(_line_from) > 12.0

func _line_length() -> float:
	var sum := 0.0
	for i in range(1, _line.size()):
		sum += _line[i].distance_to(_line[i - 1])
	return sum

## What there is to collect under the pointer: {what: one of D.Take, at}, or nothing.
func _growth_under(screen: Vector2) -> Dictionary:
	for s: Vector2 in [screen, screen + Vector2(0, 22)]:   # at the foot of a tree, or on it
		var p := to_ground(s)
		for heap: Dictionary in sim.spoils:
			if (heap.pos as Vector2).distance_to(p) < 3.5 and (view.eyes < 0 or sim.been(view.eyes, heap.pos)):
				return {"what": D.Take.SPOILS, "at": heap.pos}
		if not Rect2(Vector2.ZERO, FeudMap.SIZE).has_point(p):
			continue
		var t := FeudMap.tile(p)
		if sim.map.at(t) == FeudMap.WOODS:
			return {"what": D.Take.TREES, "at": FeudMap.center(t)}
		if sim.map.at(t) == FeudMap.ROCK:   # in a heap of rocks the nearest one gets to
			var near := Array(sim.growth(p, 12.0, D.Take.STONES)).filter(func(r: Vector2i) -> bool: return sim.map.in_reach(r))
			near.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return FeudMap.center(a).distance_squared_to(p) < FeudMap.center(b).distance_squared_to(p))
			if not near.is_empty():
				return {"what": D.Take.STONES, "at": FeudMap.center(near[0])}
	return {}

## Sends the builders to one tree, stone or heap. False when there is none.
func _gather_one(screen: Vector2, more: bool) -> bool:
	var g := _growth_under(screen)
	if g.is_empty():
		return false
	sim.order_collect(_mine(true), g.at, more, 3.0 if g.what == D.Take.SPOILS else 1.0, g.what)
	return true

## What is being drawn, for the marks: {spots} or {middle, radius, what}.
func plan() -> Dictionary:
	if not drawing():
		return {}
	if _gather or not _fight and _mine(false, true).is_empty() and sim.lord(me) != null and not view.selected.has(sim.lord(me).id):
		# As in BAR: a circle begun on a tree is for trees, on a stone or spoils for iron, else for all.
		var g := _growth_under(_line_from)
		var what: int = D.TAKE_ALL if g.is_empty() else (D.Take.TREES if g.what == D.Take.TREES else D.TAKE_IRON)
		return {"middle": _line[0], "radius": clampf(_line[0].distance_to(to_ground(_mouse_at)), 3.0, 80.0), "what": what}
	var ids := _mine()
	var mid := Vector2.ZERO
	for id: int in ids:
		mid += (sim.units[id] as FeudSim.Unit).pos / ids.size()
	return {"spots": FeudSim.line_spots(_line, ids.size(), mid, FeudSim.spacing(ids.map(func(id: int) -> FeudSim.Unit: return sim.units[id])))[0]}

func _end_line(screen: Vector2) -> void:
	_mouse_at = screen
	var last := to_ground(screen).clamp(Vector2(3, 3), FeudMap.SIZE - Vector2(3, 3))
	if _line[-1].distance_to(last) > 0.3:   # the hand may be faster than the pictures
		_line.append(last)
	var ids := _mine()
	if drawing() and not ids.is_empty():
		var more := Input.is_key_pressed(KEY_SHIFT)
		var p := plan()
		if p.has("middle"):
			if sim.worth(me, p.middle, p.radius, p.what) == Vector2.ZERO:
				Audio.flat("denied", -8.0)
				_line_from = Vector2.INF
				return
			sim.order_collect(_mine(true), p.middle, more, p.radius, p.what)
		else:
			sim.order_line(ids, _line, _fight, more)
		Audio.flat("front_turn", -10.0)
		if not more:
			_fight = false
			_gather = false
	elif _gather:
		var more := Input.is_key_pressed(KEY_SHIFT)
		if _gather_one(screen, more):
			Audio.flat("ui_click", -10.0)
			_gather = more
		else:
			Audio.flat("denied", -8.0)
	elif _fight:
		_order_fight(to_ground(screen))
	else:
		_act(screen)
	_line_from = Vector2.INF

## The right click: whatever makes sense there.
func _act(screen: Vector2) -> void:
	var p := to_ground(screen)
	var more := Input.is_key_pressed(KEY_SHIFT)
	var all := _mine()
	if all.is_empty():
		var y := _yard()
		if y != null:
			sim.set_rally(y.id, p)
			Audio.flat("ui_click", -10.0)
		return
	var builders := _mine(true)
	var soldiers := _mine(false, true)
	var id := _under(screen)
	var foe: FeudSim.Unit = sim.units.get(id)
	var b: FeudSim.Building = sim.buildings.get(id)
	if foe != null and foe.side == me and not builders.is_empty():   # the men at work stand in front of it
		b = _site(screen)
	Audio.flat("ui_click", -10.0)
	if foe != null and foe.side != me or b != null and b.side != me:
		sim.order_attack(all if soldiers.is_empty() else soldiers, id, more)
		if not soldiers.is_empty() and not builders.is_empty():
			sim.order_move(builders, p, false, more)
		return
	var lord := sim.lord(me)
	if b != null and b.type == D.Build.KEEP and lord != null and builders.has(lord.id) and b.hp > b.hp_max - 1.0:
		sim.order_shelter(lord.id)
		builders.erase(lord.id)
		if not builders.is_empty():
			sim.order_move(builders, p, false, more)
	elif b != null and not builders.is_empty() and (not b.done() or b.hp < b.hp_max - 1.0 or D.TRAINS.has(b.type) or b.type == D.Build.SMITHY):
		sim.order_help(builders, b.id, more)
	elif not builders.is_empty() and _spoils_at(p):
		sim.order_collect(builders, p, more)
	elif not builders.is_empty() and soldiers.is_empty() and _gather_one(screen, more):
		return
	elif not builders.is_empty():
		sim.order_move(all, p, false, more)
		return
	if not soldiers.is_empty():
		# Riders sent onto an enemy field burn it.
		sim.order_move(soldiers, p, sim.fields.has(FeudMap.block(p)) and (sim.buildings[sim.fields[FeudMap.block(p)]] as FeudSim.Building).side != me, more)

func _spoils_at(p: Vector2) -> bool:
	for s: Dictionary in sim.spoils:
		if (s.pos as Vector2).distance_to(p) < 3.5 and (view.eyes < 0 or sim.been(view.eyes, s.pos)):
			return true
	return false

# --- Input -------------------------------------------------------------------------------

func _input(e: InputEvent) -> void:
	if e is InputEventMouse:
		_mouse_at = e.position
		if _line_from != Vector2.INF and e is InputEventMouseMotion:
			var p := to_ground(e.position).clamp(Vector2(3, 3), FeudMap.SIZE - Vector2(3, 3))
			if _line[-1].distance_to(p) > 1.5 and _line.size() < 200:
				_line.append(p)
	# A drag may end over a panel, which would swallow the release.
	if e is InputEventMouseButton and not e.pressed:
		if _line_from != Vector2.INF and e.button_index == (MOUSE_BUTTON_LEFT if _fight or _gather else MOUSE_BUTTON_RIGHT):
			if not _ended and not hud.paused:
				_end_line(e.position)
			_line_from = Vector2.INF
		if e.button_index == MOUSE_BUTTON_MIDDLE:
			_panning = false
		elif e.button_index == MOUSE_BUTTON_LEFT and _drag != Vector2.INF:
			if not _ended and not hud.paused:
				_choose(e.position, e.shift_pressed)
			_drag = Vector2.INF

func _unhandled_input(e: InputEvent) -> void:
	if _ended or hud.paused:
		return
	if e is InputEventMouseButton:
		_mouse(e)
	elif e is InputEventMouseMotion and _panning:
		_focus -= to_ground(e.position) - to_ground(e.position - e.relative)
	elif e is InputEventPanGesture:
		_want_dist = clampf(_want_dist * (1.0 + e.delta.y * 0.04), NEAR, FAR)
	elif e is InputEventMagnifyGesture:
		_want_dist = clampf(_want_dist / e.factor, NEAR, FAR)
	elif e is InputEventKey and e.pressed and not e.echo:
		_key(e)
	elif e is InputEventJoypadButton and e.pressed and e.button_index == JOY_BUTTON_START:
		hud.toggle_pause()

func _mouse(e: InputEventMouseButton) -> void:
	match e.button_index:
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
			if e.pressed:
				var before := to_ground(e.position)
				_want_dist = clampf(_want_dist * (0.88 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 1.14), NEAR, FAR)
				if e.button_index == MOUSE_BUTTON_WHEEL_UP:   # towards the pointer
					_focus = _focus.lerp(before, 0.1)
		MOUSE_BUTTON_MIDDLE when e.pressed:
			_panning = true
		MOUSE_BUTTON_RIGHT:
			if e.pressed:
				if aiming():
					cancel_aim()
					_line_from = Vector2.INF
				else:
					_begin_line(e.position)
		MOUSE_BUTTON_LEFT:
			if e.pressed:
				if _blow:
					if sim.order_blow(sim.lord(me).id, to_ground(e.position)):
						Audio.flat("front_confirm", -6.0)
					_blow = false
				elif _cast >= 0:
					if sim.order_cast(of_kind(_cast), _cast, to_ground(e.position).clamp(Vector2(3, 3), FeudMap.SIZE - Vector2(3, 3))) > 0:
						Audio.flat("front_confirm", -6.0)
					if not e.shift_pressed:
						_cast = -1
				elif _placing >= 0:
					_place(e.position)
				elif _fight or _gather:
					_begin_line(e.position)
				else:
					_drag = e.position

func _choose(end: Vector2, add: bool) -> void:
	var box := Rect2(_drag, end - _drag).abs()
	if box.size.length() > 8.0:
		var ids := []
		var soldiers := []
		for c: FeudSim.Unit in sim.side_units(me):
			if box.has_point(to_screen(c.pos, 1.0)):
				ids.append(c.id)
				if D.is_soldier(c.type):
					soldiers.append(c.id)
		# A box over an army takes the soldiers and leaves the masons to their work.
		select(soldiers if not soldiers.is_empty() else ids, add)
		return
	var id := _under(end)
	var site: FeudSim.Building = sim.buildings.get(id)
	if add and site != null and site.side == me and not site.done() and not _mine(true).is_empty():
		_go_on(site, true)
		return
	var now := Time.get_ticks_msec()
	if id != 0 and now - _last_click < 320 and sim.units.has(id) and (sim.units[id] as FeudSim.Unit).side == me:
		var type := (sim.units[id] as FeudSim.Unit).type
		var screen := get_viewport().get_visible_rect()
		var same := []
		for c: FeudSim.Unit in sim.side_units(me):
			if c.type == type and screen.has_point(to_screen(c.pos)):
				same.append(c.id)
		select(same, add)
	else:
		select([id] if id != 0 else [], add)
	_last_click = now

## Chooses group 1-9. Twice in a row: looks there too.
func call_group(n: int) -> void:
	var key := KEY_0 + n
	if not _groups.has(key):
		return
	var live := _living(key)
	if _last_group[0] == key and Time.get_ticks_msec() - int(_last_group[1]) < 320 and not live.is_empty():
		look_at_spot((sim.units[live[0]] as FeudSim.Unit).pos)
	select(live)
	_last_group = [key, Time.get_ticks_msec()]

func _living(key: int) -> Array:
	return (_groups[key] as Array).filter(func(id: int) -> bool: return sim.units.has(id))

## The groups with anybody left in them: [number, most common kind, how many].
func groups() -> Array:
	var out := []
	for key: int in range(KEY_1, KEY_9 + 1):
		if not _groups.has(key):
			continue
		var counts := {}
		var live := _living(key)
		for id: int in live:
			var t: int = (sim.units[id] as FeudSim.Unit).type
			counts[t] = int(counts.get(t, 0)) + 1
		if not live.is_empty():
			var kinds := counts.keys()
			kinds.sort_custom(func(a: int, b: int) -> bool: return counts[a] > counts[b] or counts[a] == counts[b] and a < b)
			out.append([key - KEY_0, kinds[0], live.size()])
	return out

func _key(e: InputEventKey) -> void:
	var key := e.physical_keycode if e.physical_keycode != 0 else e.keycode
	if key >= KEY_1 and key <= KEY_9:
		if e.ctrl_pressed or e.meta_pressed:
			_groups[key] = _mine()
		else:
			call_group(key - KEY_0)
		return
	match key:
		KEY_ESCAPE:
			if aiming():
				cancel_aim()
			else:
				hud.toggle_pause()
		KEY_F: start_fight()
		KEY_V: start_blow()
		KEY_U: start_gather()
		KEY_X: stop()
		KEY_C: select(sim.side_units(me).filter(func(c: FeudSim.Unit) -> bool: return D.is_soldier(c.type)).map(func(c: FeudSim.Unit) -> int: return c.id))
		KEY_TAB, KEY_BACKTAB: select_idle(e.shift_pressed)
		KEY_SPACE:
			var lord := sim.lord(me)
			look_at_spot(_last_alert if _last_alert != Vector2.INF else (lord.pos if lord != null else _focus))
			_last_alert = Vector2.INF
		KEY_DELETE, KEY_BACKSPACE: tear_down()
		_:
			var i := [KEY_Q, KEY_E, KEY_R, KEY_T, KEY_G, KEY_B, KEY_H, KEY_N, KEY_J, KEY_K].find(key)
			if i >= 0:
				if not _mine(true).is_empty():
					if i < D.BUILDABLE.size():
						start_placing(D.BUILDABLE[i])
				elif _yard() != null and _yard().type == D.Build.SMITHY:
					if i < 3:
						train(D.SMITH + i)
				elif _yard() != null and i < D.TRAINS[_yard().type].size():
					train(D.TRAINS[_yard().type][i], e.alt_pressed)
				elif _yard() != null and key == KEY_B:
					repeat()
				elif i < D.SKILL_ORDER.size() and not of_kind(D.SKILL_ORDER[i]).is_empty():
					if e.alt_pressed:
						toggle_auto(D.SKILL_ORDER[i])
					else:
						use_skill(D.SKILL_ORDER[i])
				else:
					return
			else:
				return
	get_viewport().set_input_as_handled()
