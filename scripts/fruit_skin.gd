class_name FruitSkin
extends Node2D
## 只負責顯示一個水果外觀的節點。水果本體、掉落預覽、下一個預覽都共用它。

@export var tier: int = 0:
	set(value):
		tier = value
		queue_redraw()


func _draw() -> void:
	FruitArt.draw_fruit(self, tier)
	_draw_rim()


## Rim + outline pass (VFX pass 2): a thin darker outline ring for a crisper
## silhouette, a bright rim-light arc on the upper-left, a cool bounce arc on
## the lower-right and a soft inner contact-shadow arc at the bottom, so the
## gradient body reads as a glossy sphere resting in the jar. Four draw_arc
## calls, no allocation, scales with the fruit.
func _draw_rim() -> void:
	var r := FruitDB.radius_of(tier)
	draw_arc(Vector2.ZERO, r * 0.985, 0.0, TAU, 40,
			Color(0.10, 0.06, 0.16, 0.32), maxf(1.2, r * 0.035), true)
	draw_arc(Vector2.ZERO, r * 0.90, deg_to_rad(185), deg_to_rad(305), 24,
			Color(1, 1, 1, 0.38), maxf(1.5, r * 0.05), true)
	draw_arc(Vector2.ZERO, r * 0.90, deg_to_rad(15), deg_to_rad(120), 24,
			Color(0.75, 0.85, 1.0, 0.10), maxf(1.2, r * 0.04), true)
	draw_arc(Vector2.ZERO, r * 0.78, deg_to_rad(30), deg_to_rad(150), 24,
			Color(0.05, 0.02, 0.10, 0.16), maxf(1.5, r * 0.09), true)


## 讓外觀縮放到指定的顯示半徑（用於 UI 裏的小預覽）
func fit_to_radius(display_radius: float) -> void:
	var s := display_radius / FruitDB.radius_of(tier)
	scale = Vector2(s, s)
