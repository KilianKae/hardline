extends SceneTree
## The host's checks on raw client packets (headless, no network):
##
##   $GODOT --headless --path . -s res://tests/proto_test.gd
##
## Every message an honest client can send (every FROM_CLIENT kind, 64-bit
## ints and floats, multi-byte names, empty and long pellet arrays) must pass
## Proto.client_layout and Proto.valid; forged buffers (encoded objects,
## dictionaries, typed arrays, wrong field types, every truncation and many
## byte flips of real messages, broken UTF-8) must either be refused by the
## layout check or decode cleanly. NaN or INF anywhere (pellet angles too)
## must fail Proto.valid. The log must stay free of decoder errors
## (tests/qa_run.py checks). Prints one `[proto]` line; exit code 1 on failure.

var P: GDScript
var failures: Array[String] = []
var checked := 0

func _initialize() -> void:
	P = load("res://scripts/net/proto.gd")
	var honest := _honest()
	for m: Array in honest:
		var b := var_to_bytes(m)
		checked += 1
		if not P.client_layout(b):
			failures.append("honest %s refused by the layout check" % str(m).left(60))
		elif not P.valid(P.decode(b)):
			failures.append("honest %s not valid" % str(m).left(60))
	_from_host()
	_forged(honest)
	_non_finite()
	print("[proto] checked=%d passed=%s failed=%d %s" % [checked, str(failures.is_empty()), failures.size(),
		"; ".join(failures.slice(0, 8))])
	preload("res://tests/test_quit.gd").now(self, 0 if failures.is_empty() else 1)

func _honest() -> Array:
	var out: Array = []
	var proto := int(P.PROTOCOL)
	for name: String in ["Player042", "", "Zoë", "日本語の名前", "😀 bot", "a".repeat(16), "x".repeat(300)]:
		out.append([P.HELLO, proto, name])
	for v: Variant in [0, 1, -1, 2147483647, -2147483648, 4294967296, -9007199254740993]:
		out.append([P.STATE, v, v, Vector2(123.5, -77.25), 0.1, 3, 1 | 2 | 16])
		out.append([P.RELOAD, v, 2])
		out.append([P.VOTE, v])
		out.append([P.LOOK, v, 12])
		out.append([P.EMOTE, v])
	for f: float in [0.0, 1.0, -3.14159, 1e30, 0.1, 1.0 / 3.0, 123456789.123456789]:
		out.append([P.STATE, 4, 9, Vector2(f, f), f, 0, 1])
	for n in [0, 1, 3, 12, 40]:
		var a := PackedFloat32Array()
		for i in range(n):
			a.append(0.01 * i - 0.2)
		out.append([P.SHOT, 3, 2, 77, Vector2(640, 320), a])
	out.append([P.THROW, 2, 5, Vector2(10, 10), Vector2(-500, 250)])
	out.append([P.HIT, 2, 77, 3, 0, 1743732464, Vector2(700.5, 300.25)])
	# Tiltline: a machine's 30 Hz report and its sink claims.
	for v: Variant in [0, 1, 2147483647, 4294967296]:
		out.append([P.T_STATE, v, Vector2(0.03, 0.21), Vector2(0.2301, 0.4417), 0, 3 * 16 + 7, -0.0625])
		out.append([P.T_EVENT, 0, 17, v, Vector2(0.183, 0.179)])
	out.append([P.T_EVENT, 1, 33, 0, Vector2.ZERO])
	# Pitline (tilt maze).
	for f: float in [0.0, 0.5, -0.17, 12.25, 1e6]:
		out.append([P.M_STATE, 41, Vector2(f, -f), Vector2(0.09, -0.04), 1, 0.37])
		out.append([P.M_CHECK, 2, f])
		out.append([P.M_FINISH, f])
	out.append([P.M_FALL, 7])
	# Slapline: a slap names a flip and a host-clock moment; clock pings.
	for f: float in [0.0, 12.5, 1234567.891, 1e9]:
		out.append([P.SL_SLAP, 41, f])
		out.append([P.SL_SYNC, f, 0.042])
	out.append([P.SL_SLAP, 2147483647, 3.0])
	# Arcline (artillery): aim reports, the shot, the colour wish.
	for v: Variant in [0, 1, 2147483647, 4294967296]:
		out.append([P.A_AIM, v, 47.5, 63.25, 2, 812.5])
		out.append([P.A_FIRE, v, 180.0, 100, 0])
	out.append([P.A_LOOK, -1])
	# Swerveline: the steering report (a numbered input with the last few
	# turns again) and the colour wish.
	for v: Variant in [0, 1, 2147483647, 4294967296]:
		out.append([P.SW_INPUT, v, PackedFloat32Array([-1.0, 0.0, 0.45, 1.0])])
	out.append([P.SW_INPUT, 3, PackedFloat32Array()])
	out.append([P.SW_INPUT, 9, PackedFloat32Array([0.3333])])
	out.append([P.SW_LOOK, -1])
	out.append([P.SW_LOOK, 7])
	# Beltline: a building, a belt line, an order, the drone, the lobby.
	for v: Variant in [0, 1, 2147483647, 4294967296]:
		out.append([P.BL_CMD, 3, v, 12, 9, 0, PackedFloat32Array()])
		out.append([P.BL_RESYNC, v])
	out.append([P.BL_CMD, 4, 0, 0, 0, 0, PackedFloat32Array([12, 9, 0, 1, 13, 9, 1, 3])])
	out.append([P.BL_MOVE, Vector2(4096.5, 9000)])
	out.append([P.BL_SEAT, 1])
	out.append([P.BYE])
	out.append([P.PING])
	# Party: a member's suggestion and ready flag.
	for g: String in ["race", "", "marble", "日本"]:
		out.append([P.P_PICK, g])
	for v: Variant in [0, 1, 4294967296]:
		out.append([P.P_READY, v])
	return out

