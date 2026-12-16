class_name HudWeapons
extends Control
## The weapon panel, bottom right: the held gun's icon and name with the
## magazine in big numbers and the reserve beside it, a reload bar, then a
## row of seven slot tiles (key number and gun icon; lit when carried, framed
## when held), the dash meter and the grenades. Drawn in code; hud.gd calls
## `update_from` with the local player every frame. Gun Game hides the slots
## (you only ever hold your tier's gun).

const PAD := 12.0
const TILE := Vector2(33, 28)
const TILE_GAP := 3.0
const ROW1 := 44.0

var show_slots := true
var _me: Player
var _t := 0.0
var _switch_t := 1.0
var _last_weapon := -1
var _last_clip := -1
var _clip_pop := 0.0
var _grenade_tex: Texture2D
## The gun icons, drawn as light silhouettes (UiTheme.icon_material).
var _icons: IconLayer

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_grenade_tex = Fx.tex("grenade")
	_icons = IconLayer.new()
	_icons.panel = self
	_icons.material = UiTheme.icon_material()
	_icons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_icons)
	_resize()

func _resize() -> void:
	var w := PAD * 2.0 + 7.0 * (TILE.x + TILE_GAP) - TILE_GAP + 14.0 + 150.0
	size = Vector2(w, PAD * 2.0 + ROW1 + 8.0 + TILE.y)
	custom_minimum_size = size

func update_from(me: Player) -> void:
	_me = me
	if me == null:
		return
	if me.weapon != _last_weapon:
		_last_weapon = me.weapon
		_switch_t = 0.0
	var clip: int = me.clip[me.weapon]
	if clip < _last_clip:
		_clip_pop = 1.0
	_last_clip = clip

func _process(delta: float) -> void:
	_t += delta
	_switch_t = minf(1.0, _switch_t + delta * 6.0)
	_clip_pop = maxf(0.0, _clip_pop - delta * 8.0)
	_icons.size = size
	queue_redraw()
	_icons.queue_redraw()

## The held gun big at the left, and each slot's gun in its tile.
func draw_icons(ci: CanvasItem) -> void:
	if _me == null:
		return
	var me := _me
	var icon := UiTheme.weapon_icon(me.weapon)
	var icon_box := Rect2(PAD, PAD, 96, ROW1)
	if icon != null:
		var k := minf(icon_box.size.x / icon.get_width(), icon_box.size.y / icon.get_height())
		k *= lerpf(1.25, 1.0, ease(_switch_t, 0.4))
		var s := icon.get_size() * k
		var at := icon_box.get_center() - s / 2.0
		ci.draw_texture_rect(icon, Rect2(at + Vector2(2, 3), s), false, Color(0, 0, 0, 0.5))
		ci.draw_texture_rect(icon, Rect2(at, s), false, Color.WHITE)
	if not show_slots:
		return
	var y := PAD + ROW1 + 8.0
	for i in range(Weapons.COUNT):
		var r := Rect2(PAD + i * (TILE.x + TILE_GAP), y, TILE.x, TILE.y)
		var tex := UiTheme.weapon_icon(i)
		if tex == null:
			continue
		var box := r.grow(-4.0)
		box.position.y += 4.0
		box.size.y -= 4.0
		var k := minf(box.size.x / tex.get_width(), box.size.y / tex.get_height())
		var s := tex.get_size() * k
		var owned := me.owns(i)
		var tint := (UiTheme.ACCENT_2.lerp(Color.WHITE, 0.4) if i == me.weapon else Color(0.86, 0.89, 0.94)) if owned \
			else Color(0.45, 0.48, 0.55, 0.3)
		ci.draw_texture_rect(tex, Rect2(box.get_center() - s / 2.0, s), false, tint)

