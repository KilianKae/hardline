extends Node3D
## Feudline's match (scenes/feud.tscn), the playable core of docs/research/medieval_rts_design.md:
## one person against a bot, or 1 v 1 to 3 v 3 over the network. Runs the FeudSim at its fixed step,
## moves the camera, and turns clicks and keys into orders (all through order()).
##
## Alone there is no lobby. With others, whoever hosts runs the war (`host`, a FeudHost) and the rest
## show a copy of it that is filled in step by step from Proto.F_STEP (`_wire`).

const D = preload("res://scripts/feud/feud_data.gd")
const Op = FeudOrders.Op
const MENU := "res://scenes/feud_menu.tscn"
const PITCH_HIGH := 1.08    # how steeply the camera looks down from high above
const NEAR := 20.0
const HIGH := 120.0        # from here up the view no longer changes, only grows, to the whole valley (farthest)
const BEHIND := 4                # at most so many steps does a client keep in hand against late ones
const IDLE_GRACE := 1.0        # game seconds without work before a builder counts as idle
const FLASH := 0.5          # seconds the brackets take to close on a building

var sim: FeudSim
var view: FeudView
var hud: FeudHud
var me := 0
var blend := 0.0
var pings: Array = []       # [where, seconds shown] for the small map
var history: Array = []     # iron in soldiers, both sides, every 10 s
var host: FeudHost
var names := []             # who holds each realm
var _bots: Array = []
var _wire: FeudWire.Receiver
var _steps: Array = []      # a client's: what has arrived and is not shown yet
var _spare := 1             # how many it keeps: more after one came too late, fewer again when all is well
var _smooth := 0.0          # seconds since that happened
var _flow := false          # they are being shown (not waiting for the first few)
var _over := {}             # a client's: the host's report
var _lobby: FeudLobby
var _moving := false        # a client on its way back to the lobby: what comes now is for there
var _calm := 0.0            # seconds since a mark was last sent
var _acc := 0.0
var _cam := Camera3D.new()
var _ground_y := 0.0       # how high the land lies where the camera looks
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
var _first := -1                   # the kind turned to the front of the ranks; -1: the usual order
var _firsts := {}                  # the same for each group
var _group_now := 0                # the group that is chosen, as its key
var _marching := {}                # the last order to go somewhere, while nothing else was ordered
var _turned := 0                   # when the wheel last turned the ranks
var _swipe := 0.0                  # how far two fingers went since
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
var chained := {}                  # the building under the pointer that is on the chosen builders' chain: {type, at}
var flashes: Array = []            # [middle, half its size, seconds shown]: where builders were just sent to help
var _tap := false                  # Space is down and no order was given with it yet
var auto_mine := {}                # the mine a right click would build: {type, at}

func _ready() -> void:
	FeudConfig.ensure()
	Settings.last_game = "feud"
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Audio.play_music("keep_loop")
	_quick = FeudConfig.quick
	if not Net.is_host():
		FeudHost.carry = null
	PartyExitBar.attach(self, func() -> bool: return _ended)
	Net.message.connect(_on_message)
	Net.session_ended.connect(_on_session_ended)
	Net.peer_gone.connect(func(id: int) -> void:
		if host != null:
			host.gone(id))
	if Net.is_client():
		_quick = false
		var w := Net.welcome_state
		if w.get("setup", {}).is_empty():
			_open_lobby(w.get("lobby", {}))
		else:
			begin(w.setup)
	elif Net.is_host():
		host = FeudHost.carry if FeudHost.carry != null else FeudHost.new()
		FeudHost.carry = null
		host.game = self
		host.prune()
		_quick = _quick and Net.members.is_empty()
		# A party with nobody else in it wants no lobby. Whoever joins later takes a bot's realm.
		if FeudConfig.table or host.people() > 1 or not Net.peer_ids().is_empty():
			_open_lobby(host.lobby())
			host.tell()
		else:
			host.set_lands(1)
			host.begin()
	else:
		var luck := FeudConfig.seed if FeudConfig.seed != 0 else randi() % 100000 + 1
		sim = FeudSim.new()
		sim.start(luck, FeudConfig.pick_valley(luck))
		if FeudConfig.fog:
			sim.hide()
		names = ["You", "Your rival"]
		_bots.append(FeudBot.new(1, FeudConfig.rival_skill(), luck))
		if FeudConfig.watch or FeudConfig.skip > 0.0:
			_bots.append(FeudBot.new(0, FeudConfig.rival_skill(), luck + 9))
		while sim.time < FeudConfig.skip * 60.0 and sim.winner < 0:
			_think_and_step()
		if not FeudConfig.watch and _bots.size() > 1:
			_bots.pop_back()
		_show()
	Net.set_dispatch(Net.active())

func _exit_tree() -> void:
	Net.set_dispatch(false)
	if Lan.game_tag == "feud":
		Lan.game_tag = ""
		Lan.game_map = ""

## A war with others begins (the host's own, or as it told us).
func begin(setup: Dictionary) -> void:
	if _lobby != null:
		_lobby.queue_free()
		_lobby = null
	me = int(setup.seat)
	names = setup.names
	if host != null:
		sim = host.make_sim()
	else:
		sim = FeudSim.new()
		sim.start_replica(int(setup.valley), int(setup.lands), bool(setup.fog))
		_wire = FeudWire.Receiver.new(sim)
	_show()

