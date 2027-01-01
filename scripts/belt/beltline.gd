extends Node2D
## The Beltline scene, the same on every peer (scenes/belt.tscn). The host's
## BeltServer runs the war; everybody else runs a copy of it from the ticks
## the host sends (BL_TICK), checks it against the host's sums and asks for
## the whole state if they ever differ. What a player does goes to the host
## and comes back inside a tick; only the own drone's flight is shown at once.
##
## Mouse: left drag from machine to machine lays a belt; pick a tool (1-0) to
## build; right click removes. WASD fly, F attack, G hold, T flag, R turn /
## recipe, wheel zoom. Pad: left stick flies, right stick points.

const MENU := "res://scenes/belt_menu.tscn"
const D = preload("res://scripts/belt/belt_data.gd")
const K = D.K
const Op = BeltSim.Op
const Phase = BeltServer.Phase
const TILE := BeltView.TILE
const TOOLS := [K.BELT, K.MINER, K.SMELTER, K.FACTORY, K.PRESS, K.TURRET, K.TESLA, K.WALL, K.SPLITTER, K.MAGNET]
## Ticks a client may hold back before it hurries.
const BUFFER := 3
const FLY := D.DRONE_SPEED * D.TPS * BeltView.PX

var server: BeltServer
var view: BeltView
var hud: BeltHud
var cam: Camera2D
var mirror: BeltSim
var lobby := {}
var phase := Phase.LOBBY
var report := {}
var paused := false
var my_team := 0
## Index into TOOLS, -1: the bare hand.
var tool := -1
var turn := 0
var recipe := 0
## The tile under the pointer, and the pointer in the world.
var cell := Vector2i(-1, -1)
var aim := Vector2.ZERO
var test_pointer := Vector2(INF, INF)
var zoom := 0.52

var _ticks: Array = []
var _acc := 0.0
var _asked_at := -9.0
var _my_pos := Vector2(INF, INF)
var _sent_pos := Vector2(INF, INF)
var _move_in := 0.0
var _was_down := false
var _drag := Vector2i(-1, -1)
var _drag_to := Vector2i(-1, -1)
var _drag_path: Array = []
var _sweep := false
var _pad_aim := Vector2(220, 0)
var _shake := 0.0
var _elapsed := 0.0
var _alarm_at := -99.0
var _raid_at := -99.0
var _sound_at := {}
var _auto: BeltBot
var _auto_todo: Array = []
## The coach: what this player has done (see BeltHud).
var did := {}
var _income: Array = []
var stats := {"ticks": 0, "sums_ok": 0, "sums_bad": 0, "states": 0, "gaps": 0, "sent": 0, "worst_ms": 0.0}

func _ready() -> void:
	BeltConfig.ensure()
	Settings.last_game = "belt"
	if not Net.active():
		Net.host_lan(Settings.port)
	view = BeltView.new()
	add_child(view)
	cam = Camera2D.new()
	add_child(cam)
	cam.make_current()
	hud = BeltHud.new()
	hud.game = self
	add_child(hud)
	PartyExitBar.attach(self, func() -> bool: return phase != Phase.PLAY)
	Audio.play_music("bl_loop")
	Net.message.connect(_on_message)
	Net.session_ended.connect(_on_session_ended)
	Net.peer_gone.connect(_on_peer_gone)
	view.my_pid = Net.local_id
	if Net.is_host():
		server = BeltServer.new(self)
		server.stepped = _after_step
		server.add_local(Net.local_id, Settings.player_name)
		_on_lobby(server.lobby())
		Lan.game_tag = "belt"
		Lan.game_map = "co-op" if server.coop else "versus"
		if BeltConfig.is_quick() or BeltConfig.start_now:
			server.start_war()
	else:
		var w: Dictionary = Net.welcome_state
		_on_lobby(w.get("lobby", {}))
		var bytes: Variant = w.get("state", PackedByteArray())
		if bytes is PackedByteArray and not (bytes as PackedByteArray).is_empty():
			_on_state(bytes)
	Net.set_dispatch(true)
	print("[belt] %s" % ("hosting" if server != null else "joined"))

