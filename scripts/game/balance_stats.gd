class_name BalanceStats
extends RefCounted
## Host-only balance metrics for test runs (no rules, no wire messages): fed
## by one-line hooks in MatchServer and ArsenalServer, printed once per match
## as a `[balance]` line (readable) and a `[baljson]` line (one JSON object,
## for tools that add many runs up). Numbers behind
## docs/research/balance_notes.md:
##
## - pace: match length and end reason, kills per minute per player, life
##   length, dead time, deaths within SPAWN_KILL s of a spawn;
## - weapons: kills, time to kill (first damage by the killer on that life
##   to the kill), kill distance, rounds fired, damage dealt; time each gun
##   is held, time from a spawn to the first real gun;
## - items: pickups taken per kind and how long they waited on the floor,
##   the rocket launcher (time held, kills per pickup), power-ups (kills
##   while holding one);
## - fairness: final scores, spread (first - last) and margin (first -
##   second), lead changes, mercy respawns, shutdowns; Team Deathmatch's
##   final team margin, King of the Hill's hill time (held, contested,
##   empty); bots' accuracy and stuck events.

## A death this soon after a spawn (or after GO) counts as a spawn kill (s).
const SPAWN_KILL := 2.0
## Damage older than this (s) no longer belongs to the engagement a kill ends.
const ENGAGE_GAP := 3.5
const MERCY_DEATHS := 3
const BOUNTY_STREAK := 3

class Life:
	var start := 0.0
	var armed_at := -1.0
	## attacker id -> [first damage time, last damage time]
	var hits := {}
	## First damage from an enemy this life (-1: none yet).
	var contact := -1.0
	var streak := 0
	var deaths_row := 0

var server: MatchServer
var _started := false
var _go := 0.0
var _lives := {}  # id -> Life
# Pace.
var _kills := 0
var _suicides := 0
var _life_sum := 0.0
var _life_n := 0
var _spawn_deaths := 0
var _mercy := 0
var _shutdowns := 0
var _bounties := 0
# Per weapon (index = Weapons id; GRENADE, BARREL, DASH under their names).
var _wk := {}      # source -> kills
var _wttk := {}    # source -> summed ttk
var _wdist := {}   # source -> summed distance
var _wfired := PackedInt32Array()
var _wdamage := PackedInt32Array()
var _xdamage := {}  # grenade / barrel damage on others
var _thrown := 0
var _held := PackedFloat32Array()  # seconds alive players held each gun
var _armed_sum := 0.0
var _armed_n := 0
var _unarmed_deaths := 0
var _contact_sum := 0.0
var _contact_n := 0
## Deaths with two or more enemies landing damage in the last ENGAGE_GAP s.
var _crossfire := 0
# Pickups: index -> available since (host time); per kind sums.
var _avail := {}
var _taken := {}      # kind -> count
var _wait := {}       # kind -> summed seconds on the floor before taken
var _idle := {}       # kind -> summed seconds available
var _count := {}      # kind -> pads of that kind on the map
# Power items.
var _rocket_pickups := 0
var _rocket_kills := 0
var _rocket_held := 0.0
var _power_pickups := {}  # kind name -> count
var _power_kills := 0
var _power_held := {}  # id -> true while holding (sampled)
# Fairness.
var _leader := -1
var _lead_changes := 0
var _max_lead := 0
var _hill := PackedFloat32Array([0.0, 0.0, 0.0])  # empty, contested, held
var _sample := 0.0
## Gun Game: seconds after GO when anyone first reached each tier.
var _tier_times: Array = []

func _init(match_server: MatchServer) -> void:
	server = match_server
	reset()

static func now() -> float:
	return Net.now()

func reset() -> void:
	_started = false
	_lives.clear()
	_kills = 0
	_suicides = 0
	_life_sum = 0.0
	_life_n = 0
	_spawn_deaths = 0
	_mercy = 0
	_shutdowns = 0
	_bounties = 0
	_wk.clear()
	_wttk.clear()
	_wdist.clear()
	_wfired = PackedInt32Array()
	_wfired.resize(Weapons.COUNT)
	_wdamage = PackedInt32Array()
	_wdamage.resize(Weapons.COUNT)
	_xdamage.clear()
	_thrown = 0
	_held = PackedFloat32Array()
	_held.resize(Weapons.COUNT)
	_armed_sum = 0.0
	_armed_n = 0
	_unarmed_deaths = 0
	_contact_sum = 0.0
	_contact_n = 0
	_crossfire = 0
	_avail.clear()
	_taken.clear()
	_wait.clear()
	_idle.clear()
	_count.clear()
	_rocket_pickups = 0
	_rocket_kills = 0
	_rocket_held = 0.0
	_power_pickups.clear()
	_power_kills = 0
	_power_held.clear()
	_leader = -1
	_lead_changes = 0
	_max_lead = 0
	_hill = PackedFloat32Array([0.0, 0.0, 0.0])
	_sample = 0.0
	_tier_times = [0.0]
	BotBrain.stuck_moves = 0
	BotBrain.stuck_give_ups = 0

