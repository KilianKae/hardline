extends Node
## Session layer (autoload `Net`), modelled on Dunewatch's co-op session:
## one transport (ENet for LAN, Steam lobbies, optionally wrapped by the
## link simulator), a hello/welcome handshake, silence timeouts and a
## validated message stream for the game.
##
## The host is also a player. Its own messages to the host, and the host's
## broadcasts that include itself, go through a loopback queue, so the
## arena runs the exact same client code on every machine and the host-only
## authority (match_server.gd) only ever sees messages.

signal session_started              ## host: transport up (go to the arena)
signal joined                       ## client: welcome received (go to the arena)
signal session_ended(reason: String)
signal message(from: int, msg: Array)
## Host: a message addressed to one of its AI players (LOADOUT, CORRECT...),
## delivered in order with the loopback, never sent on the wire.
signal bot_message(id: int, msg: Array)
signal peer_gone(id: int)           ## host: an accepted player left
signal steam_lobby_ready(lobby_id: int)
## Host: a game (or the party view) accepted this player's hello.
signal accepted(id: int)
## A party message (Proto P_*: P_PICK / P_READY on the host, P_STATE / P_GO
## on a client), handled at once, outside the game's message stream.
signal party_message(from: int, msg: Array)

enum Role { NONE, HOST, CLIENT }

const EnetTransport = preload("res://scripts/net/transport_enet.gd")
const SteamTransport = preload("res://scripts/net/transport_steam.gd")
const NetSim = preload("res://scripts/net/net_sim.gd")
const PartyScript = preload("res://scripts/net/party.gd")

const MAX_PLAYERS := 8
const HELLO_INTERVAL := 1.0
const JOIN_TIMEOUT := 15.0
const SILENCE_TIMEOUT := 10.0
const HELLO_TIMEOUT := 10.0
const MAX_PACKET := 8192
const MAX_PACKETS_PER_TICK := 64
const KEEPALIVE := 1.0
## After a regroup (the party moving to another game), how long a player
## may take to say hello to the next game's host scene (it loads first).
const REGROUP_GRACE := 30.0

var role := Role.NONE
var transport: RefCounted
var local_id := 0
var host_id := 0
var kind_label := ""
## Host: the UDP port of a LAN (ENet) session, 0 otherwise. LAN discovery
## (autoload `Lan`) advertises it.
var lan_port := 0
## Host: players that finished the handshake (the host itself excluded).
var members := {}
## Host: AI players it simulates itself (ids never used by a peer).
var bots := {}
## Host: transport peers still waiting for their hello: id -> seconds.
var _awaiting := {}
var _last_heard := {}
var _loopback: Array = []
var _queue: Array = []
var _dispatch := false
var _join_elapsed := 0.0
var _hello_elapsed := 0.0
var _host_reached := false
var _welcomed := false
var dropped_messages := 0
## Client: the host's match state from the welcome (map, mode, rules...),
## read by the arena before it builds the world.
var welcome_state := {}
var _since_send := 0.0
## Host: awaiting peers whose hello is already queued (a slow scene load
## must not hand the game the same hello several times).
var _hellos := {}
## The party (scripts/net/party.gd): a child node, `Party.get_party()`.
var party: Node
## Client: the name of the host joined last, from its LAN beacon or Steam
## lobby ("" if unknown), for "You joined Mia's game".
var join_host := ""

func _ready() -> void:
	process_priority = -100
	process_physics_priority = -100
	process_mode = Node.PROCESS_MODE_ALWAYS
	var steam := SteamTransport.api()
	if steam != null and steam.has_signal("join_requested"):
		steam.connect("join_requested", _on_steam_join_requested)
	# "Join game" on a friend's name while we run: Steam sends their rich
	# presence `connect` string ("+connect_lobby <id>") here instead.
	if steam != null and steam.has_signal("join_game_requested"):
		steam.connect("join_game_requested", _on_steam_join_game_requested)
	party = PartyScript.new()
	party.name = "Party"
	add_child(party)

func active() -> bool:
	return role != Role.NONE

func is_host() -> bool:
	return role == Role.HOST

func is_client() -> bool:
	return role == Role.CLIENT

static var _clock_pause_offset := 0.0
static var _clock_paused_at := -1.0

static func now() -> float:
	if _clock_paused_at >= 0.0:
		return _clock_paused_at - _clock_pause_offset
	return Time.get_ticks_usec() / 1000000.0 - _clock_pause_offset

