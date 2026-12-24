class_name Fx
extends RefCounted
## 一次性特效：粒子迸發、衝擊環、飄字。W6 起全部走 Pool。
##
## 舊版每顆特效都 new 一個節點 + 一條 Tween + 一個 SceneTreeTimer，用完再銷毀
## —— 合成連擊時那就是每幀節點抖動的主因。現在每種特效只有固定
## 幾顆池內節點：fire() 重新上膛、Pool.animate() 驅動動畫、時間到自動歸位。
## 穩定狀態下不建立、不銷毀、不計時，且同時存在的發射器數量有硬性上限
## (MAX_BURSTS / MAX_RINGS / MAX_FLOATS)，爆再多也撐不爆場景樹。
## Author: cykagent (AI agent), W6 polish wave.

## 同時存在的特效上限（粒子預算）
const MAX_BURSTS := 6
const MAX_RINGS := 6
const MAX_FLOATS := 8
const MAX_GLOWS := 6

## 每種特效的動畫時長（秒）
const BURST_LIFE := 0.72
const RING_LIFE := 0.46
const FLOAT_LIFE := 1.05
const GLOW_LIFE := 0.55

const BURST_SCRIPT := preload("res://scripts/fx_burst.gd")
const RING_SCRIPT := preload("res://scripts/fx_ring.gd")
const FLOAT_SCRIPT := preload("res://scripts/fx_float.gd")
const GLOW_SCRIPT := preload("res://scripts/fx_glow.gd")

static var _dot: ImageTexture
static var _bursts: Array = []
static var _rings: Array = []
static var _floats: Array = []
static var _glows: Array = []

# --- Announcement queue ------------------------------------------------------
# Big message floats (codex unlocks, watermelon born) play one at a time so
# simultaneous events never stack on top of each other. Spatial floats
# (+score, combo) keep using float_text directly.
const ANNOUNCE_GAP := 0.65
static var _announce_queue: Array[Dictionary] = []
static var _announce_busy := false
static var _announce_gen := 0


static func dot_texture() -> ImageTexture:
	if _dot != null:
		return _dot
	var size := 16
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var c := (size - 1) * 0.5
	for y in size:
		for x in size:
			var d := Vector2(x - c, y - c).length()
			img.set_pixel(x, y, Color(1, 1, 1, clampf((c - d) / 1.5, 0.0, 1.0)))
	_dot = ImageTexture.create_from_image(img)
	return _dot


static func burst(parent: Node2D, pos: Vector2, color: Color, radius: float, count: int = 18) -> void:
	var n := _slot("burst", BURST_SCRIPT, parent, _bursts, MAX_BURSTS)
	if n == null:
		return
	n.call("fire", pos, color, radius, count)
	Pool.animate(n, "burst", BURST_LIFE)


## 合成瞬間的白色衝擊環
static func ring(parent: Node2D, pos: Vector2, color: Color, radius: float) -> void:
	var n := _slot("ring", RING_SCRIPT, parent, _rings, MAX_RINGS)
	if n == null:
		return
	n.call("fire", pos, color, radius)
	Pool.animate(n, "ring", RING_LIFE)


## 合成瞬間的柔軟光暈（VFX pass）：additive halo 向外綻放再淡出，
## 墊在硬邊 burst/ring 下面當「暖光」層。池內節點，零配置。
static func glow(parent: Node2D, pos: Vector2, color: Color, radius: float) -> void:
	var n := _slot("glow", GLOW_SCRIPT, parent, _glows, MAX_GLOWS)
	if n == null:
		return
	n.call("fire", pos, color, radius)
	Pool.animate(n, "glow", GLOW_LIFE)


static func float_text(parent: Node2D, pos: Vector2, text: String, color: Color,
		font_size: int = 34, rise: float = 90.0) -> void:
	var n := _slot("float", FLOAT_SCRIPT, parent, _floats, MAX_FLOATS)
	if n == null:
		return
	n.call("fire", pos, text, color, font_size, rise)
	Pool.animate(n, "float", FLOAT_LIFE)


## 取一顆池內節點；預算已滿就回收最老的那顆（擠掉，不排隊、不新建）。
static func _slot(key: String, script: Script, parent: Node, registry: Array, cap: int) -> Node:
	if parent == null or not is_instance_valid(parent) or not parent.is_inside_tree():
		return null
	var live_count := 0
	for e in registry:
		if is_instance_valid(e) and bool(e.get("live")):
			live_count += 1
	if live_count >= cap:
		for e in registry:
			if is_instance_valid(e) and bool(e.get("live")):
				Pool.release(key, e)
				break
	var n: Node = Pool.acquire_script(key, script, parent)
	if n != null and not registry.has(n):
		registry.append(n)
	return n


## Queue a message float; it spawns at [param pos] when its turn comes.
static func announce(parent: Node2D, pos: Vector2, text: String, color: Color,
		font_size: int = 34, rise: float = 90.0) -> void:
	_announce_queue.append({
		"parent": parent, "pos": pos, "text": text, "color": color,
		"font_size": font_size, "rise": rise,
	})
	_pump_announce()


## Drop pending announcements (call on scene reload; statics outlive scenes).
static func reset_announce() -> void:
	_announce_queue.clear()
	_announce_busy = false
	_announce_gen += 1


static func _pump_announce() -> void:
	if _announce_busy:
		return
	while not _announce_queue.is_empty():
		var item: Dictionary = _announce_queue.pop_front()
		var parent: Node2D = item["parent"]
		if not is_instance_valid(parent) or not parent.is_inside_tree():
			continue
		_announce_busy = true
		float_text(parent, item["pos"], item["text"], item["color"],
				item["font_size"], item["rise"])
		var gen := _announce_gen
		Pool.delay(func() -> void:
			if gen == _announce_gen:
				_announce_busy = false
				_pump_announce(), ANNOUNCE_GAP)
		return
