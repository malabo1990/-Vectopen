extends GdUnitTestSuite

## MAPA DE ZONAS del Relleno inteligente (shapes/fill/region_map.gd y
## region_gaps.gd): cruces, islas, puntas sueltas, líneas repetidas, huecos y
## contornos exactos.

const X = preload("res://script_gdscript/shapes/paths/path_crossings.gd")
const M = preload("res://script_gdscript/shapes/fill/region_map.gd")

func _line(pts: Array, closed := false, half := 0.0) -> Dictionary:
	var st := X.strand(pts.map(func(p: Vector2) -> Array: return [p, Vector2.ZERO, Vector2.ZERO]), closed)
	st["half"] = half
	return st

func _circle(c: Vector2, r: float) -> Dictionary:
	var k := r * 0.5522847
	return X.strand([[c + Vector2(r, 0), Vector2(0, -k), Vector2(0, k)], [c + Vector2(0, r), Vector2(k, 0), Vector2(-k, 0)],
		[c + Vector2(-r, 0), Vector2(0, k), Vector2(0, -k)], [c + Vector2(0, -r), Vector2(-k, 0), Vector2(k, 0)]], true)

func _areas(map: Dictionary) -> Array:
	return M.visible_faces(map).map(func(i: int) -> int: return roundi(map["faces"][i]["area"]))

func _exact(list: Array) -> Dictionary:
	return M.build(list, {"mode": "exact"})

func test_crossing_lines_make_one_square() -> void:
	# una almohadilla: solo el cuadro del centro está cerrado
	var map := _exact([_line([Vector2(0, 30), Vector2(100, 30)]), _line([Vector2(0, 70), Vector2(100, 70)]),
		_line([Vector2(30, 0), Vector2(30, 100)]), _line([Vector2(70, 0), Vector2(70, 100)])])
	assert_array(_areas(map)).is_equal([1600])
	var c: Curve2D = M.curves(map, 0)[0]
	assert_int(c.point_count).is_equal(4)
	assert_int(M.face_at(map, Vector2(50, 50))).is_equal(0)
	assert_int(M.face_at(map, Vector2(10, 50))).is_equal(-1)

func test_two_circles_make_three_regions() -> void:
	var map := _exact([_circle(Vector2(100, 100), 60), _circle(Vector2(160, 100), 60)])
	var a := _areas(map)
	assert_int(a.size()).is_equal(3)
	# lente: 2r²·acos(d/2r) − d/2·√(4r²−d²) = 4 421,9
	assert_float(float(a[0])).is_equal_approx(4422.0, 12.0)
	assert_float(float(a[1] + a[0])).is_equal_approx(PI * 3600.0, 14.0)
	# el contorno son arcos exactos con pocos nodos, no polilíneas
	for i in 3:
		assert_int((M.curves(map, i)[0] as Curve2D).point_count).is_less_equal(6)

## Una línea que cruza y sobresale no tiene ningún hueco que saltar.
func test_ends_that_stick_out_are_not_gaps() -> void:
	for past in [6.0, 14.0, 25.0, 38.0]:
		var map := M.build([_circle(Vector2(200, 200), 100), _line([Vector2(200, 100 - past), Vector2(200, 300 + past)]),
			_line([Vector2(0, 0), Vector2(400, 0), Vector2(400, 400), Vector2(0, 400)], true)], {"mode": "auto"})
		assert_int(map["links"].size()).is_equal(0)
		assert_int(M.visible_faces(map).size()).is_equal(3)
	# dos líneas que se cruzan en la esquina y siguen un poco
	var map := M.build([_line([Vector2(100, 80), Vector2(100, 300)]), _line([Vector2(80, 100), Vector2(300, 100)]), _line([Vector2(300, 100), Vector2(100, 300)])], {"mode": "large"})
	assert_int(map["links"].size()).is_equal(0)
	assert_int(M.visible_faces(map).size()).is_equal(1)

func test_star_of_five_lines() -> void:
	var p: Array = range(5).map(func(i: int) -> Vector2: return Vector2(100, 100) + Vector2.UP.rotated(TAU * i / 5.0) * 80.0)
	var ls: Array = range(5).map(func(i: int) -> Dictionary: return _line([p[i], p[(i + 2) % 5]]))
	assert_int(_areas(_exact(ls)).size()).is_equal(6)            # pentágono y cinco puntas
	assert_int(_areas(_exact([_line([p[0], p[2], p[4], p[1], p[3]], true)])).size()).is_equal(6)   # de un solo trazo

func test_many_lines_through_one_point() -> void:
	var ls: Array = [_line([Vector2(0, 0), Vector2(200, 0), Vector2(200, 200), Vector2(0, 200)], true)]
	for i in 6:
		var d := Vector2.from_angle(PI * i / 6.0 + 0.1) * 200.0
		ls.append(_line([Vector2(100, 100) - d, Vector2(100, 100) + d]))
	var a := _areas(_exact(ls))
	assert_int(a.size()).is_equal(12)
	assert_float(float(a.reduce(func(x, y): return x + y))).is_equal_approx(40000.0, 12.0)

