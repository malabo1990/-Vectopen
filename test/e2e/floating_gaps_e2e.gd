# =============================================================================
# Auditoría de paneles flotantes (Modern y Pro): cada ventanita que se abre
# (Color, Efectos, Patrones, Vista previa, Exportar, paneles de herramienta,
# Tamaño de página, Tonos del color, Ajustes de capas, color del inspector)
# queda a 10 px o más de la barra, las reglas, la columna izquierda, el
# lateral, la barra de estado y los bordes de la pantalla; nunca los tapa.
# =============================================================================
extends SceneTree
var K
var mode := ""
var blockers := {}
var bad := 0
func _init() -> void:
	_run.call_deferred()
	create_timer(280.0).timeout.connect(func() -> void: quit(2))
func _floaty() -> Dictionary:
	var d := {}
	for n in root.find_children("*", "Control", true, false):
		var c := n as Control
		if not c.is_visible_in_tree() or c.size.x < 60 or c.size.y < 40:
			continue
		if c.name == "palleteColor":
			continue
		if c.name in ["Panel_ multicolor", "StrokePopover", "LetterFxPopover"] or c.top_level or c.z_index >= 20 or (c.get_parent() and c.get_parent().name == "Herramientas") or c.name in ["pickr_color_windows", "panel__effects", "panel__patterns", "Panel_PREVIEW", "Panel_export"]:
			d[c] = true
	return d
func _blk() -> void:
	blockers.clear()
	var vp := root.get_visible_rect().size
	var add := func(k: String, c: Control) -> void:
		if c and c.is_visible_in_tree() and c.size.x > 4 and c.size.y > 4:
			blockers[k] = c.get_global_rect()
	add.call("regla_h", root.find_child("regla horizontal", true, false))
	add.call("regla_v", root.find_child("regla vertical", true, false))
	add.call("lateral", root.find_child("DockedInspector" if mode == "modern" else "ProStudio", true, false))
	var aum: Node = get_first_node_in_group("adaptive_ui_manager")
	if aum:
		add.call("izquierda", aum.layout_node)
		add.call("barra", aum.modern_top_bar if mode == "modern" else aum.pro_top_bar)
		if mode == "professional":
			add.call("contexto", aum.pro_context_bar)
			add.call("estado", aum.pro_status_bar)
func _measure(what: String, before: Dictionary) -> void:
	await K.frames(8)
	var vp := root.get_visible_rect().size
	var now := _floaty()
	var found := false
	for c in now:
		if before.has(c):
			continue
		var r: Rect2 = (c as Control).get_global_rect()
		# ignorar contenedores de pantalla completa
		if r.size.x > vp.x * 0.9 and r.size.y > vp.y * 0.9:
			continue
		found = true
		var issues: Array = []
		for k in blockers:
			var b: Rect2 = blockers[k]
			if r.intersects(b):
				issues.append("%s TAPA" % k)
				continue
			var ov_x := r.position.x < b.end.x and r.end.x > b.position.x
			var ov_y := r.position.y < b.end.y and r.end.y > b.position.y
			var g := INF
			if ov_x:
				g = minf(absf(r.position.y - b.end.y), absf(b.position.y - r.end.y))
			elif ov_y:
				g = minf(absf(r.position.x - b.end.x), absf(b.position.x - r.end.x))
			if g < 9.5:
				issues.append("%s a %.0f px" % [k, g])
		if r.position.x < 9.5 or r.position.y < 9.5 or r.end.x > vp.x - 9.5 or r.end.y > vp.y - 9.5:
			issues.append("borde de pantalla")
		print("AUD %s %-26s %-34s %s %s" % [mode, what, String(c.name).left(34), str(Rect2i(r)), ("OK" if issues.is_empty() else "✗ " + ", ".join(issues))])
		if not issues.is_empty():
			bad += 1
	if not found:
		print("AUD %s %-26s (no se abrió nada nuevo)" % [mode, what])
