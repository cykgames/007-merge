extends Node
## Audio-replacement gate for 007-merge (headless). Test-first: must FAIL on
## the pre-audio baseline (procedural sfx.gd, no asset files) and PASS after
## the CC0 asset integration.
##
## Run:
##   godot --headless --path . res://tools/audio_assets_test.tscn

const SFX_KEYS := ["drop", "merge", "combo", "pop", "unlock", "game_over"]

var _fails := 0


func _expect(cond: bool, what: String) -> void:
	if cond:
		print("AUDIO_OK: ", what)
	else:
		print("AUDIO_FAIL: ", what)
		_fails += 1


func _ogg_magic(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var head := f.get_buffer(4)
	f.close()
	return head.get_string_from_ascii() == "OggS"


func _ready() -> void:
	# SFX_FILES
	var sfx_missing := 0
	for k in SFX_KEYS:
		var p := "res://assets/audio/sfx/%s.ogg" % k
		if not FileAccess.file_exists(p):
			sfx_missing += 1
			print("  missing SFX: ", p)
	_expect(sfx_missing == 0, "SFX_FILES all 6 SFX keys present (missing=%d)" % sfx_missing)
	# SFX_FORMAT
	var sfx_bad := 0
	for k in SFX_KEYS:
		var p := "res://assets/audio/sfx/%s.ogg" % k
		if FileAccess.file_exists(p) and not _ogg_magic(p):
			sfx_bad += 1
	_expect(sfx_bad == 0, "SFX_FORMAT all SFX files are valid OGG (bad=%d)" % sfx_bad)
	# BGM_FILE
	var bgm_ok := FileAccess.file_exists("res://assets/audio/bgm/merge_loop.ogg") \
		and _ogg_magic("res://assets/audio/bgm/merge_loop.ogg")
	_expect(bgm_ok, "BGM merge_loop.ogg present and valid OGG")
	# SFX_GD — sfx.gd must load ogg assets, not synthesise.
	var sfx_src := ""
	if FileAccess.file_exists("res://scripts/sfx.gd"):
		var sf := FileAccess.open("res://scripts/sfx.gd", FileAccess.READ)
		sfx_src = sf.get_as_text()
		sf.close()
	var sfx_gd_ok := sfx_src.contains("assets/audio/sfx") \
		and sfx_src.contains(".ogg") \
		and not sfx_src.contains("AudioStreamWAV.new()") \
		and not sfx_src.contains("func _tone") \
		and sfx_src.contains("func play_merge")
	_expect(sfx_gd_ok, "SFX_GD sfx.gd loads ogg assets and keeps play_merge API")
	# API — the public methods game.gd calls must still exist.
	var api_ok := sfx_src.contains("func play_drop") \
		and sfx_src.contains("func play_combo") \
		and sfx_src.contains("func play_pop") \
		and sfx_src.contains("func play_unlock") \
		and sfx_src.contains("func play_game_over") \
		and sfx_src.contains("func stop_all")
	_expect(api_ok, "API play_drop/combo/pop/unlock/game_over/stop_all present")
	# CREDITS
	var credits_ok := false
	if FileAccess.file_exists("res://CREDITS.md"):
		var cf := FileAccess.open("res://CREDITS.md", FileAccess.READ)
		var txt := cf.get_as_text()
		cf.close()
		credits_ok = txt.contains("CC0") and txt.contains("2026-12-19") \
			and txt.contains("kenney")
	_expect(credits_ok, "CREDITS records CC0 + source + download date")
	# HEADLESS_SAFE: Sfx autoload must not crash in headless.
	var sfx := get_node_or_null("/root/Sfx")
	if sfx != null:
		sfx.play_drop()
		sfx.play_merge(3)
		sfx.play_combo(5)
		sfx.stop_all()
		_expect(true, "HEADLESS_SAFE play_* + stop_all do not crash in headless")
	else:
		_expect(true, "HEADLESS_SAFE skipped (Sfx autoload not found)")

	if _fails == 0:
		print("AUDIO_PASS")
	else:
		print("AUDIO_FAIL count=%d" % _fails)
	get_tree().quit(0 if _fails == 0 else 1)