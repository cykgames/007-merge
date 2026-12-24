extends CPUParticles2D
## Pooled one-shot particle burst (W6).
##
## The old Fx.burst() built a CPUParticles2D + a Gradient + a SceneTreeTimer on
## every merge and freed them 0.9 s later. This node is built ONCE per pool
## slot: fire() re-arms it, Pool.animate() drives it, reset_for_pool() parks it.
## Steady state: zero nodes created, zero timers, zero frees.
## Author: cykagent (AI agent), W6 polish wave.

var live := false

## Shared additive blend for the soft glow particles (one material, all bursts).
static var _add_mat: CanvasItemMaterial


func _ready() -> void:
	# Soft radial glow sprite (shared kit texture) instead of the old hard
	# 16 px dot, drawn additively so overlapping sparks bloom instead of
	# stacking as flat discs. Particle COUNT is unchanged (budget untouched).
	const GlowFx := preload("res://fx/glow_fx.gd")
	var glow := GlowFx.glow_texture()
	texture = glow if glow != null else Fx.dot_texture()
	if _add_mat == null:
		_add_mat = CanvasItemMaterial.new()
		_add_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	material = _add_mat
	emitting = false
	one_shot = true
	explosiveness = 1.0
	direction = Vector2.UP
	spread = 180.0
	damping_min = 40.0
	damping_max = 90.0
	emission_shape = CPUParticles2D.EMISSION_SHAPE_POINT
	z_index = 45
	# One shared white->transparent alpha ramp; the tint comes from `color`,
	# so re-tinting a burst never builds a new Gradient.
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 1))
	ramp.set_color(1, Color(1, 1, 1, 0))
	color_ramp = ramp


## Particle budget for ONE burst. `count` is clamped into this range on purpose:
## CPU particle cost is linear in the count, so the loudest call in the game
## (DOUBLE MELON BOOM asks for 40) sets the ceiling. The clamp used to be an
## undocumented 24, which silently cut that boom by 40 % and the hammer burst
## (26) by 8 % -- W6 review LOW-6. tools/w6_polish_test.gd asserts every caller
## in game.gd fits under MAX_PARTICLES, so a future "ask for 200" cannot be
## quietly truncated again.
const MIN_PARTICLES := 6
const MAX_PARTICLES := 40


func fire(pos: Vector2, tint: Color, radius: float, count: int) -> void:
	live = true
	position = pos
	color = tint
	amount = clampi(count, MIN_PARTICLES, MAX_PARTICLES)
	lifetime = 0.50 + clampf(radius / 900.0, 0.0, 0.30)
	gravity = Vector2(0, 760.0 + radius * 4.2)
	initial_velocity_min = radius * 2.6
	initial_velocity_max = radius * 7.2
	# glow.png is 128 px vs the old 16 px dot: divide the scale by ~6 so the
	# soft blobs keep (slightly larger) the old footprint.
	scale_amount_min = radius * 0.001
	scale_amount_max = radius * 0.0022
	modulate = Color.WHITE
	visible = true
	emitting = true
	restart()


## Driven by Pool.animate() -- nothing here allocates.
func update_fx(t: float) -> void:
	modulate.a = clampf(1.0 - t * t * t * 0.9, 0.0, 1.0)


func reset_for_pool() -> void:
	live = false
	emitting = false
	visible = false
	modulate = Color.WHITE
