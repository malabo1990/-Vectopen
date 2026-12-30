extends GdUnitTestSuite

## RECORTE Y UNIÓN INTELIGENTE (shapes/paths/path_trim.gd, path_joining.gd y
## la API): tramos entre cruces, puntas sueltas, esquinas unidas, cerrar,
## estilo conservado y deshacer / rehacer.

const X = preload("res://script_gdscript/shapes/paths/path_crossings.gd")
const Trim = preload("res://script_gdscript/shapes/paths/path_trim.gd")

var api: VectopenAPI
var ab: Node2D

## El lienzo se monta una vez (tarda) y la página se vacía en cada prueba.
var _scene: Node2D

func before() -> void:
	_scene = load("res://scenes/canvas/canvas.tscn").instantiate()
	get_tree().root.add_child(_scene)
	get_tree().current_scene = _scene
	await get_tree().process_frame
	api = PluginManager.api
	ab = api.artboard()

func before_test() -> void:
	SelectionManager.clear()
	for n in api.page_paths(ab):
		n.free()
	HistoryManager.clear()

func after() -> void:
	_scene.free()

func _g(p: Vector2) -> Vector2:
	return ab.global_transform * p

func _line(a: Vector2, b: Vector2, name := "L") -> VectorPath:
	return api.add_path(PackedVector2Array([a, b]), false, name) as VectorPath

func _paths() -> Array:
	return api.page_paths(ab)

## Nodos en coordenadas de la página.
func _pts(p: Node2D) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in p.curve.point_count:
		out.append(p.transform * p.curve.get_point_position(i))
	return out

func _has(p: Node2D, at: Vector2) -> bool:
	return Array(_pts(p)).any(func(q): return q.distance_to(at) < 0.05)

func test_quitar_un_tramo_entre_dos_cruces() -> void:
	var l := _line(Vector2(100, 200), Vector2(500, 200))
	l.stroke_color = Color.RED
	l.stroke_width = 6.0
	l.stroke_cap_start = 1
	l.modulate.a = 0.5
	_line(Vector2(200, 100), Vector2(200, 300), "A")
	_line(Vector2(400, 100), Vector2(400, 300), "B")
	var out := api.trim_section(l, _g(Vector2(300, 201)))
	assert_int(out.size()).is_equal(2)
	assert_bool(_has(out[0], Vector2(100, 200)) and _has(out[0], Vector2(200, 200))).is_true()
	assert_bool(_has(out[1], Vector2(400, 200)) and _has(out[1], Vector2(500, 200))).is_true()
	for o in out:
		assert_that(o.stroke_color).is_equal(Color.RED)
		assert_float(o.stroke_width).is_equal(6.0)
		assert_int(o.stroke_cap_start).is_equal(1)
		assert_float(o.modulate.a).is_equal_approx(0.5, 0.001)
		assert_int(o.curve.point_count).is_equal(2)
	api.undo()
	assert_object(l.get_parent()).is_equal(ab)
	assert_int(_paths().size()).is_equal(3)
	api.redo()
	assert_object(l.get_parent()).is_null()
	assert_int(_paths().size()).is_equal(4)

func test_dos_lineas_que_se_pasan_hacen_una_esquina() -> void:
	_line(Vector2(100, 300), Vector2(420, 300), "H")
	_line(Vector2(400, 100), Vector2(400, 330), "V")
	var n := api.trim_ends(_paths())
	assert_int(n).is_equal(2)
	assert_int(_paths().size()).is_equal(1)
	var r: VectorPath = _paths()[0]
	assert_int(r.curve.point_count).is_equal(3)
	assert_bool(_has(r, Vector2(400, 300)) and _has(r, Vector2(100, 300)) and _has(r, Vector2(400, 100))).is_true()
	assert_bool(r.closed).is_false()
	api.undo()
	assert_int(_paths().size()).is_equal(2)

func test_una_almohadilla_pasa_a_ser_un_cuadrado_cerrado() -> void:
	_line(Vector2(100, 200), Vector2(400, 200), "a")
	_line(Vector2(100, 300), Vector2(400, 300), "b")
	_line(Vector2(200, 100), Vector2(200, 400), "c")
	_line(Vector2(300, 100), Vector2(300, 400), "d")
	assert_int(api.trim_ends(_paths())).is_equal(8)
	assert_int(_paths().size()).is_equal(1)
	var r: VectorPath = _paths()[0]
	assert_bool(r.closed).is_true()
	assert_int(r.curve.point_count).is_equal(4)
	assert_float(r.fill_color.a).is_equal(0.0)   # era solo línea: sigue sin relleno

