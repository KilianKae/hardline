class_name MatchStats
extends RefCounted
## Host-only numbers behind the end-of-match awards, fed by one-line hooks in
## MatchServer (_on_shot, apply_damage, _kill, damage_prop, _respawn). At the
## end it ranks the players and gives every one of them an award card
## (docs/research/arcade_design.md, Social: everyone gets a moment), sent to
## all peers in a RESULTS message.
##
## Awards go out in AWARDS order; each one goes to the best eligible player
## who has no card yet, so a player who tops several categories leaves the
## rest to the runners-up. Whoever is left gets "Tried".

enum Award { MVP, SHARPSHOOTER, DEMOLITION, BOUNTY, REVENGE, SURVIVOR, CRATES, FEARLESS, PACIFIST, TRIED }

## Per award: title, sprite, a short blurb (for the card).
const INFO := {
	Award.MVP: ["MVP", "award_mvp", "Top of the board"],
	Award.SHARPSHOOTER: ["Sharpshooter", "award_sharpshooter", "Best accuracy"],
	Award.DEMOLITION: ["Demolition", "award_demolition", "Most explosive kills"],
	Award.BOUNTY: ["Bounty Hunter", "award_bounty", "Most shutdowns"],
	Award.REVENGE: ["Revenge", "award_revenge", "Paid back their killer"],
	Award.SURVIVOR: ["Survivor", "award_survivor", "Longest life"],
	Award.CRATES: ["Crate Smasher", "award_crates", "Most props destroyed"],
	Award.FEARLESS: ["Fearless", "award_fearless", "Most deaths"],
	Award.PACIFIST: ["Pacifist", "award_pacifist", "Fewest shots fired"],
	Award.TRIED: ["Tried", "award_tried", "And that's what counts"],
}
## Kill sources that count as explosive: grenade, barrel, and the launcher (5)
## and rocket (6) weapon ids fixed in DESIGN.md.
const EXPLOSIVE := [Weapons.GRENADE, Weapons.BARREL, Weapons.LAUNCHER, Weapons.ROCKET]
## Sharpshooter needs this many shots fired.
const SHARP_MIN_SHOTS := 8
## Killing a player on this many kills in a row is a shutdown.
const BOUNTY_STREAK := 3
## Survivor needs a life at least this long (s).
const SURVIVOR_MIN := 10.0
## Pacifist only for players who fired at most this many shots.
const PACIFIST_MAX := 20

class Line:
	var shots := 0
	var hits := 0
	var explosive := 0
	var shutdowns := 0
	var revenge := 0
	var props := 0
	var streak := 0
	## Who killed this player last (-1: nobody, or already paid back).
	var last_killer := -1
	var life_start := -1.0
	var longest := 0.0
	## The last round of this player that landed (shot ids count up).
	var last_landed := -1

var _lines := {}  # id -> Line
## When the current match's GO came (lives are counted from there).
var _go_time := 0.0
## [killer_id, victim_id] since the flow last looked (bots' "GG" emotes).
var kill_log: Array = []

static func now() -> float:
	return Net.now()

## A fresh match: every number back to zero.
func reset() -> void:
	_lines.clear()
	kill_log.clear()
	_go_time = now()

## A player left: its numbers go (a bot taking its id starts clean).
func forget(id: int) -> void:
	_lines.erase(id)
	for l: Line in _lines.values():
		if l.last_killer == id:
			l.last_killer = -1

## The countdown is over: lives count from now.
func start_clock() -> void:
	_go_time = now()

func _line(id: int) -> Line:
	var l: Line = _lines.get(id)
	if l == null:
		l = Line.new()
		_lines[id] = l
	return l

## A validated shot (a shotgun blast counts once).
func fired(id: int) -> void:
	_line(id).shots += 1

## A confirmed bullet hit on an enemy (ArsenalServer.on_hit): every pellet
## of a shotgun round reports, the round counts once.
func landed(attacker: int, shot_id: int) -> void:
	var l := _line(attacker)
	if shot_id != l.last_landed:
		l.last_landed = shot_id
		l.hits += 1

func spawned(id: int) -> void:
	_line(id).life_start = now()

func kill(victim: int, killer: int, source: int) -> void:
	var v := _line(victim)
	_end_life(v)
	if killer >= 0 and killer != victim:
		var k := _line(killer)
		if v.streak >= BOUNTY_STREAK:
			k.shutdowns += 1
		if k.last_killer == victim:
			k.revenge += 1
			k.last_killer = -1
		if source in EXPLOSIVE:
			k.explosive += 1
		k.streak += 1
		v.last_killer = killer
		kill_log.append([killer, victim])
	v.streak = 0

func prop_broken(attacker: int) -> void:
	if attacker > 0:
		_line(attacker).props += 1

func _end_life(l: Line) -> void:
	if l.life_start >= 0.0:
		l.longest = maxf(l.longest, now() - maxf(l.life_start, _go_time))
	l.life_start = -1.0

## Longest life so far, the current one included.
func _longest(l: Line) -> float:
	var best := l.longest
	if l.life_start >= 0.0:
		best = maxf(best, now() - maxf(l.life_start, _go_time))
	return best

# --- Results -------------------------------------------------------------------