func _exit_tree() -> void:
	if server != null:
		server.shutdown()
		Lan.game_tag = ""
		Lan.game_map = ""
	if _auto != null:
		_auto.stop()
	Net.set_dispatch(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func sim() -> BeltSim:
	return server.sim if server != null else mirror

func me() -> BeltSim.Drone:
	var s := sim()
	return s.drone(Net.local_id) if s != null else null

func name_of(pid: int) -> String:
	if pid < 0:
		return "%s BOT" % BeltConfig.SKILL_NAMES[int(lobby.get("skill", 1))].to_upper()
	return str(view.names.get(pid, "?"))

# --- Messages --------------------------------------------------------------------------------------------

func _on_message(from: int, msg: Array) -> void:
	var kind: int = msg[0]
	if server != null and kind in Proto.FROM_CLIENT:
		server.handle(from, msg)
		return
	match kind:
		Proto.BL_LOBBY: _on_lobby(msg[1])
		Proto.BL_STATE:
			if server != null:
				_new_war()
			else:
				_on_state(msg[1])
		Proto.BL_TICK:
			if server == null:
				_ticks.append(msg)
		Proto.BL_END: _on_end(msg[1])
		Proto.LEFT:
			hud.feed("%s left" % name_of(int(msg[1])), UiTheme.MUTED)

func _on_lobby(info: Dictionary) -> void:
	var had := view.names.duplicate()
	lobby = info
	view.names.clear()
	for row: Array in info.get("players", []):
		view.names[int(row[0])] = str(row[1])
		if int(row[0]) == Net.local_id:
			my_team = int(row[2])
		elif not had.is_empty() and not had.has(int(row[0])):
			hud.feed("%s joined %s" % [row[1], D.TEAM_NAMES[int(row[2])]], D.TEAM_COLORS[int(row[2])])
			Audio.flat("bl_join", -8.0)
	var was := phase
	phase = int(info.get("phase", 0)) as BeltServer.Phase
	if phase != was and phase == Phase.LOBBY:
		report = {}
	hud.refresh_lobby()

func _on_state(bytes: PackedByteArray) -> void:
	var s := BeltSim.unpack(bytes)
	if s == null:
		print("[belt] unreadable state")
		return
	stats.states += 1
	var fresh := mirror == null or s.tick < mirror.tick or s.map.seed != mirror.map.seed
	mirror = s
	_ticks = _ticks.filter(func(t: Array) -> bool: return int(t[1]) > s.tick)
	if fresh:
		_new_war()
	else:
		view.set_sim(mirror)

func _new_war() -> void:
	report = {}
	did = {}
	_income.clear()
	var d := me()
	_my_pos = Vector2(d.x, d.y) * BeltView.PX if d != null else Vector2(INF, INF)
	_sent_pos = _my_pos
	_drag = Vector2i(-1, -1)
	view.selected = 0
	view.set_sim(sim())
	var c := sim().core(my_team)
	cam.position = BeltView.world(c.cx(), c.cy()) + Vector2(420 if my_team == 0 else -420, 0)
	hud.war_starts()
	Audio.flat("bl_start", -4.0)
	if Settings.bot:
		if _auto != null:
			_auto.stop()
		_auto = BeltBot.new(my_team, 1, 77 + Net.local_id)
		_auto.threaded = true
		_auto_todo.clear()

func _on_end(r: Dictionary) -> void:
	report = r
	var won := int(r.get("winner", 2)) == my_team
	Audio.flat("bl_win" if won else "bl_lose", 0.0)
	print("[belt] war over: %s" % ("we won" if won else "we lost"))

# --- Time ---------------------------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_elapsed += delta
	if Settings.quit_after > 0.0 and _elapsed >= Settings.quit_after:
		_quit_summary()
		return
	if server != null:
		server.tick_once()

## After every tick, on the host and on clients.
func _after_step() -> void:
	var s := sim()
	_acc = 0.0
	stats.ticks += 1
	if view.sim != s:
		view.set_sim(s)
	view.take(s.events)
	_hear(s.events)
	if s.tick % D.TPS == 0:
		_income.append(int(s.stats[my_team][4]) + int(s.stats[my_team][3]))
		if _income.size() > 16:
			_income.pop_front()
	if _auto != null:
		_autopilot()

## Metal a minute, from the core line and scrap over the last 15 s.
func income() -> int:
	if _income.size() < 3:
		return 60
	return int((_income[-1] - _income[0]) * 60.0 / (_income.size() - 1)) + 60

func _play_ticks(delta: float) -> void:
	_acc += delta
	var ran := 0
	while not _ticks.is_empty() and ran < 40 and (_acc >= D.DT or _ticks.size() > BUFFER):
		var m: Array = _ticks.pop_front()
		if mirror == null or int(m[1]) <= mirror.tick:
			continue
		if int(m[1]) != mirror.tick + 1:
			stats.gaps += 1
			_ask_state()
			_ticks.clear()
			return
		var left := _acc - D.DT
		mirror.step(m[2])
		if BeltConfig.desync > 0 and mirror.tick >= BeltConfig.desync:
			BeltConfig.desync = 0
			mirror.metal[0] += 1
		ran += 1
		_after_step()
		_acc = clampf(left, 0.0, D.DT)
		if int(m[3]) != 0:
			if mirror.checksum() == int(m[3]):
				stats.sums_ok += 1
			else:
				stats.sums_bad += 1
				print("[belt] tick %d differs from the host's: asking for the state" % mirror.tick)
				_ask_state()

func _ask_state() -> void:
	if _elapsed - _asked_at > 1.5:
		_asked_at = _elapsed
		Net.send_to_host([Proto.BL_RESYNC, mirror.tick if mirror != null else 0])

func _process(delta: float) -> void:
	if server == null:
		_play_ticks(delta)
	else:
		_acc += delta
	view.alpha = clampf(_acc / D.DT, 0.0, 1.0)
	_shake = maxf(0.0, _shake - delta * 2.0)
	var s := sim()
	if s == null or view.sim == null:
		_menu_camera(delta)
		return
	_fly(delta)
	_point()
	_update_camera(delta)
	_update_ghost()

func _menu_camera(_delta: float) -> void:
	cam.position = BeltView.SIZE * 0.5
	cam.zoom = Vector2.ONE * 0.3

# --- The drone and the camera ----------------------------------------------------------------------------------

func _fly(delta: float) -> void:
	var d := me()
	if d == null:
		return
	if d.down > 0 or _my_pos.x == INF:
		_my_pos = Vector2(d.x, d.y) * BeltView.PX
		_sent_pos = _my_pos
		_was_down = d.down > 0
		view.my_pos = _my_pos
		return
	if _was_down:
		_was_down = false
		_my_pos = Vector2(d.x, d.y) * BeltView.PX
	var v := Vector2.ZERO
	if not blocked() and _auto == null:
		v = Input.get_vector("move_left", "move_right", "move_up", "move_down")
		if v.length() < 0.2:
			v = Vector2(int(Input.is_physical_key_pressed(KEY_D)) - int(Input.is_physical_key_pressed(KEY_A)),
				int(Input.is_physical_key_pressed(KEY_S)) - int(Input.is_physical_key_pressed(KEY_W)))
	if v != Vector2.ZERO:
		_my_pos += v.limit_length(1.0) * FLY * delta
		did["fly"] = float(did.get("fly", 0.0)) + delta
	_my_pos = _my_pos.clamp(Vector2.ZERO, BeltView.SIZE)
	view.my_pos = _my_pos
	_move_in -= delta
	if _move_in <= 0.0 and _my_pos.distance_to(_sent_pos) > 1.0:
		_move_in = 0.066
		_sent_pos = _my_pos
		# Reliable once it stops, so the last word always arrives.
		Net.send_to_host([Proto.BL_MOVE, _my_pos / BeltView.PX], v == Vector2.ZERO)

func _update_camera(delta: float) -> void:
	var vp := get_viewport().get_visible_rect().size
	var want := _my_pos if _my_pos.x != INF else cam.position
	if not Pad.using_pad and not blocked():
		want += (pointer() - vp * 0.5).limit_length(500.0) * 0.35 / zoom * float(not Settings.automated())
	var half := vp * 0.5 / zoom
	var pad := Vector2(120, 130) / zoom
	want.x = clampf(want.x, minf(half.x - pad.x, BeltView.SIZE.x * 0.5), maxf(BeltView.SIZE.x - half.x + pad.x, BeltView.SIZE.x * 0.5))
	want.y = clampf(want.y, minf(half.y - pad.y, BeltView.SIZE.y * 0.5), maxf(BeltView.SIZE.y - half.y + pad.y, BeltView.SIZE.y * 0.5))
	cam.position = cam.position.lerp(want, minf(1.0, delta * 7.0))
	cam.zoom = cam.zoom.lerp(Vector2.ONE * zoom, minf(1.0, delta * 12.0))
	cam.offset = Vector2(randf_range(-1, 1), randf_range(-1, 1)) * _shake * _shake * 22.0 * (Settings.shake_strength if Settings.screen_shake else 0.0)
	view.view_rect = Rect2(cam.position - vp * 0.5 / cam.zoom.x, vp / cam.zoom.x)

## The pointer: the mouse, or a mark the right stick pushes round the drone.
func _point() -> void:
	if Pad.using_pad:
		var stick := Vector2(Input.get_joy_axis(0, JOY_AXIS_RIGHT_X), Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y))
		if stick.length() > 0.2:
			_pad_aim = (_pad_aim + stick * get_process_delta_time() * 700.0).limit_length(D.REACH * TILE * 0.95)
		aim = _my_pos + _pad_aim
	else:
		aim = get_viewport().get_canvas_transform().affine_inverse() * pointer()
	cell = Vector2i((aim / TILE).floor())
	if _sweep and not blocked():
		var b := sim().at(cell.x, cell.y)
		if b != null and b.team == my_team and D.is_line(b.kind):
			_remove(cell)
	if tool >= 0 and TOOLS[tool] == K.WALL and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and not blocked() and not hud.over_ui(pointer()):
		if _drag == Vector2i(-1, -1) and sim().can_place(my_team, K.WALL, cell.x, cell.y) and cell != _drag_to:
			_drag_to = cell
			send(Op.BUILD, K.WALL, cell.x, cell.y, 0)

