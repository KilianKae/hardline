class_name FrontSpells
extends RefCounted
## What every game event looks like. `perform` sets an effect off, `impact` is the moment
## it lands (FrontBeats says when), always from the unit that causes it to the one it hits.

const LOOKS := {
	FrontCards.C_BREACHER: "melee", FrontCards.C_SHOTGUNNER: "melee",
	FrontCards.C_FRAG: "meteor", FrontCards.C_DEMOLITIONIST: "fire", FrontCards.C_ROCKET_TROOPER: "fire",
	FrontCards.C_LASER_SNIPER: "ice", FrontCards.C_TELEPORTER: "ice", FrontCards.C_SPOTTER: "void", FrontCards.C_BLACKOUT: "void",
	FrontCards.C_GHOST_OP: "void", FrontCards.C_RECON_DRONE: "feather",
	FrontCards.C_TRIAL: "melee", FrontCards.C_PRIEST: "meteor", FrontCards.C_MIRROR: "void", FrontCards.C_THIEF: "void",
}
const TINTS := {"melee": FrontFx.HOLY, "meteor": FrontFx.FIRE, "fire": FrontFx.FIRE, "ice": FrontFx.ICE, "void": FrontFx.VOID,
	"life": FrontFx.LIFE, "holy": FrontFx.HOLY, "feather": FrontFx.ICE}
const RED := Color("#ff6a55")
const GREEN := Color("#9dff8f")
const BLUE := Color("#a4d8ff")

var view: FrontView
var fx: FrontFx
var game: Node
var card := -1            # the card being acted out
var _who := ""
var _spots := {}          # uid -> last place seen, for units already gone

func _init(p_view: FrontView) -> void:
	view = p_view
	fx = view.fx
	game = view.game

func faction_look(id: int) -> String:
	return ["fire", "ice", "life", "holy"][clampi(int(FrontCards.get_card(id).get("faction", 0)), 0, 3)]

func look_of(ev: Dictionary) -> String:
	match str(ev.get("why", "card")):
		"wildfire", "turret", "explode": return "fire"
		"snare": return "ice"
		"swap": return "holy"
	return LOOKS.get(FrontCards.base(card), faction_look(card))

func unit(uid: int) -> FrontUnit:
	return view.units.get(uid)

func spot(uid: int, is_mine: bool) -> Vector2:
	var u := unit(uid)
	if u != null:
		_spots[uid] = u.home
	return _spots.get(uid, view.unit_pos_or_row(uid, is_mine, 0))

func source(ev: Dictionary) -> Vector2:
	var src := int(ev.get("src", -1))
	if src >= 0 and (unit(src) != null or _spots.has(src)):
		return spot(src, true)
	return view.cast_point(int(ev.get("by_seat", ev.get("seat", -1))) == int(game.my_seat))

func named(uid: int) -> String:
	var u := unit(uid)
	return u.label() if u != null else "unit"

## Who did it: at a co-op table the warband shares my side, and `who` names the hero.
func hero(ev: Dictionary) -> int:
	return int(ev.get("who", ev.get("seat", -1)))

func seat_word(seat: int) -> String:
	return "You" if seat == int(game.my_seat) else str(game.seat_name(seat))

func own_word(seat: int) -> String:
	return "your" if seat == int(game.my_seat) else "%s's" % game.seat_name(seat)

func tell(text: String, icon: String, col: Color) -> void:
	view.hud.tell(text, icon, col)

## The mark of a card in the message line: a unit's row, a weather's own sign, a spell's keyword.
func card_icon(d: Dictionary) -> String:
	if int(d.kind) == FrontCards.Kind.UNIT:
		return ["blades", "bow", "any"][clampi(int(d.row), 0, 2)]
	if int(d.kind) == FrontCards.Kind.HEX:
		return FrontArt.hex_icon(int((d.ops as Array)[0].get("hex", 0)))
	var words: Array = d.keywords
	return "spell" if words.is_empty() else FrontArt.keyword_icon(str(words[0]))

## The mark of whatever dealt the damage.
func hit_icon(why: String) -> String:
	match why:
		"wildfire": return "flame"
		"turret": return "target"
		"explode": return "bomb"
		"snare": return "hook"
		"swap": return "scales"
		"cry", "power": return "sword"
	var d := FrontCards.get_card(card)
	return card_icon(d) if not d.is_empty() and int(d.kind) != FrontCards.Kind.UNIT else "sword"

## A short note under a side's score, clear of its name, crown and the lead plaque.
func by_score(is_mine: bool, text: String, col: Color, icon: String) -> void:
	fx.note(view.hud.crest(is_mine) + Vector2(0, 100), text, col, icon)