func _run() -> void:
	for m in ["professional", "modern"]:
		mode = m
		K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://float_audit")
		if not await K.boot(mode):
			quit(1); return
		var api = K.api
		await K.artboard(Vector2(900, 600), "A", Color.WHITE)
		var r: Node2D = api.add_rect(Vector2(300, 300), Vector2(160, 120))
		api.select([r])
		await K.frames(10)
		_blk()
		print("AUD %s BLOQUES %s" % [mode, str(blockers)])
		var aum: Node = get_first_node_in_group("adaptive_ui_manager")
		for pn in ["pickr_color_windows", "panel__effects", "panel__patterns", "Panel_PREVIEW", "Panel_export"]:
			var b := _floaty()
			aum._on_request_floating_panel(pn)
			await _measure("flotante " + pn, b)
			aum._on_request_floating_panel(pn)
			await K.frames(4)
		for tool in ["Tool_shapes", "Tool_text", "Tool_bezier", "Tool_brush", "Tool_light", "Tool_blend", "Tool_mesh", "Tool_model3d", "Tool_layout", "Tool_table"]:
			var tb: Node = root.find_child(tool, true, false)
			if not (tb is BaseButton):
				continue
			var b := _floaty()
			(tb as BaseButton).pressed.emit()
			await _measure("herramienta " + tool, b)
			var sel: Node = root.find_child("Tool_select", true, false)
			if sel is BaseButton:
				(sel as BaseButton).pressed.emit()
			await K.frames(6)
		api.select([r])
		await K.frames(8)
		# tamaño de página
		var b2 := _floaty()
		if mode == "professional":
			var ps: Node = root.find_child("ProStudio", true, false)
			ps._toggle_presets_window()
			await _measure("tamaño de página", b2)
			ps._toggle_presets_window()
		else:
			for tp in root.find_children("*", "", true, false):
				if tp.get_script() and String(tp.get_script().resource_path).ends_with("transform_panel.gd") and (tp as Control).is_visible_in_tree():
					if not is_instance_valid(tp._config_window): tp._init_config_window()
					tp._config_window.visible = true
					tp._position_config_window()
					await _measure("tamaño de página", b2)
					tp._config_window.visible = false
					break
		# popovers de trazo (inicio, fin, estilo, perfil) y letras avanzadas,
		# abiertos desde el lateral; además: alto justo a su contenido
		var side_c: Control = root.find_child("DockedInspector" if mode == "modern" else "ProStudio", true, false)
		var SP = load("res://script_gdscript/ui/pro/stroke_popover.gd")
		for sm in ["start", "end", "style", "profile", "start"]:   # (inicio tras perfil: antes quedaba alto)
			var bs := _floaty()
			var pop: Control = SP.toggle(side_c, sm, side_c)
			await K.frames(6)
			await _measure("trazo " + sm, bs)
			if pop:
				var extra: float = pop.size.y - pop.get_combined_minimum_size().y
				print("AUD %s %-26s alto sobrante %.0f px %s" % [mode, "trazo " + sm, extra, "OK" if extra < 2.0 else "✗"])
				if extra >= 2.0:
					bad += 1
				pop.visible = false
			await K.frames(3)
		var LP = load("res://script_gdscript/ui/pro/letter_fx_popover.gd")
		var bl := _floaty()
		var lpop: Control = LP.toggle_from(side_c)
		await K.frames(6)
		await _measure("letras avanzadas", bl)
		if lpop:
			lpop.visible = false
		# paleta de tonos
		for n in root.find_children("*", "", true, false):
			if n.get_script() and String(n.get_script().resource_path).ends_with("managercolor_pickrColor.gd") and (n as Control).is_visible_in_tree():
				var pal: Control = n.get_node_or_null("palleteColor")
				if pal:
					var b3 := _floaty()
					pal.visible = true
					await _measure("tonos del color", b3)
					pal.visible = false
				break
		# ajustes de capas (⚙)
		var gear_host: Control = root.find_child("Configuracion de Capas", true, false)
		if gear_host:
			var b4 := _floaty()
			gear_host.visible = true
			await _measure("ajustes de capas", b4)
			gear_host.visible = false
		# popover de color del inspector Modern
		if mode == "modern":
			var di: Node = root.find_child("DockedInspector", true, false)
			var b5 := _floaty()
			di._open_color_popover("fill", di.picker_fill)
			await _measure("color de relleno", b5)
			if is_instance_valid(di._color_popover): di._color_popover.visible = false
			await K.frames(4)
			var b6 := _floaty()
			di._open_color_popover("stroke", di.picker_stroke)
			await _measure("color de trazo", b6)
			if is_instance_valid(di._color_popover): di._color_popover.visible = false
		await K.shot(mode)
	print("AUD TOTAL con problemas: %d" % bad)
	print("RESULT: %s" % ("OK" if bad == 0 else "%d FAIL" % bad))
	quit(1 if bad else 0)
