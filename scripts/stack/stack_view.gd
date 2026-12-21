class_name StackView
extends Control
## One tower on screen, drawn from its rows (StackPieces.ROW floats per
## piece): your own big, rivals in smaller panes beside it. The same view
## draws a local tower (rows straight from the physics) and a remote one
## (rows from the host's snapshots, already smoothed by the scene). The
## camera frames the base, the tower and the air above it, and the finish
## ribbon in a race; it eases up as the tower grows.

const WIDTH_CELLS := 15.0
const MIN_SPAN := 17.0
const ABOVE := 8.5
const BELOW := 3.2

var rows := PackedFloat32Array()
var player_name := ""
var color := Color.WHITE
var mode := "race"
var finish := 15.0
var height := 0.0
var lives := 3
var hold := 0.0
var out := false
var finished := false
var place := 0
var gust := 0.0
var gust_dir := 1.0
var big := true
## Which of StackArt.SKIES is behind the tower.
var sky := 0
## No name bar (the menu's backdrop tower).
var bare := false
## The local piece's landing (its pivot, cells), drawn as a ghost; INF: none.
var ghost := Vector2.INF
## A local tower (shows the drop beam and the next piece is yours).
var mine := false
## Under the OUT band on your own pane: who is left to watch.
var banner_sub := ""
var charge := 0
var curse_ready := -1
var immune := false
## Last hex that hit this tower and when (for a flash).
var hit_kind := -1
var hit_t := -10.0
var shake := 0.0
var t := 0.0
var _bottom := -BELOW
var _ppc := 32.0
var _fx: Array = []  # [kind, pos(cells), vel, life, max, color, size, (rot, ang_vel)]
var _settle_fx := {}  # piece_n -> t when locked
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	_rng.randomize()

func _process(delta: float) -> void:
	t += delta
	shake = maxf(0.0, shake - delta * 2.5)
	_camera(delta)
	for i in range(_fx.size() - 1, -1, -1):
		var f: Array = _fx[i]
		f[3] = float(f[3]) - delta
		if float(f[3]) <= 0.0:
			_fx.remove_at(i)
			continue
		f[2] = (f[2] as Vector2) + Vector2(0, -9.0 if f[0] == "debris" else -1.0) * delta
		f[1] = (f[1] as Vector2) + (f[2] as Vector2) * delta
		if f[0] == "debris" and f.size() >= 9:
			f[7] = float(f[7]) + float(f[8]) * delta
	for k in _settle_fx.keys():
		if t - float(_settle_fx[k]) > 0.35:
			_settle_fx.erase(k)
	queue_redraw()

## Where the top of the view should be, in cells above the base.
func _want_top() -> float:
	var top := maxf(height + ABOVE, MIN_SPAN - BELOW)
	var i := 0
	while i + StackPieces.ROW <= rows.size():
		if int(rows[i + 5]) & StackPieces.F_ACTIVE:
			top = maxf(top, rows[i + 3] + 3.0)
		i += StackPieces.ROW
	if mode == "race":
		top = maxf(top, finish + 2.5)
	return top

func _camera(delta: float) -> void:
	if size.x <= 1.0 or size.y <= 1.0:
		return
	var top := _want_top()
	# Zoom out as the tower grows, up to a point; past that, pan up.
	var span := clampf(top + BELOW, MIN_SPAN, 26.0)
	var ppc := minf(size.x / WIDTH_CELLS, size.y / span)
	var bottom := maxf(-BELOW, top - size.y / ppc)
	var k := 1.0 - exp(-delta * 3.0)
	_ppc = lerpf(_ppc, ppc, k) if _ppc > 0.0 else ppc
	_bottom = lerpf(_bottom, bottom, k)

func to_screen(c: Vector2) -> Vector2:
	var sh := Vector2(sin(t * 61.0), cos(t * 47.0)) * shake * _ppc * 0.25
	return Vector2(size.x * 0.5 + c.x * _ppc, size.y - (c.y - _bottom) * _ppc) + sh

func ppc() -> float:
	return _ppc

# --- Effects -------------------------------------------------------------------------

## A puff of dust where a piece set down (cells).
func puff(at: Vector2, strength := 1.0) -> void:
	for i in range(int(4 + 6 * clampf(strength, 0.0, 1.5))):
		var v := Vector2(_rng.randf_range(-2.0, 2.0), _rng.randf_range(0.2, 1.4)) * strength
		_fx.append(["dust", at + Vector2(_rng.randf_range(-0.8, 0.8), 0), v, 0.6, 0.6, Color(1, 0.93, 0.85, 0.55), _rng.randf_range(0.12, 0.25)])

