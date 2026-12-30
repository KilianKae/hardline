extends Node
## See frontline_coop.gd. Runs in the host and in the clients it starts.

const LIMIT := 90.0
const STUCK := 12.0      # nothing at all happens for this long

var battles := 2
var _client := false
var _quits := false      # this client leaves in the first battle
var _late := false       # this one leaves when a reward or a vote is due
var _kids: Array[int] = []
var _t := 0.0
var _fails := 0
var _done := false
var _seen := {}          # phases seen
var _left := false
var _back := false
var _boards := 0
var _still := 0.0
var _mark := ""

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		_client = _client or a == "--coop-client"
		_quits = _quits or a == "--coop-quits"
		_late = _late or a == "--coop-quits-late"
		if a.begins_with("--battles="):
			battles = a.get_slice("=", 1).to_int()
	if not _client:
		_spawn("Ada")
		_spawn("Finn", "--coop-quits")

func _spawn(who: String, extra := "") -> void:
	var args := ["--headless", "--path", ProjectSettings.globalize_path("res://"), "-s", "res://tests/frontline_coop.gd", "--"]
	for a in OS.get_cmdline_user_args():
		if a != "--front-war" and not a.begins_with("--name="):
			args.append(a)
	args.append_array(["--coop-client", "--join=127.0.0.1", "--name=" + who])
	if extra != "":
		args.append(extra)
	_kids.append(OS.create_process(OS.get_executable_path(), args))

func _who() -> String:
	return Settings.player_name if _client else "host"

func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
		printerr("[frontline_coop] %s FAIL: %s" % [_who(), what])

func _process(delta: float) -> void:
	if _done:
		return
	_t += delta
	var scene := get_tree().current_scene
	if _t > LIMIT:
		_check(false, "timed out")
		_finish()
		return
	if scene == null or not scene.has_method("seat_state") or not scene.get("coop"):
		if _t > 15.0:
			_check(false, "never reached the table")
			_finish()
		return
	_seen[int(scene.phase)] = true
	var srv: FrontWarServer = scene.server
	if srv != null:
		_host(srv, scene, delta)
	var war: Dictionary = scene.war
	if not war.is_empty():
		_told(war)
	if scene.my_seat >= 0 and scene.state.has("war") and not scene.is_playing_back():
		var n := int(scene.state.war.heroes)
		_check(int(scene.target_seat) == n, "faces seat %d, the Warlord is %d" % [scene.target_seat, n])
		for i in range(1, n):
			_check(is_same(scene.state.seats[i].rows, scene.state.seats[0].rows), "hero %d has a board of their own" % i)
		_boards += 1
		if _quits and int(scene.phase) == FrontServer.Phase.PLAY and int(scene.state.round) == 2:
			print("[frontline_coop] %s leaves" % _who())
			_done = true
			Net.leave()
			get_tree().quit()
			return
	if _late and int(scene.phase) in [FrontServer.Phase.SPOILS, FrontServer.Phase.ROAD]:
		print("[frontline_coop] %s leaves between battles" % _who())
		_done = true
		Net.leave()
		get_tree().quit()
		return
	if not war.is_empty() and int(war.battles) >= battles and int(scene.phase) == FrontServer.Phase.RESULTS and not scene.is_playing_back():
		_check(_boards > 20, "saw the board only %d times" % _boards)
		_check(FrontRun.full_name(war.foe) == scene.seat_name(scene.target_seat), "the results name %s, the table %s" % [war.foe.name, scene.seat_name(scene.target_seat)])
		_check((scene.results as Array).size() == int(scene.state.war.heroes) + 1, "every hero and the Warlord expected, got %d rows" % scene.results.size())
		_finish()

## What a player hears of the war: a map to go by, their own cards, and nobody else's.
func _told(war: Dictionary) -> void:
	var map := FrontCampaign.act_map(int(war.seed), int(war.act))
	_check((war.roads as Array).all(func(id: int) -> bool: return id >= 0 and id < map.size()), "roads that are not on the map: %s" % str(war.roads))
	_check(int(war.here) < map.size() and (int(war.here) < 0 or (war.trail as Array)[-1] == war.here), "the trail does not end where the warband stands")
	for h: Dictionary in war.who:
		_check(not h.has("deck") and not h.has("reward") and not h.has("stall"), "told what another hero holds")
		if int(h.id) == Net.local_id and bool(war.begun):
			_check(int(h.cards) == (war.deck as Array).size() and int(h.gold) == int(war.gold), "my own deck or purse is not mine")

