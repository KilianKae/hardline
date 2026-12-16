class_name Pickup
extends Node2D
## Weapon pads and items. Availability is the host's (PICKUP events).

const RADIUS := 40.0
const RESPAWN := {"m": 15.0, "s": 18.0, "r": 25.0, "b": 18.0, "n": 25.0, "h": 20.0, "a": 30.0, "g": 15.0}
const COLORS := {"m": Color(1.0, 0.75, 0.3), "s": Color(1.0, 0.5, 0.3), "r": Color(0.55, 0.85, 1.0),
	"b": Color(0.55, 1.0, 0.8), "n": Color(1.0, 0.5, 0.75),
	"h": Color(0.45, 1.0, 0.55), "a": Color(0.4, 0.65, 1.0), "g": Color(0.7, 1.0, 0.4)}
const SPRITES := {"m": "item_smg", "s": "item_shotgun", "r": "item_rifle", "b": "item_burst", "n": "item_launcher",
	"h": "medkit", "a": "armor", "g": "grenade"}
const WEAPON := {"m": Weapons.SMG, "s": Weapons.SHOTGUN, "r": Weapons.RIFLE, "b": Weapons.BURST, "n": Weapons.LAUNCHER}
const HEALTH := 50
const ARMOR := 50
const GRENADES := 2

var id := 0
var kind := "h"
var available := true
var _item: Sprite2D
var _pad: Sprite2D
var _light: PointLight2D
var _t := 0.0

func setup(pickup_id: int, pickup_kind: String, pos: Vector2) -> void:
	id = pickup_id
	kind = pickup_kind
	position = pos
	_t = Fx.rng.randf() * TAU
	var color: Color = COLORS[kind]
	_pad = Sprite2D.new()
	_pad.texture = Fx.tex("pad")
	_pad.modulate = Color(color, 0.8)
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_pad.material = mat
	add_child(_pad)
	_item = Sprite2D.new()
	_item.texture = Fx.tex(SPRITES[kind])
	_item.scale = Vector2.ONE * (1.25 if WEAPON.has(kind) else 1.15)
	add_child(_item)
	_light = PointLight2D.new()
	_light.texture = Fx.tex("light")
	_light.texture_scale = 0.9
	_light.color = color
	_light.energy = 0.7
	add_child(_light)

func is_weapon() -> bool:
	return WEAPON.has(kind)

func label() -> String:
	match kind:
		"h": return "+%d HEALTH" % HEALTH
		"a": return "+%d ARMOR" % ARMOR
		"g": return "+%d GRENADES" % GRENADES
	return str(Weapons.def(WEAPON[kind]).name)

func set_available(on: bool) -> void:
	if on == available:
		return
	available = on
	_item.visible = on
	_light.enabled = on
	_pad.modulate.a = 0.8 if on else 0.18
	if on:
		_item.scale = Vector2.ZERO
		create_tween().tween_property(_item, "scale", Vector2.ONE * (1.25 if is_weapon() else 1.15), 0.3) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _process(delta: float) -> void:
	_t += delta
	if available:
		_item.position.y = sin(_t * 2.6) * 4.0
		_item.rotation = sin(_t * 1.3) * 0.25 if not is_weapon() else _t * 0.8
		_pad.scale = Vector2.ONE * (0.95 + sin(_t * 3.0) * 0.05)