func _show() -> void:
	view = FeudView.new()
	add_child(view)
	view.setup(sim)
	if sim.fog and not FeudConfig.watch:
		view.cover(me)
	add_child(_cam)
	_cam.fov = 38.0
	_cam.far = 420.0
	_cam.make_current()
	_focus = FeudMap.center(FeudMap.base(me)) + Vector2(-6 if me & 1 else 6, 0)
	if FeudConfig.look != Vector3.ZERO:
		_focus = Vector2(FeudConfig.look.x, FeudConfig.look.y)
		_dist = FeudConfig.look.z
		_want_dist = _dist
	_ground_y = _under_focus()
	_aim_camera()
	hud = FeudHud.new()
	hud.game = self
	add_child(hud)
	_choose_lord()

func _choose_lord() -> void:
	var lord := sim.lord(me)
	if lord != null and not FeudConfig.watch:
		view.selected[lord.id] = true

func _think_and_step() -> void:
	for b: FeudBot in (host.bots.values() if host != null else _bots):
		b.think(sim)
	sim.step()
	if sim.ticks % 100 == 1:
		history.append(Vector2(sim.team_iron(0), sim.team_iron(1)))

func _process(delta: float) -> void:
	_calm += delta
	if Settings.quit_after > 0.0 and Time.get_ticks_msec() / 1000.0 >= Settings.quit_after:
		Settings.quit_after = 0.0
		if sim != null:
			print("[feud-summary] time %.0f winner %d units %d buildings %d fields %d piles %d fps %d" % [
				sim.time, sim.winner, sim.units.size(), sim.buildings.size(), sim.fields.size(), sim.spoils.size(), Engine.get_frames_per_second()])
		Audio.quit_game()
	if sim == null:
		if host != null and FeudConfig.start_at > 0 and host.people() >= FeudConfig.start_at:
			host.begin()
		return
	delta = minf(delta, 0.1)
	if _wire != null:
		_follow(delta)
	else:
		_acc = minf(_acc + delta * FeudConfig.speed, 0.5)
		while _acc >= FeudSim.DT:
			_acc -= FeudSim.DT
			if sim.winner < 0:
				view.before_step()
				_think_and_step()
				if host != null:
					host.after_step()
				view.after_step()
				_react()
		blend = _acc / FeudSim.DT if sim.winner < 0 else 1.0
	for id: int in view.selected.keys():
		if not sim.units.has(id) and not sim.buildings.has(id) or sim.units.has(id) and not view.shows(sim.units[id]):
			view.selected.erase(id)
	for f: Array in flashes:
		f[2] += delta
	flashes = flashes.filter(func(f: Array) -> bool: return f[2] < FLASH)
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

func _finish() -> void:
	_ended = true
	cancel_aim()
	view.uncover()
	view.selected.clear()
	if host != null:
		host.finish(history)
	var won := sim.winner == me & 1
	var clock := "%d:%02d" % [int(sim.time) / 60, int(sim.time) % 60]
	var note := "The war lasted %s." % clock
	if won:
		note = ("The enemy Lord fell after %s." if sim.sides.size() == 2 else "The last enemy Lord fell after %s.") % clock
	if not Net.active() and not FeudConfig.watch and FeudConfig.skip <= 0.0 or host != null and host.people() == 1:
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

## Whether this machine may begin the next war: alone, or as the host.
func can_again() -> bool:
	return not Net.is_client()

## The next war begins from the lobby, not at once.
func has_lobby() -> bool:
	return host != null and (FeudConfig.table or host.people() > 1)

func again() -> void:
	get_tree().paused = false
	if host != null:
		host.to_lobby()
	get_tree().reload_current_scene.call_deferred()

func leave_game() -> void:
	get_tree().paused = false
	if Party.leave_game():
		return
	if Net.active():
		Net.leave()
		Settings.menu_notice = ""
	get_tree().change_scene_to_file.call_deferred(MENU)

# --- With others -------------------------------------------------------------------------

func is_foe(side: int) -> bool:
	return (side ^ me) & 1 == 1

## Two people or more, or realms on your side: names matter.
func many() -> bool:
	return sim.sides.size() > 2 or Net.active()

func name_of(side: int) -> String:
	return str(names[side]) if side < names.size() else ""

func _on_session_ended(reason: String) -> void:
	get_tree().paused = false
	Settings.menu_notice = reason
	get_tree().change_scene_to_file.call_deferred(MENU)

func _on_message(from: int, msg: Array) -> void:
	if host != null:
		if from != Net.local_id:
			host.handle(from, msg)
		return
	if not Net.is_client():
		return
	if _moving:
		Net._enqueue(from, msg)
		return
	match int(msg[0]):
		Proto.F_LOBBY:
			var state: Dictionary = msg[1]
			names = (state.seats as Array).map(func(s: Array) -> String: return str(s[1]))
			if sim == null:
				_open_lobby(state)
			elif not state.live:   # the host went back to the lobby
				Net.welcome_state = {"game": "feud", "lobby": state}
				get_tree().paused = false
				get_tree().reload_current_scene.call_deferred()
				Net.set_dispatch(false)
				_moving = true
		Proto.F_START:
			if sim == null:
				begin(msg[1])
		Proto.F_STEP:
			if _wire != null:
				_steps.append(msg)
		Proto.F_OVER: _over = {"winner": int(msg[1]), "report": msg[2]}
		Proto.F_MARKED: marked(msg[1], int(msg[2]))

