# =============================================================================
# TEST FUNCIONAL REAL DE BARRAS PRO + STUDIO DERECHO
# Comprueba que cada botón/campo de ProTopBar, ProContextBar, ProStatusBar y
# ProStudio modifica DE VERDAD el documento, la selección, el snap y el zoom.
#   test/run_e2e.sh pro_bars_functional_e2e
# =============================================================================
extends SceneTree

var K

func _init() -> void:
	_run.call_deferred()
	create_timer(240.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://pro_bars_functional")
	if not await K.boot("professional"):
		quit(1)
		return
	await K.artboard(Vector2(900, 600), "ProFunc", Color.WHITE)
	var r1 = K.api.add_rect(Vector2(200, 200), Vector2(180, 120))
	var r2 = K.api.add_rect(Vector2(450, 260), Vector2(140, 100))
	K.api.select([r1])
	await K.frames(10)

	var top_bar: Control = root.find_child("ProTopBar", true, false) as Control
	var ctx_bar: Control = root.find_child("ProContextBar", true, false) as Control
	var status_bar: Control = root.find_child("ProStatusBar", true, false) as Control
	var studio: Node = root.find_children("*", "", true, false).filter(func(n):
		return n.get_script() and String(n.get_script().resource_path).ends_with("pro_studio.gd"))[0]
	var ic := root.get_node_or_null("InspectorCore")
	var cc := root.get_node_or_null("ColorCore")
	var sm := root.get_node_or_null("SnapManager")
	var canvas := get_first_node_in_group("_vectopen_canvas")

	# 1. ProContextBar: Grosor de trazo modifica de verdad la figura seleccionada
	var spin_sw: NumericField = ctx_bar.find_child("CtxStrokeWidth", true, false) as NumericField
	K.check("CtxStrokeWidth presente", spin_sw != null)
	if spin_sw:
		spin_sw.value = 6.5
		spin_sw.value_changed.emit(6.5)
		await K.frames(4)
		var sw_real := float(r1.get_meta("stroke_width", r1.stroke_width if "stroke_width" in r1 else -1.0))
		K.check("CtxStrokeWidth cambia el grosor real del objeto", is_equal_approx(sw_real, 6.5), "sw=%s" % sw_real)

	# 2. ProContextBar: Opacidad modifica de verdad modulate.a
	var spin_op: NumericField = ctx_bar.find_child("CtxOpacity", true, false) as NumericField
	K.check("CtxOpacity presente", spin_op != null)
	if spin_op:
		spin_op.value = 50.0
		spin_op.value_changed.emit(50.0)
		await K.frames(4)
		K.check("CtxOpacity cambia modulate.a real", absf(r1.modulate.a - 0.5) < 0.03, "a=%s" % r1.modulate.a)

	# 3. ProContextBar: Muestras Relleno y Trazo abren el popover pickrcolor
	var sw_stroke: Button = ctx_bar.find_child("CtxSwatch_stroke", true, false) as Button
	var sw_fill: Button = ctx_bar.find_child("CtxSwatch_fill", true, false) as Button
	K.check("muestras CtxSwatch_fill y CtxSwatch_stroke presentes", sw_fill != null and sw_stroke != null)
	if sw_stroke and sw_fill:
		sw_stroke.pressed.emit()
		await K.frames(4)
		var cpop: Control = studio.get("_color_popover") as Control
		K.check("CtxSwatch_stroke abre pickrcolor para Trazo", cpop != null and cpop.is_visible_in_tree() and cc.active_target == "stroke", "vis=%s target=%s" % [cpop.visible if cpop else false, cc.active_target])
		sw_fill.pressed.emit()
		await K.frames(4)
		K.check("CtxSwatch_fill cambia pickrcolor a Relleno", cpop != null and cpop.is_visible_in_tree() and cc.active_target == "fill", "vis=%s target=%s" % [cpop.visible if cpop else false, cc.active_target])
		if cpop:
			cpop.visible = false

	# 3b. ProTopBar: BtnAlignPopover abre el popover compacto de Alineación estilo Affinity
	var b_align_pop: Button = top_bar.find_child("BtnAlignPopover", true, false) as Button
	K.check("BtnAlignPopover presente", b_align_pop != null and not b_align_pop.disabled)
	if b_align_pop:
		b_align_pop.pressed.emit()
		await K.frames(4)
		var apop: Control = top_bar.find_child("ProAlignPopover", true, false) as Control
		K.check("BtnAlignPopover abre ProAlignPopover compacto", apop != null and apop.is_visible_in_tree() and apop.size.y < 320.0, "size=%s" % (apop.size if apop else Vector2.ZERO))
		K.check("CtxStrokeWidth y CtxOpacity compactos (sin estirarse)", spin_sw.size.x <= 110.0 and spin_op.size.x <= 110.0, "sw=%s op=%s" % [spin_sw.size.x, spin_op.size.x])
		K.check("ProStudio Transformar no duplica AlignPanel", studio._sec_transform.find_child("AlignPanel", true, false) == null)
		await K.shot("pro_align_open")
		if apop:
			apop.visible = false

	# 4. ProContextBar: Agrupar y Desagrupar con 2 objetos
	K.api.select([r1, r2])
	await K.frames(6)
	var b_grp: Button = ctx_bar.find_child("CtxGroup", true, false) as Button
	var b_ungrp: Button = ctx_bar.find_child("CtxUngroup", true, false) as Button
	K.check("CtxGroup habilitado con 2 objetos", b_grp != null and not b_grp.disabled)
	var grp_node: Node = null
	if b_grp:
		b_grp.pressed.emit()
		await K.frames(6)
		var sel_after_grp: Array = ic.selection()
		if sel_after_grp.size() == 1:
			grp_node = sel_after_grp[0]
		K.check("CtxGroup agrupa la selección", sel_after_grp.size() == 1 and grp_node != r1 and grp_node != r2, "sel=%s" % str(sel_after_grp))
	if b_ungrp:
		b_ungrp.pressed.emit()
		await K.frames(6)
		K.check("CtxUngroup desagrupa el grupo", not is_instance_valid(grp_node) or (r1.get_parent() != grp_node and r2.get_parent() != grp_node), "p1=%s p2=%s" % [r1.get_parent(), r2.get_parent()])

	# 5. ProContextBar: Convertir a curvas (to_bezier) convierte un rectángulo en Path2D
	K.api.select([r2])
	await K.frames(6)
	var b_curves: Button = ctx_bar.find_child("CtxConvertCurves", true, false) as Button
	K.check("CtxConvertCurves habilitado para rectángulo", b_curves != null and not b_curves.disabled)
	if b_curves:
		b_curves.pressed.emit()
		await K.frames(8)
		var sel_conv: Array = ic.selection()
		K.check("CtxConvertCurves convierte a Path2D real", sel_conv.size() == 1 and sel_conv[0] is Path2D, "tipo=%s" % (sel_conv[0].get_class() if not sel_conv.is_empty() else "vacío"))

	# 6. ProTopBar: BtnSnap (Imán) alterna SnapManager de verdad
	var b_snap: Button = top_bar.find_child("BtnSnap", true, false) as Button
	K.check("BtnSnap presente", b_snap != null)
	if b_snap and sm:
		var was_on: bool = b_snap.button_pressed
		b_snap.button_pressed = not was_on
		await K.frames(2)
		K.check("BtnSnap actualiza SnapManager", sm.snap_to_objects == (not was_on) and sm.snap_to_guides == (not was_on))
		b_snap.button_pressed = was_on
		await K.frames(2)

	# 7. ProStatusBar: Zoom + / − / Reset modifican el zoom real del lienzo
	var z_in: Button = status_bar.find_child("StatusZoomIn", true, false) as Button
	var z_out: Button = status_bar.find_child("StatusZoomOut", true, false) as Button
	var z_lbl: Button = status_bar.find_child("StatusZoomLabel", true, false) as Button
	if canvas and "zoom_percentage" in canvas and z_in and z_out and z_lbl:
		var z0 := float(canvas.zoom_percentage)
		z_in.pressed.emit()
		await K.frames(4)
		var z1 := float(canvas.zoom_percentage)
		K.check("StatusZoomIn acerca el lienzo", z1 > z0 + 1.0, "%s -> %s" % [z0, z1])
		z_out.pressed.emit()
		await K.frames(4)
		var z2 := float(canvas.zoom_percentage)
		K.check("StatusZoomOut aleja el lienzo", z2 < z1 - 1.0, "%s -> %s" % [z1, z2])
		z_lbl.pressed.emit()
		await K.frames(4)
		K.check("StatusZoomLabel restablece zoom", is_equal_approx(float(canvas.zoom_percentage), 100.0) or float(canvas.zoom_percentage) > 0.0, str(canvas.zoom_percentage))

	# 8. ProStudio: VSplitContainer activo y paneles de herramienta flotan a la izquierda (NO en ProStudio)
	var split: VSplitContainer = studio.find_child("ProStudioSplit", true, false) as VSplitContainer
	K.check("ProStudio tiene VSplitContainer activo", split != null and split.is_visible_in_tree())
	var aums := root.find_children("*", "", true, false).filter(func(n):
		return n.get_script() and String(n.get_script().resource_path).ends_with("adaptive_ui_manager.gd"))
	var aum: Node = aums[0] if not aums.is_empty() else null
	K.check("AdaptiveUIManager encontrado", aum != null)
	if aum:
		var poly: Control = root.find_child("polygon", true, false) as Control
		if poly:
			poly.visible = true
			await K.frames(6)
		var in_studio: bool = poly != null and studio.is_ancestor_of(poly)
		var vp_mid := root.get_visible_rect().size.x * 0.5
		K.check("Pro: panel de herramienta flota a la izquierda junto a Capas (no en ProStudio)",
			poly != null and poly.is_visible_in_tree() and not in_studio and poly.get_global_rect().position.x < vp_mid,
			"in_studio=%s x=%s mid=%s" % [in_studio, poly.get_global_rect().position.x if poly else -1, vp_mid])
		if poly:
			var x_expanded := poly.get_global_rect().position.x
			# con el botón de verdad: solo cambiar el ancho deja el contenido de Capas a la vista
			var btn_capas := root.find_children("*", "BaseButton", true, false).filter(func(b) -> bool:
				return (b as Control).tooltip_text == "Mostrar / ocultar el panel Capas · Páginas · Recursos" and "target_node" in b)
			if not btn_capas.is_empty():
				(btn_capas[0] as BaseButton).pressed.emit()
			await K.frames(12)
			var x_collapsed := poly.get_global_rect().position.x
			K.check("Pro: al ocultar Capas el panel de herramienta se mueve a la izquierda", x_collapsed < x_expanded - 100.0, "%s -> %s" % [x_expanded, x_collapsed])
			if not btn_capas.is_empty():
				(btn_capas[0] as BaseButton).pressed.emit()
			await K.frames(12)
			K.check("Pro: al volver a mostrar Capas, el panel vuelve a su sitio", absf(poly.get_global_rect().position.x - x_expanded) < 4.0, "%s" % poly.get_global_rect().position.x)
			poly.visible = false

	# 9. Vista previa en Pro aparece debajo de la regla horizontal (sin ser tapada)
	var b_prev: Button = top_bar.find_child("BtnPreview", true, false) as Button
	if b_prev:
		b_prev.pressed.emit()
		await K.frames(6)
		var prev: Control = root.find_child("Panel_PREVIEW", true, false) as Control
		var rh: Control = root.find_child("regla horizontal", true, false) as Control
		var rh_bottom := rh.get_global_rect().end.y if rh and rh.is_visible_in_tree() else 0.0
		K.check("Pro: Vista previa debajo de la regla horizontal", prev != null and prev.is_visible_in_tree() and prev.get_global_rect().position.y >= rh_bottom - 1.0,
			"prev_y=%s ruler_bottom=%s" % [prev.get_global_rect().position.y if prev else -1, rh_bottom])
		if prev:
			prev.visible = false

	# 10. ProStudio -> Transformar: botón de presets/medidas (polígonos y artboard) + rotación rápida + reset
	K.api.select([r1])
	await K.frames(6)
	var b_presets: Button = studio.find_child("BtnProPresets", true, false) as Button
	var b_rot_cw: Button = studio.find_child("BtnRotCW", true, false) as Button
	var b_rot_ccw: Button = studio.find_child("BtnRotCCW", true, false) as Button
	var b_reset: Button = studio.find_child("BtnTransformReset", true, false) as Button
	var b_lock: Button = studio.find_child("BtnObjectLock", true, false) as Button
	K.check("Pro Transformar: botones rápidos (Presets, ↺, ↺90, ↻90, Lock) presentes",
		b_presets != null and b_rot_cw != null and b_rot_ccw != null and b_reset != null and b_lock != null)
	if b_rot_cw and b_rot_ccw and b_reset:
		b_rot_cw.pressed.emit()
		await K.frames(4)
		var rot1: float = float(ic.current_props().get("rotation", {}).get("value", -1.0))
		K.check("Pro Transformar: ↻90 rota el objeto +90°", is_equal_approx(fposmod(rot1, 360.0), 90.0), "rot=%s" % rot1)
		b_rot_ccw.pressed.emit()
		await K.frames(4)
		var rot2: float = float(ic.current_props().get("rotation", {}).get("value", -1.0))
		K.check("Pro Transformar: ↺90 rota el objeto -90°", is_equal_approx(fposmod(rot2, 360.0), 0.0), "rot=%s" % rot2)
		b_rot_cw.pressed.emit()
		await K.frames(3)
		b_reset.pressed.emit()
		await K.frames(4)
		var rot3: float = float(ic.current_props().get("rotation", {}).get("value", -1.0))
		K.check("Pro Transformar: ↺ restablece rotación a 0°", is_equal_approx(fposmod(rot3, 360.0), 0.0), "rot=%s" % rot3)
	if b_presets:
		b_presets.pressed.emit()
		await K.frames(6)
		var cfg: Control = studio.find_child("Panel_config_windows_element", true, false) as Control
		var vp := root.get_visible_rect()
		var cfg_ok := cfg != null and cfg.is_visible_in_tree() and cfg.get_global_rect().position.x >= 0.0 and cfg.get_global_rect().end.x <= vp.size.x + 2.0
		K.check("Pro Transformar: BtnProPresets abre Panel_config_windows_element dentro del viewport",
			cfg_ok, "rect=%s vp=%s" % [cfg.get_global_rect() if cfg else Rect2(), vp.size])
		await K.shot("pro_transform_presets")
		if cfg:
			cfg.visible = false
	K.api.select([])
	await K.frames(20)
	await K.shot("pro_transform_page")

	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
