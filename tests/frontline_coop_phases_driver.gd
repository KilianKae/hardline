extends Node
## See frontline_coop_phases.gd. The network is a stand-in that keeps what each player was sent.

const P := FrontServer.Phase
const A := FrontWarServer.Ask
const Stop := FrontCampaign.Stop
const Camp := FrontWar.Camp
## The stops that ask something, and the phase that does.
const ASKING := {Stop.CAMP: P.REST, Stop.MERCHANT: P.MARKET, Stop.EVENT: P.EVENT, Stop.SHRINE: P.SHRINE, Stop.FORGE: P.SPOILS}
const WILD := [-1, 0, 1, 2, 3, 7, 99, -99, 9223372036854775807, -9223372036854775807 - 1]

class FakeNet:
	extends RefCounted
	var wars := {}     # player -> the last FR_WAR sent
	var local_id := 1
	var host_id := 1
	func send(id: int, bytes: PackedByteArray, _reliable: bool) -> void:
		var msg: Array = bytes_to_var(bytes)
		if int(msg[0]) == Proto.FR_WAR:
			wars[id] = msg[1]
	func kick(_id: int) -> void:
		pass
	func close() -> void:
		pass

var _fails := 0
var _checks := 0
var _net := FakeNet.new()
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	_rng.seed = 7
	Net.set_process(false)
	Net.role = Net.Role.HOST
	Net.local_id = 1
	Net.host_id = 1
	Net.transport = _net
	FrontConfig.ensure()
	_check(Settings.automated(), "this run would touch the player's own save")
	for one: Callable in [_alone, _together, _late, _same_id, _party_size, _whose_hero, _camp_parting, _market, _event, _skipping, _acts, _host_rights, _forged, _whole_wars]:
		var before := _fails
		one.call()
		print("[frontline_coop_phases] %s %s" % [one.get_method().trim_prefix("_"), "ok" if _fails == before else "FAILED"])
	Net.role = Net.Role.NONE
	Net.transport = null
	print("[frontline_coop_phases] %s, %d checks" % ["ALL PASSED" if _fails == 0 else "%d FAILURES" % _fails, _checks])
	get_tree().quit(1 if _fails > 0 else 0)

func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_fails += 1
		if _fails < 30:
			printerr("[frontline_coop_phases] FAIL: %s" % what)

# --- Tools -------------------------------------------------------------------------------------

## A table with these many people (1 is the host) and bots, its war begun, at the first road.
func _table(people: int, bots := 0, p_seed := 11) -> FrontWarServer:
	FrontConfig.war = FrontWar.create(1, p_seed)
	FrontConfig.allies = bots
	Net.members.clear()
	_net.wars.clear()
	var srv := FrontWarServer.new()
	srv.add_local(1, "Host")
	for i in range(2, people + 1):
		srv.handle(i, [Proto.HELLO, Proto.PROTOCOL, "P%d" % i])
	_all_ready(srv)
	return srv

func _all_ready(srv: FrontWarServer) -> void:
	for r in srv.humans():
		srv.handle(r.id, [Proto.FR_READY])

func _ask(srv: FrontWarServer, who: int, what: int, a := 0, b := 0) -> void:
	srv.handle(who, [Proto.FR_ASK, what, a, b])

## Lets time pass, a tenth of a second at a time.
func _pass(srv: FrontWarServer, sec: float) -> void:
	var was := srv.phase
	for _i in range(int(sec * 10.0)):
		srv.step(0.1)
		if srv.phase != was:
			return

## Puts the warband in front of a stop of this kind and makes everyone vote for it.
func _go(srv: FrontWarServer, kind: int, p_act := -1) -> void:
	var war := srv.war
	for act in (range(3) if p_act < 0 else [p_act]):
		var map := FrontCampaign.act_map(war.seed, act)
		for s: Dictionary in map:
			for id: int in s.next:
				if int(map[id].kind) != kind:
					continue
				war.act = act
				war.trail.assign(_way(map, int(s.id)))
				war.here = int(s.id)
				war.finish_stop()
				srv._onward()
				_check(srv.phase == P.ROAD, "no road to vote on before a %s" % FrontCampaign.STOPS[kind].name)
				for r in srv.humans():
					_ask(srv, r.id, A.VOTE, war.roads.find(id))
				_pass(srv, 2.0)
				_check(war.here == id, "the vote did not lead to the %s" % FrontCampaign.STOPS[kind].name)
				return
	_check(false, "no %s on this map" % FrontCampaign.STOPS[kind].name)

func _way(map: Array, to: int) -> Array:
	var out := [to]
	while int(map[out[0]].layer) > 0:
		for s: Dictionary in map:
			if (s.next as Array).has(out[0]):
				out.push_front(int(s.id))
				break
	return out

