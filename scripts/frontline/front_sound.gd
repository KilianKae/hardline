class_name FrontSound
extends RefCounted
## Which sound belongs to what on the Frontline table. The files are already mixed against
## each other and the music (LOUD in tools/gen_frontline_sfx.py), so most play as they are.

const TAKES := {"card": 3, "hit_blade": 3, "destroy": 2}  # never the same take twice in a row
const LANDS := ["land_suns", "land_tides", "land_leaves", "land_stars"]
const WEATHER := ["clear", "wildfire", "blizzard", "bloom", "sanctuary"]
const CRIES := {
	FrontCards.C_SMG_RUNNER: "wolf", FrontCards.C_SQUAD_CAPTAIN: "wolf", FrontCards.C_DROP_POD: "wolf",
	FrontCards.C_RECON_DRONE: "raven", FrontCards.C_ROCKET_TROOPER: "dragon", FrontCards.C_PHOENIX: "dragon",
}
const LIFT_STEPS := 6
const LIFT_GAP_MS := 900      # buffs closer than this climb the harp together
const HEAVY_POWER := 7

static var _take := {}
static var _lift := 0
static var _lift_at := -LIFT_GAP_MS
static var _heard := {}       # causes already heard during this card

static func play(what: String, db := 0.0, jitter := 0.0) -> void:
	if TAKES.has(what):
		var k := (int(_take.get(what, 0)) + 1 + randi() % (int(TAKES[what]) - 1)) % int(TAKES[what])
		_take[what] = k
		what = "%s_%d" % [what, k + 1]
	Audio.flat("front_" + what, db, jitter)

## A new card or a pass: everything it causes is new again.
static func new_cause() -> void:
	_heard.clear()

## Full voice for the first of several from one cause, the rest underneath it.
static func _again(key: String, db: float) -> float:
	if _heard.has(key):
		return db
	_heard[key] = true
	return 0.0

static func land(d: Dictionary, power: int) -> void:
	play(LANDS[clampi(int(d.faction), 0, 3)], 0.0, 0.04)
	if bool(d.ace) or power >= HEAVY_POWER:
		play("land_heavy")
	cry(int(d.id))

static func cry(card_id: int) -> void:
	if CRIES.has(FrontCards.base(card_id)):
		play(CRIES[FrontCards.base(card_id)], 0.0, 0.03)

## A strike setting off; it swells into the hit.
static func launch(look: String, why: String, src: int) -> void:
	if why == "wildfire":
		play("burn", 0.0, 0.05)
	elif why == "explode":
		if _again("explode%d" % src, -99.0) == 0.0:
			play("explode")
	else:
		play({"melee": "swing", "fire": "cast_fire", "meteor": "cast_fire", "ice": "cast_ice", "feather": "cast_ice", "void": "cast_void"}.get(look, "swing"),
			_again("launch%d" % src, -6.0), 0.04)

## The strike landing: harder hits are louder.
static func hit(look: String, why: String, amount: int) -> void:
	var db := minf(0.0, amount - 4.0)
	if why in ["wildfire", "explode"]:
		db -= 4.0  # the flames themselves are already heard
	play({"fire": "hit_fire", "meteor": "hit_fire", "ice": "hit_ice", "feather": "hit_ice", "void": "hit_void"}.get(look, "hit_blade"), db, 0.05)

static func lift() -> void:
	var now := Time.get_ticks_msec()
	_lift = mini(_lift + 1, LIFT_STEPS) if now - _lift_at < LIFT_GAP_MS else 1
	_lift_at = now
	play("buff_%d" % _lift)

static func shield() -> void:
	play("shield", _again("shield", -5.0))

static func weather(hex: int) -> void:
	play(WEATHER[hex], _again("weather%d" % hex, -8.0))