func sparkle(at: Vector2, col: Color, n := 10) -> void:
	for i in range(n):
		var a := _rng.randf() * TAU
		var v := Vector2(cos(a), sin(a)) * _rng.randf_range(1.0, 3.5)
		_fx.append(["spark", at, v, 0.8, 0.8, col, _rng.randf_range(0.06, 0.12)])

func debris(at: Vector2, col: Color) -> void:
	shake = maxf(shake, 0.6 if mine else 0.3)
	for i in range(8):
		var v := Vector2(_rng.randf_range(-3.0, 3.0), _rng.randf_range(-1.0, 4.0))
		_fx.append(["debris", at, v, 1.2, 1.2, col, _rng.randf_range(0.1, 0.22), _rng.randf() * TAU, _rng.randf_range(-10.0, 10.0)])

func settle_flash(piece_n: int) -> void:
	_settle_fx[piece_n] = t

func hexed(kind: int) -> void:
	hit_kind = kind
	hit_t = t
	sparkle(Vector2(0, height + 2.0), StackCurses.color_of(kind), 24)

# --- Drawing --------------------------------------------------------------------------

func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	StackArt.sky(self, r, t, _bottom + BELOW, 0.35 if out else 0.0, sky)
	var ts := Callable(self, "to_screen")
	var base_tl := to_screen(Vector2(-StackTower.BASE_W * 0.5, 0))
	var base_w := StackTower.BASE_W * _ppc
	StackArt.plinth(self, base_tl, base_w, _ppc, maxf(0.0, size.y - base_tl.y) + 4.0, color)
	if mode == "race":
		var fy := to_screen(Vector2(0, finish)).y
		var lit := clampf(hold / StackTower.HOLD, 0.0, 1.0)
		StackArt.ribbon(self, 0.0, size.x, fy, _ppc, t, lit)
		if big:
			# Centred under the line: the HUD panels sit in the top corners.
			var lfs := maxf(11.0, _ppc * 0.36)
			var lw := _font().get_string_size("FINISH  %d m" % int(round(finish)), HORIZONTAL_ALIGNMENT_LEFT, -1, int(lfs)).x + 14.0
			draw_rect(Rect2((size.x - lw) * 0.5, fy + _ppc * 0.75 - lfs, lw, lfs * 1.3), Color(0.04, 0.03, 0.08, 0.85))
			_text(Vector2(0, fy + _ppc * 0.75), "FINISH  %d m" % int(round(finish)), lfs, StackArt.GOLD, null, HORIZONTAL_ALIGNMENT_CENTER)
	# Pieces (the one in play last, with its drop beam).
	var i := 0
	while i + StackPieces.ROW <= rows.size():
		var piece_n := int(rows[i])
		var kind := int(rows[i + 1])
		var pos := Vector2(rows[i + 2], rows[i + 3])
		var ang := rows[i + 4]
		var flags := int(rows[i + 5])
		var s_tint := Color.TRANSPARENT
		var s_scale := Vector2.ONE
		if _settle_fx.has(piece_n):
			var sage := t - float(_settle_fx[piece_n])
			var sk := clampf(1.0 - sage / 0.35, 0.0, 1.0)
			s_tint = Color(1.0, 0.97, 0.85, 0.45 * sk * sk)
			var sq := sin(clampf(sage / 0.35, 0.0, 1.0) * PI) * 0.08
			s_scale = Vector2(1.0 + sq, 1.0 - sq)
		if flags & StackPieces.F_ACTIVE:
			if mine and big:
				_beam(kind, pos, ang, flags)
				if ghost.x != INF and pos.y - ghost.y > 0.3:
					# Where it lands: plain to see if it would hang over an edge.
					StackArt.piece(self, kind, ghost, ang, flags, _ppc, ts, 0.34, Color(1, 1, 1, 0.3))
			StackArt.piece(self, kind, pos, ang, flags, _ppc, ts, 1.0)
		elif flags & StackPieces.F_LOST:
			StackArt.piece(self, kind, pos, ang, flags, _ppc, ts, 0.45, Color(0.1, 0.05, 0.15, 0.4))
		elif flags & StackPieces.F_SLIP and not out:
			# Giving way: a pulsing warm glow, so the collapse is seen coming.
			StackArt.piece(self, kind, pos, ang, flags, _ppc, ts, 1.0, Color(1.0, 0.35, 0.2, 0.35 + 0.2 * sin(t * 18.0)))
		else:
			var base_tint := Color(0.25, 0.25, 0.3, 0.6) if out else s_tint
			StackArt.piece(self, kind, pos, ang, flags, _ppc, ts, 1.0, base_tint, s_scale)
		i += StackPieces.ROW
	if gust > 0.0:
		_wind()
	for f: Array in _fx:
		var k := float(f[3]) / float(f[4])
		var c: Color = f[5]
		var p := to_screen(f[1])
		var s := float(f[6]) * _ppc
		if f[0] == "debris":
			var rot := float(f[7]) if f.size() >= 8 else 0.0
			draw_set_transform(p, rot, Vector2.ONE)
			draw_rect(Rect2(-s * 0.5, -s * 0.35, s, s * 0.7), Color(c, k))
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		else:
			draw_circle(p, s * (1.6 - k * 0.6) if f[0] == "dust" else s, Color(c, c.a * k))
	if t - hit_t < 1.2 and hit_kind >= 0:
		var k2 := 1.0 - (t - hit_t) / 1.2
		draw_rect(r, Color(StackCurses.color_of(hit_kind), 0.18 * k2))
	if immune and not out:
		var sh_a := 0.35 + 0.15 * sin(t * 6.0)
		draw_rect(r.grow(-2.0), Color("#7ef2d4", sh_a), false, 3.0)
	if not bare:
		_overlay()