## The mouse on the screen (a test may hold its own).
func pointer() -> Vector2:
	return test_pointer if test_pointer.x != INF else get_viewport().get_mouse_position()

func blocked() -> bool:
	return paused or phase == Phase.LOBBY

func shake(n: float) -> void:
	_shake = clampf(maxf(_shake, n), 0.0, 1.2)

# --- Building -----------------------------------------------------------------------------------------------------

func send(op: int, a := 0, b := 0, c := 0, d := 0, data := PackedFloat32Array()) -> void:
	stats.sent += 1
	Net.send_to_host([Proto.BL_CMD, op, a, b, c, d, data])

## The top-left tile of a building of this kind held at the pointer.
func hold_at(kind: int) -> Vector2i:
	var s: int = D.SIZE[kind]
	return Vector2i((aim / TILE - Vector2.ONE * (s - 1) * 0.5).floor())

func _update_ghost() -> void:
	var s := sim()
	view.ghost = {}
	view.hover = null
	view.show_reach = false
	if phase != Phase.PLAY or paused or me() == null or me().down > 0:
		return
	var over := not Pad.using_pad and hud.over_ui(pointer())
	if _drag.x >= 0:
		_drag_route()
		var cost := BeltPlan.cost_of(s, _drag_path)
		var ok := not _drag_path.is_empty()
		view.show_reach = true
		view.ghost = {"path": _drag_path, "ok": ok and cost <= int(s.metal[my_team]), "at": Vector2(cell) * TILE + Vector2(32, 0),
			"note": ("%d metal" % cost if cost > 0 else "") if ok else ("" if _drag == cell else "No way there")}
		return
	if over:
		return
	if tool < 0:
		var b := s.at(cell.x, cell.y)
		if b != null and (b.team == my_team or b.kind != K.BELT):
			view.hover = b
		if Pad.using_pad:
			view.ghost = {"kind": -1}
		return
	var kind: int = TOOLS[tool]
	var at := hold_at(kind)
	var why := s.why_not(my_team, kind, at.x, at.y)
	if why == "" and not s.in_reach(me(), at.x, at.y):
		why = "Fly closer"
	if why == "" and int(s.metal[my_team]) < int(D.COST[kind]):
		why = "%d metal short" % (int(D.COST[kind]) - int(s.metal[my_team]))
	var note := why
	if why == "" and kind == K.MINER:
		note = "%d%% ore" % (_ore_at(at) * 25)
	view.show_reach = true
	view.ghost = {"kind": kind, "x": at.x, "y": at.y, "dir": turn if kind == K.BELT else recipe, "ok": why == "", "note": note,
		"at": Vector2(at) * TILE + Vector2(D.SIZE[kind] * 32.0, 0)}
	if kind == K.BELT:
		var b := s.at(cell.x, cell.y)
		if b != null and b.team == my_team:
			view.hover = b
			view.ghost = {"note": "Drag to where it should go", "at": Vector2(cell) * TILE + Vector2(32, 0), "ok": true}