func perform(ev: Dictionary, lead: float) -> void:
	var seat := int(ev.get("seat", -1))
	var is_mine: bool = seat == int(game.my_seat)
	var uid := int(ev.get("uid", -1))
	match int(ev.ev):
		FrontSim.Ev.PLAY:
			card = int(ev.card_id)
			var me := hero(ev) == int(game.my_seat)
			_who = seat_word(hero(ev))
			var from := Vector2.INF
			if is_mine and not me:
				from = view.band.plate(hero(ev)).get_center()
				view.band.glow(hero(ev))
			var d := FrontCards.get_card(card)
			var solid := int(d.kind) == FrontCards.Kind.UNIT
			var spy := int(d.target) == FrontCards.Tgt.RIVAL_SEAT
			var side := is_mine != spy
			var to := view.landing_spot(side, int(d.row)) if solid else view.cast_point(is_mine)
			if int(d.kind) == FrontCards.Kind.HEX:
				to = view.row_center(int(d.target) == FrontCards.Tgt.OWN_ROW and is_mine or int(d.target) != FrontCards.Tgt.OWN_ROW and not is_mine, int(ev.row))
			view.fly(card, is_mine, to, lead, solid, from)
			var line := "%s %s %s" % [_who, "play" if me and solid else ("plays" if solid else ("cast" if me else "casts")), str(d.name)]
			var say_it := tell.bind(line, card_icon(d), FrontCards.faction_light(int(d.faction)))
			if is_mine:
				say_it.call()
			else:
				# A rival's card is held up right over the line: the words follow once it has dived.
				tell("", "", FrontArt.PAPER)
				fx.later(maxf(0.0, lead - 0.06), say_it)
			FrontSound.new_cause()
			if not is_mine:
				FrontSound.play("rival")
		FrontSim.Ev.SUMMON:
			pass
		FrontSim.Ev.DAMAGE:
			_launch(ev, lead, spot(uid, is_mine))
		FrontSim.Ev.BUFF:
			var to := spot(uid, is_mine)
			var src := int(ev.get("src", -1))
			match str(ev.why):
				"bloom": fx.motes(to + Vector2(0, 30), FrontFx.LIFE, 14)
				"grow":
					fx.motes(to + Vector2(0, 40), FrontFx.LIFE, 16, 44, 90)
				_:
					var u := unit(src)
					if u != null and src != uid:
						u.lit_up(TINTS[faction_look(u.cid)])
						fx.bolt("life" if faction_look(u.cid) == "life" else "holy", u.home, to, lead, 0.5, -60.0)
					elif FrontCards.base(card) == FrontCards.C_OVERCHARGE:
						FrontSound.play("surge")
						_pillar(to, FrontFx.FIRE, 1.2)
					else:
						fx.motes(to + Vector2(0, 40), FrontFx.LIFE, 12)
		FrontSim.Ev.SHIELD:
			var to := spot(uid, is_mine)
			fx.bit(fx.add, "ring", to, Vector2.ONE * 230.0, Color(0.5, 1.3, 2.6), lead + 0.05, {"to": Vector2.ONE * 90.0, "fade": Color(0.5, 1.3, 2.6, 0.9)})
		FrontSim.Ev.HEX:
			if int(ev.hex) != FrontCards.Hex.NONE:
				_hex_wave(view.row_rect(is_mine, int(ev.row)), int(ev.hex), lead)
			FrontSound.weather(int(ev.hex))
		FrontSim.Ev.MARK:
			fx.bolt("void", source(ev), spot(uid, is_mine), lead, 0.8)
			tell("%s marks %s: strikes hit it for +2" % [_src_name(ev), named(uid)], "target", RED)
		FrontSim.Ev.STEAL:
			var ghost := view.newest(FrontCards.C_GHOST_OP)
			var there := func() -> Vector2: return unit(uid).position if unit(uid) != null else spot(uid, false)
			var here := (func() -> Vector2: return ghost.position) if ghost != null else (func() -> Vector2: return view.cast_point(int(ev.to_seat) == int(game.my_seat)))
			fx.link(here, there, FrontFx.VOID, lead + 0.4)
			if unit(uid) != null:
				unit(uid).lit_up(FrontFx.VOID)
			fx.light(there.call(), FrontFx.VOID, 260, 1.0, 0.9)
			tell("%s takes %s!" % ["Your Phantom" if int(ev.to_seat) == int(game.my_seat) else "Phantom", named(uid)], "hand", Color("#d6a8ff"))
			FrontSound.play("steal")
		FrontSim.Ev.MORPH:
			fx.link(func() -> Vector2: return spot(uid, is_mine), func() -> Vector2: return spot(int(ev.of), not is_mine), FrontFx.VOID, lead + 0.2)
			tell("%s becomes %s" % [named(uid), named(int(ev.of))], "mirror", Color("#d6a8ff"))
			FrontSound.play("cast_void")
		FrontSim.Ev.MERGE:
			var into := int(ev.into)
			fx.bolt("life", spot(uid, is_mine), spot(into, is_mine), lead, 0.8, -40.0)
			tell("%s swallows %s" % [named(into), named(uid)], "merge", GREEN)
		FrontSim.Ev.TAKE:
			fx.bolt("void", view.hud.crest(not is_mine), view.hud.crest(is_mine), lead, 1.1, -160.0)
			tell("%s take%s a card out of %s hand" % [seat_word(hero(ev)), "" if hero(ev) == int(game.my_seat) else "s", own_word(int(ev.get("whom", ev.from_seat)))], "hand", Color("#d6a8ff"))
			FrontSound.play("steal")
		FrontSim.Ev.CANCEL:
			var at := spot(uid, is_mine)
			var u := unit(uid)
			if u != null:
				u.lit_up(FrontFx.ICE)
			fx.bit(fx.add, "rune", at, Vector2.ONE * 60, Color(0.5, 1.5, 3.4), 0.9, {"to": Vector2.ONE * 330, "spin": 1.5})
			fx.link(func() -> Vector2: return at, func() -> Vector2: return view.cast_point(not is_mine), FrontFx.ICE, 0.5)
			tell("Rune Ward cancels %s" % str(FrontCards.get_card(int(ev.card_id)).name), "shield", BLUE)

		FrontSim.Ev.POWER:
			var p := int(ev.power)
			card = [FrontCards.C_BREACHER, FrontCards.C_BURST_TROOPER, FrontCards.C_LASER_SNIPER, FrontCards.C_RIOT_GUARD, FrontCards.C_FRAG, FrontCards.C_JUGGERNAUT,
				FrontCards.C_BREACHER, FrontCards.C_BURST_TROOPER, FrontCards.C_LASER_SNIPER, FrontCards.C_RIOT_GUARD, FrontCards.C_FRAG][p]
			view.hud.announce(FrontWarband.POWER_NAMES[p], "%s: %s" % [game.seat_name(game.target_seat), FrontWarband.power_text(p, view.band.heroes())], RED, 1.5)
			var tint: Color = TINTS[faction_look(card)]
			fx.bolt("fire" if p in [FrontWarband.Power.CINDER, FrontWarband.Power.COMETS] else "void", view.hud.crest(false), view.cast_point(false), lead, 1.6, -60.0)
			fx.light(view.cast_point(false), tint, 620, 1.4, 1.2)
			FrontSound.new_cause()
			FrontSound.play("rival")
			FrontSound.play("cast_void")
		FrontSim.Ev.CRY:
			var f := int(ev.faction)
			card = [FrontCards.C_FRAG, FrontCards.C_LASER_SNIPER, FrontCards.C_DROP_POD, FrontCards.C_RIOT_GUARD][f]
			view.hud.announce(FrontWarband.CRY_NAMES[f], "%s call%s it: %s" % [seat_word(hero(ev)), "" if hero(ev) == int(game.my_seat) else "s", FrontWarband.cry_text(f, view.band.heroes())], FrontCards.faction_light(f), 1.6)
			view.band.glow(hero(ev))
			for i in range(view.band.heroes()):
				fx.bolt("holy", view.band.plate(i).get_center(), view.cast_point(true), lead, 1.0, -50.0 + 40.0 * i)
			FrontSound.new_cause()
			FrontSound.play("surge")
		FrontSim.Ev.GIFT:
			var a := view.band.plate(hero(ev)).get_center()
			var b := view.band.plate(int(ev.to)).get_center()
			fx.bolt("holy", a, b, lead, 0.9, -110.0)
			view.band.glow(int(ev.to))
			var to_me := int(ev.to) == int(game.my_seat)
			tell("%s hand%s %s a card" % [seat_word(hero(ev)), "" if hero(ev) == int(game.my_seat) else "s", "you" if to_me else game.seat_name(int(ev.to))], "cards", FrontArt.GOLD_BRIGHT)
			FrontSound.play("card")