func _beam(kind: int, pos: Vector2, ang: float, flags: int) -> void:
	var lo := INF
	var hi := -INF
	var bottom := INF
	for c in StackPieces.corners(kind, pos, ang, flags):
		lo = minf(lo, c.x)
		hi = maxf(hi, c.x)
		bottom = minf(bottom, c.y)
	var a := to_screen(Vector2(lo, bottom))
	var b := to_screen(Vector2(hi, -BELOW - 2.0))
	var col := Color(1, 1, 1, 0.07)
	draw_rect(Rect2(a.x, a.y, b.x - a.x, b.y - a.y), col)
	draw_line(Vector2(a.x, a.y), Vector2(a.x, b.y), Color(1, 1, 1, 0.16), 1.0)
	draw_line(Vector2(b.x, a.y), Vector2(b.x, b.y), Color(1, 1, 1, 0.16), 1.0)

func _wind() -> void:
	var n := 14
	for k in range(n):
		var y := fposmod(k * 53.7, size.y)
		var len := size.x * 0.18
		var x := fposmod(k * 97.3 + t * 520.0 * gust_dir, size.x + len) - len * (0.0 if gust_dir > 0 else -0.0)
		draw_line(Vector2(x, y), Vector2(x - len * 0.6 * gust_dir, y + sin(t * 4.0 + k) * 3.0), Color(1, 1, 1, 0.22), 1.5)

## Name, height and the pane's state, on the pane itself.
func _overlay() -> void:
	var fs := 15.0 if big else 12.0
	var font := _font()
	draw_rect(Rect2(0, 0, size.x, fs + 12.0), Color(0, 0, 0, 0.35))
	draw_rect(Rect2(0, 0, 4, fs + 12.0), color)
	_text(Vector2(10, fs + 4.0), player_name, fs, Color.WHITE, font)
	var right := "%.1f m" % height
	if mode == "survival":
		right = "♥".repeat(maxi(0, lives)) + "♡".repeat(maxi(0, StackTower.LIVES - lives))
	_text(Vector2(size.x - 8.0, fs + 4.0), right, fs, Color(1, 0.55, 0.55) if mode == "survival" else Color(1, 1, 1, 0.85), font, HORIZONTAL_ALIGNMENT_RIGHT)
	if not big:
		# Rival panes: the hex meter as pips under the name.
		for k in range(StackCurses.PIPS):
			var on := k < charge or curse_ready >= 0
			draw_circle(Vector2(12 + k * 10, fs + 20.0), 3.5, StackCurses.color_of(curse_ready) if curse_ready >= 0 else (Color(1, 1, 1, 0.85) if on else Color(1, 1, 1, 0.2)))
	var state := ""
	var scol := Color.WHITE
	if out:
		state = "OUT"
		scol = Color("#ff6b6b")
	elif finished:
		state = "FINISHED" if place <= 0 else _ordinal(place)
		scol = StackArt.GOLD
	elif hold > 0.0 and mode == "race" and not big:
		# Your own HOLD ON is in the HUD's callout column, beside the tower.
		state = "HOLD  %.1f s" % maxf(0.0, StackTower.HOLD - hold)
		scol = StackArt.GOLD.lerp(Color.WHITE, 0.4)
	if state == "":
		return
	if big:
		# Your own tower: only once your round is over (out, or finished).
		_banner(state, scol)
	else:
		# A rival still building: a tab under the name, never across the tower.
		_tab(state, scol, fs + 12.0)

