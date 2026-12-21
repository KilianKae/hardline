class_name ModeTdm
extends GameMode
## Team Deathmatch: red against blue, first team to the limit (30) or the
## most team frags when the clock runs out. Humans are spread evenly over
## the teams as they join and bots fill; when the sides differ by more than
## one (someone joined or left), bots change sides, dead ones first. Each
## player gets a shade of its team colour (Proto.TEAM), friendly fire is off
## (GameMode.can_damage on the host, owners never report teammates), and
## each team spawns on its own side (MapData.spawns_for). A team's score
## moves with its players' frags (a suicide costs the team one too).

var teams := {}   # id -> RED / BLUE
var shades := {}  # id -> shade index into TEAM_COLORS[team]
var team_score := [0, 0, 0]
var win_team := NO_TEAM
var _lead := NO_TEAM
var _rebalance := false
var _order := {}  # id -> join order (the newest bot moves first)
var _joins := 0

func _setup() -> void:
	id = "tdm"

func team_of(pid: int) -> int:
	return int(teams.get(pid, NO_TEAM))

func uses_crown() -> bool:
	return false

func goal_reached() -> bool:
	return team_score[RED] >= server.frag_limit or team_score[BLUE] >= server.frag_limit

## The killing frag reaches the team score after this (_on_scored).
func bonus_room(killer: MatchServer.Rec) -> bool:
	var t := team_of(killer.id)
	return t == NO_TEAM or team_score[t] + 1 < server.frag_limit

## Overtime when the teams are level (above zero) as the clock runs out.
func tied_at_top() -> bool:
	return team_score[RED] == team_score[BLUE] and team_score[RED] > 0

func on_join(rec: MatchServer.Rec) -> void:
	super(rec)
	_joins += 1
	_order[rec.id] = _joins
	_assign(rec.id, _pick_team(rec))
	_rebalance = true

func on_leave(pid: int) -> void:
	super(pid)
	teams.erase(pid)
	shades.erase(pid)
	_order.erase(pid)
	_rebalance = true

func tick(delta: float) -> void:
	if _rebalance:
		_balance()
	super(delta)

func _reset_mode() -> void:
	team_score = [0, 0, 0]
	win_team = NO_TEAM
	_lead = NO_TEAM

func _on_scored(_victim: MatchServer.Rec, killer: MatchServer.Rec, _source: int, delta: int) -> void:
	var t := team_of(killer.id)
	if t == NO_TEAM:
		return
	team_score[t] += delta
	var lead := RED if team_score[RED] > team_score[BLUE] else (BLUE if team_score[BLUE] > team_score[RED] else NO_TEAM)
	if lead != NO_TEAM and lead != _lead:
		_lead = lead
		Net.broadcast([Proto.MODE_EVENT, ME_LEAD, lead, team_score[lead]])

func _winner() -> int:
	win_team = RED if team_score[RED] > team_score[BLUE] else (BLUE if team_score[BLUE] > team_score[RED] else NO_TEAM)
	var best: MatchServer.Rec = null
	for r: MatchServer.Rec in server.players.values():
		if team_of(r.id) == win_team and (best == null or r.kills > best.kills):
			best = r
	return best.id if best != null and win_team != NO_TEAM else -1

func _state(d: Dictionary) -> void:
	d["team_score"] = [team_score[RED], team_score[BLUE]]
	d["win_team"] = win_team

func _full(d: Dictionary) -> void:
	var roster := {}
	for pid: int in teams:
		roster[pid] = [teams[pid], shades.get(pid, 0)]
	d["teams"] = roster

func _summary() -> String:
	return "red=%d blue=%d teams=%s frags=%s" % [team_score[RED], team_score[BLUE],
		_scores(func(r: MatchServer.Rec) -> int: return team_of(r.id)),
		_scores(func(r: MatchServer.Rec) -> int: return r.kills)]

# --- Teams ---------------------------------------------------------------------

## Humans: the side with fewer humans; then the smaller side; then the
## trailing one.
func _pick_team(rec: MatchServer.Rec) -> int:
	var total := [0, 0, 0]
	var humans := [0, 0, 0]
	for r: MatchServer.Rec in server.players.values():
		var t := team_of(r.id)
		if r == rec or t == NO_TEAM:
			continue
		total[t] += 1
		if not r.bot:
			humans[t] += 1
	if not rec.bot and humans[RED] != humans[BLUE]:
		return RED if humans[RED] < humans[BLUE] else BLUE
	if total[RED] != total[BLUE]:
		return RED if total[RED] < total[BLUE] else BLUE
	return RED if team_score[RED] <= team_score[BLUE] else BLUE

func _assign(pid: int, team: int) -> void:
	teams[pid] = team
	shades[pid] = _free_shade(team, pid)
	Net.broadcast([Proto.TEAM, pid, team, shades[pid]])
	_dirty = true

func _free_shade(team: int, pid: int) -> int:
	var used := {}
	for other: int in teams:
		if other != pid and teams[other] == team:
			used[int(shades.get(other, -1))] = true
	var count: int = (TEAM_COLORS[team] as Array).size()
	for i in range(count):
		if not used.has(i):
			return i
	return pid % count

## Moves bots from the bigger side until the sides differ by one at most.
func _balance() -> void:
	_rebalance = false
	for _i in range(Net.MAX_PLAYERS):
		var total := [0, 0, 0]
		for r: MatchServer.Rec in server.players.values():
			total[team_of(r.id)] += 1
		var big := RED if total[RED] > total[BLUE] else BLUE
		var small := BLUE if big == RED else RED
		if total[big] - total[small] <= 1:
			return
		var pick: MatchServer.Rec = null
		for r: MatchServer.Rec in server.players.values():
			if not r.bot or team_of(r.id) != big:
				continue
			if pick == null or (pick.alive and not r.alive) \
					or (pick.alive == r.alive and int(_order.get(r.id, 0)) > int(_order.get(pick.id, 0))):
				pick = r
		if pick == null:
			return
		_assign(pick.id, small)
		print("[mode-host] %s moves to %s to balance the teams" % [pick.name, TEAM_NAMES[small]])