## This player answers whatever the phase asks, in a way that is always allowed.
func _answer(srv: FrontWarServer, who: int) -> void:
	match srv.phase:
		P.SPOILS: _ask(srv, who, A.PICK, 0)
		P.ROAD, P.SHRINE: _ask(srv, who, A.VOTE, 0)
		P.EVENT:
			for i in range(srv.war.options().size()):
				if srv.war.can_choose(i, srv._fielded()):
					_ask(srv, who, A.VOTE, i)
					return
		P.REST: _ask(srv, who, A.LEAVE if srv.war.cleared else A.REST, Camp.REST)
		P.MARKET: _ask(srv, who, A.LEAVE)

## Decides the battle on the table.
func _fight(srv: FrontWarServer, win: bool) -> void:
	_check(srv.phase == P.PLAY and srv.sim != null, "no battle to decide in phase %d" % srv.phase)
	srv.band().seats[0].crowns = 2 if win else 0
	srv.band().seats[srv.band().heroes].crowns = 0 if win else 2
	srv.band().match_over = true
	srv._enter_results()

## Saves the war as the settings file would, opens a new table with it, and marches on.
func _resume(srv: FrontWarServer) -> FrontWarServer:
	var cfg := ConfigFile.new()
	cfg.set_value("war", "war", srv.war.to_dict())
	var again := ConfigFile.new()
	_check(again.parse(cfg.encode_to_text()) == OK, "the save cannot be parsed")
	var war := FrontWar.from_dict(again.get_value("war", "war"))
	_check(war != null, "a war saved in phase %d cannot be read" % srv.phase)
	if war == null:
		return null
	FrontConfig.war = war
	FrontConfig.allies = 0
	Net.members.clear()
	var next := FrontWarServer.new()
	next.add_local(1, "Host")
	_check(next.phase == P.CAMP, "a saved war starts at the camp")
	_all_ready(next)
	return next

func _mine(srv: FrontWarServer, id := 1) -> Dictionary:
	return srv.war.heroes[srv.hero_of[id]]

# --- The checks --------------------------------------------------------------------------------

## One player, no clock: every stop asks, waits for ever, is saved and resumed at the same step.
func _alone() -> void:
	for kind: int in ASKING:
		var srv := _table(1)
		_check(srv.phase == P.ROAD, "a new war opens its map")
		_go(srv, kind)
		_check(srv.phase == ASKING[kind], "%s led to phase %d" % [FrontCampaign.STOPS[kind].name, srv.phase])
		_pass(srv, 200.0)
		_check(srv.phase == ASKING[kind], "a player alone has no clock (%s)" % FrontCampaign.STOPS[kind].name)
		var stall: Dictionary = (_mine(srv).stall as Dictionary).duplicate(true)
		var reward := srv._run_of(srv.players[1]).reward.duplicate()
		var next := _resume(srv)
		_check(next != null and next.phase == ASKING[kind], "%s is not where it was after a resume" % FrontCampaign.STOPS[kind].name)
		if next != null:
			_check(_mine(next).stall == stall and next._run_of(next.players[1]).reward == reward and next.war.shrine == srv.war.shrine, "what a stop offers changed with a resume")
			_answer(next, 1)
			# What an event hands out (a relic, a reward) is chosen before the map, and survives a resume too.
			for _i in range(3 if kind == Stop.EVENT else 0):
				if next.phase != P.SHRINE and next.phase != P.SPOILS:
					break
				var asked := next.phase
				next = _resume(next)
				_check(next.phase == asked, "what an event hands out is not asked again after a resume")
				_answer(next, 1)
			_check(next.phase == P.ROAD, "after %s comes the map, not phase %d" % [FrontCampaign.STOPS[kind].name, next.phase])
			var on := _resume(next)
			_check(on != null and on.phase == P.ROAD and on.war.roads == next.war.roads, "the map is not where it was after a resume")
	# A battle, lost and then won.
	var srv := _table(1)
	_answer(srv, 1)
	_check(srv.phase == P.PLAY and not (srv._foe_dict(1) as Dictionary).is_empty(), "the first road leads to a battle")
	var here := srv.war.here
	_fight(srv, false)
	_check(srv.war.lives == 1 and srv.phase == P.RESULTS, "a lost battle costs a life")
	_all_ready(srv)
	_pass(srv, 1.0)
	_check(srv.phase == P.SPOILS and (srv.war.heroes[0].run as FrontRun).reward.all(func(id: int) -> bool: return id >= FrontCards.UP), "a defeat teaches an upgrade")
	var taught := _resume(srv)
	_check(taught != null and taught.phase == P.SPOILS and not taught.war.cleared, "a war left after a defeat still owes the upgrade")
	_answer(srv, 1)
	_check(srv.phase == P.PLAY and srv.war.here == here, "the same battle waits again")
	var again := _resume(srv)
	_check(again != null and again.phase == P.PLAY and again.war.here == here, "a war left in battle resumes at that battle")
	_check(again.band().seats[0].hand_insts.map(func(c: FrontSim.CardInst) -> int: return c.card_id) == srv.band().seats[0].hand_insts.map(func(c: FrontSim.CardInst) -> int: return c.card_id), "leaving a battle does not deal better cards")
	_fight(again, true)
	var spoils := _resume(again)
	_check(spoils != null and spoils.phase == P.SPOILS, "a war left at the results still owes the reward")
	_fight_over(again)

