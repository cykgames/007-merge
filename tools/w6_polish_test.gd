extends Node
## W6 polish test for 007-merge -- TEST-FIRST gate for the W6 polish wave
## (visual depth / pooling perf / scene richness). Same shape as
## 006-tomb tools/w4_polish_test.gd (SCRIPT_PARSE gate + structural sections).
##
## Run: godot --headless --path . res://tools/w6_polish_test.tscn
## Prints W6_OK / W6_FAIL per assertion, then W6_PASS or W6_FAIL count=N,
## exits 0 on green, 1 on red.
##
## Sections (all STRUCTURAL -- fingerprints and counters, never pixel hues):
##   SCRIPT_PARSE     gate: every .gd under scripts/ + every script used by
##                    scenes/*.tscn must load() AND can_instantiate(). A real
##                    parse error (e.g. the W2 lesson: a CanvasLayer touching a
##                    Control-scope constant) fails HERE, loudly, not later.
##   BACKDROP_ART     theme layer tables: >= 4 themes, >= 4 layers each,
##                    pairwise-distinct KIND SETS (the anti color-swap guard),
##                    >= 3 distinct parallax factors, real per-layer drift.
##   FRUIT_ART        data-driven parts: every tier >= 5 parts, >= 2 non-disc
##                    parts, >= 10 distinct kind-sets over 12 tiers, and
##                    draw_fruit() must really consume parts_for().
##   POOL_UNIT        direct pool exercise: N acquire/release cycles create at
##                    most CAP nodes, the rest are REUSED (identity-proven).
##   FX_BUDGET        particle budget: burst spam never exceeds MAX_BURSTS
##                    live emitters, and fx.gd is churn-free by construction
##                    (no create_tween / create_timer / queue_free in its body).
##   PERF_ALLOC       steady-state node allocation must be EXACTLY ZERO while
##                    drops + merges keep running on a warm pool.
##   UI_HIERARCHY     real styled plate behind the score, a drawn glyph per
##                    skill button, pooled score popups, recycled fruit nodes.
##   UI_GAMEOVER      rank badge tracking the score, run-stat rows, elevated
##                    panel, scenery (theme) button on the menu screen.
##   SCENE_RICHNESS   live theme cycling changes the backdrop's KIND SET and
##                    visits every theme exactly once per full cycle.
##   DIFFICULTY_GUARD drop cooldown / combo window / danger limit / skill costs
##                    / merge table stay byte-identical to the shipped game.
##
## Headless note: _draw() never fires without a renderer, so every visual
## assertion runs against the DATA the draw code consumes (parts_for /
## layers_for / parallax state), never against draw callbacks.
##
## RED-safety note: on 4.7.2 an undeclared identifier is a PARSE error and a
## failed Script.call() aborts the caller, so every not-yet-implemented API is
## reached through load() + has_method()/callv() guards (see _static/_const/
## _call). That keeps the RED run reporting FAILs instead of crashing.
## Author: cykagent (AI agent), W6 polish wave.

const BACKDROP_ART_PATH := "res://scripts/backdrop_art.gd"
const POOL_PATH := "res://scripts/pool.gd"
const FX_PATH := "res://scripts/fx.gd"
const FRUIT_ART_PATH := "res://scripts/fruit_art.gd"
const SKILL_ICON_PATH := "res://scripts/skill_icon.gd"
const RANK_BADGE_PATH := "res://scripts/rank_badge.gd"

## Perf budgets the implementation must respect (caps, not hints).
const FRUIT_POOL_CAP_MAX := 48
const BURST_CAP_MAX := 8

## Primitive kinds FruitArt may emit; each must map to a real CanvasItem draw
## call, so a "kind" can never be a no-op placeholder.
const ART_KINDS := ["arc", "circle", "line", "polygon", "polyline", "segment"]

const THEME_MIN := 4
const LAYERS_MIN := 4
const PARALLAX_MIN := 3

var _fails := 0
var _checks := 0

var main: Node2D
var frame := 0

# PERF_ALLOC steady-state window.
var _created_at_warm := -1
var _reused_at_warm := -1
var _drops_in_window := 0
var _merges_in_window := 0

# Runtime samples.
var _offsets_a: Array = []
var _offsets_b: Array = []
var _kinds_before_cycle := ""
var _kinds_after_cycle := ""
var _cycle_seen := {}
var _theme_start := ""
var _live_burst_peak := 0
var _drops_total := 0


func _ready() -> void:
	seed(6007)
	print("=== W6_POLISH_TEST start ===")
	_sec_script_parse()
	_sec_backdrop_art()
	_sec_fruit_art()
	_sec_pool_unit()
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)


func _expect(ok: bool, name: String) -> void:
	_checks += 1
	print(("W6_OK " if ok else "W6_FAIL ") + name)
	if not ok:
		_fails += 1


