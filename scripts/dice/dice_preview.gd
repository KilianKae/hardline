extends Control
## Bluffline's start-screen card picture (`preview` in Games.LIST): three
## cups on felt shake and slam, a bid pops up, someone calls LIAR, and the
## cups lift on the dice with the bid's face glowing. Loops every 5 s.

const FELT := Color("#14382a")
const LEATHER := Color("#6b4026")
const BRASS := Color("#d9a441")
const GOLD := Color("#ffc94a")
const ACCENT := Color("#ff6f61")
const CUPS := [Color("#ff6f61"), Color("#4aa8ff"), Color("#5ee06a")]
const LOOP := 5.0

var _t := 0.0
var _round := -1
var _dice: Array = []
var _face := 5
var _q := 3

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	var hot: bool = get_parent() != null and bool(get_parent().get("hot"))
	_t += delta * (1.0 if hot else 0.6)
	queue_redraw()

func _new_round(n: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7919 * n + 13
	_face = rng.randi_range(2, 6)
	_dice = []
	var count := 0
	for c in range(3):
		var cup: Array = []
		for i in range(3):
			var v := rng.randi_range(1, 6)
			cup.append(v)
			count += 1 if v == _face else 0
		_dice.append(cup)
	# Half the bids hold, half are bluffs.
	_q = count + (1 if n % 2 == 0 else 0)
	_q = maxi(_q, 2)

func _ellipse(c: Vector2, r: Vector2, col: Color) -> void:
	draw_set_transform(c, 0.0, Vector2(1.0, r.y / r.x))
	draw_circle(Vector2.ZERO, r.x, col)
	draw_set_transform(Vector2.ZERO)

func _draw() -> void:
	var s := size
	if s.x <= 0.0:
		return
	var n := int(_t / LOOP)
	if n != _round:
		_round = n
		_new_round(n)
	var k := fmod(_t, LOOP)
	draw_rect(Rect2(Vector2.ZERO, s), FELT)
	for i in range(5):
		_ellipse(Vector2(s.x * 0.5, s.y * 0.62), Vector2(s.x * (0.5 - i * 0.07), s.y * (0.5 - i * 0.07)), Color(0.45, 0.95, 0.55, 0.03))
	var lift := clampf((k - 2.9) * 4.0, 0.0, 1.0) * clampf((LOOP - 0.2 - k) * 4.0, 0.0, 1.0)
	var cup_h := minf(s.y * 0.52, 46.0)
	var base_y := s.y * 0.82
	for c in range(3):
		var cx := s.x * (0.22 + 0.28 * c)
		# Dice under the cup.
		if lift > 0.05:
			for i in range(3):
				var v: int = _dice[c][i]
				var hit := v == _face
				var p := Vector2(cx + (i - 1) * 15.0, base_y - 6.0 - (i % 2) * 5.0)
				var hl := Color(GOLD, 0.95 * lift) if hit and k > 3.2 else Color(0, 0, 0, 0)
				DiceArt.draw_die(self, p, 13.0, v, Color.WHITE, lift if hit or k < 3.2 else lift * 0.55, hl)
		# The cup: shake, slam, then lift away.
		var shake := 0.0
		var hover := 0.0
		if k < 0.9:
			shake = sin(_t * 48.0 + c * 2.0) * 2.5
			hover = 5.0
		var bottom := base_y - hover - lift * cup_h * 0.5
		var top := bottom - cup_h
		var x := cx + shake
		var hw_b := cup_h * 0.5
		var hw_t := cup_h * 0.38
		_ellipse(Vector2(cx, base_y + 2), Vector2(hw_b + 4, 4), Color(0, 0, 0, 0.3 * (1.0 - lift)))
		var body := PackedVector2Array([Vector2(x - hw_b, bottom), Vector2(x + hw_b, bottom), Vector2(x + hw_t, top), Vector2(x - hw_t, top)])
		draw_polygon(body, PackedColorArray([LEATHER.lightened(0.1), LEATHER.darkened(0.55), LEATHER.darkened(0.5), LEATHER]))
		var by := bottom - cup_h * 0.28
		draw_rect(Rect2(x - hw_b * 0.92, by - 3, hw_b * 1.84, 4), CUPS[c])
		draw_rect(Rect2(x - hw_b - 1, bottom - 3, hw_b * 2 + 2, 3), BRASS)
		_ellipse(Vector2(x, top), Vector2(hw_t, 3.5), LEATHER.darkened(0.25))
	# The bid, then the call.
	var font := UiTheme.display_font()
	if k > 1.0 and k < 4.6:
		var pop := 1.0 + 0.3 * maxf(0.0, 1.0 - (k - 1.0) * 5.0)
		var bc := Vector2(s.x * 0.5, s.y * 0.2)
		var bw := 66.0 * pop
		draw_style_box(UiTheme.box(Color(0, 0, 0, 0.6), Color(1, 1, 1, 0.25), 6, 1, 0), Rect2(bc - Vector2(bw * 0.5, 11 * pop), Vector2(bw, 22 * pop)))
		draw_string(font, bc + Vector2(-bw * 0.42, 7 * pop), "%d×" % _q, HORIZONTAL_ALIGNMENT_LEFT, -1, int(18 * pop), Color.WHITE)
		DiceArt.draw_die(self, bc + Vector2(bw * 0.24, 0), 15.0 * pop, _face, Color.WHITE)
	if k > 2.1 and k < 3.0:
		var a := clampf((3.0 - k) * 3.0, 0.0, 1.0)
		var sz := int(30 + 14 * maxf(0.0, 1.0 - (k - 2.1) * 6.0))
		var tw := font.get_string_size("LIAR!", HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
		draw_string_outline(font, Vector2((s.x - tw) * 0.5, s.y * 0.62), "LIAR!", HORIZONTAL_ALIGNMENT_LEFT, -1, sz, 6, Color(0, 0, 0, 0.7 * a))
		draw_string(font, Vector2((s.x - tw) * 0.5, s.y * 0.62), "LIAR!", HORIZONTAL_ALIGNMENT_LEFT, -1, sz, Color(ACCENT, a))
	if k > 3.6 and k < 4.8:
		var holds := _q <= _count()
		var word := "IT HOLDS" if holds else "CAUGHT!"
		var col := Color("#5ee06a") if holds else ACCENT
		var a2 := clampf((k - 3.6) * 4.0, 0.0, 1.0) * clampf((4.8 - k) * 4.0, 0.0, 1.0)
		var tw2 := font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
		draw_string_outline(font, Vector2((s.x - tw2) * 0.5, s.y * 0.44), word, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, 4, Color(0, 0, 0, 0.8 * a2))
		draw_string(font, Vector2((s.x - tw2) * 0.5, s.y * 0.44), word, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(col, a2))

func _count() -> int:
	var c := 0
	for cup: Array in _dice:
		for v: int in cup:
			c += 1 if v == _face else 0
	return c