func _fight_over(srv: FrontWarServer) -> void:
	_all_ready(srv)
	_pass(srv, 1.0)
	_check(srv.phase == P.SPOILS, "a won battle pays with a card")
	_answer(srv, 1)
	_check(srv.phase == P.ROAD, "then the map")

## Three people: the last answer moves on, however it comes about.
func _together() -> void:
	for kind: int in ASKING:
		var stop: String = FrontCampaign.STOPS[kind].name
		# Everybody answers.
		var srv := _table(3)
		_go(srv, kind)
		var at: int = srv.phase
		_answer(srv, 1)
		_answer(srv, 2)
		_check(srv.phase == at, "%s did not wait for the third player" % stop)
		_answer(srv, 3)
		_pass(srv, 2.0)
		_check(srv.phase != at, "%s goes on once all have answered" % stop)
		# The one everybody waits for leaves.
		srv = _table(3)
		_go(srv, kind)
		_answer(srv, 1)
		_answer(srv, 2)
		srv.peer_gone(3)
		_pass(srv, 2.0)
		_check(srv.phase != at, "%s hangs when the last undecided player leaves" % stop)
		# Leaves before anyone answers, comes back by name, and finds their own hero.
		srv = _table(3)
		_go(srv, kind)
		var hero: int = srv.hero_of[3]
		srv.peer_gone(3)
		srv.handle(9, [Proto.HELLO, Proto.PROTOCOL, "P3"])
		_check(srv.hero_of.get(9, -1) == hero, "%s: a returning player finds another hero" % stop)
		_check(int((_net.wars.get(9, {}) as Dictionary).get("phase", -1)) == at, "%s: a returning player is not told where things stand" % stop)
		for id: int in [1, 2, 9]:
			_answer(srv, id)
		_pass(srv, 2.0)
		_check(srv.phase != at, "%s hangs after a return" % stop)
		# Nobody answers.
		srv = _table(3)
		_go(srv, kind)
		_pass(srv, 100.0)
		_check(srv.phase != at, "%s has no end when nobody answers" % stop)
		_check(srv.humans().all(func(r: FrontServer.Rec) -> bool: return srv._run_of(r).reward.is_empty()) or srv.phase == P.SPOILS, "%s: a reward is left over" % stop)
	# The road itself.
	var srv := _table(2)
	_check(srv.phase == P.ROAD, "two players start at the map")
	_ask(srv, 1, A.VOTE, 0)
	_ask(srv, 2, A.VOTE, 1)
	_ask(srv, 2, A.VOTE, 0)
	var to: int = srv.war.roads[0]
	_check(srv.phase == P.ROAD, "the last vote is seen for a moment")
	_pass(srv, 2.0)
	_check(srv.war.here == to and srv.phase == P.PLAY, "a vote may be changed until it counts")
	srv = _table(2)
	_ask(srv, 1, A.VOTE, 0)
	_ask(srv, 2, A.VOTE, 0)
	srv.handle(5, [Proto.HELLO, Proto.PROTOCOL, "Eve"])
	_pass(srv, 2.0)
	_check(srv.phase != P.ROAD or not srv.votes.has(5), "a newcomer has voted already")
	_answer(srv, 5)
	_pass(srv, 2.0)
	_check(srv.phase != P.ROAD, "the road hangs after somebody joined")
	srv = _table(2)
	_pass(srv, 100.0)
	_check(srv.phase == P.PLAY, "a road is taken when nobody votes")

