## Reducción de nodos: el ajustador une tramos sin deformar la forma, las
## figuras se convierten con curvas exactas y el vectorizador simplifica.
extends GdUnitTestSuite

const CF = preload("res://script_gdscript/shapes/curve_fit.gd")
const EX = preload("res://script_gdscript/shapes/exact_curves.gd")

func arc(r: float, a0: float, a1: float, n: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in n + 1:
		var a := lerpf(a0, a1, float(i) / n)
		out.append(Vector2(cos(a), sin(a)) * r)
	return out

func radial_dev(c: Curve2D, r: float) -> float:
	c.bake_interval = 0.5
	var m := 0.0
	for q in c.get_baked_points():
		m = maxf(m, absf(q.length() - r))
	return m

func test_arcos_pocos_nodos_y_sin_deformar() -> void:
	for spec in [[PI * 0.5, 100.0, 2], [PI, 100.0, 3], [PI * 1.5, 200.0, 4]]:
		for tol in [1.0, 0.25]:
			var c := CF.fit(arc(spec[1], 0.0, spec[0], 240), tol)
			assert_int(c.point_count).is_less_equal(int(spec[2]) + (1 if tol < 0.5 else 0))
			assert_float(radial_dev(c, spec[1])).is_less_equal(tol)

func test_circulo_cerrado() -> void:
	var c := CF.fit_closed(arc(150.0, 0.0, TAU, 200), 0.3)
	assert_int(c.point_count).is_less_equal(6)

func test_esquinas_se_conservan() -> void:
	# una L: dos tramos rectos con esquina de 90°
	var pts := PackedVector2Array()
	for i in 51: pts.append(Vector2(i * 2, 0))
	for i in range(1, 51): pts.append(Vector2(100, i * 2))
	var c := CF.fit(pts, 0.5)
	assert_int(c.point_count).is_equal(3)
	assert_vector(c.get_point_position(1)).is_equal_approx(Vector2(100, 0), Vector2(0.5, 0.5))

func test_figuras_exactas() -> void:
	var circ := VectorCircle.new()
	circ.size = Vector2(200, 120)
	var d := EX.for_shape(circ)
	assert_int((d["curve"] as Curve2D).point_count).is_equal(4)
	assert_bool(d["closed"]).is_true()
	# la elipse exacta pasa por los extremos de los ejes
	var baked := (d["curve"] as Curve2D)
	assert_vector(baked.get_point_position(0)).is_equal_approx(Vector2(100, 0), Vector2(0.01, 0.01))
	circ.shape_mode = "arc"
	circ.start_angle_deg = 0
	circ.end_angle_deg = 270
	d = EX.for_shape(circ)
	assert_int((d["curve"] as Curve2D).point_count).is_equal(4)
	assert_bool(d["closed"]).is_false()
	circ.shape_mode = "pie"
	circ.end_angle_deg = 90
	d = EX.for_shape(circ)
	assert_int((d["curve"] as Curve2D).point_count).is_equal(3)
	circ.free()
	var r := VectorRectangle.new()
	r.size = Vector2(200, 100)
	r.corner_radius = 20.0
	d = EX.for_shape(r)
	assert_int((d["curve"] as Curve2D).point_count).is_equal(8)
	r.corner_radius = 50.0          # radio = mitad del lado: los arcos se tocan
	d = EX.for_shape(r)
	assert_int((d["curve"] as Curve2D).point_count).is_less_equal(6)
	r.corner_radius = 0.0
	d = EX.for_shape(r)
	assert_int((d["curve"] as Curve2D).point_count).is_equal(4)
	r.free()

func test_circulo_exacto_preciso() -> void:
	var circ := VectorCircle.new()
	circ.size = Vector2(300, 300)
	var c: Curve2D = EX.for_shape(circ)["curve"]
	var loop := c.duplicate() as Curve2D
	loop.add_point(c.get_point_position(0), c.get_point_in(0), Vector2.ZERO)
	assert_float(radial_dev(loop, 150.0)).is_less(0.1)
	circ.free()

func test_vectorizar_reduce_nodos_sin_deformar() -> void:
	if not ClassDB.class_exists("VectorizerJob"):
		return
	var cs: Node2D = load("res://scenes/canvas/canvas.tscn").instantiate()
	add_child(cs)
	get_tree().current_scene = cs
	auto_free(cs)
	await get_tree().process_frame
	var api = get_tree().root.get_node("PluginManager").api
	var img := Image.create(600, 400, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	for y in 400:
		for x in 600:
			if Vector2(x, y).distance_to(Vector2(150, 200)) < 110:
				img.set_pixel(x, y, Color(0.9, 0.2, 0.1))
			elif x > 330 and x < 560 and y > 250 and y < 370:
				img.set_pixel(x, y, Color(0.1, 0.7, 0.2))
	var sp = api.add_image(img, Vector2(300, 300))
	var VP = load("res://script_gdscript/ui/panels/effects/vectorize_panel.gd")
	var g = await api.vectorize(sp, "Logo / icono")
	assert_object(g).is_not_null()
	assert_int(VP.last_nodes_after).is_less(int(VP.last_nodes_before * 0.7))
	for p in g.get_children():
		var pts: PackedVector2Array = VectorPath.closed_points(p.curve)
		var a := 0.0
		for i in pts.size():
			a += pts[i].cross(pts[(i + 1) % pts.size()])
		a = absf(a) * 0.5
		if (p.fill_color as Color).r > 0.8:
			assert_float(a).is_equal_approx(PI * 110.0 * 110.0, PI * 110.0 * 110.0 * 0.01)
			assert_int(p.curve.point_count).is_less_equal(6)
		elif (p.fill_color as Color).g > 0.6:
			assert_float(a).is_equal_approx(229.0 * 119.0, 229.0 * 119.0 * 0.01)
