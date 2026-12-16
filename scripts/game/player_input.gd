class_name PlayerInput
extends RefCounted
## Reads the human's controls into the intent dictionary Player consumes
## (bots produce the same dictionary from BotBrain.think).

static func read(p: Player, blocked: bool) -> Dictionary:
	var move := Vector2.ZERO if blocked else Input.get_vector("move_left", "move_right", "move_up", "move_down")
	return {
		"move": move,
		# Without the camera's cosmetic shake/kick/zoom punch.
		"aim": CameraRig.mouse_world(p),
		"fire": not blocked and Input.is_action_pressed("fire"),
		"dash": not blocked and Input.is_action_just_pressed("dash"),
		"grenade": not blocked and Input.is_action_just_pressed("grenade"),
		"slot": _slot_pressed() if not blocked else -1,
		"cycle": (1 if Input.is_action_just_released("weapon_next") else -1 if Input.is_action_just_released("weapon_prev") else 0) if not blocked else 0,
		"last": not blocked and Input.is_action_just_pressed("weapon_last"),
		"reload": not blocked and Input.is_action_just_pressed("reload"),
	}

static func _slot_pressed() -> int:
	for i in range(Weapons.COUNT):
		if Input.is_action_just_pressed("weapon_%d" % (i + 1)):
			return i
	return -1
