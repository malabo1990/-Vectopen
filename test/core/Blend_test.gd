extends GdUnitTestSuite
## Fusión (Blend, informe §3): intermedios de forma y color, pasos o
## distancia, se rehace al cambiar un extremo, expandir, guardar/abrir.

const Blend = preload("res://script_gdscript/shapes/blend.gd")
const CS = preload("res://scripts/canvas/canvas_serializer.gd")

var _layer: Node2D

func before_test() -> void:
	_layer = auto_free(Node2D.new())
	add_child(_layer)

func _sq(pos: Vector2, c: Color) -> VectorRectangle:
	var r := VectorRectangle.new()
	r.size = Vector2(40, 40)
	r.position = pos
	r.fill_color = c
	r.stroke_width = 0.0
	_layer.add_child(r)
	return r

func _steps(g: Node) -> Array:
	return g.get_children().filter(func(c) -> bool: return c.has_meta(Blend.STEP_META))

func test_pasos_y_color_intermedio() -> void:
	var a := _sq(Vector2(0, 0), Color.RED)
	var b := _sq(Vector2(400, 0), Color.BLUE)
	var g := Blend.make(a, b, {"steps": 3})
	var st := _steps(g)
	assert_int(st.size()).is_equal(3)
	var mid: VectorPath = st[1]
	# color perceptual (OKLab) por defecto en la 0.3; en RGB, la mezcla directa
	assert_bool((mid.fill_color as Color).is_equal_approx(Blend.mix_col(Color.RED, Color.BLUE, 0.5))).is_true()
	var c := Blend._centroid(Blend.outline(mid))
	assert_float(c.x).is_equal_approx(200.0, 1.0)
	# orden: A, pasos, B
	assert_int(a.get_index()).is_less(st[0].get_index())
	assert_int(st[2].get_index()).is_less(b.get_index())
	var pm: Dictionary = (g.get_meta(Blend.META) as Dictionary).duplicate()
	pm["color_space"] = "rgb"
	g.set_meta(Blend.META, pm)
	Blend.rebuild(g)
	assert_bool((_steps(g)[1].fill_color as Color).is_equal_approx(Color.RED.lerp(Color.BLUE, 0.5))).is_true()

func test_cuadrado_a_circulo_tiene_forma_intermedia() -> void:
	var a := _sq(Vector2(0, 0), Color.BLACK)
	var cir := VectorCircle.new()
	cir.size = Vector2(40, 40)
	cir.position = Vector2(300, 0)
	_layer.add_child(cir)
	var g := Blend.make(a, cir, {"steps": 1})
	var mid: VectorPath = _steps(g)[0]
	var pts := Blend.outline(mid)
	var area := absf(Blend._area(pts))
	# entre el círculo (1257) y el cuadrado (1600)
	assert_float(area).is_between(1257.0, 1600.0)

func test_modo_distancia() -> void:
	var a := _sq(Vector2(0, 0), Color.BLACK)
	var b := _sq(Vector2(500, 0), Color.BLACK)
	var g := Blend.make(a, b, {"mode": "distance", "spacing": 50.0})
	assert_int(_steps(g).size()).is_equal(9)   # 500 / 50 − 1

func test_se_rehace_al_cambiar_un_extremo() -> void:
	var a := _sq(Vector2(0, 0), Color.RED)
	var b := _sq(Vector2(400, 0), Color.BLUE)
	var g := Blend.make(a, b, {"steps": 1})
	a.fill_color = Color.GREEN
	assert_int(Blend.sync_now()).is_equal(1)
	var mid: VectorPath = _steps(g)[0]
	assert_bool((mid.fill_color as Color).is_equal_approx(Blend.mix_col(Color.GREEN, Color.BLUE, 0.5))).is_true()
	assert_int(Blend.sync_now()).is_equal(0)   # sin cambios, no rehace

func test_expandir_deja_figuras_normales() -> void:
	var g := Blend.make(_sq(Vector2(0, 0), Color.RED), _sq(Vector2(400, 0), Color.BLUE), {"steps": 2})
	Blend.expand(g)
	assert_bool(Blend.is_blend(g)).is_false()
	for c in g.get_children():
		assert_bool(c.has_meta(Blend.STEP_META) or c.has_meta(Blend.END_META)).is_false()

func test_guardar_y_abrir() -> void:
	var g := Blend.make(_sq(Vector2(0, 0), Color.RED), _sq(Vector2(400, 0), Color.BLUE), {"steps": 2})
	var d: Dictionary = CS._serialize_element(g)
	var n: Node2D = CS._element_from(d)
	CS._apply_transform(n, d)
	assert_bool(Blend.is_blend(n)).is_true()
	assert_int(int(Blend.params(n)["steps"])).is_equal(2)
	n.free()

