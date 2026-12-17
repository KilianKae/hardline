extends RefCounted
## Direct-IP play over ENet (LAN or port-forwarded). The host is peer 1;
## clients only ever talk to the host. Same interface as transport_steam.gd,
## so the session layer never knows which one it drives.

signal peer_joined(id: int)
signal peer_left(id: int)
signal failed(reason: String)

## Seven clients play; the spare slots let a full host answer a few more
## with "The match is full" (Net refuses them) instead of ENet's silence.
const MAX_CLIENTS := 10
## Channels: ordered reliable gameplay events, unreliable state.
const RELIABLE_CHANNEL := 0
const STATE_CHANNEL := 1

var peer := ENetMultiplayerPeer.new()
var local_id := 0
var host_id := 1
var label := "LAN"
var closed := false
var _peers := {}

func host(port: int) -> Error:
	var error := peer.create_server(port, MAX_CLIENTS, 2)
	if error != OK:
		return error
	local_id = 1
	_connect_signals()
	return OK

func join(address: String, port: int) -> Error:
	var error := peer.create_client(address, port, 2)
	if error != OK:
		return error
	_connect_signals()
	return OK

func _connect_signals() -> void:
	peer.peer_connected.connect(_on_peer_connected)
	peer.peer_disconnected.connect(_on_peer_disconnected)

func _on_peer_connected(id: int) -> void:
	local_id = peer.get_unique_id()
	_peers[id] = true
	# ENet's throttle silently drops unreliable packets as RTT rises; our
	# state rates are fixed and small, so keep it at full scale.
	var packet_peer := peer.get_peer(id)
	if packet_peer != null:
		packet_peer.throttle_configure(5000, 2, 0)
	peer_joined.emit(id)

func _on_peer_disconnected(id: int) -> void:
	_peers.erase(id)
	peer_left.emit(id)

func poll() -> void:
	if closed:
		return
	peer.poll()
	if peer.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED:
		closed = true
		failed.emit("Could not reach the host" if local_id == 0 else "Connection closed")

func send(id: int, data: PackedByteArray, reliable: bool) -> void:
	if closed or not _peers.has(id) or peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return
	var packet_peer := peer.get_peer(id)
	if packet_peer == null or packet_peer.get_state() != ENetPacketPeer.STATE_CONNECTED:
		return  # disconnecting: its peer_disconnected is on the way
	peer.set_target_peer(id)
	peer.transfer_mode = MultiplayerPeer.TRANSFER_MODE_RELIABLE if reliable else MultiplayerPeer.TRANSFER_MODE_UNRELIABLE
	peer.transfer_channel = RELIABLE_CHANNEL if reliable else STATE_CHANNEL
	peer.put_packet(data)

## Pending packets as [sender, bytes] pairs.
func receive() -> Array:
	var packets := []
	while not closed and peer.get_available_packet_count() > 0:
		var from := peer.get_packet_peer()
		packets.append([from, peer.get_packet()])
	return packets

## Round trip to `id` in seconds, or -1.
func rtt(id: int) -> float:
	if closed or peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return -1.0
	if not _peers.has(id):
		return -1.0
	var packet_peer := peer.get_peer(id)
	if packet_peer == null or not packet_peer.is_active():
		return -1.0
	return packet_peer.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME) / 1000.0

func kick(id: int) -> void:
	if not closed and _peers.has(id) and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		peer.disconnect_peer(id)

func close() -> void:
	if closed:
		return
	closed = true
	# Flush queued packets (a goodbye) before tearing the host down.
	peer.poll()
	peer.close()