func _open_lobby(state: Dictionary) -> void:
	if _lobby == null:
		_lobby = FeudLobby.new()
		_lobby.game = self
		add_child(_lobby)
	_lobby.show_state(state)

func lobby_changed(state: Dictionary) -> void:
	if _lobby != null:
		_lobby.show_state(state)
	names = (state.seats as Array).map(func(s: Array) -> String: return str(s[1]))

func take_seat(seat: int) -> void:
	if host != null:
		host.ask_seat(Net.local_id, seat)
	else:
		Net.send_to_host([Proto.F_SEAT, seat])

## Host: somebody took over a bot's realm, or left his.
func joined(seat: int) -> void:
	hud.alert("%s joins the war" % name_of(seat), FeudView.SIDE_COLORS[seat])

func left(pname: String, seat: int) -> void:
	hud.alert("%s left: a bot leads that realm now" % pname, FeudView.SIDE_COLORS[seat])

## A client shows the host's steps at the pace they were made, always a little behind the newest.
func _follow(delta: float) -> void:
	if not _flow:
		_flow = _steps.size() > _spare or not _over.is_empty()   # after the last one there is nothing to wait for
	_smooth += delta
	if _smooth > 20.0 and _spare > 1:
		_spare -= 1
		_smooth = 0.0
	if _flow:
		var late := _steps.size() - (_spare if _over.is_empty() else 0)
		_acc += delta * (1.0 + clampf(late * 0.06, -0.05, 1.0))
		if late > 30:   # the window slept, or the net did: catch up at once
			_acc += (late - 2) * FeudSim.DT
	while _acc >= FeudSim.DT and _flow:
		if _steps.is_empty():
			_flow = false
			_spare = mini(_spare + 1, BEHIND)
			_smooth = 0.0
			_acc = FeudSim.DT
			break
		_acc -= FeudSim.DT
		var msg: Array = _steps.pop_front()
		var first := sim.ticks == 0
		view.before_step()
		_wire.apply(msg[1], msg[2], msg[3])
		view.after_step()
		if first:
			_choose_lord()
			var lord := sim.lord(me)
			if lord != null and FeudConfig.look == Vector3.ZERO:
				_focus = lord.pos
		_react()
	blend = clampf(_acc / FeudSim.DT, 0.0, 1.0)
	if not _over.is_empty() and _steps.is_empty() and sim.winner < 0:
		history = Array(_over.report.history)
		for i in mini(sim.sides.size(), (_over.report.stats as Array).size()):
			sim.sides[i].stats = _over.report.stats[i]
		sim.winner = _over.winner

## Every order goes through here: carried out at once, or sent to the host. False: impossible.
func order(op: int, ids: Array, at := Vector2.ZERO, n := 0, flags := 0, line := PackedVector2Array()) -> bool:
	if ids.is_empty() and op != Op.AUTO or sim.winner >= 0:
		return false
	_tap = false
	if op <= Op.CAST:
		_marching = {"op": op, "ids": ids, "at": at, "flags": flags, "line": line} if op <= Op.LINE and flags & (FeudOrders.QUEUE | FeudOrders.NEXT) == 0 else {}
	var msg := FeudOrders.message(op, ids, at, n, flags, line)
	if _wire == null:
		return FeudOrders.apply(sim, me, msg) > 0
	Net.send_to_host(msg)
	return true

## Alt and a click: the allies see where.
func mark(at: Vector2) -> void:
	if sim.sides.size() <= 2 or _calm < 0.4:
		return
	_calm = 0.0
	if host != null:
		host.mark(me, at)
	else:
		Net.send_to_host([Proto.F_MARK, at])

func marked(at: Vector2, seat: int) -> void:
	if hud == null or seat < 0 or seat >= sim.sides.size():
		return
	pings.append([at, 0.0, seat])
	_last_alert = at
	Audio.flat("front_rival", -9.0)
	if seat != me:
		hud.alert("%s: look here!  (Space)" % name_of(seat), FeudView.SIDE_COLORS[seat])

# --- What the player hears and is told ---------------------------------------------------

func _hear(sound: String, at: Vector2, volume := 0.0, gap := 90) -> void:
	var now := Time.get_ticks_msec()
	if now - int(_heard.get(sound, -9999)) < gap:
		return
	var far := at.distance_to(_focus) / (35.0 + _dist * 0.6)
	if far > 1.6:
		return
	_heard[sound] = now
	Audio.flat(sound, volume - far * 14.0 - minf(_dist, HIGH) * 0.05, 0.08)

