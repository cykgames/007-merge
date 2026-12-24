class_name FruitArt
extends RefCounted
## Data-driven fruit art -- pure code, zero image assets (W6 rewrite).
##
## Before W6 this file was one hard-coded _draw() with six "style" branches, so
## most fruits were the same disc with a different pattern slapped on. Now every
## tier publishes a PART LIST (parts_for) and draw_fruit() is a dumb renderer
## that walks it. Consequences that the W6 test locks in:
##   * each tier has its own geometry, not a recolour of one circle;
##   * the part kinds span six CanvasItem primitives (circle / arc / line /
##     segment / polyline / polygon), so silhouettes actually differ;
##   * part lists are built once per tier and cached, so a redraw allocates
##     nothing -- the pool-friendly pattern used across the whole W6 pass.
##
## All parts are expressed around the origin with radius r = FruitDB.radius_of,
## so callers (FruitSkin, Codex rows, drop preview) keep owning the transform.
## Author: cykagent (AI agent), W6 polish wave.

static var _cache := {}

## Cached glossy-sphere gradient textures, one per body colour (VFX pass 2).
## Generated once per tier colour at first draw; 128x128 RGBA each, so the
## whole fruit set costs ~13 small textures of RAM and zero APK bytes.
static var _grad_cache := {}


## Glossy sphere shading baked into a texture: radial gradient body
## (highlight top-left -> darker bottom-right), a soft specular blob, a
## rim-light arc and bottom-right occlusion. Drawn as the fruit's body fill
## (part flag "grad") so every tier reads as a lit 3D fruit while the cute
## flat parts (face, seeds, leaves) stay on top.
static func grad_texture(base: Color) -> ImageTexture:
	var key := str(base)
	if _grad_cache.has(key):
		return _grad_cache[key]
	var n := 128
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var c := float(n - 1) * 0.5
	var L := Vector3(-0.55, -0.62, 0.56).normalized()
	var H := (L + Vector3(0.0, 0.0, 1.0)).normalized()
	for y in n:
		for x in n:
			var p := Vector2(x - c, y - c) / c
			var d := p.length()
			if d >= 1.0:
				continue
			var nz := sqrt(maxf(0.0, 1.0 - d * d))
			var nv := Vector3(p.x, p.y, nz)
			var lam := maxf(0.0, nv.dot(L))
			var shade := 0.40 + 0.78 * lam
			# Round-off cues: edge falloff + bottom-right occlusion.
			shade *= 1.0 - 0.30 * smoothstep(0.70, 1.0, d)
			shade *= 1.0 - 0.22 * smoothstep(0.20, 1.0, clampf(p.dot(Vector2(0.62, 0.78)), 0.0, 1.0))
			var sp := pow(maxf(0.0, nv.dot(H)), 46.0) * 0.90
			var rl := 0.0
			if d > 0.05:
				rl = pow(maxf(0.0, 1.0 - absf(d - 0.90) / 0.10), 2.0) \
						* maxf(0.0, p.normalized().dot(Vector2(-0.70, -0.70))) * 0.30
			var col := base * shade + Color(1, 1, 1, 1) * (sp + rl)
			col.a = clampf((1.0 - d) / 0.03, 0.0, 1.0)
			img.set_pixel(x, y, col)
	var t := ImageTexture.create_from_image(img)
	_grad_cache[key] = t
	return t


## Public data surface: the parts a fruit is made of (cached, allocation-free
## after the first call per tier).
static func parts_for(tier: int) -> Array:
	if not _cache.has(tier):
		_cache[tier] = _build(tier)
	return _cache[tier]


static func part_kinds(tier: int) -> PackedStringArray:
	var seen := {}
	var out := PackedStringArray()
	for p in parts_for(tier):
		var k := String(p.get("kind", ""))
		if not seen.has(k):
			seen[k] = true
			out.append(k)
	out.sort()
	return out


static func draw_fruit(ci: CanvasItem, tier: int) -> void:
	if ci == null:
		return
	for p in parts_for(tier):
		_draw_part(ci, p)


