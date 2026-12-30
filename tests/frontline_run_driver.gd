extends Node
## See frontline_run.gd. A 99-Power unit decides each round and both sides pass at once;
## the auto player clicks through the drafts, rewards and results.

const MENU := "res://scenes/frontline_menu.tscn"
const LIMIT := 60.0

var _fails := 0
var _t := 0.0
var _hold := false   # leave the next reward unclaimed

func _ready() -> void:
	_run.call_deferred()

func _process(delta: float) -> void:
	_t += delta
	if _hold and _on_table() and get_tree().current_scene.server.phase == FrontServer.Phase.RESULTS:
		get_tree().current_scene._auto = null
	if _t > LIMIT:
		var s := get_tree().current_scene
		_check(false, "timed out" + (" (server %d, screen %d, round %d, rival %d, playing back %s)" % [s.server.phase, s.phase, s.server.sim.round_no if s.server.sim != null else 0, FrontConfig.run.at, s.is_playing_back()] if _on_table() else " in the menu"))
		_finish()

func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
		printerr("[frontline_run] FAIL: %s" % what)

func _finish() -> void:
	print("[frontline_run] %s, %.0f s" % ["ALL PASSED" if _fails == 0 else "%d FAILURES" % _fails, _t])
	get_tree().quit(1 if _fails > 0 else 0)

func _until(what: Callable) -> void:
	while not what.call():
		await get_tree().process_frame

func _on_table() -> bool:
	var s := get_tree().current_scene
	return s != null and s.has_method("seat_state") and s.server != null

func _in_menu() -> bool:
	var s := get_tree().current_scene
	return s != null and s.scene_file_path == MENU and s.is_node_ready()

## Plays one duel to a decided result, `win` or not.
func _duel(win: bool) -> void:
	await _until(func() -> bool: return _on_table() and get_tree().current_scene.phase == FrontServer.Phase.PLAY)
	var srv: FrontServer = get_tree().current_scene.server
	var seen := 0
	while srv.phase != FrontServer.Phase.RESULTS:
		if srv.phase == FrontServer.Phase.PLAY and srv.sim.round_no != seen:
			seen = srv.sim.round_no
			var s := srv.sim.seats[0 if win else 1]
			srv.sim._next_token_iid += 1
			var u := srv.sim._spawn_unit(s, 1, FrontSim.CardInst.new(srv.sim._next_token_iid, FrontCards.C_TROOPER_TOKEN, s.idx, true), 99, true, false, [])
			u.marked = false
		elif srv.phase == FrontServer.Phase.PLAY:
			srv._apply_action(srv.sim.turn_seat, -1, 0, -1, -1)
		await get_tree().process_frame

func _run() -> void:
	await _until(_in_menu)
	var menu := get_tree().current_scene
	menu._open_page("duels")
	_check(not menu._run_drop.visible, "nothing to give up before the first run")
	menu._play_duels()
	await _until(_on_table)
	var run := FrontConfig.run
	var srv: FrontServer = get_tree().current_scene.server
	_check(run != null and srv.run == run and srv.seats == 2, "the table should play the run")
	await _until(func() -> bool: return srv.sim != null)
	_check(srv.sim.seats[1].hand_insts.size() == 6, "Tamsin starts with 6 cards")
	for _i in range(5):
		await get_tree().process_frame
	_check(get_tree().current_scene.seat_name(1) == "Tamsin", "the first rival should be Tamsin")

	await _duel(true)
	await _until(func() -> bool: return run.at == 1 and run.reward.is_empty())  # taken, or left
	_check(run.at == 1 and run.lives == 2, "a win moves on: at %d, %d lives" % [run.at, run.lives])
	_check(run.won.is_empty() or run.deck.size() in [16, 17, 18] and (run.deck.size() > 16 or run.deck.any(func(id: int) -> bool: return id >= FrontCards.UP)), "the reward should be in the deck")

	await _until(func() -> bool: return srv.phase == FrontServer.Phase.PLAY)
	for _i in range(5):
		await get_tree().process_frame  # the names arrive a moment later
	_check(srv.sim.seats[1].faction == 2 and get_tree().current_scene.seat_name(1) == "Old Bramble", "the second rival should be Old Bramble")
	_check(srv.sim.seats[0].hand_insts.size() + srv.sim.seats[0].deck_insts.size() == run.deck.size(), "I should play the run's deck")
	await _duel(false)
	_check(run.at == 1 and run.lives == 1 and not run.over and run.reward.is_empty(), "a loss costs one life and nothing else")
	await _until(func() -> bool: return srv.phase == FrontServer.Phase.PLAY)

	# Leave with the reward still on the table, then come back to it.
	_hold = true
	var scene := get_tree().current_scene
	await _duel(true)
	_hold = false
	scene._auto = null
	_check(run.reward.size() == 4 and run.at == 2, "four rewards expected, got %s" % str(run.reward))
	for id in run.reward:
		_check(run.badge(id) != "" and (id < FrontCards.UP or run.deck.has(FrontCards.base(id))), "reward %d does not fit the deck" % id)
	scene._leave()
	await _until(_in_menu)
	menu = get_tree().current_scene
	_check(menu._page == "duels" and menu._run_go.text == "CONTINUE: DUEL 3" and FrontConfig.run == run, "the menu should offer to continue")
	menu._play_duels()
	await _until(func() -> bool: return _on_table() and run.reward.is_empty())  # taken, or left
	srv = get_tree().current_scene.server
	_check(srv.phase == FrontServer.Phase.WARMUP or srv.sim.round_no <= 1, "the reward comes before the duel")
	await _until(func() -> bool: return srv.phase == FrontServer.Phase.PLAY)
	_check(srv.sim.seats[1].faction == 1, "the third rival should follow")

	# The boss, then the end.
	await _duel(true)
	await _until(func() -> bool: return run.reward.is_empty() and srv.phase == FrontServer.Phase.PLAY)
	run.at = 5
	srv._start_match()
	await _until(func() -> bool: return srv.sim.round_no == 1)
	_check(srv.sim.seats[1].rows[0].any(func(u: FrontSim.Unit) -> bool: return u.card_id == FrontCards.C_RIOT_GUARD and u.shield), "the boss starts behind a Shieldbearer")
	await _duel(true)
	_check(run.is_won() and run.over and FrontConfig.conquests_won == 1, "beating the boss wins the Conquest")
	await _until(_in_menu)
	_check(FrontConfig.run == null and not FrontConfig.conquest, "a finished run is cleared")

	# Two losses end a run.
	get_tree().current_scene._play_duels()
	await _until(_on_table)
	run = FrontConfig.run
	await _duel(false)
	srv = get_tree().current_scene.server
	await _until(func() -> bool: return srv.phase == FrontServer.Phase.PLAY)
	await _duel(false)
	_check(run.over and not run.is_won() and run.lives == 0, "two losses end the run")
	await _until(_in_menu)
	_check(FrontConfig.run == null, "a lost run is cleared")
	_finish()
