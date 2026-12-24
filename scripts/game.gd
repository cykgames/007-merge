extends Node2D
## 水果合成 —— 主遊戲邏輯。

const FRUIT_SCENE := preload("res://scenes/fruit.tscn")
const GlowFx := preload("res://fx/glow_fx.gd")

const DROP_COOLDOWN := 0.40
## Pointer travel (viewport px, 720x1280 basis) still treated as a tap.
## Past this the gesture is a slide: it only aims the preview, never drops.
const TAP_SLOP := 20.0
const COMBO_WINDOW := 1.6      ## 這麼久之內的連續合成算一次連鎖
const COMBO_MAX_MULT := 5.0
const DANGER_LIMIT := 2.2      ## 越線停留這麼久就結束
const ENERGY_MAX := 100.0

enum Skill { HAMMER, SHAKE, RAINBOW }

const SKILL_NAMES: Array[String] = ["HAMMER", "SHAKE", "RAINBOW"]
const DEFAULT_THEME := "orchard"
const SKILL_GLYPHS: Array[String] = ["hammer", "shuffle", "rainbow"]
const SKILL_COSTS: Array[float] = [30.0, 45.0, 100.0]

## Skill-button glyph layout. The label is right-aligned and its left content
## margin is DERIVED from the glyph's reserved box (SkillIcon.DRAW_EXTENT), so a
## wider label can never be painted over the glyph -- the W6 review's HIGH-2
## (HAMMER/RAINBOW text drawn straight through the icon) is structurally gone,
## and tools/w6_polish_test.gd measures the box, the margin and the real font
## metrics instead of trusting a comment.
const GLYPH_R := 15.0
const GLYPH_AT := Vector2(30.0, 40.0)
const SKILL_FONT_SIZE := 18
## Vertical content margins of a skill button. Together with the 80 px button
## they leave the label a 54 px band: the longest labels ("HAMMER  30",
## "RAINBOW  100") wrap to two 25 px lines inside the glyph-cleared content
## rect, and the probe measures exactly that (a 48 px band clipped them by
## 2 px -- W6 review HIGH-1 family: no label may be clipped).
const SKILL_MARGIN_TOP := 16.0
const SKILL_MARGIN_RIGHT := 8.0
const SKILL_MARGIN_BOTTOM := 10.0

@onready var backdrop: Node2D = $Backdrop
@onready var codex: Node2D = $Codex
@onready var fruits_root: Node2D = $Fruits
@onready var effects_root: Node2D = $Effects
@onready var preview: FruitSkin = $Preview
@onready var camera: Camera2D = $Camera

@onready var score_label: Label = $UI/Hud/ScoreLabel
@onready var best_label: Label = $UI/Hud/BestLabel
@onready var combo_label: Label = $UI/Hud/ComboLabel
@onready var next_skin: FruitSkin = $UI/Hud/NextBox/NextSkin
@onready var energy_bar: ProgressBar = $UI/Hud/EnergyBar
@onready var energy_label: Label = $UI/Hud/EnergyLabel
@onready var skill_bar: HBoxContainer = $UI/Hud/SkillBar
@onready var game_over_panel: Control = $UI/GameOver
@onready var over_score: Label = $UI/GameOver/Box/VBox/ScoreLabel
@onready var over_best: Label = $UI/GameOver/Box/VBox/BestLabel
@onready var over_title: Label = $UI/GameOver/Box/VBox/TitleLabel
@onready var restart_button: Button = $UI/GameOver/Box/VBox/RestartButton
@onready var theme_button: Button = $UI/GameOver/Box/VBox/ThemeButton
@onready var rank_badge: RankBadge = $UI/GameOver/Box/VBox/RankBadge
@onready var stat_merges: Label = $UI/GameOver/Box/VBox/StatMerges
@onready var stat_combo: Label = $UI/GameOver/Box/VBox/StatCombo
@onready var stat_fruit: Label = $UI/GameOver/Box/VBox/StatFruit