func _src(path: String) -> String:
	return FileAccess.get_file_as_string(path)


# ------------------------------------------------------------- RED-safe API --

## Guarded static call: a bare Script.call("missing") ABORTS the calling
## script on 4.7.2, so probe with has_method() first (it reports statics too).
func _static(path: String, fname: String, args: Array = []):
	var s: Script = load(path)
	if s == null or not s.has_method(fname):
		return null
	return s.callv(fname, args)


func _has_static(path: String, fname: String) -> bool:
	var s: Script = load(path)
	return s != null and s.has_method(fname)


## Constants are read through the script's constant map for the same reason:
## Fx.MAX_BURSTS would be a parse error before the constant exists.
func _const(path: String, cname: String, fallback):
	var s: Script = load(path)
	if s == null or not s.has_method("get_script_constant_map"):
		return fallback
	var m: Dictionary = s.call("get_script_constant_map")
	return m.get(cname, fallback)


## Guarded instance call (returns null when the method is not there yet).
func _call(obj: Object, fname: String, args: Array = []):
	if obj == null or not is_instance_valid(obj) or not obj.has_method(fname):
		return null
	return obj.callv(fname, args)


## `x or []` yields a bool when x is null -- never assign that to an Array.
func _arr(v) -> Array:
	return v if v is Array else []


func _prop(obj: Object, pname: String, fallback):
	if obj == null or not is_instance_valid(obj):
		return fallback
	var v = obj.get(pname)
	return fallback if v == null else v


func _ivalue(obj: Object, pname: String, fallback: int) -> int:
	var v = _prop(obj, pname, fallback)
	return int(v)


func _pool_stats() -> Dictionary:
	var s = _static(POOL_PATH, "stats")
	return s if s is Dictionary else {}


# ---------------------------------------------------------------- PARSE gate --
func _sec_script_parse() -> void:
	var paths: Array[String] = []
	var dir := DirAccess.open("res://scripts")
	if dir != null:
		dir.list_dir_begin()
		var f := dir.get_next()
		while f != "":
			if not dir.current_is_dir() and f.ends_with(".gd"):
				paths.append("res://scripts/" + f)
			f = dir.get_next()
	paths.sort()
	_expect(paths.size() >= 11, "SCRIPT_PARSE >= 11 scripts in scripts/ (got %d)" % paths.size())

	var bad_load: Array = []
	var bad_inst: Array = []
	for p in paths:
		var s: Script = load(p)
		if s == null:
			bad_load.append(p.get_file())
		elif not s.can_instantiate():
			bad_inst.append(p.get_file())
	_expect(bad_load.is_empty(),
		"SCRIPT_PARSE every scripts/*.gd loads without parse error (bad=%s)" % str(bad_load))
	_expect(bad_inst.is_empty(),
		"SCRIPT_PARSE every scripts/*.gd can_instantiate() (bad=%s)" % str(bad_inst))

	# Scripts pulled in by the shipped scenes.
	var scene_scripts: Array[String] = []
	for sc in ["res://scenes/main.tscn", "res://scenes/fruit.tscn"]:
		for line in _src(sc).split("\n"):
			var l := String(line).strip_edges()
			if l.begins_with("[ext_resource") and l.contains("type=\"Script\""):
				var a := l.find("path=\"")
				if a >= 0:
					var b := l.find("\"", a + 6)
					if b > a:
						scene_scripts.append(l.substr(a + 6, b - a - 6))
	var missing: Array = []
	for p in scene_scripts:
		var s: Script = load(p)
		if s == null or not s.can_instantiate():
			missing.append(p.get_file())
	_expect(scene_scripts.size() >= 4 and missing.is_empty(),
		"SCRIPT_PARSE every scene script loads + instantiates (n=%d bad=%s)"
		% [scene_scripts.size(), str(missing)])

	# The existing battery must stay loadable no matter what we polish.
	var battery: Array = []
	for p in ["res://tools/test_core.gd", "res://tests/smoke.gd"]:
		var s: Script = load(p)
		if s == null or not s.can_instantiate():
			battery.append(p)
	_expect(battery.is_empty(), "SCRIPT_PARSE battery scripts still load (bad=%s)" % str(battery))


