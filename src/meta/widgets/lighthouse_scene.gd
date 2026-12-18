class_name LighthouseScene
extends Control
## Animated backdrop of the boot and title screens (灯塔守夜): fog, moon and a rotating lighthouse beam over the sea
## (assets/shaders/ui_lighthouse_bg.gdshader), with the castle, the cliff and lighthouse tower, swaying tentacles,
## flickering windows and an occasional lightning strike drawn on top. Purely decorative; ignores the mouse.
## Layout is defined on a 1280x720 reference and scaled to the control size.

const REF := Vector2(1280, 720)
const SIL := Color(0.03, 0.02, 0.05)          # silhouette colour of castle / cliff
const SIL_FAR := Color(0.07, 0.035, 0.1)      # tentacles behind the castle
const WINDOW := Color(1.0, 0.75, 0.36)

## Darkens the whole scene (boot screen uses ~0.8 so the progress ring stands out).
var dim: float = 1.0:
	set(v):
		dim = v
		if _mat != null:
			_mat.set_shader_parameter("dim", v)
## Castle centre x on the reference canvas (title: right side; boot: a bit further right).
var castle_x: float = 960.0
## Seconds between lightning strikes (random in this range). 0,0 disables lightning.
var lightning_every := Vector2(9.0, 16.0)

var _sky: ColorRect
var _mat: ShaderMaterial
var _t: float = 0.0
var _rng := RandomNumberGenerator.new()
var _windows: Array = []       # [Vector2 pos (ref), phase, speed]
var _next_strike: float = 0.0
var _flash: float = 0.0
var _strike_t: float = -10.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	MetaUI.fill(self)


func _ready() -> void:
	_rng.seed = 727
	_sky = ColorRect.new()
	_sky.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sky.show_behind_parent = true
	MetaUI.fill(_sky)
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://assets/shaders/ui_lighthouse_bg.gdshader")
	_mat.set_shader_parameter("dim", dim)
	_sky.material = _mat
	add_child(_sky)
	resized.connect(_on_resized)
	_on_resized()
	_make_windows()
	_next_strike = _rng.randf_range(3.0, 5.0)


func _on_resized() -> void:
	if _mat != null:
		_mat.set_shader_parameter("res", size)


func _make_windows() -> void:
	_windows.clear()
	for _i in range(34):
		var ox = _rng.randf_range(-0.3, 0.3)
		var hmax = 0.8 * maxf(0.08, 1.0 - absf(ox) / 0.35)
		_windows.append([Vector2(ox, _rng.randf_range(0.05, hmax)), _rng.randf() * TAU, _rng.randf_range(0.6, 2.4)])


func _process(delta: float) -> void:
	_t += delta
	if lightning_every.y > 0.0:
		_next_strike -= delta
		if _next_strike <= 0.0:
			_strike_t = _t
			_next_strike = _rng.randf_range(lightning_every.x, lightning_every.y)
	var st = _t - _strike_t
	# double strike: a sharp flash, a short gap, a weaker second flash, then a slow fade
	_flash = 0.0
	if st >= 0.0 and st < 1.6:
		var first = 1.0 if st < 0.06 else exp(-(st - 0.06) * 10.0)
		var second = 0.0 if st < 0.24 else 0.75 * exp(-(st - 0.24) * 3.5)
		_flash = maxf(first, second)
	_mat.set_shader_parameter("flash", _flash)
	queue_redraw()


## Forces a lightning strike now (used by screenshots / the recording tool).
func strike() -> void:
	_strike_t = _t


func _s() -> Vector2:
	return size / REF


func _p(x: float, y: float) -> Vector2:
	var s = _s()
	return Vector2(x * s.x, y * s.y)


