extends SceneTree

var _ran := false

func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true
	_run_tests()
	quit(0)
	return true

func _run_tests() -> void:
	var Resp = load("res://script_gdscript/shapes/responsive_layout.gd")
	assert(Resp != null)
	assert(Resp.PRESETS.size() == 6, "Expected 6 responsive presets (A4, A3, Mobile, Tablet, Widescreen, Billboard)")

	var artboard := Node2D.new()
	root.add_child(artboard)

	# Header pinned left & right
	var header := VectorRectangle.new()
	header.name = "Header"
	header.position = Vector2(40, 24)
	header.size = Vector2(1120, 64)
	header.set_meta("font_size", 32.0)
	artboard.add_child(header)
	Resp.set_rule(header, {"pin_left": true, "pin_right": true, "min_font": 18.0, "max_font": 56.0})

	# Secondary decorative badge (hidden on mobile!)
	var badge := VectorRectangle.new()
	badge.name = "BadgeDecorativo"
	badge.position = Vector2(1050, 24)
	badge.size = Vector2(100, 40)
	artboard.add_child(badge)
	Resp.set_rule(badge, {"priority": "decorative", "hide_below_width": 520.0})

	# Hero image + text pair (side-by-side on Widescreen/Billboard, stacked on Mobile!)
	var hero_img := VectorRectangle.new()
	hero_img.name = "HeroImagen"
	hero_img.position = Vector2(40, 120)
	hero_img.size = Vector2(540, 360)
	artboard.add_child(hero_img)
	Resp.set_rule(hero_img, {"flow_group": "hero", "flow_order": 0, "role": "image"})

	var hero_txt := VectorRectangle.new()
	hero_txt.name = "HeroTexto"
	hero_txt.position = Vector2(620, 120)
	hero_txt.size = Vector2(540, 360)
	hero_txt.set_meta("font_size", 24.0)
	artboard.add_child(hero_txt)
	Resp.set_rule(hero_txt, {"flow_group": "hero", "flow_order": 1, "role": "text"})

	Resp.capture_base(artboard, Vector2(1200, 800))

	# 1. Adapt to Mobile (390x844): decorative hidden, hero stacked vertically, font scaled down!
	var r_mob: Dictionary = Resp.apply_preset(artboard, "mobile")
	assert(not badge.visible, "Decorative badge must be hidden on Mobile")
	assert(hero_txt.position.y > hero_img.position.y + 40.0, "Hero text should stack below image on Mobile")
	assert(absf(hero_txt.position.x - hero_img.position.x) < 1.0, "Hero items should share single column X on Mobile")
	assert(float(header.get_meta("font_size")) < 32.0 and float(header.get_meta("font_size")) >= 18.0, "Font should scale cleanly on Mobile")

	# 2. Adapt to Billboard (2400x800): badge visible again, hero side-by-side in landscape!
	var r_bill: Dictionary = Resp.apply_preset(artboard, "billboard")
	assert(badge.visible, "Badge must reappear on Billboard")
	assert(hero_txt.position.x > hero_img.position.x + 200.0, "Hero items should reflow side-by-side on Billboard")
	assert(absf(hero_txt.position.y - hero_img.position.y) < 1.0, "Hero items should share top Y on Billboard")
	assert(header.size.x > 2000.0, "Header pinned left+right should expand across Billboard width")

	# 3. Adapt to A4 & A3
	var r_a4: Dictionary = Resp.apply_preset(artboard, "a4")
	var r_a3: Dictionary = Resp.apply_preset(artboard, "a3")
	assert(r_a4["size"] == Vector2(595, 842) and r_a3["size"] == Vector2(842, 1191))

	print("FASE6_RESPONSIVE_LAYOUT_PASS: mobile(hidden=%d, stacked) + billboard(side-by-side) + A4/A3 OK" % int(r_mob["hidden"]))
