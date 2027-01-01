class_name Games
extends RefCounted
## Every game in the collection: the start screen (scripts/ui/games_hub.gd)
## shows one card per entry of LIST, in this order, and the party
## (scripts/net/party.gd) starts them for everyone.
##
## To add a game: append one entry to LIST. Fields:
## - id: the WELCOME `game` its host sends, its LAN beacon tag and
##   `Settings.last_game`.
## - title, blurb (what you do, one sentence), win (how to win, one line),
##   players ("1-8": the party will not start it with more people than the
##   upper number), color: the start screen card.
## - menu: the game's own menu scene. Its "◂  ALL GAMES" goes to `START`,
##   which focuses that game's card (the one whose menu or scene was open).
## - scene: the game scene. A party host opens it directly (with the setup
##   last chosen in the game's menu), and every client joining that game's
##   host opens it from its WELCOME's `game`.
## - join_title: how JOIN lists name that game's hosts.
## - flag (optional): the command-line flag that opens its menu at start-up
##   (games added before this registry handle their own flags).
## - preview (optional): a script (extends Control, draws in `_draw`, may
##   animate in `_process`) for the card's picture; without one the card
##   gets a generated vignette in the game's colour.
##
## THE PARTY HOOK (one line per game). The party keeps one Net session for
## every game: a game scene must host only `if not Net.active()` (as every
## scene here does) and answer HELLO with WELCOME as always, and its "leave"
## function must start with
##
##     if Party.leave_game():
##         return
##
## (in a party the host takes everyone back to the party view; a member
## leaves the party). Optional: name the pause menu's leave button with
## `Party.leave_label("LEAVE RACE")`. The results / rematch screen also needs a way back in
## a party; one line in the scene's `_ready` adds the shared bar (scripts/ui/party_exit_bar.gd):
##
##     PartyExitBar.attach(self, func() -> bool: return <results / podium / vote is up>)
##
## (party host: a BACK TO THE PARTY button, Backspace or pad View; member: who picks next).
## A game drawing its own button instead uses `Party.can_end_game()`, `Party.end_game()`,
## `Party.BACK_LABEL` and `Party.wait_note()`. Nothing else: a party host that opens the game's menu
## and presses any host button starts it for the party (Net.host_lan and
## host_steam reuse the party's connection then).
##
## Network message ids: each game owns a block in `scripts/net/proto.gd`
## (see RESERVED_IDS) so games built in parallel never collide.

