class_name ModeFfa
extends GameMode
## Deathmatch: every player for themselves. First to the frag limit, or the
## most frags when the clock runs out (5:00). The default limit (25) drops
## to SMALL_LIMIT when a match starts with SMALL_LOBBY players or fewer.

const SMALL_LOBBY := 4
const SMALL_LIMIT := 15

func _setup() -> void:
	id = "ffa"

func score_limit() -> int:
	var limit := Settings.frag_limit
	if limit == int(Settings.MODE_SCORE["ffa"]) and server.players.size() <= SMALL_LOBBY:
		return SMALL_LIMIT
	return limit

## The killing frag is already counted (MatchServer._kill).
func bonus_room(killer: MatchServer.Rec) -> bool:
	return killer.kills < server.frag_limit