## Somebody new in every phase.
func _late() -> void:
	for kind: int in ASKING:
		var stop: String = FrontCampaign.STOPS[kind].name
		var srv := _table(1, 1)
		srv.war.at = 3
		_go(srv, kind)
		var at: int = srv.phase
		srv.handle(7, [Proto.HELLO, Proto.PROTOCOL, "Lou"])
		_check(srv.hero_of.has(7), "%s: a newcomer has no hero" % stop)
		if not srv.hero_of.has(7):
			continue
		_check(srv._run_of(srv.players[7]).won.size() == 3, "%s: a newcomer has %d rewards" % [stop, srv._run_of(srv.players[7]).won.size()])
		if kind == Stop.MERCHANT:
			_check(not (_mine(srv, 7).stall as Dictionary).is_empty(), "a newcomer finds no stall")
		_answer(srv, 1)
		_answer(srv, 7)
		_pass(srv, 2.0)
		_check(srv.phase != at, "%s hangs after somebody joined" % stop)
	# A battle: only a bot's place is free.
	var srv := _table(1, 1)
	_answer(srv, 1)
	srv.handle(7, [Proto.HELLO, Proto.PROTOCOL, "Lou"])
	_check(srv.phase == P.PLAY and srv.players.has(7) and (srv.players[7] as FrontServer.Rec).seat == 1, "a newcomer takes the bot's seat in battle")
	srv.peer_gone(7)
	_check(srv.ally_bots().size() == 1, "a bot takes over in battle")
	_fight(srv, true)
	srv.handle(8, [Proto.HELLO, Proto.PROTOCOL, "Lou"])
	_check(srv.humans().size() == 2, "nobody can join at the results")
	_all_ready(srv)
	_pass(srv, 1.0)
	_check(srv.phase == P.SPOILS, "results hang after a return")
	# The host is told no other player's private things.
	_check(not _net.wars.is_empty(), "nobody was told about the war")
	for id: int in _net.wars:
		var w: Dictionary = _net.wars[id]
		_check(not w.has("heroes") and (w.who as Array).all(func(h: Dictionary) -> bool: return not h.has("deck") and not h.has("reward") and not h.has("stall")), "a player is told what others hold")

func _camp_parting() -> void:
	var srv := _table(2, 1)
	_go(srv, Stop.CAMP)
	var cards := srv._run_of(srv.players[1]).deck.size()
	_ask(srv, 1, A.DROP, 0)
	_check(srv._run_of(srv.players[1]).deck.size() == cards, "a card left without leave")
	_ask(srv, 1, A.REST, Camp.PART)
	_ask(srv, 2, A.REST, Camp.TRAIN)
	_check(srv.phase == P.REST and srv.war.cleared, "nobody waits for the card that goes home")
	_check(not bool((_net.wars[2].who[0] as Dictionary).chose) and bool((_net.wars[2].who[1] as Dictionary).chose), "the others cannot see who still chooses")
	var on := _resume(srv)
	_check(on != null and int(_mine(on).drops) == 1, "the right to drop a card is lost with a resume")
	_ask(srv, 1, A.REST, Camp.REST)
	_ask(srv, 1, A.DROP, 99)
	_check(srv.phase == P.REST, "a forged card index ends the camp")
	_ask(srv, 1, A.DROP, 2)
	_check(srv._run_of(srv.players[1]).deck.size() == cards - 1 and srv.phase == P.SPOILS, "the card goes home, then the drill")
	_ask(srv, 2, A.PICK, 0)
	_check(srv.phase == P.ROAD, "and the map after it")
	# The one who still chooses a card leaves, or takes too long, or thinks better of it.
	for how in range(3):
		srv = _table(2)
		_go(srv, Stop.CAMP)
		_ask(srv, 1, A.REST, Camp.REST)
		_ask(srv, 2, A.REST, Camp.PART)
		_check(srv.phase == P.REST, "parting with a card takes a moment")
		match how:
			0: srv.peer_gone(2)
			1: _pass(srv, 60.0)
			2: _ask(srv, 2, A.LEAVE)
		_check(srv.phase == P.ROAD, "the camp hangs on a card that never leaves (%d)" % how)
	# Rest brings a life back if half the warband rests.
	srv = _table(2)
	srv.war.lives = 1
	_go(srv, Stop.CAMP)
	_ask(srv, 1, A.REST, Camp.TRAIN)
	_ask(srv, 2, A.REST, Camp.REST)
	_check(srv.war.lives == 2 and srv.news != "", "a night's rest brings no life back")
	# Nothing to part with.
	srv = _table(1)
	_go(srv, Stop.CAMP)
	srv._run_of(srv.players[1]).deck.resize(FrontWar.MIN_DECK)
	_ask(srv, 1, A.REST, Camp.PART)
	_check(srv.phase == P.REST and not srv.camps.has(1), "a deck may shrink below its least")

