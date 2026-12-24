class_name Fruit
extends RigidBody2D
## 一個可以掉落、滾動、與同伴合成的水果。
## 只負責「發現自己該合成了」，真正的合成由 game.gd 統一處理。
##
## W6：水果進池。舊版每顆水果都是 instantiate + queue_free，還順手 new 一個
## CircleShape2D、開一條 Tween。現在：
##   * 碰撞形狀依半徑快取共用（12 種半徑 = 12 個 shape，永不增加）
##   * 出生動畫用 _process 推進（零配置、零 Tween）
##   * take_from_pool() / reset_for_pool() 是 Pool 的契約，穩定狀態下
##     投放與合成不再建立或銷毀任何節點
## Author: cykagent (AI agent), W6 polish wave.

signal merge_requested(a: Fruit, b: Fruit)

const GlowFx := preload("res://fx/glow_fx.gd")

## 半徑 -> 共用碰撞形狀。水果外形只有 12 種，shape 重複使用即可。
static var _shapes := {}

var tier: int = 0
var radius: float = 24.0

## 正在合成中的水果不再參與任何判定，等待歸還池子
var is_merging: bool = false

## 落地（碰到過任何東西）之後才納入死亡線判定，否則剛投放就會誤判
var has_landed: bool = false

## 出生彈出動畫進度（0..1），由 _process 推進，不用 Tween
var _pop := 1.0

const POP_TIME := 0.24

@onready var _shape: CollisionShape2D = $Shape
@onready var skin: FruitSkin = $Skin


static func circle_shape(r: float) -> CircleShape2D:
	var key := int(round(r * 10.0))
	if not _shapes.has(key):
		var s := CircleShape2D.new()
		s.radius = r
		_shapes[key] = s
	return _shapes[key]


## 必須在 add_child 之前調用（池內節點可能已經在樹裡，則立即套用）
func setup(t: int) -> void:
	tier = t
	radius = FruitDB.radius_of(t)
	if is_node_ready():
		_apply_tier()


func _ready() -> void:
	_apply_tier()
	body_entered.connect(_on_body_entered)
	set_process(false)


func _apply_tier() -> void:
	_shape.shape = circle_shape(radius)
	skin.tier = tier
	# 大水果更重，堆疊時不會被小水果頂飛
	mass = maxf(0.4, radius * radius / 900.0)


func _process(delta: float) -> void:
	if _pop >= 1.0:
		set_process(false)
		return
	_pop = minf(_pop + delta / POP_TIME, 1.0)
	# Back-ease-out pop: overshoot then settle, same feel as the old Tween.
	var t := _pop
	var s := 0.35 + 0.65 * (1.0 + 2.2 * pow(t - 1.0, 3.0) + 1.2 * pow(t - 1.0, 2.0))
	skin.scale = Vector2.ONE * maxf(s, 0.05)


# ------------------------------------------------------------------- pooling --
## 從池子取出時重置所有狀態（含物理），不建立任何物件。
func take_from_pool() -> void:
	is_merging = false
	has_landed = false
	visible = true
	freeze = false
	sleeping = false
	collision_layer = 1
	collision_mask = 3
	rotation = 0.0
	linear_velocity = Vector2.ZERO
	angular_velocity = 0.0
	_pop = 0.0
	skin.scale = Vector2.ONE * 0.35
	set_process(true)


## 歸還池子：凍結、關碰撞、藏起來，等下一輪重用。
func reset_for_pool() -> void:
	is_merging = false
	has_landed = false
	freeze = true
	collision_layer = 0
	collision_mask = 0
	linear_velocity = Vector2.ZERO
	angular_velocity = 0.0
	rotation = 0.0
	visible = false
	_pop = 1.0
	if skin != null:
		skin.scale = Vector2.ONE
	set_process(false)


## Soft contact shadow (VFX pass 2): the shared kit blob-shadow texture drawn
## under the fruit, offset toward world-down (counter-rotated so it never
## orbits with the body). Draw calls only -- no extra node, no allocation;
## the parent draws before its Skin child, so the fruit sits on top of it.
func _draw() -> void:
	var sh := GlowFx.shadow_texture()
	if sh == null:
		return
	var size := radius * 2.7
	var off := Vector2(0.0, radius * 0.72).rotated(-rotation)
	draw_texture_rect(sh, Rect2(off - Vector2(size, size) * 0.5, Vector2(size, size)),
			false, Color(0.02, 0.01, 0.05, 0.26))


func _on_body_entered(body: Node) -> void:
	has_landed = true
	if is_merging:
		return
	var other := body as Fruit
	if other == null or other.is_merging:
		return
	if not FruitDB.can_merge(tier, other.tier):
		return
	# 兩邊都會收到 body_entered，讓 id 小的一方發起，避免重複合成
	if get_instance_id() > other.get_instance_id():
		return

	is_merging = true
	other.is_merging = true
	merge_requested.emit(self, other)
