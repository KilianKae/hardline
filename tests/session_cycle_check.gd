extends Node
## The checks of tests/session_cycle_test.gd (see there), loaded at run time
## once the autoloads exist.

const TIMEOUT := 200.0
const MENU := "res://scenes/main.tscn"

var cycles := 4
var failures: Array[String] = []
var notes: Array[String] = []
var _base := {}
var _base_census := {}
var _base_nodes := 0
var _elapsed := 0.0
var _done := false

func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--cycles="):
			cycles = maxi(1, arg.get_slice("=", 1).to_int())
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run()

func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed > TIMEOUT and not _done:
		failures.append("timed out")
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

func _scene() -> Node:
	return get_tree().current_scene

func _in_menu() -> bool:
	var s := _scene()
	return s != null and s.scene_file_path == MENU and s.is_node_ready()

func _arena() -> Node:
	var s := _scene()
	return s if s != null and s.has_method("leave_match") else null

## What must come back the same every time the menu shows.
func _snapshot() -> Dictionary:
	var net := get_node("/root/Net")
	var lan := get_node("/root/Lan")
	var pad := get_node("/root/Pad")
	var d := {}
	for sig in ["message", "bot_message", "session_ended", "session_started", "joined", "peer_gone"]:
		d["Net." + sig] = net.get_signal_connection_list(sig).size()
	d["Lan.games_changed"] = lan.get_signal_connection_list("games_changed").size()
	d["Pad.device_changed"] = pad.get_signal_connection_list("device_changed").size()
	d["root_children"] = get_tree().root.get_child_count()
	d["nodes"] = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	d["orphans"] = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	return d

## Nodes in the tree per "nearest named ancestor/class" (what differs when
## counts grow; generated @names change with every new menu).
func _census() -> Dictionary:
	var out := {}
	var stack: Array = [[get_tree().root, "root"]]
	while not stack.is_empty():
		var item: Array = stack.pop_back()
		var n: Node = item[0]
		var label: String = item[1] if str(n.name).begins_with("@") else str(n.name)
		var key := "%s/%s" % [item[1], n.get_class()]
		out[key] = int(out.get(key, 0)) + 1
		for c in n.get_children():
			stack.append([c, label])
	return out

func _census_diff(now: Dictionary) -> String:
	var parts: Array[String] = []
	for k: String in now:
		var d := int(now[k]) - int(_base_census.get(k, 0))
		if d != 0:
			parts.append("%s%+d" % [k, d])
	for k: String in _base_census:
		if not now.has(k):
			parts.append("%s%+d" % [k, -int(_base_census[k])])
	return ", ".join(parts.slice(0, 12))

func _check_menu(cycle: int) -> void:
	var net := get_node("/root/Net")
	var settings := get_node("/root/Settings")
	if bool(net.call("active")):
		failures.append("cycle %d: Net still has a session in the menu" % cycle)
	for field in ["members", "bots", "_queue", "_loopback", "_awaiting"]:
		var v: Variant = net.get(field)
		if (v is Dictionary or v is Array) and not v.is_empty():
			failures.append("cycle %d: Net.%s not empty (%d)" % [cycle, field, v.size()])
	if Engine.time_scale != 1.0:
		failures.append("cycle %d: time scale %.2f in the menu" % [cycle, Engine.time_scale])
	var track: String = get_node("/root/Audio").call("current_track")
	if track != "menu_loop":
		failures.append("cycle %d: menu music is '%s'" % [cycle, track])
	if not bool(get_node("/root/Lan").call("is_listening")):
		failures.append("cycle %d: LAN discovery not listening in the menu" % cycle)
	if not (settings.get("saved_setup") as Dictionary).is_empty():
		failures.append("cycle %d: host setup not restored" % cycle)
	if Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
		failures.append("cycle %d: mouse mode %d in the menu" % [cycle, Input.mouse_mode])
	var snap := _snapshot()
	var census := _census()
	notes.append("menu%d nodes=%d orphans=%d" % [cycle, snap.nodes, snap.orphans])
	if _base.is_empty():
		_base = snap
		return
	# The menu one returns to (custom page, preview, notices) is not the
	# first one: node counts compare with the first return, then stay flat.
	if _base_census.is_empty():
		_base_census = census
		_base_nodes = snap.nodes
	for k: String in _base:
		var grown := int(snap[k]) - int(_base[k])
		if k == "nodes":
			grown = int(snap.nodes) - _base_nodes
			if grown > 30:
				failures.append("cycle %d: %d more nodes in the menu than after the first match (%s)" % [cycle,
					grown, _census_diff(census)])
		elif k == "orphans":
			if int(snap[k]) > 0:
				failures.append("cycle %d: %d orphan nodes in the menu" % [cycle, snap[k]])
		elif grown != 0:
			failures.append("cycle %d: %s %d -> %d" % [cycle, k, _base[k], snap[k]])

