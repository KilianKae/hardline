class_name SlapRules
extends RefCounted
## Slapline's cards and slap patterns, shared by the host and every peer.
##
## A card is an int 0..51: suit = card / 13 (SUNS, TIDES, LEAVES, STARS),
## rank = card % 13 + 1 (1 ace, 11 jack, 12 queen, 13 king). Two decks just
## repeat the values. Patterns look at the face-up run of the current pile
## in flip order (the last card is the top); penalty cards lie face down
## under the pile and never count.

const JACK := 1
const PAIR := 2
const SANDWICH := 4
const TENS := 8
const RUN := 16
const ROYALS := 32
const CHALLENGE := 64

## Rule sets the host can pick (CUSTOM GAME).
const SETS := {
	"classic": JACK | PAIR | SANDWICH,
	"jacks": JACK,
	"wild": JACK | PAIR | SANDWICH | TENS | RUN | ROYALS,
	"ratscrew": PAIR | SANDWICH | CHALLENGE,
}
const SET_ORDER := ["classic", "wild", "ratscrew", "jacks"]
const SET_NAMES := {
	"classic": "Classic: jack, pair, sandwich",
	"wild": "Wild: + tens, runs, royals",
	"ratscrew": "Face-Card Challenge: A=4 K=3 Q=2 J=1",
	"jacks": "Jacks only",
}

## When several match, the callout names the first in this order.
const PRIORITY := [PAIR, SANDWICH, RUN, ROYALS, TENS, JACK]
const NAMES := {JACK: "JACK", PAIR: "PAIR", SANDWICH: "SANDWICH", TENS: "TENS", RUN: "RUN", ROYALS: "ROYALS", CHALLENGE: "CHALLENGE"}
## One-line explanations (HUD rule chips, HOW TO PLAY).
const HELP := {
	JACK: "a jack on top",
	PAIR: "two of a rank in a row",
	SANDWICH: "same rank, one between",
	TENS: "top two add up to 10",
	RUN: "3 in a row, up or down",
	ROYALS: "a king beside a queen",
}
## Example cards for each rule's chip (ranks, top last).
const EXAMPLE := {JACK: [11], PAIR: [7, 7], SANDWICH: [5, 9, 5], TENS: [3, 7], RUN: [4, 5, 6], ROYALS: [12, 13]}
const COLORS := {JACK: Color("#ffd23a"), PAIR: Color("#ff4d6d"), SANDWICH: Color("#3ae0d8"), TENS: Color("#9b7bff"),
	RUN: Color("#5ee06a"), ROYALS: Color("#ff9a3c"), CHALLENGE: Color("#ffd23a")}

const SUITS := ["SUNS", "TIDES", "LEAVES", "STARS"]
const SUIT_COLORS := [Color("#ff6a3d"), Color("#3a9cff"), Color("#34c46a"), Color("#e8b520")]
const RANK_TEXT := ["", "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K"]

static func rank(card: int) -> int:
	return posmod(card, 13) + 1

static func suit(card: int) -> int:
	return posmod(card, 52) / 13

static func card_name(card: int) -> String:
	return "%s of %s" % [RANK_TEXT[rank(card)], SUITS[suit(card)].capitalize()]

static func rules_of(set_id: String) -> int:
	return int(SETS.get(set_id, SETS.classic))

static func has_challenge(rules: int) -> bool:
	return (rules & CHALLENGE) != 0

## Egyptian Ratscrew face-card chances: Ace = 4, King = 3, Queen = 2, Jack = 1, else 0.
static func face_chances(card: int) -> int:
	match rank(card):
		1: return 4
		13: return 3
		12: return 2
		11: return 1
		_: return 0

## Every rule bit in `rules` that the run `up` (top last) shows right now.
static func matches(up: Array, rules: int) -> int:
	var n := up.size()
	if n == 0:
		return 0
	var r0 := rank(int(up[n - 1]))
	var r1 := rank(int(up[n - 2])) if n >= 2 else -100
	var r2 := rank(int(up[n - 3])) if n >= 3 else -200
	var hit := 0
	if rules & JACK and r0 == 11:
		hit |= JACK
	if rules & PAIR and r0 == r1:
		hit |= PAIR
	if rules & SANDWICH and r0 == r2:
		hit |= SANDWICH
	if rules & TENS and n >= 2 and r0 <= 10 and r1 <= 10 and r0 + r1 == 10:
		hit |= TENS
	if rules & RUN and n >= 3 and r0 - r1 == r1 - r2 and absi(r0 - r1) == 1:
		hit |= RUN
	if rules & ROYALS and n >= 2 and ((r0 == 12 and r1 == 13) or (r0 == 13 and r1 == 12)):
		hit |= ROYALS
	return hit