func _react() -> void:
	for e: Array in sim.events:
		if e[1] is Vector2 and not view.shows_spot(e[1]) and not (int(e[0]) == FeudSim.Ev.BELL or int(e[0]) in [FeudSim.Ev.TRAINED, FeudSim.Ev.LORD]):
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
				var ally := not is_foe(int(e[2]))
				hud.alert("The bell rings: %s %s" % ["you begin the" if mine else ("%s begins the" % name_of(int(e[2])) if ally else "THE ENEMY BEGINS"), str(D.UNITS[int(e[3])].name).trim_prefix("The ").to_upper()], FeudHud.GOLD if ally else FeudHud.BAD)
				Audio.flat("front_rival", -2.0)
				Audio.flat("front_confirm", -2.0)
				if not ally:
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
					hud.alert("%s: the %s is ready" % ["YOURS" if int(e[2]) == me else ("THE ENEMY" if is_foe(int(e[2])) else name_of(int(e[2]))), str(D.UNITS[int(e[3])].name).trim_prefix("The ")], FeudHud.GOLD if not is_foe(int(e[2])) else FeudHud.BAD)
					Audio.flat("front_rival", -2.0)
				elif int(e[2]) == me:
					Audio.flat("front_pick", -12.0)
			FeudSim.Ev.LORD:
				if sim.sides.size() > 2:
					var foe := is_foe(int(e[2]))
					hud.alert("YOUR LORD HAS FALLEN! Your men fight on for your allies" if int(e[2]) == me else ("The enemy Lord of %s has fallen" if foe else "%s has lost the Lord") % name_of(int(e[2])), FeudHud.GOLD if foe else FeudHud.BAD)
					Audio.flat("front_match_win" if foe else "front_match_loss", -8.0)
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
	var pitch := lerpf(0.82, PITCH_HIGH, zoom_out())
	var at := Vector3(_focus.x, _ground_y, _focus.y)
	_cam.position = at + Vector3(0, sin(pitch), cos(pitch)) * _dist
	_cam.look_at(at)
	_cam.far = maxf(420.0, _dist * 2.0)
	view.seen_from(_dist, zoom_out())
	if _shake > 0.0:
		_cam.position += Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * _shake * _shake * 3.0

## 0 close to the men, 1 high above.
func zoom_out() -> float:
	return clampf((_dist - NEAR) / (HIGH - NEAR), 0.0, 1.0)

## As far as the wheel goes: the whole valley in one look, whatever its size.
func farthest() -> float:
	var s := get_viewport().get_visible_rect().size
	var slope := tan(deg_to_rad(_cam.fov * 0.5))
	var half := FeudMap.SIZE * 0.5
	var nearer := half.y * cos(PITCH_HIGH)   # the valley's near edge is this much closer than its middle
	return maxf(HIGH, 1.1 * (nearer + maxf(half.x * s.y / s.x, half.y * sin(PITCH_HIGH)) / slope))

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
	_shake = maxf(0.0, _shake - delta)
	_want_dist = minf(_want_dist, farthest())   # the window may have changed its shape
	_dist = lerpf(_dist, _want_dist, 1.0 - exp(-delta * 12.0))
	# The higher above HIGH, the closer to the valley's middle: it fills the screen, not the void around it.
	var high := clampf(inverse_lerp(HIGH, maxf(farthest(), HIGH + 1.0), _dist), 0.0, 1.0)
	var mid := FeudMap.SIZE * 0.5
	_focus = _focus.clamp(Vector2(8, 8).lerp(mid, high), (FeudMap.SIZE - Vector2(8, 2)).lerp(mid + Vector2(0, mid.y * 0.5), high))   # southwards: out from under the panels
	_ground_y = lerpf(_ground_y, _under_focus(), 1.0 - exp(-delta * 4.0))
	_aim_camera()

## The height the camera looks at: that of the land around, not of every ledge; from high above the average.
func _under_focus() -> float:
	if not sim.map.hilly:
		return 0.0
	var sum := 0.0
	for x in range(-1, 2):
		for y in range(-1, 2):
			sum += sim.map.height(_focus + Vector2(x, y) * 7.0) / 9.0
	return lerpf(sum, sim.map.level, zoom_out())

## `y` metres above the ground at p.
func to_screen(p: Vector2, y := 0.0) -> Vector2:
	var at := Vector3(p.x, y + sim.map.height(p), p.y)
	return _cam.unproject_position(at) if not _cam.is_position_behind(at) else Vector2(-999, -999)

func to_ground(screen: Vector2) -> Vector2:
	if not sim.map.hilly:
		return to_plane(screen, 0.0)
	var from := _cam.project_ray_origin(screen)
	var dir := _cam.project_ray_normal(screen)
	if dir.y > -0.01:
		return _focus
	# Down along the line of sight to the first ground: a hill hides what is behind it.
	var near := maxf(0.0, (from.y - FeudView.HIGHEST) / -dir.y)
	var far := from.y / -dir.y
	var steps := ceili((far - near) / 0.8)
	var last := near
	for i in range(1, steps + 1):
		var k := lerpf(near, far, float(i) / steps)
		if _below(from + dir * k):
			for j in 6:
				var mid := (last + k) * 0.5
				if _below(from + dir * mid):
					k = mid
				else:
					last = mid
			far = k
			break
		last = k
	var hit := from + dir * far
	return Vector2(hit.x, hit.z)

func _below(at: Vector3) -> bool:
	return at.y <= sim.map.height(Vector2(at.x, at.z))

