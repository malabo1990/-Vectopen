extends GdUnitTestSuite

## Materiales: biblioteca de 22 plantillas, materiales propios, edición con
## copia automática, deshacer y aplicación rápida (2026-12-11).

const VectorMat = preload("res://script_gdscript/shapes/vector_material.gd")

var _layer: Node2D
var _r: VectorRectangle
var _p: Control

func before_test() -> void:
	_layer = Node2D.new()
	add_child(_layer)
	auto_free(_layer)
	_r = VectorRectangle.new()
	_r.size = Vector2(100, 80)
	_layer.add_child(_r)
	get_tree().root.get_node("SelectionManager").set_selection([_r])
	_p = load("res://script_gdscript/ui/panels/effects/material_panel.gd").new()
	add_child(_p)
	auto_free(_p)
	await get_tree().process_frame

func after_test() -> void:
	get_tree().root.get_node("SelectionManager").set_selection([])

func test_veintidos_plantillas_en_familias() -> void:
	var order := VectorMat.library_order()
	assert_int(order.size()).is_equal(22)
	assert_int(VectorMat.PRESETS.size()).is_equal(22)
	for id in VectorMat.PRESETS.keys():
		assert_bool(order.has(id)).is_true()
	assert_object(_p.find_child("Preset_ruby", true, false)).is_not_null()

func test_filtro_por_familia() -> void:
	_p._set_category("glass")
	assert_bool((_p.find_child("Preset_ruby", true, false) as Control).visible).is_true()
	assert_bool((_p.find_child("Preset_gold", true, false) as Control).visible).is_false()
	_p._set_category("")
	assert_bool((_p.find_child("Preset_gold", true, false) as Control).visible).is_true()

func test_editar_plantilla_crea_copia_propia() -> void:
	_p._apply_material("gold")
	assert_str(String(_r.get_meta(VectorMat.NODE_META))).is_equal("gold")
	_p._on_patch({"roughness": 0.9})
	var id := String(_r.get_meta(VectorMat.NODE_META))
	assert_str(id).starts_with("mat_")
	var lib := VectorMat.get_library(_layer)
	assert_float(float(lib[id]["roughness"])).is_equal(0.9)
	assert_str(String(lib[id]["name"])).contains("Oro")
	# la plantilla no cambia
	assert_float(float(VectorMat.PRESETS["gold"]["roughness"])).is_equal(0.18)
	assert_object(_p.find_child("Mine_" + id, true, false)).is_not_null()

func test_edicion_un_paso_de_deshacer() -> void:
	_p._new_material(false)
	var id := String(_r.get_meta(VectorMat.NODE_META))
	var m0 := float(VectorMat.get_library(_layer)[id]["metallic"])
	_p._on_patch({"metallic": 0.5})
	_p._on_patch({"metallic": 0.7})
	_p._on_patch({"metallic": 0.8})
	_p._commit_patch()
	assert_float(float(VectorMat.get_library(_layer)[id]["metallic"])).is_equal(0.8)
	get_tree().root.get_node("HistoryManager").undo()
	assert_float(float(VectorMat.get_library(_layer)[id]["metallic"])).is_equal(m0)

func test_nuevo_material_se_deshace_entero() -> void:
	_p._new_material(false)
	assert_int(VectorMat.custom_ids(_layer).size()).is_equal(1)
	get_tree().root.get_node("HistoryManager").undo()
	assert_int(VectorMat.custom_ids(_layer).size()).is_equal(0)
	assert_bool(_r.has_meta(VectorMat.NODE_META)).is_false()

func test_aplicacion_rapida_solo_a_sus_objetos() -> void:
	var r2 := VectorRectangle.new()
	_layer.add_child(r2)
	_p._new_material(false)
	var id := String(_r.get_meta(VectorMat.NODE_META))
	VectorMat.assign(r2, "chrome", _layer)
	var users := VectorMat.users(_layer, id)
	assert_array(users).contains_exactly([_r])
	VectorMat.patch_fast(_layer, id, {"metallic": 0.33}, users)
	var sm = _r.get("vector_material") if "vector_material" in _r else _r.material
	assert_float(float((sm as ShaderMaterial).get_shader_parameter("metallic"))).is_equal_approx(0.33, 0.001)
	var sm2 = r2.get("vector_material") if "vector_material" in r2 else r2.material
	assert_float(float((sm2 as ShaderMaterial).get_shader_parameter("metallic"))).is_not_equal(0.33)
