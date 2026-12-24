extends Node
## VFX screenshot harness (dev only -- tools/ is excluded from the APK).
## Loads the real game, drops fruits until a few merges land, then saves
## build/vfx_shot.png a few frames after a merge so the burst/ring/glow/flash
## are all mid-flight. Run windowed:
##   Godot_v4.7.2-stable_win64_console.exe --path <repo> res://tools/shot_vfx.tscn

var main: Node2D
var frame := 0
var _done := false
var _capture_at := -1


func _ready() -> void:
	seed(7)
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)


func _process(_delta: float) -> void:
	frame += 1
	if _done:
		return
	if _capture_at < 0:
		# Keep dropping until at least 3 merges have happened.
		if frame % 20 == 0 and frame < 900:
			main._cooldown = 0.0
			main.preview.position.x = randf_range(GameLayout.WALL_L + 90.0, GameLayout.WALL_R - 90.0)
			main._drop()
		if main.merges >= 3:
			_capture_at = frame + 8
	elif frame >= _capture_at:
		_done = true
		_capture()


func _capture() -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	# Optional user arg (after `--`) overrides the output filename, e.g.
	# `-- vfx2_shot.png` for the pass-2 screenshot.
	var out := "vfx_shot.png"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0 and not String(args[0]).is_empty():
		out = String(args[0])
	print("vfx shot size: ", img.get_size(), "  score=", main.score, "  merges=", main.merges,
			"  out=", out)
	img.save_png("res://build/" + out)
	get_tree().quit()