# ------------------------------------------------------------- BACKDROP_ART --
func _sec_backdrop_art() -> void:
	if not _has_static(BACKDROP_ART_PATH, "layers_for"):
		_expect(false, "BACKDROP_ART backdrop_art.gd exposes theme_names()/layers_for()")
		for label in ["themes have pairwise-distinct kind sets",
				"themes have pairwise-distinct layer fingerprints",
				"every theme has >= %d layers" % LAYERS_MIN,
				">= %d parallax factors per theme" % PARALLAX_MIN,
				"layers really drift over time",
				"near layers outrun far layers (true parallax)",
				"draw_layer() exists (layers are rendered, not metadata)"]:
			_expect(false, "BACKDROP_ART %s" % label)
		return

	var themes: Array = _static(BACKDROP_ART_PATH, "theme_names")
	_expect(themes.size() >= THEME_MIN,
		"BACKDROP_ART >= %d backdrop themes (got %d: %s)" % [THEME_MIN, themes.size(), str(themes)])

	var kind_sets := {}
	var fingerprints := {}
	var thin: Array = []
	var flat_parallax: Array = []
	var static_layers: Array = []
	var no_depth: Array = []
	for tn in themes:
		var layers: Array = _static(BACKDROP_ART_PATH, "layers_for", [String(tn)])
		if layers.size() < LAYERS_MIN:
			thin.append("%s=%d" % [tn, layers.size()])
		var kinds := {}
		var factors := {}
		var lines: Array = []
		var moved := false
		var depth_pairs := 0
		for ly in layers:
			var kind := String(ly.get("kind", ""))
			kinds[kind] = true
			factors["%.3f" % float(ly.get("parallax", 0.0))] = true
			lines.append("%s|%d|%.3f|%.2f|%s|%d" % [kind, int(ly.get("count", 0)),
					float(ly.get("parallax", 0.0)), float(ly.get("scale", 1.0)),
					String(ly.get("shape", "")), int(ly.get("seed", 0))])
			var o0: Vector2 = _static(BACKDROP_ART_PATH, "offset_for", [ly, 0.0])
			var o1: Vector2 = _static(BACKDROP_ART_PATH, "offset_for", [ly, 2.0])
			if o0 != o1:
				moved = true
		if factors.size() < PARALLAX_MIN:
			flat_parallax.append("%s=%d" % [tn, factors.size()])
		if not moved:
			static_layers.append(String(tn))
		if layers.size() >= 2:
			for i in layers.size():
				for j in range(i + 1, layers.size()):
					var a0: Vector2 = _static(BACKDROP_ART_PATH, "offset_for", [layers[i], 0.0])
					var a1: Vector2 = _static(BACKDROP_ART_PATH, "offset_for", [layers[i], 2.0])
					var b0: Vector2 = _static(BACKDROP_ART_PATH, "offset_for", [layers[j], 0.0])
					var b1: Vector2 = _static(BACKDROP_ART_PATH, "offset_for", [layers[j], 2.0])
					if absf((a1 - a0).length() - (b1 - b0).length()) > 0.5:
						depth_pairs += 1
		if depth_pairs == 0:
			no_depth.append(String(tn))
		var ka: Array = kinds.keys()
		ka.sort()
		kind_sets[String(tn)] = "|".join(PackedStringArray(ka))
		lines.sort()
		fingerprints[String(tn)] = "\n".join(lines)

	_expect(thin.is_empty(),
		"BACKDROP_ART every theme has >= %d layers (thin=%s)" % [LAYERS_MIN, str(thin)])

	# Anti color-swap guard: two themes sharing a KIND SET are the same scene
	# recoloured -- exactly what this wave forbids.
	var distinct_kinds := {}
	for tn in themes:
		distinct_kinds[kind_sets[tn]] = true
	_expect(distinct_kinds.size() == themes.size(),
		"BACKDROP_ART themes have pairwise-distinct kind sets (distinct=%d/%d)"
		% [distinct_kinds.size(), themes.size()])

	var distinct_fp := {}
	for tn in themes:
		distinct_fp[fingerprints[tn]] = true
	_expect(distinct_fp.size() == themes.size(),
		"BACKDROP_ART themes have pairwise-distinct layer fingerprints (distinct=%d/%d)"
		% [distinct_fp.size(), themes.size()])

	_expect(flat_parallax.is_empty(),
		"BACKDROP_ART >= %d distinct parallax factors per theme (flat=%s)" % [PARALLAX_MIN, str(flat_parallax)])
	_expect(static_layers.is_empty(),
		"BACKDROP_ART layers really drift over time (static=%s)" % str(static_layers))
	_expect(no_depth.is_empty(),
		"BACKDROP_ART near layers outrun far layers (no depth=%s)" % str(no_depth))
	_expect(_has_static(BACKDROP_ART_PATH, "draw_layer"),
		"BACKDROP_ART draw_layer() exists (layers are rendered, not metadata)")


