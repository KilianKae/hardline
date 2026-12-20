extends RefCounted
## Play through a friends-only Steam lobby. Packets travel over Steam
## Networking Messages, which punch through NAT and fall back to Valve's
## relays, so nobody forwards ports. The lobby owner is the host.
##
## Until the game has its own Steamworks app it runs as Valve's public test
## app 480 ("Spacewar"); lobby data `game=hardline` tells our lobbies apart.
## Needs the GodotSteam GDExtension (addons/godotsteam) and a running Steam.

signal peer_joined(id: int)
signal peer_left(id: int)
signal failed(reason: String)
## The lobby exists and friends can be invited (host only).
signal lobby_ready(lobby_id: int)

const APP_ID := 480
const LOBBY_GAME := "hardline"
const MAX_MEMBERS := 8
const CHANNEL := 0
const SEND_UNRELIABLE := 0
const SEND_RELIABLE := 8
const SEND_AUTO_RESTART := 32
const MEMBER_ENTERED := 1
const MEMBER_GONE := 2 | 4 | 8 | 16
const LOBBY_FRIENDS_ONLY := 1
const ENTER_SUCCESS := 1
const FRIEND_FLAG_IMMEDIATE := 4
const PERSONA_OFFLINE := 0

# The optional extension's singleton has no static type: naming its class
# would break the build without the extension.
var steam: Object
var local_id := 0
var host_id := 0
var lobby_id := 0
var label := "STEAM"
var is_host := false
var peers := {}
var pending_sessions := {}
## The lobby this transport asked to create or join, still on its way.
var _creating := false
var _joining := 0
## Lobbies asked for by a transport that closed before they arrived (a host
## that left within a second, an invite accepted while joining): left on
## arrival, so they neither reach the next transport nor keep us in them.
static var _stray_creates := 0
static var _stray_joins := {}

## The GodotSteam singleton, initialized once per launch; null without the
## extension, without a running Steam client, or headless.
static func api() -> Object:
	if not Engine.has_singleton("Steam") or DisplayServer.get_name() == "headless":
		return null
	var singleton := Engine.get_singleton("Steam")
	if singleton.has_meta("hardline_ready"):
		return singleton if singleton.get_meta("hardline_ready") else null
	var result: Dictionary = singleton.call("steamInitEx", APP_ID, true)
	var ready: bool = result.get("status", -1) == 0
	singleton.set_meta("hardline_ready", ready)
	if not ready:
		print("Steam unavailable: %s" % result.get("verbal", "unknown error"))
		return null
	if singleton.has_method("initRelayNetworkAccess"):
		singleton.call("initRelayNetworkAccess")
	return singleton

static func available() -> bool:
	return api() != null

## The Steam overlay is up (its invite dialog does nothing without it: games
## started outside Steam, some Macs).
static func overlay_enabled() -> bool:
	var s := api()
	return s != null and s.has_method("isOverlayEnabled") and bool(s.call("isOverlayEnabled"))

static func persona_name() -> String:
	var s := api()
	return str(s.call("getPersonaName")) if s != null else ""

func _init() -> void:
	steam = api()
	if steam == null:
		return
	local_id = steam.call("getSteamID")
	steam.connect("lobby_created", _on_lobby_created)
	steam.connect("lobby_joined", _on_lobby_joined)
	steam.connect("lobby_chat_update", _on_lobby_chat_update)
	steam.connect("network_messages_session_request", _on_session_request)
	steam.connect("network_messages_session_failed", _on_session_failed)

func host() -> Error:
	if steam == null:
		return ERR_UNAVAILABLE
	is_host = true
	host_id = local_id
	_creating = true
	steam.call("createLobby", LOBBY_FRIENDS_ONLY, MAX_MEMBERS)
	return OK

func join(lobby: int) -> Error:
	if steam == null:
		return ERR_UNAVAILABLE
	is_host = false
	_joining = lobby
	steam.call("joinLobby", lobby)
	return OK

## Opens the Steam overlay's invite dialog for this lobby.
func invite() -> void:
	if steam != null and lobby_id != 0:
		steam.call("activateGameOverlayInviteDialog", lobby_id)

## Invites one friend to this lobby (a Steam chat invite they accept in
## their overlay or friends list).
func invite_user(friend_id: int) -> bool:
	if steam == null or lobby_id == 0:
		return false
	return bool(steam.call("inviteUserToLobby", lobby_id, friend_id))

## Host: lobby data friends see before joining (the party's pick...).
func set_data(key: String, value: String) -> void:
	if steam != null and lobby_id != 0 and is_host:
		steam.call("setLobbyData", lobby_id, key, value)