## How many top cards make each pattern (the callout shows them as proof).
const SPAN := {JACK: 1, PAIR: 2, SANDWICH: 3, TENS: 2, RUN: 3, ROYALS: 2}
const RANK_WORD := ["", "ace", "2", "3", "4", "5", "6", "7", "8", "9", "10", "jack", "queen", "king"]

## The top cards of `up` that make `rule` (oldest first).
static func proof(up: Array, rule: int) -> Array:
	var n := mini(int(SPAN.get(rule, 1)), up.size())
	return up.slice(up.size() - n)

## Why the top of `up` is no slap, in a few words, aimed at the near miss a
## newcomer most likely saw ("a queen is not a jack").
static func why_not(up: Array, rules: int) -> String:
	var n := up.size()
	if n == 0:
		return "the pile was empty"
	var r0 := rank(int(up[n - 1]))
	var r1 := rank(int(up[n - 2])) if n >= 2 else -100
	var r2 := rank(int(up[n - 3])) if n >= 3 else -200
	var w0: String = RANK_WORD[r0]
	if rules & JACK and (r0 == 12 or r0 == 13):
		return "a %s is not a jack" % w0
	if rules & PAIR and n >= 2 and absi(r0 - r1) <= 2:
		return "%s on %s is not a pair" % [w0, RANK_WORD[r1]]
	if rules & SANDWICH and n >= 3 and absi(r0 - r2) <= 1:
		return "%s, %s, %s is not a sandwich" % [RANK_WORD[r2], RANK_WORD[r1], w0]
	if rules & TENS and n >= 2 and r0 <= 10 and r1 <= 10 and absi(r0 + r1 - 10) <= 2:
		return "%d + %d is %d, not 10" % [r1, r0, r1 + r0]
	if n >= 2:
		return "%s on %s: no pattern" % [w0, RANK_WORD[r1]]
	return "a lone %s: no pattern" % w0

## The one rule the callout names for a set of matched bits (0: none).
static func headline(bits: int) -> int:
	for r: int in PRIORITY:
		if bits & r:
			return r
	return 0

## How much the top of `up` looks like a slap without being one, 0..1
## (bots slap these by mistake more often).
static func lookalike(up: Array, rules: int) -> float:
	var n := up.size()
	if n == 0:
		return 0.0
	var r0 := rank(int(up[n - 1]))
	var r1 := rank(int(up[n - 2])) if n >= 2 else -100
	var r2 := rank(int(up[n - 3])) if n >= 3 else -200
	var near := 0.0
	if rules & JACK and (r0 == 12 or r0 == 13):
		near = maxf(near, 0.7)
	if rules & PAIR and absi(r0 - r1) == 1:
		near = maxf(near, 0.8)
	if rules & PAIR and n >= 2 and suit(int(up[n - 1])) == suit(int(up[n - 2])):
		near = maxf(near, 0.4)
	if rules & SANDWICH and absi(r0 - r2) == 1:
		near = maxf(near, 0.5)
	if rules & TENS and n >= 2 and r0 + r1 in [9, 11]:
		near = maxf(near, 0.6)
	if rules & RUN and n >= 3 and absi(r0 - r1) == 1 and absi(r1 - r2) == 1:
		near = maxf(near, 0.6)  # up then down: 4 5 4
	return near

static func rule_list(rules: int) -> Array:
	var out: Array = []
	for r: int in [JACK, PAIR, SANDWICH, TENS, RUN, ROYALS]:
		if rules & r:
			out.append(r)
	return out

## One or two shuffled decks.
static func deck(decks: int, rng: RandomNumberGenerator) -> Array:
	var out: Array = []
	for d in range(decks):
		for c in range(52):
			out.append(c)
	for i in range(out.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t: int = out[i]
		out[i] = out[j]
		out[j] = t
	return out

## Decks for a table of `players`: a double deck, always (one deck runs a
## three- or four-player table dry in about a minute and a half).
static func decks_for(_players: int) -> int:
	return 2