const LIST := [
	{"id": "shooter", "title": "HARDLINE", "blurb": "Top-down arena shooter: dash, frag, grab the power weapons.",
		"win": "Most frags at the limit, or hold the hill, or climb the gun ladder.",
		"players": "1-8", "color": "#ff5a4a", "menu": "res://scenes/main.tscn",
		"scene": "res://scenes/arena.tscn", "join_title": "Hardline match", "preview": "res://scripts/game/shooter_preview.gd"},
	{"id": "race", "title": "SKIDLINE", "blurb": "Top-down kart racing with items and drift boosts.",
		"win": "First across the line after the last lap. Cups add up points.",
		"players": "1-8", "color": "#3ae0d8", "menu": "res://scenes/race_menu.tscn",
		"scene": "res://scenes/race.tscn", "join_title": "Skidline race", "preview": "res://scripts/race/race_preview.gd"},
	{"id": "tilt", "title": "TILTLINE", "blurb": "Two motors tilt a rod: roll a steel ball up into the lit hole.",
		"win": "Best score when every ball is gone or the clock runs out.",
		"players": "1-8", "color": "#ffc93a", "menu": "res://scenes/tilt_menu.tscn",
		"scene": "res://scenes/tilt.tscn", "join_title": "Tiltline arcade", "preview": "res://scripts/tilt/tilt_preview.gd"},
	{"id": "keep", "title": "KEEPLINE", "blurb": "Paddle-ball: guard your heart, smash the other keeps open.",
		"win": "Last keep standing takes the round; best of 3 or 5.",
		"players": "2-8", "color": "#ff5cf0", "menu": "res://scenes/keep_menu.tscn",
		"scene": "res://scenes/keep.tscn", "join_title": "Keepline", "preview": "res://scripts/keep/keep_preview.gd"},
	{"id": "pitline", "title": "PITLINE", "blurb": "Tilt-maze race: tilt your board, steer a steel ball round the holes.",
		"win": "Roll through 1, 2, 3, then into the cup. First in wins.",
		"players": "1-8", "color": "#e0b97a", "menu": "res://scenes/pitline_menu.tscn",
		"scene": "res://scenes/pitline.tscn", "preview": "res://scripts/pitline/pit_preview.gd", "join_title": "Pitline maze"},
	{"id": "marble", "title": "DROPLINE", "blurb": "No-rails marble racing on a new course every race. Bump rivals off.",
		"win": "Most points after the last course (10-8-6-5... by place).",
		"players": "1-8", "color": "#7ad8ff", "menu": "res://scenes/marble_menu.tscn",
		"scene": "res://scenes/marble.tscn", "join_title": "Dropline marbles", "preview": "res://scripts/marble/marble_preview.gd"},
	{"id": "stack", "title": "TEETERLINE", "blurb": "Wobbly physics tower race. Stack, survive, hex the leader.",
		"win": "Race: hold the ribbon 3 s. Survival: last tower up.",
		"players": "1-8", "color": "#ffb86b", "menu": "res://scenes/stack_menu.tscn",
		"scene": "res://scenes/stack.tscn", "join_title": "Teeterline towers", "flag": "--stack",
		"preview": "res://scripts/stack/stack_preview.gd"},
	{"id": "pull", "title": "TIMBERLINE", "blurb": "One timber tower, everyone's turn: pull a block, stack it on top.",
		"win": "Topple it and you lose the round. Fewest topples wins.",
		"players": "1-8", "color": "#8fd16a", "menu": "res://scenes/pull_menu.tscn",
		"scene": "res://scenes/pull.tscn", "join_title": "Timberline tower", "flag": "--pull",
		"preview": "res://scripts/pull/pull_preview.gd"},
	{"id": "dice", "title": "BLUFFLINE", "blurb": "Liar's dice: bid on the dice under every cup, or call the bluff.",
		"win": "Lose a die for every wrong call. Last player with dice wins.",
		"players": "2-8", "color": "#ff6f61", "menu": "res://scenes/dice_menu.tscn",
		"scene": "res://scenes/dice.tscn", "join_title": "Bluffline table", "flag": "--dice",
		"preview": "res://scripts/dice/dice_preview.gd"},
	{"id": "slap", "title": "SLAPLINE", "blurb": "Cards flip, hands fly: slap a jack, pair or sandwich to take the pile.",
		"win": "A wrong slap costs a card. Last player holding cards wins.",
		"players": "2-8", "color": "#ff4d6d", "menu": "res://scenes/slap_menu.tscn",
		"scene": "res://scenes/slap.tscn", "join_title": "Slapline table", "flag": "--slap",
		"preview": "res://scripts/slap/slap_preview.gd"},
	{"id": "president", "title": "CROWNLINE", "blurb": "Beat the pile or pass. First out is President, last out is Scum.",
		"win": "Go out first to be President. Most points after 5 rounds wins.",
		"players": "3-8", "color": "#b48cff", "menu": "res://scenes/president_menu.tscn",
		"scene": "res://scenes/president.tscn", "join_title": "Crownline table", "flag": "--president",
		"preview": "res://scripts/president/pres_preview.gd"},
	{"id": "sumo", "title": "EDGELINE", "blurb": "Sumo marbles: shove rivals off a crumbling ring, new every round.",
		"win": "Last marble on the ring takes the round. First to 3, 5 or 7 wins.",
		"players": "2-8", "color": "#ff7a4a", "menu": "res://scenes/sumo_menu.tscn",
		"scene": "res://scenes/sumo.tscn", "join_title": "Edgeline sumo", "flag": "--sumo",
		"preview": "res://scripts/sumo/sumo_preview.gd"},
	{"id": "golf", "title": "PUTTLINE", "blurb": "Mini golf where everyone putts at once. Knock rivals off line.",
		"win": "Fewest strokes over the course wins.",
		"players": "1-8", "color": "#5fd38a", "menu": "res://scenes/golf_menu.tscn",
		"scene": "res://scenes/golf.tscn", "join_title": "Puttline golf", "flag": "--golf",
		"preview": "res://scripts/golf/golf_preview.gd"},
	{"id": "artillery", "title": "ARCLINE", "blurb": "Turn-based artillery on crumbling hills. Mind the wind.",
		"win": "Last cannon standing takes the round. First to 3 wins.",
		"players": "2-8", "color": "#ffb35a", "menu": "res://scenes/artillery_menu.tscn",
		"scene": "res://scenes/artillery.tscn", "join_title": "Arcline artillery", "flag": "--artillery",
		"preview": "res://scripts/artillery/arc_preview.gd"},
	{"id": "swerve", "title": "SWERVELINE", "blurb": "Steer a line that never stops. Cut your rivals off.",
		"win": "A point per rival out first, +1 if they hit your trail.",
		"players": "2-8", "color": "#3af0ff", "menu": "res://scenes/swerve_menu.tscn",
		"scene": "res://scenes/swerve.tscn", "join_title": "Swerveline", "flag": "--swerve",
		"preview": "res://scripts/swerve/swerve_preview.gd"},
	{"id": "frontline", "title": "FRONTLINE", "blurb": "Fantasy card battles: march on the Hollow King together, or duel each other.",
		"win": "Win two of three rounds. Know when to pass.",
		"players": "1-8", "color": "#ff9f43", "menu": "res://scenes/frontline_menu.tscn",
		"scene": "res://scenes/frontline.tscn", "join_title": "Frontline table", "flag": "--frontline",
		"preview": "res://scripts/frontline/front_preview.gd"},
	{"id": "feud", "title": "FEUDLINE", "blurb": "Medieval real-time war: grow farms, raise armies, take the spoils.",
		"win": "Bring down the enemy Lords: alone, 1 v 1, or in teams up to 3 v 3.",
		"players": "1-6", "color": "#e8c37a", "menu": "res://scenes/feud_menu.tscn",
		"scene": "res://scenes/feud.tscn", "join_title": "Feudline war", "flag": "--feud",
		"preview": "res://scripts/feud/feud_preview.gd"},
	{"id": "belt", "title": "BELTLINE", "blurb": "Belt metal to bot factories and towers. Wrecks pay.",
		"win": "Wreck the enemy core before yours falls.",
		"players": "1-8", "color": "#d3e04a", "menu": "res://scenes/belt_menu.tscn",
		"scene": "res://scenes/belt.tscn", "join_title": "Beltline war", "flag": "--belt",
		"preview": "res://scripts/belt/belt_preview.gd"},
]