func _ore_at(at: Vector2i) -> int:
	var iron := 0
	var copper := 0
	for j in range(2):
		for i in range(2):
			var t := sim().map.at(at.x + i, at.y + j)
			iron += int(t == BeltMap.T.IRON)
			copper += int(t == BeltMap.T.COPPER)
	return maxi(iron, copper)

var _routed := []
func _drag_route() -> void:
	var key := [_drag, cell, sim().rev]
	if key == _routed:
		return
	_routed = key
	if _drag == cell:
		_drag_path = []
		return
	_drag_path = BeltPlan.route(sim(), my_team, _drag, cell, me())

func press() -> void:
	var s := sim()
	if s == null or phase != Phase.PLAY or me() == null:
		return
	var b := s.at(cell.x, cell.y)
	if tool < 0 or TOOLS[tool] == K.BELT:
		if tool < 0 and (b == null or b.team != my_team or b.kind in [K.WALL, K.MAGNET, K.TURRET, K.TESLA, K.CORE, K.JUNCTION]):
			view.selected = b.id if b != null else 0
			return
		if b == null and not s.can_place(my_team, K.BELT, cell.x, cell.y):
			_refuse(s.why_not(my_team, K.BELT, cell.x, cell.y))
			return
		_drag = cell
		_routed = []
		return
	var kind: int = TOOLS[tool]
	var at := hold_at(kind)
	var why := s.why_not(my_team, kind, at.x, at.y)
	if why == "" and not s.in_reach(me(), at.x, at.y):
		why = "Fly closer"
	if why == "" and int(s.metal[my_team]) < int(D.COST[kind]):
		why = "Not enough metal"
	if why != "":
		_refuse(why)
		return
	send(Op.BUILD, kind, at.x, at.y, recipe if kind == K.FACTORY else 0)

