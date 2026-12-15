class_name BackdropArt
extends RefCounted
## Data-driven, code-drawn backdrop themes with real parallax depth (W6).
##
## A theme is a LAYER TABLE, not a colour scheme: every layer declares a shape
## primitive, an item count, a parallax factor, a speed, a size and a normalised
## band on screen. Themes are built so that no two share a layer-kind set OR a
## shape set -- you cannot turn one into another by recolouring, and the W6 test
## enforces exactly that (colours are deliberately left out of the fingerprint).
##
## Depth model: offset_for() is a pure function of (layer, t). Its amplitude
## grows with parallax^2, so near layers sweep across the screen while the sky
## barely breathes -- the classic parallax read. Particle-like layers (speck,
## tri) additionally flow per item, which is what makes wind/water/traffic feel
## alive instead of sliding as one sheet.
##
## Everything is drawn with CanvasItem draw calls: zero textures, zero imported
## assets, zero APK bytes.
## Author: cykagent (AI agent), W6 polish wave.

## Design resolution: ONE source of truth (GameLayout.SCREEN), so the sky
## bands backdrop.gd draws and the layer bands here can never desynchronise.
const W := GameLayout.SCREEN.x
const H := GameLayout.SCREEN.y

## Per-theme sky gradient + layer table. `band` is the normalised region items
## spawn in; `flow` is the per-item travel velocity in px/s (particle layers).
const SPEC := {
	"orchard": {
		"sky": [Color("2a1c3a"), Color("7a4058"), Color("c9885e")],
		"layers": [
			{"kind": "sun", "shape": "disc", "count": 1, "parallax": 0.04,
					"speed": 0.30, "seed": 11, "size": 190.0, "alpha": 0.30,
					"tint": Color("ffd9a0"), "band": Rect2(0.62, 0.10, 0.16, 0.10)},
			{"kind": "hill", "shape": "ridge", "count": 2, "parallax": 0.10,
					"speed": 0.55, "seed": 23, "size": 0.0, "alpha": 0.34,
					"tint": Color("3d2b4e"), "band": Rect2(0.0, 0.60, 1.0, 0.10)},
			{"kind": "canopy", "shape": "poly", "count": 7, "parallax": 0.26,
					"speed": 0.80, "seed": 37, "size": 96.0, "alpha": 0.30,
					"tint": Color("2f5d3a"), "band": Rect2(-0.05, 0.035, 1.1, 0.11)},
			{"kind": "branch", "shape": "strand", "count": 5, "parallax": 0.40,
					"speed": 1.00, "seed": 53, "size": 150.0, "alpha": 0.34,
					"tint": Color("4a3326"), "band": Rect2(0.0, 0.07, 1.0, 0.07)},
			{"kind": "petal", "shape": "speck", "count": 16, "parallax": 0.78,
					"speed": 1.40, "seed": 71, "size": 7.0, "alpha": 0.55,
					"tint": Color("ffc2d6"), "band": Rect2(0.0, 0.0, 1.0, 1.0),
					"flow": Vector2(26.0, 44.0)},
		],
	},
	"night_market": {
		"sky": [Color("070b22"), Color("141a3c"), Color("3a2050")],
		"layers": [
			{"kind": "moon", "shape": "disc", "count": 1, "parallax": 0.03,
					"speed": 0.22, "seed": 13, "size": 120.0, "alpha": 0.42,
					"tint": Color("e8ecff"), "band": Rect2(0.16, 0.07, 0.12, 0.08)},
			{"kind": "skyline", "shape": "poly", "count": 11, "parallax": 0.13,
					"speed": 0.40, "seed": 29, "size": 150.0, "alpha": 0.55,
					"tint": Color("101534"), "band": Rect2(-0.05, 0.46, 1.1, 0.22)},
			{"kind": "lantern", "shape": "bar", "count": 9, "parallax": 0.32,
					"speed": 0.90, "seed": 43, "size": 34.0, "alpha": 0.62,
					"tint": Color("ff8a4c"), "band": Rect2(0.02, 0.04, 0.96, 0.16)},
			{"kind": "steam", "shape": "strand", "count": 6, "parallax": 0.55,
					"speed": 1.15, "seed": 59, "size": 130.0, "alpha": 0.26,
					"tint": Color("cfd8ff"), "band": Rect2(0.05, 0.62, 0.9, 0.16)},
			{"kind": "ember", "shape": "speck", "count": 14, "parallax": 0.84,
					"speed": 1.60, "seed": 83, "size": 5.0, "alpha": 0.60,
					"tint": Color("ffcf72"), "band": Rect2(0.0, 0.0, 1.0, 1.0),
					"flow": Vector2(-14.0, -58.0)},
		],
	},
	"deep_sea": {
		"sky": [Color("02121f"), Color("06304a"), Color("0b5566")],
		"layers": [
			{"kind": "caustic", "shape": "ring", "count": 6, "parallax": 0.06,
					"speed": 0.65, "seed": 17, "size": 190.0, "alpha": 0.26,
					"tint": Color("9fe8ff"), "band": Rect2(0.0, 0.02, 1.0, 0.5)},
			{"kind": "seabed", "shape": "ridge", "count": 2, "parallax": 0.11,
					"speed": 0.35, "seed": 31, "size": 0.0, "alpha": 0.5,
					"tint": Color("04202e"), "band": Rect2(0.0, 0.78, 1.0, 0.06)},
			{"kind": "kelp", "shape": "strand", "count": 8, "parallax": 0.29,
					"speed": 0.85, "seed": 47, "size": 300.0, "alpha": 0.40,
					"tint": Color("1d7a5a"), "band": Rect2(0.0, 0.86, 1.0, 0.06)},
			{"kind": "fish", "shape": "tri", "count": 9, "parallax": 0.48,
					"speed": 1.05, "seed": 61, "size": 22.0, "alpha": 0.5,
					"tint": Color("ffd08a"), "band": Rect2(0.0, 0.16, 1.0, 0.5),
					"flow": Vector2(52.0, 0.0)},
			{"kind": "bubble", "shape": "disc", "count": 15, "parallax": 0.86,
					"speed": 1.55, "seed": 79, "size": 13.0, "alpha": 0.30,
					"tint": Color("d7f6ff"), "band": Rect2(0.0, 0.0, 1.0, 1.0),
					"flow": Vector2(6.0, -74.0)},
		],
	},
	"circuit": {
		"sky": [Color("05060f"), Color("0d1030"), Color("241041")],
		"layers": [
			{"kind": "grid", "shape": "bar", "count": 14, "parallax": 0.07,
					"speed": 0.45, "seed": 19, "size": 420.0, "alpha": 0.26,
					"tint": Color("3de0ff"), "band": Rect2(0.0, 0.52, 1.0, 0.44), "cross": true},
			{"kind": "conduit", "shape": "strand", "count": 7, "parallax": 0.21,
					"speed": 0.75, "seed": 37, "size": 520.0, "alpha": 0.28,
					"tint": Color("7a5cff"), "band": Rect2(0.02, 0.0, 0.96, 0.2)},
			{"kind": "node", "shape": "ring", "count": 8, "parallax": 0.38,
					"speed": 1.00, "seed": 53, "size": 46.0, "alpha": 0.45,
					"tint": Color("48ffd0"), "band": Rect2(0.03, 0.06, 0.94, 0.7)},
			{"kind": "plate", "shape": "poly", "count": 6, "parallax": 0.52,
					"speed": 0.60, "seed": 67, "size": 120.0, "alpha": 0.30,
					"tint": Color("1b2350"), "band": Rect2(-0.04, 0.66, 1.08, 0.24)},
			{"kind": "spark", "shape": "speck", "count": 18, "parallax": 0.92,
					"speed": 1.90, "seed": 89, "size": 4.0, "alpha": 0.75,
					"tint": Color("b9ff5a"), "band": Rect2(0.0, 0.0, 1.0, 1.0),
					"flow": Vector2(210.0, -8.0)},
		],
	},
	"autumn_ridge": {
		"sky": [Color("2b1a20"), Color("6d3a2c"), Color("d99152")],
		"layers": [
			{"kind": "haze", "shape": "disc", "count": 1, "parallax": 0.05,
					"speed": 0.26, "seed": 23, "size": 240.0, "alpha": 0.28,
					"tint": Color("ffb46e"), "band": Rect2(0.30, 0.14, 0.14, 0.10)},
			{"kind": "ridge", "shape": "ridge", "count": 3, "parallax": 0.12,
					"speed": 0.50, "seed": 41, "size": 0.0, "alpha": 0.42,
					"tint": Color("40232a"), "band": Rect2(0.0, 0.52, 1.0, 0.18)},
			{"kind": "tree", "shape": "poly", "count": 9, "parallax": 0.34,
					"speed": 0.70, "seed": 59, "size": 110.0, "alpha": 0.45,
					"tint": Color("7a2f22"), "band": Rect2(-0.05, 0.70, 1.1, 0.14)},
			{"kind": "bird", "shape": "tri", "count": 7, "parallax": 0.58,
					"speed": 1.25, "seed": 73, "size": 16.0, "alpha": 0.55,
					"tint": Color("2a1a1a"), "band": Rect2(0.0, 0.08, 1.0, 0.24),
					"flow": Vector2(-64.0, 0.0)},
			{"kind": "leaf", "shape": "speck", "count": 17, "parallax": 0.88,
					"speed": 1.70, "seed": 97, "size": 8.0, "alpha": 0.6,
					"tint": Color("ffb03a"), "band": Rect2(0.0, 0.0, 1.0, 1.0),
					"flow": Vector2(-38.0, 66.0)},
		],
	},
}

