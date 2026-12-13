extends GdUnitTestSuite

## Barra de navegación 3D del lienzo (2026-12-11).

const Model3DHandles = preload("res://script_gdscript/tools/move/model3d_handles.gd")

var _m: VectorModel3D

func before_test() -> void:
	_m = VectorModel3D.new()
	_m.size = Vector2(200, 160)
	_m.position = Vector2(300, 300)
	add_child(_m)
	auto_free(_m)

func test_objetivo_solo_un_modelo_3d() -> void:
	assert_object(Model3DHandles.target([_m])).is_same(_m)
	assert_object(Model3DHandles.target([_m, Node2D.new()])).is_null()
	var n := auto_free(Node2D.new()) as Node2D
	assert_object(Model3DHandles.target([n])).is_null()

func test_botones_a_la_derecha_y_tamano_fijo_en_pantalla() -> void:
	var lay1 := Model3DHandles.layout(_m, 1.0)
	var lay2 := Model3DHandles.layout(_m, 2.0)
	assert_int(lay1.size()).is_equal(8)
	var r: Rect2 = lay1["orbit"]
	assert_float(r.position.x).is_greater(400.0)   # borde derecho del modelo = 400
	assert_float((lay2["orbit"] as Rect2).size.x).is_equal_approx(r.size.x * 0.5, 0.01)

func test_clic_encuentra_cada_boton() -> void:
	var h := Model3DHandles.new()
	h.model = _m
	var lay := Model3DHandles.layout(_m, 1.0)
	for id in lay:
		assert_str(h.hit((lay[id] as Rect2).get_center(), 1.0)).is_equal(String(id))
	assert_str(h.hit(Vector2(300, 300), 1.0)).is_equal("")

func test_arrastrar_orbita_gira_la_vista() -> void:
	var h := Model3DHandles.new()
	h.model = _m
	var yaw0 := _m.view_yaw
	h.press("orbit", Vector2(500, 300), null)
	h.update(Vector2(560, 300), 1.0)
	h.finish()
	assert_float(_m.view_yaw).is_not_equal(yaw0)

func test_girar_luz_se_deshace() -> void:
	var h := Model3DHandles.new()
	h.model = _m
	var l0 := _m.light_rotation
	h.press("light", Vector2(500, 300), null)
	h.update(Vector2(540, 320), 1.0)
	h.finish()
	assert_bool(_m.light_rotation.is_equal_approx(l0)).is_false()
	get_tree().root.get_node("HistoryManager").undo()
	assert_vector(_m.light_rotation).is_equal_approx(l0, Vector3(0.01, 0.01, 0.01))

func test_proyeccion_se_deshace_y_esc_cancela_luz() -> void:
	var h := Model3DHandles.new()
	h.model = _m
	h.press("ortho", Vector2.ZERO, null)
	assert_bool(_m.camera_ortho).is_true()
	get_tree().root.get_node("HistoryManager").undo()
	assert_bool(_m.camera_ortho).is_false()
	var l0 := _m.light_rotation
	h.press("light", Vector2(500, 300), null)
	h.update(Vector2(540, 320), 1.0)
	h.cancel()
	assert_vector(_m.light_rotation).is_equal_approx(l0, Vector3(0.01, 0.01, 0.01))

# ── tiradores paramétricos 3D ────────────────────────────────────────────────
const Params = preload("res://script_gdscript/tools/move/model3d_param_handles.gd")

func _extruded() -> VectorModel3D:
	_m.extrude_pieces = [{"rings": [PackedVector2Array([Vector2(0, 0), Vector2(100, 0), Vector2(100, 80), Vector2(0, 80)])],
		"color": Color.CORNFLOWER_BLUE, "z": 0.0, "depth_scale": 1.0}]
	return _m

func test_param_objetivo_y_tiradores_segun_modo() -> void:
	assert_object(Params.target([_m])).is_null()   # cubo de ejemplo: sin parámetros
	_extruded()
	assert_object(Params.target([_m])).is_same(_m)
	var h := Params.new()
	h.model = _m
	assert_array(h.points(1.0).keys()).contains_exactly_in_any_order(["depth", "bevel", "shadow"])
	_m.mode3d = "revolve"
	assert_array(h.points(1.0).keys()).contains_exactly_in_any_order(["angle", "sides", "axis", "shadow"])

func test_param_profundidad_arrastre_y_deshacer() -> void:
	_extruded()
	var h := Params.new()
	h.model = _m
	var p: Vector2 = h.points(1.0)["depth"]
	assert_str(h.hit(p, 1.0)).is_equal("depth")
	var d0 := _m.extrude_depth
	h.begin("depth", p)
	h.update(p + Vector2(20, 20), 1.0, false)
	h.finish()
	assert_float(_m.extrude_depth).is_equal_approx(d0 + 40.0, 0.01)
	get_tree().root.get_node("HistoryManager").undo()
	assert_float(_m.extrude_depth).is_equal_approx(d0, 0.01)

func test_param_sombra_suelo_se_enciende_y_esc_cancela() -> void:
	_extruded()
	var h := Params.new()
	h.model = _m
	var p: Vector2 = h.points(1.0)["shadow"]
	h.begin("shadow", p)
	h.update(p + Vector2(0, 60), 1.0, false)
	assert_bool(_m.ground_shadow).is_true()
	assert_float(_m.ground_shadow_strength).is_equal_approx(0.5, 0.02)
	h.cancel()
	assert_bool(_m.ground_shadow).is_false()

func test_param_angulo_revolucion_con_mayus() -> void:
	_extruded()
	_m.mode3d = "revolve"
	var h := Params.new()
	h.model = _m
	var c := Model3DHandles._model_rect(_m).get_center()
	h.begin("angle", h.points(1.0)["angle"])
	h.update(c + Vector2(0, 100), 1.0, true)   # abajo = 180°
	h.finish()
	assert_float(_m.revolve_angle).is_equal_approx(180.0, 0.5)
