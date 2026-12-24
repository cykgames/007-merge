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


## Subtle rim light (VFX pass): a bright arc on the upper-left and a soft
## shadow arc on the lower-right, so fruits read as lit spheres instead of
## flat discs. Two draw_arc calls, no allocation, scales with the fruit.
func _draw_rim() -> void:
	var r := FruitDB.radius_of(tier)
	draw_arc(Vector2.ZERO, r * 0.92, deg_to_rad(190), deg_to_rad(310), 24,
			Color(1, 1, 1, 0.16), maxf(1.5, r * 0.045), true)
	draw_arc(Vector2.ZERO, r * 0.92, deg_to_rad(20), deg_to_rad(140), 24,
			Color(0, 0, 0, 0.10), maxf(1.5, r * 0.04), true)


## 讓外觀縮放到指定的顯示半徑（用於 UI 裏的小預覽）
func fit_to_radius(display_radius: float) -> void:
	var s := display_radius / FruitDB.radius_of(tier)
	scale = Vector2(s, s)
