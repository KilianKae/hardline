extends RefCounted
## The maps the menu offers: every res://maps/<id>.txt, with the optional
## metadata lines a map file may start with:
##   ; name: Foundry
##   ; players: 2-8
##   ; modes: ffa,tdm,koth

const DIR := "res://maps/"
## Settings.map_name for "pick one at random when the match starts".
const RANDOM := "random"

## [{id, name, players, modes: PackedStringArray}] sorted by name.
static func all() -> Array:
	var out: Array = []
	for f in DirAccess.get_files_at(DIR):
		var file := f.trim_suffix(".remap")
		if file.get_extension() != "txt":
			continue
		out.append(info(file.get_basename()))
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a.name) < str(b.name))
	return out

static func exists(id: String) -> bool:
	return id != "" and FileAccess.file_exists(DIR + id + ".txt")

## Metadata of one map; name falls back to the capitalised id.
static func info(id: String) -> Dictionary:
	var d := {"id": id, "name": id.capitalize(), "players": "", "modes": PackedStringArray()}
	var f := FileAccess.open(DIR + id + ".txt", FileAccess.READ)
	if f == null:
		return d
	while not f.eof_reached():
		var line := f.get_line().strip_edges()
		if line == "":
			continue
		if not line.begins_with(";"):
			break
		var body := line.substr(1).strip_edges()
		var colon := body.find(":")
		if colon < 0:
			continue
		var key := body.substr(0, colon).strip_edges().to_lower()
		var value := body.substr(colon + 1).strip_edges()
		match key:
			"name":
				if value != "":
					d.name = value
			"players": d.players = value
			"modes":
				var modes := PackedStringArray()
				for m in value.split(",", false):
					modes.append(m.strip_edges().to_lower())
				d.modes = modes
	return d

static func display_name(id: String) -> String:
	if id == RANDOM:
		return "Random"
	return str(info(id).name) if exists(id) else id.capitalize()

## A random map id, preferring maps made for `mode` (when they say).
static func pick_random(mode := "") -> String:
	var maps := all()
	if maps.is_empty():
		return "arena"
	var fitting: Array = []
	for m: Dictionary in maps:
		var modes: PackedStringArray = m.modes
		if mode == "" or modes.is_empty() or modes.has(mode):
			fitting.append(m)
	var pool: Array = fitting if not fitting.is_empty() else maps
	return str((pool[randi() % pool.size()] as Dictionary).id)

## A map id the arena can load: "random" (or a missing map) picks one.
static func resolve(id: String, mode := "") -> String:
	if id == RANDOM or not exists(id):
		return pick_random(mode)
	return id
