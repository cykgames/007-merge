extends CPUParticles2D
## Pooled one-shot particle burst (W6).
##
## The old Fx.burst() built a CPUParticles2D + a Gradient + a SceneTreeTimer on
## every merge and freed them 0.9 s later. This node is built ONCE per pool
## slot: fire() re-arms it, Pool.animate() drives it, reset_for_pool() parks it.
## Steady state: zero nodes created, zero timers, zero frees.
## Author: cykagent (AI agent), W6 polish wave.

var live := false
var _life := 0.62


func _ready() -> void:
	texture = Fx.dot_texture()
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


func fire(pos: Vector2, tint: Color, radius: float, count: int) -> void:
	live = true
	position = pos
	color = tint
	amount = clampi(count, 6, 24)
	_life = 0.50 + clampf(radius / 900.0, 0.0, 0.30)
	lifetime = _life
	gravity = Vector2(0, 760.0 + radius * 4.2)
	initial_velocity_min = radius * 2.6
	initial_velocity_max = radius * 7.2
	scale_amount_min = radius * 0.006
	scale_amount_max = radius * 0.014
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


func life_time() -> float:
	return _life + 0.10