func _market() -> void:
	var srv := _table(2, 1)
	_go(srv, Stop.MERCHANT)
	var me := _mine(srv)
	me.gold = 0
	for i in range(-2, 9):
		_ask(srv, 1, A.BUY, i)
	_check(int(me.gold) == 0 and (me.stall.items as Array).all(func(it: Dictionary) -> bool: return not bool(it.sold)), "bought without gold")
	me.gold = 500
	_mine(srv, 2).gold = 500
	var relic := -1
	var drop := -1
	for i in range((me.stall.items as Array).size()):
		if str(me.stall.items[i].kind) == "relic":
			relic = i
		elif str(me.stall.items[i].kind) == "drop":
			drop = i
	_ask(srv, 1, A.BUY, relic)
	_ask(srv, 1, A.BUY, relic)
	_check(srv.war.relics.size() == 1, "one relic for sale, %d bought" % srv.war.relics.size())
	_check((_mine(srv, 2).stall.items as Array).filter(func(it: Dictionary) -> bool: return str(it.kind) == "relic").all(func(it: Dictionary) -> bool: return bool(it.sold)), "the relic is still for sale at the other stall")
	_ask(srv, 1, A.BUY, drop)
	var cards: int = (me.run as FrontRun).deck.size()
	_ask(srv, 1, A.DROP, 0)
	_ask(srv, 1, A.DROP, 0)
	_check((me.run as FrontRun).deck.size() == cards - 1, "one removal bought, %d cards gone" % (cards - (me.run as FrontRun).deck.size()))
	_ask(srv, 1, A.LEAVE)
	var gold := int(me.gold)
	for i in range(9):
		_ask(srv, 1, A.BUY, i)
	_check(int(me.gold) == gold, "bought after leaving the merchant")
	_ask(srv, 2, A.LEAVE)
	_check(srv.phase == P.ROAD, "the merchant does not close")
	_ask(srv, 2, A.BUY, 0)
	_check(int(_mine(srv, 2).gold) == 500, "bought on the road")

func _event() -> void:
	# An answer one of the warband cannot pay is closed to all.
	var tried := 0
	for p_seed in range(1, 40):
		var srv := _table(2, 0, p_seed)
		var has := FrontCampaign.act_map(p_seed, 0).any(func(s: Dictionary) -> bool: return int(s.kind) == Stop.EVENT)
		if not has:
			continue
		_go(srv, Stop.EVENT, 0)
		if srv.phase != P.EVENT:
			continue
		for i in range(srv.war.options().size()):
			var what: Dictionary = srv.war.options()[i].do
			if int(what.get("gold", 0)) >= 0 or not srv.war.can_choose(i, srv._fielded()):
				continue
			tried += 1
			_ask(srv, 1, A.VOTE, i)
			_check(srv.votes.has(1), "an answer everyone can pay is refused")
			srv.handle(6, [Proto.HELLO, Proto.PROTOCOL, "Pim"])
			_mine(srv, 6).gold = 0
			srv.votes.erase(1)
			_ask(srv, 1, A.VOTE, i)
			srv._send_war()
			_check(not srv.votes.has(1) and not bool(_net.wars[2].can[i]), "an answer is open that one hero cannot pay")
			break
	_check(tried > 0, "no event asked for gold")
	var srv := _table(1)
	_go(srv, Stop.EVENT)
	for i in WILD:
		if i < 0 or i >= srv.war.options().size():
			_ask(srv, 1, A.VOTE, i)
	_check(srv.phase == P.EVENT and srv.votes.is_empty(), "an answer nobody offered was taken")

func _skipping() -> void:
	var srv := _table(2)
	_go(srv, Stop.FORGE)
	var gold := int(_mine(srv).gold)
	var cards := srv._run_of(srv.players[1]).deck.duplicate()
	_ask(srv, 1, A.SKIP)
	_ask(srv, 1, A.SKIP)
	_check(int(_mine(srv).gold) == gold + FrontWar.SKIP_GOLD, "a reward left pays once")
	_check(srv._run_of(srv.players[1]).deck == cards, "a reward left changes no deck")
	_ask(srv, 2, A.PICK, 1)
	_check(srv.phase == P.ROAD, "leaving a reward counts as deciding")
	_ask(srv, 1, A.SKIP)
	_check(int(_mine(srv).gold) == gold + FrontWar.SKIP_GOLD, "gold for nothing on the road")

