extends GdUnitTestSuite
## Paletas matemáticas (OKLCH): misma claridad en la primera vuelta, reproducible,
## la base siempre primero y reparto por claridad al recolorear.

const P = preload("res://script_gdscript/shapes/palettes.gd")
const BASE := Color("e4572e")

func test_ida_y_vuelta_oklch() -> void:
	for c in [BASE, Color.BLACK, Color.WHITE, Color("1e88e5"), Color("ffee00"), Color(0.5, 0.5, 0.5)]:
		var o := P.to_lch(c)
		var back := P.from_lch(o.x, o.y, o.z)
		assert_float(absf(back.r - c.r) + absf(back.g - c.g) + absf(back.b - c.b)).is_less(0.02)

func test_numero_base_primera_y_reproducible() -> void:
	for k in P.kind_ids():
		for n in [1, 2, 5, 12, 40]:
			var a := P.make(k, BASE, n, 3)
			assert_int(a.size()).is_equal(n)
			assert_bool(a[0].is_equal_approx(BASE)).is_true()
			assert_array(a).is_equal(P.make(k, BASE, n, 3))
		assert_array(P.make(k, BASE, 6, 1)).is_not_equal(P.make(k, BASE, 6, 2))

func test_armonia_conserva_la_claridad() -> void:
	# lo que HSV no hace: los tres tonos de la tríada pesan lo mismo
	var l0 := P.to_lch(BASE).x
	for c in P.make("triadic", BASE, 3):
		assert_float(P.to_lch(c).x).is_equal_approx(l0, 0.01)

func test_sin_repetidos_a_la_vista() -> void:
	for k in P.kind_ids():
		var a := P.make(k, BASE, 8)
		for i in a.size():
			for j in range(i + 1, a.size()):
				var d := P._Blend._oklab(a[i]).distance_to(P._Blend._oklab(a[j]))
				assert_float(d).override_failure_message("%s: %d y %d casi iguales (%s)" % [k, i, j, d]).is_greater(0.02)

func test_repartir_por_claridad() -> void:
	var art := [Color("fde68a"), Color("7c2d12"), Color("f97316"), Color.WHITE, Color.BLACK]
	var m := P.assign(art, P.make("mono", Color("2563eb"), 3))
	assert_int(m.size()).is_equal(3)   # blanco y negro se conservan
	assert_float(P.to_lch(m["7c2d12"]).x).is_less(P.to_lch(m["f97316"]).x)
	assert_float(P.to_lch(m["f97316"]).x).is_less(P.to_lch(m["fde68a"]).x)
	assert_int(P.assign(art, P.make("mono", Color("2563eb"), 5), false).size()).is_equal(5)
