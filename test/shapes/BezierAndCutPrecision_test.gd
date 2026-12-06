extends GdUnitTestSuite

const PathCut = preload("res://script_gdscript/shapes/path_cut.gd")
const ExactCurves = preload("res://script_gdscript/shapes/exact_curves.gd")
const NodeSel = preload("res://script_gdscript/tools/NodeSelectionTool.gd")
const ShapeHandles = preload("res://script_gdscript/tools/move/shape_handles.gd")

func test_closing_segment_hit_and_hover_on_closed_bezier() -> void:
	var tool := NodeSel.new()
	var cv := Curve2D.new()
	cv.add_point(Vector2(0, 0))
	cv.add_point(Vector2(100, 0))
	cv.add_point(Vector2(100, 100))
	cv.add_point(Vector2(0, 100))
	# Punto medio del último segmento de cierre (nodo 3 -> nodo 0): (0, 50)
	var hit: Dictionary = tool._closest_segment_hit(cv, true, Vector2(1.5, 50.0))
	assert_bool(not hit.is_empty()).is_true()
	assert_int(int(hit["index"])).is_equal(3)
	assert_float(float(hit["dist"])).is_less(2.0)
	assert_float((hit["point"] as Vector2).distance_to(Vector2(0, 50))).is_less(1.0)
	# Si el trazado NO está cerrado, (0, 50) no puede caer en el segmento 3
	var hit_open: Dictionary = tool._closest_segment_hit(cv, false, Vector2(0.0, 50.0))
	assert_int(int(hit_open["index"])).is_not_equal(3)
	tool.free()

func test_path_cut_reduces_nodes_on_circle_and_rect() -> void:
	# Círculo denso de 128 puntos cortado por la mitad con Cuchillo
	var dense := PackedVector2Array()
	for i in 128:
		var a := i * TAU / 128.0
		dense.append(Vector2(cos(a) * 100.0, sin(a) * 100.0))
	var cv_circle := PathCut._simplify_to_curve(dense, true)
	assert_int(cv_circle.point_count).is_greater_equal(4)
	assert_int(cv_circle.point_count).is_less_equal(16)

	# Rectángulo con puntos redundantes en sus lados rectos → exactamente 4 nodos
	var rect_dense := PackedVector2Array()
	for i in 10: rect_dense.append(Vector2(i * 10.0, 0.0))
	for i in 10: rect_dense.append(Vector2(100.0, i * 10.0))
	for i in 10: rect_dense.append(Vector2(100.0 - i * 10.0, 100.0))
	for i in 10: rect_dense.append(Vector2(0.0, 100.0 - i * 10.0))
	var cv_rect := PathCut._simplify_to_curve(rect_dense, true)
	assert_int(cv_rect.point_count).is_equal(4)

func test_exact_curves_for_polygon_and_star_minimal_nodes() -> void:
	var poly: VectorPolygon = auto_free(VectorPolygon.new())
	poly.is_regular = true
	poly.sides = 8
	poly.radius = 80.0
	poly.corner_radius = 0.0
	var res_sharp := ExactCurves.for_shape(poly)
	assert_bool(not res_sharp.is_empty()).is_true()
	assert_int((res_sharp["curve"] as Curve2D).point_count).is_equal(8)

	poly.sides = 5
	poly.corner_radius = 12.0
	var res_round := ExactCurves.for_shape(poly)
	assert_int((res_round["curve"] as Curve2D).point_count).is_equal(10)

	var star: VectorStar = auto_free(VectorStar.new())
	star.size = Vector2(160, 160)
	star.points_count = 7
	star.corner_radius = 0.0
	var res_star := ExactCurves.for_shape(star)
	assert_int((res_star["curve"] as Curve2D).point_count).is_equal(14)

	star.points_count = 5
	star.corner_radius = 6.0
	var res_star_r := ExactCurves.for_shape(star)
	assert_int((res_star_r["curve"] as Curve2D).point_count).is_equal(20)

func test_shape_handles_parametric_polygon_and_star() -> void:
	var sh := ShapeHandles.new()
	var poly: VectorPolygon = auto_free(VectorPolygon.new())
	poly.is_regular = true
	poly.sides = 5
	poly.radius = 80.0
	sh.shape = poly
	var pts := sh.points()
	assert_bool(pts.has("corner") and pts.has("sides")).is_true()
	sh.begin("sides", pts["sides"])
	sh.update(pts["sides"] + Vector2(0, -42.0))
	assert_int(poly.sides).is_equal(8)
	sh.cancel()
	assert_int(poly.sides).is_equal(5)

	var star: VectorStar = auto_free(VectorStar.new())
	star.size = Vector2(160, 160)
	star.points_count = 5
	star.inner_radius_ratio = 0.4
	sh.shape = star
	var spts := sh.points()
	assert_bool(spts.has("inner") and spts.has("points") and spts.has("corner")).is_true()
	sh.begin("inner", spts["inner"])
	sh.update(spts["inner"] * 1.5)
	assert_float(star.inner_radius_ratio).is_greater(0.5)
	sh.cancel()

