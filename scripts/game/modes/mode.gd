class_name GameMode
extends RefCounted
## Host-side rules of a game mode: the strategy MatchServer delegates to
## (scoring, win condition, friendly fire, spawn choice, respawn loadout and
## the state clients receive). One per match server, made by `create` from
## the arena's mode id; the subclasses are ffa.gd, tdm.gd, gun.gd, koth.gd.
##
## What every mode shares lives here:
## - Kill events (Proto.KILL_EVENT, right after KILL): first blood, revenge
##   (the killer killed its last killer), shutdown (the victim was on a
##   bounty: +1 bonus frag), bounty on (the killer reached a 3-kill streak)
##   and streak milestones.
## - Bounty: a player on a 3+ streak carries Proto.FLAG_BOUNTY in snapshots
##   and every viewer receives it through fog (MatchServer._sees).
## - The leader's crown (Proto.FLAG_LEADER) where one player leads alone.
## - Mercy: after MERCY_DEATHS deaths in a row without a kill, the player
##   respawns with MERCY_ARMOR armor.
## - Smart spawns (SpawnPicker), on the mode's team spawns.
## - The mode state (Proto.MODE): on change at most every STATE_GAP, every
##   STATE_INTERVAL anyway, and in the welcome. ModeView mirrors it on every
##   peer.
## - Overtime: when time runs out with the top score shared (players, or the
##   two teams), the match plays on for up to OVERTIME seconds and the first
##   score that breaks the tie wins (sudden death; `overtime` in the state).

const IDS := ["ffa", "tdm", "gun", "koth"]

# Kill event bits (Proto.KILL_EVENT).
const EV_FIRST_BLOOD := 1
## The killer killed the player who last killed it.
const EV_REVENGE := 2
## The victim was on a bounty (BOUNTY_STREAK+): the killer got a bonus frag.
const EV_SHUTDOWN := 4
## The killer just reached BOUNTY_STREAK.
const EV_BOUNTY_ON := 8
## The killer reached one of STREAK_MILESTONES.
const EV_STREAK := 16
## The victim died MERCY_DEATHS times in a row: armor on its next spawn.
const EV_MERCY := 32

# Mode events (Proto.MODE_EVENT kinds: [kind, id, value]).
## Gun Game: player `id` reached tier `value`.
const ME_LEVEL_UP := 1
## Gun Game: player `id` fell back to tier `value` (suicide).
const ME_DEMOTED := 2
## King of the Hill: zone `id` is live now.
const ME_HILL_MOVED := 3
## Team Deathmatch: team `id` took the lead with `value` points.
const ME_LEAD := 4

const BOUNTY_STREAK := 3
const STREAK_MILESTONES := [3, 5, 8, 12]
const MERCY_DEATHS := 3
const MERCY_ARMOR := 25

# Teams (Team Deathmatch). Shades keep teammates apart: warm reds, oranges
# and pinks against blues, cyans and violets.
const NO_TEAM := 0
const RED := 1
const BLUE := 2
const TEAM_NAMES := ["", "RED", "BLUE"]
const TEAM_TINT := [Color(1, 1, 1), Color("#ff4a3a"), Color("#3a9aff")]
const TEAM_COLORS := [
	[],
	[Color("#ff4a3a"), Color("#ff9a2e"), Color("#ff6fb5"), Color("#c8324a"), Color("#ffc94a")],
	[Color("#3a8cff"), Color("#36e0e8"), Color("#9a72ff"), Color("#4a5cff"), Color("#8ad8ff")],
]

const STATE_INTERVAL := 2.0
const STATE_GAP := 0.25
## Seconds of sudden death after a tied finish (once per match).
const OVERTIME := 30.0

## Per player: kill streak, deaths in a row without a kill, last killer.
class Stat:
	var streak := 0
	var deaths_row := 0
	var last_killer := -1

var id := "ffa"
## The authority, held weakly (it owns this object: no reference cycle).
var server: MatchServer:
	get: return _server.get_ref() as MatchServer if _server != null else null
	set(value): _server = weakref(value)
