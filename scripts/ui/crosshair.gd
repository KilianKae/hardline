class_name Crosshair
extends Control
## The aim cursor, drawn in code at this control's origin: four ticks whose
## gap opens with the weapon's spread and each shot's recoil and recovers,
## red while over an enemy, a 120 ms hitmarker and a bigger red X on kills.

const HIT_TIME := 0.12
const KILL_TIME := 0.3
const SPREAD_MAX := 26.0
const RECOVER := 9.0
const TICK := 8.0
const RED := Color(1.0, 0.28, 0.24)
const SHADOW := Color(0, 0, 0, 0.55)

## Gap from the weapon (px); hud.gd sets it from the weapon's spread.
var base_gap := 7.0
## Over an enemy (tints red).
var hot := false
var _spread := 0.0
var _gap := 7.0
var _hit := 0.0
var _hit_len := HIT_TIME
var _kill := false
var _tint := 0.0

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2.ZERO

## Opens the gap by `px` (a shot's recoil).
func kick(px: float) -> void:
	_spread = minf(SPREAD_MAX, _spread + px)

func hit(kill: bool) -> void:
	_kill = kill or (_kill and _hit > 0.0)
	_hit_len = KILL_TIME if _kill else HIT_TIME
	_hit = _hit_len

func _process(delta: float) -> void:
	_spread *= exp(-RECOVER * delta)
	_gap = lerpf(_gap, base_gap + _spread, 1.0 - exp(-30.0 * delta))
	_hit = maxf(0.0, _hit - delta)
	_tint = move_toward(_tint, 1.0 if hot else 0.0, delta * 12.0)
	queue_redraw()

func _draw() -> void:
	var col := Color.WHITE.lerp(RED, _tint)
	for d: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN, Vector2.UP]:
		var a := d * _gap
		var b := d * (_gap + TICK)
		draw_line(a, b, SHADOW, 4.5)
		draw_line(a, b, col, 2.0)
	draw_circle(Vector2.ZERO, 2.4, SHADOW)
	draw_circle(Vector2.ZERO, 1.4, col)
	if _hit <= 0.0:
		return
	var t := _hit / _hit_len
	var r0 := (_gap + 3.0) * (1.15 if _kill else 1.0)
	var r1 := r0 + (14.0 if _kill else 7.0)
	var w := 4.0 if _kill else 2.5
	var hc := Color(RED, minf(1.0, t * 1.5)) if _kill else Color(1, 1, 1, t)
	for k in range(4):
		var d := Vector2.RIGHT.rotated(PI / 4.0 + k * PI / 2.0)
		draw_line(d * r0, d * r1, Color(SHADOW, SHADOW.a * t), w + 2.5)
		draw_line(d * r0, d * r1, hc, w)
