extends Node
## The work of tests/party_test.gd (see there): the host's script, and with
## --party-role=client the script of each spawned client.

const TIMEOUT := 420.0
const START := "res://scenes/games_hub.tscn"
const LEAVES := ["leave_match", "leave_race", "leave_game", "leave", "_leave"]

var role := "host"
var index := 0
var clients := 2
var play := 5.0
var games: Array[String] = []
var host_port := 0
var out_dir := ""
var failures: Array[String] = []
var notes: Array[String] = []
var party: Party
var _elapsed := 0.0
var _done := false

# Client.
var _timeline: Array = []
var _scene := ""
var _scene_since := 0.0
var _left := false
var _was_member := false
var _suggest := ""
var _leave_in := ""
var _late := false
## --party-late-join=0: no late joiner (host + clients only: one process fewer).
var _late_join := true
## Games the party was too big for: refused, nobody moved (the clients'
## timelines skip them).
var _refused := {}
var _readied_at := -1.0
# Demo (screenshots): --party-role=demo-host / demo-client.
var _demo_pick := ""
var _demo_start := 0.0
var _demo_quit := 60.0
var _demo_ready := true
var _demo_back := 0.0
var _demo_setup := 0.0
## --party-setup-all: every game starts from its own menu (CHANGE SETUP),
## not only the second one.
var _setup_all := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	party = Party.get_party()
	for g: Dictionary in Games.LIST:
		# A one-player game refuses the party, and the last game must seat everyone.
		if Games.max_players(str(g.id)) == 1 and games.size() > 3:
			games.insert(3, str(g.id))
		else:
			games.append(str(g.id))
	for arg in OS.get_cmdline_user_args():
		var k := arg.get_slice("=", 0)
		var v := arg.get_slice("=", 1)
		match k:
			"--party-role": role = v
			"--party-index": index = v.to_int()
			"--party-clients": clients = maxi(1, v.to_int())
			"--party-play": play = maxf(1.0, v.to_float())
			"--party-setup-all": _setup_all = true
			"--party-games":
				games.clear()
				for id in v.split(",", false):
					games.append(id)
			"--party-port": host_port = v.to_int()
			"--party-out": out_dir = v
			"--party-suggest": _suggest = v
			"--party-leave-in": _leave_in = v
			"--party-late": _late = v == "1"
			"--party-late-join": _late_join = v != "0"
			"--party-pick": _demo_pick = v
			"--party-demo-start": _demo_start = v.to_float()
			"--party-demo-quit": _demo_quit = v.to_float()
			"--party-ready": _demo_ready = v == "1"
			"--party-demo-back": _demo_back = v.to_float()
			"--party-demo-setup": _demo_setup = v.to_float()
	if out_dir == "":
		out_dir = OS.get_user_data_dir().path_join("party_test_%d" % OS.get_process_id())
	# Own ports unless given (tests/start_screen_test.gd uses 25450-25459).
	var all_args := " ".join(OS.get_cmdline_user_args())
	if role in ["host", "demo-host"]:
		if not all_args.contains("--port="):
			Settings.port = 25410
		if not all_args.contains("--discovery-port="):
			Lan.listen(false)
			Settings.discovery_port = 25419
			Lan.listen(true)
	if role == "client":
		_client_run()
	elif role == "demo-host":
		_demo_host()
	elif role == "demo-client":
		_client_run()
	else:
		_host_run()

func _process(delta: float) -> void:
	_elapsed += delta
	if role == "client":
		_client_tick(delta)
	elif role.begins_with("demo"):
		_demo_tick()
		return
	if _elapsed > TIMEOUT and not _done:
		failures.append("timed out (%s)" % role)
		_finish()

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout

func _until(check: Callable, limit: float) -> bool:
	var t := 0.0
	while not check.call():
		await _wait(0.1)
		t += 0.1
		if t > limit or _done:
			return false
	return true

func _scene_path() -> String:
	var cs := get_tree().current_scene
	return cs.scene_file_path if cs != null else ""

func _leave_scene() -> bool:
	var cs := get_tree().current_scene
	for m: String in LEAVES:
		if cs != null and cs.has_method(m):
			cs.call(m)
			return true
	return false

# --- Host --------------------------------------------------------------------------