## Winning an act, then the war; and a new one after it.
func _acts() -> void:
	for act in range(3):
		var srv := _table(1, 1)
		var bosses := FrontCampaign.act_map(srv.war.seed, act)
		srv.war.act = act
		srv.war.trail.assign(_way(bosses, bosses.size() - 1).slice(0, -1))
		srv.war.here = srv.war.trail[-1]
		srv.war.lives = 1
		srv.war.finish_stop()
		srv._onward()
		_answer(srv, 1)
		_check(srv.phase == P.PLAY and int(srv._fight.get("kind", -1)) == Stop.BOSS, "the last road leads to a Warlord")
		_fight(srv, true)
		_check(int(srv._fight.get("act", -1)) == act and not srv._fight.is_empty(), "the results have forgotten the foe")
		if act == 2:
			_check(srv.war.over and srv.war.is_won(), "the Hollow King fell and the war goes on")
			_all_ready(srv)
			_pass(srv, 1.0)
			_check(srv.phase == P.CAMP and not srv.war.begun and srv.war.act == 0 and srv.war.lives == 2, "no new war after the last battle")
			_all_ready(srv)
			_check(srv.phase == P.ROAD, "the new war does not start")
			continue
		_all_ready(srv)
		_pass(srv, 1.0)
		_answer(srv, 1)
		_check(srv.phase == P.SHRINE and srv.war.shrine.size() == 3, "a Warlord leaves three relics")
		var on := _resume(srv)
		_check(on != null and on.phase == P.SHRINE and on.war.shrine == srv.war.shrine, "a Warlord's relics are lost with a resume")
		_answer(srv, 1)
		_check(srv.phase == P.ROAD and srv.war.act == act + 1 and srv.war.here == -1 and srv.war.lives == 2, "no next act after its Warlord")
		on = _resume(srv)
		_check(on != null and on.phase == P.ROAD and on.war.act == act + 1, "a new act is lost with a resume")
	# Losing it.
	var srv := _table(1)
	_answer(srv, 1)
	srv.war.lives = 1
	_fight(srv, false)
	_check(srv.war.over and not srv.war.is_won(), "the last life is lost and the war goes on")
	_all_ready(srv)
	_pass(srv, 1.0)
	_check(srv.phase == P.CAMP and not srv.war.begun, "no camp after a lost war")

func _host_rights() -> void:
	FrontConfig.war = FrontWar.create(1, 5)
	FrontConfig.allies = 1
	Net.members.clear()
	var srv := FrontWarServer.new()
	srv.add_local(1, "Host")
	srv.handle(2, [Proto.HELLO, Proto.PROTOCOL, "P2"])
	for what: int in [A.GRADE, A.ALLIES, A.NEW]:
		for a: int in WILD:
			_ask(srv, 2, what, a)
	_check(srv.war.grade == 1 and srv.ally_bots().size() == 1, "a guest changed what only the host may")
	_ask(srv, 1, A.GRADE, 0)
	_check(srv.war.grade == 0, "the host cannot choose the grade")
	_ask(srv, 1, A.NEW)
	_all_ready(srv)
	var war := _resume(srv)
	war.war.begun = true
	war.phase = P.CAMP
	var old := war.war.seed
	war.handle(2, [Proto.HELLO, Proto.PROTOCOL, "P2"])
	_ask(war, 2, A.NEW)
	_check(war.war.seed == old, "a guest threw the war away")
	_ask(war, 1, A.NEW)
	_check(war.war != null and not war.war.begun and war.phase == P.CAMP, "the host cannot start a new war")