## A friend points at a unit or a lane.
func ping(by: int, is_own: bool, uid: int, row: int) -> void:
	var at := view.unit_pos_or_row(uid, is_own, row)
	var col: Color = game.hero_color(by)
	var hdr := Color(col.r * 2.2, col.g * 2.2, col.b * 2.2)
	for i in range(3):
		fx.bit(fx.add, "ring", at, Vector2.ONE * 40.0, hdr, 0.9, {"to": Vector2.ONE * 210.0, "wait": 0.22 * i})
	fx.light(at, hdr, 220, 0.9, 0.9)
	fx.say(at + Vector2(0, -48), "%s: %s" % [seat_word(by), "help here" if is_own else "strike here"], col.lightened(0.4), 20, "shield" if is_own else "target", 1.9)
	view.band.glow(by)
	FrontSound.play("mark", -3.0)

func impact(ev: Dictionary) -> void:
	var seat := int(ev.get("seat", -1))
	var is_mine: bool = seat == int(game.my_seat)
	var uid := int(ev.get("uid", -1))
	match int(ev.ev):
		FrontSim.Ev.PLAY:
			view.land()
			if int(FrontCards.get_card(card).kind) != FrontCards.Kind.UNIT:
				FrontSound.cry(card)
		FrontSim.Ev.SUMMON:
			_arrive(ev, is_mine)
		FrontSim.Ev.PASS:
			var c := view.hud.crest(is_mine)
			fx.ring(c, Color(1.6, 1.3, 0.8), 260)
			tell("%s: no more cards this round" % ("You pass" if hero(ev) == int(game.my_seat) else "%s passes" % seat_word(hero(ev))), "lock", FrontArt.GOLD)
			FrontSound.new_cause()
			if not (hero(ev) == int(game.my_seat) and game.pass_heard):
				FrontSound.play("pass")
			if hero(ev) == int(game.my_seat):
				game.pass_heard = false
		FrontSim.Ev.DAMAGE:
			_hit(ev, is_mine, uid)
		FrontSim.Ev.DESTROY:
			_kill(ev, is_mine, uid)
		FrontSim.Ev.BUFF:
			var at := spot(uid, is_mine)
			var n := int(ev.amount)
			var u := unit(uid)
			if u != null:
				u.changed(GREEN)
				u.lit_up(FrontFx.FIRE if FrontCards.base(card) == FrontCards.C_OVERCHARGE else FrontFx.LIFE)
			fx.ring(at + Vector2(0, 34), FrontFx.LIFE, 190, 0.5, true)
			fx.motes(at, FrontFx.LIFE, 8 + n * 2)
			fx.light(at, FrontFx.LIFE, 190, 0.7, 0.45)
			fx.say(at + Vector2(0, -34), "+%d" % n, GREEN, 28 + mini(n, 7) * 2, "up")
			_score(at, is_mine, n)
			match str(ev.why):
				"bloom": tell("Wild Bloom: %s arrives with +%d" % [named(uid), n], "bloom", GREEN)
				"grow": tell("%s grows: +%d every turn" % [named(uid), n], "up", GREEN)
				"hatch": tell("%s hatches: +%d!" % [named(uid), n], "seed", GREEN)
				"rest": tell("%s rests on the cards you kept: +%d" % [named(uid), n] if is_mine else "%s rests: +%d" % [named(uid), n], "paw", GREEN)
				"swap": tell("%s takes over the difference: +%d" % [named(uid), n], "scales", GREEN)
				"druid": tell("Archdruid lifts %s: +%d" % [named(uid), n], "up", GREEN)
				_: tell("%s gains +%d" % [named(uid), n], "up", GREEN)
			if FrontCards.base(card) != FrontCards.C_OVERCHARGE or str(ev.why) != "card":
				FrontSound.lift()
		FrontSim.Ev.SHIELD:
			var at := spot(uid, is_mine)
			fx.light(at, FrontFx.ICE, 200, 0.8, 0.5)
			fx.sparks(at, FrontFx.ICE, 10, 220)
			tell("%s is shielded: the next hit is blocked" % named(uid), "shield", BLUE)
			FrontSound.shield()
		FrontSim.Ev.HEX:
			_hex_lands(ev, is_mine)
		FrontSim.Ev.MORPH:
			var at := spot(uid, is_mine)
			fx.smoke(at, Color(0.16, 0.08, 0.26, 0.8), 6, 80)
			fx.motes(at, FrontFx.VOID, 18)
			fx.shock(at, 0.6)
			fx.light(at, FrontFx.VOID, 260, 1.1, 0.7)
			_score(at, is_mine, int(ev.unit.power))
		FrontSim.Ev.MOVE:
			var at := spot(uid, is_mine)
			fx.scraps("snow", at, Color(0.8, 0.94, 1.0), 10, 170, 13)
			fx.ring(at, FrontFx.ICE, 170)
			tell("%s is washed into the %s row" % [named(uid), ["Front", "Back"][int(ev.row)]], "wave", BLUE)
			FrontSound.play("swing", -4.0, 0.06)
		FrontSim.Ev.MERGE:
			fx.scraps("leaf", spot(uid, is_mine), Color(0.45, 0.85, 0.32), 14, 200, 13)
		FrontSim.Ev.TAKE:
			fx.motes(view.hud.crest(is_mine), FrontFx.VOID, 14)
			by_score(is_mine, "+1 card", Color("#e0b8ff"), "hand")
		FrontSim.Ev.BOUNCE:
			var at := spot(uid, is_mine)
			_pillar(at, FrontFx.FIRE, 1.3)
			fx.scraps("feather", at, Color(1.0, 0.55, 0.15), 18, 240, 14)
			by_score(is_mine, "+1 card", FrontArt.GOLD_BRIGHT, "bird")
			tell("%s rises from the ashes, back to %s hand" % [FrontCards.get_card(int(ev.card_id)).name, own_word(hero(ev))], "bird", Color("#ffb27a"))
			FrontSound.play("revive")
		FrontSim.Ev.SNARE:
			var r := view.row_rect(is_mine, 0)
			fx.shock(r.get_center(), 0.5)
			for i in range(5):
				fx.ring(Vector2(lerpf(r.position.x + 90, r.end.x - 60, i / 4.0), r.get_center().y), FrontFx.ICE, 150, 0.6, true)
			tell("A snare waits: %s next unit arrives with 1 Power" % own_word(seat), "hook", BLUE)
			FrontSound.play("mark")
		FrontSim.Ev.KEEP:
			var at := spot(uid, is_mine)
			_pillar(at, FrontFx.HOLY, 1.2)
			tell("%s stays for the next round with %d Power" % [named(uid), int(ev.keep)], "lock", FrontArt.GOLD_BRIGHT)
		FrontSim.Ev.BELL:
			var c := Vector2(view.size.x * 0.5, view.line_y)
			fx.ring(c, FrontFx.HOLY, 700, 0.9)
			fx.shock(c, 1.0, 0.8)
			fx.kick(8)
			tell("The Last Bell rings: %s may play only 1 more card" % ("you" if is_mine else seat_word(seat)), "bell", FrontArt.GOLD_BRIGHT)
			FrontSound.play("round")
		FrontSim.Ev.MARK:
			var at := spot(uid, is_mine)
			fx.ring(at, FrontFx.BLOOD, 200)
			fx.light(at, FrontFx.BLOOD, 200, 0.8)
			fx.say(at + Vector2(0, -40), "MARKED", RED, 22, "target")
			FrontSound.play("mark")
		FrontSim.Ev.STEAL:
			var at := spot(uid, int(ev.from_seat) == int(game.my_seat))
			fx.smoke(at, Color(0.16, 0.08, 0.26, 0.8), 8, 90)
			fx.motes(at, FrontFx.VOID, 16)
			fx.shock(at, 0.5)
			fx.say(at + Vector2(0, -44), "STOLEN", Color("#e0b8ff"), 26, "hand")
		FrontSim.Ev.CANCEL:
			var at := view.cast_point(not is_mine)
			fx.scraps("shard", at, Color(0.7, 0.92, 1.0), 26, 300, 16)
			fx.sparks(at, FrontFx.ICE, 26, 420)
			fx.shock(at, 0.8)
			fx.light(at, FrontFx.ICE, 360, 1.4, 0.7)
			fx.say(at, "CANCELLED", BLUE, 34, "shield", 1.4)
			fx.kick(6)
			FrontSound.play("ward")
		FrontSim.Ev.DRAW:
			var n := int(ev.count)
			by_score(is_mine, "+%d card%s" % [n, "" if n == 1 else "s"], FrontArt.GOLD_BRIGHT, "cards")
			tell("%s draw%s %d card%s" % [seat_word(hero(ev)), "" if hero(ev) == int(game.my_seat) else "s", n, "" if n == 1 else "s"], "cards", FrontArt.GOLD_BRIGHT)
			fx.motes(view.hud.crest(is_mine), FrontFx.HOLY, 14)
			if hero(ev) != int(game.my_seat):
				FrontSound.play("card")
		FrontSim.Ev.POWER:
			fx.kick(12)
			fx.split = 1.0
			fx.shock(view.cast_point(false), 1.0, 0.8)
			fx.ring(view.cast_point(false), FrontFx.BLOOD, 760, 0.8)
			FrontSound.play("land_heavy")
		FrontSim.Ev.CRY:
			fx.kick(9)
			fx.shock(view.cast_point(true), 1.0, 0.8)
			fx.ring(view.cast_point(true), TINTS[faction_look(card)], 820, 0.8)
			fx.motes(view.cast_point(true), TINTS[faction_look(card)], 40, 300, 160)
			FrontSound.play(FrontSound.LANDS[int(ev.faction)])
		FrontSim.Ev.GIFT:
			fx.say(view.band.plate(int(ev.to)).get_center() + Vector2(-140, 0), "+1 card", FrontArt.GOLD_BRIGHT, 20, "cards", 1.5)
		FrontSim.Ev.BREAK:
			var at := view.band.banner().get_center() + Vector2(0, 40)
			view.band.shake_bar()
			fx.scraps("shard", at, Color(1.0, 0.75, 0.4), 40, 420, 18)
			fx.sparks(at, FrontFx.HOLY, 40, 560)
			fx.shock(at, 1.0, 0.8)
			fx.light(at, FrontFx.HOLY, 620, 1.8, 1.0)
			fx.kick(9)
			var by := hero_by(ev)
			view.hud.announce("Power broken!", "%s shatter%s %s. The Warcry grows." % [by, "" if by == "You" else "s", FrontWarband.POWER_NAMES[int(ev.power)]], GREEN, 1.5)
			FrontSound.play("ward")
			FrontSound.play("smite")
		FrontSim.Ev.ROUND_END:
			var scores: Dictionary = ev.scores
			var diff := int(scores[game.my_seat]) - int(scores[game.target_seat]) if int(game.my_seat) >= 0 else 0
			view.surge_to(signf(diff) * 1.0)
			fx.kick(9)
			fx.split = 1.0
			fx.shock(Vector2(view.size.x * 0.5, view.line_y), 1.0, 0.8)
			for i in range(9):
				var at := Vector2(view.size.x * (0.14 + 0.09 * i), view.line_y)
				var way := Vector2(0, -signf(diff) if diff != 0 else -1.0)
				fx.sparks(at, view.side_glow(diff >= 0), 7, 520, way, 1.0)
				fx.smoke(at, Color(0.15, 0.12, 0.11, 0.5), 1, 130, 70)
				fx.light(at, view.side_glow(diff >= 0), 300, 0.45, 1.1)
			var lost := diff < 0
			FrontSound.play("round_loss" if lost else "round_win")
		FrontSim.Ev.MATCH_END:
			var first := int((ev.standings as Array)[0])
			var lost := int(game.my_seat) >= 0 and (first == int(game.target_seat) if game.coop else first != int(game.my_seat))
			FrontSound.play("match_loss" if lost else "match_win")