func _draw() -> void:
	var s = _s()
	var base_y = 480.0
	var sc = 320.0
	# the giant shape in the sky, only visible against the lightning
	if _flash > 0.02:
		_draw_tentacle(Vector2(castle_x + 260, 760), Vector2(-1, -1.25), 620.0, 90.0, 1.7, Color(0.02, 0.01, 0.04, _flash * 0.9))
		_draw_tentacle(Vector2(castle_x - 330, 760), Vector2(0.55, -1.3), 560.0, 70.0, 2.3, Color(0.02, 0.01, 0.04, _flash * 0.8))
	# tentacles behind the castle, swaying slowly
	var tent := [[castle_x - 140, -1.0, 0.0], [castle_x + 150, 1.0, 1.3], [castle_x - 80, -1.0, 2.1], [castle_x + 90, 1.0, 3.4]]
	for i in range(tent.size()):
		var tt = tent[i]
		var sway = sin(_t * 0.55 + float(tt[2])) * 0.35
		_draw_tentacle(Vector2(float(tt[0]), base_y), Vector2(float(tt[1]) * (0.45 + sway), -1.0), 230.0 + 30.0 * i, 18.0, 5.0 + i, SIL_FAR)
	_draw_castle(castle_x, base_y, sc)
	# windows
	for w in _windows:
		var wp: Vector2 = w[0]
		var a = 0.55 + 0.45 * sin(_t * float(w[2]) + float(w[1]))
		if _flash > 0.3:
			a *= 0.5
		var pos = _p(castle_x + wp.x * sc, base_y - wp.y * sc)
		draw_rect(Rect2(pos, Vector2(3, 6) * s), Color(WINDOW, clampf(a, 0.15, 1.0)))
	# cliff + lighthouse tower (left)
	var cliff = PackedVector2Array([_p(0, 720), _p(0, 470), _p(60, 455), _p(150, 470), _p(230, 510), _p(300, 560), _p(330, 720)])
	draw_colored_polygon(cliff, Color(0.02, 0.015, 0.035))
	var tower = PackedVector2Array([_p(120, 462), _p(125, 340), _p(143, 340), _p(148, 462)])
	draw_colored_polygon(tower, Color(0.045, 0.032, 0.06))
	draw_rect(Rect2(_p(118, 334), Vector2(32, 7) * s), Color(0.045, 0.032, 0.06))      # gallery
	draw_colored_polygon(PackedVector2Array([_p(124, 302), _p(134, 290), _p(144, 302)]), Color(0.045, 0.032, 0.06))   # roof
	draw_rect(Rect2(_p(125, 301), Vector2(18, 3) * s), Color(0.045, 0.032, 0.06))
	# a few rocks at the shore
	draw_colored_polygon(PackedVector2Array([_p(330, 720), _p(310, 640), _p(360, 600), _p(420, 660), _p(460, 720)]), Color(0.025, 0.018, 0.04))


func _draw_castle(cx: float, base: float, sc: float) -> void:
	var col = SIL
	if _flash > 0.02:
		col = SIL.lerp(Color(0.12, 0.1, 0.2), _flash * 0.5)
	var towers := [[0.0, 1.0, 0.075], [-0.11, 0.72, 0.05], [0.11, 0.74, 0.05], [-0.2, 0.5, 0.045], [0.21, 0.52, 0.045],
			[-0.29, 0.33, 0.04], [0.3, 0.31, 0.04], [-0.05, 0.6, 0.03], [0.06, 0.62, 0.03]]
	for tw in towers:
		var x = cx + float(tw[0]) * sc
		var top = base - float(tw[1]) * sc * 0.9
		var ww = float(tw[2]) * sc
		draw_colored_polygon(PackedVector2Array([_p(x - ww / 2, top), _p(x + ww / 2, top), _p(x + ww / 2, base), _p(x - ww / 2, base)]), col)
		var sp = top - ww * 1.9
		draw_colored_polygon(PackedVector2Array([_p(x - ww * 0.62, top), _p(x, sp), _p(x + ww * 0.62, top)]), col)
		draw_line(_p(x, sp), _p(x, sp - ww * 0.6), col, maxf(1.5, ww * 0.08 * _s().x))
	draw_colored_polygon(PackedVector2Array([_p(cx - 0.34 * sc, base - 0.18 * sc), _p(cx + 0.34 * sc, base - 0.18 * sc), _p(cx + 0.34 * sc, base + 2), _p(cx - 0.34 * sc, base + 2)]), col)
	for i in range(-16, 17):
		var x = cx + i * 0.02 * sc
		draw_rect(Rect2(_p(x, base - 0.21 * sc), Vector2(0.011 * sc, 0.04 * sc) * _s()), col)


## Tapering, curling tentacle from `root` in direction `dir` (ref coords), drawn as one polygon.
func _draw_tentacle(root: Vector2, dir: Vector2, length: float, width: float, curl: float, col: Color) -> void:
	var n = 32
	var d = dir.normalized()
	var perp = Vector2(-d.y, d.x)
	var mid: Array = []
	for i in range(n + 1):
		var f = float(i) / n
		var bend = sin(f * curl + _t * 0.4 + root.x * 0.01) * 0.18 * length * f
		mid.append(root + d * length * f + perp * bend)
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	for i in range(n + 1):
		var a: Vector2 = mid[maxi(i - 1, 0)]
		var b: Vector2 = mid[mini(i + 1, n)]
		var nrm = (b - a).normalized()
		nrm = Vector2(-nrm.y, nrm.x)
		var w = (width * (1.0 - float(i) / n) + 1.0) * 0.5
		left.append(_p(mid[i].x + nrm.x * w, mid[i].y + nrm.y * w))
		right.append(_p(mid[i].x - nrm.x * w, mid[i].y - nrm.y * w))
	right.reverse()
	var poly = left + right
	if Geometry2D.triangulate_polygon(poly).is_empty():
		for i in range(n):   # self-intersecting after a strong curl: fall back to segments
			draw_line(_p(mid[i].x, mid[i].y), _p(mid[i + 1].x, mid[i + 1].y), col, (width * (1.0 - float(i) / n) + 1.5) * _s().x)
		return
	draw_colored_polygon(poly, col)