## Players (MatchServer.Rec) best first: score (frags), then fewer deaths.
static func ranking(players: Dictionary, mode: GameMode, winner: int) -> Array:
	var list: Array = players.values()
	var win_team := mode.team_of(winner) if winner >= 0 else GameMode.NO_TEAM
	list.sort_custom(func(a: MatchServer.Rec, b: MatchServer.Rec) -> bool:
		if (a.id == winner) != (b.id == winner):
			return a.id == winner
		var wa := win_team != GameMode.NO_TEAM and mode.team_of(a.id) == win_team
		var wb := win_team != GameMode.NO_TEAM and mode.team_of(b.id) == win_team
		if wa != wb:
			return wa
		if mode.score(a) != mode.score(b):
			return mode.score(a) > mode.score(b)
		if a.kills != b.kills:
			return a.kills > b.kills
		if a.deaths != b.deaths:
			return a.deaths < b.deaths
		return a.id < b.id)
	return list

## The RESULTS rows, in final order (the winner, its team, then the mode's
## score, frags, fewer deaths): [id, name, color, hat, bot, kills, deaths,
## award, value, team, score]. `color` is the palette index, or the team
## shade when `team` is RED / BLUE; `score` the mode's (frags, gun tier,
## hill points); `value` the award's number (frags, accuracy 0..1, kills,
## seconds, props, deaths or shots).
func results_rows(players: Dictionary, mode: GameMode, winner: int) -> Array:
	var ranked := ranking(players, mode, winner)
	var given := {}  # id -> [award, value]
	for award: int in Award.values():
		if award == Award.TRIED:
			continue
		var best: MatchServer.Rec = null
		var best_value := 0.0
		for r: MatchServer.Rec in ranked:
			if given.has(r.id):
				continue
			var v := _value(award, r)
			if not _eligible(award, r, v):
				continue
			if best == null or _better(award, v, best_value):
				best = r
				best_value = v
		if best != null:
			given[best.id] = [award, best_value]
	var rows := []
	for r: MatchServer.Rec in ranked:
		var a: Array = given.get(r.id, [Award.TRIED, float(r.kills)])
		var team := mode.team_of(r.id)
		var color := r.color
		if team != GameMode.NO_TEAM:
			var shades: Variant = mode.get("shades")
			color = int((shades as Dictionary).get(r.id, 0)) if shades is Dictionary else 0
		rows.append([r.id, r.name, color, r.hat, r.bot, r.kills, r.deaths, int(a[0]), float(a[1]), team, mode.score(r)])
	return rows

func _value(award: int, r: MatchServer.Rec) -> float:
	var l := _line(r.id)
	match award:
		Award.MVP: return float(r.kills)
		Award.SHARPSHOOTER: return minf(1.0, float(l.hits) / maxf(1.0, float(l.shots)))
		Award.DEMOLITION: return float(l.explosive)
		Award.BOUNTY: return float(l.shutdowns)
		Award.REVENGE: return float(l.revenge)
		Award.SURVIVOR: return _longest(l)
		Award.CRATES: return float(l.props)
		Award.FEARLESS: return float(r.deaths)
		Award.PACIFIST: return float(l.shots)
	return 0.0

func _eligible(award: int, r: MatchServer.Rec, v: float) -> bool:
	match award:
		Award.MVP: return r.kills > 0
		Award.SHARPSHOOTER: return _line(r.id).shots >= SHARP_MIN_SHOTS and v > 0.0
		Award.SURVIVOR: return v >= SURVIVOR_MIN
		Award.PACIFIST: return v <= PACIFIST_MAX
	return v >= 1.0

## Higher wins, except Pacifist (fewest shots). Ties keep the better-ranked.
static func _better(award: int, v: float, best: float) -> bool:
	if award == Award.PACIFIST:
		return v < best
	return v > best

# --- Presentation (every peer) ------------------------------------------------

static func title(award: int) -> String:
	return str(INFO.get(award, INFO[Award.TRIED])[0])

static func sprite(award: int) -> String:
	return str(INFO.get(award, INFO[Award.TRIED])[1])

static func blurb(award: int) -> String:
	return str(INFO.get(award, INFO[Award.TRIED])[2])

## The card's stat line for an award value.
static func stat_text(award: int, value: float) -> String:
	var n := roundi(value)
	match award:
		Award.MVP: return "%d frag%s" % [n, "" if n == 1 else "s"]
		Award.SHARPSHOOTER: return "%d%% accuracy" % roundi(value * 100.0)
		Award.DEMOLITION: return "%d explosive kill%s" % [n, "" if n == 1 else "s"]
		Award.BOUNTY: return "%d shutdown%s" % [n, "" if n == 1 else "s"]
		Award.REVENGE: return "%d payback%s" % [n, "" if n == 1 else "s"]
		Award.SURVIVOR: return "%d:%02d alive" % [n / 60, n % 60]
		Award.CRATES: return "%d prop%s smashed" % [n, "" if n == 1 else "s"]
		Award.FEARLESS: return "%d death%s" % [n, "" if n == 1 else "s"]
		Award.PACIFIST: return "only %d shot%s" % [n, "" if n == 1 else "s"] if n > 0 else "not a single shot"
	return "%d frag%s · respect" % [n, "" if n == 1 else "s"]