var _server: WeakRef
var map: MapData
var spawns: SpawnPicker
## Player id wearing the crown (-1: nobody leads alone).
var leader := -1
## How the match ended, for logs: "score", "time", "final weapon", "overtime".
var end_reason := ""
## Sudden death after a tied finish (start_overtime).
var overtime := false
## Damage refused because attacker and victim are teammates (host summary).
var friendly_blocked := 0
var _stats := {}  # id -> Stat
var _first_blood := false
var _begun := false
var _dirty := true
var _since_state := 0.0

static func create(mode_id: String, match_server: MatchServer) -> GameMode:
	var m: GameMode
	match mode_id:
		"tdm": m = ModeTdm.new()
		"gun": m = ModeGun.new()
		"koth": m = ModeKoth.new()
		_: m = ModeFfa.new()
	m.server = match_server
	m.map = match_server.map
	m.spawns = SpawnPicker.new(match_server)
	m._setup()
	return m

static func respawn_delay_for(mode_id: String) -> float:
	match mode_id:
		"gun": return ModeGun.RESPAWN
		"koth": return ModeKoth.RESPAWN
	return MatchServer.RESPAWN_DELAY

## The colour of `shade` in a team's palette (white without a team).
static func team_color(team: int, shade: int) -> Color:
	if team <= NO_TEAM or team >= TEAM_COLORS.size():
		return Color.WHITE
	var list: Array = TEAM_COLORS[team]
	return list[posmod(shade, list.size())]

# --- Overridden by the modes ---------------------------------------------------

func _setup() -> void:
	pass

## Points needed to win (frags, team frags, hill points or gun tiers).
func score_limit() -> int:
	return Settings.frag_limit

func respawn_delay() -> float:
	return MatchServer.RESPAWN_DELAY

## RED or BLUE in team modes, NO_TEAM otherwise.
func team_of(_pid: int) -> int:
	return NO_TEAM

## A player's own score (the crown and the time-limit winner go by it).
func score(rec: MatchServer.Rec) -> int:
	return rec.kills

## Is there a crown in this mode?
func uses_crown() -> bool:
	return true

## May players take this pickup kind (MapData pickup letters)?
func allows_pickup(_kind: String) -> bool:
	return true

## May a shutdown's bonus frag count for `killer`? Not when it would carry
## the score past the limit: the match ends on the frag that reaches it
## ("first to 6" never ends on 7). Frags only win Deathmatch and Team
## Deathmatch, so the other modes always take the bonus.
func bonus_room(_killer: MatchServer.Rec) -> bool:
	return true

## Someone reached the limit: the match ends now.
func goal_reached() -> bool:
	for r: MatchServer.Rec in server.players.values():
		if score(r) >= server.frag_limit:
			return true
	return false

## The LOADOUT a respawned player gets (Gun Game hands out its tier gun).
func loadout(rec: MatchServer.Rec) -> Array:
	return [Proto.LOADOUT, rec.ammo, rec.clip, rec.grenades, -1]

## The winning player's id when the match ends (-1: nobody): the best
## score, then more frags, then fewer deaths.
func _winner() -> int:
	var best: MatchServer.Rec = null
	for r: MatchServer.Rec in server.players.values():
		if best == null or score(r) > score(best) or (score(r) == score(best) and (r.kills > best.kills \
				or (r.kills == best.kills and r.deaths < best.deaths))):
			best = r
	return best.id if best != null else -1

## Is the top score shared (two or more players on it, above zero)? Team
## modes compare the teams.
func tied_at_top() -> bool:
	var best := 0
	var count := 0
	for r: MatchServer.Rec in server.players.values():
		var s := score(r)
		if s > best:
			best = s
			count = 1
		elif s == best and s > 0:
			count += 1
	return count >= 2