## Where the pointer meets the level `y`, hills or not.
func to_plane(screen: Vector2, y: float) -> Vector2:
	var from := _cam.project_ray_origin(screen)
	var dir := _cam.project_ray_normal(screen)
	if dir.y > -0.01:
		return _focus
	var hit := from - dir * ((from.y - y) / dir.y)
	return Vector2(hit.x, hit.z)

func seen_ground() -> PackedVector2Array:
	var s := get_viewport().get_visible_rect().size
	return PackedVector2Array([to_plane(Vector2.ZERO, _ground_y), to_plane(Vector2(s.x, 0), _ground_y), to_plane(s, _ground_y), to_plane(Vector2(0, s.y), _ground_y)])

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

## The chosen house that takes orders, standing or still being built.
func _yard() -> FeudSim.Building:
	for id: int in view.selected:
		var b: FeudSim.Building = sim.buildings.get(id)
		if b != null and b.side == me and (D.TRAINS.has(b.type) or b.type == D.Build.SMITHY):
			return b
	return null

func select(ids: Array, add := false) -> void:
	_group_now = 0
	if not add:
		view.selected.clear()
		_first = -1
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
			if c.labour > 0.0 and c.orders.is_empty() and not c.working and not c.moving and c.foe == 0:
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
		if not view.shows(c):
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

## The building a right click would send builders to work on: unfinished, damaged, or an own yard to speed up.
func _help_target(screen: Vector2) -> FeudSim.Building:
	var id := _under(screen)
	var b: FeudSim.Building = sim.buildings.get(id)
	if sim.units.has(id) and (sim.units[id] as FeudSim.Unit).side == me:   # the men at work stand in front of it
		b = _site(screen)
	if b == null or is_foe(b.side):
		return null
	return b if not b.done() or b.hp < b.hp_max - 1.0 or b.side == me and (D.TRAINS.has(b.type) or b.type == D.Build.SMITHY) else null

## The building under the pointer, begun or only planned, that one of the chosen builders has on his chain: {type, at}.
func _chained(screen: Vector2) -> Dictionary:
	var g := to_ground(screen)
	var low := to_ground(screen + Vector2(0, 22))
	for id: int in _mine(true):
		for o: Dictionary in (sim.units[id] as FeudSim.Unit).orders:
			var b := sim.site_of(me, o)
			if b != null and (b.gap(g) <= 0.6 or b.gap(low) <= 0.0):
				return {"type": b.type, "at": b.tile}
			if b == null and int(o.do) == FeudSim.Do.BUILD and Rect2(Vector2(o.tile) * FeudMap.TILE, Vector2(D.BUILDS[o.build].size) * FeudMap.TILE).has_point(g):
				return {"type": o.build, "at": o.tile}
	return {}

func _on_chain(type: int, at: Vector2i) -> bool:
	return _mine(true).any(func(id: int) -> bool: return sim.chain_at(sim.units[id], type, at) >= 0)

## As in BAR: Shift and a click on what is lined up already takes it off again.
func _cut(type: int, at: Vector2i) -> void:
	order(Op.CUT, _mine(true), Vector2(at), type)
	Audio.flat("ui_toggle", -6.0)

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
	return _help_target(_mouse_at)

## As in BAR: with builders chosen and nothing aimed, the mine a right click would build on the ore
## vein under the pointer, or the deep mine in place of an own mine. {type, at}, or nothing.
func _mine_under(screen: Vector2) -> Dictionary:
	if aiming() or _mine(true).is_empty():
		return {}
	var p := to_ground(screen)
	if not Rect2(Vector2.ZERO, FeudMap.SIZE).has_point(p) or sim.map.at(FeudMap.tile(p)) != FeudMap.GRASS or _spoils_at(p):
		return {}   # a tree, a rock or spoils beside the vein
	for v: Vector2i in sim.map.veins:
		if not Rect2(Vector2(v) * FeudMap.TILE, Vector2(2, 2) * FeudMap.TILE).grow(1.0).has_point(p):
			continue
		var id := _under(screen)
		if sim.units.has(id) and is_foe((sim.units[id] as FeudSim.Unit).side):
			return {}
		var old := sim.old_at(me, D.Build.DEEP, v)
		if old != null and old.hp < old.hp_max - 1.0:
			return {}   # mend it first
		for type: int in [D.Build.MINE, D.Build.DEEP]:
			if sim.why_not(me, type, v) == "":
				return {"type": type, "at": v}
	return {}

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
		var house: String = D.BUILDS[hover.type].name
		var what := "go on building the %s (%d%%)" % [house, int(hover.progress * 100.0)]
		if hover.done():
			what = "repair the %s (%d%%)" % [house, int(hover.hp / hover.hp_max * 100.0)] if hover.hp < hover.hp_max - 1.0 else "speed up the %s's work" % house
		return "%s: %s.  Shift: %s" % ["Click" if _placing >= 0 else "Right click", what, "take it off the chain" if _on_chain(hover.type, hover.tile) else "add it to the chain.  Space: do it next"]
	if not chained.is_empty():
		return "%s, on the chain.  Shift + click: take it off.%s" % [D.BUILDS[chained.type].name, "  Right click: cancel" if _placing >= 0 else ""]
	if not auto_mine.is_empty():
		return "Right click: build a %s.  Shift: add it to the chain.  Space: do it next" % str(D.BUILDS[auto_mine.type].name).to_lower()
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
		return "Click to build the %s.  Shift: several.  Space: do it next.  Right click: cancel" % D.BUILDS[_placing].name
	if _blow:
		return "Click where the Lord strikes.  Right click: cancel"
	if _cast >= 0:
		return "%s: click where.  Right click: cancel" % D.SKILL[_cast].name
	if _fight:
		return "Click where to fight, or hold and draw a line.  Right click: cancel"
	if drawing():
		var p := plan()
		if p.has("spots"):
			return "They form up along the line" if kinds().size() < 2 else "%s.  Wheel: turn the ranks" % ranks_text()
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