var score := 0
var energy := 0.0
var combo := 0
var current_tier := 0
var next_tier := 0
var hammer_armed := false

## 本局統計（結算畫面用）
var merges := 0
var max_combo := 0
var best_tier := -1

## 選中的場景主題：跨局保留（static 活過 reload_current_scene），並寫進
## SaveData，所以關掉 App 重開也不會永遠回到預設主題（W6 複審 SCENE MEDIUM-2）。
static var _theme_choice := "":
	set(value):
		_theme_choice = value if BackdropArt.is_theme(value) else "orchard"


## 水果池預熱數量：開局就把這些節點建好，之後投放/合成零實例化
const FRUIT_PREFILL := 18


## Reserved glyph column of a skill button -- shared by _build_skill_buttons()
## and the W6 gate so the two can never disagree.
static func skill_glyph_box() -> Rect2:
	var e := SkillIcon.extent_for(GLYPH_R)
	return Rect2(GLYPH_AT - Vector2(e, e), Vector2(e * 2.0, e * 2.0))


static func skill_content_margin_left() -> float:
	return ceilf(skill_glyph_box().end.x) + 2.0


var _playing := true
var _cooldown := 0.0
## Tap-to-drop pointer tracking (see _unhandled_input).
var _pointer_down := false
var _pointer_drag := false
var _pointer_press_pos := Vector2.ZERO
var _combo_timer := 0.0
var _combo_shown := 0	## last combo number actually written to the label
var _danger := 0.0
var _shake := 0.0
var _skill_buttons: Array[Button] = []
var _skill_progress: Array[ProgressBar] = []
var _skill_locks: Array[Control] = []
var _shake_tweens: Dictionary = {}
var _toast: Label
var _toast_tween: Tween
var _guide: Node2D
## Soft additive halo behind the drop preview (VFX pass); tinted/resized per tier.
var _preview_halo: Sprite2D


func _ready() -> void:
	randomize()

	_guide = Node2D.new()
	_guide.draw.connect(_draw_guide)
	preview.add_child(_guide)

	_preview_halo = GlowFx.halo2d(Color.WHITE, 128.0)
	preview.add_child(_preview_halo)

	Fx.reset_announce()
	# A scene reload frees every node the old scene owned -- including the FX
	# nodes parked under $Effects. Purge ALL parks first, then top up "fruit":
	# without this the FX parks held freed nodes forever and every Fx.burst()
	# after a restart walked into a use-after-free (W6 re-review NEW-1).
	Pool.purge_all()
	Pool.prefill("fruit", FRUIT_SCENE, FRUIT_PREFILL)
	_theme_choice = SaveData.theme_key()
	backdrop.theme_name = _theme_choice
	_build_skill_buttons()
	_build_toast()
	_style_energy_bar()
	_style_button(restart_button)
	restart_button.focus_mode = Control.FOCUS_NONE
	restart_button.pressed.connect(_restart)
	_style_button(theme_button)
	theme_button.focus_mode = Control.FOCUS_NONE
	theme_button.pressed.connect(_cycle_theme)
	theme_button.text = _theme_button_text()

	codex.unlocked = SaveData.unlocked_tier
	game_over_panel.visible = false

	current_tier = FruitDB.random_spawn_tier()
	next_tier = FruitDB.random_spawn_tier()
	_apply_current_tier()
	_refresh_ui()


func _process(delta: float) -> void:
	_cooldown = maxf(0.0, _cooldown - delta)
	_shake = maxf(0.0, _shake - delta * 55.0)
	camera.offset = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * _shake

	if _combo_timer > 0.0:
		_combo_timer -= delta
		if _combo_timer <= 0.0:
			combo = 0
	_update_combo_label()

	if _playing:
		_update_preview(delta)
		_check_danger(delta)

	Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if hammer_armed else Input.CURSOR_ARROW)


