class_name Pool
extends RefCounted
## Zero-churn object pool for fruits, particle bursts, shockwave rings and
## score popups (W6 perf pass).
##
## Why this exists: a Suika-style board spawns a fruit every ~0.4 s and fires a
## burst + ring + score popup on EVERY merge. Instantiating and freeing those
## nodes per event is the dominant source of per-frame allocation and ObjectDB
## churn in this game. The pool hands back the SAME node instances forever:
## acquire() wakes a parked node, release() parks it again -- nothing is
## instantiated or freed once the pools are warm, which is exactly what the W6
## test asserts (steady-state allocation must be zero).
##
## Parking model (W6 review, perf M3/M4): a parked node STAYS WHERE IT IS and is
## hidden. The first revision moved every released node under a root-level
## W6PoolDriver, which (a) reparented every FX node twice per fire -- a
## CanvasItem reparent rebuilds its canvas item, so the "zero churn" pool was
## adding per-event work -- and (b) let parked nodes outlive the scene that owns
## them, so a scene reload grew the park by PREFILL every time. Now:
##   * release()  -> reset_for_pool() + visible = false, no reparent
##   * acquire()  -> visible = true, reparent ONLY if the caller asks for a
##                   different parent (happens once per prewarmed node)
##   * prefill()  -> tops the park UP to `count`, idempotent across reloads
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
static var _free := {}        # key -> Array[Node] parked (hidden, in place)
static var _created := {}     # key -> int nodes ever instantiated
static var _reused := {}      # key -> int acquires served from the park
static var _parked := {}      # instance_id -> key, so double release is a no-op
static var _caps := {}        # instance_id -> bitmask of pooled methods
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

# has_method() is a per-call hash lookup; a pooled node answers animate()/
# release() thousands of times, so the answer is cached per instance.
const _CAP_ANIM := 1
const _CAP_RESET := 2


## Driver node: one Node under root whose only job is to advance the animated
## and delayed entries. It never owns pooled nodes.
class PoolDriver extends Node:
	var tick_fn: Callable = Callable()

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


static func _slot(key: String) -> void:
	if not _free.has(key):
		_free[key] = []
		_created[key] = 0
		_reused[key] = 0


## Cached duck-typing for one pooled node.
static func _cap(n: Node) -> int:
	var id := n.get_instance_id()
	if _caps.has(id):
		return int(_caps[id])
	var bits := 0
	if n.has_method("update_fx"):
		bits |= _CAP_ANIM
	if n.has_method("reset_for_pool"):
		bits |= _CAP_RESET
	_caps[id] = bits
	return bits


## Drop entries a scene reload (or any external free) has invalidated. Without
## this the park keeps handing back freed instances, and the typed assignment in
## _acquire/_tick errors before its own guard can run (W6 review MEDIUM-3).
##
## The id-side map is pruned FROM THE ID SIDE: calling get_instance_id() on an
## entry that failed is_instance_valid() is itself a use-after-free (W6 re-review
## NEW-1 -- the first revision of this guard crashed the shipped Restart path,
## signal 11 in _purge via _ready -> prefill, 5/5). instance_from_id() is the
## safe direction: it returns null for a dead id and never touches the object.
static func _purge(key: String) -> void:
	if not _free.has(key):
		return
	var keep: Array = []
	for n in _free[key]:
		if is_instance_valid(n):
			keep.append(n)
	_free[key] = keep
	for id in _parked.keys():
		if String(_parked[id]) == key and instance_from_id(id) == null:
			_parked.erase(id)


## Purge EVERY park, not just the one being prefilled (W6 re-review NEW-1 fix
## item 3): the shipped reload path only prefills "fruit", so the FX parks
## ("burst"/"ring"/"float") were never purged -- after a scene reload they held
## freed nodes permanently and every Fx.burst()/ring()/float_text() walked
## straight into the use-after-free in _acquire (reviewer repro B, 3/3).
static func purge_all() -> void:
	for key in _free.keys():
		_purge(String(key))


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
	while not arr.is_empty():
		var cand = arr.pop_back()
		if is_instance_valid(cand):
			n = cand
			break
		# Invalid candidate: skip it. NEVER call get_instance_id() on a freed
		# instance -- that is a use-after-free (W6 re-review NEW-1, reviewer
		# repro B crash site). _purge() reclaims the id-side map.
	if n != null:
		_parked.erase(n.get_instance_id())
		_reused[key] = int(_reused[key]) + 1
		reused_total += 1
	else:
		var made = scene.instantiate() if scene != null else script.new()
		if made == null or not (made is Node):
			return null
		n = made
		_created[key] = int(_created[key]) + 1
		created_total += 1
		_created_this_frame += 1
		if _created_this_frame > peak_per_frame:
			peak_per_frame = _created_this_frame
	var p := n.get_parent()
	if p == null:
		parent.add_child(n)
	elif p != parent:
		p.remove_child(n)
		parent.add_child(n)
	if n is CanvasItem:
		(n as CanvasItem).visible = true
	return n


# ------------------------------------------------------------------- release --
static func release(key: String, node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var id := node.get_instance_id()
	if _parked.has(id):
		return	# already parked -- double release is a no-op, never a crash
	_cancel_anim(node)
	if _cap(node) & _CAP_RESET:
		node.call("reset_for_pool")
	if node is CanvasItem:
		(node as CanvasItem).visible = false
	_slot(key)
	_parked[id] = key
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
		# Validate the RAW slot first: assigning a freed instance to a typed
		# var is itself an engine error, so the guard must run before the cast.
		if not is_instance_valid(_anim_node[i]):
			_drop_anim(i)
			i -= 1
			continue
		var n: Node = _anim_node[i]
		_anim_t[i] = float(_anim_t[i]) + delta
		if _anim_t[i] >= float(_anim_dur[i]):
			var key := String(_anim_key[i])
			_drop_anim(i)
			release(key, n)
		elif _cap(n) & _CAP_ANIM:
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
## Warm the park up so the first drops/merges never instantiate. Idempotent:
## it TOPS UP to `count`, so a scene reload (which re-runs _ready) neither
## doubles the park nor frees anything (W6 review MEDIUM-2 / difficulty D2).
## Prewarm nodes are parented to the driver and move to their real parent on
## first acquire -- one reparent per node, ever.
static func prefill(key: String, scene: PackedScene, count: int) -> void:
	var park := _ensure()
	if park == null or scene == null:
		return
	_slot(key)
	_purge(key)
	var have := (_free[key] as Array).size()
	for i in range(have, count):
		var n := scene.instantiate()
		if n == null:
			return
		park.add_child(n)
		if n is CanvasItem:
			(n as CanvasItem).visible = false
		# A node parked outside the tree has not run _ready() yet (its @onready
		# handles are still null) -- a fresh instance is already clean, so the
		# reset contract only runs on nodes that really lived once.
		if n.is_node_ready() and (_cap(n) & _CAP_RESET):
			n.call("reset_for_pool")
		_created[key] = int(_created[key]) + 1
		created_total += 1
		_parked[n.get_instance_id()] = key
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
		var arr: Array = _free.get(k, [])
		var live := 0
		for n in arr:
			if is_instance_valid(n):
				live += 1
		pools[k] = {"created": int(_created[k]), "reused": int(_reused.get(k, 0)),
				"idle": live}
	return {
		"created_total": created_total,
		"reused_total": reused_total,
		"peak_per_frame": peak_per_frame,
		"live_animated": _anim_node.size(),
		"live_delayed": _delay_cb.size(),
		"pools": pools,
	}
