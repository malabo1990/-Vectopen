extends GdUnitTestSuite

## Director de efectos: barra de efectos y tiradores nuevos (2026-12-11).

const FxTool = preload("res://script_gdscript/tools/FxDirectorTool.gd")

var _tool
var _r: VectorRectangle

func before_test() -> void:
	_tool = auto_free(FxTool.new())
	add_child(_tool)
	_r = VectorRectangle.new()
	_r.size = Vector2(200, 100)
	_r.position = Vector2(400, 300)
	add_child(_r)
	auto_free(_r)

func _fx(t: String) -> Dictionary:
	for f in _r.effects:
		if String(f.get("type", "")) == t:
			return f
	return {}

func test_tiradores_nuevos_por_efecto() -> void:
	_tool._add_effect(_r, "Gradient Overlay")
	_tool._add_effect(_r, "Bevel Emboss")
	_tool._add_effect(_r, "Extrusion")
	var hs: Dictionary = _tool.handles(_r)
	assert_array(hs.keys()).contains(["grad", "light", "extrude"])

func test_foco_muestra_solo_sus_tiradores() -> void:
	_tool._add_effect(_r, "Drop Shadow")
	_tool._add_effect(_r, "Outline")
	_tool._focus = 1
	var hs: Dictionary = _tool.handles(_r)
	assert_array(hs.keys()).contains_exactly(["outline"])
	_tool._focus = -1
	assert_int(_tool.handles(_r).size()).is_equal(3)

func test_angulo_degradado_con_mayus() -> void:
	_tool._add_effect(_r, "Gradient Overlay")
	_tool._drag = "grad"
	_tool._drag_fx = 0
	_tool._apply_drag(_r, _r.to_global(Vector2(0, 40)), true)   # abajo = 90°
	assert_float(float(_fx("Gradient Overlay")["angle"])).is_equal(90.0)

func test_luz_del_bisel_sigue_al_raton() -> void:
	_tool._add_effect(_r, "Bevel Emboss")
	_tool._drag = "light"
	_tool._drag_fx = 0
	_tool._apply_drag(_r, _r.to_global(Vector2(-300, 0)), false)   # izquierda = 180°
	assert_float(float(_fx("Bevel Emboss")["azimuth"])).is_equal_approx(180.0, 0.6)

func test_extrusion_profundidad_y_angulo() -> void:
	_tool._add_effect(_r, "Extrusion")
	_tool._drag = "extrude"
	_tool._drag_fx = 0
	# derecha del centro: borde a 100 px; 150 px → profundidad ~42 (con 8 px de margen)
	_tool._apply_drag(_r, _r.to_global(Vector2(150, 0)), false)
	var f := _fx("Extrusion")
	assert_float(float(f["angle"])).is_equal(0.0)
	assert_float(float(f["depth"])).is_equal_approx(42.0, 1.0)

func test_arrastrar_fila_cambia_valor_y_se_deshace() -> void:
	_tool._add_effect(_r, "Outline")
	var w0 := float(_fx("Outline")["width"])
	_tool._bar_action(_r, "row:0", Vector2(100, 100))
	_tool._scrub(_r, 140.0, false)   # +40 px · 0.25
	assert_float(float(_fx("Outline")["width"])).is_equal_approx(w0 + 10.0, 0.01)
	assert_str(FxTool.value_text(_fx("Outline"))).is_equal("12.0 px")

func test_ojo_y_quitar_con_deshacer() -> void:
	_tool._add_effect(_r, "Drop Shadow")
	_tool._bar_action(_r, "eye:0", Vector2.ZERO)
	assert_bool(bool(_fx("Drop Shadow")["enabled"])).is_false()
	assert_int(_tool.handles(_r).size()).is_equal(0)   # pausado: sin tiradores
	_tool._bar_action(_r, "del:0", Vector2.ZERO)
	assert_int((_r.effects as Array).size()).is_equal(0)
	var hm = get_tree().root.get_node("HistoryManager")
	hm.undo()
	assert_int((_r.effects as Array).size()).is_equal(1)
	hm.undo()
	assert_bool(bool(_fx("Drop Shadow")["enabled"])).is_true()

func test_anadir_rapido_si_ya_existe_lo_elige() -> void:
	_tool._bar_action(_r, "Outline", Vector2.ZERO)
	assert_int((_r.effects as Array).size()).is_equal(1)
	_tool._focus = -1
	_tool._bar_action(_r, "Outline", Vector2.ZERO)
	assert_int((_r.effects as Array).size()).is_equal(1)
	assert_int(_tool._focus).is_equal(0)

func test_menu_anade_cualquiera_de_los_diez() -> void:
	_tool._bar_action(_r, "menu", Vector2.ZERO)
	assert_bool(_tool._menu_open).is_true()
	_tool._bar_action(_r, "add:3D", Vector2.ZERO)
	assert_bool(_tool._menu_open).is_false()
	assert_str(String(_r.effects[0]["type"])).is_equal("3D")
	assert_array(_tool.handles(_r).keys()).contains(["light3d"])
