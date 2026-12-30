## REPETIR con el RATÓN: tarjeta de clic derecho, tiradores, cápsulas, panel,
## tocar una copia, cambiar el tamaño del grupo y deshacer cada paso.
extends SceneTree
var K
var RP
var RH
func _init() -> void:
	_run.call_deferred()
	create_timer(100.0).timeout.connect(func() -> void:
		print("TIMEOUT")
		quit(2))
func scr(q: Vector2) -> Vector2:
	return root.get_canvas_transform() * q if K.canvas.get_viewport() == root else K.canvas.get_viewport().get_canvas_transform() * q
func ev(p: Vector2, btn := 0, down := false, dbl := false) -> void:
	var e: InputEventMouse
	if btn == 0:
		e = InputEventMouseMotion.new()
		e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	else:
		e = InputEventMouseButton.new()
		e.button_index = btn
		e.pressed = down
		e.double_click = dbl
		e.button_mask = (MOUSE_BUTTON_MASK_LEFT if btn == 1 else MOUSE_BUTTON_MASK_RIGHT) if down else 0
	e.position = p
	e.global_position = p
	Input.parse_input_event(e)
	Input.flush_buffered_events()
func click(p: Vector2, btn := 1, dbl := false) -> void:
	Input.warp_mouse(p)
	await K.frames(5)
	ev(p)
	await K.frames(2)
	ev(p, btn, true, dbl)
	await K.frames(2)
	ev(p, btn, false)
	await K.frames(6)
func drag(a: Vector2, b: Vector2) -> void:
	Input.warp_mouse(a)
	await K.frames(5)
	ev(a)
	await K.frames(2)
	ev(a, 1, true)
	await K.frames(2)
	for i in range(1, 9):
		ev(a.lerp(b, i / 8.0), 0, true)
		await process_frame
	ev(b, 1, false)
	await K.frames(8)
func lay(g) -> Dictionary:
	return RH.layout(g, K.canvas.get_viewport().get_canvas_transform().get_scale().x)
func pill(g, i: int, side: float) -> Vector2:
	return scr(lay(g)["pills"][i]["center"]) + Vector2(side * 33.0, 0)
func btn(n: String) -> Control:
	for c in root.find_children(n, "", true, false):
		if c is Control and c.is_visible_in_tree():
			return c
	return null
func at(c: Control) -> Vector2:
	return c.get_global_rect().get_center()
