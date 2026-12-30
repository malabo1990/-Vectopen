extends GdUnitTestSuite

## MOTOR DE CRUCES (shapes/paths/path_crossings.gd): rectas y Bézier, varios
## cruces, roces, cruces propios, partir sin deformar y punto más cercano.

const X = preload("res://script_gdscript/shapes/paths/path_crossings.gd")
const K := 0.5522847498

func _line(a: Vector2, b: Vector2) -> Dictionary:
	return X.strand([[a, Vector2.ZERO, Vector2.ZERO], [b, Vector2.ZERO, Vector2.ZERO]], false)

func _circle(c: Vector2, r: float) -> Dictionary:
	var nodes: Array = []
	for i in 4:
		var d := Vector2.from_angle(PI * 0.5 * i)
		var t := d.orthogonal() * -1.0 * r * K
		nodes.append([c + d * r, -t, t])
	return X.strand(nodes, true)

func _cubic(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2) -> Dictionary:
	return X.strand([[p0, Vector2.ZERO, p1 - p0], [p3, p2 - p3, Vector2.ZERO]], false)

func _crosses(a: Dictionary, b: Dictionary) -> Array:
	return X.find(a, b).filter(func(h): return h["kind"] == "cross")

## Cada cruce tiene que estar en las DOS curvas.
func _exact(a: Dictionary, b: Dictionary, hits: Array) -> void:
	for h in hits:
		assert_float(X.at(a, h["s"]).distance_to(X.at(b, h["u"]))).is_less(0.005)

func test_recta_con_recta() -> void:
	var a := _line(Vector2(0, 50), Vector2(100, 50))
	var b := _line(Vector2(30, 0), Vector2(30, 100))
	var h := _crosses(a, b)
	assert_int(h.size()).is_equal(1)
	assert_float((h[0]["p"] as Vector2).distance_to(Vector2(30, 50))).is_less(0.001)
	assert_float(h[0]["s"]).is_equal_approx(0.3, 0.0001)
	assert_array(X.find(a, _line(Vector2(0, 60), Vector2(100, 60)))).is_empty()

func test_recta_con_circulo_da_dos_cruces() -> void:
	var c := _circle(Vector2(200, 200), 100)
	var l := _line(Vector2(50, 240), Vector2(350, 240))
	var h := _crosses(l, c)
	assert_int(h.size()).is_equal(2)
	_exact(l, c, h)
	var dx := sqrt(100.0 * 100.0 - 40.0 * 40.0)
	assert_float((h[0]["p"] as Vector2).x).is_equal_approx(200.0 - dx, 0.05)
	assert_float((h[1]["p"] as Vector2).x).is_equal_approx(200.0 + dx, 0.05)

func test_dos_circulos_y_curvas_con_muchos_cruces() -> void:
	var a := _circle(Vector2(200, 200), 100)
	var b := _circle(Vector2(300, 220), 90)
	var h := _crosses(a, b)
	assert_int(h.size()).is_equal(2)
	_exact(a, b, h)
	# dos cúbicas en S que se cruzan nueve veces (el máximo)
	var s1 := _cubic(Vector2(0, 0), Vector2(300, 110), Vector2(-200, 110), Vector2(100, 0))
	var s2 := _cubic(Vector2(0, 100), Vector2(110, -200), Vector2(-10, 300), Vector2(100, 0))
	var h2 := _crosses(s1, s2)
	_exact(s1, s2, h2)
	assert_int(h2.size()).is_equal(_brute(s1, s2))

## Cuenta de cruces a lo bruto, con las curvas muy finas.
func _brute(a: Dictionary, b: Dictionary) -> int:
	var n := 0
	var pa := PackedVector2Array()
	var pb := PackedVector2Array()
	for i in 1201:
		pa.append(X.at(a, minf(i / 1200.0, 0.999999)))
		pb.append(X.at(b, minf((i + 0.37) / 1201.0, 0.999999)))
	for i in 1200:
		for j in 1200:
			if absf(pa[i].x - pb[j].x) < 2.0 and Geometry2D.segment_intersects_segment(pa[i], pa[i + 1], pb[j], pb[j + 1]) != null:
				n += 1
	return n

