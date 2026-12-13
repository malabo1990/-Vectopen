extends SceneTree
## Panel «Tableta»: lápiz simulado (presión, inclinación, goma, botones
## laterales) por la entrada real de la ventana. Comprueba que la curva global
## corrige la presión ANTES de las herramientas, que los botones laterales
## hacen lo elegido (Deshacer, desplazar la vista) y que un ratón normal no se
## toca. (2026-12-13)
var K
var TM: Node

func _init() -> void:
	_run.call_deferred()

func motion(pos: Vector2, pressure: float, mask := 0, tilt := Vector2.ZERO, inverted := false) -> void:
	var m := InputEventMouseMotion.new()
	m.position = pos
	m.global_position = pos
	m.pressure = pressure
	m.tilt = tilt
	m.pen_inverted = inverted
	m.button_mask = mask
	Input.parse_input_event(m)
	Input.flush_buffered_events()
	await K.frames(1)

func button(pos: Vector2, idx: int, pressed: bool, mask: int) -> void:
	var b := InputEventMouseButton.new()
	b.position = pos
	b.global_position = pos
	b.button_index = idx
	b.pressed = pressed
	b.button_mask = mask
	Input.parse_input_event(b)
	Input.flush_buffered_events()
	await K.frames(1)

func BR_mail(dlg) -> String:
	dlg.send_mail()
	return String(dlg.last_url).uri_decode()

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://tablet_panel")
	if not await K.boot("modern"):
		quit(1); return
	TM = root.get_node_or_null("TabletManager")
	K.check("autoload TabletManager cargado", TM != null)
	if TM == null:
		quit(1); return
	var saved := FileAccess.get_file_as_bytes(TM.CFG_PATH) if FileAccess.file_exists(TM.CFG_PATH) else PackedByteArray()
	TM.reset_defaults()
	var ab: Node2D = await K.artboard(Vector2(800, 600), "T", Color.WHITE)
	await K.look_at(ab)
	var canvas = K.canvas
	var p := Vector2(900, 500)

	# 1) Curva: dureza 2 → 50 % del sistema = 25 %
	TM.gamma = 2.0
	TM.save_settings()
	var got := []
	var cb := func(raw, mapped, _t, _e): got.append([raw, mapped])
	TM.pen_sample.connect(cb)
	await motion(p, 0.5, 0, Vector2(0.2, -0.1))
	var tool_p = canvas.current_tool.get_meta("pen_pressure", -1.0) if canvas.current_tool else -1.0
	K.check("curva: 50 % → 25 % (señal)", not got.is_empty() and absf(float(got[-1][1]) - 0.25) < 0.01, str(got))
	K.check("curva: la herramienta recibe la presión corregida", absf(float(tool_p) - 0.25) < 0.01, str(tool_p))
	TM.threshold = 0.1
	TM.full_at = 0.6
	TM.gamma = 1.0
	K.check("umbral y máximo: 5 % → 0, 60 % → 1, 35 % → 0,5",
		TM.map_pressure(0.05) == 0.0 and absf(TM.map_pressure(0.6) - 1.0) < 0.001 and absf(TM.map_pressure(0.35) - 0.5) < 0.001)
	TM.reset_defaults()

	# 2) Ratón normal (presión 0) no se toca
	got.clear()
	await K.frames(40)   # el lápiz ya no es "reciente"
	await motion(p + Vector2(10, 0), 0.0)
	K.check("un ratón normal no pasa por la curva", got.is_empty(), str(got))

	# 3) Goma ignorada
	TM.eraser_mode = "ignore"
	got.clear()
	var inv := []
	var cb2 := func(_r, _m, _t, e): inv.append(e)
	TM.pen_sample.connect(cb2)
	await motion(p, 0.4, 0, Vector2.ZERO, true)
	K.check("goma en «Ignorar» llega como punta normal", not inv.is_empty() and inv[-1] == false)
	TM.reset_defaults()

	# 4) Botón lateral → Deshacer
	var sh = K.api.add_rect(ab.to_global(Vector2(100, 100)), Vector2(80, 80))
	await K.frames(3)
	K.check("figura creada", is_instance_valid(sh) and sh.is_inside_tree())
	TM.button_actions[MOUSE_BUTTON_RIGHT] = "undo"
	await motion(p, 0.3, 0, Vector2(0.1, 0.1))
	await button(p, MOUSE_BUTTON_RIGHT, true, MOUSE_BUTTON_MASK_RIGHT)
	await button(p, MOUSE_BUTTON_RIGHT, false, 0)
	await K.frames(4)
	K.check("botón lateral en «Deshacer» deshace", not (is_instance_valid(sh) and sh.is_inside_tree()))
	K.check("sin botones pegados al soltar", TM._held_remap.is_empty(), str(TM._held_remap))

	# 5) Botón lateral → desplazar la vista
	TM.button_actions[MOUSE_BUTTON_RIGHT] = "pan"
	var vp: Viewport = canvas.get_viewport()
	var t0: Vector2 = vp.get_canvas_transform().origin
	await motion(p, 0.0, 0, Vector2(0.1, 0.1))
	await button(p, MOUSE_BUTTON_RIGHT, true, MOUSE_BUTTON_MASK_RIGHT)
	for i in 8:
		var m := InputEventMouseMotion.new()
		m.position = p + Vector2(15 * (i + 1), 10 * (i + 1))
		m.global_position = m.position
		m.relative = Vector2(15, 10)
		m.tilt = Vector2(0.1, 0.1)
		m.button_mask = MOUSE_BUTTON_MASK_RIGHT
		Input.parse_input_event(m)
		Input.flush_buffered_events()
		await K.frames(1)
	await button(p + Vector2(120, 80), MOUSE_BUTTON_RIGHT, false, 0)
	await K.frames(3)
	var t1: Vector2 = vp.get_canvas_transform().origin
	K.check("botón lateral en «Desplazar» mueve la vista", t1.distance_to(t0) > 40.0, "%s → %s" % [t0, t1])
	TM.reset_defaults()

	# 6) Ratón normal: clic derecho sigue siendo clic derecho
	await K.frames(40)
	var seen_btn := []
	var cb3 := func(i, pr): seen_btn.append([i, pr])
	TM.pen_button.connect(cb3)
	await button(p, MOUSE_BUTTON_RIGHT, true, MOUSE_BUTTON_MASK_RIGHT)
	await button(p, MOUSE_BUTTON_RIGHT, false, 0)
	K.check("clic derecho de ratón no se trata como lápiz", seen_btn.is_empty(), str(seen_btn))
	if root.get_node_or_null("SelectionManager"):
		pass
	# cerrar un posible menú contextual
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE; esc.pressed = true
	Input.parse_input_event(esc)
	await K.frames(3)

	# 7) Panel
	Input.use_accumulated_input = true   # como en la app (el complemento MCP lo quita)
	var panel = root.find_child("Panel_keyboard", true, false)
	K.check("panel Teclado y ratón encontrado", panel != null)
	if panel:
		var anc: Node = panel
		while anc and anc is CanvasItem:
			(anc as CanvasItem).visible = true   # en Moderno el botón del teclado está oculto
			anc = anc.get_parent()
		panel.ensure_built()
		panel.show_tab("tablet")
		await K.frames(4)
		var page = panel.find_child("PageTablet", true, false)
		K.check("pestaña Tableta visible", page != null and page.is_visible_in_tree())
		K.check("con el panel abierto el lápiz llega sin agrupar", not Input.use_accumulated_input)
		var dev: Label = panel.find_child("TabletDevice", true, false)
		var fsz := dev.get_theme_font_size("font_size") if dev else 0
		var feel_o: OptionButton = panel.find_child("TabletFeel", true, false)
		K.check("en Smart la letra del panel es de 10 px", fsz == 10 and feel_o.get_theme_font_size("font_size") == 10, "%d / %d" % [fsz, feel_o.get_theme_font_size("font_size")])
		print("DISPOSITIVO: ", dev.text if dev else "?", "  detectados=", TM.detect_devices())
		# cambiar la dureza desde el panel
		var feel: OptionButton = panel.find_child("TabletFeel", true, false)
		feel.select(1)
		feel.item_selected.emit(1)
		K.check("tacto «Suave» desde el panel", absf(TM.gamma - 0.7) < 0.001, str(TM.gamma))
		var gs: HSlider = panel.find_child("TabletGamma", true, false)
		K.check("el deslizador sigue al tacto", absf(gs.value - 0.7) < 0.01, str(gs.value))
		# dibujar en la zona de prueba con el lápiz
		var pad: Control = panel.find_child("TabletPad", true, false)
		var r := pad.get_global_rect()
		var a := r.position + Vector2(20, r.size.y * 0.5)
		await motion(a, 0.1, 0, Vector2(0.1, 0))
		await button(a, MOUSE_BUTTON_LEFT, true, MOUSE_BUTTON_MASK_LEFT)
		for i in 30:
			await motion(a + Vector2(i * 10, sin(i * 0.4) * 20), clampf(i / 30.0, 0.05, 0.97), MOUSE_BUTTON_MASK_LEFT, Vector2(0.1, 0))
		await button(a + Vector2(300, 0), MOUSE_BUTTON_LEFT, false, 0)
		var body = page.get_node("TabletSettings")
		K.check("la zona de prueba registra el trazo", body._strokes.size() == 1 and (body._strokes[0] as Array).size() > 20, str(body._strokes.size()))
		var warn: Label = panel.find_child("TabletWarn", true, false)
		K.check("con presión variable no hay aviso", warn != null and not warn.visible)
		# trazo con presión «binaria» (solo 100 %): debe avisar con consejo
		await motion(a, 1.0, 0)
		await button(a, MOUSE_BUTTON_LEFT, true, MOUSE_BUTTON_MASK_LEFT)
		for i in 20:
			await motion(a + Vector2(i * 10, 30), 1.0, MOUSE_BUTTON_MASK_LEFT)
		await button(a + Vector2(200, 30), MOUSE_BUTTON_LEFT, false, 0)
		K.check("presión solo 0/100 %: avisa con consejo", warn.visible and warn.text.length() > 40, warn.text)
		var live: Label = panel.find_child("TabletLive", true, false)
		print("EN VIVO: ", live.text)
		K.check("el lector en vivo muestra la presión", live.text.contains("%"))
		await K.frames(3)
		await K.shot("panel_tableta")
	# 7b) Informe de problemas de tableta
	if panel:
		var rb: Button = panel.find_child("TabletReport", true, false)
		K.check("botón «Informar de un problema con la tableta»", rb != null)
		if rb:
			rb.pressed.emit()
			await K.frames(4)
			var dlg: Window = null
			for c in root.get_children():
				if c is Window and c.has_method("report"):
					dlg = c
			K.check("se abre el contacto con el motivo «tableta»", dlg != null and dlg.kind() == "tablet")
			if dlg:
				dlg.dry_run = true
				var rpt: String = dlg.report()
				print("INFORME:\n", rpt.substr(0, rpt.find("### Datos técnicos")))
				K.check("el informe lleva la sección de tableta antes que lo demás", rpt.find("### Tableta gráfica") > 0 and rpt.find("### Tableta gráfica") < rpt.find("### Datos técnicos"))
				K.check("con modelo (USB), ajustes y comportamiento del lápiz", rpt.contains("USB 256c:006e") and rpt.contains("Ajustes: dureza") and rpt.contains("muestras"), "")
				K.check("y sin datos personales del usuario", not rpt.contains(OS.get_environment("USER")) and not rpt.contains(OS.get_environment("HOME")))
				dlg.send()
				K.check("GitHub con etiqueta «tableta»", dlg.last_url.contains("labels=tableta"))
				K.check("el correo conserva la sección de tableta", BR_mail(dlg).contains("Tableta gráfica"))
				dlg.queue_free()
	# 8) También en Configuración (todos los modos)
	if panel:
		panel.visible = false
		await K.frames(2)
		K.check("al cerrar el panel se restablece la agrupación", Input.use_accumulated_input)
	var ge = root.get_node("GlobalEvents")
	ge.emit_safe("request_settings_dialog")
	await K.frames(8)
	var win = root.find_child("MANAGER WINDWS_REGLA", true, false)
	var cat: Button = root.find_child("Cat_tableta", true, false)
	K.check("Configuración tiene la categoría «Tableta gráfica»", cat != null)
	if cat:
		cat.pressed.emit()
		await K.frames(4)
		var pg = root.find_child("tableta", true, false)
		K.check("su página se ve y tiene contenido", pg != null and pg.is_visible_in_tree() and pg.size.y > 300, str(pg.size if pg else null))
		await K.shot("config_tableta")
	TM.reset_defaults()
	if not saved.is_empty():
		var f := FileAccess.open(TM.CFG_PATH, FileAccess.WRITE)
		f.store_buffer(saved)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "FAIL (%d)" % K.fails))
	quit(0 if K.fails == 0 else 1)
