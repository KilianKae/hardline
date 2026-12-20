class_name SlapClock
extends RefCounted
## A client's estimate of the host's clock (`Net` has no clock sync). The
## client pings with its own time (SL_SYNC); the host answers with that time
## and its own (SL_CLOCK). Each answer is a sample: round trip = now - sent,
## offset = host time + round trip / 2 - now. The sample with the shortest
## round trip of the last few is the least skewed by queueing, so its offset
## is the estimate (eased in, so a new best never jumps the clock far).
## On the host the offset is 0 and the round trip 0.

const FAST_PINGS := 10
const FAST_EVERY := 0.2
const SLOW_EVERY := 1.0
const KEEP := 16

var offset := 0.0
var rtt := 0.0
var synced := false
var samples := 0
var _ring: Array = []  # [rtt, offset]
var _next := 0.0

## Host time for a local `Net.now()`.
func to_host(local: float) -> float:
	return local + offset

func host_now() -> float:
	return Net.now() + offset

## Called every frame on a client: the ping to send now, or [] for none.
func poll(now: float) -> Array:
	if now < _next:
		return []
	_next = now + (FAST_EVERY if samples < FAST_PINGS else SLOW_EVERY)
	return [Proto.SL_SYNC, now, rtt]

func on_answer(sent: float, host_t: float, now: float) -> void:
	var r := now - sent
	if r < 0.0 or r > 5.0:
		return
	_ring.append([r, host_t + r * 0.5 - now])
	if _ring.size() > KEEP:
		_ring.pop_front()
	samples += 1
	var best: Array = _ring[0]
	for s: Array in _ring:
		if float(s[0]) < float(best[0]):
			best = s
	rtt = float(best[0])
	var want := float(best[1])
	if not synced or absf(want - offset) > 0.25:
		offset = want
	else:
		offset = lerpf(offset, want, 0.3)
	synced = true
