extends Node
## See frontline_showcase.gd. A step is [seat, card id, row, target unit's card id or -1].

const Look = preload("res://tests/frontline_look_driver.gd")
const C = preload("res://scripts/frontline/front_cards.gd")
const SHOWS := {
	"fire": [0, 1, [[1, C.C_JAMMER, 1, -1], [0, C.C_BREACHER, 0, -1], [1, C.C_HOLO_DECOY, 0, -1], [0, C.C_FLAK_TURRET, 1, -1],
		[1, C.C_EMP_PULSE, 0, -1], [0, C.C_FRAG, 1, -1], [1, C.C_LASER_SNIPER, 1, C.C_FLAK_TURRET], [0, C.C_ROCKET_TROOPER, 1, C.C_LASER_SNIPER], [0, C.C_NAPALM, 1, -1], [0, C.C_OVERCHARGE, 0, C.C_BREACHER]]],
	"ice": [1, 0, [[1, C.C_SHOTGUNNER, 0, -1], [0, C.C_RECON_DRONE, 1, -1], [1, C.C_BARREL, 0, -1], [0, C.C_SPOTTER, 1, C.C_SHOTGUNNER],
		[1, C.C_DEMOLITIONIST, 1, C.C_SPOTTER], [0, C.C_TELEPORTER, 0, C.C_SHOTGUNNER], [1, C.C_NAPALM, 1, -1], [0, C.C_GHOST_OP, 1, -1], [0, C.C_BLACKOUT, 0, -1]]],
	"life": [2, 3, [[1, C.C_RIOT_GUARD, 0, -1], [0, C.C_HASTE_PAD, 0, -1], [1, C.C_BUNKER_WALL, 0, -1], [0, C.C_JUMP_SQUAD, 0, -1], [1, C.C_FORTIFY, 0, -1],
		[0, C.C_HILL_COMMANDER, 1, -1], [1, C.C_ARMOR_TECH, 1, C.C_BUNKER_WALL], [0, C.C_DROP_POD, 0, -1], [1, C.C_BOUNTY, 0, -1], [1, C.C_REPAIR_BAY, 0, -1], [1, C.C_JUGGERNAUT, 0, -1]]],
	"risk": [0, 2, [[1, C.C_BURST_TROOPER, 0, -1], [0, C.C_DRUMMER, 0, -1], [0, C.C_PHOENIX, 1, -1], [1, C.C_SQUAD_CAPTAIN, 0, C.C_DRUMMER],
		[0, C.C_PRIEST, 1, C.C_PHOENIX], [1, C.C_FIELD_MEDIC, 1, -1], [0, C.C_TRIAL, 0, C.C_FIELD_MEDIC], [1, C.C_BEAR, 0, -1]]],
	"tricks": [1, 0, [[1, C.C_ROCKET_TROOPER, 1, -1], [0, C.C_MIRROR, 1, C.C_ROCKET_TROOPER], [1, C.C_BREACHER, 0, C.C_ROCKET_TROOPER], [0, C.C_THIEF, 1, -1],
		[1, C.C_SHOTGUNNER, 0, C.C_BREACHER], [0, C.C_RIPTIDE, 0, -1], [0, C.C_FISHER, 1, -1], [1, C.C_BARREL, 0, -1]]],
	"patience": [2, 3, [[1, C.C_HEAVY_GUNNER, 0, -1], [0, C.C_SEED, 1, -1], [1, C.C_BUNKER_WALL, 0, -1], [0, C.C_JUMP_SQUAD, 0, -1], [0, C.C_ECHO, 0, C.C_JUMP_SQUAD],
		[1, C.C_KEEPER, 1, C.C_JUMP_SQUAD], [0, C.C_BEAR, 0, -1], [0, C.C_COLOSSUS, 0, -1]]],
	"judgement": [3, 1, [[1, C.C_JAMMER, 1, -1], [0, C.C_SENTINEL, 0, -1], [1, C.C_LASER_SNIPER, 1, C.C_SENTINEL], [0, C.C_KEEPER, 1, C.C_LASER_SNIPER], [0, C.C_HEAVY_GUNNER, 0, -1],
		[1, C.C_FISHER, 1, -1], [0, C.C_BLESSING, 0, C.C_HEAVY_GUNNER], [0, C.C_BELL, 0, -1], [1, C.C_HOLO_DECOY, 0, -1]]],
}

const MAX_FRAMES := 1900  # a broken run still ends

var _game: Node
var _frames := 0
var _shots := ""

func _process(_delta: float) -> void:
	_frames += 1
	Look.draw_anyway()
	if _frames > MAX_FRAMES:
		printerr("[showcase] ran out of frames")
		get_tree().quit(1)
	elif _shots != "" and _frames % 5 == 0:
		var img := get_viewport().get_texture().get_image()
		if get_viewport().use_hdr_2d:
			img.linear_to_srgb()
		img.convert(Image.FORMAT_RGB8)
		img.save_jpg("%s/f_%04d.jpg" % [_shots, _frames], 0.82)

func _ready() -> void:
	var show_name := "fire"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			_shots = a.substr(8)
		if a.begins_with("--show="):
			show_name = a.substr(7)
	FrontConfig.deck = int(SHOWS[show_name][0])
	_run.call_deferred(SHOWS[show_name])

func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout

func _run(plan: Array) -> void:
	await _wait(0.5)
	_game = get_tree().current_scene
	var srv: FrontServer = _game.server
	while srv.sim == null:
		await _wait(0.05)
	var sim := srv.sim
	var iid := 5000
	for i in range(2):
		var s: FrontSim.Seat = sim.seats[i]
		s.faction = int(plan[i])
		s.deck_insts.clear()
		s.hand_insts.clear()
		for id in C.build_deck(s.faction):
			iid += 1
			s.deck_insts.append(FrontSim.CardInst.new(iid, id, i))
		for st: Array in plan[2]:
			if int(st[0]) == i:
				iid += 1
				s.hand_insts.append(FrontSim.CardInst.new(iid, int(st[1]), i))
	srv.brains.clear()
	srv._bot_timers.clear()
	srv._send_all_hands(FrontServer.HAND_SYNC)
	srv._send_state()
	await _wait(2.6)
	for st: Array in plan[2]:
		await _play(srv, st)
	await _wait(0.6)
	for i in range(2):
		sim.turn_seat = i
		srv._apply_action(i, -1, 0, -1, -1)
	await _wait(5.0)
	get_tree().quit()

func _play(srv: FrontServer, st: Array) -> void:
	var sim := srv.sim
	var seat := int(st[0])
	sim.turn_seat = seat
	srv._send_state()
	var idx := (sim.seats[seat].hand as Array).find(int(st[1]))
	var uid := -1
	var at := -1
	for s in range(2):
		for row: Array in sim.seats[s].rows:
			for u: FrontSim.Unit in row:
				if u.card_id == int(st[3]):
					uid = u.uid
					at = s
	if seat == 0:
		# Mine goes through the real hand: hover, aim, fire.
		_game.view._mouse = _game.view.hand_card_center(idx)
		_game.view._hover_hand = idx
		await _wait(0.9)
		_game.click_hand_card(idx)
		if _game.aiming:
			_game.aim_idx = maxi(0, _game.aim_index(at if uid >= 0 else 1, uid, int(st[2])))
			await _wait(0.8)
			_game.fire_aim(_game.aim_idx)
		_game.view._hover_hand = -1
	else:
		srv._apply_action(seat, idx, int(st[2]), 0 if uid < 0 else at, uid)
	await _wait(0.1)
	while _game.is_playing_back():
		await _wait(0.05)
	await _wait(0.25)