# ------------------------------------------------------------------ renderer --
static func _draw_part(ci: CanvasItem, p: Dictionary) -> void:
	var col: Color = p.get("color", Color.WHITE)
	match String(p.get("kind", "")):
		"circle":
			var pos: Vector2 = p.get("pos", Vector2.ZERO)
			var rad: float = float(p.get("r", 1.0))
			if bool(p.get("grad", false)):
				var gt := grad_texture(col)
				if gt != null:
					ci.draw_texture_rect(gt,
							Rect2(pos - Vector2(rad, rad), Vector2(rad * 2.0, rad * 2.0)),
							false, Color(1, 1, 1, 1))
			elif p.has("w"):
				ci.draw_arc(pos, rad, 0.0, TAU, 30, col, float(p["w"]), true)
			else:
				ci.draw_circle(pos, rad, col)
		"arc":
			ci.draw_arc(p.get("pos", Vector2.ZERO), float(p.get("r", 1.0)),
					float(p.get("from", 0.0)), float(p.get("to", TAU)),
					int(p.get("segs", 24)), col, float(p.get("w", 2.0)), true)
		"line":
			ci.draw_line(p.get("a", Vector2.ZERO), p.get("b", Vector2.ZERO),
					col, float(p.get("w", 2.0)), true)
		"segment":
			_dash(ci, p.get("a", Vector2.ZERO), p.get("b", Vector2.ZERO),
					float(p.get("dash", 6.0)), col, float(p.get("w", 2.0)))
		"polyline":
			var pts: PackedVector2Array = p.get("pts", PackedVector2Array())
			var path := pts
			if bool(p.get("closed", false)) and pts.size() > 2:
				path = pts.duplicate()
				path.append(pts[0])
			ci.draw_polyline(path, col, float(p.get("w", 2.0)), true)
		"polygon":
			ci.draw_polygon(p.get("pts", PackedVector2Array()),
					PackedColorArray([col]))


static func _dash(ci: CanvasItem, a: Vector2, b: Vector2, dash: float, col: Color, w: float) -> void:
	var step := maxf(dash * 2.0, 1.0)
	var n := maxi(int(a.distance_to(b) / step), 1)
	var d := (b - a) / float(n)
	for i in n:
		ci.draw_line(a + d * (float(i) + 0.12), a + d * (float(i) + 0.66), col, w, true)


# ---------------------------------------------------------------- constructors --
static func _c(pos: Vector2, rad: float, col: Color) -> Dictionary:
	return {"kind": "circle", "pos": pos, "r": rad, "color": col}


## Body-fill circle rendered with the glossy sphere gradient (VFX pass 2).
static func _cg(pos: Vector2, rad: float, col: Color) -> Dictionary:
	return {"kind": "circle", "pos": pos, "r": rad, "color": col, "grad": true}


static func _cr(pos: Vector2, rad: float, w: float, col: Color) -> Dictionary:
	return {"kind": "circle", "pos": pos, "r": rad, "w": w, "color": col}


static func _arc(pos: Vector2, rad: float, from: float, to: float, w: float, col: Color) -> Dictionary:
	return {"kind": "arc", "pos": pos, "r": rad, "from": from, "to": to, "w": w, "color": col}


static func _line(a: Vector2, b: Vector2, w: float, col: Color) -> Dictionary:
	return {"kind": "line", "a": a, "b": b, "w": w, "color": col}


static func _seg(a: Vector2, b: Vector2, dash: float, w: float, col: Color) -> Dictionary:
	return {"kind": "segment", "a": a, "b": b, "dash": dash, "w": w, "color": col}


static func _poly(pts: PackedVector2Array, w: float, col: Color, closed := false) -> Dictionary:
	return {"kind": "polyline", "pts": pts, "w": w, "color": col, "closed": closed}


static func _pgon(pts: PackedVector2Array, col: Color) -> Dictionary:
	return {"kind": "polygon", "pts": pts, "color": col}