## Rich presence line in friends lists ("In a party · Skidline").
func set_status(text: String) -> void:
	if steam != null:
		steam.call("setRichPresence", "status", text)

## Every Steam friend online now: [{id, name, here, lobby}], those playing
## this game (`here`) first. `lobby` is the Hardline lobby they are in, if
## any (cached lobby data only, like hosting_friends).
static func online_friends() -> Array:
	var out := []
	var s := api()
	if s == null:
		return out
	var app_id: int = s.call("getAppID")
	var count: int = s.call("getFriendCount", FRIEND_FLAG_IMMEDIATE)
	for i in range(count):
		var id: int = s.call("getFriendByIndex", i, FRIEND_FLAG_IMMEDIATE)
		if int(s.call("getFriendPersonaState", id)) == PERSONA_OFFLINE:
			continue
		var played: Dictionary = s.call("getFriendGamePlayed", id)
		var here := int(played.get("id", 0)) == app_id
		var lobby: int = played.get("lobby", 0) if here else 0
		if lobby != 0 and str(s.call("getLobbyData", lobby, "game")) != LOBBY_GAME:
			lobby = 0
		out.append({"id": id, "name": str(s.call("getFriendPersonaName", id)), "here": here, "lobby": lobby})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if bool(a.here) != bool(b.here):
			return bool(a.here)
		return str(a.name).naturalnocasecmp_to(str(b.name)) < 0)
	return out

## Online friends hosting a Hardline lobby right now:
## [{id, name, lobby, members, limit, party, pick}] (`party`: a party, not a
## plain game; `pick`: the party's picked game id). Lobbies whose data is not cached yet
## are requested; Steam's lobby_data_update then makes a refresh show them.
static func hosting_friends() -> Array:
	var found := []
	var s := api()
	if s == null:
		return found
	var app_id: int = s.call("getAppID")
	var count: int = s.call("getFriendCount", FRIEND_FLAG_IMMEDIATE)
	for i in range(count):
		var id: int = s.call("getFriendByIndex", i, FRIEND_FLAG_IMMEDIATE)
		if int(s.call("getFriendPersonaState", id)) == PERSONA_OFFLINE:
			continue
		var played: Dictionary = s.call("getFriendGamePlayed", id)
		var lobby: int = played.get("lobby", 0)
		if int(played.get("id", 0)) != app_id or lobby == 0:
			continue
		var game := str(s.call("getLobbyData", lobby, "game"))
		if game == "":
			s.call("requestLobbyData", lobby)
			continue
		if game != LOBBY_GAME:
			continue
		var members: int = s.call("getNumLobbyMembers", lobby)
		var limit: int = s.call("getLobbyMemberLimit", lobby)
		if limit > 0 and members >= limit:
			continue
		found.append({"id": id, "name": str(s.call("getFriendPersonaName", id)), "lobby": lobby,
			"members": members, "limit": limit, "party": str(s.call("getLobbyData", lobby, "party")) == "1",
			"pick": str(s.call("getLobbyData", lobby, "pick"))})
	return found

## A lobby to join from launch arguments ("+connect_lobby <id>"), which Steam
## adds when a friend's invite starts the game.
static func launch_lobby() -> int:
	var args := OS.get_cmdline_args()
	var s := api()
	if s != null and s.has_method("getLaunchCommandLine"):
		args.append_array(str(s.call("getLaunchCommandLine")).split(" ", false))
	for i in range(args.size() - 1):
		if args[i] == "+connect_lobby" and args[i + 1].is_valid_int():
			return args[i + 1].to_int()
	return 0

func _on_lobby_created(result: int, lobby: int) -> void:
	if _stray_creates > 0:
		_stray_creates -= 1
		if result == 1:
			steam.call("leaveLobby", lobby)
		return
	if not is_host or not _creating:
		return
	_creating = false
	if result != 1:
		failed.emit("Steam could not create a lobby (%d)" % result)
		return
	lobby_id = lobby
	steam.call("setLobbyData", lobby, "game", LOBBY_GAME)
	steam.call("setLobbyData", lobby, "host", steam.call("getPersonaName"))
	steam.call("setLobbyJoinable", lobby, true)
	steam.call("setRichPresence", "status", "Hosting a Hardline match")
	# "Join game" in a friend's Steam friends list starts us with this.
	steam.call("setRichPresence", "connect", "+connect_lobby %d" % lobby)
	lobby_ready.emit(lobby)

