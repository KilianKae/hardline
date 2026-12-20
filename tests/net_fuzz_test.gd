extends SceneTree
## A hostile client for the host's message validation (headless): it joins a
## running host over raw ENet (no Net session, so it can send any bytes),
## then sends forged and malformed messages in every phase it meets:
##
##   $GODOT --headless --path . -- --host --bot --port=24904 --bots=6 --frag-limit=1 --quit-after=70 &
##   $GODOT --headless --path . -s res://tests/net_fuzz_test.gd -- --port=24904
##
## Garbage bytes, an encoded object, wrong kinds, field counts and types,
## NaN and INF (pellet angles too), huge arrays, out-of-range ids (weapon,
## pellet, prop, player, vote option, emote, colour, hat), HIT and EMOTE
## spam, LOOK and VOTE floods, host-only kinds, more packets per tick than
## the cap, and last buffers framed like messages that do not decode (an
## encoded object, broken lengths, broken UTF-8). The host must drop or
## refuse every one of them quietly (Proto.client_layout keeps junk away
## from the decoder) and keep this peer connected: it still gets snapshots.
## Prints one `[fuzz]` line; exit code 1 when it never got in, lost the
## connection or the host stopped answering. Check the host's log for
## errors (tests/qa_run.py does).
##
## Message ids come from scripts/net/proto.gd (loaded at run time).

const TIMEOUT := 90.0

var P: GDScript  # proto.gd
var peer := ENetMultiplayerPeer.new()
var my_id := 0
var life := -1
var pos := Vector2.ZERO
var phase := -1
var welcomed := false
var sent := 0
var snaps := 0
var snaps_at_end := -1
var batteries: Array[String] = []
var failures: Array[String] = []
var _elapsed := 0.0
var _keepalive := 0.0
var _done := false
var _port := 24690
var _rng := RandomNumberGenerator.new()

func _initialize() -> void:
	P = load("res://scripts/net/proto.gd")
	Engine.max_fps = 60  # a host-like pace: the batteries reach validation
	_rng.seed = 7
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--port="):
			_port = arg.get_slice("=", 1).to_int()
	if peer.create_client("127.0.0.1", _port, 2) != OK:
		_finish("could not create the client")
		return
	print("[fuzz] connecting to 127.0.0.1:%d" % _port)
	_run()

func _process(delta: float) -> bool:
	if preload("res://tests/test_quit.gd").going():
		return false
	_elapsed += delta
	if _done:
		preload("res://tests/test_quit.gd").now(self)
		return false
	peer.poll()
	while peer.get_available_packet_count() > 0:
		var bytes := peer.get_packet()
		_on_packet(bytes_to_var(bytes))
	_keepalive -= delta
	if welcomed and _keepalive <= 0.0:
		_keepalive = 1.0
		_send([P.PING], false)  # the host drops peers silent for 10 s
	if _elapsed > TIMEOUT:
		failures.append("timed out")
		_finish()
	return _done

func _on_packet(msg: Variant) -> void:
	if not msg is Array or (msg as Array).is_empty():
		return
	var a: Array = msg
	match int(a[0]):
		P.WELCOME:
			welcomed = true
			my_id = int(a[1])
			var state: Dictionary = a[3]
			phase = int(state.get("phase", -1))
			print("[fuzz] welcomed as %d in phase %d" % [my_id, phase])
		P.RESPAWN:
			if int(a[1]) == my_id:
				life = int(a[2])
				pos = a[3]
		P.KILL:
			if int(a[1]) == my_id:
				life = -1
		P.FLOW:
			phase = int(a[1])
		P.MATCH:
			phase = int(a[1])
		P.SNAP:
			snaps += 1
		P.REFUSE:
			failures.append("refused: %s" % str(a[1]))
			_finish()
		P.BYE:
			failures.append("the host said bye")
			_finish()

func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout

func _until(check: Callable, limit: float) -> bool:
	var t := 0.0
	while not check.call() and not _done:
		await _wait(0.1)
		t += 0.1
		if t > limit:
			return false
	return not _done

# --- Sending -------------------------------------------------------------------

func _raw(bytes: PackedByteArray, reliable := true) -> void:
	if peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return
	peer.set_target_peer(1)
	peer.transfer_mode = MultiplayerPeer.TRANSFER_MODE_RELIABLE if reliable else MultiplayerPeer.TRANSFER_MODE_UNRELIABLE
	peer.transfer_channel = 0 if reliable else 1
	peer.put_packet(bytes)
	sent += 1

func _send(msg: Variant, reliable := true) -> void:
	_raw(var_to_bytes(msg), reliable)

## Sends in small bursts across frames (the host caps packets per tick; the
## flood battery tests that cap on purpose).
func _batch(msgs: Array, per_frame := 20) -> void:
	var n := 0
	for m: Variant in msgs:
		_send(m)
		n += 1
		if n % per_frame == 0:
			await process_frame
	await _wait(0.2)

# --- Batteries -----------------------------------------------------------------

