class_name SpawnPicker
extends RefCounted
## Smart spawns for every mode (docs/research/map_design.md item 9): among
## the spawn points a player may use (its team's in Team Deathmatch), reject
## the ones a living enemy can see (MatchServer._line_of_sight, the same
## test as the fog of war), prefer the one farthest from enemies, and
## de-weight spots where enemies stood or fought in the last DANGER_TIME
## seconds. A little noise keeps it from always picking the same corner.

const DANGER_TIME := 7.0
const SAMPLE_INTERVAL := 0.5
## Samples closer than this to a spawn count against it (linear falloff).
const DANGER_RADIUS := 560.0
## Penalty of one fresh sample right on a spawn (a fight counts more).
const DANGER_WEIGHT := 160.0
const FIGHT_WEIGHT := 2.5
const KILL_WEIGHT := 4.0
## Farther than this from the nearest enemy is no better.
const SAFE_DISTANCE := 1500.0
## Enemies farther than this do not count as seeing a spawn (the screen
## shows ~640 px either side).
const SIGHT_RANGE := 1800.0
const SEEN_PENALTY := 100000.0
## Never on top of a living player.
const CROWD_RADIUS := 80.0
const NOISE := 90.0

## The authority, held weakly (it owns this object: no reference cycle).
var server: MatchServer:
	get: return _server.get_ref() as MatchServer if _server != null else null
	set(value): _server = weakref(value)
var _server: WeakRef
## Spawns picked, and picks where every candidate was in an enemy's sight
## (test summary: should stay rare).
var picks := 0
var seen_picks := 0
var _samples: Array = []  # [time, pos, player id (-1 anyone), weight]
var _timer := 0.0

func _init(match_server: MatchServer) -> void:
	server = match_server

func clear() -> void:
	_samples.clear()

## Remembers where everyone stands (more weight just after firing).
func tick(delta: float, t: float) -> void:
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = SAMPLE_INTERVAL
	for r: MatchServer.Rec in server.players.values():
		if r.alive:
			_samples.append([t, r.pos, r.id, FIGHT_WEIGHT if t - _last_shot(r) < 1.0 else 1.0])
	while not _samples.is_empty() and t - float(_samples[0][0]) > DANGER_TIME:
		_samples.pop_front()

## A kill happened here: risky for everyone for a while.
func note_fight(pos: Vector2) -> void:
	_samples.append([MatchServer.now(), pos, -1, KILL_WEIGHT])

func pick(me: MatchServer.Rec, candidates: Array[Vector2], mode: GameMode) -> Vector2:
	if candidates.is_empty():
		return server.map.pixel_size() / 2.0
	var t := MatchServer.now()
	var enemies: Array[Vector2] = []
	var crowd: Array[Vector2] = []
	for r: MatchServer.Rec in server.players.values():
		if r == me or not r.alive:
			continue
		crowd.append(r.pos)
		if mode.enemies(me.id, r.id):
			enemies.append(r.pos)
	var best := candidates[0]
	var best_score := -INF
	var unseen := 0
	for s: Vector2 in candidates:
		var nearest := SAFE_DISTANCE
		var seen := false
		for e: Vector2 in enemies:
			var d := s.distance_to(e)
			nearest = minf(nearest, d)
			if not seen and d < SIGHT_RANGE and server._line_of_sight(e, s):
				seen = true
		var score := nearest
		for smp: Array in _samples:
			var pid: int = smp[2]
			if pid == me.id or (pid >= 0 and not mode.enemies(me.id, pid)):
				continue
			var d := s.distance_to(smp[1])
			if d >= DANGER_RADIUS:
				continue
			var fresh := 1.0 - (t - float(smp[0])) / DANGER_TIME
			score -= DANGER_WEIGHT * float(smp[3]) * maxf(0.0, fresh) * (1.0 - d / DANGER_RADIUS)
		for c: Vector2 in crowd:
			if s.distance_to(c) < CROWD_RADIUS:
				score -= SEEN_PENALTY * 0.5
		if seen:
			score -= SEEN_PENALTY
		else:
			unseen += 1
		score += randf() * NOISE
		if score > best_score:
			best_score = score
			best = s
	picks += 1
	if unseen == 0 and not enemies.is_empty():
		seen_picks += 1
	return best

static func _last_shot(r: MatchServer.Rec) -> float:
	var latest := -100.0
	for v: float in r.last_shot:
		latest = maxf(latest, v)
	return latest