func _life(id: int) -> Life:
	var l: Life = _lives.get(id)
	if l == null:
		l = Life.new()
		l.start = now()
		_lives[id] = l
	return l

## GO: lives, pickups and the clock count from here.
func _start() -> void:
	_started = true
	_go = now()
	var nodes: Array = server.arena.get("pickups")
	for i in range(nodes.size()):
		var kind: String = (nodes[i] as Pickup).kind
		_count[kind] = int(_count.get(kind, 0)) + 1
		_avail[i] = _go
	for r: MatchServer.Rec in server.players.values():
		var l := _life(r.id)
		l.start = _go
		l.armed_at = -1.0
		l.contact = -1.0
		l.hits.clear()

# --- Hooks ------------------------------------------------------------------------

func spawned(r: MatchServer.Rec) -> void:
	var l := _life(r.id)
	l.start = now()
	l.armed_at = -1.0
	l.contact = -1.0
	l.hits.clear()

func fired(w: int) -> void:
	if Weapons.valid_id(w):
		_wfired[w] += 1

func thrown() -> void:
	_thrown += 1

## Damage that landed (after shields and teammates).
func damaged(victim: MatchServer.Rec, attacker: int, amount: int, source: int) -> void:
	if not _started:
		return
	if attacker != victim.id:
		if Weapons.valid_id(source):
			_wdamage[source] += amount
		else:
			var key := _source_key(source)
			_xdamage[key] = int(_xdamage.get(key, 0)) + amount
	var l := _life(victim.id)
	var t := now()
	if attacker != victim.id and l.contact < 0.0:
		l.contact = t
		_contact_sum += t - maxf(l.start, _go)
		_contact_n += 1
	var h: Array = l.hits.get(attacker, [])
	if h.is_empty() or t - float(h[1]) > ENGAGE_GAP:
		l.hits[attacker] = [t, t]
	else:
		h[1] = t

func kill(victim: MatchServer.Rec, killer: MatchServer.Rec, source: int) -> void:
	if not _started:
		return
	var t := now()
	var vl := _life(victim.id)
	var length := t - maxf(vl.start, _go)
	_life_sum += length
	_life_n += 1
	if length < SPAWN_KILL:
		_spawn_deaths += 1
	if vl.armed_at < 0.0:
		_unarmed_deaths += 1
	var attackers := 0
	for a: int in vl.hits:
		if a != victim.id and t - float(vl.hits[a][1]) <= ENGAGE_GAP:
			attackers += 1
	if attackers >= 2:
		_crossfire += 1
	vl.deaths_row += 1
	if vl.deaths_row == MERCY_DEATHS:
		_mercy += 1
	var key := _source_key(source)
	if killer == null or killer == victim:
		_suicides += 1
		vl.streak = 0
		return
	_kills += 1
	var kl := _life(killer.id)
	if vl.streak >= BOUNTY_STREAK:
		_shutdowns += 1
	vl.streak = 0
	kl.streak += 1
	kl.deaths_row = 0
	if kl.streak == BOUNTY_STREAK:
		_bounties += 1
	_wk[key] = int(_wk.get(key, 0)) + 1
	var h: Array = vl.hits.get(killer.id, [])
	var ttk := t - float(h[0]) if not h.is_empty() and t - float(h[1]) <= ENGAGE_GAP else 0.0
	_wttk[key] = float(_wttk.get(key, 0.0)) + ttk
	_wdist[key] = float(_wdist.get(key, 0.0)) + killer.pos.distance_to(victim.pos)
	if source == Weapons.ROCKET:
		_rocket_kills += 1
	var a: ArsenalServer.Arms = server.arsenal.arms.get(killer.id)
	if a != null and a.power >= 0:
		_power_kills += 1