func test_a_lo_largo_de_una_guia() -> void:
	var a := _sq(Vector2(0, 0), Color.RED)
	var b := _sq(Vector2(400, 0), Color.BLUE)
	var spine := VectorPath.new()
	var cv := Curve2D.new()
	cv.add_point(Vector2(0, 0))
	cv.add_point(Vector2(200, 300))
	cv.add_point(Vector2(400, 0))
	spine.curve = cv
	spine.closed = false
	_layer.add_child(spine)
	var g := Blend.make(a, b, {"steps": 1}, spine)
	var mid: VectorPath = _steps(g)[0]
	var c := Blend._centroid(Blend.outline(mid))
	# a mitad de la guía (el vértice de abajo), no en la recta entre A y B
	assert_float(c.x).is_equal_approx(200.0, 2.0)
	assert_float(c.y).is_equal_approx(300.0, 2.0)

## Fusión de GRUPOS: cada paso es un grupo con sus hijos fusionados por
## parejas, y la transformación del grupo interpolada.
func test_fusion_de_grupos() -> void:
	var ga := Node2D.new()
	ga.name = "GA"
	ga.set_meta("shape_type", "group")
	_layer.add_child(ga)
	var gb := Node2D.new()
	gb.name = "GB"
	gb.set_meta("shape_type", "group")
	gb.position = Vector2(400, 0)
	_layer.add_child(gb)
	for k in 2:
		var ra := VectorRectangle.new()
		ra.size = Vector2(30, 30)
		ra.position = Vector2(0, k * 60)
		ra.fill_color = Color.RED
		ga.add_child(ra)
		var rb := VectorRectangle.new()
		rb.size = Vector2(30, 30)
		rb.position = Vector2(0, k * 60)
		rb.fill_color = Color.BLUE
		gb.add_child(rb)
	var g := Blend.make(ga, gb, {"steps": 3})
	var st := _steps(g)
	assert_int(st.size()).is_equal(3)
	var mid: Node2D = st[1]
	assert_int(mid.get_child_count()).is_equal(2)
	assert_float(mid.position.x).is_equal_approx(200.0, 0.5)
	assert_bool(((mid.get_child(0) as VectorPath).fill_color as Color).is_equal_approx(Blend.mix_col(Color.RED, Color.BLUE, 0.5))).is_true()
	# editar un hijo de un grupo rehace la fusión
	(gb.get_child(0) as VectorRectangle).fill_color = Color.GREEN
	assert_int(Blend.sync_now()).is_equal(1)

## «Girar y escalar»: un rectángulo largo girado 90° no se encoge a mitad.
func test_girar_y_escalar() -> void:
	var a := VectorRectangle.new()
	a.size = Vector2(200, 50)
	_layer.add_child(a)
	var b := VectorRectangle.new()
	b.size = Vector2(200, 50)
	b.position = Vector2(600, 0)
	b.rotation = PI / 2.0
	_layer.add_child(b)
	var g := Blend.make(a, b, {"steps": 1})
	var area_plain := absf(Blend._area(Blend.outline(_steps(g)[0])))
	Blend.write_prop(g, "blend_rot_scale", true)
	var mid: VectorPath = _steps(g)[0]
	var area_rs := absf(Blend._area(Blend.outline(mid)))
	assert_float(area_rs).is_equal_approx(10000.0, 150.0)       # mismo rectángulo, girado 45°
	assert_float(absf(area_plain - 10000.0)).is_greater(500.0)   # sin la opción se deformaba
	assert_bool(Blend.read_prop(g, "blend_rot_scale")).is_true()

## Grupos con distinto nº de piezas: la sobrante se desvanece por el camino.
func test_grupos_con_piezas_sobrantes() -> void:
	var ga := Node2D.new()
	ga.set_meta("shape_type", "group")
	_layer.add_child(ga)
	var gb := Node2D.new()
	gb.set_meta("shape_type", "group")
	gb.position = Vector2(400, 0)
	_layer.add_child(gb)
	for k in 2:
		var ra := VectorRectangle.new()
		ra.size = Vector2(30, 30)
		ra.position = Vector2(0, k * 60)
		ga.add_child(ra)
	var rb := VectorRectangle.new()
	rb.size = Vector2(30, 30)
	gb.add_child(rb)
	var g := Blend.make(ga, gb, {"steps": 1})
	var mid: Node2D = _steps(g)[0]
	assert_int(mid.get_child_count()).is_equal(2)
	assert_float((mid.get_child(1) as CanvasItem).modulate.a).is_equal_approx(0.5, 0.01)