# ---------------------------------------------------------------- 輸入

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_R:
		_restart()
		return

	if not _playing:
		return

	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_pointer_down = true
				_pointer_drag = false
				_pointer_press_pos = event.position
			elif _pointer_down:
				# Tap-to-drop: only a press+release with the pointer nearly
				# still counts. A press that slid was aiming -- lift and tap.
				_pointer_down = false
				var moved: float = event.position.distance_to(_pointer_press_pos)
				if not _pointer_drag and moved <= TAP_SLOP:
					_do_tap()
				_pointer_drag = false
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			hammer_armed = false
			_refresh_ui()
		return

	if event is InputEventMouseMotion and _pointer_down and not _pointer_drag:
		if event.position.distance_to(_pointer_press_pos) > TAP_SLOP:
			_pointer_drag = true
		return

	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_SPACE:
				_drop()
			KEY_1:
				_use_skill(Skill.HAMMER)
			KEY_2:
				_use_skill(Skill.SHAKE)
			KEY_3:
				_use_skill(Skill.RAINBOW)
			KEY_ESCAPE:
				hammer_armed = false
				_refresh_ui()


# ---------------------------------------------------------------- 投放

## A clean tap just released: drop the fruit, or swing the armed hammer.
func _do_tap() -> void:
	if not _playing:
		return
	if hammer_armed:
		_swing_hammer(get_global_mouse_position())
	else:
		_drop()


func _update_preview(delta: float) -> void:
	var r := FruitDB.radius_of(current_tier)
	var target := clampf(get_global_mouse_position().x,
			GameLayout.WALL_L + r + 4.0, GameLayout.WALL_R - r - 4.0)
	preview.position.x = lerpf(preview.position.x, target, clampf(delta * 22.0, 0.0, 1.0))
	preview.modulate.a = lerpf(0.25, 0.9, 1.0 - _cooldown / DROP_COOLDOWN)


func _drop() -> void:
	if not _playing or _cooldown > 0.0:
		return

	var f := _acquire_fruit()
	if f == null:
		return
	f.setup(current_tier)
	f.position = Vector2(preview.position.x, GameLayout.DROP_Y)
	f.linear_velocity = Vector2(0, 140)

	Sfx.play_drop()

	current_tier = next_tier
	next_tier = FruitDB.random_spawn_tier()
	_apply_current_tier()
	_cooldown = DROP_COOLDOWN
	_refresh_ui()


func _apply_current_tier() -> void:
	preview.tier = current_tier
	next_skin.tier = next_tier
	next_skin.fit_to_radius(34.0)
	if _guide != null:
		_guide.queue_redraw()
	if _preview_halo != null:
		var r := FruitDB.radius_of(current_tier)
		var col := FruitDB.color_of(current_tier)
		_preview_halo.modulate = Color(col.r, col.g, col.b, 0.30)
		_preview_halo.scale = Vector2.ONE * (r * 2.6 / 128.0)


func _draw_guide() -> void:
	var r := FruitDB.radius_of(current_tier)
	var y := r + 14.0
	var end := GameLayout.FLOOR_Y - GameLayout.DROP_Y
	var col := FruitDB.color_of(current_tier)
	col.a = 0.22
	while y < end:
		var y2 := minf(y + 14.0, end)
		_guide.draw_line(Vector2(0, y), Vector2(0, y2), col, 3.0, true)
		y = y2 + 12.0


# ---------------------------------------------------------------- 合成

func _on_merge_requested(a: Fruit, b: Fruit) -> void:
	# 由物理回調觸發，延後到幀末再改動場景樹
	_do_merge.call_deferred(a, b)


