extends GdUnitTestSuite

const PS = preload("res://script_gdscript/shapes/poly_set.gd")

func sq(x: float, y: float, s: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(x, y), Vector2(x + s, y), Vector2(x + s, y + s), Vector2(x, y + s)])

func test_resta_deja_agujero() -> void:
	var a := PS.of(sq(0, 0, 100))
	var r := PS.subtract(a, PS.of(sq(25, 25, 50)))
	assert_int(r.size()).is_equal(1)
	assert_int((r[0]["h"] as Array).size()).is_equal(1)
	assert_float(PS.total_area(r)).is_equal_approx(7500.0, 1.0)

func test_interseccion_respeta_agujero() -> void:
	var ring := PS.subtract(PS.of(sq(0, 0, 100)), PS.of(sq(25, 25, 50)))
	var i := PS.intersect(ring, PS.of(sq(0, 0, 50)))   # cuarto superior izquierdo del anillo
	assert_float(PS.total_area(i)).is_equal_approx(2500.0 - 625.0, 1.0)

func test_union_anillo_y_su_interior_es_cuadrado_lleno() -> void:
	var ring := PS.subtract(PS.of(sq(0, 0, 100)), PS.of(sq(25, 25, 50)))
	var inner := PS.of(sq(25, 25, 50))
	var u := PS.union(ring + inner)
	assert_int(u.size()).is_equal(1)
	assert_int((u[0]["h"] as Array).size()).is_equal(0)
	assert_float(PS.total_area(u)).is_equal_approx(10000.0, 1.0)

func test_union_conserva_agujero_no_cubierto() -> void:
	var ring := PS.subtract(PS.of(sq(0, 0, 100)), PS.of(sq(25, 25, 50)))
	var side := PS.of(sq(100, 0, 50))
	var u := PS.union(ring + side)
	assert_float(PS.total_area(u)).is_equal_approx(7500.0 + 2500.0, 1.0)
	assert_bool(PS.contains(u[0], Vector2(50, 50))).is_false()   # el agujero sigue

func test_resta_de_figura_con_agujero() -> void:
	var a := PS.of(sq(0, 0, 100))
	var ring := PS.subtract(PS.of(sq(20, 20, 60)), PS.of(sq(40, 40, 20)))
	var r := PS.subtract(a, ring)
	# queda el marco exterior (10000 - 3600) + el interior del agujero (400)
	assert_float(PS.total_area(r)).is_equal_approx(6400.0 + 400.0, 1.0)

func test_par_impar() -> void:
	var p := PS.of_rings_evenodd([sq(0, 0, 100), sq(25, 25, 50)])
	assert_float(PS.total_area(p)).is_equal_approx(7500.0, 1.0)