## Space held: what is ordered comes right after the work at hand.
func _next() -> bool:
	return Input.is_key_pressed(KEY_SPACE)

func _flags(fight: bool, more: bool) -> int:
	return (FeudOrders.FIGHT if fight else 0) | (FeudOrders.QUEUE if more else 0) | (FeudOrders.NEXT if _next() else 0)

func _go(ids: Array, p: Vector2, fight: bool, more: bool) -> void:
	order(Op.MOVE, ids, p, _first + 1, _flags(fight, more))

## The kinds among the chosen men, from the front rank to the back.
func kinds() -> Array:
	var out := {}
	for id: int in _mine():
		out[(sim.units[id] as FeudSim.Unit).type] = true
	var list := out.keys()
	list.sort_custom(func(a: int, b: int) -> bool: return FeudSim.rank_of(a, _first) < FeudSim.rank_of(b, _first))
	return list

## Turns the ranks: the front kind goes to the back, or the last one to the front. Men still on
## their way change places at once.
func turn_ranks(back := false) -> void:
	var list := kinds()
	if list.size() < 2:
		return
	_first = list[-1 if back else 1]
	if list.all(func(t: int) -> bool: return FeudSim.RANK[t] >= FeudSim.RANK[_first]):
		_first = -1
	if _group_now != 0:
		_firsts[_group_now] = _first
	Audio.flat("ui_toggle", -10.0)
	if _line_from == Vector2.INF and not _marching.is_empty():
		_change_places()

func _change_places() -> void:
	var ids: Array = (_marching.ids as Array).filter(func(id: int) -> bool: return sim.units.has(id))
	var chosen := _mine()
	if ids.size() != chosen.size() or not ids.all(func(id: int) -> bool: return chosen.has(id)):
		return
	var mid := Vector2.ZERO
	for id: int in ids:
		mid += (sim.units[id] as FeudSim.Unit).pos / ids.size()
	var line: PackedVector2Array = _marching.line
	var goal: Vector2 = _marching.at if line.is_empty() else line[line.size() / 2]
	if mid.distance_to(goal) > 12.0:   # closer there is no telling any more which way they came
		order(_marching.op, ids, _marching.at, _first + 1, _marching.flags, line)

## "Riders in front, then archers, spearmen"
func ranks_text() -> String:
	var names := kinds().map(func(t: int) -> String: return str(D.UNITS[t].get("many", D.UNITS[t].name)))
	return "%s in front, then %s" % [names[0], ", ".join(names.slice(1)).to_lower()]

## The wheel while a line is drawn turns the ranks. False: it is for the camera.
func _wheel_turns(e: InputEvent) -> bool:
	if _line_from == Vector2.INF or _circling() or kinds().size() < 2:
		return false
	var way := 0
	if e is InputEventPanGesture:
		_swipe += e.delta.y if absf(e.delta.y) > absf(e.delta.x) else e.delta.x
		if absf(_swipe) > 1.5:
			way = int(signf(_swipe))
	elif e is InputEventMouseButton and e.pressed:   # with Shift the system makes it a wheel to the side
		way = {MOUSE_BUTTON_WHEEL_DOWN: 1, MOUSE_BUTTON_WHEEL_RIGHT: 1, MOUSE_BUTTON_WHEEL_UP: -1, MOUSE_BUTTON_WHEEL_LEFT: -1}.get(e.button_index, 0)
		if way == 0:
			return false
	else:
		return false
	var now := Time.get_ticks_msec()
	if way != 0 and now - _turned > (250 if e is InputEventPanGesture else 90):   # one notch may send several
		_turned = now
		turn_ranks(way < 0)
	if way != 0:
		_swipe = 0.0
	return true

func _collect(ids: Array, p: Vector2, more: bool, radius: float, what: int) -> void:
	order(Op.COLLECT, ids, p, roundi(radius * 10.0), _flags(false, more) | what * FeudOrders.TAKE)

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
	elif not order(Op.CAST, ids, Vector2.ZERO, type, FeudOrders.HERE):
		Audio.flat("denied", -8.0)
	else:
		Audio.flat("front_confirm", -8.0)

func of_kind(type: int) -> Array:
	return _mine().filter(func(id: int) -> bool: return (sim.units[id] as FeudSim.Unit).type == type)

func toggle_auto(type: int) -> void:
	order(Op.AUTO, [], Vector2.ZERO, type, 0 if sim.sides[me].auto[type] else FeudOrders.ON)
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
	order(Op.STOP, _mine())