static var _built := {}


static func theme_names() -> Array[String]:
	var out: Array[String] = []
	for k in SPEC.keys():
		out.append(String(k))
	out.sort()
	return out


static func is_theme(name: String) -> bool:
	return SPEC.has(name)


## Cached layer tables: built once per theme (positions are seeded, so the
## layout is stable across calls AND across runs) and reused forever -- the
## backdrop draws every frame without allocating a single Dictionary.
static func layers_for(theme: String) -> Array:
	if _built.has(theme):
		return _built[theme]
	if not SPEC.has(theme):
		return []
	var out: Array = []
	var layers: Array = (SPEC[theme] as Dictionary)["layers"]
	for i in layers.size():
		var src: Dictionary = layers[i]
		var d: Dictionary = src.duplicate()
		var rng := RandomNumberGenerator.new()
		rng.seed = int(src.get("seed", 0)) * 7919 + i * 131 + theme.hash()
		var band: Rect2 = src.get("band", Rect2(0.0, 0.0, 1.0, 1.0))
		var n := int(src.get("count", 1))
		var pts: Array = []
		var phases: Array = []
		for k in n:
			pts.append(Vector2(band.position.x + rng.randf() * band.size.x,
					band.position.y + rng.randf() * band.size.y))
			phases.append(rng.randf() * TAU)
		d["pts"] = pts
		d["phase"] = phases
		d["index"] = i
		out.append(d)
	_built[theme] = out
	return out


