class_name MatchFlow
extends RefCounted
## Host-only: the loop around matches (docs/research/arcade_design.md, Match
## structure). Owned by MatchServer, which keeps `phase`:
##
##   PLAYING -> (slow motion) ENDED/results 12 s -> VOTE 10 s -> COUNTDOWN 3 s -> PLAYING
##
## Every change goes out as FLOW [phase, seconds]. At the end of a match it
## sends the ranking and an award for every player (RESULTS, MatchStats); the
## vote offers three maps that support the mode and fit the player count,
## plus Random (VOTES, live tallies); when the vote closes the world is
## rebuilt in place on every peer (MatchServer.change_map, MAP) and the next
## match counts down 3-2-1 (players move, nobody fires until GO).
## It also relays emotes (EMOTE -> EMOTED to whoever can see the player) and
## lets the bots vote and say GG now and then.

const RESULTS_TIME := 12.0
const VOTE_TIME := 10.0
const COUNTDOWN_TIME := 3.0
## The very first match counts down the same way.
const FIRST_COUNTDOWN := 3.0
## Once everyone has voted the vote closes after this pause (but never
## before VOTE_MIN), so the final tally can be seen.
const VOTE_SETTLE := 1.5
const VOTE_MIN := 4.0
const VOTE_MAPS := 3
## Live tallies go out at most this often (a flood of vote changes is
## coalesced, the latest tally wins).
const VOTES_GAP := 0.1
## The vote option that picks a map for you.
const RANDOM := "random"
const EMOTES := 4
## Emote ids (sprites emote_<n>, sounds emote_<n>).
const EMOTE_HEY := 1
const EMOTE_GG := 2
const EMOTE_LOVE := 3
const EMOTE_LOL := 4
const EMOTE_COOLDOWN := 2.5
## Network jitter: a client's cooldown may look this much shorter here.
const EMOTE_SLACK := 0.4
## Bots: chance of an emote after one of their kills, and at the results.
const BOT_KILL_EMOTE := 0.18
const BOT_RESULTS_EMOTE := 0.55

var server: MatchServer
## Seconds left in the current results/vote/countdown phase (real time:
## the match-end slow motion does not stretch it).
var phase_left: float:
	get:
		return maxf(0.0, _ends - Net.now())
## The last RESULTS (rows, MatchStats.results_rows) and winner.
var results: Array = []
var winner := -1
## Vote: map ids and RANDOM last; player id -> option index.
var options := PackedStringArray()
var votes := {}
var _ends := 0.0  # Net.now() when the phase ends
var _vote_opened := 0.0
var _bot_votes := {}  # bot id -> Net.now() when it votes
var _bot_emotes: Array = []  # [Net.now() when, id, emote]
var _last_emote := {}  # id -> Net.now()
var _votes_dirty := false
var _votes_sent := -10.0
var _rng := RandomNumberGenerator.new()

func _init(match_server: MatchServer) -> void:
	server = match_server
	_rng.randomize()

static func phase_name(p: int) -> String:
	match p:
		MatchServer.Phase.PLAYING: return "PLAYING"
		MatchServer.Phase.ENDED: return "RESULTS"
		MatchServer.Phase.VOTE: return "VOTE"
		MatchServer.Phase.COUNTDOWN: return "COUNTDOWN"
	return "?"

## The host just opened the arena: the first match counts down too.
func start() -> void:
	server.stats.reset()
	_set_phase(MatchServer.Phase.COUNTDOWN, FIRST_COUNTDOWN)

func _set_phase(p: MatchServer.Phase, left: float) -> void:
	server.phase = p
	_ends = Net.now() + left
	Net.broadcast([Proto.FLOW, p, left])
	print("[flow] %s %.0fs at %.1fs (map %s)" % [phase_name(p), left, Time.get_ticks_msec() / 1000.0, server.arena.get("map_id")])

## What a late joiner needs to show the current phase.
func welcome_state() -> Dictionary:
	return {"left": phase_left, "winner": winner, "results": results, "options": options, "votes": _flat_votes()}

func handle(from: int, msg: Array) -> void:
	match int(msg[0]):
		Proto.VOTE: _on_vote(from, int(msg[1]))
		Proto.EMOTE: _on_emote(from, int(msg[1]))

# --- Phases ------------------------------------------------------------------