func _do_merge(a: Fruit, b: Fruit) -> void:
	if not is_instance_valid(a) or not is_instance_valid(b):
		return
	# 這個呼叫是 call_deferred 的：排隊期間其中一顆可能已經被歸還池子、
	# 甚至被重新取用成別種水果。is_merging 是配對憑證——被回收過的水果
	# 一定已被清掉旗標，直接作廢這次合成（否則會拿 NO_MERGE 去生水果）。
	#
	# 每一條提前離開的路都要把兩顆水果歸還池子（W6 複審 LOW-4）：漏掉的話
	# 池子永久少兩顆，而且卡在場上的 is_merging 水果會被死亡線掃描跳過，
	# 等於讓這局的失敗條件永久失效。
	if not a.is_merging or not b.is_merging:
		_release_pair(a, b)
		return
	if FruitDB.merge_result(a.tier, b.tier) == FruitDB.NO_MERGE:
		_release_pair(a, b)
		return
	if not _playing:
		# 唯一的例外（W6 複審 NEW-2）：game-over 幀延後進來的合成。_game_over()
		# 已經把整罐水果定格給結算畫面，這時歸還 pair 會讓兩顆水果在面板後面
		# 變 invisible。作廢配對、保持可見/定格即可；場景重載會釋放它們，
		# Pool._purge() 會回收殘留的 park 記錄。
		a.is_merging = false
		b.is_merging = false
		return

	var pos := (a.global_position + b.global_position) * 0.5
	var vel := (a.linear_velocity + b.linear_velocity) * 0.25
	var result := FruitDB.merge_result(a.tier, b.tier)
	var col := FruitDB.color_of(maxi(a.tier, b.tier))
	var old_radius := maxf(a.radius, b.radius)

	merges += 1
	combo += 1
	max_combo = maxi(max_combo, combo)
	_combo_timer = COMBO_WINDOW
	var mult := minf(1.0 + 0.25 * float(combo - 1), COMBO_MAX_MULT)

	var base := 0
	if result == FruitDB.ANNIHILATE:
		base = 300
		energy = minf(energy + 30.0, ENERGY_MAX)
		Fx.burst(effects_root, pos, col, old_radius, 40)
		Fx.ring(effects_root, pos, Color(1, 1, 1), old_radius * 1.4)
		Fx.glow(effects_root, pos, col, old_radius * 1.5)
		Fx.float_text(effects_root, pos, "DOUBLE MELON BOOM!", Color("ff5470"), 40)
		_shake = 22.0
		VisualFx.flash(Color(1.0, 0.85, 0.7), 0.30, 4.0)
		Sfx.play_pop()
	else:
		base = FruitDB.value_of(result)
		energy = minf(energy + 3.0 + result * 2.0, ENERGY_MAX)
		_spawn_fruit(result, pos, vel)
		Fx.burst(effects_root, pos, col, old_radius)
		Fx.ring(effects_root, pos, col, FruitDB.radius_of(result))
		# Soft warm glow on the freshly merged ("ripened") fruit.
		Fx.glow(effects_root, pos, col, FruitDB.radius_of(result))
		_shake = maxf(_shake, minf(FruitDB.radius_of(result) * 0.08, 15.0))
		VisualFx.flash(Color(1, 1, 1), 0.22, 5.0)
		Sfx.play_merge(result)
		_on_reached(result, pos)

	var gain := int(round(base * mult))
	score += gain

	Fx.float_text(effects_root, pos, "+%d" % gain, Color(1, 1, 1), 32)
	if combo >= 2:
		Fx.float_text(effects_root, pos + Vector2(0, -52), "COMBO x%d" % combo,
				Color("ffd166"), 30, 70.0)
		Sfx.play_combo(combo)

	_refresh_ui()

	# 歸還放在最後：新生成的水果不會從池裡搶回這兩顆，物理識別碼也不會
	# 在同一个延後批次裡被重複使用。
	_release_fruit(a)
	_release_fruit(b)


func _spawn_fruit(tier: int, pos: Vector2, vel: Vector2) -> void:
	var f := _acquire_fruit()
	if f == null:
		return
	f.setup(tier)
	f.position = pos
	f.has_landed = true
	f.linear_velocity = vel


## 取一顆池內水果：重置物理/旗標、接一次合成訊號。
## 穩定狀態下這裡不再實例化任何節點（Pool 統計可驗證）。
func _acquire_fruit() -> Fruit:
	var f := Pool.acquire_scene("fruit", FRUIT_SCENE, fruits_root) as Fruit
	if f == null:
		return null
	f.take_from_pool()
	if not f.merge_requested.is_connected(_on_merge_requested):
		f.merge_requested.connect(_on_merge_requested)
	return f