func pickup_taken(index: int, kind: String) -> void:
	if not _started:
		return
	var t := now()
	var since := float(_avail.get(index, t))
	_avail.erase(index)
	_taken[kind] = int(_taken.get(kind, 0)) + 1
	_wait[kind] = float(_wait.get(kind, 0.0)) + (t - since)
	_idle[kind] = float(_idle.get(kind, 0.0)) + (t - since)

func pickup_back(index: int) -> void:
	_avail[index] = now()

## The power weapon (slot 0) or a power-up (slot 1, `item` its kind).
func power_taken(slot: int, item: int) -> void:
	if not _started:
		return
	if slot == Powerups.SLOT_WEAPON:
		_rocket_pickups += 1
	else:
		var n := str(Powerups.DEFS[item].name)
		_power_pickups[n] = int(_power_pickups.get(n, 0)) + 1

func tick(delta: float) -> void:
	if server.phase != MatchServer.Phase.PLAYING:
		return
	if not _started:
		_start()
	var t := now()
	for r: MatchServer.Rec in server.players.values():
		if not r.alive:
			continue
		if Weapons.valid_id(r.weapon):
			_held[r.weapon] += delta
		if r.clip[Weapons.ROCKET] > 0:
			_rocket_held += delta
		var l := _life(r.id)
		if l.armed_at < 0.0 and _armed(r):
			l.armed_at = t
			_armed_sum += t - maxf(l.start, _go)
			_armed_n += 1
	_sample -= delta
	if _sample <= 0.0:
		_sample += 0.25
		_sample_scores()

func _armed(r: MatchServer.Rec) -> bool:
	for w in range(Weapons.COUNT):
		if w != Weapons.PISTOL and Weapons.owns(r.clip[w], r.ammo[w]):
			return true
	return false

func _sample_scores() -> void:
	var best := -1
	var best_s := -1000000
	var second := -1000000
	for r: MatchServer.Rec in server.players.values():
		var s := server.mode.score(r)
		if s > best_s:
			second = best_s
			best_s = s
			best = r.id
		elif s > second:
			second = s
	if server.mode.id == "tdm":
		var ts: Array = server.mode.get("team_score")
		best = 1 if int(ts[1]) > int(ts[2]) else (2 if int(ts[2]) > int(ts[1]) else -1)
		_max_lead = maxi(_max_lead, absi(int(ts[1]) - int(ts[2])))
	elif second > -1000000:
		_max_lead = maxi(_max_lead, best_s - second)
		if best_s == second:
			best = -1
	if server.mode.id == "gun":
		while _tier_times.size() <= best_s:
			_tier_times.append(snappedf(now() - _go, 0.1))
	if best >= 0 and best != _leader:
		if _leader >= 0:
			_lead_changes += 1
		_leader = best
	if server.mode.id == "koth":
		var h := int(server.mode.get("holder"))
		_hill[0 if h == ModeKoth.EMPTY else (1 if h == ModeKoth.CONTESTED else 2)] += 0.25

static func _source_key(source: int) -> String:
	return str(Weapons.def(source).short) if Weapons.valid_id(source) else Weapons.source_name(source)

# --- Report -----------------------------------------------------------------------

