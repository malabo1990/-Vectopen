extends GdUnitTestSuite

## SUAVIZAR (shapes/paths/path_smooth.gd): quita el temblor, deja pocos nodos,
## no encoge la forma y respeta extremos y esquinas de verdad.

const X = preload("res://script_gdscript/shapes/paths/path_crossings.gd")
const M = preload("res://script_gdscript/shapes/paths/path_smooth.gd")
const S = preload("res://script_gdscript/shapes/paths/path_simplify.gd")

var _rng := RandomNumberGenerator.new()

func before_test() -> void:
	_rng.seed = 7

func _curve(pts: PackedVector2Array) -> Curve2D:
	var c := Curve2D.new()
	for p in pts:
		c.add_point(p)
	return c

func _shake(p: Vector2, a: float) -> Vector2:
	return p + Vector2(_rng.randf_range(-a, a), _rng.randf_range(-a, a))

func _wave(n: int, noise: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in n:
		var x := 500.0 * i / (n - 1)
		var p := Vector2(x, 90.0 * sin(x * TAU / 330.0))
		out.append(p if i == 0 or i == n - 1 else _shake(p, noise))
	return out

## Suma de giros (grados): el temblor la dispara.
func _wobble(c: Curve2D, closed: bool) -> float:
	var pts: PackedVector2Array = X.strand(X.nodes_of(c), closed, 0.02)["pts"]
	var t := 0.0
	for i in range(1, pts.size() - 1):
		t += absf((pts[i] - pts[i - 1]).angle_to(pts[i + 1] - pts[i]))
	return rad_to_deg(t)

## Mayor distancia de la curva a la línea limpia `ref`.
func _off(c: Curve2D, closed: bool, ref: PackedVector2Array) -> float:
	return S._far(X.strand(X.nodes_of(c), closed, 0.05)["pts"], ref)

func test_linea_temblorosa_queda_lisa_y_con_pocos_nodos() -> void:
	var c := _curve(_wave(200, 3.0))
	var r := M.smooth(c, false, 50.0)
	var s: Curve2D = r["curve"]
	assert_int(r["before"]).is_equal(200)
	assert_int(r["after"]).is_less_equal(9)
	var clean := _wobble(_curve(_wave(400, 0.0)), false)
	assert_float(_wobble(s, false)).is_less(clean * 1.25)
	assert_float(_off(s, false, _wave(400, 0.0))).is_less(3.0)
	assert_vector(s.get_point_position(0)).is_equal_approx(c.get_point_position(0), Vector2.ONE * 0.01)
	assert_vector(s.get_point_position(s.point_count - 1)).is_equal_approx(c.get_point_position(199), Vector2.ONE * 0.01)
	print("BENCH línea temblorosa: 200 → %d nodos, giro %d → %d (limpia %d), a %.2f px de la limpia" % [r["after"], _wobble(c, false), _wobble(s, false), clean, _off(s, false, _wave(400, 0.0))])

func test_mas_suavizado_menos_ondas() -> void:
	var c := _curve(_wave(200, 4.0))
	var last := _wobble(c, false)
	for a in [20.0, 45.0, 80.0]:
		var w := _wobble(M.smooth(c, false, a)["curve"], false)
		assert_float(w).is_less(last * 1.03)
		last = w

func test_los_nodos_quedan_suaves() -> void:
	var s: Curve2D = M.smooth(_curve(_wave(200, 3.0)), false, 50.0)["curve"]
	for i in range(1, s.point_count - 1):
		assert_float(absf(rad_to_deg((-s.get_point_in(i)).angle_to(s.get_point_out(i))))).is_less(2.0)

func test_circulo_no_encoge() -> void:
	var pts := PackedVector2Array()
	for i in 240:
		pts.append(_shake(Vector2.from_angle(TAU * i / 240) * 150.0, 2.0))
	var r := M.smooth(_curve(pts), true, 50.0)
	print("BENCH círculo: 240 → ", r["after"])
	assert_int(r["after"]).is_less_equal(10)
	var ring: PackedVector2Array = X.strand(X.nodes_of(r["curve"]), true, 0.05)["pts"]
	var mean := 0.0
	for p in ring:
		mean += p.length() / ring.size()
		assert_float(absf(p.length() - 150.0)).is_less(2.5)
	assert_float(absf(mean - 150.0)).is_less(0.8)

func test_esquinas_a_mano_se_quedan() -> void:
	var v := [Vector2(0, 0), Vector2(300, 0), Vector2(300, 220), Vector2(0, 220)]
	var pts := PackedVector2Array()
	for k in 4:
		for j in 50:
			var p := (v[k] as Vector2).lerp(v[(k + 1) % 4], j / 50.0)
			pts.append(p if j == 0 else _shake(p, 1.5))
	var r := M.smooth(_curve(pts), true, 50.0)
	var ring: PackedVector2Array = X.strand(X.nodes_of(r["curve"]), true, 0.05)["pts"]
	for q in v:
		var best := INF
		for i in ring.size():
			best = minf(best, Geometry2D.get_closest_point_to_segment(q, ring[i], ring[(i + 1) % ring.size()]).distance_to(q))
		assert_float(best).override_failure_message("esquina %s a %.2f px" % [q, best]).is_less(2.5)
	print("BENCH marco a mano: 200 → ", r["after"])
	assert_int(r["after"]).is_less_equal(12)
	# sin protegerlas, se redondean
	var soft: Curve2D = M.smooth(_curve(pts), true, 80.0, {"keep_corners": false})["curve"]
	assert_float(S._far(PackedVector2Array([Vector2(0, 0)]), X.strand(X.nodes_of(soft), true, 0.05)["pts"])).is_greater(3.0)

func test_lo_que_ya_es_limpio_no_cambia() -> void:
	var rect := _curve(PackedVector2Array([Vector2(0, 0), Vector2(200, 0), Vector2(200, 100), Vector2(0, 100)]))
	assert_object(M.smooth(rect, true, 50.0)["curve"]).is_same(rect)
	var star := PackedVector2Array()
	for i in 10:
		star.append(Vector2.from_angle(TAU * i / 10) * (100.0 if i % 2 == 0 else 45.0))
	var sc := _curve(star)
	assert_object(M.smooth(sc, true, 80.0)["curve"]).is_same(sc)
	var circle := Curve2D.new()
	for i in 4:
		var d := Vector2.from_angle(PI * 0.5 * i) * 100.0
		var t := d.rotated(PI * 0.5) * 0.5522847
		circle.add_point(d, -t, t)
	assert_object(M.smooth(circle, true, 50.0)["curve"]).is_same(circle)
	assert_object(M.smooth(circle, true, 0.0)["curve"]).is_same(circle)

func test_puntos_de_pincel() -> void:
	var pts := _wave(180, 2.5)
	var r := M.smooth_points(pts, false, 50.0)
	assert_object(r["curve"]).is_not_null()
	assert_int(r["after"]).is_less_equal(9)
	assert_object(M.smooth_points(PackedVector2Array([Vector2.ZERO, Vector2(10, 0)]), false, 50.0)["curve"]).is_null()

func test_formas_dificiles_no_rompen() -> void:
	for pts in [PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]), PackedVector2Array([Vector2.ZERO, Vector2(5, 0), Vector2.ZERO]),
			PackedVector2Array([Vector2(1e5, 1e5), Vector2(1e5 + 0.01, 1e5), Vector2(1e5, 1e5 + 0.01)])]:
		for closed in [false, true]:
			var c: Curve2D = M.smooth(_curve(pts), closed, 60.0)["curve"]
			for i in c.point_count:
				assert_bool(c.get_point_position(i).is_finite() and c.get_point_in(i).is_finite() and c.get_point_out(i).is_finite()).is_true()