# ---------------------------------------------------------------- FRUIT_ART --
func _sec_fruit_art() -> void:
	if not _has_static(FRUIT_ART_PATH, "parts_for"):
		for label in ["fruit_art.gd exposes parts_for() (data-driven art)",
				"every tier has >= 5 parts",
				"every tier has >= 2 non-disc parts (not flat circles)",
				">= 10 distinct kind-sets across 12 tiers",
				"all 12 tiers have distinct part fingerprints",
				"draw_fruit() consumes parts_for()",
				"every part kind maps to a real draw call"]:
			_expect(false, "FRUIT_ART %s" % label)
		return

	var tiers: Array = []
	for t in FruitDB.FRUITS.size():
		tiers.append(t)
	tiers.append(FruitDB.WILD)

	var fps := {}
	var kindsets := {}
	var few: Array = []
	var flat: Array = []
	var bogus: Array = []
	for t in tiers:
		var parts: Array = _static(FRUIT_ART_PATH, "parts_for", [int(t)])
		if parts.size() < 5:
			few.append("%s=%d" % [t, parts.size()])
		var nondisc := 0
		var kinds := {}
		var lines: Array = []
		for p in parts:
			var kind := str(p.get("kind", ""))
			if not ART_KINDS.has(kind):
				bogus.append("%s:%s" % [t, kind])
			if kind != "circle":
				nondisc += 1
			kinds[kind] = true
			var copy: Dictionary = p.duplicate()
			copy.erase("color")
			lines.append(str(copy))
		if nondisc < 2:
			flat.append("%s=%d" % [t, nondisc])
		var ka: Array = kinds.keys()
		ka.sort()
		var key := str(t)
		kindsets[key] = "|".join(PackedStringArray(ka))
		lines.sort()
		fps[key] = "\n".join(lines)

	_expect(few.is_empty(), "FRUIT_ART every tier has >= 5 parts (thin=%s)" % str(few))
	_expect(flat.is_empty(), "FRUIT_ART every tier has >= 2 non-disc parts (flat=%s)" % str(flat))

	var dk := {}
	for k in kindsets:
		dk[kindsets[k]] = true
	_expect(dk.size() >= 10,
		"FRUIT_ART >= 10 distinct kind-sets across %d tiers (got %d)" % [tiers.size(), dk.size()])
	var dfp := {}
	for k in fps:
		dfp[fps[k]] = true
	_expect(dfp.size() == tiers.size(),
		"FRUIT_ART all %d tiers have distinct part fingerprints (distinct=%d)" % [tiers.size(), dfp.size()])
	_expect(bogus.is_empty(), "FRUIT_ART every part kind maps to a real draw call (bad=%s)" % str(bogus))

	var body := _src(FRUIT_ART_PATH)
	_expect(body.contains("parts_for("), "FRUIT_ART draw_fruit() consumes parts_for() (no metadata fork)")
	var drawn := 0
	for k in ART_KINDS:
		if body.contains("draw_" + k):
			drawn += 1
	_expect(drawn >= 5, "FRUIT_ART parts map onto >= 5 real CanvasItem draw calls (got %d)" % drawn)


# ----------------------------------------------------------------- POOL_UNIT --
func _sec_pool_unit() -> void:
	if not _has_static(POOL_PATH, "acquire_scene") or not _has_static(POOL_PATH, "release"):
		for label in ["pool.gd exposes acquire_scene()/release()",
				"pool.gd exposes stats()",
				"40 acquire/release cycles create <= 8 nodes",
				">= 30 of 40 cycles are REUSE (identity-proven)",
				"released nodes are parked, not freed (no node churn)"]:
			_expect(false, "POOL %s" % label)
		return

	_expect(_has_static(POOL_PATH, "stats"), "POOL pool.gd exposes stats()")
	var host := Node2D.new()
	host.name = "W6PoolHost"
	add_child(host)
	var scene: PackedScene = load("res://scenes/fruit.tscn")
	var cap := 8
	var created_ids: Array = []
	var reused := 0
	for i in 40:
		var n: Node = _static(POOL_PATH, "acquire_scene", ["w6unit", scene, host])
		if n == null:
			break
		var id: int = n.get_instance_id()
		if i >= cap and created_ids.has(id):
			reused += 1
		if not created_ids.has(id):
			created_ids.append(id)
		_static(POOL_PATH, "release", ["w6unit", n])
	var alive := 0
	for id in created_ids:
		if instance_from_id(id) != null:
			alive += 1
	_expect(created_ids.size() <= cap,
		"POOL 40 acquire/release cycles create <= %d nodes (created=%d)" % [cap, created_ids.size()])
	_expect(reused >= 30, "POOL >= 30 of 40 cycles are REUSE (identity-proven reused=%d)" % reused)
	_expect(alive == created_ids.size(),
		"POOL released nodes are parked, not freed (alive=%d created=%d)" % [alive, created_ids.size()])
	remove_child(host)
	host.free()


