class_name Fog
extends Node2D
## Line-of-sight fog of war for the local view. Each frame it casts rays
## from the viewer at every wall corner on screen (and a 360° sweep for open
## ground), builds the visibility polygon, and darkens everything outside
## it. It draws below the wall layer, so walls stay readable while floor,
## props, pickups and players behind them sink into the dark.
##
## Purely cosmetic: hidden enemies are not sent by the host at all
## (match_server.gd `_snapshot`); the arena also hides any it still knows.

const COLOR := Color(0.02, 0.025, 0.05, 0.68)  # dark, but the layout stays readable
const REACH := 2600.0
const FAR := 8000.0
const EPS := 0.0006
const SWEEP := 120
const VIEW_MARGIN := 260.0

var corners := PackedVector2Array()
var origin := Vector2.ZERO
var poly := PackedVector2Array()
var _query := PhysicsRayQueryParameters2D.new()

func setup(map: MapData) -> void:
	z_index = 9
	light_mask = 0
	var mat := CanvasItemMaterial.new()
	mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	material = mat
	for r: Rect2 in map.wall_rects():
		corners.append_array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
	_query.collision_mask = 1

## Recomputes the visible area from `from`, considering corners inside `view`.
func update_view(from: Vector2, view: Rect2) -> void:
	origin = from
	var area := view.grow(VIEW_MARGIN)
	var angles := PackedFloat32Array()
	for c in corners:
		if area.has_point(c):
			var a := (c - from).angle()
			angles.append(a - EPS)
			angles.append(a)
			angles.append(a + EPS)
	for i in range(SWEEP):
		angles.append(-PI + TAU * i / SWEEP)
	angles.sort()
	var space := get_world_2d().direct_space_state
	_query.from = from
	poly.resize(angles.size())
	for i in range(angles.size()):
		var to := from + Vector2.RIGHT.rotated(angles[i]) * REACH
		_query.to = to
		var hit := space.intersect_ray(_query)
		poly[i] = hit.position if not hit.is_empty() else to
	queue_redraw()

## Is `p` inside the area visible from the current origin?
func sees(p: Vector2) -> bool:
	return poly.size() >= 3 and Geometry2D.is_point_in_polygon(p, poly)

func _draw() -> void:
	var n := poly.size()
	if n < 3:
		return
	# The visibility polygon is star-shaped around the origin, so pushing
	# each edge outward along its rays tiles the darkness exactly.
	var pts := PackedVector2Array()
	pts.resize(n * 2)
	for i in range(n):
		var p := poly[i]
		var d := p - origin
		pts[i * 2] = p
		pts[i * 2 + 1] = origin + (d.normalized() if d.length_squared() > 0.01 else Vector2.RIGHT) * FAR
	var idx := PackedInt32Array()
	idx.resize(n * 6)
	for i in range(n):
		var j := (i + 1) % n
		var k := i * 6
		idx[k] = i * 2
		idx[k + 1] = j * 2
		idx[k + 2] = j * 2 + 1
		idx[k + 3] = i * 2
		idx[k + 4] = j * 2 + 1
		idx[k + 5] = i * 2 + 1
	var colors := PackedColorArray()
	colors.resize(pts.size())
	colors.fill(COLOR)
	RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), idx, pts, colors)