## Freezes `Net.now()` while the scene tree is paused so game snapshot and
## interpolation clocks do not jump forward on resume.
static func set_clock_paused(on: bool) -> void:
	if on:
		if _clock_paused_at < 0.0:
			_clock_paused_at = Time.get_ticks_usec() / 1000000.0
	else:
		if _clock_paused_at >= 0.0:
			_clock_pause_offset += (Time.get_ticks_usec() / 1000000.0) - _clock_paused_at
			_clock_paused_at = -1.0

# --- Starting and ending ---------------------------------------------------

## Hosting while this machine hosts a party (a game's own menu opened from
## the party view) reuses the party's connection: everyone follows.
func host_lan(port: int) -> Error:
	if party.call("host_from_menu"):
		return OK
	leave()
	var t := EnetTransport.new()
	var err := t.host(port)
	if err != OK:
		return err
	_begin(Role.HOST, _wrap(t))
	lan_port = port
	session_started.emit()
	return OK

## Joining from a game's menu while that menu is the party host's CHANGE
## SETUP is refused (it would end the party for everyone): END PARTY first.
func join_lan(address: String, port: int) -> Error:
	if party.call("blocks_join"):
		return ERR_BUSY
	leave()
	var t := EnetTransport.new()
	var err := t.join(address, port)
	if err != OK:
		return err
	_begin(Role.CLIENT, _wrap(t))
	# Whose game this is, from its beacon (the list may be gone by WELCOME).
	join_host = ""
	for g: Dictionary in Lan.list():
		if str(g.address) == address and int(g.port) == port:
			join_host = str(g.name)
	return OK

func steam_available() -> bool:
	return SteamTransport.available()

func host_steam() -> Error:
	if party.call("host_from_menu"):
		return OK
	leave()
	var t := SteamTransport.new()
	if t.steam == null:
		return ERR_UNAVAILABLE
	_begin(Role.HOST, _wrap(t))
	t.lobby_ready.connect(_on_lobby_ready)
	return t.host()

func join_steam(lobby: int) -> Error:
	if party.call("blocks_join"):
		return ERR_BUSY
	leave()
	var t := SteamTransport.new()
	if t.steam == null:
		return ERR_UNAVAILABLE
	_begin(Role.CLIENT, _wrap(t))
	join_host = str(t.steam.call("getLobbyData", lobby, "host"))
	return t.join(lobby)

func invite_friends() -> void:
	if transport != null and transport.has_method("invite"):
		transport.call("invite")

## The Steam lobby of this session (0 on LAN or before it exists).
func steam_lobby() -> int:
	var v: Variant = transport.get("lobby_id") if transport != null and is_steam() else null
	return int(v) if v != null else 0

func is_steam() -> bool:
	return kind_label.begins_with("STEAM")

func _wrap(t: RefCounted) -> RefCounted:
	var sim := Settings.net_sim
	if sim.size() == 3 and (sim[0] > 0.0 or sim[2] > 0.0):
		return NetSim.new(t, sim[0], sim[1], sim[2])
	return t

func _begin(new_role: Role, t: RefCounted) -> void:
	role = new_role
	transport = t
	kind_label = str(t.get("label"))
	local_id = int(t.get("local_id"))
	host_id = local_id if role == Role.HOST else 0
	members.clear()
	bots.clear()
	_awaiting.clear()
	_last_heard.clear()
	_loopback.clear()
	_queue.clear()
	_dispatch = false
	_join_elapsed = 0.0
	_hello_elapsed = HELLO_INTERVAL
	_host_reached = false
	_welcomed = false
	_hellos.clear()
	t.connect("peer_joined", _on_peer_joined)
	t.connect("peer_left", _on_peer_left)
	t.connect("failed", _on_failed)
	print("[net] %s session started (%s), id %d" % ["host" if role == Role.HOST else "client", kind_label, local_id])

func _on_lobby_ready(lobby: int) -> void:
	local_id = int(transport.get("local_id"))
	host_id = local_id
	steam_lobby_ready.emit(lobby)
	# A party's own lobby is not a game start (a menu the host opened for its
	# setup listens to session_started and would leave without the party).
	if not party.get("hosting"):
		session_started.emit()

## Ends the session from this side (tells the others first).
func leave() -> void:
	if role == Role.NONE or party.call("blocks_leave"):
		return
	var bye := Proto.encode([Proto.BYE])
	if role == Role.HOST:
		for id: int in members:
			transport.call("send", id, bye, true)
	elif _host_reached:
		transport.call("send", host_id, bye, true)
	_teardown()

