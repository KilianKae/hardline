class_name StackCurses
extends RefCounted
## Hexes a clean builder sends a rival. Each clean placement (the piece came
## to rest flat and nothing fell) fills a pip; a full meter (PIPS) rolls a hex, and
## sending it puts it on the rival's tower:
## - FROST: their next piece is glazed ice (almost no friction).
## - BLOAT: their next piece is half again as big (and heavier).
## - GUST: six seconds of side wind on their piece in play and loose blocks.
## - RUSH: their next three pieces fall at well over twice the speed.
## - MORTAR (self): your next piece lands with heavy mortar grip.
## - CLEANSE (self): clears pending hexes/wind and shields your tower briefly.

const NONE := -1
const FROST := 0
const BLOAT := 1
const GUST := 2
const RUSH := 3
const MORTAR := 4
const CLEANSE := 5
const COUNT := 6
const NAMES := ["FROST", "BLOAT", "GUST", "RUSH", "MORTAR", "CLEANSE"]
const BLURBS := [
	"next piece is ice",
	"next piece is huge",
	"six seconds of wind",
	"three fast pieces",
	"next piece locks with mortar grip",
	"clears pending hexes & wind",
]
## What sending one does, said to the sender the first time they hold it.
const SEND_BLURBS := [
	"turns a rival's next piece to ice",
	"makes a rival's next piece huge",
	"blows wind on a rival for 6 s",
	"drops a rival's next 3 pieces fast",
	"cements your next piece solidly",
	"clears pending hexes & wind on your tower",
]
const COLORS := [
	Color("#9fe8ff"),
	Color("#d77bff"),
	Color("#c8f0d0"),
	Color("#ff7a4a"),
	Color("#f5d782"),
	Color("#7ef2d4"),
]
## Clean placements to fill the meter.
const PIPS := 5

static func is_self(kind: int) -> bool:
	return kind == MORTAR or kind == CLEANSE

static func name_of(kind: int) -> String:
	return NAMES[kind] if kind >= 0 and kind < COUNT else ""

static func color_of(kind: int) -> Color:
	return COLORS[kind] if kind >= 0 and kind < COUNT else Color.WHITE
