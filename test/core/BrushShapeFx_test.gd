extends GdUnitTestSuite

## EFECTOS DE FORMA en TRAZOS DE PINCEL (Line2D + brush_stroke_render): el eje
## pasa por los efectos antes de hacer la malla; las copias se pintan todas en
## una malla; los efectos por vértice usan el eje simplificado; la silueta de
## la sombra, el clic y «Expandir» siguen la forma resultante.

const R = preload("res://script_gdscript/shapes/brush_stroke_render.gd")
const PathFx = preload("res://script_gdscript/shapes/path_fx.gd")
const ShapeHit = preload("res://script_gdscript/utils/shape_hit.gd")
const StrokeFxGeom = preload("res://script_gdscript/text/stroke_fx_geom.gd")

func _fx(t: String, extra := {}) -> Dictionary:
	var d := PathFx.defaults(t)
	d["type"] = t
	d["enabled"] = true
	d.merge(extra, true)
	return d

func _line(style := "calligraphy") -> Line2D:
	var l: Line2D = auto_free(Line2D.new())
	var pts := PackedVector2Array()
	for i in 200:
		var f := float(i) / 199.0
		pts.append(Vector2(240 * f, 40 * sin(f * 5.0)))
	l.points = pts
	l.width = 10.0
	l.set_meta("brush_style", style)
	add_child(l)
	R.attach(l)
	return l

func test_sin_efectos_el_eje_es_el_original() -> void:
	var l := _line()
	assert_int(R.fx_axes(l).size()).is_equal(1)
	assert_bool(R.fx_axes(l)[0] == l.points).is_true()
	assert_int(R.shape_fx_key(l)).is_equal(0)

func test_los_de_apariencia_no_cambian_el_eje() -> void:
	var l := _line()
	l.set_meta("effects", [{"type": "Drop Shadow", "enabled": true}])
	assert_bool(R.shape_fx(l).is_empty()).is_true()

func test_repeticion_radial_pinta_todas_las_copias() -> void:
	var l := _line()
	var r = R.of(l)
	var one: int = (r._build_geom()["m"]["indices"] as PackedInt32Array).size()
	l.set_meta("effects", [_fx("Radial Repeat", {"copies": 6})])
	var g: Dictionary = r._build_geom()
	assert_int(R.fx_axes(l).size()).is_equal(6)
	var idx: PackedInt32Array = g["m"]["indices"]
	var pts: PackedVector2Array = g["m"]["points"]
	# copias giradas: el caligráfico cambia algo de triángulos con la dirección
	assert_int(idx.size()).is_greater(one * 5)
	var mx := 0
	for i in idx:
		mx = maxi(mx, i)
	assert_int(mx).is_less(pts.size())
	assert_int((g["uvs"] as PackedVector2Array).size()).is_equal(pts.size())
	if g["m"].has("k"):
		var mk := 0
		for k in g["m"]["k"]:
			mk = maxi(mk, k)
		assert_int(mk).is_less((g["ax"][0] as PackedVector2Array).size())

func test_apagado_vuelve_a_la_forma_original() -> void:
	var l := _line()
	var fx := _fx("Wave", {"amplitude": 30.0})
	l.set_meta("effects", [fx])
	assert_bool(R.fx_axes(l)[0] == l.points).is_false()
	fx["enabled"] = false
	l.set_meta("effects", [fx])
	assert_bool(R.fx_axes(l)[0] == l.points).is_true()

func test_zigzag_usa_el_eje_simplificado() -> void:
	var l := _line()
	l.set_meta("effects", [_fx("Zig Zag", {"ridges": 1})])
	var ax: PackedVector2Array = R.fx_axes(l)[0]
	# 200 puntos a mano → pocos vértices clave × (2 × (1 + 1)) puntos, no 800
	assert_int(ax.size()).is_less(200)

func test_simplificar_conserva_extremos_y_forma() -> void:
	var pts := PackedVector2Array()
	for i in 101:
		pts.append(Vector2(i, 0.0 if i < 50 else float(i - 50)))
	var s := R.simplify(pts, 0.5)
	assert_int(s.size()).is_equal(3)
	assert_vector(s[0]).is_equal(pts[0])
	assert_vector(s[s.size() - 1]).is_equal(pts[100])

func test_desplazar_cierra_el_contorno() -> void:
	var l := _line()
	l.set_meta("effects", [_fx("Offset Path", {"distance": 8.0})])
	var ax: PackedVector2Array = R.fx_axes(l)[0]
	assert_vector(ax[0]).is_equal_approx(ax[ax.size() - 1], Vector2(0.01, 0.01))

func test_clic_sobre_una_copia() -> void:
	var l := _line()
	l.set_meta("effects", [_fx("Grid Repeat", {"cols": 3, "rows": 1, "gap_x": 50.0})])
	var third: PackedVector2Array = R.fx_axes(l)[2]
	assert_bool(ShapeHit.line_hit(l, l.to_global(third[100]), 1.0)).is_true()
	assert_bool(ShapeHit.line_hit(l, l.to_global(Vector2(120, 300)), 1.0)).is_false()

func test_la_silueta_de_la_sombra_sigue_las_copias() -> void:
	var l := _line()
	var geo := StrokeFxGeom.new(l)
	var w0 := geo.bounds().size.x
	l.set_meta("effects", [_fx("Grid Repeat", {"cols": 3, "rows": 1, "gap_x": 50.0})])
	assert_float(geo.bounds().size.x).is_greater(w0 * 2.5)
