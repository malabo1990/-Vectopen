extends GdUnitTestSuite

## DESPLAZAR TRAZADO como efecto en vivo: huecos, lados y remates.

const PathFx = preload("res://script_gdscript/shapes/path_fx.gd")

func _fx(p: Dictionary) -> Dictionary:
	var d := PathFx.defaults("Offset Path")
	d["type"] = "Offset Path"
	d["enabled"] = true
	d.merge(p, true)
	return d

func _curve(pts: Array) -> Curve2D:
	var c := Curve2D.new()
	for p in pts:
		c.add_point(p)
	return c

func _sq(a: float, b: float) -> Array:
	return [Vector2(a, a), Vector2(b, a), Vector2(b, b), Vector2(a, b), Vector2(a, a)]

func _frame() -> VectorPath:
	var v: VectorPath = auto_free(VectorPath.new())
	v.curve = _curve(_sq(0, 100))
	v.closed = true
	var subs: Array[Curve2D] = [_curve(_sq(30, 70))]
	v.subpaths = subs
	add_child(v)
	return v

func _rect_of(r: PackedVector2Array) -> Rect2:
	var b := Rect2(r[0], Vector2.ZERO)
	for p in r:
		b = b.expand(p)
	return b

func test_un_marco_engorda_por_los_dos_bordes() -> void:
	var v := _frame()
	v.effects = [_fx({"distance": 10.0, "join": 0})]
	var g := PathFx.effective_geometry(v)
	assert_int(g.size()).is_equal(2)
	assert_vector(_rect_of(g[0]).size).is_equal_approx(Vector2(120, 120), Vector2.ONE * 0.2)
	assert_vector(_rect_of(g[1]).size).is_equal_approx(Vector2(20, 20), Vector2.ONE * 0.2)
	# el hueco no se rellena y no se puede tocar
	assert_bool(PathFx.hit(v, Vector2(50, 50), 1.0)).is_false()
	assert_bool(PathFx.hit(v, Vector2(35, 50), 1.0)).is_true()
	var polys := PathFx._fill_polys(v, g)
	for p in polys:
		assert_bool(Geometry2D.is_point_in_polygon(Vector2(50, 50), p)).is_false()

func test_otros_efectos_tambien_respetan_el_hueco() -> void:
	var v := _frame()
	var tw := PathFx.defaults("Twist")
	tw.merge({"type": "Twist", "enabled": true, "angle": 20.0}, true)
	v.effects = [tw]
	assert_bool(PathFx.hit(v, Vector2(50, 50), 1.0)).is_false()

func test_un_hueco_que_se_cierra() -> void:
	var v := _frame()
	v.effects = [_fx({"distance": 21.0})]
	assert_int(PathFx.effective_geometry(v).size()).is_equal(1)
	assert_bool(PathFx.hit(v, Vector2(50, 50), 1.0)).is_true()

func test_copias_que_se_solapan_se_funden() -> void:
	# una copia pequeña DENTRO de la figura es una copia, no un hueco
	var out := PathFx.apply([PackedVector2Array(_sq(0, 100).slice(0, 4))], true, [
		{"type": "Transform", "enabled": true, "copies": 1, "move_x": 0.0, "move_y": 0.0, "rotate": 0.0, "scale": 50.0},
		_fx({"distance": 5.0, "join": 0})])
	assert_int(out.size()).is_equal(1)

func test_paralela_a_un_lado_sigue_siendo_linea() -> void:
	var v: VectorPath = auto_free(VectorPath.new())
	v.curve = _curve([Vector2(0, 0), Vector2(100, 0), Vector2(100, 100)])
	v.closed = false
	add_child(v)
	v.effects = [_fx({"distance": 10.0, "join": 0, "side": 1})]
	assert_bool(PathFx._offset_closes(v)).is_false()
	var g := PathFx.effective_geometry(v)
	assert_int(g.size()).is_equal(1)
	assert_vector(g[0][g[0].size() - 1]).is_equal_approx(Vector2(90, 100), Vector2.ONE * 0.05)
	v.effects = [_fx({"distance": 10.0, "join": 0, "side": 2})]
	g = PathFx.effective_geometry(v)
	assert_vector(g[0][g[0].size() - 1]).is_equal_approx(Vector2(110, 100), Vector2.ONE * 0.05)
	v.effects = [_fx({"distance": 10.0, "join": 0, "cap": 1})]
	assert_bool(PathFx._offset_closes(v)).is_true()
	assert_vector(_rect_of(PathFx.effective_geometry(v)[0]).size).is_equal_approx(Vector2(110, 110), Vector2.ONE * 0.05)
