class_name HudPowerups
extends Control
## HUD for the arsenal's timed items (full screen, ignores the mouse):
## - your power-up: a badge above the health panel with its icon, name and a
##   timer bar (Overshield: what is left of it);
## - top left, under the mode banner (and its info panel): icons with
##   countdowns for the next power-up and the power weapon ("UP" while on its pad, "HELD" while a
##   rocket launcher is still out);
## - the sniper's charge: a bar under the crosshair (hud.gd places it).

const ICON := 30.0
const BADGE_SIZE := Vector2(250, 44)

var arena: Node  # arena.gd
## The health panel the badge sits on (bottom left).
var anchor: Control
## The mode HUD: the timers stack under its top-left column.
var above: ModeHud
var _font: Font
var _t := 0.0
var _badge_rect := Rect2()
var _timers_rect := Rect2()

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_font = UiTheme.get_theme().default_font if UiTheme.get_theme().default_font != null else get_theme_default_font()

func _process(delta: float) -> void:
	_t += delta
	queue_redraw()

func _arsenal() -> Arsenal:
	return arena.get("arsenal") as Arsenal if arena != null else null

func _draw() -> void:
	_badge_rect = Rect2()
	_timers_rect = Rect2()
	var arsenal := _arsenal()
	if arsenal == null:
		return
	var pu := arsenal.powerups
	var me: Player = arena.get("local_player")
	if me != null and me.alive:
		var kind := pu.kind_of(me.id)
		if kind >= 0:
			_draw_badge(pu, me, kind)
	var y := above.left_column_end() + 10.0 if above != null else 38.0
	var top := y
	for slot: int in [Powerups.SLOT_POWERUP, Powerups.SLOT_WEAPON]:
		if _draw_timer(pu, slot, Vector2(16, y)):
			y += ICON + 8.0
	_timers_rect = Rect2(global_position + Vector2(16, top), Vector2(ICON + 74, y - top)) if y > top else Rect2()

## Global rects of what it drew last frame (the badge, the timers).
func panel_rects() -> Array[Rect2]:
	return [_badge_rect, _timers_rect]

func _draw_badge(pu: Powerups, me: Player, kind: int) -> void:
	var d: Dictionary = Powerups.DEFS[kind]
	var c: Color = d.color
	var base := Vector2(20, size.y - 20 - BADGE_SIZE.y - 10)
	if anchor != null:
		base.y = anchor.global_position.y - BADGE_SIZE.y - 10.0 - global_position.y
	var rect := Rect2(base, BADGE_SIZE)
	_badge_rect = Rect2(global_position + base, BADGE_SIZE)
	draw_style_box(UiTheme.box(Color(0.08, 0.09, 0.12, 0.88), Color(c, 0.8), 10, 2, 0), rect)
	var pulse := 0.85 + 0.15 * sin(_t * 6.0)
	var icon: Texture2D = Fx.tex(str(d.icon))
	draw_texture_rect(icon, Rect2(base + Vector2(8, 6), Vector2(32, 32)), false, Color(1, 1, 1, pulse))
	draw_string(_font, base + Vector2(48, 20), str(d.name), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, c.lerp(Color.WHITE, 0.25))
	var share := 0.0
	var right := ""
	if kind == Powerups.Kind.SHIELD:
		var amount := pu.shield_of(me.id)
		share = amount / Powerups.SHIELD_AMOUNT
		right = "+%d" % ceili(amount)
	else:
		var left := pu.left_of(me.id)
		share = left / float(d.time)
		right = "%.1f" % left
	draw_string(_font, base + Vector2(48, 20), right, HORIZONTAL_ALIGNMENT_RIGHT, BADGE_SIZE.x - 58, 15, UiTheme.TEXT)
	var bar := Rect2(base + Vector2(48, 28), Vector2(BADGE_SIZE.x - 58, 7))
	draw_rect(bar, Color(0, 0, 0, 0.55))
	var low := share < 0.25 and fmod(_t, 0.4) < 0.2
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * clampf(share, 0.0, 1.0), bar.size.y)), c.lerp(Color.WHITE, 0.5) if low else c)

## One countdown row; false when there is nothing to show.
func _draw_timer(pu: Powerups, slot: int, at: Vector2) -> bool:
	var s: Powerups.PadState = pu.slots[slot]
	if s.pad < 0:
		return false
	var eta := pu.eta(slot)
	var text := ""
	var c := Powerups.item_color(slot, s.item)
	var hot := false
	if s.ready:
		text = "UP"
		hot = true
	elif s.waiting:
		text = "HELD"
	elif eta >= 0.0:
		text = "%d:%02d" % [int(ceilf(eta)) / 60, int(ceilf(eta)) % 60]
		hot = eta <= Powerups.WARNING
	else:
		return false
	# The power-up's kind is a surprise until its warning.
	var icon_name := Powerups.item_icon(slot, s.item)
	if slot == Powerups.SLOT_POWERUP and not s.ready and not hot:
		c = UiTheme.MUTED
	var box := Rect2(at, Vector2(ICON + 74, ICON + 4))
	draw_style_box(UiTheme.box(Color(0.08, 0.09, 0.12, 0.7), Color(c, 0.55 if hot else 0.25), 8, 1, 0), box)
	var alpha := 1.0 if not hot else 0.7 + 0.3 * sin(_t * 8.0)
	var icon: Texture2D = Fx.tex(icon_name)
	var tint := Color(1, 1, 1, alpha) if (hot or slot == Powerups.SLOT_WEAPON) else Color(0.6, 0.6, 0.65, 0.8)
	draw_texture_rect(icon, Rect2(at + Vector2(4, 2), Vector2(ICON, ICON)), false, tint)
	draw_string(_font, at + Vector2(ICON + 12, ICON * 0.5 + 8), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 17,
		c.lerp(Color.WHITE, 0.3) if hot else UiTheme.TEXT)
	return true
