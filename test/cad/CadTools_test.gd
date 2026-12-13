extends GdUnitTestSuite

## CAD (revisión 2026-12-11): reglas nuevas, fijar, pincel y Bézier sin
## deformar, Ctrl+Z del panel y cotas de un objeto en el lienzo.

const Solver = preload("res://script_gdscript/cad/parametric_solver.gd")
const ParamHandles = preload("res://script_gdscript/tools/move/parametric_handles.gd")
const HandleUndo = preload("res://script_gdscript/tools/move/handle_undo.gd")

var _layer: Node2D

func before_test() -> void:
	_layer = Node2D.new()
	add_child(_layer)
	auto_free(_layer)

func _rect(nm: String, pos: Vector2, sz: Vector2) -> VectorRectangle:
	var r := VectorRectangle.new()
	r.name = nm
	r.size = sz
	r.position = pos
	_layer.add_child(r)
	return r

func _nodes() -> Dictionary:
	var m := {}
	for c in _layer.get_children():
		m[String(c.name)] = c
	return m

func test_fijar_no_se_mueve_y_mueve_al_otro() -> void:
	var a := _rect("A", Vector2(100, 100), Vector2(40, 40))
	var b := _rect("B", Vector2(300, 180), Vector2(40, 40))
	var sys := Solver.new_system()
	Solver.add_constraint(sys, {"type": "fix", "a": "A"})
	Solver.add_constraint(sys, {"type": "horizontal", "a": "B", "b": "A"})
	Solver.solve(sys, _nodes())
	assert_vector(a.position).is_equal_approx(Vector2(100, 100), Vector2(0.01, 0.01))
	assert_float(b.position.y).is_equal_approx(100.0, 0.01)

func test_mismo_centro_y_punto_medio() -> void:
	var a := _rect("A", Vector2(0, 0), Vector2(20, 20))
	var b := _rect("B", Vector2(200, 100), Vector2(20, 20))
	var m := _rect("M", Vector2(10, 300), Vector2(20, 20))
	var sys := Solver.new_system()
	Solver.add_constraint(sys, {"type": "midpoint", "a": "A", "b": "B", "m": "M"})
	Solver.solve(sys, _nodes())
	assert_vector(m.position).is_equal_approx(Vector2(100, 50), Vector2(0.01, 0.01))
	var sys2 := Solver.new_system()
	Solver.add_constraint(sys2, {"type": "coincident", "a": "A", "b": "B"})
	Solver.solve(sys2, _nodes(), "A")
	assert_vector(b.position).is_equal_approx(a.position, Vector2(0.01, 0.01))

func test_distancia_horizontal_con_signo() -> void:
	var a := _rect("A", Vector2(100, 100), Vector2(20, 20))
	var b := _rect("B", Vector2(150, 260), Vector2(20, 20))
	var sys := Solver.new_system()
	Solver.add_constraint(sys, {"type": "hdistance", "a": "A", "b": "B", "value": -80.0})
	Solver.solve(sys, _nodes(), "A")
	assert_float(b.position.x - a.position.x).is_equal_approx(-80.0, 0.01)
	assert_float(b.position.y).is_equal_approx(260.0, 0.01)   # no toca la otra coordenada

func test_alinear_bordes_izquierdos() -> void:
	var a := _rect("A", Vector2(100, 100), Vector2(100, 40))   # borde izq. = 50
	var b := _rect("B", Vector2(300, 200), Vector2(40, 40))
	var sys := Solver.new_system()
	Solver.add_constraint(sys, {"type": "align_edge", "a": "A", "b": "B", "side": "left"})
	Solver.solve(sys, _nodes(), "A")
	assert_float(b.position.x - 20.0).is_equal_approx(50.0, 0.01)