func test_island_is_a_hole() -> void:
	var map := _exact([_line([Vector2(0, 0), Vector2(100, 0), Vector2(100, 100), Vector2(0, 100)], true),
		_line([Vector2(40, 40), Vector2(60, 40), Vector2(60, 60), Vector2(40, 60)], true)])
	assert_array(_areas(map)).is_equal([400, 9600])
	var big := M.face_at(map, Vector2(10, 10))
	assert_int(M.curves(map, big).size()).is_equal(2)
	assert_int(M.face_at(map, Vector2(50, 50))).is_not_equal(big)

func test_island_of_two_shapes_and_nested_island() -> void:
	var map := _exact([_line([Vector2(0, 0), Vector2(300, 0), Vector2(300, 300), Vector2(0, 300)], true),
		_circle(Vector2(120, 150), 50), _circle(Vector2(170, 150), 50), _circle(Vector2(92, 150), 10)])
	assert_int(_areas(map).size()).is_equal(5)
	var out := M.face_at(map, Vector2(10, 10))
	assert_int(M.curves(map, out).size()).is_equal(2)      # el borde de los dos círculos juntos
	var left := M.face_at(map, Vector2(74, 150))
	assert_int(M.curves(map, left).size()).is_equal(2)     # con el círculo pequeño quitado
	assert_float(map["faces"][M.face_at(map, Vector2(92, 150))]["area"]).is_equal_approx(PI * 100.0, 1.0)

func test_loose_line_does_not_split() -> void:
	var box := _line([Vector2(0, 0), Vector2(100, 0), Vector2(100, 100), Vector2(0, 100)], true)
	# una punta que entra y otra que queda dentro sin tocar nada
	var map := _exact([box, _line([Vector2(-20, 50), Vector2(60, 50)]), _line([Vector2(20, 80), Vector2(80, 80)])])
	assert_array(_areas(map)).is_equal([10000])
	assert_int((M.curves(map, 0)[0] as Curve2D).point_count).is_equal(4)

func test_two_boxes_joined_by_a_line() -> void:
	var a := _line([Vector2(0, 0), Vector2(50, 0), Vector2(50, 50), Vector2(0, 50)], true)
	var b := _line([Vector2(100, 0), Vector2(150, 0), Vector2(150, 50), Vector2(100, 50)], true)
	var wall := _line([Vector2(-20, -20), Vector2(170, -20), Vector2(170, 70), Vector2(-20, 70)], true)
	var map := _exact([a, b, wall, _line([Vector2(50, 25), Vector2(100, 25)])])
	assert_int(_areas(map).size()).is_equal(3)
	assert_float(map["faces"][M.face_at(map, Vector2(75, 10))]["area"]).is_equal_approx(190.0 * 90.0 - 5000.0, 1.0)

func test_repeated_lines_count_once() -> void:
	var box := [Vector2(0, 0), Vector2(100, 0), Vector2(100, 100), Vector2(0, 100)]
	assert_array(_areas(_exact([_line(box, true), _line(box, true)]))).is_equal([10000])
	# dos cajas pegadas que comparten media pared
	var map := _exact([_line(box, true), _line([Vector2(100, 20), Vector2(180, 20), Vector2(180, 60), Vector2(100, 60)], true)])
	assert_array(_areas(map)).is_equal([3200, 10000])
	assert_array(_areas(_exact([_circle(Vector2(50, 50), 40), _circle(Vector2(50, 50), 40)]))).has_size(1)
	# una recta repetida que parte la caja
	var cut := [Vector2(50, -10), Vector2(50, 110)]
	assert_array(_areas(_exact([_line(box, true), _line(cut), _line(cut)]))).is_equal([5000, 5000])

func test_gap_levels() -> void:
	# una caja con una abertura de 8 px
	var open := _line([Vector2(46, 0), Vector2(0, 0), Vector2(0, 100), Vector2(100, 100), Vector2(100, 0), Vector2(54, 0)])
	assert_array(_areas(_exact([open]))).is_empty()
	assert_array(_areas(M.build([open], {"mode": "small"}))).is_empty()
	for m in [{"mode": "medium"}, {"mode": "large"}, {"mode": "custom", "gap": 8.5}, {"mode": "auto"}]:
		assert_array(_areas(M.build([open], m))).override_failure_message(str(m)).is_equal([10000])
	assert_array(_areas(M.build([open], {"mode": "custom", "gap": 7.0}))).is_empty()

