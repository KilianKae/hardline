extends Node
## The checks of tests/overtime_test.gd (see there), loaded at run time once
## the autoloads exist.

const TIMEOUT := 150.0

var arena: Node
var server: MatchServer
var failures: Array[String] = []
var passed: Array[String] = []
var _elapsed := 0.0
var _done := false

func _ready() -> void:
	_run()

func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed > TIMEOUT and not _done:
		failures.append("timed out")
		_finish()

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout

func _until(check: Callable, limit: float) -> bool:
	var t := 0.0
	while not check.call():
		await _wait(0.1)
		t += 0.1
		if t > limit or _done:
			return false
	return true

func _expect(label: String, ok: bool) -> void:
	if ok:
		passed.append(label)
	else:
		failures.append(label)

func _playing() -> bool:
	return server != null and server.phase == MatchServer.Phase.PLAYING

func _run() -> void:
	await _until(func() -> bool:
		arena = get_tree().current_scene
		server = arena.get("server") if arena != null else null
		return _playing() and server.players.size() >= 3, 25.0)
	if not _playing() or server.players.size() < 3:
		failures.append("needs a host with 2+ bots")
		_finish()
		return
	var view: ModeView = arena.get("modes")
	var ids: Array = server.players.keys()
	ids.sort()
	var a: int = ids[0]
	var b: int = ids[1]
	var mode := server.mode.id
	# On a team mode, a and b must play for different sides.
	if mode == "tdm":
		for pid: int in ids:
			if server.mode.team_of(pid) != server.mode.team_of(a):
				b = pid
				break

	# 1: tied as the clock runs out -> overtime, broken by a score.
	_freeze()
	_set_score(a, 3)
	_set_score(b, 3)
	server.time_left = 0.3
	await _wait(1.2)
	_expect("1 still playing after time ran out tied", _playing())
	_expect("1 host in overtime", server.mode.overtime)
	_expect("1 clock refilled", server.time_left > GameMode.OVERTIME - 3.0)
	_expect("1 view in overtime", view.overtime)
	var goal: String = (arena.get("hud").get("_mode_hud") as Node).call("goal_text")
	_expect("1 goal line says OVERTIME", goal.begins_with("OVERTIME"))
	if OS.get_cmdline_user_args().has("--hold"):
		await _wait(10.0)  # time for a joined client's screenshots
	_set_score(a, 4)
	_expect("1 tie broken ends it", await _until(func() -> bool: return not _playing(), 2.0))
	_expect("1 the scorer wins", server.winner == a or (mode == "tdm" and server.mode.team_of(server.winner) == server.mode.team_of(a)))
	_expect("1 ended by overtime", server.mode.end_reason == "overtime")

	# 2: the tie holds through the overtime -> ends when it runs out.
	if not await _until(_playing, 40.0):
		failures.append("2 no next match")
		_finish()
		return
	_expect("2 overtime off in a new match", not server.mode.overtime and not view.overtime)
	_freeze()
	_set_score(a, 2)
	_set_score(b, 2)
	server.time_left = 0.3
	await _wait(1.0)
	_expect("2 in overtime", _playing() and server.mode.overtime)
	server.time_left = 0.3
	_expect("2 ends when overtime runs out", await _until(func() -> bool: return not _playing(), 2.0))
	_expect("2 ended by time", server.mode.end_reason == "time")

	# 3: a clear leader -> no overtime.
	if not await _until(_playing, 40.0):
		failures.append("3 no next match")
		_finish()
		return
	_freeze()
	_set_score(a, 2)
	_set_score(b, 1)
	server.time_left = 0.3
	_expect("3 ends at once without a tie", await _until(func() -> bool: return not _playing(), 1.5))
	_expect("3 no overtime", not server.mode.overtime and server.mode.end_reason == "time")
	_expect("3 the leader wins", server.winner == a or (mode == "tdm" and server.mode.team_of(server.winner) == server.mode.team_of(a)))

	# 4: a shutdown (its bonus frag) one frag short of the limit ends the match
	# on the limit, not past it ("first to 6" never ends on 7).
	if mode == "ffa" or mode == "tdm":
		if not await _until(_playing, 40.0):
			failures.append("4 no next match")
			_finish()
			return
		_freeze()
		var limit := server.frag_limit
		_set_score(a, limit - 1)
		_set_score(b, 0)
		server.mode._stat(b).streak = GameMode.BOUNTY_STREAK
		server.call("_kill", server.players[b], a, Weapons.PISTOL)
		_expect("4 shutdown ends the match", not _playing())
		var got: int = (server.mode as ModeTdm).team_score[server.mode.team_of(a)] if mode == "tdm" else server.players[a].kills
		_expect("4 ends on the limit (%d of %d)" % [got, limit], got == limit)
	_finish()

## Everyone out of the match for a while: nobody scores but the test.
func _freeze() -> void:
	for r: MatchServer.Rec in server.players.values():
		r.alive = false
		r.respawn_at = MatchServer.now() + 90.0
	for p: Player in (arena.get("players") as Dictionary).values():
		p.alive = false
		p.visible = false

## Sets `pid`'s score in the mode's own terms (its team's in TDM).
func _set_score(pid: int, value: int) -> void:
	var m := server.mode
	var r: MatchServer.Rec = server.players[pid]
	match m.id:
		"tdm":
			(m as ModeTdm).team_score[m.team_of(pid)] = value
			r.kills = value
		"koth":
			(m as ModeKoth).points[pid] = value
		"gun":
			(m as ModeGun).tiers[pid] = value
		_:
			r.kills = value
	m.mark_dirty()

func _finish() -> void:
	if _done:
		return
	_done = true
	print("[overtime] mode=%s passed=%d failed=%d :: %s%s" % [server.mode.id if server != null else "-", passed.size(),
		failures.size(), ", ".join(passed), "" if failures.is_empty() else " || FAILED: " + "; ".join(failures)])
	if failures.is_empty():
		Audio.quit_game()
	else:
		get_tree().quit(1)