## MatchServer._end_match: awards for everyone, then the results screen.
func match_over() -> void:
	winner = server.winner
	results = server.stats.results_rows(server.players, server.mode, winner)
	Net.broadcast([Proto.RESULTS, winner, results])
	_set_phase(MatchServer.Phase.ENDED, RESULTS_TIME)
	var lines := []
	for row: Array in results:
		lines.append("%s=%s(%s)" % [row[1], MatchStats.title(int(row[7])), MatchStats.stat_text(int(row[7]), float(row[8]))])
	print("[flow] awards: %s" % ", ".join(lines))
	for r: MatchServer.Rec in server.players.values():
		if r.bot and _rng.randf() < BOT_RESULTS_EMOTE:
			_bot_emotes.append([Net.now() + _rng.randf_range(2.0, 9.0), r.id, EMOTE_GG if _rng.randf() < 0.7 else EMOTE_LOVE])

func tick(_delta: float) -> void:
	_tick_bot_emotes()
	_flush_votes()
	if server.phase == MatchServer.Phase.PLAYING:
		return
	var over := Net.now() >= _ends
	match server.phase:
		MatchServer.Phase.ENDED:
			if over:
				_open_vote()
		MatchServer.Phase.VOTE:
			_tick_bot_votes()
			if over:
				_close_vote()
		MatchServer.Phase.COUNTDOWN:
			if over:
				server.stats.start_clock()
				_set_phase(MatchServer.Phase.PLAYING, 0.0)

# --- Map vote ------------------------------------------------------------------

func _open_vote() -> void:
	options = _pick_options()
	votes.clear()
	_bot_votes.clear()
	for r: MatchServer.Rec in server.players.values():
		if r.bot:
			_bot_votes[r.id] = Net.now() + _rng.randf_range(0.8, 3.5)
	_send_votes()
	_set_phase(MatchServer.Phase.VOTE, VOTE_TIME)
	_vote_opened = Net.now()
	print("[flow] vote options: %s" % ", ".join(options))

## Three maps that support the mode and fit the player count (others than
## the current one first), then any other of the mode; RANDOM last.
func _pick_options() -> PackedStringArray:
	var tiers := _map_tiers()
	var out := PackedStringArray()
	for tier: Array in tiers:
		_shuffle(tier)
		for id: String in tier:
			if out.size() < VOTE_MAPS:
				out.append(id)
	out.append(RANDOM)
	return out

## Maps whose `modes` include the current mode, in three tiers: fitting
## the player count (not the current map), the current map if it fits, the
## rest of the mode's maps. Maps without the mode are never offered.
func _map_tiers() -> Array:
	var mode := str(server.arena.get("mode"))
	var count := server.players.size()
	var current := str(server.arena.get("map_id"))
	var tiers := [[], [], []]
	for m: Dictionary in MapData.list_maps():
		var id := str(m.id)
		if not (m.modes as PackedStringArray).has(mode):
			continue
		var fits := count >= int(m.min_players) and count <= int(m.max_players)
		var tier := 0 if fits and id != current else (1 if fits else 2)
		(tiers[tier] as Array).append(id)
	return tiers

## What "Random" picks: a fitting map, another one than now if possible.
func _random_map() -> String:
	for tier: Array in _map_tiers():
		if not tier.is_empty():
			return tier[_rng.randi_range(0, tier.size() - 1)]
	return str(server.arena.get("map_id"))

