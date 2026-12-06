extends GdUnitTestSuite

const CornerRound = preload("res://script_gdscript/shapes/corner_round.gd")
const ShapeHandles = preload("res://script_gdscript/tools/move/shape_handles.gd")
const NodeSel = preload("res://script_gdscript/tools/NodeSelectionTool.gd")

func test_corner_round_heart_no_vertex_explosion() -> void:
	var heart := PanelPolygon.custom_points("heart")
	var radii := PackedFloat32Array([12.0])
	var t0 := Time.get_ticks_usec()
	var out := PackedVector2Array()
	for _i in 100:
		out = CornerRound.round(heart, radii, 0.45)
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0
	assert_int(out.size()).is_less_equal(160)
	assert_float(ms).is_less(30.0)

func test_shape_handles_drag_budget_500_frames() -> void:
	var sh := ShapeHandles.new()
	var star: VectorStar = auto_free(VectorStar.new())
	star.size = Vector2(200, 200)
	star.points_count = 12
	sh.shape = star
	var pts := sh.points()
	sh.begin("inner", pts["inner"])
	var t0 := Time.get_ticks_usec()
	for i in 500:
		sh.update(Vector2(20.0 + float(i % 70), 30.0))
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0
	sh.cancel()
	# 500 frames de arrastre en < 80 ms (< 0.16 ms/frame)
	assert_float(ms).is_less(80.0)

func test_node_selection_aabb_reject_100_segments() -> void:
	var tool := NodeSel.new()
	var cv := Curve2D.new()
	for i in 100:
		var x := float(i) * 40.0
		cv.add_point(Vector2(x, 0.0), Vector2(-10, 0), Vector2(10, 0))
	var t0 := Time.get_ticks_usec()
	for i in 200:
		var mx := float((i * 19) % 4000)
		tool._closest_segment_hit(cv, true, Vector2(mx, 3.0), 12.0)
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0
	tool.free()
	# 200 movimientos sobre 100 segmentos en < 40 ms (< 0.2 ms/movimiento)
	assert_float(ms).is_less(40.0)

func test_star_bulge_and_circle_lame_drag_budget_500_frames() -> void:
	var sh := ShapeHandles.new()
	var star: VectorStar = auto_free(VectorStar.new())
	star.size = Vector2(200, 200)
	star.points_count = 8
	star.corner_radius = 12.0
	star.inner_corner_radius = 8.0
	sh.shape = star
	var spts := sh.points()
	assert_bool(spts.has("bulge")).is_true()
	sh.begin("bulge", spts["bulge"])
	var t0 := Time.get_ticks_usec()
	for i in 500:
		sh.update(Vector2(20.0 + float(i % 60), -40.0 + float(i % 30)))
	var ms_star := float(Time.get_ticks_usec() - t0) / 1000.0
	sh.cancel()
	assert_float(ms_star).is_less(80.0)

	var ci: VectorCircle = auto_free(VectorCircle.new())
	ci.size = Vector2(200, 200)
	ci.wave_freq = 8
	ci.wave_amp = 6.0
	sh.shape = ci
	var cpts := sh.points()
	assert_bool(cpts.has("lame")).is_true()
	sh.begin("lame", cpts["lame"])
	var t1 := Time.get_ticks_usec()
	for i in 500:
		sh.update(Vector2(50.0 + float(i % 45), -50.0 - float(i % 45)))
	var ms_circle := float(Time.get_ticks_usec() - t1) / 1000.0
	sh.cancel()
	assert_float(ms_circle).is_less(80.0)

func test_gradient_texture_reuse_and_drag_budget_500_frames() -> void:
	var shape: VectorRectangle = auto_free(VectorRectangle.new())
	shape.size = Vector2(200, 200)
	var g := Gradient.new()
	g.set_color(0, Color.RED)
	g.set_color(1, Color.BLUE)
	shape.fill_gradient_type = 1 # Radial: ahora usa GradientTexture2D nativo
	shape.fill_gradient = g
	var tex1: Texture2D = shape._ensure_grad_tex()
	assert_bool(tex1 is GradientTexture2D).is_true()

	var t0 := Time.get_ticks_usec()
	for i in 500:
		g.set_offset(0, float(i % 80) * 0.01)
		shape.fill_gradient = g
		var tex_now: Texture2D = shape._ensure_grad_tex()
		assert_bool(tex_now == tex1).is_true()
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0
	# 500 actualizaciones de degradado reutilizando textura GPU en < 30 ms (< 0.06 ms/frame)
	assert_float(ms).is_less(30.0)