# ── muchos pasos en un solo objeto (blend_steps_view.gd, 0.3.3) ──────────────
const View := preload("res://script_gdscript/shapes/blend_steps_view.gd")

func _ring(n: int, r: float, wave := 0.0, waves := 5.0, at := Vector2.ZERO) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in n:
		var a := TAU * i / n
		out.append(at + Vector2.from_angle(a) * r * (1.0 + wave * sin(a * waves)))
	return out

func _tri_area(p: PackedVector2Array, tri: PackedInt32Array) -> Vector2:
	var sum := 0.0
	var low := INF
	for k in range(0, tri.size(), 3):
		var a := (p[tri[k + 1]] - p[tri[k]]).cross(p[tri[k + 2]] - p[tri[k]]) * 0.5
		sum += a
	var sg := signf(sum)
	for k in range(0, tri.size(), 3):
		low = minf(low, (p[tri[k + 1]] - p[tri[k]]).cross(p[tri[k + 2]] - p[tri[k]]) * 0.5 * sg)
	return Vector2(absf(sum), low)

func test_muchos_pasos_en_un_objeto() -> void:
	var a := VectorRectangle.new()
	a.size = Vector2(60, 60)
	var b := VectorRectangle.new()
	b.size = Vector2(90, 40)
	b.position = Vector2(400, 100)
	_layer.add_child(a)
	_layer.add_child(b)
	var g := Blend.make(a, b, {"steps": 300})
	var st := _steps(g)
	assert_int(st.size()).is_equal(1)
	assert_int(st[0].step_count()).is_equal(300)
	var one: Node2D = st[0].step_node(149)
	assert_object(one).is_not_null()
	one.free()
	Blend.write_prop(g, "blend_steps", 6)
	assert_int(_steps(g).size()).is_equal(6)
	Blend.write_prop(g, "blend_steps", 300)
	Blend.expand(g)
	assert_int(g.get_child_count()).is_equal(302)

## Una triangulación vale en TODO el tramo que dice: misma área que el contorno
## y ningún triángulo del revés.
func test_el_relleno_vale_en_todo_su_tramo() -> void:
	var a := _ring(80, 100.0, 0.35, 5.0)
	var b := _ring(80, 120.0, 0.3, 3.0)
	var geo := View.geometry(a, b, true, true, true)
	var t := 0.0
	while t <= 1.0:
		var s: Array = View._span(geo, t)
		assert_bool(t >= s[0] and t <= s[1]).is_true()
		for u in [maxf(s[0], 0.0), minf(s[1], 1.0), t]:
			var p := View.mixed(geo, u)
			var got := _tri_area(p, s[4])
			assert_float(got.x).is_equal_approx(absf(Blend._area(p)), 0.5)
			assert_float(got.y).is_greater(-0.1)   # (se admite media décima de px²: no se ve)
		t += 0.02

## Quitar puntos que no aportan: ningún momento de la mezcla se aparta 0,1 px.
func test_quitar_puntos_no_se_nota() -> void:
	var a := _ring(600, 100.0, 0.2, 4.0)
	var b := _ring(600, 150.0)
	var geo := View.geometry(a, b, true, true, true)
	assert_int((geo["a"] as PackedVector2Array).size()).is_less(200)
	for t in [0.0, 0.3, 0.7, 1.0]:
		var thin := View.mixed(geo, t)
		for i in range(0, 600, 7):
			var p := a[i].lerp(b[i], t)
			var best := INF
			for k in thin.size():
				best = minf(best, Geometry2D.get_closest_point_to_segment(p, thin[k], thin[(k + 1) % thin.size()]).distance_to(p))
			assert_float(best).is_less(0.11)

## Contorno por ángulos: los puntos quedan en el borde y en orden.
func test_contorno_por_angulo() -> void:
	for turn in [1, -1]:
		var p := _ring(300, 100.0, 0.3, 5.0, Vector2(50, 20))
		if turn < 0:
			p.reverse()
		var q := Blend._polar(p, Vector2(50, 20), 256)
		assert_int(q.size()).is_equal(256)
		assert_float(signf(Blend._area(q))).is_equal(signf(Blend._area(p)))
		assert_float(absf(Blend._area(q))).is_equal_approx(absf(Blend._area(p)), 60.0)

func test_el_emparejado_se_recuerda_al_mover() -> void:
	var a := _ring(50, 40.0)
	assert_vector(Blend._shift_of(a, Transform2D(0.0, Vector2(7, -3)) * a)).is_equal_approx(Vector2(7, -3), Vector2(0.001, 0.001))
	assert_bool(Blend._shift_of(a, _ring(50, 41.0)) == Vector2.INF).is_true()
