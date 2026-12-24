extends Node2D
## Pooled soft glow pop (VFX pass). One additive halo sprite that blooms
## outward and fades -- the "warm light" layer under the hard burst/ring.
##
## Same pooling contract as fx_burst/fx_ring: fire() re-arms, Pool.animate()
## drives update_fx(t), reset_for_pool() parks. update_fx() is a pure function
## of t (FX_CONTRACT gate), zero allocations per frame.
## Author: cykagent (AI agent), VFX pass.

const GlowFx := preload("res://fx/glow_fx.gd")

var live := false
var _r0 := 40.0
var _halo: Sprite2D


func _ready() -> void:
	z_index = 42
	_halo = GlowFx.halo2d(Color.WHITE, 128.0)
	_halo.z_index = 0
	add_child(_halo)


func fire(pos: Vector2, color: Color, radius: float) -> void:
	live = true
	position = pos
	_r0 = clampf(radius, 12.0, 220.0)
	if _halo != null:
		_halo.modulate = Color(color.r, color.g, color.b, 0.8)
		_halo.scale = Vector2.ONE * (_r0 * 0.012)
	modulate = Color.WHITE
	visible = true


## Driven by Pool.animate(); bloom out + fade, pure function of t.
func update_fx(t: float) -> void:
	var e := 1.0 - pow(1.0 - clampf(t, 0.0, 1.0), 2.2)
	if _halo != null:
		_halo.scale = Vector2.ONE * (_r0 * lerpf(0.012, 0.030, e))
		_halo.modulate.a = clampf(0.8 * (1.0 - t * t), 0.0, 1.0)
	modulate.a = clampf(1.0 - t * t * 0.6, 0.0, 1.0)


func reset_for_pool() -> void:
	live = false
	visible = false
	modulate = Color.WHITE