func _run() -> void:
	if not await _until(func() -> bool: return peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED, 15.0):
		failures.append("never connected")
		_finish()
		return
	# Before the hello: gameplay from a stranger.
	await _batch([[P.STATE, 0, 1, Vector2(100, 100), 0.0, 0, 1], [P.VOTE, 0], [P.EMOTE, 1]])
	_send([P.HELLO, int(P.PROTOCOL), "Fuzzer"])
	if not await _until(func() -> bool: return welcomed, 15.0):
		failures.append("no welcome")
		_finish()
		return
	await _malformed()
	await _wrong_side()
	await _looks()
	await _emotes()
	# A living player: forged gameplay from a valid life.
	if await _until(func() -> bool: return life >= 0 and phase == 0, 40.0):
		await _gameplay()
	else:
		print("[fuzz] never alive in PLAYING: gameplay battery skipped")
	# The vote (the host runs with a low frag limit).
	if await _until(func() -> bool: return phase == 2, 45.0):
		await _votes()
	else:
		print("[fuzz] no vote seen: vote battery skipped")
	await _flood()
	await _framed_junk()
	# Still in? Snapshots keep coming and the host answers a ping.
	var before := snaps
	_send([P.PING], false)
	await _wait(2.0)
	snaps_at_end = snaps - before
	if peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		failures.append("disconnected by the host")
	elif snaps_at_end <= 0:
		failures.append("no snapshots after the batteries")
	_send([P.BYE])
	await _wait(0.3)
	_finish()

func _malformed() -> void:
	batteries.append("malformed")
	var junk: Array = []
	for i in range(30):
		var b := PackedByteArray()
		b.resize(_rng.randi_range(0, 64))
		for j in range(b.size()):
			b[j] = _rng.randi() % 256
		junk.append(b)
	for b: PackedByteArray in junk:
		_raw(b)
	# Shapes the schema must refuse.
	await _batch([
		{"kind": P.STATE}, "hello", 42, [], [-1], [9999], ["2"], [2.5],
		[P.STATE], [P.STATE, 0, 1, Vector2.ZERO, 0.0, 0, 1, 99],  # field count
		[P.STATE, "0", 1, Vector2.ZERO, 0.0, 0, 1],  # types
		[P.STATE, 0, 1, Vector2(NAN, 0), 0.0, 0, 1], [P.STATE, 0, 1, Vector2.ZERO, NAN, 0, 1],
		[P.STATE, 0, 1, Vector2(INF, -INF), INF, 0, 1],
		[P.SHOT, 0, 0, 1, Vector2.ZERO, PackedFloat32Array([NAN])],
		[P.SHOT, 0, 0, 1, Vector2.ZERO, [0.0]],  # untyped angles
		[P.HIT, 0, 1, 0, 0, 1, Vector2(NAN, NAN)],
		[P.THROW, 0, 1, Vector2.ZERO, Vector2(INF, 0)],
		[P.VOTE, 1.5], [P.LOOK, "red", 1], [P.EMOTE, null], [P.HELLO, int(P.PROTOCOL)],
		[P.RELOAD, 0, Vector2.ONE],
	])
	# An oversized packet, a huge name.
	var big := PackedFloat32Array()
	big.resize(4000)
	_send([P.SHOT, 0, 0, 1, Vector2.ZERO, big])
	var long_name := ""
	for i in range(3000):
		long_name += "x"
	_send([P.HELLO, int(P.PROTOCOL), long_name])
	await _wait(0.3)

## Host-only kinds from a client: never handled.
func _wrong_side() -> void:
	batteries.append("wrong_side")
	await _batch([
		[P.WELCOME, my_id, int(P.PROTOCOL), {}], [P.REFUSE, "no"], [P.SNAP, 1, 0.0, [], 10.0],
		[P.JOINED, 99, "x", 0, false], [P.LEFT, 1], [P.DAMAGE, 1, my_id, 100, 0, 0],
		[P.KILL, 1, my_id, 0, 1, 1, Vector2.ZERO], [P.MATCH, 1, 0.0, 1, my_id], [P.MAP, "yard", "ffa"],
		[P.FLOW, 1, 0.0], [P.RESULTS, my_id, []], [P.LOOK_SET, 1, 3, 3], [P.EMOTED, 1, 1],
		[P.POWER, my_id, 0, 99.0, 999.0], [P.PAD, 0, 0, 6, true, 0.0, my_id], [P.MODE, {"limit": 1}],
		[P.TEAM, my_id, 1, 0], [P.KILL_EVENT, 1, my_id, 63, 99, 1, 99], [P.MODE_EVENT, 1, my_id, 99],
	])

func _looks() -> void:
	batteries.append("looks")
	var msgs: Array = [[P.LOOK, 99, 99], [P.LOOK, -5, -5], [P.LOOK, 2147483647, -2147483648]]
	for i in range(60):
		msgs.append([P.LOOK, i % 8, i % 13])  # a flood of changes
	await _batch(msgs, 30)