func _shuffle(a: Array) -> void:
	for i in range(a.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var tmp: Variant = a[i]
		a[i] = a[j]
		a[j] = tmp

func _on_vote(from: int, option: int) -> void:
	if server.phase != MatchServer.Phase.VOTE or not server.players.has(from):
		return
	if option < 0 or option >= options.size() or int(votes.get(from, -1)) == option:
		return
	votes[from] = option
	_votes_dirty = true
	# Everyone has voted: close soon (the tally stays up a moment).
	if _all_voted():
		var settle := maxf(Net.now() + VOTE_SETTLE, _vote_opened + VOTE_MIN)
		if settle < _ends:
			_ends = settle
			Net.broadcast([Proto.FLOW, server.phase, phase_left])

## A player left (MatchServer._forget): its vote, pending bot vote and
## emote cooldown go, so a bot taking the id votes for itself.
func forget(id: int) -> void:
	if votes.erase(id):
		_votes_dirty = true
	_bot_votes.erase(id)
	_last_emote.erase(id)

## A player joined (MatchServer._add): a bot seated during the vote votes too.
func joined(rec: MatchServer.Rec) -> void:
	if rec.bot and server.phase == MatchServer.Phase.VOTE:
		_bot_votes[rec.id] = Net.now() + _rng.randf_range(0.8, 2.5)

## Has everyone who can vote voted? An unattended host's own player (headless
## and not AI-driven: nobody sees the vote) is not waited for.
func _all_voted() -> bool:
	var unattended := DisplayServer.get_name() == "headless" and not Settings.bot
	for r: MatchServer.Rec in server.players.values():
		if votes.has(r.id) or (unattended and r.id == Net.local_id):
			continue
		return false
	return true

func _flat_votes() -> PackedInt32Array:
	var flat := PackedInt32Array()
	for id: int in votes:
		if server.players.has(id):
			flat.append_array([id, int(votes[id])])
	return flat

func _send_votes() -> void:
	_votes_dirty = false
	_votes_sent = Net.now()
	Net.broadcast([Proto.VOTES, options, _flat_votes()])

func _flush_votes(now := false) -> void:
	if _votes_dirty and (now or Net.now() - _votes_sent >= VOTES_GAP):
		_send_votes()

func _tick_bot_votes() -> void:
	var t := Net.now()
	for id: int in _bot_votes.keys():
		if t >= float(_bot_votes[id]):
			_bot_votes.erase(id)
			_on_vote(id, _rng.randi_range(0, options.size() - 1))

## Most votes wins; ties (and no votes at all) pick at random among the tied.
func _close_vote() -> void:
	_flush_votes(true)  # the final tally before the map changes
	var tally := PackedInt32Array()
	tally.resize(options.size())
	for id: int in votes:
		if server.players.has(id):
			tally[int(votes[id])] += 1
	var best := 0
	for n in tally:
		best = maxi(best, n)
	var tied := []
	for i in range(tally.size()):
		if tally[i] == best:
			tied.append(i)
	var pick: int = tied[_rng.randi_range(0, tied.size() - 1)]
	var chosen := options[pick]
	if chosen == RANDOM:
		chosen = _random_map()
	print("[flow] vote closed %s -> %s%s" % [str(Array(tally)), chosen, " (random)" if options[pick] == RANDOM else ""])
	server.change_map(chosen)
	server._reset_match()
	_set_phase(MatchServer.Phase.COUNTDOWN, COUNTDOWN_TIME)

# --- Emotes ----------------------------------------------------------------------

func _on_emote(from: int, emote: int) -> void:
	var rec: MatchServer.Rec = server.players.get(from)
	if rec == null or emote < 1 or emote > EMOTES:
		return
	var t := Net.now()
	if t - float(_last_emote.get(from, -100.0)) < EMOTE_COOLDOWN - EMOTE_SLACK:
		return  # still cooling down (the client waits too)
	if server.phase == MatchServer.Phase.PLAYING and not rec.alive:
		return  # nobody to show it above
	_last_emote[from] = t
	send_emote(rec, emote)

## To everyone who can see the player (between matches: everyone, on the
## results and vote screens).
func send_emote(rec: MatchServer.Rec, emote: int) -> void:
	var msg := [Proto.EMOTED, rec.id, emote]
	if server.phase != MatchServer.Phase.PLAYING:
		Net.broadcast(msg)
		return
	var t := Net.now()
	for viewer: MatchServer.Rec in server.players.values():
		if viewer.bot:
			continue
		# The host's own view gets everyone; its arena hides what the fog hides.
		if viewer.id == Net.local_id or server._sees(viewer, rec, t):
			Net.send_to(viewer.id, msg)

func _tick_bot_emotes() -> void:
	var t := Net.now()
	for k: Array in server.stats.kill_log:
		var killer: MatchServer.Rec = server.players.get(int(k[0]))
		if killer != null and killer.bot and _rng.randf() < BOT_KILL_EMOTE:
			_bot_emotes.append([t + _rng.randf_range(0.3, 1.0), killer.id, EMOTE_GG if _rng.randf() < 0.6 else EMOTE_LOL])
	server.stats.kill_log.clear()
	var i := 0
	while i < _bot_emotes.size():
		var e: Array = _bot_emotes[i]
		if t < float(e[0]):
			i += 1
			continue
		_bot_emotes.remove_at(i)
		var rec: MatchServer.Rec = server.players.get(int(e[1]))
		if rec != null and rec.bot:
			_on_emote(rec.id, int(e[2]))