func release() -> void:
	if _drag.x < 0:
		return
	var from := _drag
	if from != cell:
		_drag_route()
	_drag = Vector2i(-1, -1)
	if phase != Phase.PLAY:
		return
	if from == cell:
		var b := sim().at(cell.x, cell.y)
		if b != null and b.kind != K.BELT:
			view.selected = b.id
		elif tool >= 0:
			send(Op.BUILD, K.BELT, cell.x, cell.y, turn)
		return
	if _drag_path.is_empty():
		_refuse("No way there")
		return
	var data := PackedFloat32Array()
	for p: Array in _drag_path:
		data.append_array([p[0], p[1], p[2], p[3]])
	for i in range(0, data.size(), 320):
		send(Op.LINE, 0, 0, 0, 0, data.slice(i, i + 320))
	did["belt"] = true

func _remove(at: Vector2i) -> void:
	var b := sim().at(at.x, at.y)
	if b != null and b.team == my_team and b.kind != K.CORE:
		if not sim().in_reach(me(), at.x, at.y):
			_refuse("Fly closer")
			return
		send(Op.REMOVE, at.x, at.y)

func _refuse(why: String) -> void:
	hud.tip(why)
	_play("bl_no", -8.0)

func pick(i: int) -> void:
	tool = -1 if i == tool else i
	_drag = Vector2i(-1, -1)
	view.selected = 0
	Audio.flat("ui_hover", -8.0)

func set_recipe(b: BeltSim.Building, r: int) -> void:
	send(Op.RECIPE, b.x, b.y, r)
	recipe = r
	Audio.flat("ui_click", -8.0)

func attack() -> void:
	if phase != Phase.PLAY or sim() == null:
		return
	if sim().army(my_team, 0) == 0:
		_refuse("No bots at the flag yet")
		return
	send(Op.ATTACK)
	did["attack"] = true

