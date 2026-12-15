extends Node
## Regression probe for the "white slanted box over the score" device report,
## extended (W6) into a real HUD layout invariant check.
##
## The original probe only looked at the score label's font and at Controls
## intersecting the score rect -- it passed while the HUD was actually broken
## (W6 review HIGH-1/HIGH-2/HIGH-3: the combo label was painted on top of the
## score, the hint row was clipped by the plate, and the skill-button labels ran
## through their own glyphs). This version measures what the renderer uses:
##
##   1. every visible Label in the HUD draws from an embedded project font
##      (Outfit.ttf, or the embedded cjk_font.tres chain for CJK text);
##   2. no two visible Labels overlap by more than 1 px^2 (per screen: the HUD
##      while playing, the results card after game over);
##   3. every Label's laid-out text really fits its own rect (Label.
##      get_content_width/height vs size -- the same numbers the renderer uses);
##   4. every skill button's text block fits the stylebox content rect AND that
##      rect starts to the right of the button's reserved glyph box.
##
## Run: godot --headless --path . res://tools/probe_hud_font.tscn

var failures: Array[String] = []


func _ready() -> void:
	var main := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame

	var hud: Control = main.get_node("UI/Hud")
	_check_fonts(hud)
	_check_label_overlap(hud)
	_check_label_fit(hud)
	_check_skill_buttons(main)

	main.score = 4321
	main._game_over()
	await get_tree().process_frame
	await get_tree().process_frame
	var over: Control = main.get_node("UI/GameOver")
	_check_fonts(over)
	_check_label_overlap(over)
	_check_label_fit(over)

	if failures.is_empty():
		print("PROBE PASS: HUD fonts embedded, no label overlap, every label fits its rect, "
				+ "skill labels clear their glyphs")
		get_tree().quit(0)
	else:
		for f in failures:
			printerr("PROBE FAIL: ", f)
		get_tree().quit(1)


func _fail(msg: String) -> void:
	failures.append(msg)


func _visible_labels(root: Node) -> Array[Label]:
	var out: Array[Label] = []
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			if c is Control and not (c as Control).visible:
				continue
			if c is Label:
				var l := c as Label
				if l.visible and l.text != "":
					out.append(l)
			stack.push_back(c)
	return out


## Every visible label must draw from an EMBEDDED project font. The device
## report this probe exists for was white boxes from a font the phone did not
## have, so what matters is "embedded in the APK", not "Outfit specifically":
## latin-only labels use Outfit.ttf, labels carrying CJK / "·" use the project's
## cjk_font.tres chain (embedded ZCOOL KuaiLe base + SystemFont fallback). A
## bare SystemFont or the theme default fails.
const EMBEDDED_FONTS: Array[String] = ["Outfit.ttf", "cjk_font.tres"]


func _check_fonts(root: Control) -> void:
	for l in _visible_labels(root):
		var f: Font = l.get_theme_font("font")
		var path: String = f.resource_path if f != null else ""
		var known := false
		for e in EMBEDDED_FONTS:
			if path.ends_with(e):
				known = true
		if not known:
			_fail("%s does not use an embedded font (%s): %s" % [l.name, path, l.text])
			continue
		# The CJK chain must really embed its primary face -- a chain whose base
		# is null renders through the system fallback and boxes out in a browser
		# or on a phone without that font.
		if path.ends_with("cjk_font.tres"):
			var base: Font = null
			if f is FontVariation:
				base = (f as FontVariation).base_font
			if base == null or base.resource_path == "":
				_fail("%s cjk_font chain has no embedded base face: %s" % [l.name, l.text])


## Two visible labels must not share area. 1 px^2 tolerance keeps touching edges
## (a rect that ends exactly where the next begins) legal.
func _check_label_overlap(root: Control) -> void:
	var ls := _visible_labels(root)
	for i in ls.size():
		for j in range(i + 1, ls.size()):
			var a := ls[i].get_global_rect()
			var b := ls[j].get_global_rect()
			var inter := a.intersection(b)
			var area := maxf(0.0, inter.size.x) * maxf(0.0, inter.size.y)
			if area > 1.0:
				_fail("labels overlap by %.0f px^2: %s %s vs %s %s" % [area,
						ls[i].name, str(a), ls[j].name, str(b)])


