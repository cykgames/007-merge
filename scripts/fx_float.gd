extends Label
## Pooled floating text (score popups, combo tags, announcements) (W6).
## One Label per pool slot; theme overrides are applied once in _ready(), the
## pop/rise/fade curve runs from Pool.animate() instead of a per-popup Tween.
## Author: cykagent (AI agent), W6 polish wave.

var live := false
var _from := Vector2.ZERO
var _rise := 90.0
var _font_size := 34


func _ready() -> void:
	horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	custom_minimum_size = Vector2(320, 0)
	z_index = 60
	pivot_offset = Vector2(160.0, 18.0)
	add_theme_color_override("font_outline_color", Color(0.08, 0.03, 0.12, 0.85))
	add_theme_constant_override("outline_size", 7)


func fire(pos: Vector2, msg: String, tint: Color, font_size: int, rise: float) -> void:
	live = true
	text = msg
	_rise = rise
	if font_size != _font_size:
		_font_size = font_size
		add_theme_font_size_override("font_size", font_size)
		add_theme_constant_override("outline_size", maxi(4, font_size / 5))
	_from = pos - Vector2(160.0, float(font_size) * 0.6)
	position = _from
	modulate = Color(tint.r, tint.g, tint.b, 1.0)
	scale = Vector2.ONE * 0.5
	visible = true


## Driven by Pool.animate(): pop in, ease up, fade out. No allocations.
func update_fx(t: float) -> void:
	var rise_e := 1.0 - pow(1.0 - clampf(t * 1.7, 0.0, 1.0), 2.2)
	position = _from + Vector2(0.0, -_rise * rise_e)
	var pop := 1.0 if t > 0.22 else lerpf(0.55, 1.06, t / 0.22)
	scale = Vector2.ONE * pop
	modulate.a = clampf(1.0 - maxf(0.0, (t - 0.55) / 0.45), 0.0, 1.0)


func reset_for_pool() -> void:
	live = false
	visible = false
	modulate = Color.WHITE
	text = ""