func _end(reason: String) -> void:
	if role == Role.NONE:
		return
	print("[net] session ended at %.1fs: %s" % [Time.get_ticks_msec() / 1000.0, reason])
	_teardown()
	session_ended.emit(reason)

func _teardown() -> void:
	var t := transport
	role = Role.NONE
	transport = null
	lan_port = 0
	members.clear()
	bots.clear()
	_awaiting.clear()
	_loopback.clear()
	_queue.clear()
	_hellos.clear()
	_dispatch = false
	if t != null:
		t.call("close")

# --- Party: one session, many games -------------------------------------------

## Host: the party moves to another game (or back to the party view). Every
## player goes back to waiting for its hello, which the next scene's
## authority answers with its own WELCOME; bots and queued messages of the
## old game go. Message delivery stops until the next scene turns it on.
func regroup() -> void:
	if role != Role.HOST:
		return
	for id: int in members:
		_awaiting[id] = -REGROUP_GRACE
	members.clear()
	bots.clear()
	_loopback.clear()
	_queue.clear()
	_hellos.clear()
	_dispatch = false

## Client: the host moved the party (P_GO): say hello again and wait for the
## next welcome. Nothing reaches the old scene meanwhile.
func rehello() -> void:
	if role != Role.CLIENT:
		return
	_welcomed = false
	welcome_state = {}
	_loopback.clear()
	_queue.clear()
	_dispatch = false
	_join_elapsed = -REGROUP_GRACE
	_hello_elapsed = HELLO_INTERVAL

## Host: players in the session, accepted by the scene or waiting for it.
func peer_ids() -> Array:
	var out: Array = members.keys()
	for id: int in _awaiting:
		if not members.has(id):
			out.append(id)
	return out

## Host: a party message to every peer, accepted or waiting (never the host).
func party_send(msg: Array) -> void:
	if role != Role.HOST or transport == null:
		return
	var bytes := Proto.encode(msg)
	for id: int in peer_ids():
		transport.call("send", id, bytes, true)

func is_welcomed() -> bool:
	return role == Role.HOST or _welcomed

## The arena turns message delivery on once it listens; until then they queue.
func set_dispatch(on: bool) -> void:
	_dispatch = on

func ping_ms() -> int:
	if role != Role.CLIENT or transport == null:
		return 0
	var r: float = transport.call("rtt", host_id)
	return int(r * 1000.0) if r >= 0.0 else -1

# --- Sending ---------------------------------------------------------------

## Loopback messages travel as they would on the wire (encoded and decoded),
## so sender and receiver never share an array (packed arrays included).
func _loop(msg: Array) -> void:
	_loopback.append([local_id, bytes_to_var(Proto.encode(msg))])

func send_to_host(msg: Array, reliable := true) -> void:
	if role == Role.HOST:
		_loop(msg)
	elif role == Role.CLIENT and _host_reached:
		transport.call("send", host_id, Proto.encode(msg), reliable)
		_since_send = 0.0

## Host: one player (itself through the loopback, a bot through
## `bot_message`).
func send_to(id: int, msg: Array, reliable := true) -> void:
	if role != Role.HOST:
		return
	if id == local_id:
		_loop(msg)
	elif bots.has(id):
		_loopback.append([local_id, bytes_to_var(Proto.encode(msg)), id])
	elif members.has(id) or _awaiting.has(id):
		transport.call("send", id, Proto.encode(msg), reliable)

## Host: a message from one of its bots to the authority, through the
## loopback like its own player's (encoded and decoded the same way).
func send_from(id: int, msg: Array, _reliable := true) -> void:
	if role == Role.HOST and bots.has(id):
		_loopback.append([id, bytes_to_var(Proto.encode(msg))])

## Host: a free id for a new bot, never one a peer or the host uses.
func free_bot_id() -> int:
	var id := 2
	while id == local_id or id == host_id or members.has(id) or _awaiting.has(id) or bots.has(id):
		id += 1
	return id

func add_bot(id: int) -> void:
	if role == Role.HOST:
		bots[id] = true

func remove_bot(id: int) -> void:
	bots.erase(id)

func is_bot(id: int) -> bool:
	return bots.has(id)

## Host: every accepted player, the host itself included unless excluded.
func broadcast(msg: Array, reliable := true, except_id := 0) -> void:
	if role != Role.HOST:
		return
	var bytes := Proto.encode(msg)
	for id: int in members:
		if id != except_id:
			transport.call("send", id, bytes, reliable)
	if except_id != local_id:
		_loopback.append([local_id, bytes_to_var(bytes)])