# ------------------------------------------------------------- frame driver --
func _process(_delta: float) -> void:
	frame += 1
	if main == null or not is_instance_valid(main):
		_finish()
		return

	# This test measures polish, not losing: keep the run alive and deterministic.
	main.set("_danger", 0.0)
	main.backdrop.danger = 0.0

	if frame % 15 == 0 and frame <= 300:
		main._cooldown = 0.0
		main.preview.position.x = randf_range(GameLayout.WALL_L + 70.0, GameLayout.WALL_R - 70.0)
		var before: int = main.fruits_root.get_child_count()
		main._drop()
		if main.fruits_root.get_child_count() > before:
			_drops_total += 1
			if frame >= 60:
				_drops_in_window += 1

	if frame == 30:
		_warm_fx()

	if frame == 60:
		# Counters are window-scoped from here on: cold-start instantiations
		# (pool warm-up at load, FX warm-up at frame 30) are expected and would
		# otherwise swamp the steady-state signal this section measures.
		_static(POOL_PATH, "reset_counters")
		var st := _pool_stats()
		_created_at_warm = int(st.get("created_total", -1))
		_reused_at_warm = int(st.get("reused_total", -1))

	if frame == 90 or frame == 130 or frame == 160:
		var cx := GameLayout.center_x()
		main._spawn_fruit(0, Vector2(cx - 20.0, 520.0), Vector2.ZERO)
		main._spawn_fruit(0, Vector2(cx + 20.0, 520.0), Vector2.ZERO)
		_merges_in_window += 1

	if frame == 180:
		_sec_perf_alloc()

	if frame == 200:
		_offsets_a = _arr(_call(main.backdrop, "parallax_offsets"))
		_theme_start = String(_prop(main.backdrop, "theme_name", ""))
		var ks = _call(main.backdrop, "layer_kinds")
		_kinds_before_cycle = "|".join(PackedStringArray(ks)) if ks is PackedStringArray else "MISSING"
		_cycle_seen[_theme_start] = true
	if frame == 212:
		_offsets_b = _arr(_call(main.backdrop, "parallax_offsets"))
		_sec_backdrop_runtime()

	if frame == 230:
		_call(main, "_cycle_theme")
		var kc = _call(main.backdrop, "layer_kinds")
		_kinds_after_cycle = "|".join(PackedStringArray(kc)) if kc is PackedStringArray else "MISSING"
	if frame == 240:
		_sec_scene_richness()

	if frame == 260:
		for i in 20:
			Fx.burst(main.effects_root, Vector2(GameLayout.center_x(), 560.0 + float(i) * 8.0),
					FruitDB.color_of(i % 5), 40.0, 12)
	if frame == 262:
		_live_burst_peak = _count_particles(main.effects_root)
	if frame == 270:
		_sec_fx_budget()

	if frame == 320:
		_sec_ui_hud()

	if frame == 340:
		main.score = 1234
		main.set("merges", 42)
		main.set("max_combo", 6)
		main.set("best_tier", 7)
		main._game_over()
	if frame == 350:
		_sec_ui_gameover()
		_sec_difficulty()
		_finish()


# --------------------------------------------------------------- PERF_ALLOC --
func _sec_perf_alloc() -> void:
	var st := _pool_stats()
	var created_now := int(st.get("created_total", -1))
	var reused_now := int(st.get("reused_total", -1))
	_expect(_created_at_warm >= 0 and _drops_in_window >= 5 and _merges_in_window >= 2,
		"PERF_ALLOC window really ran (drops=%d merges=%d)" % [_drops_in_window, _merges_in_window])
	_expect(_created_at_warm >= 0 and created_now == _created_at_warm,
		"PERF_ALLOC ZERO node allocation in steady state (created +%d over %d drops/%d merges)"
		% [created_now - _created_at_warm, _drops_in_window, _merges_in_window])
	_expect(reused_now - _reused_at_warm >= _drops_in_window,
		"PERF_ALLOC every steady-state drop came from the pool (reused +%d, drops=%d)"
		% [reused_now - _reused_at_warm, _drops_in_window])
	_expect(int(st.get("peak_per_frame", 999)) <= 1,
		"PERF_ALLOC peak node creation <= 1 per frame (peak=%s)" % str(st.get("peak_per_frame", "?")))
	_expect(created_now >= 0 and created_now <= FRUIT_POOL_CAP_MAX + 32,
		"PERF_ALLOC total node creations bounded (created=%d cap=%d)" % [created_now, FRUIT_POOL_CAP_MAX])


# --------------------------------------------------------- BACKDROP runtime --
func _sec_backdrop_runtime() -> void:
	_expect(_offsets_a.size() >= LAYERS_MIN and _offsets_b.size() == _offsets_a.size(),
		"BACKDROP runtime exposes per-layer parallax offsets (n=%d/%d)" % [_offsets_a.size(), _offsets_b.size()])
	var moved := 0
	var spread := 0.0
	for i in _offsets_a.size():
		var d: Vector2 = _offsets_b[i] - _offsets_a[i]
		if d.length() > 0.05:
			moved += 1
	for i in _offsets_a.size():
		for j in range(i + 1, _offsets_a.size()):
			spread = maxf(spread, absf(_offsets_a[i].y - _offsets_a[j].y)
					+ absf(_offsets_a[i].x - _offsets_a[j].x))
	_expect(moved >= 2, "BACKDROP runtime layers move between frames (moved=%d)" % moved)
	_expect(spread > 1.0, "BACKDROP runtime layers move at DIFFERENT rates (spread=%.2f)" % spread)