func hero_by(ev: Dictionary) -> String:
	var by := int(ev.get("who_by", -1))
	return seat_word(by) if by >= 0 else "Your army"

func _src_name(ev: Dictionary) -> String:
	match str(ev.get("why", "card")):
		"wildfire": return "Wildfire"
		"turret": return "Flame Tower"
		"explode": return "Fire Imp's blast"
		"snare": return "The snare"
		"cry": return "The Warcry"
		"power": return str(game.seat_name(game.target_seat))
	return str(FrontCards.get_card(card).get("name", "Strike"))

## Sends a hit on its way.
func _launch(ev: Dictionary, lead: float, to: Vector2) -> void:
	var look := look_of(ev)
	var from := source(ev)
	var src := unit(int(ev.get("src", -1)))
	FrontSound.launch(look, str(ev.why), int(ev.get("src", -1)))
	match str(ev.why):
		"wildfire":
			for i in range(9):
				fx.bit(fx.add, "flame", to + Vector2(randf_range(-46, 46), randf_range(26, 50)), Vector2(46, 78), FrontFx.FIRE, randf_range(0.3, 0.55), {"vel": Vector2(0, -130), "wait": lead * 0.4 + randf() * 0.12, "in": 0.06, "to": Vector2(18, 40)})
			return
		"turret", "explode":
			if src != null:
				src.lit_up(FrontFx.FIRE)
			fx.bolt("fire", from + Vector2(0, -26), to, lead, 0.7 if str(ev.why) == "turret" else 1.2, -120.0)
			if str(ev.why) == "explode":
				_blast(from, "fire", 1.1)
			return
	if look == "melee" and src != null and str(ev.why) == "card":
		src.lunge(to, lead)
		return
	var big := 0.75 + 0.14 * int(FrontCards.get_card(card).get("ops", [{}]).reduce(func(a: int, o: Dictionary) -> int: return maxi(a, int(o.get("dmg", 0))), 2))
	if look == "meteor":
		fx.bolt("fire", to + Vector2(-330, -420), to, lead, 1.45, 0.0)
		return
	if src != null:
		src.lit_up(TINTS[look])
	fx.bolt(look, from, to, lead, big, -34.0)