## The match ended (MatchServer._end_match): one readable line, one JSON line.
func match_over() -> void:
	if not _started:
		return
	var t := now()
	var dur := maxf(1.0, t - _go)
	for i: int in _avail:
		var kind: String = (server.arena.get("pickups")[i] as Pickup).kind
		_idle[kind] = float(_idle.get(kind, 0.0)) + (t - maxf(float(_avail[i]), _go))
	var n := server.players.size()
	var scores: Array = []
	var shots := 0
	var hits := 0
	for r: MatchServer.Rec in server.players.values():
		scores.append(server.mode.score(r))
		var line: MatchStats.Line = server.stats._lines.get(r.id)
		if line != null:
			shots += line.shots
			hits += line.hits
	scores.sort()
	scores.reverse()
	var weapons := {}
	for key: String in _wk:
		var k := int(_wk[key])
		weapons[key] = {"k": k, "ttk": snappedf(float(_wttk[key]) / k, 0.01), "dist": roundi(float(_wdist[key]) / k)}
	for w in range(Weapons.COUNT):
		var key := _source_key(w)
		var e: Dictionary = weapons.get(key, {"k": 0})
		e["fired"] = _wfired[w]
		e["dmg"] = _wdamage[w]
		e["held"] = snappedf(_held[w], 0.1)
		weapons[key] = e
	for key: String in _xdamage:
		var e: Dictionary = weapons.get(key, {"k": 0})
		e["dmg"] = _xdamage[key]
		if key == "GRENADE":
			e["fired"] = _thrown
		weapons[key] = e
	var pickups := {}
	for kind: String in _count:
		var taken := int(_taken.get(kind, 0))
		pickups[kind] = {"pads": _count[kind], "taken": taken,
			"wait": snappedf(float(_wait.get(kind, 0.0)) / maxf(1, taken), 0.1),
			"idle": snappedf(float(_idle.get(kind, 0.0)) / (dur * int(_count[kind])), 0.01)}
	var d := {
		"map": str(server.arena.get("map_id")), "mode": server.mode.id, "players": n,
		"skill": Settings.bot_skill, "dur": snappedf(dur, 0.1), "end": server.mode.end_reason,
		"limit": server.frag_limit, "kills": _kills, "suicides": _suicides,
		"kpm_pp": snappedf(_kills / (dur / 60.0) / maxf(1, n), 0.01),
		"life": snappedf(_life_sum / maxf(1, _life_n), 0.1), "deaths": _life_n,
		"spawn_deaths": _spawn_deaths, "unarmed_deaths": _unarmed_deaths, "crossfire": _crossfire,
		"contact": snappedf(_contact_sum / maxf(1, _contact_n), 0.1),
		"armed_after": snappedf(_armed_sum / maxf(1, _armed_n), 0.1), "armed_n": _armed_n,
		"scores": scores, "spread": int(scores[0]) - int(scores[-1]) if not scores.is_empty() else 0,
		"margin": int(scores[0]) - int(scores[1]) if scores.size() > 1 else 0,
		"lead_changes": _lead_changes, "max_lead": _max_lead,
		"mercy": _mercy, "shutdowns": _shutdowns, "bounties": _bounties,
		"accuracy": snappedf(float(hits) / maxf(1, shots), 0.01),
		"weapons": weapons, "pickups": pickups,
		"rocket": {"pickups": _rocket_pickups, "kills": _rocket_kills, "held": snappedf(_rocket_held, 0.1)},
		"powerups": _power_pickups, "power_kills": _power_kills,
		"stuck": BotBrain.stuck_give_ups, "unstick": BotBrain.stuck_moves,
	}
	# The host's own player against the rest (--self-skill comparisons).
	var me: MatchServer.Rec = server.players.get(Net.local_id)
	if me != null and n > 1:
		var ok := 0
		var od := 0
		var better := 0
		for r: MatchServer.Rec in server.players.values():
			if r != me:
				ok += r.kills
				od += r.deaths
				if server.mode.score(r) > server.mode.score(me):
					better += 1
		d["self"] = {"skill": Settings.self_skill, "k": me.kills, "d": me.deaths, "rank": better + 1,
			"others_k": snappedf(ok / float(n - 1), 0.1), "others_d": snappedf(od / float(n - 1), 0.1)}
	if server.mode.id == "tdm":
		var ts: Array = server.mode.get("team_score")
		d["teams"] = [int(ts[1]), int(ts[2])]
		d["team_margin"] = absi(int(ts[1]) - int(ts[2]))
	if server.mode.id == "koth":
		d["hill"] = {"empty": snappedf(_hill[0] / dur, 0.01), "contested": snappedf(_hill[1] / dur, 0.01),
			"held": snappedf(_hill[2] / dur, 0.01)}
	if server.mode.id == "gun":
		d["tiers"] = scores
		d["tier_times"] = _tier_times
	var by := []
	for key: String in weapons:
		if int(weapons[key].get("k", 0)) > 0:
			by.append("%s=%d" % [key, int(weapons[key].k)])
	print("[balance] %s %s %d players skill %d: %.0fs (%s) kills=%d kpm/p=%.2f life=%.1fs spawn_deaths=%d armed_after=%.1fs scores=%s lead_changes=%d stuck=%d by %s" % [
		d.map, d.mode, n, Settings.bot_skill, dur, d.end, _kills, d.kpm_pp, d.life, _spawn_deaths, d.armed_after,
		str(scores), _lead_changes, BotBrain.stuck_give_ups, " ".join(by)])
	print("[baljson] " + JSON.stringify(d))