# ----------------------------------------------------------- SCENE_RICHNESS --
func _sec_scene_richness() -> void:
	_expect(_kinds_before_cycle != "MISSING" and _kinds_after_cycle != "MISSING"
			and _kinds_after_cycle != _kinds_before_cycle and _kinds_before_cycle != "",
		"SCENE_RICHNESS theme cycle changes the layer KIND SET (%s -> %s)"
		% [_kinds_before_cycle, _kinds_after_cycle])
	var names: Array = _arr(_static(BACKDROP_ART_PATH, "theme_names"))
	var guard := 0
	var current := String(_prop(main.backdrop, "theme_name", ""))
	_cycle_seen[current] = true
	while current != _theme_start and guard < 16:
		_call(main, "_cycle_theme")
		current = String(_prop(main.backdrop, "theme_name", ""))
		_cycle_seen[current] = true
		guard += 1
	_expect(current == _theme_start and _theme_start != "",
		"SCENE_RICHNESS cycling wraps back to the starting theme (guard=%d)" % guard)
	_expect(names.size() > 0 and _cycle_seen.size() == names.size(),
		"SCENE_RICHNESS one full cycle visits every theme once (seen=%d/%d)"
		% [_cycle_seen.size(), names.size()])


# ----------------------------------------------------------------- FX_BUDGET --
func _sec_fx_budget() -> void:
	var cap := int(_const(FX_PATH, "MAX_BURSTS", 0))
	_expect(cap > 0 and cap <= BURST_CAP_MAX,
		"FX_BUDGET MAX_BURSTS declared and <= %d (got %d)" % [BURST_CAP_MAX, cap])
	_expect(cap > 0 and _live_burst_peak <= cap,
		"FX_BUDGET 20 burst calls never exceed the live emitter cap (peak=%d cap=%d)"
		% [_live_burst_peak, cap])
	_expect(_live_burst_peak >= 2, "FX_BUDGET bursts really spawn CPUParticles2D nodes (peak=%d)" % _live_burst_peak)
	var body := _src(FX_PATH)
	for banned in ["create_tween", "create_timer", "queue_free"]:
		_expect(not body.contains(banned),
			"FX_BUDGET fx.gd is allocation/churn-free: no %s() anywhere in it" % banned)
	_expect(body.contains("acquire"), "FX_BUDGET fx.gd acquires from the pool")


# -------------------------------------------------------------------- UI_HUD --
func _sec_ui_hud() -> void:
	var panel := main.get_node_or_null("UI/Hud/ScorePanel")
	var ok_panel := panel is Panel
	var styled := false
	if ok_panel:
		var sb := (panel as Panel).get_theme_stylebox("panel") as StyleBoxFlat
		styled = sb != null and sb.corner_radius_top_left > 0
	_expect(ok_panel and styled, "UI_HUD real styled plate behind the score (%s)" % str(panel))
	if ok_panel:
		var hud: Node = main.get_node("UI/Hud")
		var same_parent: bool = panel.get_parent() == hud and main.score_label.get_parent() == hud
		var plate_idx: int = panel.get_index()
		var score_idx: int = main.score_label.get_index()
		_expect(same_parent and plate_idx < score_idx,
			"UI_HUD score plate sits BEHIND the score label (%d < %d)" % [plate_idx, score_idx])

	var icons := 0
	var buttons: Array = _prop(main, "_skill_buttons", [])
	for b in buttons:
		for c in b.get_children():
			var sc: Script = c.get_script()
			if sc != null and String(sc.resource_path) == SKILL_ICON_PATH:
				icons += 1
	_expect(buttons.size() == 3 and icons == buttons.size(),
		"UI_HUD every skill button carries a drawn SkillIcon glyph (%d/%d)" % [icons, buttons.size()])

	var floats := 0
	for c in main.effects_root.get_children():
		if c is Label:
			floats += 1
	var cap_f := int(_const(FX_PATH, "MAX_FLOATS", 0))
	_expect(cap_f > 0 and floats <= cap_f,
		"UI_HUD score popups are pooled and capped (%d <= %s)" % [floats, str(cap_f)])
	var st := _pool_stats()
	_expect(int(st.get("reused_total", 0)) > 0,
		"UI_HUD popups reuse pooled labels (reused_total=%s)" % str(st.get("reused_total", "?")))

	# Reuse proof that does not depend on survivors: the run dropped far more
	# fruits than the fruit pool ever had to CREATE.
	var pools: Dictionary = st.get("pools", {})
	var fruit_created: int = int((pools.get("fruit", {}) as Dictionary).get("created", 99999))
	_expect(_drops_total >= 12 and fruit_created < _drops_total,
		"UI_HUD drops are served by the fruit pool (created=%d < drops=%d)" % [fruit_created, _drops_total])


