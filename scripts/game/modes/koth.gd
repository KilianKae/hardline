class_name ModeKoth
extends GameMode
## King of the Hill: one hill zone (MapData.hills) is live at a time and
## moves every MOVE_EVERY seconds to a different zone, shown PREVIEW seconds
## ahead. A player alone in the live zone scores a point a second; with two
## or more inside it is contested and nobody scores. First to the limit
## (40) or the most points when the clock runs out (5:00). Kills only
## clear the hill.

const MOVE_EVERY := 45.0
## Shorter than the other modes' 3 s: back on the way to the hill sooner,
## so it is less often empty and more often contested.
const RESPAWN := 2.0
const PREVIEW := 10.0
const SCORE_TICK := 1.0
## `holder` values besides a player id.
const EMPTY := -1
const CONTESTED := -2

var zones: Array = []  # {rect: Rect2, center: Vector2}
var hill := 0
var next_hill := -1
var move_at := 0.0
var points := {}  # id -> points
var holder := EMPTY
var _score_timer := SCORE_TICK

## The map's hill zones, or one in the middle for a map without any (every
## peer computes the same list from the same map file).
static func zones_for(m: MapData) -> Array:
	var out: Array = []
	for h: Dictionary in m.hills:
		out.append({"rect": h.rect, "center": h.center})
	if out.is_empty():
		var c := m.pixel_size() / 2.0
		out.append({"rect": Rect2(c - Vector2(96, 96), Vector2(192, 192)), "center": c})
	return out

func _setup() -> void:
	id = "koth"
	zones = zones_for(map)

func score(rec: MatchServer.Rec) -> int:
	return int(points.get(rec.id, 0))

func respawn_delay() -> float:
	return RESPAWN

func on_leave(pid: int) -> void:
	super(pid)
	points.erase(pid)

func in_hill(pos: Vector2) -> bool:
	return hill >= 0 and hill < zones.size() and (zones[hill].rect as Rect2).has_point(pos)

func _reset_mode() -> void:
	points.clear()
	holder = EMPTY
	hill = randi() % zones.size()
	next_hill = -1
	move_at = MatchServer.now() + MOVE_EVERY
	_score_timer = SCORE_TICK

func _tick_mode(delta: float, t: float) -> void:
	if next_hill < 0 and t >= move_at - PREVIEW:
		next_hill = _pick_next()
		_dirty = true
	if t >= move_at:
		hill = next_hill if next_hill >= 0 else _pick_next()
		next_hill = -1
		move_at = t + MOVE_EVERY
		holder = EMPTY
		_score_timer = SCORE_TICK
		Net.broadcast([Proto.MODE_EVENT, ME_HILL_MOVED, hill, 0])
		_dirty = true
	_score_timer -= delta
	if _score_timer <= 0.0:
		_score_timer += SCORE_TICK
		_score_hill()

## A different zone at random.
func _pick_next() -> int:
	if zones.size() < 2:
		return hill
	var choice := randi() % (zones.size() - 1)
	return choice + 1 if choice >= hill else choice

func _score_hill() -> void:
	var inside: Array[MatchServer.Rec] = []
	for r: MatchServer.Rec in server.players.values():
		if r.alive and in_hill(r.pos):
			inside.append(r)
	var h := EMPTY if inside.is_empty() else (inside[0].id if inside.size() == 1 else CONTESTED)
	if h >= 0:
		points[h] = score(inside[0]) + 1
		_dirty = true
	if h != holder:
		holder = h
		_dirty = true

func _state(d: Dictionary) -> void:
	d["hill"] = hill
	d["next"] = next_hill
	d["move_in"] = maxf(0.0, move_at - MatchServer.now())
	d["points"] = points.duplicate()
	d["holder"] = holder

func _summary() -> String:
	return "hill=%d points=%s frags=%s" % [hill, _scores(score), _scores(func(r: MatchServer.Rec) -> int: return r.kills)]