## The laid-out text must fit the label rect -- this is what clipped the hint
## row (411 px of text in a 390 px rect) and what autowrap now has to prevent.
## get_combined_minimum_size() is the size the Label asks its parent for
## (full text width when unwrapped, longest word when wrapped); if the rect is
## smaller than that, the renderer clips.
func _check_label_fit(root: Control) -> void:
	for l in _visible_labels(root):
		var need: Vector2 = l.get_combined_minimum_size()
		if need.x > l.size.x + 0.5:
			_fail("%s text needs %d px wide in a %d px rect: %s" % [l.name, int(need.x), int(l.size.x), l.text])
		if need.y > l.size.y + 0.5:
			_fail("%s text needs %d px tall in a %d px rect: %s" % [l.name, int(need.y), int(l.size.y), l.text])
		if l.get_line_count() > 1 and l.autowrap_mode == TextServer.AUTOWRAP_OFF:
			_fail("%s wraps to %d lines with autowrap off: %s" % [l.name, l.get_line_count(), l.text])


## Skill buttons draw a glyph as a child node, so the label must be pushed into
## a content rect that starts after the button's reserved glyph box. game.gd
## owns that box (skill_glyph_box / skill_content_margin_left are the single
## source of truth shared with the runtime), so the probe reads the SAME statics
## instead of re-declaring numbers that could drift.
func _check_skill_buttons(main: Node) -> void:
	var bar: Node = main.get_node_or_null("UI/Hud/SkillBar")
	if bar == null:
		_fail("SkillBar missing -- nothing to measure")
		return
	var game_script: Script = load("res://scripts/game.gd")
	if game_script == null or not game_script.has_method("skill_glyph_box"):
		_fail("game.gd exposes skill_glyph_box() -- nothing to measure against")
		return
	var glyph: Rect2 = game_script.call("skill_glyph_box")
	var margin: float = game_script.call("skill_content_margin_left")
	for c in bar.get_children():
		var b := c as Button
		if b == null:
			continue
		for state in ["normal", "hover", "pressed", "disabled"]:
			var sb := b.get_theme_stylebox(state) as StyleBoxFlat
			if sb == null:
				_fail("%s has no %s stylebox" % [b.name, state])
				continue
			if sb.content_margin_left + 0.01 < margin:
				_fail("%s %s content margin %.1f < glyph box right edge %.1f"
						% [b.name, state, sb.content_margin_left, glyph.end.x])
		var area := _content_area(b)
		var need := _wrapped_text_need(b)
		if need["width"] > area.size.x + 0.5:
			_fail("%s longest word %.0f px does not fit the label area %.0f px: %s"
					% [b.name, need["width"], area.size.x, b.text])
		if need["height"] > area.size.y + 0.5:
			_fail("%s text needs %.0f px in %.0f lines, area is %.0f px: %s"
					% [b.name, need["height"], need["lines"], area.size.y, b.text])
		var text_rect := Rect2(Vector2(area.position.x, 0), Vector2(area.size.x, b.size.y))
		if text_rect.intersects(glyph) and glyph.get_area() > 0.0:
			_fail("%s label area %s overlaps the glyph box %s" % [b.name, str(area), str(glyph)])


func _content_area(b: Button) -> Rect2:
	var sb := b.get_theme_stylebox("normal") as StyleBoxFlat
	if sb == null:
		return Rect2(Vector2.ZERO, b.size)
	return Rect2(Vector2(sb.content_margin_left, sb.content_margin_top),
			Vector2(b.size.x - sb.content_margin_left - sb.content_margin_right,
					b.size.y - sb.content_margin_top - sb.content_margin_bottom))


## Greedy word-wrap simulation with the button's real font: how much room the
## label needs, and how wide its widest unbreakable word is.
func _wrapped_text_need(b: Button) -> Dictionary:
	var f: Font = b.get_theme_font("font")
	var fs: int = b.get_theme_font_size("font_size")
	if f == null:
		return {"width": 0.0, "height": 0.0, "lines": 0}
	var area := _content_area(b)
	var lh := f.get_height(fs)
	var word_w := 0.0
	for w in b.text.split(" "):
		word_w = maxf(word_w, f.get_string_size(w, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
	if b.autowrap_mode == TextServer.AUTOWRAP_OFF:
		return {"width": f.get_string_size(b.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x,
				"height": float(lh), "lines": 1}
	var lines := 1
	var cur := ""
	for w in b.text.split(" "):
		var trial := (cur + " " + w) if cur != "" else w
		if f.get_string_size(trial, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > area.size.x + 0.5 \
				and cur != "":
			lines += 1
			cur = w
		else:
			cur = trial
	return {"width": word_w, "height": float(lh * lines), "lines": lines}
