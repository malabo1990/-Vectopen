# =============================================================================
# PRO TOP BAR RESPONSIVE + TAMAÑO DE ICONOS (10–12" y escritorio)
#   test/run_e2e.sh pro_topbar_responsive_e2e
# =============================================================================
extends SceneTree

var K

func _init() -> void:
	_run.call_deferred()
	create_timer(240.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://pro_topbar_responsive")
	if not await K.boot("professional"):
		quit(1)
		return
	await K.artboard(Vector2(800, 600), "Pro", Color.WHITE)
	await K.frames(8)

	var bar: Control = root.find_children("*", "", true, false).filter(func(n):
		return n.get_script() and String(n.get_script().resource_path).ends_with("pro_top_bar.gd") and (n as Control).is_visible_in_tree())[0]
	var svc = root.get_node_or_null("UIScaleService")
	K.check("UIScaleService disponible", svc != null)

	# 1. Equilibrio de botones en ProTopBar (izquierda y derecha misma altura)
	var b_align: Button = bar.find_child("BtnAlignPopover", true, false) as Button
	var b_pat: Button = bar.find_child("BtnPatterns", true, false) as Button
	var b_set: Button = bar.find_child("BtnSettings", true, false) as Button
	var b_exp: Button = bar.find_child("BtnExport", true, false) as Button
	K.check("botones izquierda/derecha misma altura",
		b_align != null and b_pat != null and b_set != null and b_exp != null
		and is_equal_approx(b_align.custom_minimum_size.y, b_pat.custom_minimum_size.y)
		and is_equal_approx(b_pat.custom_minimum_size.y, b_set.custom_minimum_size.y)
		and is_equal_approx(b_exp.custom_minimum_size.y, b_set.custom_minimum_size.y),
		"%s / %s / %s / %s" % [b_align.custom_minimum_size, b_pat.custom_minimum_size, b_set.custom_minimum_size, b_exp.custom_minimum_size])
	K.check("barra más alta que sus botones (sin recorte vertical)", bar.size.y >= b_align.size.y + 4.0, "%s vs %s" % [bar.size.y, b_align.size.y])

	# 2. Pantalla pequeña (~914 px lógicos vía escala 2.1 sobre 1920):
	#    nada se recorta por la derecha y aparece el botón de desbordamiento ⋯
	svc.set_scale(2.1, false)
	svc.set_icon_scale(1.0, false)
	await K.frames(12)
	var vp := root.get_visible_rect().size
	var overflow: Control = bar.find_child("BtnOverflow", true, false) as Control
	var b_set_cur: Button = bar.find_child("BtnSettings", true, false) as Button
	var b_pat_cur: Button = bar.find_child("BtnPatterns", true, false) as Button
	var mode_sel: Control = bar.get("_mode_selector") as Control
	K.check("10\" (~1037px): aparece botón de desbordamiento ⋯", overflow != null and overflow.visible, "vp=%s bar=%s row_min=%s" % [vp, bar.size, bar.get("_row").get_combined_minimum_size()])
	K.check("10\" (~1037px): BtnSettings dentro de la pantalla", b_set_cur != null and b_set_cur.get_global_rect().end.x <= vp.x + 1.0, "%s vs %s" % [b_set_cur.get_global_rect().end.x if b_set_cur else -1, vp.x])
	K.check("10\" (~1037px): UIModeSelector dentro de la pantalla", mode_sel != null and mode_sel.get_global_rect().end.x <= vp.x + 1.0, "%s vs %s" % [mode_sel.get_global_rect().end.x if mode_sel else -1, vp.x])
	await K.shot("pro_1024x600")

	# 3. Ajuste de Tamaño de iconos en Configuración
	svc.set_scale(1.0, false)
	await K.frames(8)
	var ge = root.get_node("GlobalEvents")
	ge.emit_safe("request_settings_dialog")
	await K.frames(10)
	var win: Control = root.find_child("MANAGER WINDWS_REGLA", true, false) as Control
	var iplus: Button = win.find_child("IconScalePlus", true, false) as Button
	var iauto: Button = win.find_child("IconScaleAuto", true, false) as Button
	var ilist: OptionButton = win.find_child("IconScaleList", true, false) as OptionButton
	K.check("Configuración tiene controles de Tamaño de iconos", iplus != null and iauto != null and ilist != null)

	var h_before := bar.offset_bottom
	var ic_before := b_pat_cur.icon.get_size().x if b_pat_cur and b_pat_cur.icon else 0.0
	iplus.pressed.emit()
	await K.frames(8)
	var b_pat2: Button = bar.find_child("BtnPatterns", true, false) as Button
	var ic_after := b_pat2.icon.get_size().x if b_pat2 and b_pat2.icon else 0.0
	K.check("IconScalePlus agranda los iconos en vivo", ic_after > ic_before, "%s -> %s" % [ic_before, ic_after])
	K.check("la barra Pro crece con iconos grandes", bar.offset_bottom >= h_before, "%s -> %s" % [h_before, bar.offset_bottom])

	var cfg := ConfigFile.new()
	K.check("icon_scale se guarda en user://ui_scale.cfg", cfg.load("user://ui_scale.cfg") == OK and float(cfg.get_value("ui", "icon_scale", 0.0)) > 1.05)

	# Restaurar automático
	iauto.pressed.emit()
	await K.frames(6)
	K.check("IconScaleAuto vuelve a automático", svc.is_icon_auto())

	# 4. Ecosistema Affinity Pro: ProContextBar + ProStatusBar + BtnSnap
	var ctx_bar: Control = root.find_child("ProContextBar", true, false) as Control
	var status_bar: Control = root.find_child("ProStatusBar", true, false) as Control
	var btn_snap: Button = bar.find_child("BtnSnap", true, false) as Button
	K.check("ProContextBar visible en modo Pro", ctx_bar != null and ctx_bar.is_visible_in_tree())
	K.check("ProStatusBar visible en modo Pro", status_bar != null and status_bar.is_visible_in_tree())
	K.check("BtnSnap (Imán) presente en ProTopBar", btn_snap != null and btn_snap.is_visible_in_tree())

	# Cambiar a herramienta Pluma -> ProContextBar muestra controles de nodo
	ge.emit_safe("data_tool_changed", "pen")
	await K.frames(4)
	var btn_sharp: Button = ctx_bar.find_child("CtxNode_sharp", true, false) as Button
	var btn_del_node: Button = ctx_bar.find_child("CtxNodeAct_delete", true, false) as Button
	K.check("ProContextBar en Pluma muestra Cúspide y Eliminar nodo", btn_sharp != null and btn_del_node != null)
	await K.shot("pro_affinity_pen")

	# Verificar que en Modern y Smart las barras de Pro quedan ocultas
	var gui := root.get_node_or_null("GlobalUI")
	if gui:
		gui.set_ui_mode("modern")
		await K.frames(6)
		K.check("Modern: ProContextBar y ProStatusBar ocultas", not ctx_bar.visible and not status_bar.visible)
		gui.set_ui_mode("smart")
		await K.frames(6)
		K.check("Smart: ProContextBar y ProStatusBar ocultas", not ctx_bar.visible and not status_bar.visible)
		gui.set_ui_mode("professional")
		await K.frames(6)

	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
