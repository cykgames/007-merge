extends Node
## Autoload singleton Sfx — CC0 sound assets (Kenney, see CREDITS.md) plus a
## looping chill BGM. Replaces the old 22 kHz procedural sine/sweep synthesis;
## the public API (prewarm / play_drop / play_merge / play_combo / play_pop /
## play_unlock / play_game_over / stop_all / muted) is unchanged so game.gd
## and w6_polish_test need no edits.
##
## `prewarm()` now pre-loads the OGG streams into `_cache` at boot (the old
## synth pre-generated samples); the invariant w6_polish_test pins — streams
## warm before gameplay, no first-play hitch, no leaked players on exit — is
## preserved. Merge/combo keep their "bigger = lower / combo = higher" feel
## via pitch_scale on a single asset.
## Headless safety: no players are created when DisplayServer is headless.

const SFX_FILES := {
	"drop": "res://assets/audio/sfx/drop.ogg",
	"merge": "res://assets/audio/sfx/merge.ogg",
	"combo": "res://assets/audio/sfx/combo.ogg",
	"pop": "res://assets/audio/sfx/pop.ogg",
	"unlock": "res://assets/audio/sfx/unlock.ogg",
	"game_over": "res://assets/audio/sfx/game_over.ogg",
}
const BGM_FILE := "res://assets/audio/bgm/merge_loop.ogg"

var _players: Array[AudioStreamPlayer] = []
var _cache: Dictionary = {}
var _bgm: AudioStreamPlayer = null
var _next := 0
var _headless := false

var muted := false


func _ready() -> void:
	_headless = DisplayServer.get_name() == "headless"
	# Always pre-load the stream cache (w6_polish_test pins _cache warm even in
	# headless); only player creation + BGM playback are headless-skipped.
	prewarm()
	if _headless:
		return
	for i in 12:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)
	# Looping chill BGM.
	_bgm = AudioStreamPlayer.new()
	var bgm_stream := load(BGM_FILE) as AudioStream
	if bgm_stream != null:
		_bgm.stream = bgm_stream
		_bgm.volume_db = -12.0
		add_child(_bgm)
		_bgm.play()


## Pre-load every SFX stream once at boot so the first drop/merge/combo has
## no load hitch (the old synth pre-generated samples here; now we pre-load
## the CC0 OGG assets). Idempotent.
func prewarm() -> void:
	for key in SFX_FILES:
		if _cache.has(key):
			continue
		var stream := load(SFX_FILES[key]) as AudioStream
		if stream != null:
			_cache[key] = stream


func _exit_tree() -> void:
	# Engine shutdown / scene teardown: a player still holding a playback object
	# at exit shows up as a leaked AudioStreamPlaybackWAV ObjectDB warning.
	stop_all()


## Stop every voice now (scene restart). The player pool is an autoload, so
## it outlives main.tscn: without this the last merge/combo blip and the whole
## game-over jingle keep playing over the freshly reloaded run.
func stop_all() -> void:
	for p in _players:
		if p != null and p.playing:
			p.stop()


# ---------------------------------------------------------------- 對外介面

func play_drop() -> void:
	_play("drop", -15.0, 1.0)


func play_merge(tier: int) -> void:
	# 越大的水果音調越低沉、越有分量（pitch 隨 tier 下降）。
	var pitch := clampf(pow(0.94, maxi(tier, 0)), 0.6, 1.2)
	_play("merge", -9.0, pitch)


func play_combo(n: int) -> void:
	# combo 越高音調越亮（pitch 隨 n 上升，上限避免刺耳）。
	var pitch := clampf(pow(1.06, maxi(n - 1, 0)), 0.8, 1.6)
	_play("combo", -11.0, pitch)


func play_pop() -> void:
	_play("pop", -11.0, randf_range(0.97, 1.03))


func play_unlock() -> void:
	_play("unlock", -8.0, 1.0)


func play_game_over() -> void:
	_play("game_over", -7.0, 1.0)


# ---------------------------------------------------------------- 內部

func _play(key: String, volume_db: float, pitch: float) -> void:
	if muted or _headless or _players.is_empty():
		return
	if not _cache.has(key):
		return
	var p := _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = _cache[key]
	p.volume_db = volume_db
	p.pitch_scale = pitch
	p.play()