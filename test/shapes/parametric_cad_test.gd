extends SceneTree

var _ran := false

func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true
	_run_tests()
	quit(0)
	return true

func _run_tests() -> void:
	var Expr = load("res://script_gdscript/cad/parametric_expr.gd")
	var Solver = load("res://script_gdscript/cad/parametric_solver.gd")
	var ParamHandles = load("res://script_gdscript/tools/move/parametric_handles.gd")
	assert(Expr != null and Solver != null and ParamHandles != null)

	# 1. Expressions & dependent variables (ancho = alto * 1.5)
	var vars: Dictionary = Expr.resolve_variables({
		"alto": 80.0,
		"ancho": "alto * 1.5",
		"gap": "min(ancho, alto) / 4",
		"diag": "sqrt(ancho^2 + alto^2)",
	})
	assert(is_equal_approx(float(vars["ancho"]), 120.0), "ancho should be 120")
	assert(is_equal_approx(float(vars["gap"]), 20.0), "gap should be 20")
	assert(absf(float(vars["diag"]) - 144.222) < 0.05, "diag should be ~144.22")

	# Cycle detection must not hang
	var cyc: Dictionary = Expr.resolve_variables({"a": "b + 1", "b": "a + 1"})
	assert(cyc.has("a") and cyc.has("b"), "Cycle resolution must terminate safely")

	# 2. Geometric constraint solver on a multi-object icon
	var layer := Node2D.new()
	root.add_child(layer)
	var r1 := VectorRectangle.new()
	r1.name = "Base"
	r1.position = Vector2(100, 100)
	r1.size = Vector2(80, 80)
	layer.add_child(r1)

	var r2 := VectorRectangle.new()
	r2.name = "Icono"
	r2.position = Vector2(260, 140)
	r2.size = Vector2(50, 50)
	layer.add_child(r2)

	var r3 := VectorRectangle.new()
	r3.name = "Simetrico"
	r3.position = Vector2(0, 0)
	r3.size = Vector2(50, 50)
	layer.add_child(r3)

	var sys: Dictionary = Solver.get_system(layer)
	Solver.set_variable(sys, "alto", 80.0)
	Solver.set_variable(sys, "ancho", "alto * 1.5")
	Solver.add_constraint(sys, {"type": "expr_prop", "a": "Base", "prop": "width", "value_expr": "ancho"})
	Solver.add_constraint(sys, {"type": "horizontal", "a": "Base", "b": "Icono"})
	Solver.add_constraint(sys, {"type": "distance", "a": "Base", "b": "Icono", "value": 150.0})
	Solver.add_constraint(sys, {"type": "equal_size", "a": "Base", "b": "Icono", "ratio": 0.5})
	Solver.add_constraint(sys, {"type": "perpendicular", "a": "Base", "b": "Icono"})
	Solver.add_constraint(sys, {"type": "symmetry", "a": "Icono", "b": "Simetrico", "axis": "vertical", "axis_pos": 160.0})

	var nodes := {"Base": r1, "Icono": r2, "Simetrico": r3}
	var res: Dictionary = Solver.solve(sys, nodes, "Base")
	assert(bool(res["converged"]), "Solver should converge, max_err=%f" % float(res["max_error"]))
	assert(is_equal_approx(r1.size.x, 120.0), "Base width should be 120")
	assert(is_equal_approx(r2.size.x, 60.0) and is_equal_approx(r2.size.y, 40.0), "Icono should be 0.5x Base size")
	var c1: Vector2 = Solver.node_center(r1)
	var c2: Vector2 = Solver.node_center(r2)
	var c3: Vector2 = Solver.node_center(r3)
	assert(absf(c1.y - c2.y) < 0.2, "Base and Icono must be horizontally aligned")
	assert(absf(c1.distance_to(c2) - 150.0) < 0.5, "Distance must be 150px, got %f" % c1.distance_to(c2))
	assert(absf(angle_difference(r1.rotation + PI * 0.5, r2.rotation)) < 0.01, "Icono must be perpendicular to Base")
	assert(absf(c3.x - (320.0 - c2.x)) < 0.5 and absf(c3.y - c2.y) < 0.5, "Simetrico must mirror Icono across x=160")

	# 3. Smart auto-constraint detection
	var sug: Array = Solver.detect_suggestions([r1, r2, r3], 6.0)
	assert(sug.size() >= 1, "Should detect horizontal alignment suggestions")

	# 4. On-canvas dimension handle drag
	var ph = ParamHandles.new()
	ph.root_layer = ParamHandles.find_layer([r1])
	assert(ph.root_layer == layer, "find_layer should find parametric root")
	var dh: Array = ParamHandles.dimension_handles(layer)
	var dist_h: Dictionary = {}
	for h in dh:
		if String(h["type"]) == "distance":
			dist_h = h
			break
	assert(not dist_h.is_empty(), "Should expose distance handle")
	assert(ph.hit(dist_h["mid"], 1.0) == String(dist_h["id"]), "hit() should detect distance handle")
	ph.begin(String(dist_h["id"]), dist_h["mid"])
	ph.update(dist_h["mid"] + Vector2(50, 0))
	ph.finish()
	assert(absf(Solver.node_center(r1).distance_to(Solver.node_center(r2)) - 200.0) < 1.0, "Dragging dimension handle should update distance to 200px")

	print("FASE3_PARAMETRIC_CAD_PASS: expressions + 6 constraints + auto-detect(%d) + on-canvas dim drag OK" % sug.size())