func _check_arena(cycle: int, arena: Node) -> void:
	var net := get_node("/root/Net")
	var track: String = get_node("/root/Audio").call("current_track")
	if not (track.begins_with("arena_loop") or track == "final_loop"):
		failures.append("cycle %d: arena music is '%s'" % [cycle, track])
	var players: Dictionary = arena.get("players")
	if players.size() != 1 + int(get_node("/root/Settings").get("bot_count")):
		failures.append("cycle %d: %d players in the arena" % [cycle, players.size()])
	if (net.get("bots") as Dictionary).size() != int(get_node("/root/Settings").get("bot_count")):
		failures.append("cycle %d: Net has %d bots" % [cycle, (net.get("bots") as Dictionary).size()])
	if net.get_signal_connection_list("message").size() != int(_base.get("Net.message", 0)) + 2:
		failures.append("cycle %d: Net.message has %d connections in the arena" % [cycle,
			net.get_signal_connection_list("message").size()])

func _run() -> void:
	for cycle in range(1, cycles + 1):
		if not await _until(_in_menu, 15.0):
			failures.append("cycle %d: no menu" % cycle)
			break
		await _wait(0.6)  # the menu's deferred start-up (music, discovery)
		_check_menu(cycle)
		_scene().call("_host_auto")  # what --host does
		if not await _until(func() -> bool: return _arena() != null and _arena().get("server") != null, 10.0):
			failures.append("cycle %d: hosting did not open the arena" % cycle)
			break
		var arena := _arena()
		var server: Object = arena.get("server")
		# Leave at a different moment each time: playing, slow motion at the
		# match end, results, the next countdown.
		var phase := 0  # MatchServer.Phase.PLAYING
		match cycle % 4:
			1: phase = 0
			2: phase = 1
			3: phase = 1
			0: phase = 3
		if not await _until(func() -> bool: return is_instance_valid(server) and int(server.get("phase")) == 0, 15.0):
			failures.append("cycle %d: the match never started" % cycle)
			break
		await _wait(1.0)
		_check_arena(cycle, arena)
		if phase != 0:
			var target := phase
			var seen := await _until(func() -> bool: return is_instance_valid(server) and int(server.get("phase")) == target, 60.0)
			if cycle % 4 == 3:
				await _wait(2.5)  # results on screen
			notes.append("c%d leave in phase %d%s ts=%.2f" % [cycle, int(server.get("phase")) if is_instance_valid(server) else -1,
				"" if seen else " (phase not reached)", Engine.time_scale])
		else:
			notes.append("c%d leave in phase 0 ts=%.2f" % [cycle, Engine.time_scale])
		var hud: Node = arena.get("hud")
		hud.call("toggle_pause")
		await _wait(0.2)
		arena.call("leave_match")  # the pause menu's Leave match button
	if failures.is_empty() and await _until(_in_menu, 15.0):
		await _wait(0.6)
		_check_menu(cycles + 1)
	_finish()

func _finish() -> void:
	if _done:
		return
	_done = true
	print("[cycle] cycles=%d passed=%s failed=%d :: %s%s" % [cycles, str(failures.is_empty()), failures.size(),
		", ".join(notes), "" if failures.is_empty() else " || " + "; ".join(failures)])
	# Quit like the game does (sounds stopped and drained first).
	var audio := get_node("/root/Audio")
	if not failures.is_empty():
		preload("res://tests/test_quit.gd").now(get_tree(), 1)  # the exit code of the first quit call wins
	audio.call("quit_game")
