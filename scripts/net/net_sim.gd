extends RefCounted
## Wraps a transport and delays/drops outgoing packets, to try an internet
## link on one machine: `-- --net-sim=120,30,2` (round trip ms, jitter ms,
## loss %). Each side delays its own sends by half the round trip. Reliable
## packets are never dropped and keep their order.

signal peer_joined(id: int)
signal peer_left(id: int)
signal failed(reason: String)
signal lobby_ready(lobby_id: int)

var inner: RefCounted
var one_way := 0.0
var jitter := 0.0
var loss := 0.0
var _queue: Array = []  # [due_time, id, bytes, reliable]
var _last_reliable_due := 0.0
var _rng := RandomNumberGenerator.new()

var local_id: int:
	get: return inner.get("local_id")
var host_id: int:
	get: return inner.get("host_id")
var label: String:
	get: return str(inner.get("label")) + " (sim)"

func _init(wrapped: RefCounted, rtt_ms: float, jitter_ms: float, loss_pct: float) -> void:
	inner = wrapped
	one_way = rtt_ms / 2000.0
	jitter = jitter_ms / 1000.0
	loss = loss_pct / 100.0
	inner.connect("peer_joined", func(id: int) -> void: peer_joined.emit(id))
	inner.connect("peer_left", func(id: int) -> void: peer_left.emit(id))
	inner.connect("failed", func(reason: String) -> void: failed.emit(reason))
	if inner.has_signal("lobby_ready"):
		inner.connect("lobby_ready", func(lobby: int) -> void: lobby_ready.emit(lobby))

static func _now() -> float:
	return Time.get_ticks_usec() / 1000000.0

func send(id: int, data: PackedByteArray, reliable: bool) -> void:
	if not reliable and _rng.randf() < loss:
		return
	var due := _now() + maxf(0.0, one_way + _rng.randf_range(-jitter, jitter))
	if reliable:
		due = maxf(due, _last_reliable_due)
		_last_reliable_due = due
	_queue.append([due, id, data, reliable])

func poll() -> void:
	var now := _now()
	var keep: Array = []
	for item: Array in _queue:
		if item[0] <= now:
			inner.call("send", item[1], item[2], item[3])
		else:
			keep.append(item)
	_queue = keep
	inner.call("poll")

func receive() -> Array:
	return inner.call("receive")

func rtt(id: int) -> float:
	var base: float = inner.call("rtt", id)
	return base + one_way * 2.0 if base >= 0.0 else base

func kick(id: int) -> void:
	inner.call("kick", id)

func invite() -> void:
	if inner.has_method("invite"):
		inner.call("invite")

func close() -> void:
	for item: Array in _queue:
		if item[3]:
			inner.call("send", item[1], item[2], true)
	_queue.clear()
	inner.call("close")