## Everybody keeps their own hero: under a new name, after a lost connection, whoever sat in between.
func _whose_hero() -> void:
	# The host changes their name between two evenings.
	var srv := _table(1)
	_answer(srv, 1)
	_fight(srv, true)
	var war := FrontWar.from_dict(srv.war.to_dict())
	FrontConfig.war = war
	FrontConfig.allies = 1
	var next := FrontWarServer.new()
	next.add_local(1, "Renamed")
	_check(next.hero_of.get(1) == 0 and str(next.war.heroes[0].name) == "Renamed", "a new name costs the host their hero")
	for r in next.ally_bots():
		_check(next.hero_of.has(r.id), "a bot at the camp of a saved war shows no hero")
	# P2 drops out in battle. A stranger gets the real bot's seat, not P2's, and P2 finds everything again.
	srv = _table(2, 1)
	_answer(srv, 1)
	_answer(srv, 2)
	_pass(srv, 2.0)
	_check(srv.phase == P.PLAY, "no battle for three")
	var hers: int = srv.hero_of[2]
	srv.peer_gone(2)
	srv.handle(9, [Proto.HELLO, Proto.PROTOCOL, "Stranger"])
	_check(srv.hero_of.get(9, hers) != hers and str(srv.war.heroes[hers].name) == "P2", "a stranger took a friend's hero")
	srv.handle(3, [Proto.HELLO, Proto.PROTOCOL, "P2"])
	_check(srv.hero_of.get(3) == hers, "P2 does not get her hero back")
	# P2 leaves on the map and comes back in the middle of a battle: the bot's hero is only lent.
	srv = _table(2, 1)
	hers = srv.hero_of[2]
	srv.peer_gone(2)
	_answer(srv, 1)
	_pass(srv, 2.0)
	srv.handle(3, [Proto.HELLO, Proto.PROTOCOL, "P2"])
	_check(srv.phase == P.PLAY and srv.players.has(3) and srv.hero_of[3] != hers, "a bot's seat is lent in battle")
	_check(srv.war.heroes.filter(func(h: Dictionary) -> bool: return str(h.name) == "P2").size() == 1, "two heroes of one name")
	_fight(srv, true)
	_check(srv.hero_of.get(3) == hers and not srv._run_of(srv.players[3]).reward.is_empty(), "P2 does not lead her own hero after the battle")
	# A lost battle is lost once its last round is, not only when the results are shown.
	srv = _table(1)
	_answer(srv, 1)
	srv.sim.match_over = true
	srv.sim.round_over = true
	srv.band().seats[1].crowns = 2
	srv._after_resolution(0, [])
	_check(srv.phase == P.ROUND_END and srv.war.lives == 1 and FrontWar.from_dict(srv.war.to_dict()).lives == 1, "leaving before the results undoes a defeat")
	srv._enter_results()
	_check(srv.war.lives == 1 and srv.war.battles == 1, "a defeat counts twice")
	# An answer to the last question is none to this one.
	srv = _table(1)
	_go(srv, Stop.SHRINE)
	_ask(srv, 1, A.VOTE, 0, P.EVENT)
	_check(srv.phase == P.SHRINE, "a late vote decided the next question")

## Says hello as a peer the transport has just connected.
func _connect_as(srv: FrontServer, id: int, pname: String) -> void:
	Net._on_peer_joined(id)
	srv.handle(id, [Proto.HELLO, Proto.PROTOCOL, pname])

func _lose(srv: FrontServer, id: int) -> void:
	Net._drop_member(id)
	srv.peer_gone(id)

func _back(srv: FrontServer, id: int, what: String) -> void:
	_check(Net.members.has(id) and not Net._awaiting.has(id), "%s: a friend back on Steam is not let in" % what)
	_check(srv.players.has(id) and not (srv.players[id] as FrontServer.Rec).bot, "%s: a friend back on Steam is still a bot" % what)

## On Steam a friend who drops out comes back with the same id (on LAN with a new one).
func _same_id() -> void:
	const MIA := 76561198000000002
	# In the same battle, and twice.
	var srv := _table(1, 1)
	_connect_as(srv, MIA, "Mia")
	_all_ready(srv)
	_answer(srv, 1)
	_answer(srv, MIA)
	_pass(srv, 2.0)
	_check(srv.phase == P.PLAY, "no battle to drop out of")
	var hero: int = srv.hero_of[MIA]
	var seat: int = srv.players[MIA].seat
	for n in range(2):
		_lose(srv, MIA)
		_check(not srv.players.has(MIA) and srv.ally_bots().size() == 2 and srv.brains.has(seat), "no bot stands in")
		_connect_as(srv, MIA, "Mia")
		_back(srv, MIA, "campaign battle")
		_check(srv.hero_of.get(MIA, -1) == hero and srv.seat_ids[seat] == MIA and srv.players[MIA].seat == seat, "Mia is back without her hero and seat")
		_check(not srv.brains.has(seat) and srv.ally_bots().size() == 1, "the bot still plays for Mia")
	# Only after the battle: the stand-in fought to the end.
	_lose(srv, MIA)
	_fight(srv, true)
	_all_ready(srv)
	_pass(srv, 60.0)
	_check(not srv.in_battle(), "the battle does not end without Mia")
	_connect_as(srv, MIA, "Mia")
	_back(srv, MIA, "after the battle")
	_check(srv.hero_of.get(MIA, -1) == hero and srv.humans().size() == 2 and srv.ally_bots().size() == 1, "Mia does not get her hero back after the battle")
	# A duel, at a table with another bot: her own seat, not the first free one.
	FrontConfig.seats = 4
	Net.members.clear()
	var duel := FrontServer.new()
	duel.add_local(1, "Host")
	_connect_as(duel, 5, "Lou")
	_connect_as(duel, MIA, "Mia")
	duel._start_match()
	seat = duel.players[MIA].seat
	_lose(duel, 5)
	_lose(duel, MIA)
	_connect_as(duel, MIA, "Mia")
	_back(duel, MIA, "duel")
	_check(duel.players.has(MIA) and duel.players[MIA].seat == seat and duel.seat_ids[seat] == MIA, "Mia sits on another seat of the duel")
	FrontConfig.seats = 2
	Net.members.clear()

