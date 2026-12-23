extends Node
## Headless state-assertion tests for the tap-to-drop gesture (game.gd
## _unhandled_input): a press that slides only aims the preview and never
## drops; a clean press+release (pointer within TAP_SLOP) drops the fruit.
##
## Run: godot --headless --path . res://tests/test_tap_drop.tscn

const MainScene = preload("res://scenes/main.tscn")
const GameScript = preload("res://scripts/game.gd")

var main: Node2D
var _passed := 0
var _failed := 0


func _ready() -> void:
	await _run()
	print("TEST_TAP_DROP SUMMARY: passed=%d failed=%d" % [_passed, _failed])
	print("TEST_TAP_DROP PASS" if _failed == 0 else "TEST_TAP_DROP FAIL")
	get_tree().quit(0 if _failed == 0 else 1)


func _check(name: String, cond: bool) -> void:
	if cond:
		_passed += 1
		print("  ok: " + name)
	else:
		_failed += 1
		print("  FAIL: " + name)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _press(pos: Vector2) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = pos
	main._unhandled_input(ev)


func _release(pos: Vector2) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = false
	ev.position = pos
	main._unhandled_input(ev)


func _motion(pos: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = pos
	ev.relative = pos
	main._unhandled_input(ev)


func _live_fruits() -> int:
	var n := 0
	for c in main.fruits_root.get_children():
		var f := c as Fruit
		if f != null and f.visible:
			n += 1
	return n


## Press at `start`, drag to `start + delta` in 4 steps, release there.
func _slide(start: Vector2, delta: Vector2) -> void:
	_press(start)
	for i in range(1, 5):
		_motion(start + delta * (float(i) / 4.0))
	_release(start + delta)


func _run() -> void:
	main = MainScene.instantiate()
	add_child(main)
	await _frames(3)

	var start := Vector2(360.0, 500.0)

	# 1. Slide (press + drag past slop + release) must NOT drop.
	main._cooldown = 0.0
	var before := _live_fruits()
	_slide(start, Vector2(140.0, 0.0))
	_check("slide does not drop", _live_fruits() == before)
	_check("slide leaves cooldown untouched", is_equal_approx(main._cooldown, 0.0))
	_check("slide clears pointer state", not main._pointer_down and not main._pointer_drag)

	# 2. Slide back to the press point and release there: still a slide.
	main._cooldown = 0.0
	before = _live_fruits()
	_press(start)
	_motion(start + Vector2(0.0, 80.0))
	_motion(start)
	_release(start)
	_check("slide that returns to start still does not drop",
			_live_fruits() == before)

	# 3. Release far from the press point without any motion event: no drop.
	main._cooldown = 0.0
	before = _live_fruits()
	_press(start)
	_release(start + Vector2(60.0, 0.0))
	_check("release far from press does not drop", _live_fruits() == before)

	# 4. Clean tap (press + release at the same point) drops exactly one fruit.
	main._cooldown = 0.0
	before = _live_fruits()
	_press(start)
	_check("press alone does not drop", _live_fruits() == before)
	_release(start)
	_check("tap release drops one fruit", _live_fruits() == before + 1)
	_check("tap starts the drop cooldown", main._cooldown > 0.0)

	# 5. Sub-slop jitter still counts as a tap.
	main._cooldown = 0.0
	before = _live_fruits()
	_press(start)
	_motion(start + Vector2(0.0, GameScript.TAP_SLOP * 0.5))
	_release(start + Vector2(0.0, GameScript.TAP_SLOP * 0.5))
	_check("jitter under slop still drops", _live_fruits() == before + 1)

	# 6. Slide, lift, then tap again: the tap drops.
	main._cooldown = 0.0
	before = _live_fruits()
	_slide(start, Vector2(-120.0, 0.0))
	_check("slide then lift: no drop", _live_fruits() == before)
	_press(start)
	_release(start)
	_check("slide then tap: drops", _live_fruits() == before + 1)

	# 7. Right button never drops, and does not arm a pending tap.
	main._cooldown = 0.0
	before = _live_fruits()
	var rb := InputEventMouseButton.new()
	rb.button_index = MOUSE_BUTTON_RIGHT
	rb.pressed = true
	rb.position = start
	main._unhandled_input(rb)
	_check("right button does not drop", _live_fruits() == before)
	_release(start)
	_check("left release without left press does not drop", _live_fruits() == before)

	# 8. Armed hammer: a tap swings (disarms + destroys the fruit under the
	#    pointer), a slide keeps it armed and neither one drops a fruit.
	main._cooldown = 0.0
	main.energy = 100.0
	main.hammer_armed = true
	_slide(start, Vector2(100.0, 0.0))
	_check("slide keeps hammer armed", main.hammer_armed)
	var wp: Vector2 = main.get_global_mouse_position()
	main._spawn_fruit(5, wp, Vector2.ZERO)
	var with_target := _live_fruits()
	_press(start)
	_release(start)
	_check("tap uses the armed hammer", not main.hammer_armed)
	_check("hammer tap destroys exactly the target, no drop",
			_live_fruits() == with_target - 1)
