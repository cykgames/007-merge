extends Node2D
## Pooled merge shockwave ring (W6). Replaces the old per-merge Node2D + Tween
## + deferred queue_free: one node per pool slot, redrawn from update_fx().
## Author: cykagent (AI agent), W6 polish wave.

var live := false
var _r := 20.0
var _w := 6.0
var _inner := Color(1, 1, 1, 1)
var _outer := Color(1, 1, 1, 1)


func _ready() -> void:
	z_index = 44


func fire(pos: Vector2, color: Color, radius: float) -> void:
	live = true
	position = pos
	rotation = randf() * TAU
	_r = clampf(radius * 0.55, 14.0, 120.0)
	_w = clampf(radius * 0.10, 2.0, 13.0)
	_outer = Color(1, 1, 1, 0.92)
	_inner = Color(color.r, color.g, color.b, 0.95)
	modulate = Color.WHITE
	visible = true
	queue_redraw()


## Driven by Pool.animate(); radius eases out while the ring thins and fades.
func update_fx(t: float) -> void:
	var e := 1.0 - pow(1.0 - clampf(t, 0.0, 1.0), 2.6)
	_r = lerpf(16.0, 26.0 + _r * 3.4, e)
	_w = maxf(1.2, _w * (1.0 - 0.65 * t))
	modulate.a = clampf(1.0 - t * t * 1.15, 0.0, 1.0)
	queue_redraw()


func reset_for_pool() -> void:
	live = false
	visible = false
	modulate = Color.WHITE


func _draw() -> void:
	draw_arc(Vector2.ZERO, _r, 0.0, TAU, 44, _outer, _w, true)
	draw_arc(Vector2.ZERO, _r * 0.68, 0.0, TAU, 32, _inner, maxf(1.4, _w * 0.6), true)