func _host_run() -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	for f in DirAccess.get_files_at(out_dir):
		DirAccess.remove_absolute(out_dir.path_join(f))
	await _wait(0.5)
	if party.host(false) != OK:
		failures.append("could not host a LAN party")
		_finish()
		return
	host_port = Net.lan_port
	print("[party-test] hosting on %d; %d clients, games %s" % [host_port, clients, ",".join(games)])
	var menu_i := 1 if games.size() > 2 else -1
	var late_i := 2 if games.size() > 3 and _late_join else -1
	var last := games.size() - 1
	for i in range(clients):
		_spawn(i, games[(i + 2) % games.size()], games[last] if i == 0 and clients > 1 else "", false)
	var expected := clients
	if not await _until(func() -> bool: return Net.members.size() == expected and party.members().size() == expected + 1, 40.0):
		failures.append("party view: %d of %d clients joined" % [Net.members.size(), expected])
		_finish()
		return
	if not await _until(func() -> bool: return party.ready_count() == expected + 1, 10.0):
		failures.append("party view: only %d ready" % party.ready_count())
	var picks := 0
	for m: Dictionary in party.members():
		if str(m.pick) != "":
			picks += 1
	if not await _until(func() -> bool:
		var n := 0
		for m: Dictionary in party.members():
			if str(m.pick) != "":
				n += 1
		return n == expected, 10.0):
		failures.append("suggestions: not every client's P_PICK arrived")
	notes.append("party of %d, all ready, %d suggestions" % [expected + 1, expected])
	var bar_done := false
	for i in range(games.size()):
		var g := games[i]
		var scene := str(Games.by_id(g).get("scene", ""))
		var started := Time.get_ticks_msec()
		if expected + 1 > Games.max_players(g) and i != last:
			# Too many for this game: START is refused and everyone stays.
			party.select(g)
			party.start(g)
			await _wait(1.5)
			if _scene_path() != START or Net.members.size() != expected or not party.notice.contains("seats"):
				failures.append("%s: a party of %d was not refused (scene %s, %d members, notice '%s')" % [
					g, expected + 1, _scene_path(), Net.members.size(), party.notice])
				break
			_refused[g] = true
			notes.append("%s refused for a party of %d (seats %d)" % [g, expected + 1, Games.max_players(g)])
			continue
		var from_menu := i == menu_i or _setup_all
		if from_menu:
			# A stale last game (several menus never set it) must not win.
			Settings.last_game = games[(i + 1) % games.size()]
			party.open_setup(g)
			if not await _until(func() -> bool: return _scene_path() == str(Games.by_id(g).menu), 20.0):
				failures.append("%s: its menu did not open" % g)
				break
			await _wait(1.0)
			# The menu's Cancel / JOIN / Quick Play must not end the party.
			Net.leave()
			if Net.join_lan("127.0.0.1", host_port + 7) == OK or not Net.is_host() or Net.members.size() != expected:
				failures.append("%s: its menu's leave or join tore the party down" % g)
				break
			if Net.host_lan(Settings.port) != OK or Net.lan_port != host_port:
				failures.append("%s: hosting from its menu did not reuse the party" % g)
		else:
			party.select(g)
			party.start(g)
		if not await _until(func() -> bool: return _scene_path() == scene and Net.members.size() == expected, 45.0):
			failures.append("%s: %d of %d clients in the game (scene %s)" % [g, Net.members.size(), expected, _scene_path()])
			break
		var took := (Time.get_ticks_msec() - started) / 1000.0
		notes.append("%s%s: everyone in after %.1fs" % [g, " (from its menu)" if from_menu else "", took])
		if i == late_i:
			_spawn(clients, "", "", true)
			expected += 1
			if not await _until(func() -> bool: return Net.members.size() == expected and party.members().size() == expected + 1, 40.0):
				failures.append("%s: the late client did not join the game (%d members)" % [g, Net.members.size()])
			else:
				notes.append("late joiner followed into %s" % g)
		await _wait(play)
		if not Net.is_host():
			failures.append("%s: the session ended while playing" % g)
			break
		if i == last and clients > 1:
			# Client 0 leaves through the game's hook: only it goes.
			if not await _until(func() -> bool: return Net.members.size() == expected - 1, 20.0):
				failures.append("%s: the leaving client is still in (%d)" % [g, Net.members.size()])
			expected -= 1
		if i >= 3 and not bar_done:
			# This game's results screen: the shared PartyExitBar, by Backspace.
			bar_done = true
			var bar := PartyExitBar.attach(get_tree().current_scene, func() -> bool: return true)
			await _wait(0.3)
			if not bar.visible:
				failures.append("%s: PartyExitBar hidden in a party" % g)
			var ev := InputEventKey.new()
			ev.keycode = KEY_BACKSPACE
			ev.pressed = true
			Input.parse_input_event(ev)
			notes.append("%s left by PartyExitBar" % g)
		elif not _leave_scene():
			failures.append("%s: no leave function on the scene" % g)
			break
		if not await _until(func() -> bool: return _scene_path() == START and Net.members.size() == expected, 30.0):
			failures.append("%s: back in the party view with %d of %d (scene %s)" % [g, Net.members.size(), expected, _scene_path()])
			break
		if party.members().size() != expected + 1:
			failures.append("%s: the party lists %d, not %d" % [g, party.members().size(), expected + 1])
		await _wait(1.0)
	notes.append("host leaves")
	party.leave()
	# Every client writes its timeline when the party ends.
	var want := clients + (1 if late_i >= 0 else 0)
	await _until(func() -> bool: return DirAccess.get_files_at(out_dir).size() >= want, 25.0)
	_check_clients(want, menu_i, late_i)
	_finish()