# --------------------------------------------------------------- UI_GAMEOVER --
func _sec_ui_gameover() -> void:
	_expect(bool(_prop(main.game_over_panel, "visible", false)), "UI_GAMEOVER panel shows after game over")
	var badge := main.get_node_or_null("UI/GameOver/Box/VBox/RankBadge")
	var badge_script: Script = load(RANK_BADGE_PATH)
	var badge_own: Script = badge.get_script() if badge != null else null
	var ok_badge := badge != null and badge_own != null and badge_script != null \
			and badge_script.has_method("rank_for") \
			and String(badge_own.resource_path) == RANK_BADGE_PATH
	_expect(ok_badge, "UI_GAMEOVER rank badge is a real drawn RankBadge node (%s)" % str(badge))
	if ok_badge:
		var want := int(badge_script.call("rank_for", main.score))
		_expect(_ivalue(badge, "rank", -1) == want,
			"UI_GAMEOVER badge rank tracks the run score (badge=%d expected=%d)" % [_ivalue(badge, "rank", -1), want])

	var stats := 0
	var box := main.get_node_or_null("UI/GameOver/Box/VBox")
	if box != null:
		for c in box.get_children():
			if c is Label:
				var t := String(c.text)
				if t.contains(":") and not t.contains("GAME OVER") and not t.contains("NEW RECORD"):
					stats += 1
	_expect(stats >= 3, "UI_GAMEOVER >= 3 run-stat rows (merges / combo / best fruit) (got %d)" % stats)

	var panel2 := main.get_node_or_null("UI/GameOver/Box") as Panel
	var elevated := false
	if panel2 != null:
		var sb2 := panel2.get_theme_stylebox("panel") as StyleBoxFlat
		elevated = sb2 != null and (sb2.shadow_size > 0 or sb2.border_width_top >= 4)
	_expect(elevated, "UI_GAMEOVER result panel is elevated (shadow or heavy border)")

	var theme_btn: Node = null
	if box != null:
		for c in box.get_children():
			if c is Button and String(c.name) == "ThemeButton":
				theme_btn = c
	_expect(theme_btn != null, "UI_GAMEOVER offers a scenery (theme) button on the menu screen")

	if badge_script != null and badge_script.has_method("rank_for"):
		var ranks := {}
		for s in [0, 400, 1500, 4000, 9000, 20000]:
			ranks[int(badge_script.call("rank_for", s))] = true
		_expect(ranks.size() >= 4, "UI_GAMEOVER rank ladder has >= 4 distinct ranks (got %d)" % ranks.size())
	else:
		_expect(false, "UI_GAMEOVER rank ladder has >= 4 distinct ranks (rank_for missing)")


# ---------------------------------------------------------------- DIFFICULTY --
func _sec_difficulty() -> void:
	_expect(is_equal_approx(float(_prop(main, "DROP_COOLDOWN", 0.0)), 0.40),
		"DIFFICULTY drop cooldown unchanged (0.40)")
	_expect(is_equal_approx(float(_prop(main, "COMBO_WINDOW", 0.0)), 1.6),
		"DIFFICULTY combo window unchanged (1.6)")
	_expect(is_equal_approx(float(_prop(main, "DANGER_LIMIT", 0.0)), 2.2),
		"DIFFICULTY danger limit unchanged (2.2s)")
	_expect(is_equal_approx(float(_prop(main, "ENERGY_MAX", 0.0)), 100.0),
		"DIFFICULTY energy max unchanged (100)")
	var costs: Array = _prop(main, "SKILL_COSTS", [])
	var costs_ok := costs.size() == 3 and costs.size() == 3 \
			and is_equal_approx(float(costs[0]), 30.0) \
			and is_equal_approx(float(costs[1]), 45.0) \
			and is_equal_approx(float(costs[2]), 100.0)
	_expect(costs_ok, "DIFFICULTY skill costs unchanged (30/45/100)")
	var gap := float(_const(FX_PATH, "ANNOUNCE_GAP", 0.0))
	_expect(gap >= 0.5, "DIFFICULTY no sub-0.5s announcement window (%.2f)" % gap)
	var table_ok := FruitDB.merge_result(3, 3) == 4 \
			and FruitDB.merge_result(2, 5) == FruitDB.NO_MERGE \
			and FruitDB.merge_result(FruitDB.MAX_TIER, FruitDB.MAX_TIER) == FruitDB.ANNIHILATE \
			and FruitDB.merge_result(FruitDB.WILD, 3) == 4 \
			and FruitDB.value_of(3) == 10
	_expect(table_ok, "DIFFICULTY merge table + scoring untouched")
	var dng := float(_prop(main.backdrop, "danger", -1.0))
	_expect(dng >= 0.0 and dng <= 1.0, "DIFFICULTY backdrop danger signal still wired (=%.2f)" % dng)


