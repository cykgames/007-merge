extends Node2D
## Pooled merge shockwave ring (W6). Replaces the old per-merge Node2D + Tween
## + deferred queue_free: one node per pool slot, redrawn from update_fx().
## Author: cykagent (AI agent), W6 polish wave.

var live := false
## Current draw state (recomputed from t every frame, never fed back into
## itself) and the fire() base values they are derived from.
var _r := 20.0
var _w := 6.0
var _r0 := 20.0
var _w0 := 6.0
var _inner := Color(1, 1, 1, 1)
var _outer := Color(1, 1, 1, 1)
## Soft additive glow that rides along with the shockwave (VFX pass). Pure
## function of t like everything else here -- the FX_CONTRACT gate drives this
## node at 30/60/120 fps and demands identical results.
var _halo: Sprite2D


func _ready() -> void:
	z_index = 44
	const GlowFx := preload("res://fx/glow_fx.gd")
	_halo = GlowFx.halo2d(Color.WHITE, 128.0)
	_halo.z_index = 0
	add_child(_halo)


func fire(pos: Vector2, color: Color, radius: float) -> void:
	live = true
	position = pos
	rotation = randf() * TAU
	_r0 = clampf(radius * 0.55, 14.0, 120.0)
	_w0 = clampf(radius * 0.10, 2.0, 13.0)
	_r = _r0
	_w = _w0
	_outer = Color(1, 1, 1, 0.92)
	_inner = Color(color.r, color.g, color.b, 0.95)
	if _halo != null:
		_halo.modulate = Color(color.r, color.g, color.b, 0.55)
		_halo.scale = Vector2.ONE * (_r * 0.018)
	modulate = Color.WHITE
	visible = true
	queue_redraw()


## Driven by Pool.animate(); radius eases out while the ring thins and fades.
##
## Contract (W6 review MEDIUM-1): update_fx() runs once per FRAME, so every
## value it writes must be a pure function of t and the fire() base. The first
## revision read _r/_w on the right-hand side, which made the ring a per-frame
## feedback loop: per-frame gain 3.4*e exceeds 1 once t > 0.125, so the ring hit
## ~2e4 px inside its own 0.46 s life and the final size depended on the frame
## rate (3.6e12 px at 60 fps vs 1.0e23 at 120 fps). fx_float/fx_burst were
## already t-driven; the tools/w6_polish_test.gd FX_CONTRACT section drives this
## node at 30/60/120 fps and requires identical results.
func update_fx(t: float) -> void:
	var e := 1.0 - pow(1.0 - clampf(t, 0.0, 1.0), 2.6)
	_r = lerpf(16.0, 26.0 + _r0 * 3.4, e)
	_w = maxf(1.2, _w0 * (1.0 - 0.65 * t))
	modulate.a = clampf(1.0 - t * t * 1.15, 0.0, 1.0)
	if _halo != null:
		# Glow follows the ring radius (pure function of t via _r) and fades.
		_halo.scale = Vector2.ONE * (_r * 0.018)
		_halo.modulate.a = clampf(0.55 * (1.0 - t * t * 1.3), 0.0, 1.0)
	queue_redraw()


func reset_for_pool() -> void:
	live = false
	visible = false
	modulate = Color.WHITE


func _draw() -> void:
	draw_arc(Vector2.ZERO, _r, 0.0, TAU, 44, _outer, _w, true)
	draw_arc(Vector2.ZERO, _r * 0.68, 0.0, TAU, 32, _inner, maxf(1.4, _w * 0.6), true)