func _hit(ev: Dictionary, is_mine: bool, uid: int) -> void:
	var at := spot(uid, is_mine)
	var u := unit(uid)
	var from := source(ev)
	var look := look_of(ev)
	var why := str(ev.why)
	if bool(ev.blocked):
		if u != null:
			u.shield_hit()
		fx.scraps("shard", at, Color(0.6, 0.86, 1.0, 0.95), 16, 260, 13)
		fx.sparks(at, FrontFx.ICE, 18, 380)
		fx.ring(at, Color(0.7, 1.6, 3.0), 230)
		fx.shock(at, 0.5)
		fx.light(at, FrontFx.ICE, 250, 1.1)
		fx.say(at + Vector2(0, -30), "BLOCKED", BLUE, 24, "shield")
		fx.kick(3)
		tell("%s hits %s: the Shield breaks instead" % [_src_name(ev), named(uid)], "shield", BLUE)
		FrontSound.play("block", 0.0, 0.03)
		return
	var n := int(ev.amount)
	if u != null:
		u.struck(from, 0.6 + 0.2 * n)
		u.changed(RED)
	if look == "melee" and why == "card":
		var a := (at - from).angle()
		fx.bit(fx.add, "slash", at, Vector2(210, 210), Color(3.4, 2.4, 1.1), 0.26, {"rot": a + PI * 0.5 - 0.7, "spin": 5.0, "to": Vector2(250, 250)})
		fx.sparks(at, FrontFx.HOLY, 22, 460, at - from, 1.8)
		fx.glow(at, FrontFx.HOLY, 190, 0.25)
		fx.light(at, FrontFx.HOLY, 240, 1.0)
	else:
		_blast(at, "fire" if look == "meteor" else look, 0.5 + 0.16 * n + (0.3 if look == "meteor" else 0.0))
	fx.say(at + Vector2(0, -26), "-%d" % n, RED, 30 + mini(n, 8) * 2)
	if bool(ev.get("marked", false)):
		fx.say(at + Vector2(0, -56), "MARK +2", Color("#ff9aa2"), 16, "target")
	fx.kick(2.0 + n * 1.1)
	_score(at, is_mine, -n)
	match why:
		"snare": tell("%s is caught in the snare: -%d" % [named(uid), n], hit_icon(why), BLUE)
		"swap": tell("%s gives up %d Power" % [named(uid), n], hit_icon(why), RED)
		"wildfire": tell("Wildfire burns the strongest in %s row: %s -%d" % [own_word(int(ev.seat)), named(uid), n], hit_icon(why), Color("#ffb27a"))
		_: tell("%s hits %s for %d" % [_src_name(ev), named(uid), n], hit_icon(why), RED)
	FrontSound.hit(look, why, n)

