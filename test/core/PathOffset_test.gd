extends GdUnitTestSuite

## DESPLAZAR CONTORNOS Y PARALELAS (shapes/paths/path_offset.gd).

const X = preload("res://script_gdscript/shapes/paths/path_crossings.gd")
const O = preload("res://script_gdscript/shapes/paths/path_offset.gd")

func _area(rings: Array) -> float:
	var a := 0.0
	for r in rings:
		var t := 0.0
		for i in r.size():
			t += r[i].cross(r[(i + 1) % r.size()])
		a += t * 0.5      # los huecos restan
	return a

func _rect(w: float, h: float, at := Vector2.ZERO) -> PackedVector2Array:
	return PackedVector2Array([at, at + Vector2(w, 0), at + Vector2(w, h), at + Vector2(0, h)])

func _circle(r: float, c := Vector2.ZERO, n := 128) -> PackedVector2Array:
	var p := PackedVector2Array()
	for i in n:
		p.append(c + Vector2.from_angle(TAU * i / n) * r)
	return p

func test_rectangulo_con_las_tres_uniones() -> void:
	var r := _rect(200, 100)
	assert_float(_area(O.region([r], 10, 0))).is_equal_approx(220.0 * 120.0, 1.0)
	assert_float(_area(O.region([r], 10, 1))).is_equal_approx(220.0 * 120.0 - (4.0 - PI) * 100.0, 3.0)
	assert_float(_area(O.region([r], 10, 2))).is_equal_approx(220.0 * 120.0 - 200.0, 1.0)
	assert_float(_area(O.region([r], -10, 1))).is_equal_approx(180.0 * 80.0, 1.0)
	# da igual el sentido en que esté dibujado
	var inv := r.duplicate()
	inv.reverse()
	assert_float(_area(O.region([inv], 10, 0))).is_equal_approx(220.0 * 120.0, 1.0)

func test_limite_del_pico() -> void:
	# punta de 30°: el pico mide 1/sen(15°) = 3,86 veces la distancia
	var t := PackedVector2Array([Vector2(0, 0), Vector2(200, 0), Vector2(200, 200 * tan(deg_to_rad(30)))])
	var tip := func(m: float) -> float:
		var x := INF
		for p in O.region([t], 10, 0, m)[0]:
			x = minf(x, p.x)
		return x
	assert_float(tip.call(4.0)).is_equal_approx(-10.0 / tan(deg_to_rad(15)), 0.05)
	assert_float(tip.call(3.0)).is_greater(-11.0)

func test_circulo_dentro_y_fuera() -> void:
	for d in [15.0, -15.0, 200.0]:
		var g := O.curves([_circle(100, Vector2.ZERO, 480)], true, d, {"join": 0})
		assert_int(g["curves"].size()).is_equal(1)
		assert_int((g["curves"][0] as Curve2D).point_count).is_less_equal(8)
		var st := X.strand(X.nodes_of(g["curves"][0]), true)
		for p in st["pts"]:
			assert_float(absf((p as Vector2).length() - (100.0 + d))).is_less(0.25)

func test_zonas_que_desaparecen() -> void:
	assert_array(O.region([_rect(200, 100)], -50)).is_empty()
	assert_array(O.region([_rect(200, 100)], -500)).is_empty()
	assert_array(O.region([_circle(40)], -41)).is_empty()
	# brazos finos y una cabeza: solo queda la cabeza
	var t := PackedVector2Array([Vector2(0, 0), Vector2(1000, 0), Vector2(1000, 10), Vector2(520, 10), Vector2(520, 60), Vector2(460, 60), Vector2(460, 10), Vector2(0, 10)])
	var g := O.region([t], -8, 0)
	assert_int(g.size()).is_equal(1)
	assert_float(_area(g)).is_equal_approx(44.0 * 44.0, 8.0)
	# un reloj de arena se parte en dos
	var h := PackedVector2Array([Vector2(0, 0), Vector2(100, 0), Vector2(55, 50), Vector2(100, 100), Vector2(0, 100), Vector2(45, 50)])
	assert_int(O.region([h], -8).size()).is_equal(2)

func test_una_c_que_se_cierra_deja_un_hueco() -> void:
	var c := PackedVector2Array([Vector2(0, 0), Vector2(100, 0), Vector2(100, 40), Vector2(80, 40), Vector2(80, 20), Vector2(20, 20), Vector2(20, 80), Vector2(80, 80), Vector2(80, 50), Vector2(100, 50), Vector2(100, 100), Vector2(0, 100)])
	var g := O.region([c], 8, 0)
	assert_int(g.size()).is_equal(2)
	assert_float(_area(g)).is_equal_approx(116.0 * 116.0 - 44.0 * 44.0, 30.0)

func test_un_anillo_crece_por_fuera_y_por_dentro() -> void:
	var ring := [_circle(100), _circle(50)]
	assert_float(_area(O.region(ring, 10))).is_equal_approx(PI * (110.0 * 110.0 - 40.0 * 40.0), 60.0)
	assert_float(_area(O.region(ring, -10))).is_equal_approx(PI * (90.0 * 90.0 - 60.0 * 60.0), 60.0)
	assert_array(O.region(ring, -26)).is_empty()
	assert_int(O.region(ring, 60).size()).is_equal(1)      # el hueco se cierra

func test_linea_abierta_con_remates() -> void:
	var l := PackedVector2Array([Vector2(0, 0), Vector2(100, 0)])
	assert_float(_area(O.ribbon(l, 10, 1, 4, 1))).is_equal_approx(2000.0, 0.5)
	assert_float(_area(O.ribbon(l, 10, 1, 4, 2))).is_equal_approx(2400.0, 0.5)
	assert_float(_area(O.ribbon(l, 10, 1, 4, 0))).is_equal_approx(2000.0 + PI * 100.0, 3.0)

func test_paralela_a_un_lado() -> void:
	var l := PackedVector2Array([Vector2(0, 0), Vector2(100, 0), Vector2(100, 100)])
	var dentro := O.parallel(l, -10, 0)     # izquierda: el rincón de la L
	var fuera := O.parallel(l, 10, 0)
	assert_int(dentro.size()).is_equal(1)
	assert_int(dentro[0].size()).is_equal(3)
	assert_vector(dentro[0][1]).is_equal_approx(Vector2(90, 10), Vector2.ONE * 0.01)
	assert_vector(fuera[0][1]).is_equal_approx(Vector2(110, -10), Vector2.ONE * 0.01)

func test_paralela_de_una_curva_cerrada_sin_lazos() -> void:
	# una U estrecha: por dentro la paralela no cabe entera
	var u := PackedVector2Array()
	for i in 61:
		u.append(Vector2.from_angle(PI + PI * i / 60.0) * 20.0)
	u.insert(0, Vector2(-20, 100))
	u.append(Vector2(20, 100))
	for d in [30.0, -30.0, 15.0, -15.0]:
		var src := X.strand_of_points(u, false)
		for r in O.parallel(u, d):
			var st := X.strand_of_points(r, false)
			assert_array(X.find(st, st).filter(func(h): return h["kind"] == "cross")).is_empty()
			for i in 40:
				assert_float(X.closest(src, X.at(st, st["n"] * i / 39.9))["d"]).is_greater(absf(d) - 0.2)

func test_rapido() -> void:
	var t0 := Time.get_ticks_usec()
	for i in 20:
		O.region([_circle(300, Vector2.ZERO, 400)], 5.0 + i)
	var ms := (Time.get_ticks_usec() - t0) / 20000.0
	print("BENCH contorno de 400 puntos: %.2f ms" % ms)
	assert_float(ms).is_less(25.0)