func _host(srv: FrontWarServer, scene: Node, delta: float) -> void:
	# The host waits with the start until both friends are there.
	scene._auto_in = 1.0 if srv.phase == FrontServer.Phase.CAMP and srv.humans().size() < 3 else scene._auto_in
	if srv.sim != null:
		var bad := srv.sim.check_invariants()
		if bad != "":
			_check(false, bad)
			_finish()
			return
	var now := "%d %d %d %d" % [srv.phase, srv.sim.step_no if srv.sim != null else 0, srv.war.battles, srv.humans().size()]
	_still = 0.0 if now != _mark else _still + delta
	_mark = now
	if _still > STUCK:
		_check(false, "stuck in phase %d: %s, turns %s, timers %s, clocks %s" % [srv.phase, now, str(srv.sim.turns if srv.sim != null else srv.votes), str(srv._bot_timers), str(srv.clocks)])
		_finish()
		return
	_forge(srv)
	if srv.phase == FrontServer.Phase.PLAY and srv.war.battles == 0 and srv.sim.round_no >= 2:
		# Dice play badly: the first battle is a gift, or nobody would see what comes after one.
		for i in range(srv.band().heroes):
			srv.sim.seats[i].crowns = 2
		srv.sim.seats[srv.band().heroes].crowns = 0
	if not _left and srv.in_battle() and srv.humans().size() == 2:
		_left = true
		_check(srv.brains.size() == 3, "a bot takes the empty place")
		_spawn("Finn", "--coop-quits-late")
	elif _left and not _back and srv.humans().size() == 3:
		_back = true
		var finn: FrontServer.Rec = srv.humans().filter(func(r: FrontServer.Rec) -> bool: return r.name == "Finn")[0]
		_check(str(srv.war.heroes[srv.hero_of[finn.id]].name) == "Finn", "Finn has another hero now")

## A client may send any numbers as a request. None may break the war or act for the host.
func _forge(srv: FrontWarServer) -> void:
	if randi() % 6 > 0 or srv.humans().size() < 2:
		return
	var wild := [-1, 0, 1, 3, 99, -99, 9223372036854775807, -9223372036854775807 - 1]
	var before := [srv.stats.rejected, srv.war.grade, srv.ally_bots().size()]
	for r in srv.humans():
		if r.id != Net.local_id:
			var what: int = [FrontWarServer.Ask.GRADE, FrontWarServer.Ask.ALLIES, FrontWarServer.Ask.NEW, FrontWarServer.Ask.GIVE, FrontWarServer.Ask.PING, FrontWarServer.Ask.PLAN, FrontWarServer.Ask.BUY, FrontWarServer.Ask.DROP, 77, -5][randi() % 10]
			srv.handle(r.id, [Proto.FR_ASK, what, wild[randi() % wild.size()], wild[randi() % wild.size()]])
	_check(before[1] == srv.war.grade and before[2] == srv.ally_bots().size(), "a client changed what only the host may")
	srv.stats.rejected = before[0]

func _finish() -> void:
	_done = true
	if not _client:
		var srv: FrontWarServer = get_tree().current_scene.get("server")
		if srv == null:
			for kid in _kids:
				OS.kill(kid)
			get_tree().quit(1)
			return
		_check(_left and _back, "leaving and coming back (left %s, back %s)" % [_left, _back])
		_check(srv.war.heroes.size() == 4, "%d heroes in the war" % srv.war.heroes.size())
		_check(srv.stats.rejected <= srv.stats.plays / 8, "%d of %d plays refused" % [srv.stats.rejected, srv.stats.plays])
		if battles >= 2:
			_check(srv.war.at > 0, "the first battle was not won")
			for p in [FrontServer.Phase.SPOILS, FrontServer.Phase.ROAD]:
				_check(_seen.has(p), "never saw phase %d" % p)
		for kid in _kids:
			for _i in range(80):
				if not OS.is_process_running(kid):
					break
				await get_tree().create_timer(0.1, true).timeout
			if OS.is_process_running(kid):
				_check(false, "a client did not finish")
				OS.kill(kid)
			else:
				_check(OS.get_process_exit_code(kid) == 0, "a client failed")
		print("[frontline_coop] %d battles won, %d lives, %s, phases %s" % [srv.war.at, srv.war.lives, str(srv.stats), str(_seen.keys())])
	print("[frontline_coop] %s %s, %.0f s" % [_who(), "ALL PASSED" if _fails == 0 else "%d FAILURES" % _fails, _t])
	get_tree().quit(1 if _fails > 0 else 0)
