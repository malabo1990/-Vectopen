extends GdUnitTestSuite
## ARTE PROCEDURAL (0.3.3): motor. Mismos ajustes = mismo dibujo (también en un
## hilo), nada fuera del marco ni de la figura, ajustes limpios y a escala.

const E = preload("res://script_gdscript/shapes/art_engine.gd")
const A = preload("res://script_gdscript/shapes/art_object.gd")
const L = preload("res://script_gdscript/shapes/art/art_lib.gd")
const SIZE := Vector2(360, 240)

func test_todos_dibujan_y_son_reproducibles() -> void:
	for id in E.ids():
		var a: Array = E.build(id, {}, SIZE)
		assert_int(a.size()).override_failure_message(id).is_greater(1)
		assert_bool(a == E.build(id, {}, SIZE)).override_failure_message(id + ": no sale igual").is_true()

func test_otra_semilla_otro_dibujo() -> void:
	for id in E.ids():
		var p: Dictionary = E.defaults(id, SIZE)
		if p.has("seed") and E.controls(id, p).any(func(c) -> bool: return c["key"] == "seed"):
			assert_bool(E.build(id, {"seed": 7}, SIZE) != E.build(id, {"seed": 8}, SIZE)).override_failure_message(id).is_true()

func test_nada_se_sale_ni_con_trazo() -> void:
	for id in E.ids():
		for l in E.build(id, {}, SIZE):
			var pad: float = float(l.get("width", 0.0)) * 0.5
			var frame := Rect2(Vector2.ZERO, SIZE).grow(0.05 - (pad if l["ink"] >= 0 else 0.0))
			for part in l["parts"]:
				for i in range(2, part.size(), 3):
					if not frame.has_point(part[i]):
						fail("%s: %s fuera" % [id, part[i]])
						return

func test_dentro_de_una_figura() -> void:
	var tri := [0.0, 240.0, 180.0, 0.0, 360.0, 240.0]
	var poly := E.points(tri)
	var big: PackedVector2Array = Geometry2D.offset_polygon(poly, 0.6, Geometry2D.JOIN_MITER)[0]
	for id in ["ht_classic", "voronoi", "low_poly", "flow_field", "reaction", "isometric"]:
		var n := 0
		for l in E.build(id, {"clip": tri}, SIZE):
			for part in l["parts"]:
				n += 1
				for i in range(2, part.size(), 3):
					assert_bool(Geometry2D.is_point_in_polygon(part[i], big)).override_failure_message("%s %s" % [id, part[i]]).is_true()
		assert_int(n).is_greater(5)

func test_casillas_como_el_calculo_exacto() -> void:
	var star := PackedVector2Array()
	for i in 14:
		star.append(Vector2(200, 200) + Vector2.from_angle(TAU * i / 14.0) * (190.0 if i % 2 else 90.0))
	var z: Dictionary = L.zones(star)
	var r := L.rng(3)
	for i in 400:
		var c := Vector2(r.randf_range(0, 400), r.randf_range(0, 400))
		var k := L._zone(z, Rect2(c - Vector2(3, 3), Vector2(6, 6)))
		if k != 0:
			assert_bool(Geometry2D.is_point_in_polygon(c, star)).is_equal(k > 0)

func test_en_un_hilo_sale_igual() -> void:
	var p := {"type": "voronoi", "size_px": [300, 200], "seed": 5}
	p.merge(E.defaults("voronoi", Vector2(300, 200)))
	var box := {}
	var id := WorkerThreadPool.add_task(func() -> void: box["out"] = A.geometry(p))
	WorkerThreadPool.wait_for_task_completion(id)
	assert_bool(box["out"] == A.geometry(p)).is_true()

func test_ajustes_limpios() -> void:
	var c: Dictionary = A.clean("voronoi", {"seed": 12.7, "gap": -5.0, "nada": 3, "colors": [Color.RED, "#00ff00"], "bg": ""})
	assert_dict(c).is_equal({"seed": 13, "gap": 0.0, "colors": ["#ff0000", "#00ff00"], "bg": ""})
	assert_dict(A.clean("ht_classic", {"shape": "zapato", "tone": "wave"})).is_equal({"tone": "wave"})

func test_a_escala() -> void:
	var p := {"type": "voronoi", "size_px": [100, 50], "cell": 10.0, "clip": [0.0, 0.0, 100.0, 50.0]}
	var q: Dictionary = A.scaled_params(p, Vector2(4, 1))
	assert_array(q["size_px"]).is_equal([400.0, 50.0])
	assert_float(q["cell"]).is_equal_approx(20.0, 0.001)
	assert_array(q["clip"]).is_equal([0.0, 0.0, 400.0, 50.0])
	assert_float(p["cell"]).is_equal(10.0)   # el original no se toca

func test_limite_de_piezas() -> void:
	var n := 0
	for l in E.build("ht_classic", {"cell": 1.0}, Vector2(4000, 3000)):
		n += l["parts"].size()
	assert_int(n).is_less(E.MAX_PARTS * 2)

func test_solo_ajustes_que_sirven() -> void:
	var keys := func(id: String, p: Dictionary) -> Array: return E.controls(id, p).map(func(c) -> String: return c["key"])
	assert_array(keys.call("ht_classic", {"tone": "radial"})).not_contains(["dir", "seed"])
	assert_array(keys.call("ht_classic", {"tone": "linear"})).contains(["dir"])
	assert_array(keys.call("fractal", {"kind": "koch"})).not_contains(["amp", "rand", "width"])
