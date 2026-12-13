extends GdUnitTestSuite

## Revisión 2026-12-11: los tiradores nuevos de 0.4.0 (envolvente, malla,
## cotas CAD, texto en trazado) y los paneles de material / adaptación no se
## podían deshacer. HandleUndo registra un paso de Ctrl+Z con el antes y el
## después.

const HandleUndo = preload("res://script_gdscript/tools/move/handle_undo.gd")
const EnvelopeWarp = preload("res://script_gdscript/shapes/envelope_warp.gd")
const Topo = preload("res://script_gdscript/shapes/topology_deform.gd")
const Responsive = preload("res://script_gdscript/shapes/responsive_layout.gd")

func _hm() -> Node:
	return get_tree().root.get_node("HistoryManager")

func _node() -> Node2D:
	var n := Node2D.new()
	add_child(n)
	auto_free(n)
	return n

func test_envolvente_se_deshace_y_rehace() -> void:
	var n := _node()
	EnvelopeWarp.attach(n, "flag", 0.4)
	var before := HandleUndo.snapshot([n], [EnvelopeWarp.META])
	EnvelopeWarp.set_control_point(n, 0, Vector2(-0.3, -0.2))
	var moved: Dictionary = (n.get_meta(EnvelopeWarp.META) as Dictionary).duplicate(true)
	assert_bool(HandleUndo.commit("Envolvente · mover punto", before, HandleUndo.snapshot([n], [EnvelopeWarp.META]))).is_true()
	_hm().undo()
	assert_str(var_to_str(n.get_meta(EnvelopeWarp.META))).is_equal(var_to_str(before[0]["meta"][EnvelopeWarp.META]))
	_hm().redo()
	assert_str(var_to_str(n.get_meta(EnvelopeWarp.META))).is_equal(var_to_str(moved))

func test_sin_cambios_no_crea_paso() -> void:
	var n := _node()
	EnvelopeWarp.attach(n, "arch_upper", 0.4)
	var a := HandleUndo.snapshot([n], [EnvelopeWarp.META])
	assert_bool(HandleUndo.commit("nada", a, HandleUndo.snapshot([n], [EnvelopeWarp.META]))).is_false()

func test_deshacer_quitar_malla_la_devuelve() -> void:
	var n := _node()
	var def := Topo.new_deformer(Rect2(0, 0, 100, 100), {"density": 4})
	Topo.add_pin(def, Vector2(50, 50), 60.0)
	n.set_meta(Topo.META, def)
	var before := HandleUndo.snapshot([n], [Topo.META])
	n.remove_meta(Topo.META)
	HandleUndo.commit("Quitar malla", before, HandleUndo.snapshot([n], [Topo.META]))
	_hm().undo()
	assert_bool(n.has_meta(Topo.META)).is_true()
	_hm().redo()
	assert_bool(n.has_meta(Topo.META)).is_false()

func test_propiedades_de_figura_y_visibilidad() -> void:
	var n := _node()
	n.position = Vector2(10, 20)
	var before := HandleUndo.snapshot([n], [], true, ["visible"])
	n.position = Vector2(300, 40)
	n.visible = false
	HandleUndo.commit("Adaptar", before, HandleUndo.snapshot([n], [], true, ["visible"]))
	_hm().undo()
	assert_vector(n.position).is_equal(Vector2(10, 20))
	assert_bool(n.visible).is_true()

func test_adaptar_composicion_se_deshace() -> void:
	var root := Node2D.new()
	add_child(root)
	auto_free(root)
	var a := Node2D.new()
	a.position = Vector2(500, 300)
	root.add_child(a)
	var kids := [a]
	var before := HandleUndo.snapshot([root], [Responsive.DOC_META]) \
		+ HandleUndo.snapshot(kids, [Responsive.BASE_META, Responsive.RULE_META], true, ["visible"])
	Responsive.apply_preset(root, "mobile")
	HandleUndo.commit("Adaptar", before, HandleUndo.snapshot([root], [Responsive.DOC_META]) \
		+ HandleUndo.snapshot(kids, [Responsive.BASE_META, Responsive.RULE_META], true, ["visible"]))
	_hm().undo()
	assert_vector(a.position).is_equal(Vector2(500, 300))
	assert_bool(root.has_meta(Responsive.DOC_META)).is_false()
	assert_bool(a.has_meta(Responsive.BASE_META)).is_false()
