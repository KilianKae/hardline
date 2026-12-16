class_name Emotes
extends RefCounted
## Emotes: four speech bubbles (sprites and sounds emote_1..emote_4: "!",
## "GG", a heart, a laugh). The `emote` action (T, gamepad D-pad down) plays
## one (emote_picker.gd: tap for the last one, hold to cycle); it goes through
## the host (EMOTE), which relays EMOTED to everyone who can see the player.
## In a match the bubble pops up above the player for SHOW_TIME; between
## matches it shows on the results screen next to the player's card.

const COUNT := 4
const SHOW_TIME := 2.0
const COOLDOWN := 2.5
const NAMES := ["Hey!", "GG", "Love", "LOL"]

static func texture(emote: int) -> Texture2D:
	return Fx.tex("emote_%d" % clampi(emote, 1, COUNT))

static func label(emote: int) -> String:
	return NAMES[clampi(emote, 1, COUNT) - 1]

static func sound(emote: int) -> String:
	return "emote_%d" % clampi(emote, 1, COUNT)

## Pops a bubble above `p` (replacing one still showing) and plays its sound
## where the player stands, if the local player can see it.
static func show_on(p: Player, emote: int) -> void:
	var anchor := p.overlay()
	for c in anchor.get_children():
		if c is Bubble:
			c.queue_free()
	var b := Bubble.new()
	b.setup(emote, p.color)
	anchor.add_child(b)
	if p.seen():
		Audio.at(sound(emote), p.global_position, -3.0 if p.is_local else -6.0, 0.04)

## A speech bubble over a player's name: pops in, bobs, fades after SHOW_TIME.
class Bubble extends Node2D:
	const HOME := Vector2(14, -92)
	var _sprite: Sprite2D
	var _t := 0.0

	func setup(emote: int, tint: Color) -> void:
		var unshaded := CanvasItemMaterial.new()
		unshaded.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
		var glow := Sprite2D.new()
		glow.texture = Fx.tex("soft_dot")
		glow.modulate = Color(tint, 0.35)
		glow.scale = Vector2.ONE * 2.4
		glow.material = unshaded
		add_child(glow)
		_sprite = Sprite2D.new()
		_sprite.texture = Emotes.texture(emote)
		_sprite.material = unshaded
		add_child(_sprite)
		position = HOME
		scale = Vector2.ZERO
		var tw := create_tween()
		tw.tween_property(self, "scale", Vector2.ONE * 1.25, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(self, "scale", Vector2.ONE, 0.1)
		tw.tween_interval(Emotes.SHOW_TIME - 0.5)
		tw.tween_property(self, "modulate:a", 0.0, 0.26)
		tw.parallel().tween_property(self, "position", HOME + Vector2(0, -14), 0.26)
		tw.tween_callback(queue_free)

	func _process(delta: float) -> void:
		_t += delta
		_sprite.position.y = sin(_t * 5.0) * 2.5
		_sprite.rotation = sin(_t * 3.3) * 0.06
