class_name Pool
extends RefCounted
## Zero-churn object pool for fruits, particle bursts, shockwave rings and
## score popups (W6 perf pass).
##
## Why this exists: a Suika-style board spawns a fruit every ~0.4 s and fires a
## burst + ring + score popup on EVERY merge. Instantiating and freeing those
## nodes per event is the dominant source of per-frame allocation and ObjectDB
## churn in this game. The pool hands back the SAME node instances forever:
## acquire() re-parents a parked node, release() parks it again -- nothing is
## instantiated or freed once the pools are warm, which is exactly what the W6
## test asserts (steady-state allocation must be zero).
##
## Pooled-node contract (duck-typed, so the pool stays game-agnostic):
##   reset_for_pool()  called on release -- park yourself (hide, freeze, zero
##                     velocities, stop emitting)
##   update_fx(t)      called every frame while registered through animate(),
##                     with t normalised 0..1. This replaces per-event Tweens:
##                     FX animation costs zero allocations.
##
## The counters (created_total / reused_total / peak_per_frame) are the public
## perf surface; tools/w6_polish_test.gd reads them instead of guessing.
## Author: cykagent (AI agent), W6 polish wave.

const HOLDER_NAME := "W6Pool"

static var _driver: Node = null
static var _free := {}        # key -> Array[Node] parked and ready
static var _created := {}     # key -> int nodes ever instantiated
static var _reused := {}      # key -> int acquires served from the park
static var _anim_node: Array = []
static var _anim_key: Array = []
static var _anim_dur: Array = []
static var _anim_t: Array = []
static var _delay_cb: Array = []
static var _delay_dur: Array = []
static var _delay_t: Array = []

static var created_total := 0
static var reused_total := 0
static var peak_per_frame := 0
static var _created_this_frame := 0


## Driver node: one Node under root that owns the parked nodes and advances the
## FX timelines. Created lazily so requiring Pool from any script is safe, and
## attached DEFERREDLY because Pool is usually first touched from a _ready(),
## while the root is still busy setting up its children. The tick is wired
## through a Callable bound to this script resource, so the file never has to
## reference its own global class name (that would break whenever the project's
## global class cache is stale).
class PoolDriver extends Node:
	var tick_fn: Callable

	func _process(delta: float) -> void:
		if tick_fn.is_valid():
			tick_fn.call(delta)


static func _ensure() -> Node:
	if _driver != null and is_instance_valid(_driver):
		return _driver
	var loop := Engine.get_main_loop()
	if loop == null or not (loop is SceneTree):
		return null
	var d := PoolDriver.new()
	d.name = HOLDER_NAME
	d.process_mode = Node.PROCESS_MODE_ALWAYS
	d.tick_fn = Callable(load("res://scripts/pool.gd"), "_tick")
	(loop as SceneTree).root.add_child.call_deferred(d)
	_driver = d
	return d


static func _park() -> Node:
	return _ensure()


static func _slot(key: String) -> void:
	if not _free.has(key):
		_free[key] = []
		_created[key] = 0
		_reused[key] = 0


# ------------------------------------------------------------------- acquire --
static func acquire_scene(key: String, scene: PackedScene, parent: Node) -> Node:
	if scene == null or parent == null:
		return null
	return _acquire(key, parent, scene, null)


static func acquire_script(key: String, script: Script, parent: Node) -> Node:
	if script == null or parent == null:
		return null
	return _acquire(key, parent, null, script)


static func _acquire(key: String, parent: Node, scene: PackedScene, script: Script) -> Node:
	if _ensure() == null:
		return null
	_slot(key)
	var arr: Array = _free[key]
	var n: Node = null
	if not arr.is_empty():
		n = arr.pop_back()
		_reused[key] = int(_reused[key]) + 1
		reused_total += 1
	else:
		n = scene.instantiate() if scene != null else script.new()
		if n == null:
			return null
		_created[key] = int(_created[key]) + 1
		created_total += 1
		_created_this_frame += 1
		if _created_this_frame > peak_per_frame:
			peak_per_frame = _created_this_frame
	var p := n.get_parent()
	if p != null and p != parent:
		p.remove_child(n)
	if n.get_parent() == null:
		parent.add_child(n)
	if n is CanvasItem:
		(n as CanvasItem).visible = true
	return n