func retreat() -> void:
	if phase == Phase.PLAY:
		send(Op.RETREAT)

func flag() -> void:
	if phase == Phase.PLAY and sim() != null:
		if sim().map.at(cell.x, cell.y) == BeltMap.T.ROCK:
			_refuse("Not on rock")
			return
		send(Op.RALLY, cell.x, cell.y)

# --- Input ----------------------------------------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	var jb := event as InputEventJoypadButton
	var mb := event as InputEventMouseButton
	var esc := event.is_action_pressed("pause") or (key != null and key.pressed and not key.echo and key.keycode == KEY_ESCAPE)
	if esc and not paused and phase == Phase.PLAY and (tool >= 0 or _drag.x >= 0 or view.selected != 0):
		if jb == null:
			tool = -1
			_drag = Vector2i(-1, -1)
			view.selected = 0
			get_viewport().set_input_as_handled()
			return
	if esc:
		if phase == Phase.LOBBY and jb == null and not paused and Party.active():
			leave_game()
		else:
			hud.toggle_pause()
		get_viewport().set_input_as_handled()
		return
	if paused:
		return
	if phase == Phase.OVER and server != null:
		if (key != null and key.pressed and not key.echo and key.physical_keycode in [KEY_ENTER, KEY_SPACE]) or (jb != null and jb.pressed and jb.button_index == JOY_BUTTON_A):
			server.rematch()
			get_viewport().set_input_as_handled()
			return
		if (key != null and key.pressed and key.physical_keycode == KEY_L) or (jb != null and jb.pressed and jb.button_index == JOY_BUTTON_X):
			server.to_lobby()
			get_viewport().set_input_as_handled()
			return
	if phase != Phase.PLAY or sim() == null:
		return
	if mb != null:
		match mb.button_index:
			MOUSE_BUTTON_LEFT:
				if mb.pressed:
					if not hud.click(mb.position):
						_point()
						_drag_to = Vector2i(-1, -1)
						press()
				else:
					release()
			MOUSE_BUTTON_RIGHT:
				_sweep = false
				if mb.pressed:
					if _drag.x >= 0:
						_drag = Vector2i(-1, -1)
					elif tool >= 0:
						tool = -1
					elif not hud.over_ui(mb.position):
						_point()
						_remove(cell)
						_sweep = true
			MOUSE_BUTTON_WHEEL_UP:
				if mb.pressed:
					zoom = minf(1.1, zoom * 1.1)
			MOUSE_BUTTON_WHEEL_DOWN:
				if mb.pressed:
					zoom = maxf(0.3, zoom / 1.1)
		return
	if jb != null and jb.pressed:
		match jb.button_index:
			JOY_BUTTON_A:
				if _drag.x >= 0:
					release()
				else:
					press()
			JOY_BUTTON_B:
				if _drag.x >= 0:
					_drag = Vector2i(-1, -1)
				elif tool >= 0:
					tool = -1
				else:
					_remove(cell)
			JOY_BUTTON_X: _turn_key()
			JOY_BUTTON_Y: attack()
			JOY_BUTTON_LEFT_SHOULDER: tool = (tool + TOOLS.size()) % TOOLS.size() if tool != 0 else -1
			JOY_BUTTON_RIGHT_SHOULDER: tool = tool + 1 if tool + 1 < TOOLS.size() else -1
			JOY_BUTTON_DPAD_UP: flag()
			JOY_BUTTON_DPAD_DOWN: retreat()
			JOY_BUTTON_DPAD_LEFT: zoom = maxf(0.3, zoom / 1.2)
			JOY_BUTTON_DPAD_RIGHT: zoom = minf(1.1, zoom * 1.2)
		return
	if key == null or not key.pressed or key.echo:
		return
	var code := key.physical_keycode
	if code >= KEY_0 and code <= KEY_9:
		pick((code - KEY_1 + 10) % 10)
	else:
		match code:
			KEY_F: attack()
			KEY_G: retreat()
			KEY_T: flag()
			KEY_R: _turn_key()
			KEY_Q: tool = -1
			KEY_H: BeltConfig.coach = not BeltConfig.coach
			KEY_X: _remove(cell)