func test_una_equis_no_se_toca() -> void:
	_line(Vector2(100, 100), Vector2(300, 300), "a")
	_line(Vector2(300, 100), Vector2(100, 300), "b")
	assert_int(api.trim_ends(_paths())).is_equal(0)
	# y una T bien apoyada tampoco
	_line(Vector2(100, 500), Vector2(400, 500), "c")
	_line(Vector2(250, 400), Vector2(250, 500), "d")
	assert_int(api.trim_ends(_paths())).is_equal(0)

func test_recortar_un_circulo_conserva_su_forma() -> void:
	var c := api.add_ellipse(Vector2(300, 300), Vector2(200, 200), "C")
	c.fill_color = Color.YELLOW
	_line(Vector2(150, 340), Vector2(450, 340), "Corte")
	var out := api.trim_section(c, _g(Vector2(300, 400)))
	assert_int(out.size()).is_equal(1)
	var arc: VectorPath = out[0]
	assert_bool(arc.closed).is_false()
	assert_int(arc.curve.point_count).is_less_equal(6)
	for p in VectorPath.closed_points(arc.curve) if false else arc.curve.tessellate(6, 1.0):
		assert_float(absf((arc.transform * p).distance_to(Vector2(300, 300)) - 100.0)).is_less(0.15)

func test_estilos_distintos_se_recortan_pero_no_se_unen() -> void:
	var a := _line(Vector2(100, 300), Vector2(420, 300), "H")
	_line(Vector2(400, 100), Vector2(400, 330), "V")
	a.stroke_color = Color.RED
	assert_int(api.trim_ends(_paths())).is_equal(2)
	assert_int(_paths().size()).is_equal(2)

func test_pasar_por_encima_quita_varios() -> void:
	for x in [200, 300, 400]:
		_line(Vector2(x, 100), Vector2(x, 400), "v%d" % x)
	_line(Vector2(100, 250), Vector2(500, 250), "h")
	# una pasada por debajo de la horizontal: las tres mitades de abajo
	var out := api.trim_stroke(_paths(), PackedVector2Array([_g(Vector2(150, 320)), _g(Vector2(450, 330))]), false)
	assert_int(out.size()).is_equal(3)
	for o in out:
		assert_bool(_has(o, Vector2(_pts(o)[0].x, 250))).is_true()

func test_un_trazado_compuesto_conserva_los_demas_contornos() -> void:
	var p := _line(Vector2(100, 100), Vector2(300, 100), "Trama")
	var c2 := Curve2D.new()
	c2.add_point(p.curve.get_point_position(0) + Vector2(0, 50))
	c2.add_point(p.curve.get_point_position(1) + Vector2(0, 50))
	var subs: Array[Curve2D] = [c2]
	p.subpaths = subs
	_line(Vector2(200, 80), Vector2(200, 120), "Corte")   # solo cruza el primero
	var out := api.trim_section(p, _g(Vector2(250, 100)))
	assert_int(out.size()).is_equal(2)

# ── unión inteligente ────────────────────────────────────────────────────────
func test_unir_una_curva_que_cruza_dos_veces() -> void:
	var v := _line(Vector2(300, 100), Vector2(300, 500), "V")
	v.stroke_color = Color.RED
	v.stroke_width = 5.0
	var cv := Curve2D.new()
	cv.add_point(Vector2(280, 200), Vector2.ZERO, Vector2(150, 0))
	cv.add_point(Vector2(280, 400), Vector2(150, 0), Vector2.ZERO)
	var n := api.add_curve(cv, false, "Nuevo") as VectorPath
	var r := api.join_path(n) as VectorPath
	assert_int(_paths().size()).is_equal(1)
	assert_that(r.stroke_color).is_equal(Color.RED)
	assert_float(r.stroke_width).is_equal(5.0)
	assert_bool(r.closed).is_false()
	assert_int(r.curve.point_count).is_equal(4)
	assert_bool(_has(r, Vector2(300, 100)) and _has(r, Vector2(300, 500))).is_true()
	# el trozo recto de en medio ha desaparecido y no quedan puntas a la izquierda
	for q in r.curve.tessellate(6, 1.0):
		var g: Vector2 = r.transform * q
		assert_float(g.x).is_greater(299.9)
		if g.y > 210.0 and g.y < 390.0:
			assert_float(g.x).is_greater(305.0)
	api.undo()
	assert_int(_paths().size()).is_equal(2)

