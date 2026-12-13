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
	var Topo = load("res://script_gdscript/shapes/topology_deform.gd")
	var TopoHandles = load("res://script_gdscript/tools/move/topology_handles.gd")
	assert(Topo != null and TopoHandles != null)

	var bounds := Rect2(0, 0, 200, 200)
	var def: Dictionary = Topo.new_deformer(bounds, {"density": 5, "symmetry": "vertical", "symmetry_pos": 100.0})
	var p_left: Dictionary = Topo.add_pin(def, Vector2(40, 100), 90.0)
	var p_right: Dictionary = Topo.add_pin(def, Vector2(160, 100), 90.0)
	# Zona protegida en el centro (cabeza/logo que no debe deformarse)
	Topo.add_protected_zone(def, Vector2(100, 40), 30.0, 1.0)

	# Mover pin izquierdo → simetría mueve automáticamente el pin derecho en espejo!
	Topo.move_pin(def, String(p_left["id"]), Vector2(20, 70))
	assert((p_right["pos"] as Vector2).is_equal_approx(Vector2(180, 70)), "Symmetry should mirror pin_right to (180, 70)")

	# Punto dentro de zona protegida NO debe moverse
	var protected_pt: Vector2 = Topo.deform_point(def, Vector2(100, 40))
	assert(protected_pt.distance_to(Vector2(100, 40)) < 1.0, "Protected zone center must remain rigid")

	# Punto cerca del pin izquierdo SÍ debe desplazarse
	var moved_pt: Vector2 = Topo.deform_point(def, Vector2(40, 100))
	assert(moved_pt.y < 85.0, "Point near moved pin should deform upward")

	# Conmutar entre modo "mesh" y modo "nodes"
	Topo.set_mode(def, "nodes")
	var node_pt: Vector2 = Topo.deform_point(def, Vector2(40, 100))
	assert(node_pt.y < 85.0, "Nodes mode should also deform smoothly")
	Topo.set_mode(def, "mesh")

	# Multi-objeto conectado
	var group_out: Array = Topo.deform_many(def, [
		PackedVector2Array([Vector2(40, 100), Vector2(100, 100)]),
		PackedVector2Array([Vector2(100, 100), Vector2(160, 100)]),
	])
	assert((group_out[0] as PackedVector2Array)[1].is_equal_approx((group_out[1] as PackedVector2Array)[0]), "Connected objects must stay seamlessly joined")

	# On-canvas handles
	var layer := Node2D.new()
	root.add_child(layer)
	var host := VectorRectangle.new()
	host.size = Vector2(200, 200)
	host.set_meta(Topo.META, def)
	layer.add_child(host)
	var th = TopoHandles.new()
	th.host = TopoHandles.target([host])
	assert(th.host == host)
	assert(th.hit(Vector2(20, 70), 1.0) == String(p_left["id"]))
	assert(Topo.remove_pin(def, String(p_right["id"])))

	print("FASE5_TOPOLOGY_DEFORM_PASS: mesh/nodes switch + symmetry + rigid zone + multi-object + handles OK")