# ------------------------------------------------------------------- release --
static func release(key: String, node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var park := _park()
	if park == null:
		node.free()
		return
	if node.get_parent() == park:
		return	# already parked -- double release is a no-op, never a crash
	_cancel_anim(node)
	if node.has_method("reset_for_pool"):
		node.call("reset_for_pool")
	var p := node.get_parent()
	if p != null:
		p.remove_child(node)
	park.add_child(node)
	if node is CanvasItem:
		(node as CanvasItem).visible = false
	_slot(key)
	(_free[key] as Array).append(node)


# ------------------------------------------------------------------ animate --
## Drive node.update_fx(t) for `duration` seconds, then release it back to
## `key`. Replaces one Tween + one SceneTreeTimer per effect.
static func animate(node: Node, key: String, duration: float) -> void:
	if node == null or not is_instance_valid(node):
		return
	_ensure()
	_cancel_anim(node)
	_anim_node.append(node)
	_anim_key.append(key)
	_anim_dur.append(maxf(duration, 0.01))
	_anim_t.append(0.0)


static func delay(fn: Callable, duration: float) -> void:
	_ensure()
	_delay_cb.append(fn)
	_delay_dur.append(maxf(duration, 0.01))
	_delay_t.append(0.0)


static func _cancel_anim(node: Node) -> void:
	var i := _anim_node.find(node)
	if i >= 0:
		_drop_anim(i)


static func _drop_anim(i: int) -> void:
	var last := _anim_node.size() - 1
	_anim_node[i] = _anim_node[last]
	_anim_key[i] = _anim_key[last]
	_anim_dur[i] = _anim_dur[last]
	_anim_t[i] = _anim_t[last]
	_anim_node.pop_back()
	_anim_key.pop_back()
	_anim_dur.pop_back()
	_anim_t.pop_back()


static func _tick(delta: float) -> void:
	_created_this_frame = 0
	var i := _anim_node.size() - 1
	while i >= 0:
		var n: Node = _anim_node[i]
		_anim_t[i] = float(_anim_t[i]) + delta
		if not is_instance_valid(n):
			_drop_anim(i)
		elif _anim_t[i] >= float(_anim_dur[i]):
			var key := String(_anim_key[i])
			_drop_anim(i)
			release(key, n)
		elif n.has_method("update_fx"):
			n.call("update_fx", clampf(float(_anim_t[i]) / float(_anim_dur[i]), 0.0, 1.0))
		i -= 1
	var j := _delay_cb.size() - 1
	while j >= 0:
		_delay_t[j] = float(_delay_t[j]) + delta
		if _delay_t[j] >= float(_delay_dur[j]):
			var cb: Callable = _delay_cb[j]
			_swap_delay(j)
			if cb.is_valid():
				cb.call()
		j -= 1


static func _swap_delay(j: int) -> void:
	var last := _delay_cb.size() - 1
	_delay_cb[j] = _delay_cb[last]
	_delay_dur[j] = _delay_dur[last]
	_delay_t[j] = _delay_t[last]
	_delay_cb.pop_back()
	_delay_dur.pop_back()
	_delay_t.pop_back()


# -------------------------------------------------------------------- stats --
## Warm the park up front so the first drops/merges never instantiate.
## Nodes are parked (hidden, frozen) -- they cost memory, not scene-tree churn.
static func prefill(key: String, scene: PackedScene, count: int) -> void:
	var park := _park()
	if park == null or scene == null:
		return
	_slot(key)
	for i in count:
		var n := scene.instantiate()
		if n == null:
			return
		park.add_child(n)
		if n is CanvasItem:
			(n as CanvasItem).visible = false
		# A node parked outside the tree has not run _ready() yet (its @onready
		# handles are still null) -- a fresh instance is already clean, so the
		# reset contract only runs on nodes that really lived once.
		if n.is_node_ready() and n.has_method("reset_for_pool"):
			n.call("reset_for_pool")
		_created[key] = int(_created[key]) + 1
		created_total += 1
		(_free[key] as Array).append(n)


## Zero the perf counters. Used by the test harness to measure the WARM window
## only -- cold-start creations are expected and would swamp the signal.
static func reset_counters() -> void:
	created_total = 0
	reused_total = 0
	peak_per_frame = 0
	_created_this_frame = 0
	for k in _created:
		_created[k] = 0
		_reused[k] = 0


static func stats() -> Dictionary:
	var pools := {}
	for k in _created:
		pools[k] = {"created": int(_created[k]), "reused": int(_reused.get(k, 0)),
				"idle": (_free.get(k, []) as Array).size()}
	return {
		"created_total": created_total,
		"reused_total": reused_total,
		"peak_per_frame": peak_per_frame,
		"live_animated": _anim_node.size(),
		"live_delayed": _delay_cb.size(),
		"pools": pools,
	}


static func live_animated() -> int:
	return _anim_node.size()