## Blob outline used by several fruits: a radius-modulated closed curve.
static func _blob(center: Vector2, rad: float, squash: float, wob: float, n: int, phase: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n:
		var a := TAU * float(i) / float(n)
		var rr := rad * (1.0 + wob * sin(a * 2.0 + phase))
		pts.append(center + Vector2(cos(a) * rr, sin(a) * rr * squash))
	return pts


## Stem + leaf, expressed as polygon (blade) plus a vein primitive.
static func _leaf(r: float, vein_kind: String, col: Color, vein: Color) -> Array:
	var pivot := Vector2(r * 0.30, -r * 1.02)
	var blade := PackedVector2Array()
	for i in 14:
		var a := TAU * float(i) / 14.0
		blade.append(Vector2(cos(a) * r * 0.34, sin(a) * r * 0.13).rotated(-0.5) + pivot)
	var out: Array = [_pgon(blade, col)]
	if vein_kind == "line":
		out.append(_line(pivot - Vector2(r * 0.26, -r * 0.12), pivot + Vector2(r * 0.26, -r * 0.12),
				maxf(1.0, r * 0.022), vein))
	else:
		out.append(_seg(pivot - Vector2(r * 0.26, -r * 0.12), pivot + Vector2(r * 0.26, -r * 0.12),
				r * 0.06, maxf(1.0, r * 0.022), vein))
	return out


static func _stem(r: float, col: Color) -> Dictionary:
	return _pgon(PackedVector2Array([
			Vector2(-r * 0.055, -r * 0.88), Vector2(r * 0.055, -r * 0.88),
			Vector2(r * 0.10, -r * 1.14), Vector2(-r * 0.02, -r * 1.12)]), col)


## The face is part of the data too -- eyes/blush are circles, the smile is an
## arc, so every fruit keeps its charm without a special-case branch.
static func _face(r: float, ink: Color) -> Array:
	var out: Array = []
	var eye_r := maxf(1.6, r * 0.095)
	for s in [-1.0, 1.0]:
		var p := Vector2(r * 0.30 * s, -r * 0.03)
		out.append(_c(p, eye_r, ink))
		out.append(_c(p + Vector2(-eye_r * 0.32, -eye_r * 0.36), eye_r * 0.38, Color(1, 1, 1, 0.9)))
	for s in [-1.0, 1.0]:
		out.append(_c(Vector2(r * 0.52 * s, r * 0.24), r * 0.115, Color(1.0, 0.42, 0.48, 0.30)))
	out.append(_arc(Vector2(0, r * 0.08), r * 0.24, deg_to_rad(28), deg_to_rad(152),
			maxf(1.2, r * 0.05), ink))
	return out


# ------------------------------------------------------------------- recipes --
static func _build(tier: int) -> Array:
	var r := FruitDB.radius_of(tier)
	var base := FruitDB.color_of(tier)
	var parts: Array = []
	match tier:
		FruitDB.WILD:
			parts = _wild(r)
		0:
			parts = _cherry(r, base)
		1:
			parts = _strawberry(r, base)
		2:
			parts = _grape(r, base)
		3:
			parts = _orange(r, base)
		4:
			parts = _persimmon(r, base)
		5:
			parts = _apple(r, base)
		6:
			parts = _pear(r, base)
		7:
			parts = _peach(r, base)
		8:
			parts = _pineapple(r, base)
		9:
			parts = _cantaloupe(r, base)
		10:
			parts = _watermelon(r, base)
		_:
			parts = _cherry(r, base)
	var ink := Color(0.22, 0.18, 0.32) if tier == FruitDB.WILD else base.darkened(0.7)
	parts.append_array(_face(r, ink))
	return parts


## Cherry: small disc, long forked stem (solid lines).
static func _cherry(r: float, base: Color) -> Array:
	return [
		_c(Vector2.ZERO, r, base.darkened(0.45)),
		_cg(Vector2.ZERO, r * 0.93, base),
		_c(Vector2(-r * 0.36, -r * 0.44), r * 0.19, Color(1, 1, 1, 0.5)),
		_c(Vector2(r * 0.02, -r * 0.92), r * 0.10, Color("6b4226")),
		_line(Vector2(r * 0.02, -r * 0.92), Vector2(-r * 0.34, -r * 1.46), maxf(1.4, r * 0.06), Color("6b4226")),
		_line(Vector2(r * 0.02, -r * 0.92), Vector2(r * 0.40, -r * 1.38), maxf(1.4, r * 0.06), Color("7d5230")),
	]


## Strawberry: conical body built from arcs, seeds as short arcs.
static func _strawberry(r: float, base: Color) -> Array:
	var out: Array = [
		_c(Vector2(0, -r * 0.06), r * 0.98, base.darkened(0.42)),
		_cg(Vector2(0, -r * 0.04), r * 0.90, base),
		_arc(Vector2(0, r * 0.10), r * 0.86, deg_to_rad(35), deg_to_rad(145), maxf(1.6, r * 0.07),
				base.darkened(0.30)),
		_arc(Vector2(0, -r * 0.62), r * 0.52, deg_to_rad(200), deg_to_rad(340), maxf(1.4, r * 0.05),
				Color("3f9e4d")),
	]
	for i in 8:
		var a := TAU * float(i) / 8.0 + 0.4
		var rad := r * (0.44 if i % 2 == 0 else 0.72)
		var p := Vector2(cos(a), sin(a)) * rad
		out.append(_arc(p, r * 0.055, 0.0, TAU, maxf(1.2, r * 0.035), Color(1.0, 0.96, 0.78, 0.95)))
	return out


## Grape: a cluster of six berries plus dashed tendrils (no single big disc).
static func _grape(r: float, base: Color) -> Array:
	var out: Array = []
	var offs := [Vector2(0.0, -0.44), Vector2(-0.40, -0.12), Vector2(0.40, -0.12),
			Vector2(-0.22, 0.34), Vector2(0.22, 0.34), Vector2(0.0, 0.04)]
	for o in offs:
		var c: Vector2 = o * r
		out.append(_cg(c, r * 0.34, base.darkened(0.25)))
		out.append(_c(c + Vector2(-r * 0.10, -r * 0.10), r * 0.11, Color(1, 1, 1, 0.26)))
	out.append(_seg(Vector2(0, -r * 0.78), Vector2(r * 0.46, -r * 1.30), r * 0.07, maxf(1.4, r * 0.04),
			Color("6b8f3a")))
	out.append(_seg(Vector2(0, -r * 0.78), Vector2(-r * 0.40, -r * 1.24), r * 0.07, maxf(1.4, r * 0.04),
			Color("5d7d32")))
	out.append(_arc(Vector2(-r * 0.02, -r * 1.02), r * 0.30, deg_to_rad(150), deg_to_rad(330),
			maxf(1.4, r * 0.05), Color("3f9e4d")))
	return out


## Orange: disc + faceted calyx star and a polygon leaf.
static func _orange(r: float, base: Color) -> Array:
	var star := PackedVector2Array()
	for i in 10:
		var a := TAU * float(i) / 10.0 - PI * 0.5
		var rr := r * (0.20 if i % 2 == 0 else 0.10)
		star.append(Vector2(cos(a) * rr, -r * 0.86 + sin(a) * rr * 0.5))
	return [
		_c(Vector2.ZERO, r, base.darkened(0.45)),
		_cg(Vector2.ZERO, r * 0.93, base),
		_pgon(star, base.darkened(0.35)),
		_pgon(_blob(Vector2(r * 0.62, -r * 0.86), r * 0.30, 0.42, 0.18, 12, 0.6), Color("2f7d3c")),
		_arc(Vector2(0, 0), r * 0.90, deg_to_rad(120), deg_to_rad(210), maxf(1.2, r * 0.03),
				Color(1, 1, 1, 0.16)),
	]


## Persimmon: squat disc, dashed calyx cross, polygon leaves, arc crease.
static func _persimmon(r: float, base: Color) -> Array:
	var out: Array = [
		_c(Vector2(0, r * 0.04), r * 0.98, base.darkened(0.45)),
		_cg(Vector2(0, r * 0.02), r * 0.92, base),
		_arc(Vector2(0, r * 0.02), r * 0.74, deg_to_rad(-24), deg_to_rad(84), maxf(1.4, r * 0.04),
				base.darkened(0.22)),
		_line(Vector2(-r * 0.62, -r * 0.52), Vector2(r * 0.62, -r * 0.52), maxf(1.2, r * 0.035),
				base.darkened(0.30)),
		_c(Vector2(-r * 0.36, -r * 0.50), r * 0.14, Color(1, 1, 1, 0.4)),
	]
	for i in 4:
		var a := TAU * float(i) / 4.0 + 0.4
		var leaf := PackedVector2Array([
				Vector2.ZERO,
				Vector2(cos(a) * r * 0.42, -r * 0.66 + sin(a) * r * 0.20),
				Vector2(cos(a + 0.5) * r * 0.30, -r * 0.52 + sin(a + 0.5) * r * 0.16)])
		out.append(_pgon(leaf, Color("4f7a2e")))
	return out


## Apple: twin-lobed body (polygon silhouette), solid stem, dashed leaf vein.
static func _apple(r: float, base: Color) -> Array:
	var body := _blob(Vector2.ZERO, r * 0.95, 1.02, -0.10, 20, 0.0)
	var out: Array = [
		_pgon(body, base.darkened(0.45)),
		_cg(Vector2.ZERO, r * 0.88, base),
		_c(Vector2(0, -r * 0.80), r * 0.16, base.darkened(0.30)),
		_stem(r, Color("6b4226")),
		_line(Vector2(r * 0.06, -r * 1.02), Vector2(r * 0.30, -r * 1.30), maxf(1.2, r * 0.03),
				Color("8a6a3a")),
	]
	out.append_array(_leaf(r, "segment", Color("3f9e4d"), Color("26662f")))
	return out


## Pear: figure-of-eight silhouette drawn as a polyline over two lobes.
static func _pear(r: float, base: Color) -> Array:
	var outline := PackedVector2Array()
	for i in 22:
		var a := TAU * float(i) / 22.0
		var rr := r * (0.52 + 0.44 * (0.5 - 0.5 * cos(a * 0.5 + PI * 0.5)))
		outline.append(Vector2(cos(a) * rr * 0.92, sin(a) * rr + r * 0.10))
	return [
		_c(Vector2(0, r * 0.30), r * 0.66, base.darkened(0.40)),
		_c(Vector2(0, -r * 0.34), r * 0.42, base.darkened(0.28)),
		_cg(Vector2(0, r * 0.28), r * 0.60, base),
		_c(Vector2(-r * 0.30, -r * 0.42), r * 0.12, Color(1, 1, 1, 0.45)),
		_poly(outline, maxf(1.6, r * 0.045), base.darkened(0.22), true),
		_poly(PackedVector2Array([Vector2(-r * 0.30, r * 0.62), Vector2(0, r * 0.86),
				Vector2(r * 0.30, r * 0.60)]), maxf(1.2, r * 0.03), base.darkened(0.30)),
		_pgon(_blob(Vector2(r * 0.44, -r * 0.92), r * 0.26, 0.40, 0.16, 12, 0.4), Color("3f9e4d")),
	]


## Peach: soft disc, long crease polyline, fuzz ring arcs.
static func _peach(r: float, base: Color) -> Array:
	var crease := PackedVector2Array()
	for i in 12:
		var f := float(i) / 11.0
		crease.append(Vector2(-r * 0.10 + sin(f * PI) * r * 0.16, lerpf(-r * 0.86, r * 0.86, f)))
	return [
		_c(Vector2.ZERO, r, base.darkened(0.42)),
		_cg(Vector2.ZERO, r * 0.93, base),
		_c(Vector2(r * 0.34, r * 0.30), r * 0.34, Color(0.98, 0.42, 0.48, 0.30)),
		_c(Vector2(-r * 0.38, -r * 0.46), r * 0.16, Color(1, 1, 1, 0.5)),
		_poly(crease, maxf(1.6, r * 0.05), base.darkened(0.28)),
		_poly(PackedVector2Array([Vector2(-r * 0.72, r * 0.10), Vector2(-r * 0.52, r * 0.52),
				Vector2(-r * 0.10, r * 0.80)]), maxf(1.2, r * 0.03), Color(1, 1, 1, 0.22)),
		_arc(Vector2(0, 0), r * 0.90, deg_to_rad(150), deg_to_rad(250), maxf(1.2, r * 0.03),
				base.darkened(0.24)),
		_arc(Vector2(0, -r * 0.06), r * 0.66, deg_to_rad(-60), deg_to_rad(30), maxf(1.2, r * 0.03),
				Color(1, 1, 1, 0.14)),
	]


## Pineapple: cross-hatched body (lines), zig-zag scale rows (polylines),
## dashed crown leaves.
static func _pineapple(r: float, base: Color) -> Array:
	var out: Array = [
		_c(Vector2(0, r * 0.06), r * 0.94, base.darkened(0.45)),
		_cg(Vector2(0, r * 0.06), r * 0.88, base),
	]
	for i in range(-2, 3):
		var off := float(i) * r * 0.34
		out.append(_line(Vector2(-r * 0.80, off - r * 0.60), Vector2(r * 0.80, off + r * 0.30),
				maxf(1.0, r * 0.028), base.darkened(0.32)))
		out.append(_line(Vector2(r * 0.80, off - r * 0.60), Vector2(-r * 0.80, off + r * 0.30),
				maxf(1.0, r * 0.028), base.darkened(0.24)))
	for row in 2:
		var zig := PackedVector2Array()
		var y := lerpf(-r * 0.30, r * 0.50, float(row))
		for k in 7:
			zig.append(Vector2(lerpf(-r * 0.78, r * 0.78, float(k) / 6.0),
					y + (r * 0.12 if k % 2 == 0 else -r * 0.12)))
		out.append(_poly(zig, maxf(1.2, r * 0.03), Color(1, 1, 1, 0.20)))
	for i in 3:
		var a := lerpf(-0.9, 0.9, float(i) / 2.0)
		out.append(_seg(Vector2(0, -r * 0.86), Vector2(sin(a) * r * 0.9, -r * 1.62 * (1.0 - absf(a) * 0.35)),
				r * 0.08, maxf(1.6, r * 0.05), Color("3f9e4d")))
	out.append(_arc(Vector2(0, r * 0.10), r * 0.86, deg_to_rad(20), deg_to_rad(160),
			maxf(1.4, r * 0.04), base.darkened(0.34)))
	return out


## Cantaloupe: netting as meridian/parallel polylines + polygon net cells.
static func _cantaloupe(r: float, base: Color) -> Array:
	var out: Array = [
		_c(Vector2.ZERO, r, base.darkened(0.42)),
		_cg(Vector2.ZERO, r * 0.93, base),
		_c(Vector2(-r * 0.38, -r * 0.46), r * 0.15, Color(1, 1, 1, 0.42)),
	]
	var net := base.lightened(0.42)
	for i in 3:
		var mer := PackedVector2Array()
		var u := lerpf(-0.7, 0.7, float(i) / 2.0)
		for j in 11:
			var t := lerpf(-PI * 0.5, PI * 0.5, float(j) / 10.0)
			mer.append(Vector2(u * cos(t) * r * 0.92, sin(t) * r * 0.92))
		out.append(_poly(mer, maxf(1.2, r * 0.028), net))
	for i in 3:
		var par := PackedVector2Array()
		var y := lerpf(-0.62, 0.62, float(i) / 2.0) * r
		var h := sqrt(maxf(0.0, (r * 0.92) * (r * 0.92) - y * y))
		for k in 7:
			par.append(Vector2(lerpf(-h, h, float(k) / 6.0), y + sin(float(k) * 1.7) * r * 0.05))
		out.append(_poly(par, maxf(1.2, r * 0.028), net))
	var cell := PackedVector2Array([Vector2(r * 0.18, -r * 0.10), Vector2(r * 0.34, r * 0.04),
			Vector2(r * 0.18, r * 0.18), Vector2(r * 0.02, r * 0.04)])
	out.append(_pgon(cell, Color(net.r, net.g, net.b, 0.22)))
	out.append(_line(Vector2(-r * 0.90, 0.0), Vector2(r * 0.90, 0.0), maxf(1.2, r * 0.026), net))
	out.append(_pgon(_blob(Vector2(0, -r * 0.90), r * 0.16, 0.6, 0.2, 8, 0.3), base.darkened(0.30)))
	return out


## Watermelon: rind ring, wedge stripes (polygons), curved stripe arcs, dashed
## stripe centre-lines.
static func _watermelon(r: float, base: Color) -> Array:
	var out: Array = [
		_c(Vector2.ZERO, r, Color("1d5c33")),
		_cg(Vector2.ZERO, r * 0.94, base),
		_c(Vector2(-r * 0.38, -r * 0.46), r * 0.15, Color(1, 1, 1, 0.40)),
	]
	for k in 4:
		var u := lerpf(-0.78, 0.78, float(k) / 3.0)
		var wedge := PackedVector2Array()
		for j in 9:
			var t := lerpf(-PI * 0.5, PI * 0.5, float(j) / 8.0)
			wedge.append(Vector2((u - 0.10) * cos(t) * r * 0.92, sin(t) * r * 0.92))
		for j in range(8, -1, -1):
			var t2 := lerpf(-PI * 0.5, PI * 0.5, float(j) / 8.0)
			wedge.append(Vector2((u + 0.10) * cos(t2) * r * 0.92, sin(t2) * r * 0.92))
		out.append(_pgon(wedge, Color("175a2f")))
		var mid := PackedVector2Array()
		for j in 9:
			var t3 := lerpf(-PI * 0.5, PI * 0.5, float(j) / 8.0)
			mid.append(Vector2(u * cos(t3) * r * 0.92, sin(t3) * r * 0.92))
		out.append(_poly(mid, maxf(1.2, r * 0.026), Color(1, 1, 1, 0.14)))
	out.append(_arc(Vector2(0, 0), r * 0.97, 0.0, TAU, maxf(1.6, r * 0.05), Color("0f3f22")))
	out.append(_seg(Vector2(-r * 0.30, -r * 0.98), Vector2(r * 0.24, -r * 1.26), r * 0.09,
			maxf(1.4, r * 0.04), Color("2c7a38")))
	return out


## Rainbow fruit: core + hue wheel wedges (polygons), orbit dashes, sparkles.
static func _wild(r: float) -> Array:
	var out: Array = [
		_c(Vector2.ZERO, r, Color(0.24, 0.20, 0.34)),
		_cg(Vector2.ZERO, r * 0.92, Color(0.32, 0.28, 0.46)),
	]
	var n := 7
	for i in n:
		var col := Color.from_hsv(float(i) / float(n), 0.72, 1.0, 0.92)
		var a0 := TAU * float(i) / float(n) - PI * 0.5
		var a1 := TAU * float(i + 1) / float(n) - PI * 0.5
		var wedge := PackedVector2Array([Vector2.ZERO])
		for j in 5:
			var a := lerpf(a0, a1, float(j) / 4.0)
			wedge.append(Vector2(cos(a), sin(a)) * r * 0.90)
		out.append(_pgon(wedge, col))
	for i in 3:
		out.append(_arc(Vector2.ZERO, r * (0.34 + 0.22 * float(i)), deg_to_rad(30 * i),
				deg_to_rad(30 * i + 200), maxf(1.2, r * 0.035), Color(1, 1, 1, 0.30)))
	var star := PackedVector2Array()
	for i in 8:
		var a2 := TAU * float(i) / 8.0
		var rr := r * (0.30 if i % 2 == 0 else 0.13)
		star.append(Vector2(cos(a2) * rr, sin(a2) * rr - r * 0.02))
	out.append(_pgon(star, Color(1, 1, 1, 0.55)))
	out.append(_poly(PackedVector2Array([Vector2(-r * 0.86, r * 0.20), Vector2(-r * 0.30, -r * 0.52),
			Vector2(r * 0.34, -r * 0.60), Vector2(r * 0.86, r * 0.10)]),
			maxf(1.2, r * 0.03), Color(1, 1, 1, 0.28)))
	out.append(_line(Vector2(-r * 0.62, -r * 0.72), Vector2(-r * 0.40, -r * 0.50), maxf(1.2, r * 0.03),
			Color(1, 1, 1, 0.6)))
	out.append(_seg(Vector2(r * 0.52, -r * 0.80), Vector2(r * 0.80, -r * 1.16), r * 0.07,
			maxf(1.2, r * 0.03), Color(1, 1, 1, 0.5)))
	return out