static func kind_set(theme: String) -> PackedStringArray:
	var out := PackedStringArray()
	for l in layers_for(theme):
		out.append(String(l.get("kind", "")))
	out.sort()
	return out


## Pure parallax drift for one layer at time t. Amplitude ~ parallax^2 gives
## near layers a visibly longer sweep than the sky (the depth cue the test
## measures), while the oscillation keeps everything looping smoothly.
static func offset_for(layer: Dictionary, t: float) -> Vector2:
	var p := float(layer.get("parallax", 0.2))
	var s := float(layer.get("speed", 1.0))
	var sd := float(int(layer.get("seed", 0)))
	var amp := drift_amplitude(layer)
	var x := sin(t * 0.23 * s + sd) * amp + sin(t * 0.61 * s + sd * 2.3) * amp * 0.22
	var y := cos(t * 0.17 * s + sd * 1.7) * amp * 0.30
	return Vector2(x, y)


## Peak drift amplitude declared by a layer. Public so the depth guard can talk
## about ordering instead of "some pair differs".
static func drift_amplitude(layer: Dictionary) -> float:
	var p := float(layer.get("parallax", 0.2))
	return 5.0 + 62.0 * p * p


## The offset the RENDERERS actually apply. Every shape drawer below goes
## through this one function, so the parallax model (offset_for) and the drawn
## pixels cannot drift apart -- an earlier revision quietly rescaled the offset
## per shape (halved in one drawer, multiplied by 0.7 in another) and inverted
## depth between the kelp and fish layers of deep_sea, while the model the gate
## measured still looked perfect. Keep this function a pass-through: a layer's
## parallax number must be the ONLY depth knob in the renderer.
static func item_offset(layer: Dictionary, t: float) -> Vector2:
	return offset_for(layer, t)


