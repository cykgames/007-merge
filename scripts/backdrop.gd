extends Node2D
## 視差背景：主題圖層表（BackdropArt）+ 玻璃罐 + 死亡線。全部 draw 指令畫出。
##
## W6：背景從「一張漸層圖 + 一團光暈」升級成多層視差場景。每個主題是一張
## 圖層表（形状 / 數量 / 視差係數 / 速度 / 尺寸 / 頻段），近層掃得遠、遠層幾乎
## 不動，所以深度是動出來的、不是顏色裝出來的。
##
## 快取範圍要講清楚（W6 複審 M2）：快取的是「圖層表 + 節點佈局 + 天空漸層」，
## _draw() 不再重建這些 Dictionary；但視差本身就是時間函數，所以 _draw() 仍是
## 每幀重畫，多邊形頂點（_ridge / _poly / _strand）每幀重算。這裡宣稱的是
## 「零配置（不重建資料結構）」，不是「零運算」。

## 天空漸層用幾條橫帶畫出來（免 texture，APK 零增量）
const SKY_BANDS := 26
const GlowFx := preload("res://fx/glow_fx.gd")

## 0..1，越接近 1 說明越危險，死亡線會變紅並加速閃爍。
## 注意：本節點 _process() 每幀 queue_redraw()（視差需要），所以這裡不需要
## 自己觸發重畫 —— 舊版的閾值分支是死代碼，已移除。
var danger: float = 0.0:
	set(value):
		danger = clampf(value, 0.0, 1.0)


## 目前主題名（orchard / night_market / deep_sea / circuit / autumn_ridge）
var theme_name: String = "orchard":
	set(value):
		if not BackdropArt.is_theme(value):
			return
		theme_name = value
		_apply_theme()

var _layers: Array = []
var _sky: Array = []
var _accent := Color("c9885e")
var _jar: StyleBoxFlat
var _inner: StyleBoxFlat
var _time := 0.0


func _ready() -> void:
	_jar = StyleBoxFlat.new()
	_jar.bg_color = Color(1, 1, 1, 0.07)
	_jar.set_corner_radius_all(38)
	_jar.set_border_width_all(4)
	_jar.border_color = Color(1, 1, 1, 0.16)

	_inner = StyleBoxFlat.new()
	_inner.bg_color = Color(0.09, 0.05, 0.14, 0.35)
	_inner.corner_radius_top_left = 18
	_inner.corner_radius_top_right = 18
	_inner.corner_radius_bottom_left = 28
	_inner.corner_radius_bottom_right = 28
	_apply_theme()


## 選下一個主題，回傳新名字。選單裡的「場景」鈕就靠這個輪替。
func cycle_theme() -> String:
	var names := BackdropArt.theme_names()
	if names.is_empty():
		return theme_name
	var i := names.find(theme_name)
	theme_name = names[(i + 1) % names.size()]
	return theme_name


func layer_kinds() -> PackedStringArray:
	var out := PackedStringArray()
	for l in _layers:
		out.append(String(l.get("kind", "")))
	return out


## 除錯/測試用：目前每層的視差位移快照。
## 走 RENDERER 用的同一個取樣器（BackdropArt.item_offset），所以 W6 gate 量到
## 的就是 draw 函式真的套用的位移，不是畫圖程式可以無視的另一套模型。
func parallax_offsets() -> Array[Vector2]:
	var out: Array[Vector2] = []
	for l in _layers:
		out.append(BackdropArt.item_offset(l, _time))
	return out


func _apply_theme() -> void:
	_layers = BackdropArt.layers_for(theme_name)
	var spec: Dictionary = BackdropArt.SPEC.get(theme_name, {})
	var sky: Array = spec.get("sky", [Color("241a33"), Color("54294c")])
	_sky = []
	for i in SKY_BANDS:
		var f := float(i) / float(maxi(SKY_BANDS - 1, 1))
		var seg := f * float(maxi(sky.size() - 1, 1))
		var k := clampi(int(floor(seg)), 0, sky.size() - 2)
		_sky.append((sky[k] as Color).lerp(sky[k + 1] as Color, seg - floor(seg)))
	_accent = sky[sky.size() - 1] if sky.size() > 0 else Color("c9885e")
	_jar.border_color = Color(_accent.r, _accent.g, _accent.b, 0.30)
	queue_redraw()


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func _draw() -> void:
	var h := GameLayout.SCREEN.y
	var band_h := h / float(maxi(_sky.size() - 1, 1))
	for i in _sky.size():
		draw_rect(Rect2(0.0, float(i) * band_h - 1.0, GameLayout.SCREEN.x, band_h + 2.0), _sky[i])

	# 主題圖層：由遠到近（圖層表本身就是這個順序）
	for l in _layers:
		BackdropArt.draw_layer(self, l, _time)

	_draw_depth()
	_draw_stars()
	_draw_fog()
	_draw_jar()
	_draw_death_line()


