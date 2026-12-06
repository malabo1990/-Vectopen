## Cursor moderno: dibujo, estados automáticos, gota de color y tooltips.
## (no toca las preferencias guardadas: cambia los campos y llama a apply_modern)
extends GdUnitTestSuite

const Kit = preload("res://script_gdscript/ui/cursor/cursor_kit.gd")

var sc
var _was_on := true
var _was_scale := 1.0

func before_test() -> void:
	sc = get_tree().root.get_node("SmartCursor")
	_was_on = sc.modern_enabled
	_was_scale = sc.cursor_scale
	sc.modern_enabled = true
	sc.cursor_scale = 1.0
	sc._flash_left = 0.0
	sc._busy = 0
	sc._hover_disabled = false
	sc.apply_modern()

func after_test() -> void:
	sc._flash_left = 0.0
	sc._busy = 0
	sc._hover_disabled = false
	sc.set_eyedropper(Callable())
	sc.modern_enabled = _was_on
	sc.cursor_scale = _was_scale
	sc.apply_modern()

func test_dibujo_a_cada_tamano() -> void:
	for st in ["normal", "cancel", "disabled", "confirm", "wait"]:
		var t1: Texture2D = Kit.texture(st, 1.0)
		var t2: Texture2D = Kit.texture(st, 2.0)
		assert_object(t1).is_not_null()
		assert_int(t1.get_width()).is_equal(32)
		assert_int(t2.get_width()).is_equal(64)
	assert_vector(Kit.hotspot(2.0)).is_equal(Vector2(9, 9))
	# la espera tiene fotogramas distintos (gira)
	var a := Kit.texture("wait", 1.0, 0).get_image().get_data()
	var b := Kit.texture("wait", 1.0, 4).get_image().get_data()
	assert_bool(a == b).is_false()

func test_colores_de_estado() -> void:
	var img := Kit.texture("cancel", 2.0).get_image()
	var c := img.get_pixel(30, 18)          # dentro del triángulo
	assert_bool(c.r > 0.8 and c.g < 0.3).is_true()
	var g := Kit.texture("confirm", 2.0).get_image().get_pixel(30, 18)
	assert_bool(g.g > 0.4 and g.r < 0.3).is_true()

func test_destello_verde_al_confirmar() -> void:
	var hm = get_tree().root.get_node("HistoryManager")
	hm.register_action("prueba cursor")
	hm.add_do(func() -> void: pass)
	hm.add_undo(func() -> void: pass)
	hm.commit()
	assert_str(sc.current_arrow_state()).is_equal("confirm")
	sc._modern_tick(0.5)
	assert_str(sc.current_arrow_state()).is_equal("normal")
	hm.undo()

func test_esc_destello_rojo() -> void:
	var ev := InputEventKey.new()
	ev.keycode = KEY_ESCAPE
	ev.pressed = true
	sc._input(ev)
	assert_str(sc.current_arrow_state()).is_equal("cancel")

func test_espera_y_sin_atascos() -> void:
	sc.set_busy(true)
	assert_str(sc.current_arrow_state()).is_equal("wait")
	sc.set_busy(false)
	assert_str(sc.current_arrow_state()).is_equal("normal")
	sc.set_busy(true)
	sc._modern_tick(sc.BUSY_TIMEOUT_S + 1.0)      # nadie avisó del final
	assert_str(sc.current_arrow_state()).is_equal("normal")

func test_gris_sobre_desactivado() -> void:
	sc._hover_disabled = true
	assert_str(sc.current_arrow_state()).is_equal("disabled")

func test_apagado_no_cambia_nada() -> void:
	sc.modern_enabled = false
	sc.apply_modern()
	assert_object(sc.arrow_texture()).is_null()
	sc.flash("confirm")
	assert_str(sc.current_arrow_state()).is_equal("normal")

func test_gota_de_color() -> void:
	sc.set_eyedropper(func(_p: Vector2) -> Color: return Color(1, 0, 0), "RGB")
	assert_bool(sc.is_eyedropper_active()).is_true()
	sc.set_eyedropper(Callable())
	assert_bool(sc.is_eyedropper_active()).is_false()

func test_tooltip_con_estilo_nuevo() -> void:
	var tm = get_tree().root.get_node("ThemeManager")
	var th: Theme = tm._build_theme()
	assert_bool(th.has_stylebox("panel", "TooltipPanel")).is_true()
	var sb := th.get_stylebox("panel", "TooltipPanel") as StyleBoxFlat
	assert_bool(sb.bg_color.v < 0.1).is_true()
	assert_int(sb.corner_radius_top_left).is_greater_equal(8)
	assert_that(th.get_color("font_color", "TooltipLabel")).is_equal(Color.WHITE)

func test_insignia_de_herramienta_en_cursor() -> void:
	var plain := Kit.texture("normal", 1.0, 0, "").get_image().get_data()
	for tool_id in ["polygon", "rectangle", "ellipse", "star", "pen", "node", "brush", "text", "3d"]:
		var tex := Kit.texture("normal", 1.0, 0, tool_id)
		assert_object(tex).is_not_null()
		assert_int(tex.get_width()).is_equal(32)
		assert_bool(tex.get_image().get_data() == plain).is_false()
	sc.set_tool_badge("polygon")
	assert_str(sc.active_tool_badge).is_equal("polygon")
	sc.set_tool_badge("select")
	assert_str(sc.active_tool_badge).is_equal("")