## Player-facing name for a theme key -- the SPEC key itself is an internal
## identifier and must never show up on a button.
const THEME_LABELS := {
	"orchard": "ORCHARD",
	"night_market": "NIGHT MARKET",
	"deep_sea": "DEEP SEA",
	"circuit": "NEON CIRCUIT",
	"autumn_ridge": "AUTUMN RIDGE",
}


static func theme_label(name: String) -> String:
	return String(THEME_LABELS.get(name, name.to_upper()))



# -------------------------------------------------------------------- render --
static func draw_layer(ci: CanvasItem, layer: Dictionary, t: float) -> void:
	if ci == null or not is_instance_valid(ci):
		return
	match String(layer.get("shape", "disc")):
		"disc":
			_disc(ci, layer, t)
		"ridge":
			_ridge(ci, layer, t)
		"poly":
			_poly(ci, layer, t)
		"strand":
			_strand(ci, layer, t)
		"bar":
			_bar(ci, layer, t)
		"ring":
			_ring(ci, layer, t)
		"tri":
			_tri(ci, layer, t)
		"speck":
			_speck(ci, layer, t)


static func _tint(layer: Dictionary, mul: float = 1.0) -> Color:
	var c: Color = layer.get("tint", Color.WHITE)
	return Color(c.r, c.g, c.b, c.a * float(layer.get("alpha", 0.4)) * mul)


static func _pts(layer: Dictionary) -> Array:
	return layer.get("pts", [])


static func _phase(layer: Dictionary, i: int) -> float:
	var ph: Array = layer.get("phase", [])
	return float(ph[i]) if i < ph.size() else float(i)


## Soft two-stop disc: suns, moons, bubbles. Breathes slowly.
static func _disc(ci: CanvasItem, l: Dictionary, t: float) -> void:
	var off := item_offset(l, t)
	var base := float(l.get("size", 60.0))
	var flow: Vector2 = l.get("flow", Vector2.ZERO)
	var pts := _pts(l)
	for i in pts.size():
		var p: Vector2 = pts[i]
		var ph := _phase(l, i)
		var pos := Vector2(p.x * W, p.y * H) + off
		if flow != Vector2.ZERO:
			pos.y = posmod(p.y * H + flow.y * t, H + 120.0) - 60.0
			pos.x = posmod(p.x * W + flow.x * t + sin(t * 0.9 + ph) * 18.0, W + 120.0) - 60.0
		var breathe := 1.0 + 0.06 * sin(t * 0.8 + ph)
		var r := base * breathe
		ci.draw_circle(pos, r * 1.9, _tint(l, 0.22))
		ci.draw_circle(pos, r, _tint(l, 1.0))
		if flow == Vector2.ZERO:
			ci.draw_circle(pos - Vector2(r * 0.28, r * 0.30), r * 0.55, _tint(l, 0.35))