func _emotes() -> void:
	batteries.append("emotes")
	var msgs: Array = [[P.EMOTE, 0], [P.EMOTE, 5], [P.EMOTE, -1], [P.EMOTE, 99999]]
	for i in range(80):
		msgs.append([P.EMOTE, 1 + i % 4])
	await _batch(msgs, 40)

func _gameplay() -> void:
	batteries.append("gameplay")
	var msgs: Array = []
	msgs.append([P.STATE, life, 1000, pos, 0.0, 99, 0x7fffffff])  # unknown weapon, every flag
	msgs.append([P.STATE, life, 1001, pos + Vector2(5000, 5000), 0.0, 0, 1])  # teleport
	msgs.append([P.STATE, life, 1002, pos, 0.0, -1, 1])
	msgs.append([P.SHOT, life, 99, 1, pos, PackedFloat32Array([0.0])])  # unknown weapon
	msgs.append([P.SHOT, life, -1, 2, pos, PackedFloat32Array([0.0])])
	msgs.append([P.SHOT, life, 0, 3, pos, PackedFloat32Array([0.0, 0.1, 0.2])])  # pellet count
	msgs.append([P.SHOT, life, 0, 4, pos, PackedFloat32Array([INF])])
	msgs.append([P.SHOT, life + 5, 0, 5, pos, PackedFloat32Array([0.0])])  # stale life
	msgs.append([P.SHOT, life, 6, 6, pos, PackedFloat32Array([0.0])])  # rocket it does not have
	msgs.append([P.SHOT, life, 0, 7, pos, PackedFloat32Array([0.0])])  # an honest-looking pistol round
	msgs.append([P.RELOAD, life, 99])
	msgs.append([P.RELOAD, life, -1])
	msgs.append([P.RELOAD, life, 0])  # nothing fired: refused
	msgs.append([P.THROW, life, 1, pos, Vector2(99999, 0)])
	msgs.append([P.THROW, life, 2, pos + Vector2(4000, 0), Vector2(100, 0)])
	# HITs: unknown shots, bad pellets, kinds, targets and points.
	for i in range(150):
		msgs.append([P.HIT, life, 100000 + i, 0, 0, 1, pos])
	for args: Array in [[7, -1, 0, 1], [7, 99999, 0, 1], [7, 0, 9, 1], [7, 0, 0, 99999], [7, 0, 0, -5],
			[7, 0, 1, 99999], [7, 0, 1, -1], [7, 0, 0, my_id]]:
		msgs.append([P.HIT, life, args[0], args[1], args[2], args[3], pos + Vector2(30, 0)])
	for i in range(60):
		msgs.append([P.HIT, life, 7, 0, 0, 2 + i % 6, pos + Vector2(4000, 0)])  # spam on one shot
	await _batch(msgs, 30)

func _votes() -> void:
	batteries.append("votes")
	var msgs: Array = [[P.VOTE, -1], [P.VOTE, 4], [P.VOTE, 99], [P.VOTE, -2147483648]]
	for i in range(80):
		msgs.append([P.VOTE, i % 4])  # a flood of changes
	await _batch(msgs, 40)

## More packets in one tick than the host takes from a peer.
func _flood() -> void:
	batteries.append("flood")
	for i in range(200):
		_send([P.PING], false)
	await _wait(0.5)

## Framed like messages but undecodable: an encoded object, broken counts
## and lengths, broken UTF-8 in a name. Dropped before the decoder.
func _framed_junk() -> void:
	batteries.append("framed_junk")
	_raw(var_to_bytes_with_objects([P.EMOTE, RefCounted.new()]))
	_raw(var_to_bytes_with_objects([P.HELLO, int(P.PROTOCOL), RefCounted.new()]))
	var hello := var_to_bytes([P.HELLO, int(P.PROTOCOL), "abcdefgh"])
	var bad_utf8 := hello.duplicate()
	bad_utf8[bad_utf8.size() - 8] = 0xC0
	bad_utf8[bad_utf8.size() - 7] = 0x80
	_raw(bad_utf8)
	for i in range(40):
		var b := var_to_bytes([P.SHOT, life, 0, 9000 + i, pos, PackedFloat32Array([0.0])])
		b[_rng.randi_range(4, b.size() - 1)] = _rng.randi() % 256
		if i % 3 == 0:
			b = b.slice(0, _rng.randi_range(8, b.size() - 1))
		_raw(b)
		if i % 10 == 9:
			await process_frame
	await _wait(0.3)

func _finish(reason := "") -> void:
	if _done:
		return
	if reason != "":
		failures.append(reason)
	_done = true
	print("[fuzz] id=%d sent=%d batteries=%s snaps=%d snaps_after=%d failures=%d %s" % [my_id, sent,
		",".join(batteries), snaps, snaps_at_end, failures.size(), "; ".join(failures)])
	peer.close()
	preload("res://tests/test_quit.gd").now(self, 1 if not failures.is_empty() else 0)