## A campaign has room for four; the party must not lose the fifth by starting one.
func _party_size() -> void:
	var was := FrontConfig.warband
	var party := Party.get_party()
	party.hosting = true
	for n in range(1, 6):
		party._add(n, "P%d" % n)
	FrontConfig.warband = true
	party.start("frontline")
	_check(party.playing == "" and party.notice.contains("campaign seats 4"), "a party of five starts a campaign")
	_check(Games.too_many("frontline", 4) == "", "a party of four cannot start a campaign")
	FrontConfig.warband = false
	_check(Games.too_many("frontline", 8) == "" and Games.too_many("frontline", 9) != "", "eight fit at a table of duels")
	FrontConfig.warband = was
	party.notice = ""
	party._reset()

## Any numbers at any time.
func _forged() -> void:
	for kind: int in ASKING.keys() + [Stop.FIGHT]:
		var srv := _table(3, 1, 23)
		_go(srv, kind)
		for i in range(1500):
			var id: int = [2, 3, 44][_rng.randi() % 3]
			var ask: Array = [Proto.FR_ASK, _rng.randi_range(-2, 16), WILD[_rng.randi() % WILD.size()], WILD[_rng.randi() % WILD.size()]]
			if _rng.randf() < 0.1:
				ask = [[Proto.FR_READY], [Proto.FR_DECK, WILD[_rng.randi() % WILD.size()]], [Proto.FR_DRAFT, WILD[_rng.randi() % WILD.size()]]][_rng.randi() % 3]
			srv.handle(id, ask)
			if i % 50 == 0:
				srv.step(0.1)
			if i % 100 == 0:
				_answer(srv, 1)
		_check(srv.war.grade == 1 and srv.ally_bots().size() == 1 and srv.war.seed == 23, "forged asks changed the host's choices")
		for h in srv.war.heroes:
			_check(int(h.gold) >= 0 and int(h.drops) >= 0 and (h.run as FrontRun).deck.size() >= FrontWar.MIN_DECK, "forged asks broke a hero: %s gold, %s drops" % [h.gold, h.drops])
		_check(FrontWar.from_dict(srv.war.to_dict()) != null, "forged asks broke the war in phase %d" % srv.phase)

## Whole wars, played by dice, with people coming and going and a resume now and then.
func _whole_wars() -> void:
	var seen := {}
	var ends := [0, 0]
	for n in range(24):
		var srv := _table(1 + n % 4, _rng.randi() % (4 - n % 4), 100 + n)
		var next_id := 20
		var steps := 0
		while not srv.war.over and steps < 4000:
			steps += 1
			seen[srv.phase] = true
			if srv.phase == P.PLAY:
				_fight(srv, _rng.randf() < 0.85)
				continue
			if srv.phase == P.RESULTS:
				_all_ready(srv)
				_pass(srv, 1.0)
				continue
			_check(srv.phase >= P.CAMP, "a war stands in phase %d" % srv.phase)
			var who: int = srv.humans()[_rng.randi() % srv.humans().size()].id
			match _rng.randi() % 12:
				0:
					if who != 1:
						srv.peer_gone(who)
				1:
					next_id += 1
					srv.handle(next_id, [Proto.HELLO, Proto.PROTOCOL, "P%d" % (_rng.randi() % 5)])
				2: _pass(srv, _rng.randf() * 50.0)
				3: _ask(srv, who, A.SKIP)
				4: _ask(srv, who, A.REST, _rng.randi() % 3)
				5: _ask(srv, who, A.BUY, _rng.randi() % 6)
				6: _ask(srv, who, A.DROP, _rng.randi() % 20)
				_: _answer(srv, who)
			srv.step(0.1)
			_check(srv.warband_size() <= FrontWar.MAX_HEROES and srv.war.heroes.size() <= FrontWar.MAX_HEROES, "too many heroes")
			if _rng.randf() < 0.02 and not srv.war.over:
				var next := _resume(srv)
				if next == null:
					return
				srv = next
		_check(srv.war.over, "war %d never ends: phase %d, act %d, stop %d" % [n, srv.phase, srv.war.act, srv.war.here])
		ends[int(srv.war.is_won())] += 1
	for ph: int in [P.SPOILS, P.ROAD, P.SHRINE, P.REST, P.MARKET, P.EVENT]:
		_check(seen.has(ph), "no war came through phase %d" % ph)
	print("[frontline_coop_phases] %d wars won, %d lost" % [ends[1], ends[0]])