## Rolling silhouette (hills, seabed, ridgelines). Two summed sines so the
## outline never looks like a plain wave.
static func _ridge(ci: CanvasItem, l: Dictionary, t: float) -> void:
	var off := item_offset(l, t)
	var pts := _pts(l)
	var col := _tint(l)
	for i in maxi(pts.size(), 1):
		var base_y := (float(pts[i].y) if i < pts.size() else 0.72) * H
		var ph := _phase(l, i) * 0.5
		var amp := 46.0 + 26.0 * float(i)
		var poly := PackedVector2Array()
		var steps := int(W / 28.0) + 3
		for k in range(-1, steps):
			var x := float(k) * 28.0
			var y := base_y + off.y * (1.0 - 0.3 * float(i)) \
					+ sin((x + off.x) * 0.0075 + ph) * amp \
					+ sin((x + off.x) * 0.0191 + ph * 2.1) * amp * 0.34
			poly.append(Vector2(x, y))
		poly.append(Vector2(W + 60.0, H + 60.0))
		poly.append(Vector2(-60.0, H + 60.0))
		ci.draw_colored_polygon(poly, Color(col.r, col.g, col.b, col.a * (0.65 + 0.35 * float(i) / maxi(pts.size(), 1))))


## Blobby convex clumps: tree canopies, city blocks, hull plates.
static func _poly(ci: CanvasItem, l: Dictionary, t: float) -> void:
	var off := item_offset(l, t)
	var base := float(l.get("size", 90.0))
	var pts := _pts(l)
	var col := _tint(l)
	for i in pts.size():
		var p: Vector2 = pts[i]
		var ph := _phase(l, i)
		var sway := sin(t * 0.55 + ph) * 0.09
		var cx := p.x * W + off.x
		var cy := p.y * H + off.y
		var poly := PackedVector2Array()
		var sides := 6 + (i % 3)
		for k in sides:
			var a := TAU * float(k) / float(sides) + sway
			var rr := base * (0.62 + 0.38 * sin(a * 2.0 + ph * 3.0))
			poly.append(Vector2(cx + cos(a) * rr, cy + sin(a) * rr * 0.72))
		ci.draw_colored_polygon(poly, Color(col.r, col.g, col.b, col.a))
		ci.draw_polyline(poly + PackedVector2Array([poly[0]]),
				Color(col.r, col.g, col.b, col.a * 0.5), 2.0, true)


## Swaying strands: branches, kelp, steam plumes, conduits.
static func _strand(ci: CanvasItem, l: Dictionary, t: float) -> void:
	var off := item_offset(l, t)
	var base := float(l.get("size", 160.0))
	var pts := _pts(l)
	var col := _tint(l)
	for i in pts.size():
		var p: Vector2 = pts[i]
		var ph := _phase(l, i)
		var x0 := p.x * W + off.x
		var y0 := p.y * H + off.y
		var sway := sin(t * 1.1 + ph) * (18.0 + 26.0 * float(l.get("parallax", 0.2)))
		var line := PackedVector2Array()
		var segs := 7
		for k in range(segs + 1):
			var f := float(k) / float(segs)
			line.append(Vector2(x0 + sway * f * f, y0 + base * f - base * 0.5))
		ci.draw_polyline(line, Color(col.r, col.g, col.b, col.a), 7.0, true)
		ci.draw_polyline(line, Color(col.r, col.g, col.b, col.a * 0.35), 15.0, true)


## Bars: hanging lanterns (swing) and grid rails (scroll).
static func _bar(ci: CanvasItem, l: Dictionary, t: float) -> void:
	var off := item_offset(l, t)
	var base := float(l.get("size", 40.0))
	var pts := _pts(l)
	var col := _tint(l)
	var vertical := base > 120.0
	for i in pts.size():
		var p: Vector2 = pts[i]
		var ph := _phase(l, i)
		if vertical:
			var x := p.x * W + off.x
			var y0 := p.y * H + off.y
			var rail := Color(col.r, col.g, col.b, col.a * (0.5 + 0.5 * absf(sin(t * 0.6 + ph))))
			ci.draw_line(Vector2(x, y0), Vector2(x, y0 + base), rail, 3.0, true)
			if bool(l.get("cross", false)):
				ci.draw_line(Vector2(x - base * 0.5, y0 + base * 0.5),
						Vector2(x + base * 0.5, y0 + base * 0.5),
						Color(col.r, col.g, col.b, col.a * 0.45), 2.0, true)
		else:
			var swing := sin(t * 1.35 + ph) * 0.22
			var ax := p.x * W + off.x
			var ay := p.y * H + off.y
			var bx := ax + sin(swing) * 46.0
			var by := ay + cos(swing) * 8.0 + base * 0.9
			ci.draw_line(Vector2(ax, ay - base * 0.4), Vector2(bx, by), Color(0.2, 0.12, 0.1, col.a * 0.6), 2.0, true)
			ci.draw_circle(Vector2(bx, by), base * 0.55, Color(col.r, col.g, col.b, col.a))
			ci.draw_circle(Vector2(bx, by), base * 0.95, Color(col.r, col.g, col.b, col.a * 0.22))


