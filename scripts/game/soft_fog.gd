class_name SoftFog
extends RefCounted
## "Fog of war: keep it, soften it" (docs/research/arcade_design.md). The fog
## still hides players behind walls, but a few rules let them through:
## - a player who fires is revealed to everyone for REVEAL_TIME,
## - enemies within NEAR are always visible (no ambush through a thin wall),
## - hidden or off-screen gunfire within GUNFIRE_RANGE shows a small
##   direction marker at the screen edge (gunfire_indicator.gd).
## The host decides who is in each snapshot (MatchServer._sees calls
## host_reveals); every peer mirrors the same rules for the look
## (arena._update_fog calls client_reveals): a revealed player without line
## of sight is drawn as a dim silhouette above the fog (Player.fog_reveal).

const REVEAL_TIME := 1.0
const NEAR := 150.0
## Interpolated positions lag the host's: a little margin so a player the
## host includes is not dropped by the client at the edge.
const NEAR_CLIENT := 175.0
const GUNFIRE_RANGE := 1400.0

## Host: does a soft-fog rule put `target` in `viewer`'s snapshot even
## without line of sight? Other systems add their one-line rules next to this
## call (bounty targets, power-up holders).
static func host_reveals(viewer_pos: Vector2, target_pos: Vector2, fired_at: float, t: float) -> bool:
	if t - fired_at < REVEAL_TIME:
		return true
	return viewer_pos.distance_squared_to(target_pos) <= NEAR * NEAR

## Client: shown through the fog by a soft rule (`fired_at` from SHOT_FX,
## in local Net.now() time).
static func client_reveals(eye: Vector2, target_pos: Vector2, fired_at: float, t: float) -> bool:
	if t - fired_at < REVEAL_TIME:
		return true
	return eye.distance_squared_to(target_pos) <= NEAR_CLIENT * NEAR_CLIENT
