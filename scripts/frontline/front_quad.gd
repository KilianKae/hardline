class_name FrontQuad
extends Node2D
## One card or token drawn as a slab in space (front_card.gdshader). Set the fields, the
## shader follows; `rot` tilts it towards or away from the viewer.

var mat := ShaderMaterial.new()
var card := Vector2(96, 104)
var rot := Vector2.ZERO: set = _set_rot
var lift := 5.0: set = _set_lift
var alpha := 1.0: set = _set_alpha

func _init(p_card := Vector2(96, 104)) -> void:
	card = p_card
	mat.shader = preload("res://assets/shaders/front_card.gdshader")
	material = mat
	mat.set_shader_parameter("card", card)
	mat.set_shader_parameter("quad", card + Vector2(130, 130))
	mat.set_shader_parameter("cracks", FrontArt.fx("cracks"))

func set_card(id: int, token: bool) -> void:
	var d := FrontCards.get_card(id)
	put("face", FrontFaces.tokens.get(id) if token else FrontFaces.cards.get(id))
	put("back", FrontFaces.back(int(d.get("faction", 0))))
	put("foil", 1.0 if bool(d.get("ace", false)) else 0.0)

func put(key: String, value: Variant) -> void:
	mat.set_shader_parameter(key, value)

func _set_rot(v: Vector2) -> void:
	rot = v
	put("rot", v)

func _set_lift(v: float) -> void:
	lift = v
	put("lift", v)

func _set_alpha(v: float) -> void:
	alpha = v
	visible = v > 0.004
	put("alpha", v)

func _draw() -> void:
	var q := card + Vector2(130, 130)
	draw_rect(Rect2(-q * 0.5, q), Color.WHITE)
