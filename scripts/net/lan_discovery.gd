extends Node
## LAN game discovery (autoload `Lan`).
##
## While this instance hosts a LAN (ENet) session it broadcasts a small UDP
## beacon every second: JSON {game, protocol, id, name, mode, map, players,
## max, port}. While the menu listens, beacons are collected into `games`
## and dropped after EXPIRE seconds of silence.
##
## Several copies of the game on one machine: only one socket can own a UDP
## port, so a listener that finds PORT taken falls back to the next lower
## ports (PORT_SPAN in all), and hosts send every beacon to each of them,
## both as a broadcast and to 127.0.0.1. Nothing here ever raises an error:
## without a free port the menu simply lists nothing.

signal games_changed

const PORT := 24689
const PORT_SPAN := 4
const INTERVAL := 1.0
const EXPIRE := 3.5
const GAME := "hardline"
const MAX_BEACON := 1024

## Discovered games: key -> {id, name, mode, map, players, max, port,
## protocol, address, seen}.
var games := {}
var _listener: PacketPeerUDP
var _listen_port := 0
var _listen_since := 0.0
var _listening := false
var _sender: PacketPeerUDP
var _targets := PackedStringArray()
var _beacon_timer := 0.0
var _instance := 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	_instance = rng.randi() & 0x3fffffff

func base_port() -> int:
	return Settings.discovery_port if Settings.discovery_port > 0 else PORT

# --- Listening (menu) --------------------------------------------------------

## The menu listens while it is open.
func listen(on: bool) -> void:
	if on == _listening:
		return
	_listening = on
	if on:
		_bind_listener()
	else:
		if _listener != null:
			_listener.close()
		_listener = null
		_listen_port = 0
		if not games.is_empty():
			games.clear()
			games_changed.emit()

func is_listening() -> bool:
	return _listening and _listener != null

## Seconds since listening started (a beacon comes every INTERVAL).
func listen_age() -> float:
	return Net.now() - _listen_since if is_listening() else 0.0

func _bind_listener() -> void:
	_listen_since = Net.now()
	var base := base_port()
	for i in range(PORT_SPAN):
		var udp := PacketPeerUDP.new()
		if udp.bind(base - i, "*", 65536) == OK:
			_listener = udp
			_listen_port = base - i
			print("[lan] listening for games on UDP %d" % _listen_port)
			return
	_listener = null
	print("[lan] discovery ports %d-%d are busy: LAN games will not be listed" % [base - PORT_SPAN + 1, base])

## Discovered games, most players first (then by name).
func list() -> Array:
	var out: Array = games.values()
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a.players) != int(b.players):
			return int(a.players) > int(b.players)
		return str(a.name) < str(b.name))
	return out

func compatible(g: Dictionary) -> bool:
	return int(g.get("protocol", -1)) == Proto.PROTOCOL

## Which game a beacon is for: "" for a Hardline match (a Hardline mode),
## else that game's tag ("race" Skidline, "tilt" Tiltline, "keep" Keepline...).
static func game_kind(g: Dictionary) -> String:
	var m := str(g.get("mode", ""))
	return "" if Settings.MODES.has(m) else m

## Quick Play's pick: a compatible game of this kind (see `game_kind`)
## with a free slot, fullest first.
func best_open(kind := "") -> Dictionary:
	for g: Dictionary in list():
		if game_kind(g) != kind:
			continue
		if compatible(g) and int(g.players) < int(g.max):
			return g
	return {}

func _poll() -> void:
	if _listener == null:
		return
	var changed := false
	var n := 0
	while _listener.get_available_packet_count() > 0 and n < 64:
		n += 1
		var bytes := _listener.get_packet()
		var address := _listener.get_packet_ip()
		if bytes.size() > MAX_BEACON or address == "":
			continue
		var g := _parse(bytes.get_string_from_utf8())
		if g.is_empty() or int(g.id) == _instance:
			continue
		g.address = address
		g.seen = Net.now()
		var key := "%d:%d" % [g.id, g.port]
		var old: Dictionary = games.get(key, {})
		# The same host heard twice (broadcast and loopback copy): keep its
		# network address, which also works from other machines.
		if not old.is_empty() and str(old.address) != address and _is_loopback(address):
			g.address = old.address
		if old.is_empty():
			print("[lan] found %s's game at %s:%d (%.1fs after listening)" % [g.name, g.address, g.port, listen_age()])
		if old.is_empty() or _differs(old, g):
			changed = true
		games[key] = g
	if changed:
		games_changed.emit()