## Host messages a client must accept. The host's own copy skips Proto.valid,
## so a missing schema field only shows on the players who joined.
func _from_host() -> void:
	# Edgeline's snapshot as SumoServer._send_snapshot builds it (the pickup last).
	var row := [2, Vector3(1.0, 0.5, -2.0), Vector3.ZERO, 1, -1.0, 0.0, 41, 0.0, 0.0, 0.0]
	for m: Array in [[P.SU_SNAP, 120, 2.0, [row], [0, 0.0, 0.0]], [P.SU_SNAP, 121, 2.0, [], [1, 3.5, -1.25]],
			# Arcline: the active cannon's aim and position.
			[P.A_AIMING, 1, 47.5, 63.25, 2, 812.5],
			[P.A_TURN, 3, 1, -2.5, 20.0, PackedFloat32Array([700.0, 701.0]), [[0, 100.0, 700.0, 100, true, PackedInt32Array([-1, 2])]], 100000.0, [[1, 0, 0, 300.0, 700.0, 5]]]]:
		checked += 1
		if not P.valid(P.decode(var_to_bytes(m))):
			failures.append("host %s not valid" % str(m).left(60))

func _forged(honest: Array) -> void:
	var cases: Array = []
	cases.append(var_to_bytes_with_objects([P.EMOTE, RefCounted.new()]))
	cases.append(var_to_bytes({"kind": P.STATE}))
	cases.append(var_to_bytes([P.STATE, {"a": 1}]))
	cases.append(var_to_bytes([P.VOTE, true]))
	cases.append(var_to_bytes([P.VOTE, null]))
	cases.append(var_to_bytes([P.VOTE, [1]]))
	cases.append(var_to_bytes([P.SHOT, 0, 0, 1, Vector2.ZERO, PackedInt32Array([1])]))
	cases.append(var_to_bytes([P.EMOTE, Vector3.ONE]))
	var typed: Array[int] = [P.EMOTE, 1]
	cases.append(var_to_bytes(typed))
	# Broken UTF-8 in a name: overlong, a lone continuation, a surrogate, cut short.
	for junk: PackedByteArray in [PackedByteArray([0xC0, 0x80]), PackedByteArray([0x80]),
			PackedByteArray([0xED, 0xA0, 0x80]), PackedByteArray([0xE6, 0x97]), PackedByteArray([0xF5, 0x80, 0x80, 0x80])]:
		var b := var_to_bytes([P.HELLO, 10, "abcdefgh"])
		var at := b.size() - 8  # the name's bytes ("abcdefgh", no padding)
		for i in range(junk.size()):
			b[at + i] = junk[i]
		cases.append(b)
	# Every truncation and a sweep of byte flips of real messages.
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for m: Array in honest.slice(0, 40):
		var b := var_to_bytes(m)
		for cut in range(0, b.size(), 3):
			cases.append(b.slice(0, cut))
		for k in range(12):
			var f := b.duplicate()
			f[rng.randi_range(0, f.size() - 1)] = rng.randi() % 256
			cases.append(f)
	for b: PackedByteArray in cases:
		checked += 1
		if not P.client_layout(b):
			continue  # refused quietly: never decoded
		# Accepted layouts must decode without complaint (errors would show
		# in the log) to an array; Proto.valid decides the rest.
		var v: Variant = P.decode(b)
		if not v is Array:
			failures.append("layout passed but decoding failed: %s" % b.hex_encode().left(48))

func _non_finite() -> void:
	for m: Array in [[P.STATE, 1, 1, Vector2(NAN, 0), 0.0, 0, 1], [P.STATE, 1, 1, Vector2.ZERO, INF, 0, 1],
			[P.SHOT, 1, 0, 1, Vector2.ZERO, PackedFloat32Array([NAN])],
			[P.SHOT, 1, 2, 1, Vector2.ZERO, PackedFloat32Array([0.0, 0.1, -INF])],
			[P.HIT, 1, 1, 0, 0, 1, Vector2(0, INF)], [P.THROW, 1, 1, Vector2.ZERO, Vector2(NAN, NAN)],
			[P.SW_INPUT, 1, PackedFloat32Array([0.0, NAN])], [P.SW_INPUT, 2, PackedFloat32Array([INF])]]:
		checked += 1
		var b := var_to_bytes(m)
		if P.client_layout(b) and P.valid(P.decode(b)):
			failures.append("non-finite %s passed" % str(m).left(60))