## `loop`: it goes back on the list each time it comes out.
func train(type: int, loop := false) -> void:
	var y := _yard()
	var on := (FeudOrders.ON if loop else 0) | (FeudOrders.NEXT if _next() else 0)
	if y != null and (type < D.SMITH or sim.craft_no(me, type - D.SMITH) == "") and order(Op.TRAIN, [y.id], Vector2.ZERO, type, on):
		if Input.is_key_pressed(KEY_SHIFT) and type < D.SMITH:
			for i in 4:
				order(Op.TRAIN, [y.id], Vector2.ZERO, type, on)
		Audio.flat("ui_click", -8.0)
	else:
		Audio.flat("denied", -10.0)

## The yard goes through its list again and again.
func repeat() -> void:
	var y := _yard()
	if y != null:
		order(Op.AGAIN, [y.id], Vector2.ZERO, 0, 0 if y.again else FeudOrders.ON)
		Audio.flat("ui_toggle", -8.0)

func cancel_training(id: int, index: int) -> void:
	var b: FeudSim.Building = sim.buildings.get(id)
	if b != null and index < b.queue.size():
		order(Op.UNTRAIN, [id], Vector2(b.queue[index], 0), index)

func tear_down() -> void:
	for id: int in view.selected.keys():
		var b: FeudSim.Building = sim.buildings.get(id)
		if b != null and b.side == me:
			order(Op.RAZE, [id])

func map_click(p: Vector2, right: bool) -> void:
	if Input.is_key_pressed(KEY_ALT) and not right and sim.sides.size() > 2:
		mark(p)
	elif _fight and not right:
		_order_fight(p)
	elif right and not _mine().is_empty():
		_go(_mine(), p, false, Input.is_key_pressed(KEY_SHIFT))
		Audio.flat("ui_click", -10.0)
	elif not right:
		look_at_spot(p)

func _order_fight(p: Vector2) -> void:
	_go(_mine(), p, true, Input.is_key_pressed(KEY_SHIFT))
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
	chained = {}
	if get_viewport().gui_get_hovered_control() == null:
		if _placing >= 0:
			chained = {"type": _placing, "at": at} if _on_chain(_placing, at) else {}
		elif not aiming() and _drag == Vector2.INF and not drawing():
			chained = _chained(_mouse_at)
	auto_mine = {}
	if hover == null and _drag == Vector2.INF and not drawing() and get_viewport().gui_get_hovered_control() == null:
		auto_mine = _mine_under(_mouse_at)
	if auto_mine.is_empty():
		view.ghost(_placing if hover == null else -1, at, ok)
	else:
		view.ghost(auto_mine.type, auto_mine.at, true)

func _place(screen: Vector2) -> void:
	var site := _site_placing(screen)
	if site != null:   # one that stands half built: go on with it
		_go_on(site, Input.is_key_pressed(KEY_SHIFT))
		if not Input.is_key_pressed(KEY_SHIFT):
			_placing = -1
		return
	var at := sim.snap(_placing, to_ground(screen))
	var more := Input.is_key_pressed(KEY_SHIFT)
	if more and not _next() and _on_chain(_placing, at):
		_cut(_placing, at)
		return
	if sim.why_not(me, _placing, at) != "":
		Audio.flat("denied", -8.0)
		return
	order(Op.BUILD, _mine(true), Vector2(at), _placing, _flags(false, more))
	Audio.flat("pull_grab", -8.0)
	if not more:
		_placing = -1

func _go_on(site: FeudSim.Building, more: bool) -> void:
	if more and not _next() and _on_chain(site.type, site.tile):
		_cut(site.type, site.tile)
		return
	flashes.append([site.pos, Vector2(site.size) * FeudMap.TILE * 0.5, 0.0])
	order(Op.HELP, _mine(true), Vector2.ZERO, site.id, _flags(false, more))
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
	_collect(_mine(true), g.at, more, 3.0 if g.what == D.Take.SPOILS else 1.0, g.what)
	return true

## Is it a circle to collect in, not a line?
func _circling() -> bool:
	return _gather or not _fight and _mine(false, true).is_empty() and sim.lord(me) != null and not view.selected.has(sim.lord(me).id)

## What is being drawn, for the marks: {men, spots, middle, face} or {middle, radius, what}.
func plan() -> Dictionary:
	if not drawing():
		return {}
	if _circling():
		# As in BAR: a circle begun on a tree is for trees, on a stone or spoils for iron, else for all.
		var g := _growth_under(_line_from)
		var what: int = D.TAKE_ALL if g.is_empty() else (D.Take.TREES if g.what == D.Take.TREES else D.TAKE_IRON)
		return {"middle": _line[0], "radius": clampf(_line[0].distance_to(to_ground(_mouse_at)), 3.0, 80.0), "what": what}
	var place: int = FeudSim.Place.NEXT if _next() else (FeudSim.Place.LAST if Input.is_key_pressed(KEY_SHIFT) else FeudSim.Place.NOW)
	return sim.line_plan(_mine(), _line, place, _first)

