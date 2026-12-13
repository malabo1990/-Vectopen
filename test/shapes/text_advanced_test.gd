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
	var TextInShape = load("res://script_gdscript/text/text_in_shape.gd")
	var TextOnPath = load("res://script_gdscript/text/text_on_path.gd")
	var EnvelopeWarp = load("res://script_gdscript/shapes/envelope_warp.gd")
	var EnvelopeHandles = load("res://script_gdscript/tools/move/envelope_handles.gd")
	assert(TextInShape != null and TextOnPath != null and EnvelopeWarp != null and EnvelopeHandles != null)

	var layer := Node2D.new()
	root.add_child(layer)

	# 1. Text inside a Star / Concave Polygon
	var poly := PackedVector2Array([
		Vector2(100, 0), Vector2(130, 70), Vector2(200, 70),
		Vector2(145, 115), Vector2(165, 190), Vector2(100, 145),
		Vector2(35, 190), Vector2(55, 115), Vector2(0, 70), Vector2(70, 70)
	])
	var spans: Array = TextInShape.horizontal_spans(poly, 100.0, 4.0)
	assert(spans.size() >= 1, "Star should have valid horizontal spans at y=100")
	var lines: Array = TextInShape.layout_text(poly, {
		"text": "Vectopen fluye texto automaticamente dentro de cualquier poligono o estrella.",
		"font_size": 14,
		"padding": 6.0,
		"align": "center",
	})
	assert(lines.size() >= 2, "Expected multiple wrapped lines inside star, got %d" % lines.size())

	var shape := VectorPolygon.new()
	shape.is_regular = false
	shape.vertices = poly
	layer.add_child(shape)
	TextInShape.attach(shape, "Texto dentro de un poligono en vivo", {"font_size": 14, "padding": 6.0})
	assert(TextInShape.is_area_text(shape), "shape should be area text")
	var rnd := shape.get_node_or_null(TextInShape.RENDER_NAME)
	assert(rnd != null and rnd.has_meta(&"_vectopen_internal"), "render child must be internal")

	# 2. Universal Text on Path (VectorPath curve)
	var vp := VectorPath.new()
	var c := Curve2D.new()
	c.add_point(Vector2(0, 100), Vector2.ZERO, Vector2(80, -80))
	c.add_point(Vector2(240, 100), Vector2(-80, -80), Vector2.ZERO)
	vp.curve = c
	vp.closed = false
	layer.add_child(vp)
	TextOnPath.attach(vp, "VECTOPEN PATH", {"font_size": 20, "align": "center"})
	assert(TextOnPath.is_path_text(vp), "vp should be path text")
	var glyphs: Array = TextOnPath.layout_glyphs(TextOnPath.path_points(vp), TextOnPath.params(vp))
	assert(glyphs.size() == 13, "Expected 13 glyphs along curve, got %d" % glyphs.size())
	# Verify glyphs rotate along the arch (first glyph tilts up, last tilts down)
	assert(float(glyphs[0]["angle"]) < 0.0 and float(glyphs[glyphs.size() - 1]["angle"]) > 0.0, "Glyph angles should follow curve tangent")

	# 3. Envelope Warp presets + on-canvas handles
	var rect := VectorRectangle.new()
	rect.position = Vector2(50, 50)
	rect.size = Vector2(200, 80)
	layer.add_child(rect)
	var grid: Dictionary = EnvelopeWarp.attach(rect, "flag", 0.5)
	assert(EnvelopeWarp.is_enveloped(rect), "rect should have envelope_warp")
	var warped: PackedVector2Array = EnvelopeWarp.deform_points(
		PackedVector2Array([Vector2(0, 0), Vector2(100, 0), Vector2(200, 0)]),
		Rect2(0, 0, 200, 80), grid
	)
	assert(warped.size() == 3, "warped should preserve point count")
	var eh = EnvelopeHandles.new()
	eh.host = EnvelopeHandles.target([rect])
	assert(eh.host == rect, "EnvelopeHandles.target should return rect")
	var wpts: Array = EnvelopeHandles.world_points(rect)
	assert(wpts.size() == 12, "4x3 flag grid should have 12 control points")
	assert(eh.hit(wpts[5], 1.0) == 5, "hit interior control point should return 5")
	eh.begin(5)
	eh.update(wpts[5] + Vector2(0, -30))
	eh.finish()
	assert(String((rect.get_meta(EnvelopeWarp.META) as Dictionary)["preset"]) == "custom", "Dragging control point should switch preset to custom")

	print("FASE2_TEXT_ADVANCED_PASS: TextInShape(%d lines) + TextOnPath(%d glyphs) + EnvelopeWarp(%d pts) OK" % [lines.size(), glyphs.size(), wpts.size()])