## 水果退場 = 歸還池子，不是銷毀。
func _release_fruit(f: Fruit) -> void:
	if f == null or not is_instance_valid(f):
		return
	Pool.release("fruit", f)


## 作廢一次合成時成對歸還（旗標已清掉，不會再被死亡線跳過）。
func _release_pair(a: Fruit, b: Fruit) -> void:
	for f in [a, b]:
		if f != null and is_instance_valid(f):
			f.is_merging = false
			_release_fruit(f)


## Reached a tier: update the codex; first-time unlocks get a ceremony.
## Announcements go through the Fx queue so they never overlap each other.
func _on_reached(tier: int, _pos: Vector2) -> void:
	best_tier = maxi(best_tier, tier)
	codex.highlight = tier
	if SaveData.unlock(tier):
		codex.unlocked = SaveData.unlocked_tier
		Sfx.play_unlock()
		Fx.announce(effects_root, Vector2(GameLayout.center_x(), 420.0),
				"UNLOCKED: %s" % FruitDB.name_of(tier), Color("8ef6c0"), 34, 110.0)
	if tier == FruitDB.MAX_TIER:
		Fx.announce(effects_root, Vector2(GameLayout.center_x(), 420.0),
				"WATERMELON!", Color("ffd166"), 56, 130.0)
		_shake = 20.0


# ---------------------------------------------------------------- 技能

func _use_skill(skill: int) -> void:
	if not _playing:
		return
	var cost := SKILL_COSTS[skill]

	match skill:
		Skill.HAMMER:
			# Hammer arms first; energy is only spent when it actually hits.
			if hammer_armed:
				hammer_armed = false
			elif energy >= cost:
				hammer_armed = true
			else:
				_deny_skill(skill)
		Skill.SHAKE:
			if energy < cost:
				_deny_skill(skill)
				return
			energy -= cost
			for child in fruits_root.get_children():
				var f := child as Fruit
				# 池內待用的水果也掛在 fruits_root 下（hide-in-place），
				# 沒在畫面上的這局不算，別對凍結本體做無效衝量。
				if f == null or f.is_merging or not f.visible:
					continue
				var dir := Vector2(randf_range(-1.0, 1.0), randf_range(-1.4, -0.5)).normalized()
				f.apply_central_impulse(dir * f.mass * 340.0)
				f.apply_torque_impulse(randf_range(-1.0, 1.0) * f.mass * 900.0)
			_shake = 18.0
			Sfx.play_pop()
			Fx.float_text(effects_root, Vector2(GameLayout.center_x(), 700.0),
					"SHAKE!", Color("9be7ff"), 40)
		Skill.RAINBOW:
			if energy < cost:
				_deny_skill(skill)
				return
			energy -= cost
			current_tier = FruitDB.WILD
			_apply_current_tier()
			Sfx.play_unlock()
			Fx.float_text(effects_root, Vector2(preview.position.x, GameLayout.DROP_Y + 70.0),
					"RAINBOW! Matches any fruit", Color("ff7fd0"), 28)

	_refresh_ui()


func _swing_hammer(world_pos: Vector2) -> void:
	var cost := SKILL_COSTS[Skill.HAMMER]
	if energy < cost:
		hammer_armed = false
		_deny_skill(Skill.HAMMER)
		_refresh_ui()
		return

	var target: Fruit = null
	for child in fruits_root.get_children():
		var f := child as Fruit
		if f == null or f.is_merging or not f.visible:
			continue
		if world_pos.distance_to(f.global_position) > f.radius:
			continue
		if target == null or f.radius < target.radius:
			target = f
	if target == null:
		return

	energy -= cost
	hammer_armed = false
	Fx.burst(effects_root, target.global_position, FruitDB.color_of(target.tier), target.radius, 26)
	Fx.ring(effects_root, target.global_position, Color(1, 1, 1), target.radius)
	Fx.glow(effects_root, target.global_position, FruitDB.color_of(target.tier), target.radius)
	Sfx.play_pop()
	_shake = 10.0
	target.is_merging = true
	_release_fruit(target)
	_refresh_ui()