func test_unir_en_esquina_y_en_t() -> void:
	# se pasan un poco los dos: esquina
	_line(Vector2(300, 100), Vector2(300, 330), "V")
	var n := _line(Vector2(280, 300), Vector2(600, 300), "N")
	var r := api.join_path(n) as VectorPath
	assert_int(_paths().size()).is_equal(1)
	assert_int(r.curve.point_count).is_equal(3)
	assert_bool(_has(r, Vector2(300, 300))).is_true()
	# en medio de otra: una T, sin tocar la que ya estaba
	var w := _line(Vector2(100, 600), Vector2(500, 600), "W")
	var t := _line(Vector2(300, 500), Vector2(300, 610), "T")
	var r2 := api.join_path(t) as VectorPath
	assert_object(w.get_parent()).is_equal(ab)
	assert_bool(_has(r2, Vector2(300, 600)) and not _has(r2, Vector2(300, 610))).is_true()

func test_unir_salva_huecos_pequenos_y_cierra() -> void:
	var a := _line(Vector2(100, 100), Vector2(300, 100), "A")
	var n := _line(Vector2(304, 103), Vector2(300, 300), "N")
	var r := api.join_path(n, [], {"reach": 8.0}) as VectorPath
	assert_int(r.curve.point_count).is_equal(3)
	assert_object(a.get_parent()).is_null()
	# una U con una tapa que se pasa: cerrada
	var u := api.add_path(PackedVector2Array([Vector2(600, 90), Vector2(600, 300), Vector2(800, 300), Vector2(800, 90)]), false, "U")
	var tapa := _line(Vector2(580, 110), Vector2(820, 110), "Tapa")
	var c := api.join_path(tapa) as VectorPath
	assert_object(u.get_parent()).is_null()
	assert_bool(c.closed).is_true()
	assert_int(c.curve.point_count).is_equal(4)

func test_un_lazo_se_cierra_solo_y_una_equis_no() -> void:
	var cv := Curve2D.new()
	cv.add_point(Vector2(300, 300), Vector2.ZERO, Vector2(200, -260))
	cv.add_point(Vector2(300, 100), Vector2(150, 0), Vector2(-150, 0))
	cv.add_point(Vector2(320, 310), Vector2(-240, -240), Vector2.ZERO)
	var r := api.join_path(api.add_curve(cv, false, "Lazo") as Node2D) as VectorPath
	assert_bool(r.closed).is_true()
	var a := _line(Vector2(500, 100), Vector2(700, 300), "a")
	var b := _line(Vector2(700, 100), Vector2(500, 300), "b")
	assert_object(api.join_path(b)).is_equal(b)
	assert_object(a.get_parent()).is_equal(ab)

func test_unir_a_un_contorno_cerrado_cambia_solo_su_trozo() -> void:
	var c := api.add_ellipse(Vector2(300, 300), Vector2(200, 200), "C")
	c.fill_color = Color.YELLOW
	var cv := Curve2D.new()
	cv.add_point(Vector2(330, 230), Vector2.ZERO, Vector2(200, -100))
	cv.add_point(Vector2(330, 370), Vector2(200, 100), Vector2.ZERO)
	var r := api.join_path(api.add_curve(cv, false, "N") as Node2D) as VectorPath
	assert_bool(r.closed).is_true()
	assert_that(r.fill_color).is_equal(Color.YELLOW)
	assert_int(_paths().size()).is_equal(1)
	assert_bool(r.curve.tessellate(5, 2.0).size() > 0).is_true()

func test_union_suave() -> void:
	_line(Vector2(100, 300), Vector2(300, 300), "A")
	var n := _line(Vector2(302, 301), Vector2(500, 220), "N")
	var r := api.join_path(n, [], {"smooth": true}) as VectorPath
	assert_int(r.curve.point_count).is_equal(3)
	var i := r.curve.get_point_in(1).normalized()
	var o := r.curve.get_point_out(1).normalized()
	assert_float(i.dot(o)).is_less(-0.999)

func test_pinceles_se_unen_con_su_presion() -> void:
	var mk := func(pts: PackedVector2Array) -> Line2D:
		var l := Line2D.new()
		l.points = pts
		l.width = 10.0
		l.default_color = Color.BLACK
		l.set_meta("brush_style", "pen")
		l.set_meta("stroke_profile", PackedVector2Array([Vector2(0, 0.2), Vector2(1, 1.0)]))
		api.add(l)
		return l
	mk.call(PackedVector2Array([Vector2(100, 100), Vector2(300, 100)]))
	var b: Line2D = mk.call(PackedVector2Array([Vector2(303, 100), Vector2(300, 300)]))
	var r := api.join_path(b)
	assert_bool(r is Line2D).is_true()
	assert_int(_paths().size()).is_equal(1)
	assert_int((r as Line2D).points.size()).is_equal(3)
	var prof: PackedVector2Array = r.get_meta("stroke_profile")
	var P := preload("res://script_gdscript/shapes/stroke_profile.gd")
	assert_float(P.sample(prof, 0.0)).is_equal_approx(0.2, 0.05)
	assert_float(P.sample(prof, 1.0)).is_equal_approx(1.0, 0.05)