## Expanding rings: caustic pools and pulsing circuit nodes.
static func _ring(ci: CanvasItem, l: Dictionary, t: float) -> void:
	var off := item_offset(l, t)
	var base := float(l.get("size", 60.0))
	var pts := _pts(l)
	var col := _tint(l)
	for i in pts.size():
		var p: Vector2 = pts[i]
		var ph := _phase(l, i)
		var cyc := posmod(t * 0.5 + ph / TAU, 1.0)
		var r := base * (0.35 + 1.15 * cyc)
		var a := (1.0 - cyc) * (1.0 - cyc)
		var c := Vector2(p.x * W + off.x, p.y * H + off.y)
		ci.draw_arc(c, r, 0.0, TAU, 26, Color(col.r, col.g, col.b, col.a * a), 3.0, true)
		ci.draw_arc(c, r * 0.55, 0.0, TAU, 18, Color(col.r, col.g, col.b, col.a * a * 0.5), 2.0, true)


## Directional triangles: fish schools and bird flocks crossing the frame.
static func _tri(ci: CanvasItem, l: Dictionary, t: float) -> void:
	var off := item_offset(l, t)
	var base := float(l.get("size", 20.0))
	var flow: Vector2 = l.get("flow", Vector2(60.0, 0.0))
	var pts := _pts(l)
	var col := _tint(l)
	for i in pts.size():
		var p: Vector2 = pts[i]
		var ph := _phase(l, i)
		var x := posmod(p.x * W + flow.x * t, W + 160.0) - 80.0 + off.x
		var y := p.y * H + off.y + sin(t * 1.6 + ph) * 14.0
		var dir := 1.0 if flow.x >= 0.0 else -1.0
		var flap := sin(t * 6.0 + ph * 2.0) * 0.35
		var a := Vector2(x, y)
		var poly := PackedVector2Array([
			a + Vector2(dir * base, 0.0),
			a + Vector2(-dir * base * 0.8, -base * (0.7 + flap)),
			a + Vector2(-dir * base * 0.8, base * (0.7 - flap)),
		])
		ci.draw_colored_polygon(poly, Color(col.r, col.g, col.b, col.a))


## Drifting motes: petals, embers, sparks, leaves. The layer that sells wind.
static func _speck(ci: CanvasItem, l: Dictionary, t: float) -> void:
	var off := item_offset(l, t)
	var flow: Vector2 = l.get("flow", Vector2(0.0, 40.0))
	var base := float(l.get("size", 6.0))
	var pts := _pts(l)
	var col := _tint(l)
	for i in pts.size():
		var p: Vector2 = pts[i]
		var ph := _phase(l, i)
		var x := posmod(p.x * W + flow.x * t + sin(t * 0.8 + ph) * 30.0, W + 120.0) - 60.0
		var y := posmod(p.y * H + flow.y * t, H + 120.0) - 60.0 + off.y
		var tw := 0.55 + 0.45 * sin(t * 2.4 + ph * 3.0)
		var c := Vector2(x + off.x, y)
		var r := base * (0.65 + 0.55 * tw)
		ci.draw_circle(c, r * 2.1, Color(col.r, col.g, col.b, col.a * 0.18 * tw))
		ci.draw_circle(c, r, Color(col.r, col.g, col.b, col.a * (0.45 + 0.55 * tw)))