func _spawn(i: int, suggest: String, leave_in: String, late: bool) -> void:
	var args := ["--headless", "--path", ProjectSettings.globalize_path("res://"), "-s", "res://tests/party_test.gd", "--",
		"--party-role=client", "--party-index=%d" % i, "--party-port=%d" % host_port, "--party-out=%s" % out_dir,
		"--name=Guest%d" % (i + 1), "--discovery-port=%d" % Lan.base_port(), "--port=%d" % (Settings.port + 20 + i),
		"--party-suggest=%s" % suggest, "--party-leave-in=%s" % leave_in, "--party-late=%d" % (1 if late else 0)]
	var pid := OS.create_process(OS.get_executable_path(), args)
	print("[party-test] spawned client %d (pid %d)%s" % [i, pid, " late" if late else ""])

func _check_clients(want: int, menu_i: int, late_i: int) -> void:
	var files := DirAccess.get_files_at(out_dir)
	if files.size() < want:
		failures.append("only %d of %d clients reported" % [files.size(), want])
	for f in files:
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(out_dir.path_join(f)))
		if not data is Dictionary:
			failures.append("%s: unreadable" % f)
			continue
		var d: Dictionary = data
		var i := int(d.index)
		var late := bool(d.late)
		var seq: Array = []
		for e: Array in d.timeline:
			if seq.is_empty() or seq[-1][0] != e[1]:
				seq.append([e[1], e[2]])
		# Expected: start screen, then each game it was in and back.
		var want_seq: Array = [[START, ""]]
		var from := late_i if late else 0
		var leaver := str(d.leave_in) != ""
		for k in range(from, games.size()):
			if _refused.has(games[k]):
				continue
			want_seq.append([str(Games.by_id(games[k]).scene), games[k]])
			want_seq.append([START, "party" if not (leaver and k == games.size() - 1) else ""])
		var got := []
		for e: Array in seq:
			got.append(e[0].get_file().get_basename())
		var exp := []
		for e: Array in want_seq:
			exp.append(e[0].get_file().get_basename())
		if got != exp:
			failures.append("client %d went %s, not %s" % [i, " > ".join(got), " > ".join(exp)])
			continue
		for k in range(seq.size()):
			var wg := str(want_seq[k][1])
			var gg := str(seq[k][1])
			if wg != "" and gg != wg:
				failures.append("client %d: %s welcomed as '%s', not '%s'" % [i, exp[k], gg, wg])
		if leaver and (not bool(d.left) or bool(d.in_party_at_end)):
			failures.append("client %d: did not leave the party cleanly" % i)
		if not leaver and str(d.end_notice) == "":
			failures.append("client %d: no notice when the host ended the party" % i)
		notes.append("client %d%s: %d scenes ok" % [i, " (late)" if late else (" (left in %s)" % d.leave_in if leaver else ""), seq.size()])

func _finish() -> void:
	if _done:
		return
	_done = true
	if role == "client":
		_write()
		await _wait(0.3)
		_quit_clean(0)
		return
	print("[party] games=%d passed=%s failed=%d %s | %s" % [games.size(), str(failures.is_empty()), failures.size(),
		"; ".join(failures), "; ".join(notes)])
	Net.leave()
	await _wait(0.3)
	_quit_clean(0 if failures.is_empty() else 1)