## A kill was scored: `delta` is the killer's frag change (+1, +2 with a
## shutdown bonus, -1 for a suicide where killer == victim).
func _on_scored(_victim: MatchServer.Rec, _killer: MatchServer.Rec, _source: int, _delta: int) -> void:
	pass

## Every host tick while the match runs.
func _tick_mode(_delta: float, _t: float) -> void:
	pass

func _reset_mode() -> void:
	pass

## Mode-specific fields of the state clients mirror.
func _state(_d: Dictionary) -> void:
	pass

## Extra fields only the welcome carries (team rosters).
func _full(_d: Dictionary) -> void:
	pass

func _summary() -> String:
	return "frags=" + _scores(func(r: MatchServer.Rec) -> int: return r.kills)

# --- Hooks MatchServer calls ---------------------------------------------------

func on_join(rec: MatchServer.Rec) -> void:
	_stats[rec.id] = Stat.new()
	_dirty = true

func on_leave(pid: int) -> void:
	_stats.erase(pid)
	_dirty = true

## The map vote picked another map (MatchServer.change_map, before
## begin_match): the map-dependent setup (hill zones) runs again.
func map_changed() -> void:
	map = server.map
	_setup()

## A new match (on the first tick, and from MatchServer._reset_match before
## it announces the match): scores, streaks and the mode state start over,
## and the server's score limit is set.
func begin_match() -> void:
	_begun = true
	_first_blood = false
	end_reason = ""
	overtime = false
	leader = -1
	for s: Stat in _stats.values():
		s.streak = 0
		s.deaths_row = 0
		s.last_killer = -1
	spawns.clear()
	_reset_mode()
	server.frag_limit = score_limit()
	send_state()

func tick(delta: float) -> void:
	if not _begun:
		begin_match()
	var t := MatchServer.now()
	if server.phase == MatchServer.Phase.PLAYING:
		spawns.tick(delta, t)
		_tick_mode(delta, t)
	_update_leader()
	_since_state += delta
	if (_dirty and _since_state >= STATE_GAP) or _since_state >= STATE_INTERVAL:
		send_state()

## After the KILL broadcast (`killer` is the victim itself for a suicide):
## streaks, bounty, revenge and mercy go out as one KILL_EVENT, then the
## mode scores the kill.
func on_kill(victim: MatchServer.Rec, killer: MatchServer.Rec, source: int) -> void:
	var vs := _stat(victim.id)
	var ks := _stat(killer.id)
	var events := 0
	var ended := vs.streak
	var delta := -1
	if killer != victim:
		delta = 1
		if not _first_blood:
			_first_blood = true
			events |= EV_FIRST_BLOOD
		if ks.last_killer == victim.id:
			events |= EV_REVENGE
			ks.last_killer = -1
		if vs.streak >= BOUNTY_STREAK:
			events |= EV_SHUTDOWN
			if bonus_room(killer):
				killer.kills += 1
				delta += 1
		ks.streak += 1
		ks.deaths_row = 0
		if ks.streak == BOUNTY_STREAK:
			events |= EV_BOUNTY_ON
		if STREAK_MILESTONES.has(ks.streak):
			events |= EV_STREAK
		vs.last_killer = killer.id
	vs.streak = 0
	vs.deaths_row += 1
	if vs.deaths_row >= MERCY_DEATHS:
		events |= EV_MERCY
	spawns.note_fight(victim.pos)
	Net.broadcast([Proto.KILL_EVENT, victim.id, killer.id, events, ks.streak if killer != victim else 0, ended,
		killer.kills])
	_on_scored(victim, killer, source, delta)
	_dirty = true

## Just before the RESPAWN goes out (position, health and guns are fresh).
func on_respawn(rec: MatchServer.Rec) -> void:
	if _stat(rec.id).deaths_row >= MERCY_DEATHS:
		rec.armor = maxi(rec.armor, MERCY_ARMOR)

## Damage from `attacker` (a player id, or whoever set off a barrel) to
## `victim`: never from a teammate; self-damage stays.
func can_damage(attacker: int, victim: MatchServer.Rec) -> bool:
	if attacker == victim.id or not server.players.has(attacker) or enemies(attacker, victim.id):
		return true
	friendly_blocked += 1
	return false