# ---------------------------------------------------------------- 死亡線

func _check_danger(delta: float) -> void:
	var over := false
	for child in fruits_root.get_children():
		var f := child as Fruit
		if f == null or f.is_merging or not f.has_landed or not f.visible:
			continue
		if f.global_position.y - f.radius < GameLayout.DEATH_Y:
			over = true
			break

	_danger = clampf(_danger + (delta if over else -delta * 1.6), 0.0, DANGER_LIMIT)
	backdrop.danger = _danger / DANGER_LIMIT

	if _danger >= DANGER_LIMIT:
		_game_over()


func _game_over() -> void:
	_playing = false
	preview.visible = false
	hammer_armed = false
	_pointer_down = false
	_pointer_drag = false
	# 圖鑑高亮是「本局剛合成」的語意，結算畫面蓋上去之後它一直閃在最後一顆
	# 水果後面（而且 codex._process 每幀重畫）。結束就清掉（W6 複審 M0）。
	codex.highlight = -1
	# 定格整罐水果，避免結算介面後面還在滾動、還在加分
	for child in fruits_root.get_children():
		var f := child as Fruit
		if f != null:
			f.freeze = true
	Sfx.play_game_over()

	var is_record := SaveData.submit_score(score)
	over_title.text = "NEW RECORD!" if is_record else "GAME OVER"
	over_score.text = "SCORE  %d" % score
	over_best.text = "BEST  %d" % SaveData.best_score
	rank_badge.rank = RankBadge.rank_for(score)
	stat_merges.text = "MERGES: %d" % merges
	stat_combo.text = "BEST COMBO: x%d" % maxi(max_combo, 1)
	stat_fruit.text = "BEST FRUIT: %s" % ("-" if best_tier < 0 else FruitDB.name_of(best_tier))
	game_over_panel.visible = true
	game_over_panel.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(game_over_panel, "modulate:a", 1.0, 0.35)
	_refresh_ui()


func _restart() -> void:
	# Kill live SFX before the scene goes away: the AudioStreamPlayer pool is an
	# autoload, so without this the last merge/pop keeps playing over the fresh
	# run (and a game-over jingle outlives the game-over screen). W6 review M1.
	Sfx.stop_all()
	get_tree().reload_current_scene()


## 換一套場景主題（選單/結算畫面的「SCENERY」鈕）。主題跨局保留，而且落盤。
func _cycle_theme() -> void:
	_theme_choice = backdrop.cycle_theme()
	SaveData.set_theme_key(_theme_choice)
	if theme_button != null:
		theme_button.text = _theme_button_text()


## Player-facing label -- never the raw SPEC key ("AUTUMN_RIDGE" is an internal
## identifier, not something to show on a button).
func _theme_button_text() -> String:
	return "SCENERY: %s" % BackdropArt.theme_label(_theme_choice)


# ---------------------------------------------------------------- UI

func _refresh_ui() -> void:
	score_label.text = str(score)
	best_label.text = "BEST %d" % maxi(SaveData.best_score, score)
	energy_bar.value = energy
	energy_label.text = "ENERGY %d / %d" % [int(energy), int(ENERGY_MAX)]

	for i in _skill_buttons.size():
		var b := _skill_buttons[i]
		var affordable := energy >= SKILL_COSTS[i]
		# Locked skills stay tappable so a tap can explain the refusal
		# (shake + toast); only disable for real once the run is over.
		b.disabled = not _playing
		var locked := not affordable and _playing
		if i == Skill.HAMMER and hammer_armed:
			b.text = "CANCEL"
			b.modulate = Color("ffd166")
		else:
			b.text = "%s  %d" % [SKILL_NAMES[i], int(SKILL_COSTS[i])]
			b.modulate = Color(0.55, 0.55, 0.62) if locked else Color.WHITE
		_skill_locks[i].visible = locked
		var pb := _skill_progress[i]
		pb.value = clampf(energy / SKILL_COSTS[i], 0.0, 1.0) * 100.0
		var fill := pb.get_theme_stylebox("fill") as StyleBoxFlat
		fill.bg_color = Color("8ef6c0") if affordable else Color(0.6, 0.6, 0.65)