## Host: the arena accepted this hello; the player now gets broadcasts.
func accept(id: int) -> void:
	_awaiting.erase(id)
	_hellos.erase(id)
	if id != local_id:
		members[id] = true
		_last_heard[id] = 0.0
		accepted.emit(id)

## Host: refuse and drop a joining peer.
func refuse(id: int, reason: String) -> void:
	if role != Role.HOST:
		return
	transport.call("send", id, Proto.encode([Proto.REFUSE, reason]), true)
	_awaiting.erase(id)
	_hellos.erase(id)
	# Give the refusal a moment to leave before the kick.
	get_tree().create_timer(0.5).timeout.connect(func() -> void:
		if role == Role.HOST and transport != null:
			transport.call("kick", id))

func kick(id: int) -> void:
	if role == Role.HOST and members.has(id):
		transport.call("send", id, Proto.encode([Proto.BYE]), true)
		_drop_member(id)
		get_tree().create_timer(0.3).timeout.connect(func() -> void:
			if role == Role.HOST and transport != null:
				transport.call("kick", id))

# --- Transport events ------------------------------------------------------

func _on_peer_joined(id: int) -> void:
	if role == Role.HOST:
		if members.size() + _awaiting.size() >= MAX_PLAYERS - 1:
			refuse(id, "The match is full")
			return
		_awaiting[id] = 0.0
	else:
		local_id = int(transport.get("local_id"))
		host_id = int(transport.get("host_id"))
		_host_reached = true
		_last_heard[host_id] = 0.0
		_hello_elapsed = HELLO_INTERVAL

func _on_peer_left(id: int) -> void:
	if role == Role.HOST:
		_awaiting.erase(id)
		_hellos.erase(id)
		_drop_member(id)
	elif id == host_id:
		_end("The host left the match")

func _on_failed(reason: String) -> void:
	_end(reason)

func _drop_member(id: int) -> void:
	if members.erase(id):
		_last_heard.erase(id)
		print("[net] player %d left at %.1fs" % [id, Time.get_ticks_msec() / 1000.0])
		peer_gone.emit(id)

## Host: a peer sent data that does not decode: refused (joining) or
## kicked (playing).
func _drop_bad_peer(id: int) -> void:
	print("[net] peer %d sent undecodable data: dropped" % id)
	if members.has(id):
		kick(id)
	elif _awaiting.has(id):
		refuse(id, "Invalid data")

func _on_steam_join_game_requested(_friend: int, connect_string: String) -> void:
	var words := connect_string.split(" ", false)
	for i in range(words.size() - 1):
		if words[i] == "+connect_lobby" and words[i + 1].is_valid_int():
			_on_steam_join_requested(words[i + 1].to_int(), _friend)
			return

func _on_steam_join_requested(lobby: int, _friend: int) -> void:
	# Accepting a friend's invite in the overlay: leave whatever we are in
	# and join from the start screen, which follows the host's welcome
	# (their party view or the game they are in).
	party.call("join_steam", lobby, true)

# --- Tick ------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if role == Role.NONE:
		return
	transport.call("poll")
	if role == Role.NONE:
		return  # poll ended the session
	_receive()
	if role == Role.NONE:
		return
	_timeouts(delta)
	_deliver()

func _receive() -> void:
	var packets: Array = transport.call("receive")
	var per_peer := {}
	for packet: Array in packets:
		var from: int = packet[0]
		var bytes: PackedByteArray = packet[1]
		per_peer[from] = int(per_peer.get(from, 0)) + 1
		if bytes.size() > MAX_PACKET and role == Role.HOST:
			dropped_messages += 1
			continue
		if per_peer[from] > MAX_PACKETS_PER_TICK and role == Role.HOST:
			dropped_messages += 1
			continue
		if not (Proto.client_layout(bytes) if role == Role.HOST else Proto.framed(bytes)):
			dropped_messages += 1
			continue
		var msg: Variant = Proto.decode(bytes)
		if msg == null and role == Role.HOST:
			# Framed like a message but undecodable (an encoded object, a
			# forged length): no honest peer sends that. One strike.
			dropped_messages += 1
			_drop_bad_peer(from)
			continue
		if not Proto.valid(msg):
			dropped_messages += 1
			continue
		_last_heard[from] = 0.0
		_handle(from, msg as Array)
		if role == Role.NONE:
			return