func _banner(text: String, col: Color, at := 0.42) -> void:
	var fs := clampf(size.x * 0.11, 16.0, 44.0)
	var y := size.y * at
	var h := fs * 1.5 + (fs * 0.5 if banner_sub != "" else 0.0)
	draw_rect(Rect2(0, y - fs, size.x, h), Color(0.04, 0.03, 0.08, 1.0))
	_text(Vector2(size.x * 0.5, y + fs * 0.2), text, fs, col, _font(true), HORIZONTAL_ALIGNMENT_CENTER)
	if banner_sub != "":
		_text(Vector2(size.x * 0.5, y + fs * 0.75), banner_sub, maxf(12.0, fs * 0.36), Color(1, 1, 1, 0.85), null, HORIZONTAL_ALIGNMENT_CENTER)

## A small solid tab at the top right of a rival's pane, under the name bar.
func _tab(text: String, col: Color, y: float) -> void:
	var fs := clampf(size.x * 0.055, 12.0, 20.0)
	var f := _font(true)
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(fs)).x + 16.0
	var r := Rect2(size.x - w - 6.0, y + 4.0, w, fs * 1.35)
	draw_rect(r, Color(0.04, 0.03, 0.08, 1.0))
	draw_rect(r, Color(col, 0.6), false, 1.0)
	draw_string_outline(f, Vector2(r.position.x + 8.0, r.position.y + fs * 1.05), text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(fs), 4, Color(0, 0, 0, 0.6))
	draw_string(f, Vector2(r.position.x + 8.0, r.position.y + fs * 1.05), text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(fs), col)

## The screen x span (this view's pixels) of every piece, settled or in
## play, with any part between screen heights y0 and y1, and the plinth.
## The HUD keeps its callouts outside it.
func play_span(y0: float, y1: float) -> Vector2:
	var lo := size.x * 0.5 - StackTower.BASE_W * 0.5 * _ppc
	var hi := size.x * 0.5 + StackTower.BASE_W * 0.5 * _ppc
	var i := 0
	while i + StackPieces.ROW <= rows.size():
		var flags := int(rows[i + 5])
		if not flags & StackPieces.F_LOST:
			var cs := StackPieces.corners(int(rows[i + 1]), Vector2(rows[i + 2], rows[i + 3]), rows[i + 4], flags)
			var plo := INF
			var phi := -INF
			var ytop := INF
			var ybot := -INF
			for c in cs:
				var p := Vector2(size.x * 0.5 + c.x * _ppc, size.y - (c.y - _bottom) * _ppc)
				plo = minf(plo, p.x)
				phi = maxf(phi, p.x)
				ytop = minf(ytop, p.y)
				ybot = maxf(ybot, p.y)
			if ybot >= y0 and ytop <= y1:
				lo = minf(lo, plo)
				hi = maxf(hi, phi)
		i += StackPieces.ROW
	return Vector2(lo, hi)

## Where the ribbon is on screen (this view's pixels), and a cell's size.
func ribbon_y() -> float:
	return size.y - (finish - _bottom) * _ppc

func cell_px() -> float:
	return _ppc

## UiTheme's fonts, loaded by path at run time: naming UiTheme here would
## compile ui_theme.gd (which names the Audio autoload) into every test that
## draws a tower, and a `-s` test script compiles before autoloads exist.
static var _ui: Script

static func _font(display := false) -> Font:
	if _ui == null:
		_ui = load("res://scripts/ui/ui_theme.gd")
	return _ui.display_font() if display else _ui.bold_font()

static func _ordinal(n: int) -> String:
	return "%d%s" % [n, "ST" if n == 1 else ("ND" if n == 2 else ("RD" if n == 3 else "TH"))]

func _text(p: Vector2, s: String, fs: float, col: Color, font: Font = null, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var f := font if font != null else _font()
	var w := -1.0
	var at := p
	if align != HORIZONTAL_ALIGNMENT_LEFT:
		w = size.x
		at.x = 0.0 if align == HORIZONTAL_ALIGNMENT_CENTER else p.x - size.x
	draw_string_outline(f, at, s, align, w, int(fs), 4, Color(0, 0, 0, 0.6))
	draw_string(f, at, s, align, w, int(fs), col)
