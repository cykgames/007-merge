class_name SkillIcon
extends Node2D
## Hand-drawn skill glyphs for the HUD buttons (W6).
##
## The buttons used to be text-only, so the three skills were indistinguishable
## at a glance. Each glyph is built from real primitives (circles, arcs,
## polylines, polygons) instead of an emoji font, so it renders identically on
## every device and costs zero APK bytes.
## Author: cykagent (AI agent), W6 polish wave.

@export var kind: String = "hammer":
	set(value):
		kind = value
		queue_redraw()

@export var tint: Color = Color.WHITE:
	set(value):
		tint = value
		queue_redraw()

## Radius the glyph is designed around; the caller scales the node if needed.
@export var size_r: float = 17.0:
	set(value):
		size_r = maxf(4.0, value)
		queue_redraw()

## Conservative half-extent of the drawn art, in units of size_r. The bomb's
## spark alone reaches (1.40r, -1.66r) from the centre, so a glyph is NOT
## contained by its radius. Callers reserve a column with this constant and
## tools/w6_polish_test.gd uses it to prove the button label never draws on top
## of the glyph (W6 review HIGH-2).
const DRAW_EXTENT := 1.7


## Reserved square half-size for a glyph of the given radius.
static func extent_for(radius: float) -> float:
	return radius * DRAW_EXTENT


func _draw() -> void:
	match kind:
		"shuffle":
			_shuffle()
		"rainbow":
			_rainbow()
		"hammer":
			_hammer()
		_:
			# A typo used to fall through to the hammer and look plausible. Draw a
			# loud placeholder instead so the mistake is visible in one frame.
			push_warning("SkillIcon: unknown glyph kind '%s'" % kind)
			draw_rect(Rect2(-size_r, -size_r, size_r * 2.0, size_r * 2.0),
					Color(1.0, 0.2, 0.35, 0.8), false, 3.0, true)


## Hammer/smash: a heavy head with an impact shockwave.
func _hammer() -> void:
	var r := size_r
	draw_circle(Vector2(-r * 0.15, r * 0.18), r * 0.78, Color(0.16, 0.13, 0.22, 0.95))
	draw_circle(Vector2(-r * 0.15, r * 0.18), r * 0.66, tint)
	draw_circle(Vector2(-r * 0.38, -r * 0.05), r * 0.22, Color(1, 1, 1, 0.55))
	draw_line(Vector2(r * 0.20, -r * 0.30), Vector2(r * 0.62, -r * 0.86),
			Color("8a6a3a"), maxf(2.0, r * 0.16), true)
	draw_circle(Vector2(r * 0.68, -r * 0.94), r * 0.20, Color("ffd166"))
	for i in 3:
		draw_arc(Vector2(r * 0.68, -r * 0.94), r * (0.36 + 0.18 * float(i)),
				-2.4, -0.6, 12, Color(1.0, 0.82, 0.4, 0.75 - 0.2 * float(i)),
				maxf(1.2, r * 0.08), true)


## Shuffle: two crossing paths with arrowheads -- "everything moves".
func _shuffle() -> void:
	var r := size_r
	var w := maxf(2.0, r * 0.16)
	var a := PackedVector2Array([Vector2(-r, -r * 0.55), Vector2(0.0, 0.0), Vector2(r, r * 0.55)])
	var b := PackedVector2Array([Vector2(-r, r * 0.55), Vector2(0.0, 0.0), Vector2(r, -r * 0.55)])
	draw_polyline(a, tint, w, true)
	draw_polyline(b, Color(tint.r, tint.g, tint.b, 0.6), w, true)
	for tip in [Vector2(r, r * 0.55), Vector2(r, -r * 0.55)]:
		var dir := Vector2(1.0, signf(tip.y) * 0.55).normalized()
		var side := dir.orthogonal()
		draw_colored_polygon(PackedVector2Array([
				tip + dir * r * 0.42,
				tip + side * r * 0.28,
				tip - side * r * 0.28]), tint)
	draw_circle(Vector2.ZERO, r * 0.18, Color("8ef6c0"))


## Rainbow fruit: three hue arcs over a four-point star.
func _rainbow() -> void:
	var r := size_r
	for i in 3:
		var col := Color.from_hsv(0.02 + 0.30 * float(i), 0.80, 1.0, 0.95)
		draw_arc(Vector2(0, r * 0.45), r * (0.52 + 0.26 * float(i)), PI, TAU, 22,
				col, maxf(2.2, r * 0.17), true)
	var star := PackedVector2Array()
	for i in 8:
		var a := TAU * float(i) / 8.0 - PI * 0.5
		var rr := r * (0.42 if i % 2 == 0 else 0.17)
		star.append(Vector2(cos(a) * rr, -r * 0.52 + sin(a) * rr))
	draw_colored_polygon(star, Color(1, 1, 1, 0.92))
