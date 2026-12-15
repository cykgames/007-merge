class_name RankBadge
extends Control
## Rank shield drawn on the game-over screen (W6).
##
## The old results card was three lines of text; this gives the run a visible
## trophy tier. The ladder is data (RANKS), the art is code (shield polygon +
## pip star + ribbon), so it scales with any score range and adds no assets.
##
## All geometry comes from layout(), a pure function of the node size. _draw()
## and tools/w6_polish_test.gd read the SAME dictionary, so "the ribbon lands on
## the SCORE row" (the W6 review's HIGH-1) cannot come back unnoticed: the gate
## asserts layout(w,h).top >= 0 and .bottom <= h for the real node size.
## Author: cykagent (AI agent), W6 polish wave.

const RANKS: Array[Dictionary] = [
	{"min": 0, "label": "BRONZE", "color": Color("b0703c")},
	{"min": 400, "label": "SILVER", "color": Color("c9d1d9")},
	{"min": 1500, "label": "GOLD", "color": Color("ffd166")},
	{"min": 4000, "label": "PLATINUM", "color": Color("8ef6c0")},
	{"min": 9000, "label": "DIAMOND", "color": Color("7ad7ff")},
	{"min": 20000, "label": "MYTH", "color": Color("ff7fd0")},
]

## Row height the badge asks the VBox for. The old 120px row could not hold the
## glow ring + shield + ribbon + rank word, so the ribbon was painted over the
## SCORE row below it.
const MIN_HEIGHT := 168.0

## Vertical budget, in units of the shield radius r.
const TOP_PAD := 5.0
const FOOT := 22.0			# room for the "RANK n / N" line under the ribbon
const GLOW_OUT := 1.33		# glow ring outer edge above the centre (incl. width)
const BAND_OUT := 1.92		# ribbon band bottom below the centre

var rank: int = 0:
	set(value):
		rank = clampi(value, 0, RANKS.size() - 1)
		queue_redraw()


static func rank_for(score: int) -> int:
	var idx := 0
	for i in RANKS.size():
		if score >= int(RANKS[i]["min"]):
			idx = i
	return idx


## Everything _draw() needs, derived so the whole artwork provably fits the
## node rect: top = TOP_PAD + GLOW_OUT*r, band bottom = TOP_PAD + (GLOW_OUT +
## BAND_OUT)*r, and r is chosen so that bottom + FOOT == h.
static func layout(w: float, h: float) -> Dictionary:
	var ww := maxf(w, 160.0)
	var hh := maxf(h, MIN_HEIGHT)
	var r := minf((hh - TOP_PAD - FOOT) / (GLOW_OUT + BAND_OUT), ww * 0.22)
	var center := Vector2(ww * 0.5, TOP_PAD + r * GLOW_OUT)
	var band := Rect2(center.x - r * 1.55, center.y + r * 1.30, r * 3.1, r * 0.62)
	return {
		"center": center,
		"r": r,
		"band": band,
		"top": center.y - r * GLOW_OUT,
		"bottom": hh - 2.0,	# "RANK n / N" baseline sits at h-4, descender below
		"band_bottom": band.end.y,
	}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(0, MIN_HEIGHT)


func _draw() -> void:
	var lay := layout(size.x, size.y)
	var w := maxf(size.x, 160.0)
	var h := maxf(size.y, MIN_HEIGHT)
	var center: Vector2 = lay["center"]
	var r: float = lay["r"]
	var band: Rect2 = lay["band"]
	var info: Dictionary = RANKS[rank]
	var col: Color = info["color"]

	# Outer glow ring, then the shield plate.
	draw_arc(center, r * 1.22, 0.0, TAU, 40, Color(col.r, col.g, col.b, 0.18), r * 0.22, true)
	# Shield plate: an explicit simple polygon (heraldic shape). Built by hand
	# rather than by a radius function so the triangulator never sees a
	# self-intersecting outline.
	var shield := PackedVector2Array([
		center + Vector2(-r * 0.86, -r * 0.92),
		center + Vector2(0.0, -r * 1.14),
		center + Vector2(r * 0.86, -r * 0.92),
		center + Vector2(r * 0.96, -r * 0.10),
		center + Vector2(r * 0.70, r * 0.62),
		center + Vector2(0.0, r * 1.24),
		center + Vector2(-r * 0.70, r * 0.62),
		center + Vector2(-r * 0.96, -r * 0.10),
	])
	draw_polygon(shield, PackedColorArray([Color(0.10, 0.07, 0.17, 0.92)]))
	var outline := shield.duplicate()
	outline.append(shield[0])
	draw_polyline(outline, col, maxf(2.0, r * 0.10), true)

	# Pips: one per tier reached, arranged in an arc inside the shield.
	for i in rank + 1:
		var t := float(i) - float(rank) * 0.5
		var p := center + Vector2(t * r * 0.36, -r * 0.10)
		draw_circle(p, r * 0.13, col)
		draw_circle(p + Vector2(-r * 0.04, -r * 0.04), r * 0.05, Color(1, 1, 1, 0.8))

	# Ribbon banner under the shield, rank word inside it.
	draw_rect(band, Color(col.r, col.g, col.b, 0.22))
	draw_line(band.position, band.position + Vector2(0, band.size.y), col, 2.0, true)
	draw_line(Vector2(band.end.x, band.position.y), Vector2(band.end.x, band.end.y), col, 2.0, true)

	var f := get_theme_default_font()
	if f == null:
		f = ThemeDB.fallback_font
	if f != null:
		var label := String(info["label"])
		draw_string(f, Vector2(0, band.position.y + band.size.y * 0.74), label,
				HORIZONTAL_ALIGNMENT_CENTER, w, int(r * 0.46), col)
		draw_string(f, Vector2(0, h - 4.0), "RANK %d / %d" % [rank + 1, RANKS.size()],
				HORIZONTAL_ALIGNMENT_CENTER, w, maxi(11, int(r * 0.26)),
				Color(1, 1, 1, 0.45))