func test_un_roce_no_es_un_cruce() -> void:
	var c := _circle(Vector2(200, 200), 100)
	for l in [_line(Vector2(50, 300), Vector2(350, 300)), _line(Vector2(300, 50), Vector2(300, 350)),
			_circle(Vector2(400, 200), 100)]:
		assert_array(_crosses(c, l)).is_empty()
		assert_array(_crosses(l, c)).is_empty()
	# una punta que toca la recta sin pasarla
	var v := X.strand([[Vector2(0, 0), Vector2.ZERO, Vector2.ZERO], [Vector2(50, 50), Vector2.ZERO, Vector2.ZERO], [Vector2(100, 0), Vector2.ZERO, Vector2.ZERO]], false)
	assert_array(_crosses(v, _line(Vector2(-20, 50), Vector2(150, 50)))).is_empty()
	# y una que sí pasa justo por el nodo
	assert_int(_crosses(v, _line(Vector2(50, 0), Vector2(50, 100))).size()).is_equal(1)

func test_acabar_justo_encima_es_un_final() -> void:
	var a := _line(Vector2(0, 50), Vector2(100, 50))
	var h := X.find(a, _line(Vector2(40, 0), Vector2(40, 50)))
	assert_int(h.size()).is_equal(1)
	assert_str(h[0]["kind"]).is_equal("end")

func test_cruce_propio() -> void:
	var loop := _cubic(Vector2(0, 0), Vector2(200, 150), Vector2(-100, 150), Vector2(100, 0))
	var h := _crosses(loop, loop)
	assert_int(h.size()).is_equal(2)      # el mismo punto, dos sitios
	assert_float(X.at(loop, h[0]["s"]).distance_to(X.at(loop, h[1]["s"]))).is_less(0.002)
	assert_array(_crosses(_circle(Vector2.ZERO, 50), _circle(Vector2.ZERO, 50))).is_empty()
	var ci := _circle(Vector2.ZERO, 50)
	assert_array(X.find(ci, ci)).is_empty()

func test_partir_no_deforma() -> void:
	var c := _circle(Vector2(200, 200), 100)
	var arc := X.strand(X.piece(c, 0.4, 2.7), false)
	for i in 41:
		assert_float(X.closest(c, X.at(arc, arc["n"] * i / 40.5))["d"]).is_less(0.002)
	# dando la vuelta por el inicio
	var rest := X.strand(X.piece(c, 2.7, 0.4), false)
	assert_float(X.length(arc) + X.length(rest)).is_equal_approx(X.length(c), 0.05)
	assert_float((rest["pts"][0] as Vector2).distance_to(X.at(c, 2.7))).is_less(0.002)
	# las rectas siguen sin tiradores
	var l := X.piece(_line(Vector2(0, 0), Vector2(100, 0)), 0.25, 0.75)
	assert_int(l.size()).is_equal(2)
	assert_vector(l[0][0]).is_equal_approx(Vector2(25, 0), Vector2.ONE * 0.001)
	assert_vector(l[1][0]).is_equal_approx(Vector2(75, 0), Vector2.ONE * 0.001)
	assert_bool(l[0][2] == Vector2.ZERO and l[1][1] == Vector2.ZERO).is_true()

func test_punto_mas_cercano() -> void:
	var c := _circle(Vector2(200, 200), 100)
	for a in 24:
		var d := Vector2.from_angle(TAU * a / 24.0 + 0.1)
		var r := X.closest(c, Vector2(200, 200) + d * 130.0)
		assert_float(r["d"]).is_equal_approx(30.0, 0.05)

func test_rapido_con_trazados_largos() -> void:
	# dos garabatos de 600 nodos
	var mk := func(seed_v: int) -> Dictionary:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_v
		var nodes: Array = []
		var p := Vector2(500, 500)
		for i in 600:
			var h := Vector2.from_angle(rng.randf() * TAU) * 12.0
			nodes.append([p, -h, h])
			p = (p + Vector2.from_angle(rng.randf() * TAU) * 40.0).clamp(Vector2.ZERO, Vector2(1000, 1000))
		return X.strand(nodes, false, 0.05)
	var a: Dictionary = mk.call(1)
	var b: Dictionary = mk.call(2)
	var t0 := Time.get_ticks_usec()
	var h := X.find(a, b)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	print("BENCH 600x600 nodos: %d cruces en %.1f ms (%d cuerdas)" % [h.size(), ms, a["pts"].size()])
	_exact(a, b, h.filter(func(x): return x["kind"] == "cross"))
	assert_float(ms).is_less(1500.0)