func _end_line(screen: Vector2) -> void:
	_mouse_at = screen
	var last := to_ground(screen).clamp(Vector2(3, 3), FeudMap.SIZE - Vector2(3, 3))
	if _line[-1].distance_to(last) > 0.3:   # the hand may be faster than the pictures
		_line.append(last)
	var ids := _mine()
	if drawing() and not ids.is_empty():
		var more := Input.is_key_pressed(KEY_SHIFT)
		var p := plan()
		if p.has("radius"):
			if sim.worth(me, p.middle, p.radius, p.what) == Vector2.ZERO:
				Audio.flat("denied", -8.0)
				_line_from = Vector2.INF
				return
			_collect(_mine(true), p.middle, more, p.radius, p.what)
		else:
			order(Op.LINE, ids, Vector2.ZERO, _first + 1, _flags(_fight, more), _line)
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
			order(Op.RALLY, [y.id], p)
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
	if foe != null and is_foe(foe.side) or b != null and is_foe(b.side):
		order(Op.ATTACK, all if soldiers.is_empty() else soldiers, Vector2.ZERO, id, _flags(false, more))
		if not soldiers.is_empty() and not builders.is_empty():
			_go(builders, p, false, more)
		return
	var old := _chained(screen) if more and not _next() else {}
	if not old.is_empty():
		_cut(old.type, old.at)
		return
	var help := _help_target(screen) if not builders.is_empty() else null
	var dig := _mine_under(screen) if b == null or b.done() else {}
	if not dig.is_empty():
		order(Op.BUILD, builders, Vector2(dig.at), dig.type, _flags(false, more))
		Audio.flat("pull_grab", -8.0)
	elif help != null:
		_go_on(help, more)
	elif not builders.is_empty() and _spoils_at(p):
		_collect(builders, p, more, 16.0, D.Take.SPOILS)
	elif not builders.is_empty() and soldiers.is_empty() and _gather_one(screen, more):
		return
	elif not builders.is_empty():
		_go(all, p, false, more)
		return
	if not soldiers.is_empty():
		# Riders sent onto an enemy field burn it.
		_go(soldiers, p, sim.fields.has(FeudMap.block(p)) and is_foe((sim.buildings[sim.fields[FeudMap.block(p)]] as FeudSim.Building).side), more)

func _spoils_at(p: Vector2) -> bool:
	for s: Dictionary in sim.spoils:
		if (s.pos as Vector2).distance_to(p) < 3.5 and (view.eyes < 0 or sim.been(view.eyes, s.pos)):
			return true
	return false

# --- Input -------------------------------------------------------------------------------

func _input(e: InputEvent) -> void:
	if sim == null:
		return
	if not _ended and not hud.paused and _wheel_turns(e):
		get_viewport().set_input_as_handled()
		return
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
	if sim == null:
		if e.is_action_pressed("ui_cancel"):
			leave_game()
		return
	if _ended or hud.paused:
		return
	if e is InputEventMouseButton:
		_mouse(e)
	elif e is InputEventMouseMotion and _panning:
		_focus -= to_plane(e.position, _ground_y) - to_plane(e.position - e.relative, _ground_y)
	elif e is InputEventPanGesture:
		_want_dist = clampf(_want_dist * (1.0 + e.delta.y * 0.04), NEAR, farthest())
	elif e is InputEventMagnifyGesture:
		_want_dist = clampf(_want_dist / e.factor, NEAR, farthest())
	elif e is InputEventKey and e.pressed and not e.echo:
		_key(e)
	elif e is InputEventKey and not e.pressed and _tap and KEY_SPACE in [e.physical_keycode, e.keycode]:
		_tap = false
		_look_at_alert()
	elif e is InputEventJoypadButton and e.pressed and e.button_index == JOY_BUTTON_START:
		hud.toggle_pause()

## Space, tapped: the last alert, or the Lord.
func _look_at_alert() -> void:
	var lord := sim.lord(me)
	look_at_spot(_last_alert if _last_alert != Vector2.INF else (lord.pos if lord != null else _focus))
	_last_alert = Vector2.INF

func _mouse(e: InputEventMouseButton) -> void:
	if e.pressed and e.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		_tap = false
	match e.button_index:
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
			if e.pressed:
				var before := to_ground(e.position)
				_want_dist = clampf(_want_dist * (0.88 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 1.14), NEAR, farthest())
				if e.button_index == MOUSE_BUTTON_WHEEL_UP:   # towards the pointer
					_focus = _focus.lerp(before, 0.12)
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
				if e.alt_pressed and sim.sides.size() > 2:
					mark(to_ground(e.position))
				elif _blow:
					if sim.lord(me) != null and order(Op.BLOW, [sim.lord(me).id], to_ground(e.position)):
						Audio.flat("front_confirm", -6.0)
					_blow = false
				elif _cast >= 0:
					if order(Op.CAST, of_kind(_cast), to_ground(e.position), _cast):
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
	var old := _chained(end) if add and not _next() and not sim.units.has(id) else {}
	if not old.is_empty():
		_cut(old.type, old.at)
		return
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
	_first = _firsts.get(key, -1)
	_group_now = key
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
			_firsts[key] = _first
			_group_now = key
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
		KEY_L: turn_ranks(e.shift_pressed)
		KEY_C: select(sim.side_units(me).filter(func(c: FeudSim.Unit) -> bool: return D.is_soldier(c.type)).map(func(c: FeudSim.Unit) -> int: return c.id))
		KEY_TAB, KEY_BACKTAB: select_idle(e.shift_pressed)
		KEY_SPACE: _tap = true   # on release: held with an order it means "next"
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