func _update_combo_label() -> void:
	if combo >= 2 and _combo_timer > 0.0:
		combo_label.visible = true
		# The label is refreshed EVERY frame while a combo is alive, but the
		# string only changes when the combo number does -- formatting it
		# unconditionally allocated a String per frame (W6 review perf L2).
		if combo != _combo_shown:
			_combo_shown = combo
			combo_label.text = "COMBO x%d" % combo
		combo_label.modulate.a = clampf(_combo_timer / COMBO_WINDOW + 0.35, 0.0, 1.0)
	else:
		combo_label.visible = false
		_combo_shown = 0


func _build_skill_buttons() -> void:
	for i in SKILL_NAMES.size():
		var b := Button.new()
		b.custom_minimum_size = Vector2(178, 80)
		b.focus_mode = Control.FOCUS_NONE
		b.alignment = HORIZONTAL_ALIGNMENT_RIGHT
		# Longest label ("RAINBOW  100") must never be hard-clipped: it wraps at
		# a word boundary inside the content rect instead of running off the
		# button, and the content rect starts right after the glyph column.
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.add_theme_font_size_override("font_size", SKILL_FONT_SIZE)
		b.add_theme_color_override("font_color", Color(1, 1, 1))
		b.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.3))
		_style_button(b, skill_content_margin_left())
		# Drawn glyph in the reserved left column (text hugs the right).
		var glyph := SkillIcon.new()
		glyph.kind = SKILL_GLYPHS[i]
		glyph.size_r = GLYPH_R
		glyph.position = GLYPH_AT
		glyph.tint = Color(1, 1, 1, 0.92)
		b.add_child(glyph)
		b.pressed.connect(_use_skill.bind(i))
		b.tooltip_text = _skill_tip(i)
		# Mini progress bar: current energy relative to this skill's cost.
		var pb := ProgressBar.new()
		pb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pb.show_percentage = false
		pb.max_value = 100.0
		pb.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		pb.offset_left = 10.0
		pb.offset_right = -10.0
		pb.offset_top = -14.0
		pb.offset_bottom = -7.0
		var pbg := StyleBoxFlat.new()
		pbg.bg_color = Color(0, 0, 0, 0.35)
		pbg.set_corner_radius_all(3)
		var pfg := StyleBoxFlat.new()
		pfg.bg_color = Color("8ef6c0")
		pfg.set_corner_radius_all(3)
		pb.add_theme_stylebox_override("background", pbg)
		pb.add_theme_stylebox_override("fill", pfg)
		b.add_child(pb)
		_skill_progress.append(pb)
		# Padlock badge, shown while the skill is unaffordable.
		var lock := LockBadge.new()
		lock.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lock.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		lock.offset_left = -30.0
		# Sits ABOVE the label block (content margin top = SKILL_MARGIN_TOP), so
		# the padlock never overlaps the first text line.
		lock.offset_top = 1.0
		lock.offset_right = -8.0
		lock.offset_bottom = SKILL_MARGIN_TOP - 1.0
		lock.visible = false
		b.add_child(lock)
		_skill_locks.append(lock)
		skill_bar.add_child(b)
		_skill_buttons.append(b)


func _skill_tip(skill: int) -> String:
	match skill:
		Skill.HAMMER:
			return "Smash any fruit (tap the skill, then tap a fruit)"
		Skill.SHAKE:
			return "Shake the whole jar to create new contacts"
		Skill.RAINBOW:
			return "Next fruit becomes a rainbow, merges with anything"
	return ""


## Loud refusal instead of a silent return: wobble the button + toast.
func _deny_skill(skill: int) -> void:
	_shake_button(_skill_buttons[skill])
	_show_toast("NOT ENOUGH ENERGY")