func test_pincel_escala_puntos_no_el_grosor() -> void:
	var ln := Line2D.new()
	ln.name = "Trazo"
	ln.points = PackedVector2Array([Vector2(0, 0), Vector2(100, 50)])
	ln.width = 8.0
	_layer.add_child(ln)
	Solver.set_node_size(ln, Vector2(200, 100))
	assert_vector(ln.scale).is_equal(Vector2.ONE)
	assert_float(ln.width).is_equal(8.0)
	var sz := Solver.node_size(ln)
	assert_float(sz.x).is_equal_approx(200.0, 0.01)
	assert_float(sz.y).is_equal_approx(100.0, 0.01)

func test_fusion_pasos_por_formula() -> void:
	var r := _rect("Base", Vector2(100, 100), Vector2(40, 40))
	var g: Node2D = load("res://script_gdscript/shapes/blend.gd").make_transform(r, {"steps": 4})
	g.name = "F3D"
	var sys := Solver.new_system()
	Solver.add_constraint(sys, {"type": "expr_prop", "a": "F3D", "prop": "blend:steps", "value": 9.0})
	Solver.solve(sys, _nodes())
	assert_int(int(load("res://script_gdscript/shapes/blend.gd").params(g)["steps"])).is_equal(9)

func test_cota_de_ancho_en_lienzo_y_arrastre() -> void:
	var a := _rect("A", Vector2(200, 200), Vector2(100, 50))
	var sys := Solver.get_system(_layer)
	Solver.add_constraint(sys, {"type": "expr_prop", "a": "A", "prop": "width", "value": 100.0, "dim": true, "id": "w1"})
	var hs := ParamHandles.dimension_handles(_layer, 1.0)
	assert_int(hs.size()).is_equal(1)
	assert_bool(bool(hs[0]["draggable"])).is_true()
	var ph := ParamHandles.new()
	ph.root_layer = _layer
	var mid: Vector2 = hs[0]["mid"]
	assert_str(ph.hit(mid, 1.0)).is_equal("w1")
	ph.begin("w1", mid, 1.0)
	ph.update(mid + Vector2(30, 0))
	assert_float(Solver.node_size(a).x).is_equal_approx(130.0, 0.6)

func test_deshacer_regla_restaura_figuras_y_sistema() -> void:
	var a := _rect("A", Vector2(100, 100), Vector2(40, 40))
	var b := _rect("B", Vector2(300, 180), Vector2(40, 40))
	var before := ParamHandles.snapshot_layer(_layer)
	var sys := Solver.get_system(_layer)
	Solver.add_constraint(sys, {"type": "horizontal", "a": "A", "b": "B"})
	Solver.solve(sys, _nodes(), "A")
	assert_float(b.position.y).is_equal_approx(100.0, 0.01)
	assert_bool(HandleUndo.commit("CAD · prueba", before, ParamHandles.snapshot_layer(_layer))).is_true()
	get_tree().root.get_node("HistoryManager").undo()
	assert_float(b.position.y).is_equal_approx(180.0, 0.01)
	assert_int((Solver.get_system(_layer).get("constraints", []) as Array).size()).is_equal(0)

func test_deshacer_bezier_restaura_la_curva() -> void:
	var vp := VectorPath.new()
	vp.name = "Curva"
	var c := Curve2D.new()
	c.add_point(Vector2(0, 0))
	c.add_point(Vector2(100, 0))
	c.add_point(Vector2(100, 80))
	vp.curve = c
	_layer.add_child(vp)
	var before := ParamHandles.snapshot_layer(_layer)
	Solver.set_node_size(vp, Vector2(200, 160))
	assert_float(vp.curve.get_point_position(1).x).is_equal_approx(150.0, 0.5)
	HandleUndo.commit("CAD · prueba curva", before, ParamHandles.snapshot_layer(_layer))
	get_tree().root.get_node("HistoryManager").undo()
	assert_vector(vp.curve.get_point_position(1)).is_equal_approx(Vector2(100, 0), Vector2(0.01, 0.01))