## Star field (VFX pass 2): deterministic seeded positions cached once, each
## star twinkles on its own phase/speed. Pure draw calls, no nodes.
static var _stars: Array = []


func _draw_stars() -> void:
	if _stars.is_empty():
		var rng := RandomNumberGenerator.new()
		rng.seed = 20261224
		for i in 46:
			_stars.append({
				"x": rng.randf(), "y": rng.randf() * 0.62,
				"r": rng.randf_range(0.7, 2.1),
				"ph": rng.randf() * TAU, "sp": rng.randf_range(0.6, 2.2),
				"big": i < 6,
			})
	var w := GameLayout.SCREEN.x
	var h := GameLayout.SCREEN.y
	for s in _stars:
		var tw := 0.5 + 0.5 * sin(_time * float(s["sp"]) + float(s["ph"]))
		var a := 0.10 + 0.30 * tw
		var p := Vector2(float(s["x"]) * w, float(s["y"]) * h)
		var r := float(s["r"])
		draw_circle(p, r, Color(1, 1, 1, a))
		if bool(s["big"]):
			# 4-point sparkle on the brightest few stars.
			var l := r * 3.2
			draw_line(p - Vector2(l, 0), p + Vector2(l, 0), Color(1, 1, 1, a * 0.5), 1.0, true)
			draw_line(p - Vector2(0, l), p + Vector2(0, l), Color(1, 1, 1, a * 0.5), 1.0, true)


## Layered fog / cloud bands (VFX pass 2): stretched soft-glow ellipses drifting
## at different speeds = cheap atmospheric depth between sky and jar.
func _draw_fog() -> void:
	var glow := GlowFx.glow_texture()
	if glow == null:
		return
	var w := GameLayout.SCREEN.x
	var h := GameLayout.SCREEN.y
	var bands := [
		{"y": 0.30, "hh": 0.15, "sp": 0.030, "a": 0.050},
		{"y": 0.50, "hh": 0.18, "sp": 0.045, "a": 0.040},
		{"y": 0.68, "hh": 0.14, "sp": 0.060, "a": 0.030},
	]
	for i in bands.size():
		var b: Dictionary = bands[i]
		var drift := sin(_time * float(b["sp"]) * TAU + float(i) * 2.1) * w * 0.06
		var bw := w * 1.5
		var bh := h * float(b["hh"])
		var rect := Rect2(w * 0.5 - bw * 0.5 + drift, h * float(b["y"]) - bh * 0.5, bw, bh)
		draw_texture_rect(glow, rect, false,
				Color(_accent.r, _accent.g, _accent.b, float(b["a"])))
		# Brighter thin core inside each band.
		draw_texture_rect(glow, Rect2(rect.position.x + bw * 0.18, rect.position.y + bh * 0.30,
				bw * 0.64, bh * 0.40), false, Color(1, 1, 1, float(b["a"]) * 0.5))