func _turn_key() -> void:
	var b := sim().at(cell.x, cell.y)
	if tool < 0 and b != null and b.team == my_team and b.kind == K.FACTORY:
		set_recipe(b, (b.recipe + 1) % D.BOTS)
	elif tool >= 0 and TOOLS[tool] == K.FACTORY:
		recipe = (recipe + 1) % D.BOTS
	else:
		turn = (turn + 1) & 3
	Audio.flat("ui_toggle", -8.0)

# --- Sounds and callouts ----------------------------------------------------------------------------------------------

## The same sound at most every `gap` seconds.
func _play(id: String, db: float, at := Vector2(INF, INF), gap := 0.05) -> void:
	if _elapsed - float(_sound_at.get(id, -9.0)) < gap:
		return
	if at.x != INF:
		if not view.view_rect.grow(200.0).has_point(at):
			return
		_sound_at[id] = _elapsed
		Audio.at(id, view.get_global_transform_with_canvas() * at, db, 0.1)
	else:
		_sound_at[id] = _elapsed
		Audio.flat(id, db, 0.03)

func _hear(events: Array) -> void:
	var s := sim()
	for e: Array in events:
		match int(e[0]):
			BeltSim.Ev.SHOT: _play("bl_gun" if int(e[6]) in [0, 1, 3] else "bl_pew", -15.0, BeltView.world(e[2], e[3]), 0.06)
			BeltSim.Ev.BOOM: _play("bl_ram", -8.0, BeltView.world(e[4], e[5]), 0.1)
			BeltSim.Ev.ZAP: _play("bl_zap", -8.0, BeltView.world(e[2], e[3]), 0.1)
			BeltSim.Ev.DIED: _play("bl_pop", -8.0, BeltView.world(e[2], e[3]), 0.05)
			BeltSim.Ev.WRECK:
				var p := BeltView.world(e[2], e[3])
				_play("bl_wreck", -4.0, p, 0.08)
				if int(e[1]) == my_team:
					if view.view_rect.has_point(p):
						shake(0.4)
					_raid(p)
			BeltSim.Ev.SPAWN:
				if int(e[1]) == my_team:
					_play("bl_spawn", -13.0, BeltView.world(e[2], e[3]), 0.3)
					did["bot"] = true
			BeltSim.Ev.SCRAP:
				if int(e[1]) == my_team:
					_play("bl_scrap", -8.0, Vector2(INF, INF), 0.09)
					hud.bump()
			BeltSim.Ev.PLACED:
				if int(e[1]) == my_team:
					_play("bl_place" if int(e[4]) != K.BELT else "bl_belt", -8.0, BeltView.world(e[2], e[3]), 0.05)
			BeltSim.Ev.REMOVED:
				if int(e[1]) == my_team:
					_play("bl_remove", -10.0, BeltView.world(e[2], e[3]))
			BeltSim.Ev.REFUSED:
				if int(e[1]) == Net.local_id:
					_refuse("%d metal short" % int(e[2]))
			BeltSim.Ev.ORDER:
				var ours := int(e[1]) == my_team
				if int(e[2]) == 1 and int(e[3]) > 0:
					if ours:
						hud.call_out("ATTACK!  %d BOTS ON THE MARCH" % int(e[3]), D.TEAM_COLORS[my_team], "What dies out there pays the enemy. Fetch the scrap!")
						_play("bl_charge", -3.0)
					elif int(e[3]) >= 3:
						hud.call_out("ENEMY ATTACK  ·  %d BOTS" % int(e[3]), D.TEAM_COLORS[1 - my_team], "Every one you stop drops its metal")
						_play("bl_alarm", -5.0)
				elif ours and int(e[2]) == 0:
					hud.feed("Falling back to the flag", D.TEAM_COLORS[my_team])
			BeltSim.Ev.HIT_CORE:
				if int(e[1]) == my_team and _elapsed - _alarm_at > 9.0:
					_alarm_at = _elapsed
					hud.call_out("YOUR CORE IS UNDER FIRE", UiTheme.ACCENT, "")
					_play("bl_alarm", -2.0)
				_play("bl_core", -8.0, Vector2(INF, INF), 0.25)
				if int(e[1]) == my_team:
					shake(0.3)
			BeltSim.Ev.DRONE_DOWN:
				if int(e[1]) == Net.local_id:
					hud.call_out("DRONE DOWN", UiTheme.ACCENT, "A new one leaves the core in %d s" % (D.DRONE_DOWN / D.TPS))
					_play("bl_wreck", -2.0)
					_drag = Vector2i(-1, -1)
			BeltSim.Ev.OVERDRIVE:
				hud.call_out("OVERDRIVE", Color("#ffd23f"), "Bots hit harder and harder from now on. Finish it!")
				_play("bl_alarm", -4.0)
			BeltSim.Ev.OVER:
				shake(1.0)
				_play("bl_boom", 0.0)
	if s != null and s.winner >= 0:
		_drag = Vector2i(-1, -1)

