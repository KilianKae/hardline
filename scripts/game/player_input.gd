class_name PlayerInput
extends RefCounted
## Reads the human's controls into the intent dictionary Player consumes
## (bots produce the same dictionary from BotBrain.think).
##
## Mouse and keyboard, or a twin-stick gamepad (autoload `Pad` says which is
## in use): the left stick moves, the right stick aims. Stick aim turns
## smoothly (at most MAX_TURN per 60 Hz frame), keeps the last direction when
## the stick is released, and, with Settings.aim_assist, slows down over and
## bends gently toward visible enemies in a narrow cone.

## Radial dead zone of both sticks.
const DEADZONE := 0.25
## Fastest stick aim turn per 60 Hz frame.
const MAX_TURN := deg_to_rad(12.0)
## Aim point distance from the player: half-tilted to fully tilted stick
## (also how far a grenade flies).
const AIM_NEAR := 170.0
const AIM_FAR := 420.0
## Aim assist: enemies within this cone and range count.
const ASSIST_CONE := deg_to_rad(12.0)
const ASSIST_RANGE := 700.0
## Magnetism: share of the angle to the target the wanted direction bends,
## at the cone's centre (fading to nothing at its edge).
const ASSIST_PULL := 0.5
## Turn speed while the aim already rests on a target (sticky aim).
const ASSIST_SLOW := 0.45

# Pad aim state of the local player (one human per machine).
static var _angle := 0.0
static var _dist := 300.0
static var _pad_was := false

static func read(p: Player, blocked: bool) -> Dictionary:
	var move := Vector2.ZERO if blocked else Input.get_vector("move_left", "move_right", "move_up", "move_down", DEADZONE)
	var pad: bool = Pad.using_pad
	# Without the camera's cosmetic shake/kick/zoom punch.
	var aim := CameraRig.mouse_world(p)
	if pad:
		aim = _pad_aim(p, blocked)
	_pad_was = pad
	var cycle := 0
	if not blocked:
		if Input.is_action_just_released("weapon_next") or Input.is_action_just_pressed("pad_weapon_next"):
			cycle = 1
		elif Input.is_action_just_released("weapon_prev") or Input.is_action_just_pressed("pad_weapon_prev"):
			cycle = -1
	return {
		"move": move,
		"aim": aim,
		"fire": not blocked and Input.is_action_pressed("fire"),
		"dash": not blocked and Input.is_action_just_pressed("dash"),
		"grenade": not blocked and Input.is_action_just_pressed("grenade"),
		"slot": _slot_pressed() if not blocked else -1,
		"cycle": cycle,
		"last": not blocked and Input.is_action_just_pressed("weapon_last"),
		"reload": not blocked and Input.is_action_just_pressed("reload"),
	}

static func _slot_pressed() -> int:
	for i in range(Weapons.COUNT):
		if Input.is_action_just_pressed("weapon_%d" % (i + 1)):
			return i
	return -1

## Right-stick aim as a world point; also hands it to Pad for the cursor.
static func _pad_aim(p: Player, blocked: bool) -> Vector2:
	if not _pad_was:
		# Just switched from the mouse: carry on from the current aim.
		_angle = p.aim
		_dist = clampf(p.get_global_mouse_position().distance_to(p.global_position), AIM_NEAR, AIM_FAR)
	var stick := Vector2.ZERO if blocked else Input.get_vector("aim_left", "aim_right", "aim_up", "aim_down", DEADZONE)
	if stick != Vector2.ZERO:
		var frames := p.get_physics_process_delta_time() * 60.0
		var target := stick.angle()
		var max_turn := MAX_TURN * frames
		if Settings.aim_assist:
			var assist := _assist_target(p, target)
			if not assist.is_empty():
				var to_enemy: float = assist.angle
				# Magnetism: bend the wanted direction toward the enemy...
				var pull := ASSIST_PULL * (1.0 - float(assist.off) / ASSIST_CONE)
				target += angle_difference(target, to_enemy) * pull
				# ...and slow the turn while the aim already rests on it.
				if absf(angle_difference(_angle, to_enemy)) < ASSIST_CONE * 0.5:
					max_turn *= ASSIST_SLOW
		_angle = rotate_toward(_angle, target, max_turn)
		_dist = lerpf(_dist, lerpf(AIM_NEAR, AIM_FAR, clampf(stick.length(), 0.0, 1.0)), minf(1.0, 0.25 * frames))
	var point := p.global_position + Vector2.from_angle(_angle) * _dist
	if not blocked:
		Pad.set_aim_point(point)
	return point

## The visible enemy closest to the wanted aim direction inside the assist
## cone: {angle, off} or {}.
static func _assist_target(p: Player, wanted: float) -> Dictionary:
	if p.arena == null or not p.arena.has_method("all_players"):
		return {}
	var best := {}
	var best_score := INF
	for other: Player in p.arena.call("all_players"):
		if other == p or not other.alive or not other.seen() or not _is_enemy(p, other):
			continue
		var to := other.global_position - p.global_position
		var dist := to.length()
		if dist > ASSIST_RANGE or dist < 1.0:
			continue
		var off := absf(angle_difference(wanted, to.angle()))
		if off > ASSIST_CONE:
			continue
		var score := off + dist / ASSIST_RANGE * 0.05
		if score < best_score:
			best_score = score
			best = {"angle": to.angle(), "off": off}
	return best

## Teammates (team modes, if Player has a team) never pull the aim.
static func _is_enemy(p: Player, other: Player) -> bool:
	var mine: Variant = p.get("team")
	var theirs: Variant = other.get("team")
	if mine is int and theirs is int and int(mine) >= 0:
		return mine != theirs
	return true
