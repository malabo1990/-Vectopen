# =============================================================================
# TEST E2E: ACCESIBILIDAD Y DISPOSICIÓN (ZURDO / SMART / CURSOR / DALTONISMO)
#   bash test/run_e2e.sh accessibility_layout_e2e
# =============================================================================
extends SceneTree

var K

func _init() -> void:
	_run.call_deferred()
	create_timer(240.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://accessibility_layout")
	if not await K.boot("professional"):
		quit(1)
		return
	await K.artboard(Vector2(900, 600), "A11yTest", Color.WHITE)
	await K.frames(6)

	var gui := root.get_node_or_null("GlobalUI")
	var tm := root.get_node_or_null("ThemeManager")
	var sc := root.get_node_or_null("SmartCursor")
	var vp := root.get_visible_rect().size
	var layout_node: Control = root.find_child("Layout", true, false) as Control
	var studio: Control = root.find_children("*", "", true, false).filter(func(n):
		return n.get_script() and String(n.get_script().resource_path).ends_with("pro_studio.gd"))[0]
	var docked_insp: Control = root.find_child("DockedInspector", true, false) as Control

	# 1. Pro estándar vs invertido (zurdo)
	gui.set_layout_mirrored(false)
	await K.frames(6)
	K.check("Pro estándar: Herramientas/Capas a la izquierda", layout_node.get_global_rect().position.x < 10.0,
		"x=%s" % layout_node.get_global_rect().position.x)
	K.check("Pro estándar: ProStudio a la derecha", studio.get_global_rect().end.x > vp.x - 10.0,
		"end_x=%s vp=%s" % [studio.get_global_rect().end.x, vp.x])

	gui.set_layout_mirrored(true)
	await K.frames(8)
	K.check("Pro zurdo: ProStudio a la izquierda", studio.get_global_rect().position.x < 10.0,
		"x=%s" % studio.get_global_rect().position.x)
	K.check("Pro zurdo: Herramientas/Capas a la derecha", layout_node.get_global_rect().end.x > vp.x - 10.0,
		"end_x=%s vp=%s" % [layout_node.get_global_rect().end.x, vp.x])
	await K.shot("pro_mirrored_zurdo")

	# 2. Modern invertido (zurdo)
	gui.set_ui_mode("modern")
	await K.frames(10)
	docked_insp = root.find_child("DockedInspector", true, false) as Control
	K.check("Modern zurdo: DockedInspector a la izquierda", docked_insp != null and docked_insp.get_global_rect().position.x < 10.0,
		"x=%s" % (docked_insp.get_global_rect().position.x if docked_insp else -1.0))
	K.check("Modern zurdo: Capas a la derecha", layout_node.get_global_rect().end.x > vp.x - 10.0,
		"end_x=%s vp=%s" % [layout_node.get_global_rect().end.x, vp.x])
	await K.shot("modern_mirrored_zurdo")

	# 3. Smart: panel Capas (izq/der), barra superior Color/Efectos/Patrones/Vista previa (izq/centro/der) + logo contrario + drag Capas
	gui.set_ui_mode("smart")
	await K.frames(8)
	var inner: Control = layout_node.get_node_or_null("PanelContainer") as Control
	var bv := root.find_child("BARRA_VISUAL", true, false)
	var bv_panel: Control = bv.get_parent().get_parent() as Control if (bv and bv.get_parent()) else null
	var logo_node: Control = root.find_child("Logo", true, false) as Control

	gui.set_smart_panel_side("left")
	await K.frames(6)
	K.check("Smart panel Capas izquierda", inner.get_global_rect().position.x < vp.x * 0.25,
		"x=%s" % inner.get_global_rect().position.x)
	gui.set_smart_panel_side("right")
	await K.frames(6)
	var ir := inner.get_global_rect()
	var ir_cy := ir.position.y + ir.size.y * 0.5
	K.check("Smart panel Capas derecha y centrado verticalmente sin tapar arriba/abajo",
		ir.end.x > vp.x * 0.75 and ir.position.y >= 70.0 and ir.end.y <= vp.y - 8.0 and absf(ir_cy - vp.y * 0.5) < 80.0,
		"rect=%s cy=%s half_vp_y=%s" % [ir, ir_cy, vp.y * 0.5])

	gui.set_smart_bar_position("left")
	await K.frames(6)
	K.check("Smart barra superior izquierda y Logo al lado contrario (derecha)",
		bv_panel != null and bv_panel.get_global_rect().position.x < vp.x * 0.25
		and logo_node != null and logo_node.get_global_rect().position.x > vp.x * 0.75,
		"bv_x=%s logo_x=%s" % [bv_panel.get_global_rect().position.x if bv_panel else -1, logo_node.get_global_rect().position.x if logo_node else -1])
	await K.shot("smart_bar_left_logo_right")

	gui.set_smart_bar_position("center")
	await K.frames(6)
	var bv_cx := bv_panel.get_global_rect().position.x + bv_panel.get_global_rect().size.x * 0.5 if bv_panel else -1.0
	K.check("Smart barra superior centrada", absf(bv_cx - vp.x * 0.5) < 60.0,
		"bv_cx=%s half_vp=%s" % [bv_cx, vp.x * 0.5])
	var pat: Control = root.find_child("panel__patterns", true, false) as Control
	if pat:
		pat.visible = true
		await K.frames(4)
		var pat_cx := pat.get_global_rect().position.x + pat.get_global_rect().size.x * 0.5
		K.check("Smart barra centrada: panel Patrones se abre centrado debajo de la barra (sin tapar Capas)",
			absf(pat_cx - vp.x * 0.5) < 60.0 and pat.get_global_rect().end.x < inner.get_global_rect().position.x,
			"pat_cx=%s pat_end=%s capas_x=%s" % [pat_cx, pat.get_global_rect().end.x, inner.get_global_rect().position.x])
		await K.shot("smart_bar_center_patterns")
		pat.visible = false
	await K.shot("smart_bar_center")

	gui.set_smart_bar_position("right")
	await K.frames(6)
	K.check("Smart barra superior derecha y Logo a la izquierda",
		bv_panel != null and bv_panel.get_global_rect().end.x > vp.x * 0.75
		and logo_node != null and logo_node.get_global_rect().position.x < vp.x * 0.25)

	gui.set_smart_layers_draggable(true)
	await K.frames(6)
	var grip: Control = inner.get_node_or_null("SmartLayersDragHandle") as Control
	K.check("Smart drag Capas activado: SmartLayersDragHandle visible", grip != null and grip.is_visible_in_tree())
	gui.set_smart_layers_draggable(false)
	await K.frames(4)
	K.check("Smart drag Capas desactivado: SmartLayersDragHandle oculto", grip == null or not grip.visible)

	# 4. Tamaño de cursor (pequeño hasta muy grande / baja visión)
	sc.set_cursor_scale(0.75)
	var t_small: Texture2D = sc.arrow_texture()
	sc.set_cursor_scale(2.5)
	var t_xl: Texture2D = sc.arrow_texture()
	sc.set_cursor_scale(3.0)
	var t_max: Texture2D = sc.arrow_texture()
	K.check("Cursor pequeño (0.75×) < extra grande (2.5×) < máximo (3.0×)",
		t_small != null and t_xl != null and t_max != null and t_small.get_width() < t_xl.get_width() and t_xl.get_width() < t_max.get_width(),
		"w=%s/%s/%s" % [t_small.get_width() if t_small else -1, t_xl.get_width() if t_xl else -1, t_max.get_width() if t_max else -1])
	sc.set_cursor_scale(1.0)

	# 5. Temas de daltonismo y alto contraste
	gui.set_layout_mirrored(false)
	gui.set_ui_mode("professional")
	await K.frames(6)
	var themes: Dictionary = tm.get_available_themes()
	K.check("Temas de accesibilidad registrados (daltonismo claro/oscuro + alto contraste claro)",
		themes.has("colorblind_light") and themes.has("colorblind_dark") and themes.has("high_contrast_light"))
	tm.set_mode("colorblind_light")
	await K.frames(6)
	K.check("Daltonismo claro: is_dark() == false y acento Okabe-Ito azul",
		not tm.is_dark() and tm.get_color(tm.Slot.ACCENT).b > 0.6 and tm.get_color(tm.Slot.NEGATIVE).r > 0.8)
	await K.shot("pro_colorblind_light")

	tm.set_mode("colorblind_dark")
	await K.frames(4)
	K.check("Daltonismo oscuro: is_dark() == true", tm.is_dark())

	tm.set_mode("high_contrast_light")
	await K.frames(4)
	K.check("Alto contraste claro: is_dark() == false y texto negro puro",
		not tm.is_dark() and tm.get_color(tm.Slot.PANEL_TEXT).is_equal_approx(Color.BLACK))

	# 6. Controles presentes en Ventana de Configuración
	var ge := root.get_node_or_null("GlobalEvents")
	if ge and ge.has_signal("request_settings_dialog"):
		ge.request_settings_dialog.emit()
		await K.frames(8)
	var dlg := root.find_child("MANAGER WINDWS_REGLA", true, false)
	K.check("Configuración: controles de cursor, lado paneles, barra Smart y drag Capas presentes",
		dlg != null and dlg.find_child("CursorScaleList", true, false) != null
		and dlg.find_child("LayoutMirror_right", true, false) != null
		and dlg.find_child("SmartPanelSide_left", true, false) != null
		and dlg.find_child("SmartBarPos_center", true, false) != null
		and dlg.find_child("SmartLayersDragToggle", true, false) != null)
	K.check("Configuración: tiradores de redimensionado (ancho, alto y esquina) presentes",
		dlg != null and dlg.find_child("ResizeRight", true, false) != null
		and dlg.find_child("ResizeBottom", true, false) != null
		and dlg.find_child("ResizeCorner", true, false) != null)
	if dlg and dlg.has_method("set_dialog_size"):
		dlg.set_dialog_size(Vector2(2500, 2000))
		await K.frames(2)
		K.check("Configuración: ancho y alto respetan el límite máximo",
			dlg.size.x <= ManagerWindowsRegla.MAX_WIN_SIZE.x + 1.0 and dlg.size.y <= ManagerWindowsRegla.MAX_WIN_SIZE.y + 1.0,
			"sz=%s" % dlg.size)
		dlg.set_dialog_size(Vector2(200, 150))
		await K.frames(2)
		K.check("Configuración: ancho y alto respetan el límite mínimo",
			dlg.size.x >= ManagerWindowsRegla.MIN_WIN_SIZE.x - 1.0 and dlg.size.y >= ManagerWindowsRegla.MIN_WIN_SIZE.y - 1.0,
			"sz=%s" % dlg.size)
		dlg.set_dialog_size(ManagerWindowsRegla.WIN_SIZE)

	# Restaurar estado limpio por defecto
	tm.set_mode("light")
	gui.set_layout_mirrored(false)
	gui.set_smart_panel_side("right")
	gui.set_smart_bar_position("right")
	gui.set_smart_layers_draggable(false)
	sc.set_cursor_scale(1.0)

	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