func _kill(ev: Dictionary, is_mine: bool, uid: int) -> void:
	var at := spot(uid, is_mine)
	var look := look_of(ev)
	var tint: Color = TINTS[look]
	var nm := named(uid)
	if FrontCards.base(card) == FrontCards.C_BOUNTY and str(ev.why) == "card":
		_pillar(at, FrontFx.HOLY, 1.6)
		FrontSound.play("smite")
		_score(at, is_mine, -3)
	view.kill(uid, Color(tint.r * 1.3, tint.g * 1.3, tint.b * 1.3))
	fx.smoke(at, Color(0.13, 0.10, 0.10, 0.75), 7, 95, 95)
	fx.scraps("shard", at, Color(0.32, 0.24, 0.18), 14, 270, 15)
	fx.sparks(at, tint, 26, 480)
	fx.ring(at, tint, 300, 0.5)
	fx.scar(at + Vector2(0, 18), "scorch", Color(0.02, 0.015, 0.015, 0.85), 190, 9.0)
	fx.shock(at, 0.8)
	fx.light(at, tint, 330, 1.5, 0.7)
	fx.say(at + Vector2(0, 6), "DESTROYED", Color("#ffd9c4"), 22, "skull", 1.3)
	fx.kick(8)
	tell("%s destroyed!" % nm, "skull", RED)
	FrontSound.play("destroy", 0.0, 0.04)

