class_name Games
extends RefCounted
## Every game besides the shooter that Hardline's GAMES hub offers.
##
## To add a game: append one entry to LIST. Fields:
## - id: the WELCOME `game` its host sends, its LAN beacon tag and
##   `Settings.last_game` (the game played last opens at start-up).
## - title, blurb, players, color: the hub card.
## - menu: the game's own menu scene (it needs a way back to Hardline:
##   `get_tree().change_scene_to_file("res://scenes/main.tscn")` after setting
##   `Settings.last_game = "shooter"`).
## - scene: the scene a client joining that game's host from Hardline's JOIN
##   list opens.
## - join_title: how the JOIN list names that game's hosts.
## - flag (optional): the command-line flag that opens its menu at start-up
##   (games added before this registry handle their own flags).
##
## Network message ids: each game owns a block in `scripts/net/proto.gd`
## (see RESERVED_IDS) so games built in parallel never collide.

const LIST := [
	{"id": "race", "title": "SKIDLINE", "blurb": "Top-down kart racing with items and drift boosts.",
		"players": "1-8", "color": "#3ae0d8", "menu": "res://scenes/race_menu.tscn",
		"scene": "res://scenes/race.tscn", "join_title": "Skidline race"},
	{"id": "tilt", "title": "TILTLINE", "blurb": "A 3D steel-ball arcade machine: raise the rod, sink the stars.",
		"players": "1-8", "color": "#ffc93a", "menu": "res://scenes/tilt_menu.tscn",
		"scene": "res://scenes/tilt.tscn", "join_title": "Tiltline arcade"},
	{"id": "keep", "title": "KEEPLINE", "blurb": "Four keeps, one ward each. Last keep standing wins.",
		"players": "2-4", "color": "#ff8a3d", "menu": "res://scenes/keep_menu.tscn",
		"scene": "res://scenes/keep.tscn", "join_title": "Keepline"},
	{"id": "pitline", "title": "PITLINE", "blurb": "Tilt-maze duel: two knobs, a steel ball, a board of holes.",
		"players": "1-4", "color": "#e0b97a", "menu": "res://scenes/pitline_menu.tscn",
		"scene": "res://scenes/pitline.tscn", "join_title": "Pitline maze"},
	{"id": "marble", "title": "DROPLINE", "blurb": "Isometric marble racing with no rails. Bump rivals off.",
		"players": "1-8", "color": "#7ad8ff", "menu": "res://scenes/marble_menu.tscn",
		"scene": "res://scenes/marble.tscn", "join_title": "Dropline marbles"},
	{"id": "president", "title": "CROWNLINE", "blurb": "Climbing card game: beat the pile or pass. First out is President, last is Scum.",
		"players": "3-8", "color": "#b48cff", "menu": "res://scenes/president_menu.tscn",
		"scene": "res://scenes/president.tscn", "join_title": "Crownline table", "flag": "--president"},
]

## Message id blocks in `Proto`, by game id. New games take the next free one.
const RESERVED_IDS := {
	"shooter": "1-79", "race": "80-99", "tilt": "100-119", "pitline": "120-139",
	"marble": "140-159", "keep": "160-179",
	"stack": "180-199", "pull": "200-219", "dice": "220-239", "slap": "240-259",
	"president": "260-279", "sumo": "280-299", "golf": "300-319", "artillery": "320-339",
}

static var _launch_taken := false

static func by_id(id: String) -> Dictionary:
	for g: Dictionary in LIST:
		if g.id == id:
			return g
	return {}

## The scene a WELCOME with this `game` opens ("" for the shooter's arena).
static func scene_for(id: String) -> String:
	return str(by_id(id).get("scene", ""))

static func join_title(id: String) -> String:
	return str(by_id(id).get("join_title", id.capitalize()))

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
