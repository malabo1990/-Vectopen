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
	var Solver = load("res://script_gdscript/cad/parametric_solver.gd")
	var BezierCAD = load("res://script_gdscript/cad/bezier_cad.gd")
	var VectorPathScript = load("res://script_gdscript/shapes/VectorPath.gd")
	var VectorMat = load("res://script_gdscript/shapes/vector_material.gd")

	var layer := Node2D.new()
	root.add_child(layer)

	# 1. Trazado Bézier (VectorPath) con restricciones de nodos y segmentos + variables del documento
	var path := Path2D.new()
	path.set_script(VectorPathScript)
	path.name = "BezierCad"
	path.closed = true
	var c := Curve2D.new()
	c.add_point(Vector2(0, 0))
	c.add_point(Vector2(102, 3))    # casi horizontal
	c.add_point(Vector2(98, 95))    # casi vertical
	c.add_point(Vector2(2, 92))     # casi paralelo / igual
	path.curve = c
	layer.add_child(path)

	var sugs: Array = BezierCAD.detect_suggestions(path, 6.0)
	assert(sugs.size() >= 3, "BezierCAD should auto-detect horizontal/vertical/parallel/equal segments")

	var sys: Dictionary = Solver.get_system(layer)
	Solver.set_variable(sys, "lado", 140.0)
	Solver.set_variable(sys, "margen", "lado / 10")
	Solver.set_variable(sys, "lados_poly", 7.0)

	BezierCAD.add_constraint(path, {"type": "seg_horizontal", "a": 0, "b": 1})
	BezierCAD.add_constraint(path, {"type": "seg_length", "a": 0, "b": 1, "value_expr": "lado"})
	BezierCAD.add_constraint(path, {"type": "seg_perpendicular", "a1": 0, "b1": 1, "a2": 1, "b2": 2})
	BezierCAD.add_constraint(path, {"type": "seg_equal_length", "a1": 0, "b1": 1, "a2": 1, "b2": 2, "ratio": 1.0})
	BezierCAD.add_constraint(path, {"type": "pt_tangent", "idx": 2})

	# 2. Formas geométricas (Rect, Polygon regular, Star) + Efecto PathFx + Material PBR
	var rect := VectorRectangle.new()
	rect.name = "GeoRect"
	rect.position = Vector2(320, 120)
	rect.size = Vector2(100, 60)
	rect.effects = [{"type": "Offset Path", "enabled": true, "distance": 4.0, "join": 1, "miter": 4.0}]
	layer.add_child(rect)
	VectorMat.assign(rect, "gold", layer)

	var poly := VectorPolygon.new()
	poly.name = "GeoPoly"
	poly.is_regular = true
	poly.sides = 5
	poly.radius = 40.0
	poly.position = Vector2(520, 120)
	layer.add_child(poly)

	var star := VectorStar.new()
	star.name = "GeoStar"
	star.position = Vector2(520, 260)
	star.size = Vector2(80, 80)
	star.points_count = 5
	layer.add_child(star)

	# Enlazar fórmulas a geometría, efectos PathFx y material PBR
	Solver.add_constraint(sys, {"type": "expr_prop", "a": "GeoRect", "prop": "corner_radius", "value_expr": "margen"})
	Solver.add_constraint(sys, {"type": "expr_prop", "a": "GeoRect", "prop": "fx:Offset Path:distance", "value_expr": "margen * 1.5"})
	Solver.add_constraint(sys, {"type": "expr_prop", "a": "GeoRect", "prop": "mat:bevel_strength", "value": 0.85})
	Solver.add_constraint(sys, {"type": "expr_prop", "a": "GeoPoly", "prop": "sides", "value_expr": "lados_poly"})
	Solver.add_constraint(sys, {"type": "expr_prop", "a": "GeoStar", "prop": "sides", "value_expr": "lados_poly"})
	Solver.add_constraint(sys, {"type": "expr_prop", "a": "GeoStar", "prop": "stroke_width", "value_expr": "margen / 2"})
	Solver.add_constraint(sys, {"type": "equal_size", "a": "GeoRect", "b": "BezierCad", "ratio": 1.0})

	var nodes := {"BezierCad": path, "GeoRect": rect, "GeoPoly": poly, "GeoStar": star}
	Solver.solve(sys, nodes, "GeoRect")

	# Verificar Bézier CAD resuelto por variables del documento
	var p0: Vector2 = path.curve.get_point_position(0)
	var p1: Vector2 = path.curve.get_point_position(1)
	var p2: Vector2 = path.curve.get_point_position(2)
	assert(absf(p0.y - p1.y) < 0.5, "Bezier seg 0-1 must be horizontal")
	assert(absf(p0.distance_to(p1) - 140.0) < 1.0, "Bezier seg 0-1 length must match variable 'lado'=140, got %.2f" % p0.distance_to(p1))
	assert(absf(p1.distance_to(p2) - 140.0) < 1.5, "Bezier seg 1-2 equal length must be 140, got %.2f" % p1.distance_to(p2))
	var dot := (p1 - p0).normalized().dot((p2 - p1).normalized())
	assert(absf(dot) < 0.05, "Bezier seg 1-2 must be perpendicular to seg 0-1, dot=%.3f" % dot)
	assert(path.curve.get_point_out(2).length() > 1.0, "pt_tangent should create smooth handles")

	# Verificar propiedades geométricas + Efectos + Material dirigidos por fórmulas CAD
	assert(is_equal_approx(float(rect.corner_radius), 14.0), "Rect corner_radius should be margen=14")
	assert(is_equal_approx(float((rect.effects[0] as Dictionary)["distance"]), 21.0), "PathFx Offset Path distance should be 21")
	var lib_m: Dictionary = VectorMat.get_library(layer)
	assert(is_equal_approx(float((lib_m["gold"] as Dictionary)["bevel_strength"]), 0.85), "Material bevel_strength should be 0.85")
	assert(int(poly.sides) == 7, "Polygon sides should be 7")
	assert(int(star.points_count) == 7, "Star points_count should be 7")
	assert(is_equal_approx(float(star.stroke_width), 7.0), "Star stroke_width should be 7")

	# Verificar centro real en formas centradas
	assert(Solver.node_center(rect).is_equal_approx(rect.position), "Centered VectorRectangle center must equal position")

	# Verificar migración de restricciones al convertir a curvas (to_bezier)
	var migrated: int = Solver.migrate_node(layer, "GeoRect", "GeoRect_Bezier")
	assert(migrated >= 3, "migrate_node should transfer all constraints from GeoRect to converted Bezier")

	print("CAD_BEZIER_GEO_FX_PASS: Bezier(%d sugs, 140px perp/eq/tan) + Geo(Rect/Poly/Star) + PathFx + Material + Migrate(%d) OK" % [sugs.size(), migrated])