func test_painted_edges_that_touch_are_not_a_gap() -> void:
	# las puntas distan 8 px pero el trazo tiene 10 de grosor: a la vista, cerrado
	var open := _line([Vector2(46, 0), Vector2(0, 0), Vector2(0, 100), Vector2(100, 100), Vector2(100, 0), Vector2(54, 0)], false, 5.0)
	assert_array(_areas(_exact([open]))).is_equal([10000])

func test_line_that_stops_before_the_wall() -> void:
	var box := _line([Vector2(0, 0), Vector2(100, 0), Vector2(100, 100), Vector2(0, 100)], true)
	var map := M.build([box, _line([Vector2(3, 50), Vector2(97, 50)])], {"mode": "small"})
	assert_array(_areas(map)).is_equal([5000, 5000])
	assert_int(map["links"].size()).is_equal(2)
	# y una que se pasa no añade ninguna unión
	assert_array(M.build([box, _line([Vector2(-3, 50), Vector2(103, 50)])], {"mode": "small"})["links"]).is_empty()

func test_auto_does_not_close_small_marks() -> void:
	# rayitas sueltas dentro de una cara grande: no deben crear zonas
	var ls: Array = [_circle(Vector2(200, 200), 180)]
	for i in 8:
		ls.append(_line([Vector2(150 + i * 12.0, 180), Vector2(150 + i * 12.0, 205)]))
	var map := M.build(ls, {"mode": "auto"})
	assert_int(_areas(map).size()).is_equal(1)

func test_tangent_curves() -> void:
	# un círculo que toca por dentro a otro en un punto
	var map := _exact([_circle(Vector2(100, 100), 80), _circle(Vector2(140, 100), 40)])
	assert_int(_areas(map).size()).is_equal(2)
	assert_float(map["faces"][M.face_at(map, Vector2(40, 100))]["area"]).is_equal_approx(PI * (6400.0 - 1600.0), 20.0)

func test_borders_find_the_region_again() -> void:
	var a := _circle(Vector2(100, 100), 60)
	var b := _circle(Vector2(160, 100), 60)
	a["node"] = "a"
	b["node"] = "b"
	var map := _exact([a, b])
	var lens := M.face_at(map, Vector2(130, 100))
	var marks := M.borders(map, lens)
	# la segunda se mueve mucho: la zona central ya no contiene el punto de antes
	var b2 := _circle(Vector2(40, 100), 60)
	b2["node"] = "b"
	var map2 := _exact([a, b2])
	var again := M.face_like(map2, M.borders(map2, M.face_at(map2, Vector2(70, 100))))
	assert_int(again).is_equal(M.face_at(map2, Vector2(70, 100)))
	var b3 := _circle(Vector2(180, 110), 60)
	b3["node"] = "b"
	var map3 := _exact([a, b3])
	assert_int(M.face_like(map3, marks)).is_equal(M.face_at(map3, Vector2(140, 105)))

func test_random_drawings_cover_the_plane() -> void:
	# en una caja, la suma de las zonas es la caja: no falta ni se repite nada
	var rng := RandomNumberGenerator.new()
	for t in 40:
		rng.seed = t
		var ls: Array = [_line([Vector2(0, 0), Vector2(400, 0), Vector2(400, 300), Vector2(0, 300)], true)]
		for i in 14:
			var p := func() -> Vector2: return Vector2(rng.randf_range(-40, 440), rng.randf_range(-40, 340))
			if i % 3 == 0:
				ls.append(_circle(Vector2(rng.randf_range(90, 310), rng.randf_range(90, 210)), rng.randf_range(10, 80)))
			elif i % 3 == 1:
				ls.append(_line([p.call(), p.call()]))
			else:
				ls.append(X.strand([[p.call(), Vector2.ZERO, p.call() * 0.4], [p.call(), p.call() * -0.4, p.call() * 0.4], [p.call(), p.call() * -0.4, Vector2.ZERO]], false))
		var map := _exact(ls)
		var inside := 0.0
		var box := Rect2(-0.5, -0.5, 401, 301)
		for f in map["faces"]:
			if box.encloses(f["box"]):
				inside += f["area"]
		assert_float(inside).override_failure_message("semilla %d: %f" % [t, inside]).is_equal_approx(120000.0, 25.0)

func test_speed() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var ls: Array = []
	for i in 300:
		var a := Vector2(rng.randf_range(0, 1600), rng.randf_range(0, 1200))
		ls.append(X.strand([[a, Vector2.ZERO, Vector2(rng.randf_range(-60, 60), 40)],
			[a + Vector2(rng.randf_range(-200, 200), rng.randf_range(-200, 200)), Vector2(40, rng.randf_range(-60, 60)), Vector2.ZERO]], false))
	var t0 := Time.get_ticks_usec()
	var map := M.build(ls, {"mode": "auto"})
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	print("BENCH 300 trazos: %.0f ms, %d aristas, %d zonas, %d uniones" % [ms, map["edges"].size(), map["faces"].size(), map["links"].size()])
	assert_float(ms).is_less(1500.0)