func test_scissors_and_knife_preserve_exact_bezier_curve() -> void:
	var vp: VectorPath = auto_free(VectorPath.new())
	var cv := Curve2D.new()
	cv.add_point(Vector2(0, 0), Vector2.ZERO, Vector2(30, -80))
	cv.add_point(Vector2(100, 0), Vector2(-30, -80), Vector2.ZERO)
	vp.curve = cv
	vp.closed = false
	# Punto exacto en t=0.5 del arco cúbico: (50, -60)
	var orig_t25 := PathCut._bez(PathCut._seg_ctrl(cv, 0), 0.25)
	var pcs := PathCut.scissor_pieces(vp, Vector2(50, -60), 6.0)
	assert_int(pcs.size()).is_equal(2)
	assert_bool(pcs[0][0] is Curve2D and pcs[1][0] is Curve2D).is_true()
	var cv_a: Curve2D = pcs[0][0]
	var cv_b: Curve2D = pcs[1][0]
	assert_int(cv_a.point_count).is_equal(2)
	assert_int(cv_b.point_count).is_equal(2)
	# Los tiradores siguen siendo curvos (NO se volvió recta)
	assert_float(cv_a.get_point_out(0).length()).is_greater(10.0)
	assert_float(cv_b.get_point_in(1).length()).is_greater(10.0)
	# El punto medio de la pieza A coincide exactamente con t=0.25 de la curva original
	var a_mid := PathCut._bez(PathCut._seg_ctrl(cv_a, 0), 0.5)
	assert_float(a_mid.distance_to(orig_t25)).is_less(0.2)

	# Cuchillo cortando el mismo arco Bézier abierto en x=50
	var kpcs := PathCut.knife_pieces(vp, PackedVector2Array([Vector2(50, -100), Vector2(50, 20)]))
	assert_int(kpcs.size()).is_equal(2)
	assert_bool(kpcs[0][0] is Curve2D).is_true()
	var kcv_a: Curve2D = kpcs[0][0]
	assert_int(kcv_a.point_count).is_equal(2)
	assert_float(kcv_a.get_point_out(0).length()).is_greater(10.0)

func test_knife_and_scissors_support_brush_line2d() -> void:
	var brush: Line2D = auto_free(Line2D.new())
	brush.points = PackedVector2Array([Vector2(0, 0), Vector2(50, 0), Vector2(100, 0)])
	brush.width = 14.0
	brush.default_color = Color(0.2, 0.4, 0.8, 1.0)
	brush.set_meta("brush_style", "marker")
	var wc := Curve.new()
	wc.add_point(Vector2(0.0, 0.3))
	wc.add_point(Vector2(1.0, 1.0))
	brush.width_curve = wc

	assert_bool(PathCut.editable(brush)).is_true()
	# Tijeras sobre Brush
	var spcs := PathCut.scissor_pieces(brush, Vector2(50, 0), 6.0)
	assert_int(spcs.size()).is_equal(2)
	var piece_a: Node2D = auto_free(PathCut.make_piece(brush, spcs[0][0], false))
	assert_bool(piece_a is Line2D).is_true()
	var la := piece_a as Line2D
	assert_float(la.width).is_equal(14.0)
	assert_str(String(la.get_meta("brush_style", ""))).is_equal("marker")
	assert_bool(la.width_curve != null).is_true()

	# Cuchillo sobre Brush
	var kpcs := PathCut.knife_pieces(brush, PackedVector2Array([Vector2(50, -30), Vector2(50, 30)]))
	assert_int(kpcs.size()).is_equal(2)
	var kpiece: Node2D = auto_free(PathCut.make_piece(brush, kpcs[0][0], false))
	assert_bool(kpiece is Line2D).is_true()

func test_vectorforge_star_bulge_twist_alt_and_exact_curve() -> void:
	var st: VectorStar = auto_free(VectorStar.new())
	st.size = Vector2(180, 180)
	st.points_count = 8
	st.inner_radius_ratio = 0.42
	st.corner_radius = 12.0
	st.inner_corner_radius = 6.0
	st.bulge = 35.0
	st.bulge_skew = 15.0
	st.twist = 18.0
	st.alt_radius = 30.0
	var verts: PackedVector2Array = st.get_effect_points()
	assert_int(verts.size()).is_greater(40)
	var exact: Dictionary = ExactCurves.for_shape(st)
	assert_bool(exact.has("curve")).is_true()
	var cv: Curve2D = exact["curve"]
	# 8 puntas + 8 valles, cada uno redondeado = 32 nodos cúbicos exactos (ni 500 ni 0)
	assert_int(cv.point_count).is_equal(32)
	assert_float(cv.get_point_out(0).length()).is_greater(0.5)

func test_circleforge_lame_squircle_wave_taper_and_rounded_pie() -> void:
	var ci: VectorCircle = auto_free(VectorCircle.new())
	ci.size = Vector2(200, 200)
	# Squircle iOS (n = 4): en 45° el punto está más cerca de la esquina que un círculo (0.8409 vs 0.7071)
	ci.lame_exp = 4.0
	var p45: Vector2 = ci.eval_point(-PI * 0.25, ci.size * 0.5)
	assert_float(p45.x).is_greater(82.0)
	assert_float(p45.x).is_less(86.0)
	# Astroide (n = 0.5): en 45° está en ~0.25 * R = 25 px
	ci.lame_exp = 0.5
	var p_ast: Vector2 = ci.eval_point(-PI * 0.25, ci.size * 0.5)
	assert_float(p_ast.x).is_greater(22.0)
	assert_float(p_ast.x).is_less(28.0)
	# Onda armónica + conicidad + sector redondeado
	ci.lame_exp = 2.0
	ci.wave_freq = 8
	ci.wave_amp = 10.0
	ci.taper_y = 20.0
	var verts_wave: PackedVector2Array = ci.get_effect_points()
	assert_int(verts_wave.size()).is_greater_equal(128)
	ci.shape_mode = "pie"
	ci.start_angle_deg = 20.0
	ci.end_angle_deg = 290.0
	ci.corner_round = 40.0
	var verts_pie: PackedVector2Array = ci.get_effect_points()
	assert_int(verts_pie.size()).is_greater(20)
