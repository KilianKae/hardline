class_name FrontBeats
extends RefCounted
## When each event of a turn is shown. A turn is told one cause at a time: the card lands,
## then what it does, then what the board does at the end of the turn. The host uses the
## same plan to keep clocks and bots waiting until a player has seen it.

const MAX_TIME := 7.0
const FLY_OWN := 0.42
const FLY_RIVAL := 1.30   # shown face up first, long enough to read
const TRAVEL := 0.34
## At a co-op table many cards go by: a friend's needs a glance, the Warlord's a little more.
const FLY_FRIEND := 0.62
const FLY_WARLORD := 1.0

## {steps: [{ev, at, hit}], total}: an effect sets off at `at` and lands at `hit`.
## `seat` is who watches and `rival` whose board they see; the rest passes quickly.
static func plan(events: Array, seat: int, rival: int) -> Dictionary:
	var steps: Array = []
	var t := 0.0
	var last_hit := 0.0
	var i := 0
	while i < events.size():
		var ev: Dictionary = events[i]
		var kind := int(ev.ev)
		var next: Dictionary = events[i + 1] if i + 1 < events.size() else {}
		var at := t
		var hit := t
		if not shows(ev, seat, rival):
			t += 0.12 if kind == FrontSim.Ev.PLAY else 0.0
			hit = t
		else:
			# A new cause gets its own beat.
			var why := str(ev.get("why", "card"))
			if i > 0 and why != "card" and why != str((events[i - 1] as Dictionary).get("why", "card")):
				t += 0.18
				at = t
			match kind:
				FrontSim.Ev.PLAY:
					hit = t + (float(ev.fly) if ev.has("fly") else FLY_OWN if int(ev.seat) == seat else FLY_RIVAL)
					t = hit
				FrontSim.Ev.PASS:
					t += 0.6
				FrontSim.Ev.SUMMON:
					t += 0.14 if int(next.get("ev", -1)) == kind else 0.34
				FrontSim.Ev.DAMAGE:
					hit = t + TRAVEL
					var more := _same_volley(events, i)
					t = t + 0.13 if more else hit + 0.30
				FrontSim.Ev.DESTROY:
					# Dies the moment it is struck, not when the volley is over.
					at = last_hit + 0.10 if why != "card" or int(events[i - 1].get("uid", -1)) == int(ev.uid) else t + 0.45
					hit = at
					t = maxf(t, at + 0.36)
				FrontSim.Ev.BUFF:
					hit = t + 0.26
					t = t + 0.08 if int(next.get("ev", -1)) == kind and str(next.get("why", "")) == why else hit + 0.30
				FrontSim.Ev.SHIELD:
					hit = t + 0.18
					t = t + 0.10 if int(next.get("ev", -1)) in [kind, FrontSim.Ev.BUFF] else hit + 0.32
				FrontSim.Ev.HEX:
					hit = t + 0.34
					t = hit + (0.10 if int(ev.hex) == FrontCards.Hex.NONE else 0.42)
				FrontSim.Ev.MARK:
					hit = t + 0.30
					t = hit + 0.32
				FrontSim.Ev.STEAL:
					hit = t + 0.55
					t = hit + 0.45
				FrontSim.Ev.CANCEL:
					hit = t + 0.22
					t = hit + 0.85
				FrontSim.Ev.DRAW, FrontSim.Ev.BURN, FrontSim.Ev.BOUNCE:
					t += 0.34
				FrontSim.Ev.MORPH:
					hit = t + 0.45
					t = hit + 0.45
				FrontSim.Ev.MOVE:
					t += 0.10 if int(next.get("ev", -1)) == kind else 0.45
				FrontSim.Ev.MERGE:
					hit = t + 0.30
					t = t + 0.14 if int(next.get("ev", -1)) == kind else hit + 0.10
				FrontSim.Ev.TAKE:
					hit = t + 0.50
					t = hit + 0.40
				FrontSim.Ev.SNARE, FrontSim.Ev.KEEP:
					hit = t + 0.25
					t = hit + 0.45
				FrontSim.Ev.BELL:
					hit = t + 0.15
					t = hit + 0.90
				FrontSim.Ev.POWER:
					hit = t + 0.55
					t = hit + 0.65
				FrontSim.Ev.BREAK:
					hit = t + 0.20
					t = hit + 0.90
				FrontSim.Ev.CRY:
					hit = t + 0.45
					t = hit + 0.35
				FrontSim.Ev.GIFT:
					hit = t + 0.45
					t = hit + 0.15
				FrontSim.Ev.ROUND_END:
					t += 1.5
			last_hit = hit
		steps.append({"ev": ev, "at": at, "hit": hit, "sent": false, "done": false})
		i += 1
	var squeeze := minf(1.0, MAX_TIME / maxf(t, 0.001))
	for s: Dictionary in steps:
		s.at = float(s.at) * squeeze
		s.hit = float(s.hit) * squeeze
	return {"steps": steps, "total": t * squeeze}

## The events as hero `me` of `heroes` sees them: whatever the warband does happens on my own
## side, and `who` still says which hero it was.
static func for_hero(events: Array, me: int, heroes: int) -> Array:
	var out: Array = []
	for e: Dictionary in events:
		var ev := e.duplicate()
		ev["who"] = int(e.get("seat", -1))
		for key: String in ["seat", "to_seat", "from_seat", "by_seat"]:
			if ev.has(key) and int(ev[key]) >= 0 and int(ev[key]) < heroes:
				ev[key] = me
		if int(ev.ev) == FrontSim.Ev.PLAY and int(ev.who) != me:
			ev["fly"] = FLY_FRIEND if int(ev.who) < heroes else FLY_WARLORD
		if e.has("by_seat"):
			ev["who_by"] = int(e.by_seat)
		if e.has("from_seat"):
			ev["whom"] = int(e.from_seat)
		out.append(ev)
	return out

## True if the event touches one of the two boards on screen.
static func shows(ev: Dictionary, seat: int, rival: int) -> bool:
	if int(ev.ev) == FrontSim.Ev.MATCH_END:
		return true
	for key: String in ["seat", "to_seat", "from_seat"]:
		if ev.has(key) and int(ev[key]) in [seat, rival]:
			return true
	return false

## True if any of these events belongs to the duel on screen.
static func any_shown(events: Array, seat: int, rival: int) -> bool:
	return events.any(func(ev: Dictionary) -> bool: return shows(ev, seat, rival))

static func hostile(card_id: int) -> bool:
	return int(FrontCards.get_card(card_id).get("target", 0)) in [FrontCards.Tgt.RIVAL_UNIT, FrontCards.Tgt.RIVAL_FRONT,
		FrontCards.Tgt.RIVAL_ROW, FrontCards.Tgt.RIVAL_SEAT]

static func _same_volley(events: Array, i: int) -> bool:
	for k in range(i + 1, mini(i + 3, events.size())):
		var e: Dictionary = events[k]
		if int(e.ev) == FrontSim.Ev.DAMAGE:
			return str(e.why) == str(events[i].why) and int(e.src) == int(events[i].src) and str(e.why) == "card"
		if int(e.ev) != FrontSim.Ev.DESTROY:
			return false
	return false
