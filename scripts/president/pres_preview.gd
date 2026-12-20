extends Control
## Crownline's start-screen card picture: a President and a Scum at a felt
## table, and a trick that climbs (pair of sevens, pair of kings, pair of
## twos) before the pile is swept. Drawn with the game's own deck art.

var _t := 0.0

## Pair of 7s, pair of Ks, pair of 2s (card = rank * 4 + suit).
const STEPS := [[16, 18], [40, 43], [48, 50]]
const STEP := 0.9
const CYCLE := 3.6

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	var hot: bool = get_parent() != null and bool(get_parent().get("hot"))
	_t += delta * (1.0 if hot else 0.55)
	queue_redraw()

func _draw() -> void:
	var s := size
	draw_rect(Rect2(Vector2.ZERO, s), Color("#16121f"))
	var c := Vector2(s.x * 0.5, s.y * 0.56)
	var radii := Vector2(s.x * 0.44, s.y * 0.36)
	PresArt._oval(self, c + Vector2(0, 5), radii + Vector2(8, 8), Color(0, 0, 0, 0.35))
	PresArt._oval(self, c, radii + Vector2(6, 6), PresArt.RIM)
	PresArt._oval(self, c, radii, PresArt.FELT_DARK)
	PresArt._oval(self, c, radii - Vector2(3, 3), PresArt.FELT)
	var k := fmod(_t, CYCLE)
	var sc := s.y / PresArt.H * 0.62
	# The pile: each pair slaps down on the last one.
	var shown := mini(int(k / STEP) + 1, STEPS.size())
	var sweep := clampf((k - STEP * STEPS.size()) / 0.5, 0.0, 1.0)
	for i in range(shown):
		var land := clampf((k - i * STEP) / 0.18, 0.0, 1.0)
		var rot := -0.12 + 0.1 * i
		var off := Vector2(-6 + 6 * i, 2 - 2 * i)
		var from := Vector2(-s.x * 0.32 if i % 2 == 0 else s.x * 0.32, -s.y * 0.2)
		var p := c + off + from * (1.0 - land) + Vector2(s.x * 0.1, s.y * 1.1) * sweep
		var dim := 0.0 if i == shown - 1 else 0.4
		for j in range(2):
			PresArt.card(self, int(STEPS[i][j]), p + Vector2((j - 0.5) * 46.0 * sc, 0).rotated(rot), rot,
				sc * (1.0 + 0.15 * (1.0 - land)), true, dim)
	# The President (left) and the Scum (right).
	var r := s.y * 0.17
	var bob := sin(_t * 2.0) * 1.5
	var scum_mood := -2 if shown == STEPS.size() and sweep < 1.0 else -1
	PresArt.face(self, Vector2(s.x * 0.12, s.y * 0.52 + bob), r, Color("#ff6b5a"), 2, 0, 0.0, 0.0)
	PresArt.face(self, Vector2(s.x * 0.88, s.y * 0.55 - bob), r, Color("#b48cff"), scum_mood, 4, 0.0, 0.0)