func test_rapido_con_miles_de_nodos() -> void:
	var c := _curve(_wave(4000, 3.0))
	var t0 := Time.get_ticks_usec()
	var r := M.smooth(c, false, 50.0)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	print("BENCH suavizar 4000 nodos → %d en %.0f ms" % [r["after"], ms])
	assert_int(r["after"]).is_less(20)
	assert_float(ms).is_less(600.0)

## Dibujos a pulso ya ajustados por el pincel: las curvas no se toman por
## esquinas, y las esquinas de un cuadro sí se encuentran.
func test_curvas_a_pulso_no_son_esquinas() -> void:
	var kinks := 0
	for sd in 8:
		_rng.seed = sd
		var w := PackedVector2Array()
		for i in 60:
			w.append(_shake(Vector2(i * 8.0, sin(i * 8.0 * 0.018) * 80.0), 5.0))
		var s: Curve2D = M.smooth_points(w, false, 50.0)["curve"]
		for i in range(1, s.point_count - 1):
			if absf((-s.get_point_in(i)).angle_to(s.get_point_out(i))) > 0.1:
				kinks += 1
	assert_int(kinks).is_less_equal(1)

func test_varias_partes_y_trazo_cerrado() -> void:
	var G = load("res://script_gdscript/shapes/paths/path_geometry.gd")
	var vp: VectorPath = auto_free(VectorPath.new())
	vp.curve = _curve(_wave(120, 3.0))
	var subs: Array[Curve2D] = [_curve(_wave(90, 3.0)), _curve(PackedVector2Array([Vector2.ZERO, Vector2(50, 0)]))]
	vp.subpaths = subs
	var r: Dictionary = G.smoothed(vp, 50.0)
	assert_int((r["curves"] as Array).size()).is_equal(3)
	assert_bool(r["changed"]).is_true()
	assert_int(r["curves"][2].point_count).is_equal(2)
	var l: Line2D = auto_free(Line2D.new())
	l.closed = true
	var pts := PackedVector2Array()
	for i in 90:
		pts.append(_shake(Vector2.from_angle(TAU * i / 90) * 120.0, 3.0))
	l.points = pts
	var b: PackedVector2Array = G.brush_points(l, G.smoothed(l, 50.0)["curves"][0])
	assert_float(b[0].distance_to(b[b.size() - 1])).is_less(20.0)   # no repite el primero
	assert_bool(b[0].is_equal_approx(b[b.size() - 1])).is_false()
	for p in b:
		assert_float(absf(p.length() - 120.0)).is_less(4.0)