func _differs(a: Dictionary, b: Dictionary) -> bool:
	for k in ["name", "mode", "map", "players", "max", "address", "protocol"]:
		if str(a.get(k)) != str(b.get(k)):
			return true
	return false

func _is_loopback(address: String) -> bool:
	return address.begins_with("127.") or address == "::1"

## A validated beacon, or {} for anything else.
func _parse(text: String) -> Dictionary:
	var data: Variant = JSON.parse_string(text)
	if not data is Dictionary:
		return {}
	var d: Dictionary = data
	if str(d.get("game", "")) != GAME:
		return {}
	for k in ["protocol", "id", "players", "max", "port"]:
		var v: Variant = d.get(k)
		if not (v is float or v is int):
			return {}
	var port := int(d.port)
	if port <= 0 or port > 65535:
		return {}
	return {
		"id": int(d.id),
		"protocol": int(d.protocol),
		"name": _clean(str(d.get("name", "?")), 24),
		"mode": _clean(str(d.get("mode", "ffa")), 16),
		"map": _clean(str(d.get("map", "")), 32),
		"players": clampi(int(d.players), 0, 64),
		"max": clampi(int(d.max), 1, 64),
		"port": port,
	}

func _clean(text: String, max_len: int) -> String:
	var out := ""
	for c in text:
		if c.unicode_at(0) >= 32:
			out += c
	return out.substr(0, max_len)

# --- Beacon (host) -------------------------------------------------------------

func _process(delta: float) -> void:
	if _listening:
		_poll()
		_expire()
	if Net.is_host() and Net.lan_port > 0:
		_beacon_timer -= delta
		if _beacon_timer <= 0.0:
			_beacon_timer = INTERVAL
			_send_beacon()
	elif _sender != null:
		_sender.close()
		_sender = null

func _expire() -> void:
	var now := Net.now()
	var gone: Array = []
	for key: String in games:
		if now - float(games[key].seen) > EXPIRE:
			gone.append(key)
	for key: String in gone:
		games.erase(key)
	if not gone.is_empty():
		games_changed.emit()

## Set by a hosting race scene: the beacon then says mode "race" and the
## track id as its map (the menus tell races and shooter games apart by it).
var race_track := ""
## Set by a hosting Tiltline scene: mode "tilt", map "round <n>".
var tilt_round := 0
## Set by a hosting scene of another game (Keepline: "keep"): the beacon then
## says mode `game_tag` and map `game_map`.
var game_tag := ""
var game_map := ""

func beacon() -> Dictionary:
	return {
		"game": GAME,
		"protocol": Proto.PROTOCOL,
		"id": _instance,
		"name": Settings.player_name,
		"mode": game_tag if game_tag != "" else ("tilt" if tilt_round > 0 else ("race" if race_track != "" else Settings.game_mode)),
		"map": game_map if game_tag != "" else ("round %d" % tilt_round if tilt_round > 0 else (race_track if race_track != "" else Settings.map_name)),
		"players": Net.peer_ids().size() + 1,
		"max": Net.MAX_PLAYERS,
		"port": Net.lan_port,
	}

func _send_beacon() -> void:
	if _sender == null:
		_sender = PacketPeerUDP.new()
		_sender.set_broadcast_enabled(true)
		if _sender.bind(0) != OK:
			_sender = null
			return
		_targets = _broadcast_targets()
	var bytes := JSON.stringify(beacon()).to_utf8_buffer()
	var base := base_port()
	for address in _targets:
		for i in range(PORT_SPAN):
			if _sender.set_dest_address(address, base - i) == OK:
				_sender.put_packet(bytes)  # unreachable networks just fail

## The limited broadcast, loopback (other copies on this machine), and the
## /24 broadcast of each private IPv4 address (macOS sends the limited
## broadcast through one interface only).
func _broadcast_targets() -> PackedStringArray:
	var out := PackedStringArray(["255.255.255.255", "127.0.0.1"])
	for a in IP.get_local_addresses():
		var parts := a.split(".")
		if parts.size() != 4:
			continue
		var private := parts[0] == "10" or (parts[0] == "192" and parts[1] == "168") \
			or (parts[0] == "172" and int(parts[1]) >= 16 and int(parts[1]) <= 31)
		if private:
			var b := "%s.%s.%s.255" % [parts[0], parts[1], parts[2]]
			if not out.has(b):
				out.append(b)
	return out

func _exit_tree() -> void:
	if _listener != null:
		_listener.close()
	if _sender != null:
		_sender.close()