func _draw() -> void:
	draw_style_box(UiTheme.box(UiTheme.HUD_PANEL, UiTheme.HUD_EDGE, 10, 1, 0), Rect2(Vector2.ZERO, size))
	if _me == null:
		return
	var me := _me
	var d := Weapons.def(me.weapon)
	var display := UiTheme.display_font()
	var bold := UiTheme.bold_font()
	# --- Row 1: icon (IconLayer), name / status, ammo.
	var x := PAD + 104.0
	var name_text := str(d.name)
	var name_col := UiTheme.ACCENT_2
	if me.reloading():
		name_text = "RELOADING"
		name_col = UiTheme.TEXT.lerp(UiTheme.ACCENT_2, 0.5 + 0.5 * sin(_t * 10.0))
	elif me.charge > 0.0:
		name_text = "CHARGING"
		name_col = Color("#ff4a3a")
	draw_string(bold, Vector2(x, PAD + 28), name_text, HORIZONTAL_ALIGNMENT_LEFT, 130, 15, name_col)
	# Ammo: magazine big, reserve small, right-aligned.
	var reserve: int = me.ammo[me.weapon]
	var clip: int = me.clip[me.weapon]
	var right := size.x - PAD
	var reserve_text := ""
	if not (int(d.max) == 0 and reserve == 0):
		reserve_text = "∞" if reserve < 0 else str(reserve)
	var rw := 0.0
	if reserve_text != "":
		rw = bold.get_string_size(reserve_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
		draw_string(bold, Vector2(right - rw, PAD + 38), reserve_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, UiTheme.MUTED)
		draw_string(bold, Vector2(right - rw - 14, PAD + 38), "/", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(UiTheme.MUTED, 0.6))
		rw += 20.0
	var low := clip <= int(d.mag) / 4
	var clip_col := UiTheme.HP_LOW if low else Color.WHITE
	if clip == 0:
		clip_col = UiTheme.HP_LOW.lerp(Color.WHITE, 0.35 + 0.35 * sin(_t * 10.0))
	var size_px := int(38 + 6 * _clip_pop)
	var cw := display.get_string_size(str(clip), HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
	var cpos := Vector2(right - rw - cw - 4, PAD + 40)
	draw_string_outline(display, cpos, str(clip), HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, 4, Color(0, 0, 0, 0.55))
	draw_string(display, cpos, str(clip), HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, clip_col)
	if me.reloading():
		var share := 1.0 - me.reload_left / maxf(0.01, me.reload_total)
		var bar := Rect2(x, PAD + ROW1 - 1, right - x, 4)
		draw_rect(bar, Color(0, 0, 0, 0.5))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * share, bar.size.y)), UiTheme.ACCENT_2)
	# --- Row 2: slots, dash, grenades.
	var y := PAD + ROW1 + 8.0
	if show_slots:
		for i in range(Weapons.COUNT):
			_slot(i, Rect2(PAD + i * (TILE.x + TILE_GAP), y, TILE.x, TILE.y))
	# Grenades (right), then the dash meter left of them.
	var gx := right
	for i in range(Weapons.GRENADE_MAX - 1, -1, -1):
		gx -= 20.0
		var have := i < me.grenades
		draw_texture_rect(_grenade_tex, Rect2(gx, y + 5, 18, 18), false, Color(1, 1, 1, 1.0 if have else 0.18))
	var dash_share := 1.0 - me.dash_cooldown / maxf(0.01, me.dash_cooldown_max)
	var dash_w := 56.0
	var dx := gx - 12.0 - dash_w
	var ready := dash_share >= 1.0
	var dcol := UiTheme.DASH if ready else Color(UiTheme.DASH, 0.55)
	# Two chevrons: the dash glyph.
	for k in range(2):
		var cx := dx - 22.0 + k * 7.0
		draw_polyline(PackedVector2Array([Vector2(cx, y + 8), Vector2(cx + 6, y + 14), Vector2(cx, y + 20)]), dcol, 2.5, true)
	var track := Rect2(dx, y + 11, dash_w, 6)
	draw_rect(track, Color(0, 0, 0, 0.55))
	draw_rect(Rect2(track.position, Vector2(dash_w * clampf(dash_share, 0.0, 1.0), 6)), dcol)
	if not show_slots:
		draw_string(bold, Vector2(PAD, y + 19), "GUN GAME · TIER WEAPON ONLY", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(UiTheme.MUTED, 0.8))

func _slot(i: int, r: Rect2) -> void:
	var me := _me
	var owned := me.owns(i)
	var held := i == me.weapon
	var bg := Color(1, 1, 1, 0.1) if held else Color(0, 0, 0, 0.32)
	var edge := UiTheme.ACCENT_2 if held else (Color(1, 1, 1, 0.12) if owned else Color(1, 1, 1, 0.04))
	draw_style_box(UiTheme.box(bg, edge, 5, 2 if held else 1, 0), r)
	var num_col := UiTheme.ACCENT_2 if held else (UiTheme.TEXT if owned else Color(UiTheme.MUTED, 0.45))
	draw_string(UiTheme.bold_font(), r.position + Vector2(3, 11), str(i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, num_col)

## Draws the gun icons above the panel with the silhouette material.
class IconLayer extends Control:
	var panel: HudWeapons

	func _draw() -> void:
		panel.draw_icons(self)