# --- Client ------------------------------------------------------------------------

func _client_run() -> void:
	await _wait(0.4 if not _late else 0.2)
	if party.join_lan("127.0.0.1", host_port) != OK:
		failures.append("could not start joining")
		_finish()

func _client_tick(_delta: float) -> void:
	if _done:
		return
	var s := _scene_path()
	if s == "":
		return  # mid scene change
	if s != _scene:
		_scene = s
		_scene_since = _elapsed
	# Log the scene once it has its welcome (or right away for the start
	# screen while not in a party).
	var wg := str(Net.welcome_state.get("game", "")) if Net.is_client() and Net.is_welcomed() else ""
	if wg == "" and Net.is_client() and Net.is_welcomed():
		wg = "shooter"
	if _timeline.is_empty() or _timeline[-1][1] != s or (_timeline[-1][2] == "" and wg != ""):
		if not _timeline.is_empty() and _timeline[-1][1] == s:
			_timeline[-1][2] = wg
		else:
			_timeline.append([snappedf(_elapsed, 0.01), s, wg])
	if party.in_party():
		_was_member = true
	# In the party view: ready, and suggest once.
	if party.in_party() and s == START and Net.is_welcomed() and not party.my_ready and _elapsed - _readied_at > 1.0:
		_readied_at = _elapsed
		party.set_ready(true)
		if _suggest != "" and party.my_pick == "":
			party.suggest(_suggest)
	# The leaver leaves in its game through the game's own hook.
	if _leave_in != "" and not _left and s == str(Games.by_id(_leave_in).get("scene", "-")) \
			and Net.is_welcomed() and _elapsed - _scene_since > 2.0:
		_left = true
		_leave_scene()
	# Done: left the party (and back on the start screen), or the host ended it.
	if _left and s == START and not Net.active():
		_finish()
	elif _was_member and not Net.active() and not _left:
		_finish()

func _write() -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	var f := FileAccess.open(out_dir.path_join("client_%d.json" % index), FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({"index": index, "late": _late, "leave_in": _leave_in, "left": _left,
		"in_party_at_end": party.in_party(), "end_notice": party.notice, "timeline": _timeline,
		"failures": failures}))
	f.close()

# --- Demo: a party to look at (no checks) --------------------------------------------

func _demo_host() -> void:
	await _wait(0.4)
	party.host(false)
	host_port = Net.lan_port
	for i in range(clients):
		var args := ["--headless", "--path", ProjectSettings.globalize_path("res://"), "-s", "res://tests/party_test.gd", "--",
			"--party-role=demo-client", "--party-index=%d" % i, "--party-port=%d" % host_port,
			"--name=%s" % ["Mira", "Jonas", "Ana", "Theo", "Lea", "Sam", "Kai"][i % 7], "--discovery-port=%d" % Lan.base_port(),
			"--party-suggest=%s" % (games[(i * 3 + 2) % games.size()] if i % 3 != 2 else ""),
			"--party-ready=%d" % (1 if i % 2 == 0 else 0), "--party-demo-quit=%f" % (_demo_quit + 2.0)]
		OS.create_process(OS.get_executable_path(), args)
	await _wait(3.0)
	if _demo_pick != "":
		party.select(_demo_pick)
	if _demo_setup > 0.0:
		await _wait(maxf(0.0, _demo_setup - _elapsed))
		party.open_setup(_demo_pick)
	if _demo_start > 0.0:
		await _wait(maxf(0.0, _demo_start - _elapsed))
		party.start(_demo_pick)
	if _demo_back > 0.0:
		await _wait(maxf(0.0, _demo_back - _elapsed))
		_leave_scene()

func _demo_tick() -> void:
	if _elapsed > _demo_quit:
		Net.leave()
		_quit_clean(0)
		return
	if role == "demo-client" and party.in_party() and _scene_path() == START and Net.is_welcomed() \
			and _elapsed - _readied_at > 1.5 and (party.my_pick != _suggest or party.my_ready != _demo_ready):
		_readied_at = _elapsed
		if _demo_ready:
			party.set_ready(true)
		if _suggest != "":
			party.suggest(_suggest)

## Quits once the music has let go of its stream (a quit while a loop plays
## leaves menu_loop.wav "still in use at exit", as Audio.quit_game explains).
func _quit_clean(code: int) -> void:
	await Audio.release_all()
	get_tree().quit(code)
