extends GdUnitTestSuite
## Detalle según el zoom (path_lod.gd) y la persona 3D de serie (person3d.gd).

const Lod = preload("res://script_gdscript/shapes/path_lod.gd")
const VP = preload("res://script_gdscript/shapes/VectorPath.gd")
const Person = preload("res://script_gdscript/shapes/person3d.gd")

func _circle(c: Vector2, r: float) -> Curve2D:
	var k := r * 0.5522847
	var cv := Curve2D.new()
	cv.add_point(c + Vector2(r, 0), Vector2(0, -k), Vector2(0, k))
	cv.add_point(c + Vector2(0, r), Vector2(k, 0), Vector2(-k, 0))
	cv.add_point(c + Vector2(-r, 0), Vector2(0, k), Vector2(0, -k))
	cv.add_point(c + Vector2(0, -r), Vector2(-k, 0), Vector2(k, 0))
	return cv

func _far(fine: PackedVector2Array, ring: PackedVector2Array) -> float:
	var worst := 0.0
	for q in fine:
		var d := INF
		for i in ring.size():
			d = minf(d, q.distance_to(Geometry2D.get_closest_point_to_segment(q, ring[i], ring[(i + 1) % ring.size()])))
		worst = maxf(worst, d)
	return worst

func test_error_y_vertices() -> void:
	var fine: PackedVector2Array = VP.closed_points(_circle(Vector2(50, 40), 5.0))
	for band in [0, 2, 4]:
		var err := Lod.error_of(band)
		var ring := Lod.ring(_circle(Vector2(50, 40), 5.0), true, err)
		assert_float(_far(fine, ring)).is_less_equal(err * 1.05)
	assert_int(Lod.ring(_circle(Vector2.ZERO, 5.0), true, Lod.error_of(0)).size()).is_less(24)

func test_rectas_solo_sus_extremos() -> void:
	var c := Curve2D.new()
	for q in [Vector2.ZERO, Vector2(10, 0), Vector2(10, 10), Vector2(0, 10)]:
		c.add_point(q)
	assert_int(Lod.ring(c, true, 0.01).size()).is_equal(4)

func test_caja_exacta() -> void:
	assert_bool(Lod.box(_circle(Vector2(3, 4), 5.0), true).is_equal_approx(Rect2(-2, -1, 10, 10))).is_true()
	var arch := Curve2D.new()      # los tiradores se salen: el alto es 3/4
	arch.add_point(Vector2.ZERO, Vector2.ZERO, Vector2(0, -8))
	arch.add_point(Vector2(10, 0), Vector2(0, -8), Vector2.ZERO)
	var b := Lod.box(arch, false)
	assert_float(b.position.y).is_equal_approx(-6.0, 0.001)
	assert_float(b.size.x).is_equal_approx(10.0, 0.001)

func test_persona_de_serie() -> void:
	var d := Person.with_person({"pose": {}}, {"height": 0.5})
	assert_bool(Person.is_person(d)).is_true()
	var a: Dictionary = Person.body({})
	var b: Dictionary = Person.body({"height": 1.0})
	assert_int((a["verts"] as PackedVector3Array).size()).is_equal((b["verts"] as PackedVector3Array).size())
	assert_int(Person.sliders().size()).is_equal(34)