## Different players, not on the same team.
func enemies(a: int, b: int) -> bool:
	if a == b:
		return false
	var ta := team_of(a)
	return ta == NO_TEAM or ta != team_of(b)

func spawn_point(me: MatchServer.Rec) -> Vector2:
	return spawns.pick(me, map.spawns_for(team_of(me.id)), self)

## Snapshot flags this mode adds to a player's row.
func status_flags(rec: MatchServer.Rec) -> int:
	var f := 0
	if is_bounty(rec):
		f |= Proto.FLAG_BOUNTY
	if leader >= 0 and rec.id == leader:
		f |= Proto.FLAG_LEADER
	return f

func is_bounty(rec: MatchServer.Rec) -> bool:
	return rec.alive and _stat(rec.id).streak >= BOUNTY_STREAK

## Sent to every viewer whatever the fog (MatchServer._sees).
func always_visible(rec: MatchServer.Rec) -> bool:
	return is_bounty(rec)

func streak_of(pid: int) -> int:
	return _stat(pid).streak

## The clock ran out (MatchServer.tick): a tie at the top starts sudden
## death once (true: the server adds OVERTIME seconds); otherwise the match
## ends (false).
func start_overtime() -> bool:
	if overtime or not tied_at_top():
		return false
	overtime = true
	send_state()
	print("[mode-host] %s overtime: tied at the top, %s" % [id, summary()])
	return true

## The match ends now: someone reached the limit, or in overtime the tie is
## broken.
func decided() -> bool:
	return goal_reached() or (overtime and not tied_at_top())

## MatchServer._end_match: the winner's player id (-1: nobody); the final
## state goes out before the MATCH message.
func match_winner() -> int:
	if end_reason == "":
		end_reason = "time" if server.time_left <= 0.0 else ("overtime" if overtime else "score")
	var w := _winner()
	send_state()
	print("[mode-host] %s over (%s): winner=%s %s" % [id, end_reason, _name(w), summary()])
	return w

func state() -> Dictionary:
	var d := {"mode": id, "limit": server.frag_limit, "leader": leader, "overtime": overtime}
	_state(d)
	return d

## The welcome's copy: the state plus rosters.
func full_state() -> Dictionary:
	var d := state()
	_full(d)
	return d

func send_state() -> void:
	_dirty = false
	_since_state = 0.0
	Net.broadcast([Proto.MODE, state()])

func mark_dirty() -> void:
	_dirty = true

## One line for test logs (the same layout as ModeView.summary()).
func summary() -> String:
	return "%s limit=%d leader=%s %s ff_blocked=%d spawns=%d spawns_in_sight=%d" % [id, server.frag_limit,
		_name(leader), _summary(), friendly_blocked, spawns.picks, spawns.seen_picks]

# --- Helpers -------------------------------------------------------------------

func _stat(pid: int) -> Stat:
	var s: Stat = _stats.get(pid)
	if s == null:
		s = Stat.new()
		_stats[pid] = s
	return s

func _update_leader() -> void:
	var best := -1
	var best_score := 0
	var tie := false
	if uses_crown():
		for r: MatchServer.Rec in server.players.values():
			var s := score(r)
			if s > best_score:
				best_score = s
				best = r.id
				tie = false
			elif s == best_score and s > 0:
				tie = true
	var l := -1 if tie else best
	if l != leader:
		leader = l
		_dirty = true

func _name(pid: int) -> String:
	var r: MatchServer.Rec = server.players.get(pid)
	return r.name if r != null else "-"

## "Name:value,..." sorted by name (matches ModeView's lines across peers).
func _scores(value: Callable) -> String:
	var rows: Array = []
	for r: MatchServer.Rec in server.players.values():
		rows.append("%s:%d" % [r.name, int(value.call(r))])
	rows.sort()
	return ",".join(rows)