func _handle(from: int, msg: Array) -> void:
	var kind: int = msg[0]
	if role == Role.HOST:
		if not kind in Proto.FROM_CLIENT:
			dropped_messages += 1
			return
		if kind == Proto.BYE:
			_drop_member(from)
			_awaiting.erase(from)
			return
		if kind == Proto.PING:
			return  # _receive already refreshed _last_heard
		if kind == Proto.P_PICK or kind == Proto.P_READY:
			if members.has(from) or _awaiting.has(from):
				party_message.emit(from, msg)
			return
		if kind == Proto.HELLO:
			if members.has(from) or not _awaiting.has(from):
				return  # repeated hello from an accepted player
			if int(msg[1]) != Proto.PROTOCOL:
				refuse(from, "Version mismatch (host v%d, you v%d)" % [Proto.PROTOCOL, int(msg[1])])
				return
			if _hellos.has(from):
				return  # already queued for the scene
			_hellos[from] = true
		elif not members.has(from):
			return  # gameplay before the handshake
		_enqueue(from, msg)
	else:
		if from != host_id or kind in Proto.FROM_CLIENT and kind != Proto.BYE:
			return
		match kind:
			Proto.BYE:
				_end("The host closed the match")
			Proto.REFUSE:
				_end(str(msg[1]))
			Proto.P_STATE:
				party_message.emit(from, msg)
			Proto.P_GO:
				rehello()
				party_message.emit(from, msg)
			Proto.P_PAUSE:
				party_message.emit(from, msg)
			Proto.WELCOME:
				if _welcomed:
					return
				_welcomed = true
				local_id = int(msg[1])
				welcome_state = msg[3]
				_enqueue(from, msg)
				print("[net] welcomed as %d" % local_id)
				joined.emit()
			_:
				if _welcomed:
					_enqueue(from, msg)

func _enqueue(from: int, msg: Array) -> void:
	_queue.append([from, msg])

func _deliver() -> void:
	if not _dispatch:
		# Keep only what the arena will need when it starts listening.
		if _queue.size() > 4096:
			_queue = _queue.slice(_queue.size() - 4096)
		_loopback_into_queue()
		return
	_loopback_into_queue()
	var batch := _queue
	_queue = []
	for item: Array in batch:
		_emit(item)
		if role == Role.NONE:
			return
	# Messages the handlers produced through the loopback this tick.
	if not _loopback.is_empty():
		_loopback_into_queue()
		batch = _queue
		_queue = []
		for item: Array in batch:
			_emit(item)
			if role == Role.NONE:
				return

## Queue items are [from, msg], or [from, msg, bot_id] for a host bot.
func _emit(item: Array) -> void:
	if item.size() > 2:
		bot_message.emit(item[2], item[1])
	else:
		message.emit(item[0], item[1])

func _loopback_into_queue() -> void:
	if _loopback.is_empty():
		return
	_queue.append_array(_loopback)
	_loopback.clear()

func _timeouts(delta: float) -> void:
	if role == Role.HOST:
		for id: int in _awaiting.keys():
			_awaiting[id] = float(_awaiting[id]) + delta
			if _awaiting[id] > HELLO_TIMEOUT:
				_awaiting.erase(id)
				transport.call("kick", id)
		for id: int in members.keys():
			_last_heard[id] = float(_last_heard.get(id, 0.0)) + delta
			if _last_heard[id] > SILENCE_TIMEOUT:
				print("[net] player %d timed out" % id)
				transport.call("kick", id)
				_drop_member(id)
		return
	if not _welcomed:
		_join_elapsed += delta
		if _join_elapsed > JOIN_TIMEOUT:
			_end("The host did not answer")
			return
		if _host_reached:
			_hello_elapsed += delta
			if _hello_elapsed >= HELLO_INTERVAL:
				_hello_elapsed = 0.0
				transport.call("send", host_id, Proto.encode([Proto.HELLO, Proto.PROTOCOL, Settings.player_name]), true)
	elif _host_reached:
		# A dead player (or one on the results screen) sends no state:
		# keep the host from taking the silence for a lost connection.
		_since_send += delta
		if _since_send >= KEEPALIVE:
			send_to_host([Proto.PING], false)
		_last_heard[host_id] = float(_last_heard.get(host_id, 0.0)) + delta
		if _last_heard[host_id] > SILENCE_TIMEOUT:
			_end("Lost contact with the host")