func _arrive(ev: Dictionary, is_mine: bool) -> void:
	var uid := int(ev.uid)
	var u := unit(uid)
	var at := spot(uid, is_mine)
	var d := FrontCards.get_card(int(ev.card_id))
	var tint: Color = TINTS[faction_look(int(ev.card_id))]
	var heavy := clampf(int(ev.power) / 6.0, 0.5, 1.3) * (1.35 if bool(d.ace) else 1.0)
	if u != null:
		u.landed()
	for i in range(int(10 * heavy)):
		var s := -1.0 if i % 2 == 0 else 1.0
		fx.bit(fx.mix, "smoke", at + Vector2(s * 36, 44), Vector2.ONE * 30, Color(0.42, 0.36, 0.30, 0.5), randf_range(0.4, 0.8), {"vel": Vector2(s * randf_range(60, 250) * heavy, randf_range(-26, 12)), "drag": 3.2, "to": Vector2.ONE * 74 * heavy, "rot": randf() * TAU})
	fx.scar(at + Vector2(0, 24), "cracks", Color(0.01, 0.01, 0.01, 0.8), 210 * heavy, 6.0)
	fx.bit(fx.under_add, "cracks", at + Vector2(0, 24), Vector2(210, 151) * heavy, tint, 0.7)
	fx.ring(at + Vector2(0, 30), tint, 260 * heavy, 0.5, true)
	fx.sparks(at + Vector2(0, 40), tint, int(12 * heavy), 300, Vector2.UP, PI)
	fx.light(at, tint, 260 * heavy, 1.1, 0.6)
	if int(ev.card_id) == FrontCards.C_TROOPER_TOKEN or int(d.faction) == 2:
		fx.scraps("leaf", at, Color(0.45, 0.85, 0.32), 12, 200, 13)
	elif FrontCards.base(int(ev.card_id)) in [FrontCards.C_RECON_DRONE, FrontCards.C_GHOST_OP]:
		fx.scraps("feather", at, Color(0.13, 0.16, 0.27), 14, 230, 13)
	if FrontCards.base(card) == FrontCards.C_REPAIR_BAY:
		_pillar(at, FrontFx.HOLY, 1.3)
		FrontSound.play("revive")
		tell("Resurrect: %s returns to the Front" % str(d.name), "ankh", FrontArt.GOLD_BRIGHT)
	if bool(d.ace):
		fx.shock(at, 0.9)
		fx.bit(fx.add, "glint", at, Vector2.ONE * 380, tint, 0.4, {"to": Vector2.ONE * 120})
	fx.kick(4.5 * heavy)
	_score(at, is_mine, int(ev.power))
	FrontSound.land(d, int(ev.power))

func _blast(at: Vector2, look: String, power: float) -> void:
	var tint: Color = TINTS[look]
	fx.glow(at, Color(tint.r, tint.g, tint.b, 0.45), 230 * power, 0.26)
	fx.glow(at, Color(2.2, 2.0, 1.7, 0.8), 90 * power, 0.12)
	fx.ring(at, tint, 270 * power, 0.42)
	fx.light(at, tint, 330 * power, 1.5, 0.6)
	fx.sparks(at, tint, int(20 * power), 440 * power)
	if power > 0.9:
		fx.shock(at, minf(1.0, power * 0.6))
	match look:
		"fire":
			for i in range(int(12 * power)):
				var v := Vector2.from_angle(randf() * TAU) * randf_range(30, 170) * power
				fx.bit(fx.add, "smoke", at + v * 0.05, Vector2.ONE * 40 * power, Color(2.6, 0.75, 0.14), randf_range(0.22, 0.45), {"vel": v, "drag": 3.0, "rot": randf() * TAU, "to": Vector2.ONE * 100 * power, "fade": Color(0.7, 0.05, 0.0, 0.0)})
			fx.smoke(at, Color(0.10, 0.08, 0.08, 0.6), int(5 * power), 90 * power, 70)
			fx.scar(at + Vector2(0, 16), "scorch", Color(0.02, 0.012, 0.01, 0.8), 170 * power, 7.0)
			fx.bit(fx.under_add, "scorch", at + Vector2(0, 16), Vector2(150, 108) * power, Color(1.8, 0.4, 0.05, 0.8), 1.4)
		"ice":
			fx.scraps("shard", at, Color(0.72, 0.93, 1.0), int(16 * power), 270, 17)
			fx.scraps("snow", at, Color(0.9, 0.98, 1.0), int(12 * power), 150, 13)
			fx.smoke(at, Color(0.62, 0.80, 0.95, 0.35), int(5 * power), 80 * power, 50)
			fx.scar(at + Vector2(0, 16), "scorch", Color(0.72, 0.90, 1.0, 0.55), 170 * power, 5.0)
		"void":
			fx.smoke(at, Color(0.14, 0.05, 0.24, 0.75), int(8 * power), 90 * power, 60)
			fx.motes(at, FrontFx.VOID, int(14 * power))
		"life":
			fx.scraps("leaf", at, Color(0.45, 0.85, 0.32), int(14 * power))
		_:
			fx.motes(at, tint, int(12 * power))