## Cheap depth (VFX pass): a soft accent glow behind the jar so the play area
## pops off the backdrop, plus top/bottom vignette bands. Pure draw calls --
## no nodes, no per-frame allocation (the glow texture is the shared kit one).
func _draw_depth() -> void:
	var w := GameLayout.SCREEN.x
	var h := GameLayout.SCREEN.y
	var glow := GlowFx.glow_texture()
	if glow != null:
		draw_texture_rect(glow, Rect2(w * 0.5 - 330.0, h * 0.46 - 330.0, 660.0, 660.0),
				false, Color(_accent.r, _accent.g, _accent.b, 0.07))
	# Bottom vignette: 6 bands darkening toward the floor.
	for i in 6:
		var f := float(i) / 5.0
		var y := lerpf(h * 0.74, h, f)
		var y2 := lerpf(h * 0.74, h, (float(i) + 1.0) / 5.0)
		draw_rect(Rect2(0.0, y, w, y2 - y + 1.0), Color(0.02, 0.01, 0.05, 0.04 + 0.10 * f))
	# Top vignette: 3 bands, strongest at the very top.
	for i in 3:
		var ft := 1.0 - float(i) / 3.0
		draw_rect(Rect2(0.0, h * 0.02 * float(i), w, h * 0.02 + 1.0),
				Color(0.02, 0.01, 0.05, 0.03 + 0.07 * ft))
	# Breathing parallax halo (VFX pass 2): a second, tighter glow that drifts
	# slightly against the fog bands so the jar area feels lit from behind.
	if glow != null:
		var bs := 420.0 + 26.0 * sin(_time * 0.7)
		var bx := w * 0.5 + sin(_time * 0.11) * 12.0
		draw_texture_rect(glow, Rect2(bx - bs * 0.5, h * 0.42 - bs * 0.5, bs, bs),
				false, Color(1, 1, 1, 0.045))


func _draw_jar() -> void:
	var l := GameLayout.WALL_L
	var r := GameLayout.WALL_R
	var top := 150.0
	var bot := GameLayout.FLOOR_Y

	_jar.draw(get_canvas_item(), Rect2(l - 16, top - 16, r - l + 32, bot - top + 32))
	_inner.draw(get_canvas_item(), Rect2(l, top, r - l, bot - top))

	# 玻璃反光（很淡，只是讓罐壁不那麼平）
	draw_line(Vector2(l + 22, top + 70), Vector2(l + 22, bot - 220), Color(1, 1, 1, 0.028), 16.0, true)
	draw_line(Vector2(r - 30, top + 130), Vector2(r - 30, bot - 320), Color(1, 1, 1, 0.02), 9.0, true)

	# Glass sheen (VFX pass 2): edge highlights + inner reflection strokes so
	# the jar reads as a curved glass cylinder, not a flat rounded rect.
	var glow := GlowFx.glow_texture()
	if glow != null:
		# Left inner edge highlight (tall soft column) + fainter right edge.
		draw_texture_rect(glow, Rect2(l + 4, top + 30, 30, bot - top - 190),
				false, Color(1, 1, 1, 0.10))
		draw_texture_rect(glow, Rect2(r - 34, top + 90, 22, bot - top - 330),
				false, Color(1, 1, 1, 0.05))
		# Top rim catch-light.
		draw_texture_rect(glow, Rect2(l + 10, top - 14, r - l - 20, 26),
				false, Color(1, 1, 1, 0.09))
		# Floor catch-light where fruits rest.
		draw_texture_rect(glow, Rect2(l + 24, bot - 26, r - l - 48, 30),
				false, Color(1, 1, 1, 0.06))
		# Two diagonal reflection strokes, upper-left inside the jar.
		draw_set_transform(Vector2(l + 90, top + 150), -0.42, Vector2.ONE)
		draw_texture_rect(glow, Rect2(-9, -80, 18, 160), false, Color(1, 1, 1, 0.07))
		draw_texture_rect(glow, Rect2(16, -46, 10, 92), false, Color(1, 1, 1, 0.05))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_death_line() -> void:
	var l := GameLayout.WALL_L
	var r := GameLayout.WALL_R
	var y := GameLayout.DEATH_Y
	var calm := Color(1, 1, 1, 0.22)
	var alarm := Color(1.0, 0.30, 0.32, 0.95)
	var speed: float = lerpf(2.0, 11.0, danger)
	var pulse: float = 0.6 + 0.4 * sin(_time * speed)
	var col: Color = calm.lerp(alarm, danger)
	col.a *= lerpf(1.0, pulse, danger)

	# 虛線
	var x := l + 6.0
	var dash := 22.0
	var gap := 16.0
	while x < r - 6.0:
		var x2 := minf(x + dash, r - 6.0)
		draw_line(Vector2(x, y), Vector2(x2, y), col, 4.0, true)
		x = x2 + gap

	if danger > 0.02:
		# 頂部危險漸隱帶
		var band := Color(alarm.r, alarm.g, alarm.b, 0.16 * danger * pulse)
		draw_rect(Rect2(l, 150.0, r - l, y - 150.0), band)