## Message id blocks in `Proto`, by game id. New games take the next free one.
const RESERVED_IDS := {
	"shooter": "1-79", "race": "80-99", "tilt": "100-119", "pitline": "120-139",
	"marble": "140-159", "keep": "160-179",
	"stack": "180-199", "pull": "200-219", "dice": "220-239", "slap": "240-259",
	"president": "260-279", "sumo": "280-299", "golf": "300-319", "artillery": "320-339",
	"party": "340-359", "swerve": "360-379", "frontline": "380-399", "feud": "401-419",
	"belt": "420-439",
}

## The start screen, which is also the party view.
const START := "res://scenes/games_hub.tscn"

static var _launch_taken := false

static func by_id(id: String) -> Dictionary:
	for g: Dictionary in LIST:
		if g.id == id:
			return g
	return {}

## The scene a WELCOME with this `game` opens ("" or "shooter" for the
## shooter's arena, "party" for the start screen's party view).
static func scene_for(id: String) -> String:
	if id == "party":
		return START
	if id == "":
		return ""
	return str(by_id(id).get("scene", ""))

static func join_title(id: String) -> String:
	if id == "party":
		return "Party"
	return str(by_id(id).get("join_title", id.capitalize()))

## The most players a game seats ("2-4" -> 4; unknown: Net.MAX_PLAYERS).
static func max_players(id: String) -> int:
	if id == "frontline" and FrontConfig.warband:
		return FrontWar.MAX_HEROES  # the next table is a campaign
	var p := str(by_id(id).get("players", ""))
	var top := p.get_slice("-", p.get_slice_count("-") - 1).strip_edges()
	return top.to_int() if top.is_valid_int() and top.to_int() > 0 else 8

## Why a party of `n` cannot play this game ("" when it fits).
static func too_many(id: String, n: int) -> String:
	var top := max_players(id)
	if n <= top:
		return ""
	if id == "frontline" and FrontConfig.warband:
		return "A Frontline campaign seats %d: the party has %d. Change the setup to play duels." % [top, n]
	return "%s seats %d: the party has %d." % [str(by_id(id).get("title", id)).capitalize(), top, n]

## The id of the registry game whose `flag` is on the command line, once
## (later calls return ""), or "" if none was given.
static func take_launch() -> String:
	var id := wants_launch()
	if id != "":
		_launch_taken = true
	return id

## Like take_launch, without using it up.
static func wants_launch() -> String:
	if _launch_taken:
		return ""
	var args := OS.get_cmdline_user_args()
	for g: Dictionary in LIST:
		if g.has("flag") and str(g.flag) in args:
			return str(g.id)
	return ""

## Whether `id` is a registry game with its own `flag` handling here.
static func handles_start(id: String) -> bool:
	return by_id(id).has("flag")
