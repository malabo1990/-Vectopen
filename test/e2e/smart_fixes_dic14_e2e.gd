extends SceneTree
## Arreglos 2026-12-14 (Smart):
## · seleccionar una PÁGINA no muestra la caja de objeto (antes 40×40 en su esquina)
## · cerrar con icono de cerrar (no el logo de X)
## · campos numéricos con el valor centrado
## · el engranaje de las reglas abre Configuración compacta y centrada
## · retícula de página en px por defecto y en todas las unidades (mm, cm, m…)
var K

func _init() -> void:
	_run.call_deferred()
	create_timer(240.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://smart_fixes_dic14")
	if not await K.boot("smart"):
		quit(1); return
	var ab: Node2D = await K.artboard(Vector2(794, 1123), "Página F", Color.WHITE)
	await K.frames(3)
	# 1) Página seleccionada: sin caja de objeto
	K.canvas.switch_tool("move")
	await K.frames(3)
	K.sm.select(ab)
	await K.frames(4)
	var mt = K.canvas.current_tool
	K.check("seleccionar la página: la herramienta no le pone caja de objeto", mt != null and "selected_shapes" in mt and mt.selected_shapes.is_empty(), str(mt.selected_shapes if mt else null))
	var bbs: Array = root.find_children("Boundingbox", "", true, false)
	var bb_vis := false
	for b in bbs:
		if (b as CanvasItem).is_visible_in_tree() and b.has_method("_live_selection") and not b._live_selection().is_empty():
			bb_vis = true
	K.check("y la caja de selección no la toma", not bb_vis)
	await K.shot("pagina_seleccionada")
	K.sm.clear()
	await K.frames(2)
	# 2) Icono de cerrar: ningún botón «Cerrar» usa el logo de X
	var src := FileAccess.get_file_as_string("res://script_gdscript/ui/rich_text_label_slider_size.gd")
	K.check("lista de fuentes: botón cerrar con icono de cerrar", src.contains("icon/UI/close.svg") and not src.contains("icon/UI/x.svg"))
	# 3) Campo numérico centrado
	var nf = load("res://script_gdscript/ui/pro/pro_num_field.gd").new()
	root.add_child(nf)
	await K.frames(2)
	K.check("campo numérico con el valor centrado", nf._edit.alignment == HORIZONTAL_ALIGNMENT_CENTER)
	nf.queue_free()
	# 4) Engranaje de la regla → Configuración compacta y centrada
	var R = root.find_child("windows_ recla", true, false)
	var gear := R.get_node_or_null("Button") as Button
	var mg: Control = null
	if gear and gear.is_visible_in_tree():
		gear.pressed.emit()
		await K.frames(10)
		mg = root.find_child("MANAGER WINDWS_REGLA", true, false) as Control
		var vp := root.get_visible_rect().size
		var r := mg.get_global_rect() if mg else Rect2()
		K.check("engranaje: Configuración 680 × 480 y centrada", mg != null and mg.visible and r.size.is_equal_approx(Vector2(680, 480)) and absf(r.get_center().x - vp.x / 2.0) < 4.0, str(r))
		await K.shot("configuracion_engranaje")
		gear.pressed.emit()
		await K.frames(4)
		K.check("engranaje otra vez: se cierra", mg == null or not mg.visible)
	else:
		K.check("engranaje visible en Smart", false)
	# 5) Retícula: unidades
	var ls = null
	for n in root.find_children("*", "", true, false):
		if n.has_method("_switch_left_tab"):
			ls = n; break
	ls._switch_left_tab("paginas")
	await K.frames(6)
	var grid = null
	for n in root.find_children("*", "", true, false):
		if n.get_script() and String(n.get_script().resource_path).ends_with("page_layout_section.gd"):
			grid = n; break
	K.check("hay retícula en Páginas", grid != null)
	if grid:
		var u0: String = grid.unit
		grid.unit = "px"
		grid._apply_unit_ui()
		grid.f_margin.value = 40.0
		grid.f_margin.value_changed.emit(40.0)
		await K.frames(3)
		K.check("px: márgenes 40 → 40 px en la página", is_equal_approx(ab.layout_margin, 40.0), str(ab.layout_margin))
		var opts: Array = []
		for i in grid.opt_unit.item_count:
			opts.append(grid.opt_unit.get_item_text(i))
		K.check("unidades px, mm, cm, m, in, pt, pc", opts == ["px", "mm", "cm", "m", "in", "pt", "pc"], str(opts))
		grid.unit = "cm"
		grid._apply_unit_ui()
		grid.refresh()
		K.check("en cm muestra 40 px = 1,06 cm", absf(grid.f_margin.value - 40.0 / (96.0 / 2.54)) < 0.01, str(grid.f_margin.value))
		grid.f_margin.value = 2.0
		grid.f_margin.value_changed.emit(2.0)
		await K.frames(3)
		K.check("2 cm → 75,6 px", absf(ab.layout_margin - 2.0 * 96.0 / 2.54) < 0.01, str(ab.layout_margin))
		# Barras de desplazamiento finas y comunes
		var wide: Array = []
		for b in root.find_children("*", "VScrollBar", true, false):
			var vb := b as VScrollBar
			if vb.is_visible_in_tree() and vb.size.y > 40:
				var g = vb.get_theme_stylebox("grabber")
				if vb.size.x > 6.5 or not (g is StyleBoxFlat and int(g.content_margin_left) == 2):
					wide.append("%s w=%.0f" % [vb.get_path(), vb.size.x])
		K.check("barras de desplazamiento finas (≤ 6 px) y con el asa común", wide.is_empty(), str(wide))
		await K.shot("reticula_cm")
		grid.unit = u0
		grid._apply_unit_ui()
	print("RESULT: %s" % ("OK" if K.fails == 0 else "FAIL (%d)" % K.fails))
	quit(0 if K.fails == 0 else 1)