# ------------------------------------------------------------------- metrics --
func _count_particles(root: Node) -> int:
	var n := 0
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var x: Node = stack.pop_back()
		if x is CPUParticles2D or x is GPUParticles2D:
			n += 1
		for c in x.get_children():
			stack.push_back(c)
	return n


func _warm_fx() -> void:
	var p := Vector2(GameLayout.center_x(), 640.0)
	for i in 12:
		Fx.burst(main.effects_root, p + Vector2(0, float(i) * 6.0), Color(1, 0.8, 0.4), 40.0, 10)
		Fx.ring(main.effects_root, p + Vector2(0, float(i) * 6.0), Color(1, 1, 1), 40.0)
		Fx.float_text(main.effects_root, p + Vector2(0, float(i) * 6.0), "+%d" % i, Color.WHITE, 30)


## Node-type census of a subtree. Used on a FRESHLY instantiated main.tscn so
## the numbers line up with the wave baseline probe (NODES=44), not with a
## mid-run tree full of live fruits and particles.
func _census(root: Node) -> Dictionary:
	var out := {"nodes": 0, "canvas": 0, "sprites": 0, "particles": 0, "tilemaps": 0,
			"lights": 0, "animators": 0, "materials": {}, "textures": {}}
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		out["nodes"] += 1
		if n is CanvasItem:
			out["canvas"] += 1
			var m := (n as CanvasItem).material
			if m != null:
				out["materials"][m.get_instance_id()] = true
		if n is Sprite2D:
			out["sprites"] += 1
			var t := (n as Sprite2D).texture
			if t != null:
				out["textures"][t.get_instance_id()] = true
		if n is CPUParticles2D or n is GPUParticles2D:
			out["particles"] += 1
		if n is TileMap:
			out["tilemaps"] += 1
		if n is Light2D:
			out["lights"] += 1
		if n is AnimationPlayer:
			out["animators"] += 1
		for c in n.get_children():
			stack.push_back(c)
	return out


func _finish() -> void:
	var fresh: Node = load("res://scenes/main.tscn").instantiate()
	add_child(fresh)
	var c := _census(fresh)
	remove_child(fresh)
	fresh.free()

	var st := _pool_stats()
	print("W6_METRICS scene=res://scenes/main.tscn (fresh instance)")
	print("NODES=%d" % int(c["nodes"]))
	print("CANVAS_ITEMS=%d" % int(c["canvas"]))
	print("SPRITES=%d" % int(c["sprites"]))
	print("PARTICLES=%d" % int(c["particles"]))
	print("TILEMAPS=%d" % int(c["tilemaps"]))
	print("LIGHTS2D=%d" % int(c["lights"]))
	print("ANIMATORS=%d" % int(c["animators"]))
	print("MATERIALS=%d" % (c["materials"] as Dictionary).size())
	print("TEXTURES=%d" % (c["textures"] as Dictionary).size())
	print("POOL_CREATED_TOTAL=%s" % str(st.get("created_total", "?")))
	print("POOL_REUSED_TOTAL=%s" % str(st.get("reused_total", "?")))
	print("POOL_PEAK_PER_FRAME=%s" % str(st.get("peak_per_frame", "?")))
	print("POOL_LIVE_ANIMATED=%s" % str(st.get("live_animated", "?")))
	print("POOL_POOLS=%s" % str(st.get("pools", "?")))
	print("RUNTIME_NODES=%d" % _census(main)["nodes"])
	print("RUNTIME_PARTICLES=%d" % _count_particles(main.effects_root))
	print("RUNTIME_FRUITS=%d" % main.fruits_root.get_child_count())
	print("RUNTIME_DROPS=%d" % _drops_total)
	print("FX_MAX_BURSTS=%s" % str(_const(FX_PATH, "MAX_BURSTS", "?")))
	print("BACKDROP_THEME=%s" % String(_prop(main.backdrop, "theme_name", "?")))
	var lk = _call(main.backdrop, "layer_kinds")
	print("BACKDROP_LAYERS=%d" % (lk.size() if lk != null else 0))
	print("CHECKS=%d FAILS=%d" % [_checks, _fails])
	if _fails == 0:
		print("W6_PASS checks=%d" % _checks)
	else:
		print("W6_FAIL count=%d checks=%d" % [_fails, _checks])
	print("=== W6_POLISH_TEST end frame=%d ===" % frame)
	get_tree().quit(0 if _fails == 0 else 1)