func _on_lobby_joined(lobby: int, _permissions: int, _locked: bool, response: int) -> void:
	if _stray_joins.has(lobby) and lobby != _joining:
		_stray_joins.erase(lobby)
		if response == ENTER_SUCCESS:
			steam.call("leaveLobby", lobby)
		return
	_stray_joins.erase(lobby)
	if is_host or lobby != _joining:
		return
	_joining = 0
	if response != ENTER_SUCCESS:
		failed.emit("Could not join the lobby (%d)" % response)
		return
	lobby_id = lobby
	host_id = steam.call("getLobbyOwner", lobby)
	if host_id == local_id:
		failed.emit("That lobby has no host")
		return
	peers[host_id] = true
	steam.call("setRichPresence", "status", "Playing Hardline")
	peer_joined.emit(host_id)

func _on_lobby_chat_update(lobby: int, changed_id: int, _making_change_id: int, chat_state: int) -> void:
	if lobby != lobby_id or changed_id == local_id:
		return
	if chat_state & MEMBER_ENTERED and pending_sessions.has(changed_id):
		pending_sessions.erase(changed_id)
		steam.call("acceptSessionWithUser", changed_id)
	if chat_state & MEMBER_GONE:
		pending_sessions.erase(changed_id)
		if peers.has(changed_id):
			peers.erase(changed_id)
			steam.call("closeSessionWithUser", changed_id)
			peer_left.emit(changed_id)
			if not is_host and changed_id == host_id:
				failed.emit("The host left the lobby")

func _on_session_request(remote_id: int) -> void:
	# Hosts accept lobby members; clients only their host.
	if (is_host and _in_lobby(remote_id)) or remote_id == host_id:
		steam.call("acceptSessionWithUser", remote_id)
	elif is_host:
		# A joiner's first message can beat the lobby's own update.
		pending_sessions[remote_id] = true

func _on_session_failed(_reason: int, remote_id: int, _state: int, message: String) -> void:
	steam.call("closeSessionWithUser", remote_id)
	if peers.has(remote_id):
		peers.erase(remote_id)
		peer_left.emit(remote_id)
	if not is_host and remote_id == host_id:
		failed.emit("Lost the connection to the host: %s" % message)

func _in_lobby(id: int) -> bool:
	for i in range(int(steam.call("getNumLobbyMembers", lobby_id))):
		if int(steam.call("getLobbyMemberByIndex", lobby_id, i)) == id:
			return true
	return false

func poll() -> void:
	pass

func send(id: int, data: PackedByteArray, reliable: bool) -> void:
	if steam == null:
		return
	steam.call("sendMessageToUser", id, data, (SEND_RELIABLE if reliable else SEND_UNRELIABLE) | SEND_AUTO_RESTART, CHANNEL)

func receive() -> Array:
	var packets := []
	if steam == null:
		return packets
	var messages: Array = steam.call("receiveMessagesOnChannel", CHANNEL, 256)
	for message: Dictionary in messages:
		var from: int = message.get("identity", 0)
		if is_host and not peers.has(from):
			# A lobby member's first packet opens its connection.
			if not _in_lobby(from):
				continue
			peers[from] = true
			peer_joined.emit(from)
		packets.append([from, message.get("payload", PackedByteArray())])
	return packets

func rtt(id: int) -> float:
	if steam == null or not steam.has_method("getSessionConnectionInfo"):
		return -1.0
	var reply: Variant = steam.call("getSessionConnectionInfo", id, false, true)
	if reply is Dictionary and (reply as Dictionary).has("ping"):
		return float((reply as Dictionary).ping) / 1000.0
	return -1.0

func kick(id: int) -> void:
	if steam != null:
		steam.call("closeSessionWithUser", id)
		peers.erase(id)

func close() -> void:
	if steam == null:
		return
	for id: int in peers:
		steam.call("closeSessionWithUser", id)
	peers.clear()
	if lobby_id != 0:
		steam.call("leaveLobby", lobby_id)
		lobby_id = 0
	if _creating:
		_stray_creates += 1
	if _joining != 0:
		_stray_joins[_joining] = true
	steam.call("setRichPresence", "status", "")
	steam.call("setRichPresence", "connect", "")
	steam.disconnect("lobby_created", _on_lobby_created)
	steam.disconnect("lobby_joined", _on_lobby_joined)
	steam.disconnect("lobby_chat_update", _on_lobby_chat_update)
	steam.disconnect("network_messages_session_request", _on_session_request)
	steam.disconnect("network_messages_session_failed", _on_session_failed)
	steam = null