## Container-safe shake: HBox owns position/size, so wobble via rotation.
func _shake_button(b: Button) -> void:
	if _shake_tweens.has(b):
		var old := _shake_tweens[b] as Tween
		if old != null and old.is_valid():
			old.kill()
	b.rotation = 0.0
	b.pivot_offset = b.size * 0.5
	var tw := b.create_tween()
	tw.tween_property(b, "rotation", -0.07, 0.05)
	tw.tween_property(b, "rotation", 0.07, 0.05)
	tw.tween_property(b, "rotation", -0.04, 0.05)
	tw.tween_property(b, "rotation", 0.0, 0.05)
	_shake_tweens[b] = tw


func _build_toast() -> void:
	_toast = Label.new()
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_toast.offset_top = 1100.0
	_toast.offset_bottom = 1146.0
	_toast.add_theme_font_size_override("font_size", 28)
	_toast.add_theme_color_override("font_color", Color("ff5470"))
	_toast.add_theme_color_override("font_outline_color", Color(0.08, 0.03, 0.12, 0.9))
	_toast.add_theme_constant_override("outline_size", 6)
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast.z_index = 70
	_toast.visible = false
	$UI/Hud.add_child(_toast)


## One reusable toast label: re-triggering restarts it, never stacks.
func _show_toast(text: String) -> void:
	_toast.text = text
	_toast.visible = true
	_toast.modulate.a = 1.0
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_interval(0.9)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, 0.35)
	_toast_tween.tween_callback(func() -> void: _toast.visible = false)


## Small padlock drawn with primitives (no font-glyph dependency).
class LockBadge extends Control:
	func _draw() -> void:
		var w := size.x
		var h := size.y
		var c := Color(1, 1, 1, 0.9)
		draw_arc(Vector2(w * 0.5, h * 0.42), w * 0.24, PI, TAU, 14, c, 2.5, true)
		draw_rect(Rect2(w * 0.2, h * 0.42, w * 0.6, h * 0.5), c, true)
		draw_circle(Vector2(w * 0.5, h * 0.64), w * 0.09, Color(0.2, 0.2, 0.25, 1))


## Shared button skin. When [param content_left] >= 0 the text content rect is
## pinned to (content_left, SKILL_MARGIN_TOP) .. (right-8, bottom-12) on EVERY
## state stylebox, so the label cannot move under the glyph when the button is
## hovered/pressed/disabled.
func _style_button(b: Button, content_left := -1.0) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(1, 1, 1, 0.14)
	normal.set_corner_radius_all(16)
	normal.set_border_width_all(2)
	normal.border_color = Color(1, 1, 1, 0.22)

	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(1, 1, 1, 0.26)

	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(1, 1, 1, 0.36)

	var disabled := normal.duplicate() as StyleBoxFlat
	disabled.bg_color = Color(0, 0, 0, 0.28)
	disabled.border_color = Color(1, 1, 1, 0.08)

	var boxes: Array = [normal, hover, pressed, disabled]
	var states: Array = ["normal", "hover", "pressed", "disabled"]
	for i in boxes.size():
		var box := boxes[i] as StyleBoxFlat
		if content_left >= 0.0:
			box.content_margin_left = content_left
			box.content_margin_top = SKILL_MARGIN_TOP
			box.content_margin_right = SKILL_MARGIN_RIGHT
			box.content_margin_bottom = SKILL_MARGIN_BOTTOM
		b.add_theme_stylebox_override(states[i], box)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())


func _style_energy_bar() -> void:
	energy_bar.max_value = ENERGY_MAX
	energy_bar.show_percentage = false

	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.35)
	bg.set_corner_radius_all(9)

	var fg := StyleBoxFlat.new()
	fg.bg_color = Color("ffd166")
	fg.set_corner_radius_all(9)

	energy_bar.add_theme_stylebox_override("background", bg)
	energy_bar.add_theme_stylebox_override("fill", fg)
