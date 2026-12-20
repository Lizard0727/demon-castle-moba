extends Control
## Loaded with preload (no class_name), see hud.gd.
## Top-centre match info strip (检讨会 P31): team kills (ally : enemy, big), towers each side has destroyed (small, beside
## the kills) and the neutral objective timers (深渊巨兽 / 魔王) on the second row. Touch also puts the match clock on the
## second row (the desktop clock stays in the score strip, top right). Pure drawing, ignores the mouse.
## Footprint: desktop 340 x 44 at y 4 (the notice line starts at y 52); touch 340 x 44 at y 4 (notice at y 50).

const W := 340.0
const H := 44.0
const ALLY := Color(0.55, 0.85, 1.0)
const ENEMY := Color(1.0, 0.55, 0.5)
const DIM := Color(0.82, 0.8, 0.86)
const OBJ := Color(0.95, 0.85, 0.6)

var kills := [0, 0]        ## [ally, enemy]
var towers := [0, 0]       ## towers destroyed BY [ally, enemy]
var objectives := ""       ## second row, e.g. "深渊巨兽 1:32   魔王 9:54"
var clock := ""            ## touch only: shown first on the second row


func _init():
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2(W, H)
	custom_minimum_size = size


func set_values(k: Array, t: Array, obj: String, clk: String = "") -> void:
	var nk = [int(k[0]), int(k[1])]
	var nt = [int(t[0]), int(t[1])]
	if nk == kills and nt == towers and obj == objectives and clk == clock:
		return
	kills = nk
	towers = nt
	objectives = obj
	clock = clk
	queue_redraw()


## Second-row text as drawn (tests read it).
func second_row() -> String:
	if clock == "":
		return objectives
	return clock + "     " + objectives if objectives != "" else clock


func _draw():
	var f = get_theme_default_font()
	var bg = StyleBoxFlat.new()
	bg.bg_color = Color(0.03, 0.02, 0.06, 0.62)
	bg.border_color = Color(0.8, 0.62, 0.3, 0.55)
	bg.set_border_width_all(1)
	bg.set_corner_radius_all(4)
	draw_style_box(bg, Rect2(Vector2.ZERO, size))
	var cx = size.x * 0.5
	# row 1: "推塔 4   14 : 9   推塔 2"
	var colon_w = f.get_string_size(":", HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
	draw_string(f, Vector2(cx - colon_w * 0.5, 21), ":", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(0.9, 0.88, 0.8))
	var kl = str(kills[0])
	var kr = str(kills[1])
	var klw = f.get_string_size(kl, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x
	draw_string_outline(f, Vector2(cx - 12 - klw, 22), kl, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, 4, Color(0, 0, 0, 0.9))
	draw_string(f, Vector2(cx - 12 - klw, 22), kl, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, ALLY)
	draw_string_outline(f, Vector2(cx + 12, 22), kr, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, 4, Color(0, 0, 0, 0.9))
	draw_string(f, Vector2(cx + 12, 22), kr, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, ENEMY)
	var tl = "推塔 %d" % towers[0]
	var tr = "推塔 %d" % towers[1]
	var tlw = f.get_string_size(tl, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	draw_string(f, Vector2(cx - 62 - tlw, 20), tl, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, ALLY.lerp(DIM, 0.4))
	draw_string(f, Vector2(cx + 62, 20), tr, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, ENEMY.lerp(DIM, 0.4))
	# row 2: objective timers (and the clock on touch)
	draw_line(Vector2(10, 27), Vector2(size.x - 10, 27), Color(0.8, 0.62, 0.3, 0.25), 1.0)
	draw_string(f, Vector2(0, 40), second_row(), HORIZONTAL_ALIGNMENT_CENTER, size.x, 13, OBJ)