func _raid(p: Vector2) -> void:
	hud.mark(p)
	if _elapsed - _raid_at > 12.0 and not view.view_rect.has_point(p):
		_raid_at = _elapsed
		hud.feed("They are wrecking your line!", UiTheme.ACCENT)

# --- The test driver ------------------------------------------------------------------------------------------------------

## --bot: a commander plays this machine's side through the same commands a
## person sends, flying the drone to within reach of what it builds first.
func _autopilot() -> void:
	var s := sim()
	var d := me()
	if s == null or d == null or s.winner >= 0 or _my_pos.x == INF:
		return
	# It plans on what stands: no new thoughts while old ones wait to be built.
	for c: Array in (_auto.think(s) if _auto_todo.is_empty() else []):
		if int(c[1]) == Op.MOVE:
			if _auto_todo.is_empty():
				_my_pos = _my_pos.move_toward(Vector2(c[2], c[3]) * BeltView.PX, FLY * D.DT * 8.0)
		elif int(c[1]) == Op.LINE:
			var data: PackedInt32Array = c[2]
			for i in range(0, data.size(), 32):
				_auto_todo.append([Op.LINE, data.slice(i, i + 32)])
		else:
			_auto_todo.append(c.slice(1))
	if _auto_todo.is_empty():
		return
	var c: Array = _auto_todo[0]
	var at := Vector2(d.x, d.y) / D.U
	if int(c[0]) == Op.BUILD:
		at = Vector2(c[2], c[3])
	elif int(c[0]) == Op.LINE:
		at = Vector2(c[1][0], c[1][1])
	_my_pos = _my_pos.move_toward(at * TILE, FLY * D.DT)
	if (Vector2(d.x, d.y) / D.U).distance_to(at) > 8.0:
		return
	_auto_todo.pop_front()
	if int(c[0]) == Op.LINE:
		send(Op.LINE, 0, 0, 0, 0, PackedFloat32Array(Array(c[1])))
	else:
		c = c.duplicate()
		c.resize(5)
		for i in range(5):
			c[i] = 0 if c[i] == null else c[i]
		send(c[0], c[1], c[2], c[3], c[4])

# --- Leaving ----------------------------------------------------------------------------------------------------------------

func _on_peer_gone(id: int) -> void:
	if server != null:
		server.remove_player(id)

func _on_session_ended(reason: String) -> void:
	Settings.menu_notice = reason
	get_tree().change_scene_to_file.call_deferred(MENU)

func leave_game() -> void:
	if Party.leave_game():
		return
	Net.leave()
	Settings.menu_notice = ""
	get_tree().change_scene_to_file.call_deferred(MENU)

func _quit_summary() -> void:
	Settings.quit_after = 0.0
	var s := sim()
	print("[belt-summary] id %d phase %d tick %d ticks %d sums_ok %d sums_bad %d states %d gaps %d sent %d team %d players %d sum %d dropped %d fps %d" % [
		Net.local_id, phase, s.tick if s != null else -1, stats.ticks, stats.sums_ok, stats.sums_bad, stats.states, stats.gaps, stats.sent, my_team,
		view.names.size(), s.checksum() if s != null else 0, Net.dropped_messages, Engine.get_frames_per_second()])
	if s != null:
		print("[belt-war] metal %s army %d/%d cores %d/%d buildings %d stats %s winner %d" % [s.metal, s.army(0), s.army(1), s.core(0).hp, s.core(1).hp, s.list.size(), s.stats, s.winner])
	if server != null:
		print("[belt-host-summary] " + server.summary())
	Audio.quit_game()