## Light from the sky onto one unit.
func _pillar(at: Vector2, tint: Color, power: float) -> void:
	for i in range(3):
		fx.bit(fx.add, "streak", at + Vector2((i - 1) * 9, -210), Vector2(560, 150.0 * power / (1 + i)), Color(tint, 0.9), 0.55 + 0.1 * i, {"rot": PI * 0.5, "to": Vector2(640, 24), "in": 0.05})
	fx.bit(fx.add, "glow", at + Vector2(0, 30), Vector2(260, 110) * power, tint, 0.6)
	fx.light(at, tint, 380, 1.8, 0.8)
	fx.motes(at + Vector2(0, 30), tint, 22, 40, 150)
	fx.shock(at, 0.6)
	fx.flash = Color(tint.r, tint.g, tint.b, 0.05)

func _hex_wave(r: Rect2, hex: int, lead: float) -> void:
	var look: String = ["", "fire", "ice", "life", "holy"][hex]
	var tint: Color = TINTS[look]
	var c := r.get_center()
	for i in range(13):
		for s: float in [-1.0, 1.0]:
			var at := Vector2(c.x + s * i / 12.0 * r.size.x * 0.48, c.y + randf_range(-0.35, 0.35) * r.size.y)
			var w := lead * i / 12.0
			fx.bit(fx.add, "glow", at, Vector2.ONE * 130, Color(tint.r, tint.g, tint.b, 0.35), 0.45, {"wait": w, "in": 0.08, "to": Vector2.ONE * 40})
			match hex:
				FrontCards.Hex.NAPALM: fx.bit(fx.add, "flame", at, Vector2(50, 90), FrontFx.FIRE, 0.6, {"wait": w, "vel": Vector2(0, -90), "in": 0.06})
				FrontCards.Hex.EMP: fx.bit(fx.mix, "snow", at, Vector2.ONE * 24, Color(0.9, 0.98, 1), 0.9, {"wait": w, "vel": Vector2(s * 60, -20), "spin": 3.0, "in": 0.1})
				FrontCards.Hex.HASTE: fx.bit(fx.mix, "leaf", at, Vector2.ONE * 18, Color(0.45, 0.85, 0.32), 0.9, {"wait": w, "vel": Vector2(s * 40, -60), "spin": 3.0, "rot": randf() * TAU, "in": 0.1})
				_: fx.bit(fx.add, "glint", at, Vector2.ONE * 60, FrontFx.HOLY, 0.6, {"wait": w, "in": 0.1})
	fx.light(c, tint, 520, 1.3, lead + 0.7)

func _hex_lands(ev: Dictionary, is_mine: bool) -> void:
	var r := view.row_rect(is_mine, int(ev.row))
	var hex := int(ev.hex)
	if hex == FrontCards.Hex.NONE:
		fx.shock(r.get_center(), 0.5)
		tell("The weather clears", "moon", Color("#d6a8ff"))
		return
	var col: Color = [Color.WHITE, Color("#ffb27a"), BLUE, GREEN, FrontArt.GOLD_BRIGHT][hex]
	var row := "%s %s row" % [own_word(int(ev.seat)), ["Front", "Back"][int(ev.row)]]
	fx.say(r.get_center() + Vector2(0, 8), FrontCards.HEX_NAMES[hex], col, 34, FrontArt.hex_icon(hex), 1.7)
	fx.kick(5)
	fx.shock(r.get_center(), 0.7)
	tell([
		"", "Wildfire on %s: its strongest unit burns for 1 every turn", "Blizzard on %s: every unit there is 2 weaker",
		"Wild Bloom on %s: units played there arrive with +1", "Sanctuary on %s: shielded units there get +2"][hex] % row, FrontArt.hex_icon(hex), col)

## Power is points: it visibly flows into, or bleeds out of, the score it belongs to.
func _score(at: Vector2, is_mine: bool, n: int) -> void:
	var to := view.hud.crest(is_mine)
	for i in range(clampi(absi(n), 1, 7)):
		fx.bolt("good" if n > 0 else "bad", at + Vector2(randf_range(-22, 22), randf_range(-22, 22)), to, 0.42 + 0.05 * i, 0.26, randf_range(-90, 60),
			view.hud.bump.bind(is_mine, n) if i == 0 else Callable(), 0.04 * i)
