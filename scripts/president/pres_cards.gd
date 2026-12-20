class_name PresCards
extends RefCounted
## Card helpers for Crownline. A card is an int 0..51: rank = card >> 2
## (0 is a three, 11 an ace, 12 a two: twos are high), suit = card & 3
## (0 clubs, 1 diamonds, 2 hearts, 3 spades). A hand on the wire is a
## 52-bit mask (one int), so a client message stays tiny and fixed-size.

const RANK_NAMES := ["3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K", "A", "2"]
const RANK_WORDS := ["three", "four", "five", "six", "seven", "eight", "nine", "ten", "jack", "queen", "king", "ace", "two"]
const RANK_PLURAL := ["threes", "fours", "fives", "sixes", "sevens", "eights", "nines", "tens", "jacks", "queens", "kings", "aces", "twos"]
const SUIT_GLYPHS := ["♣", "♦", "♥", "♠"]
const RANKS := 13
const DECK := 52
const TWO := 12
const ACE := 11
const SET_WORDS := ["", "single", "pair", "triple", "four of a kind"]

static func rank(c: int) -> int:
	return c >> 2

static func suit(c: int) -> int:
	return c & 3

static func red(c: int) -> bool:
	return suit(c) == 1 or suit(c) == 2

static func card_name(c: int) -> String:
	return RANK_NAMES[rank(c)] + SUIT_GLYPHS[suit(c)]

static func mask_of(cards: Array) -> int:
	var m := 0
	for c in cards:
		m |= 1 << int(c)
	return m

static func from_mask(m: int) -> Array:
	var out: Array = []
	for c in range(DECK):
		if m & (1 << c):
			out.append(c)
	return out

## Cards per rank in a hand.
static func counts(hand: Array) -> PackedInt32Array:
	var n := PackedInt32Array()
	n.resize(RANKS)
	for c in hand:
		n[rank(int(c))] += 1
	return n

## "a pair of nines", "three kings", "a single 2".
static func play_text(cards: Array) -> String:
	if cards.is_empty():
		return "a pass"
	var r := rank(int(cards[0]))
	match cards.size():
		1: return "a lone %s" % RANK_NAMES[r]
		2: return "a pair of %s" % RANK_PLURAL[r]
		3: return "three %s" % RANK_PLURAL[r]
		_: return "FOUR %s" % RANK_PLURAL[r].to_upper()

## "a 2 and an A" (ranks only: suits never matter in Crownline, and the
## UI fonts have no suit glyphs).
static func list_text(cards: Array) -> String:
	var parts := PackedStringArray()
	var n := counts(cards)
	var seen := {}
	for c in cards:
		var r := rank(int(c))
		if seen.has(r):
			continue
		seen[r] = true
		var nm: String = RANK_NAMES[r]
		if n[r] > 1:
			parts.append("%s %s" % [["", "", "two", "three", "four"][n[r]], RANK_PLURAL[r]])  # "two aces"
		else:
			parts.append(("an " if nm in ["A", "8"] else "a ") + nm)
	if parts.size() <= 1:
		return "".join(parts)
	return ", ".join(parts.slice(0, parts.size() - 1)) + " and " + parts[parts.size() - 1]

## The best `k` cards of a hand (highest ranks, then suits).
static func best(hand: Array, k: int) -> Array:
	var s := hand.duplicate()
	s.sort()
	return s.slice(maxi(0, s.size() - k))

static func shuffled_deck(rng: RandomNumberGenerator) -> Array:
	var deck: Array = range(DECK)
	for i in range(deck.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t: int = deck[i]
		deck[i] = deck[j]
		deck[j] = t
	return deck