func sel() -> Array:
	return K.ic.selection()
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://ui_repeat")
	var mode := "smart"   # FORCE_MODE=modern|professional para los otros
	K.check("arranque", await K.boot(mode))
	RP = load("res://script_gdscript/shapes/repeat.gd")
	RH = load("res://script_gdscript/tools/move/repeat_handles.gd")
	var a = K.api
	var ab = await K.artboard(Vector2(1000, 700), "Repetir")
	await K.look_at(ab)
	root.get_node("PerformanceManager").set_idle_render(false)
	var r = a.add_rect(Vector2(200, 260), Vector2(60, 50))
	r.fill_color = Color("0ea5e9")
	await K.frames(6)
	# ── crear desde la tarjeta de clic derecho ──
	var o: Vector2 = ab.global_position
	await click(scr(o + Vector2(200, 260)), 2)
	await K.frames(8)
	var b := btn("QA_make_repeat")
	if b == null:
		for c in root.find_children("*", "BaseButton", true, false):
			if (c as Control).is_visible_in_tree() and (String(c.name).to_lower().contains("make_repeat") or String(c.name) == "MakeRepeat" or ("text" in c and c.text == "Repetir")):
				b = c
				break
	var pro: PopupMenu = null
	if b == null:   # Modern: botón con una etiqueta dentro; Pro: menú nativo
		for l in root.find_children("Name", "Label", true, false):
			if l.is_visible_in_tree() and l.text == "Repetir":
				b = l.get_parent()
				while b and not b is BaseButton:
					b = b.get_parent()
		for m in root.find_children("*", "PopupMenu", true, false):
			for i in m.item_count:
				if m.visible and m.get_item_text(i) == "Repetir" and not m.is_item_disabled(i):
					pro = m
	K.check("el clic derecho selecciona lo que hay debajo", sel() == [r], str(sel()))
	K.check("«Repetir» está en el clic derecho", b != null or pro != null)
	await K.shot("1_tarjeta")
	if b == null and pro == null:
		print("RESULT: FAIL")
		quit(1)
		return
	if pro:
		for i in pro.item_count:
			if pro.get_item_text(i) == "Repetir":
				pro.id_pressed.emit(pro.get_item_id(i))
				pro.hide()
				break
	else:
		await click(at(b))
	await K.frames(10)
	var gs := get_nodes_in_group(RP.GROUP).filter(func(n): return n.is_inside_tree())
	K.check("un clic crea la cuadrícula 3 × 3 y la selecciona", gs.size() == 1 and RP.copies(gs[0]).size() == 8 and sel() == gs, str(sel()))
	var g = gs[0]
	var panel = btn("repeat")
	K.check("se abre su panel", panel != null)
	if panel:
		var gb: Rect2 = root.get_canvas_transform() * (K.ic._mt._global_rect(g) as Rect2)
		K.check("el panel no tapa la repetición", not panel.get_global_rect().intersects(gb), "%s %s" % [panel.get_global_rect(), gb])
	K.check("la página ya no está seleccionada", not ab.is_selected)
	await K.shot("2_creada")
	# ── tiradores ──
	var box: Rect2 = RP.unit_box(g)
	var p0: Vector2 = scr(lay(g)["pts"]["gap_x"])
	await drag(p0, p0 + Vector2(20, 0))
	var z: float = K.canvas.get_viewport().get_canvas_transform().get_scale().x
	var gx := float(RP.params(g)["gap_x"])
	K.check("arrastrar el rombo separa las columnas", absf(gx - (20.0 + 40.0 / z)) < 2.0, str(gx))
	K.hm.undo(); await K.frames(5)
	K.check("un solo paso de deshacer", is_equal_approx(float(RP.params(g)["gap_x"]), 20.0), str(RP.params(g)["gap_x"]))
	await click(pill(g, 0, 1.0))
	K.check("botón + : una columna más", int(RP.params(g)["cols"]) == 4 and RP.copies(g).size() == 11, str(RP.params(g)["cols"]))
	await click(pill(g, 1, -1.0))
	K.check("botón − : una fila menos", int(RP.params(g)["rows"]) == 2, str(RP.params(g)["rows"]))
	var pc := pill(g, 0, 0.0)
	await drag(pc, pc + Vector2(21, 0))
	K.check("arrastrar la cápsula: +3 columnas", int(RP.params(g)["cols"]) == 7, str(RP.params(g)["cols"]))
	K.hm.undo(); await K.frames(5)
	K.check("deshacer la cápsula", int(RP.params(g)["cols"]) == 4)
	await K.shot("3_tiradores")
	# ── tocar una copia ──
	K.sm.clear_selection() if K.sm.has_method("clear_selection") else K.sm.set_selection([] as Array[Node2D])
	await K.frames(4)
	var cp = RP.copies(g)[1]
	await click(scr(cp.global_position))
	K.check("un clic en una copia coge la repetición", sel() == [g], str(sel()))
	await click(scr(cp.global_position), 1, true)
	await K.frames(6)
	K.check("doble clic en una copia: se edita el original", sel() == [r], str(sel()))
	K.ic.apply("fill_color", Color("f43f5e"))
	await K.frames(6)
	K.check("y las copias le siguen", RP.copies(g).all(func(c): return c.fill_color.is_equal_approx(Color("f43f5e"))))
	K.sm.set_selection([g] as Array[Node2D])
	await K.frames(6)
	# ── panel ──
	if panel == null or not panel.is_visible_in_tree():
		panel = btn("repeat")
	if panel:
		await click(at(panel.find_child("Mode_radial", true, false)))
		K.check("panel: pasar a radial", String(RP.params(g)["mode"]) == "radial" and RP.copies(g).size() == 7, str(RP.params(g)["mode"]))
		K.check("solo se ven los campos de radial", panel.find_child("Repeat_radius", true, false).visible and not panel.find_child("Repeat_cols", true, false).visible)
		var c0: Vector2 = scr(lay(g)["pts"]["radius"])
		await drag(c0, c0 + Vector2(0, 30))
		K.check("arrastrar el centro cambia el radio", absf(float(RP.params(g)["radius"]) - (120.0 + 30.0 / z)) < 2.0, str(RP.params(g)["radius"]))
		await K.shot("4_radial")
		await click(at(panel.find_child("Mode_mirror", true, false)))
		var ax: Vector2 = scr(lay(g)["pts"]["axis_angle"])
		var ce: Vector2 = scr(lay(g)["pts"]["axis_gap"])
		var to := ce + Vector2(120, -120)
		await drag(ax, to)
		var ang := rad_to_deg(Vector2.UP.angle_to(to - scr(lay(g)["pts"]["axis_gap"])))
		K.check("el eje del espejo apunta al ratón", ang > 20.0 and absf(float(RP.params(g)["axis_angle"]) - ang) < 1.5, "%s / %s" % [RP.params(g)["axis_angle"], ang])
		await K.shot("5_espejo")
		await click(at(panel.find_child("Mode_scatter", true, false)))
		var d0: String = str(RP.copies(g).map(func(c): return c.position))
		var dc: Vector2 = scr(lay(g)["dice"])
		await click(dc)
		K.check("el dado cambia la distribución", str(RP.copies(g).map(func(c): return c.position)) != d0)
		var ar: Vector2 = scr(lay(g)["pts"]["area"])
		await drag(ar, ar + Vector2(40, 30))
		K.check("la esquina agranda la zona", float(RP.params(g)["area_w"]) > 440.0, str(RP.params(g)["area_w"]))
		await K.shot("6_disperso")
		await click(at(panel.find_child("Mode_grid", true, false)))
	# ── cambiar el tamaño del grupo ──
	a.repeat_set(g, {"cols": 3, "rows": 2, "gap_x": 20.0, "gap_y": 20.0})
	K.sm.set_selection([g] as Array[Node2D])
	await K.frames(10)
	var mt = K.ic._mt
	var gr: Rect2 = mt._global_rect(g)
	var sz0: Vector2 = r.size
	await drag(scr(gr.end), scr(gr.position + gr.size * 1.5))
	var g2: Rect2 = mt._global_rect(g)
	K.check("agrandar ×1,5 escala figuras y separaciones", absf(g2.size.x / gr.size.x - 1.5) < 0.06 and absf(r.size.x / sz0.x - 1.5) < 0.06 and absf(float(RP.params(g)["gap_x"]) - 30.0) < 2.0, "%s → %s, %s" % [gr, g2, RP.params(g)["gap_x"]])
	K.hm.undo(); await K.frames(8)
	K.check("y se deshace entero", (mt._global_rect(g) as Rect2).size.distance_to(gr.size) < 1.0 and is_equal_approx(float(RP.params(g)["gap_x"]), 20.0), "%s %s" % [mt._global_rect(g), RP.params(g)["gap_x"]])
	await K.shot("7_final")
	# ── la tarjeta sobre una repetición ──
	gr = mt._global_rect(g)
	await click(scr(r.global_position), 2)
	await K.frames(8)
	await K.shot("8_tarjeta_repeticion")
	print("RESULT: %s" % ("OK" if K.fails == 0 else "FAIL (%d)" % K.fails))
	quit(1 if K.fails else 0)
