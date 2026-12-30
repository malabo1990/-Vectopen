## REPETIR a lo largo de un TRAZADO (objeto + línea, clic derecho), fórmula CAD
## «copias = ancho / 40», soltar y expandir. Con el ratón.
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
func menu(q: Vector2, id: String) -> bool:
	await click(q, 2)
	await K.frames(8)
	var b: Control = null
	for c in root.find_children("*", "BaseButton", true, false):
		if (c as Control).is_visible_in_tree() and String(c.name).ends_with(id):
			b = c
	if b == null:
		await K.shot("0_menu_" + id)
		print("parts ", load("res://script_gdscript/ui/context_menu_actions.gd").repeat_parts(K.canvas), " sel ", sel())
		return false
	await click(at(b))
	await K.frames(8)
	return true
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://ui_repeat_path")
	K.check("arranque", await K.boot("smart"))
	RP = load("res://script_gdscript/shapes/repeat.gd")
	RH = load("res://script_gdscript/tools/move/repeat_handles.gd")
	var a = K.api
	var ab = await K.artboard(Vector2(1000, 700), "Trazado")
	await K.look_at(ab)
	root.get_node("PerformanceManager").set_idle_render(false)
	var o: Vector2 = ab.global_position
	var r = a.add_ellipse(Vector2(150, 200), Vector2(36, 36))
	r.fill_color = Color("f59e0b")
	var ln = a.add_path(PackedVector2Array([Vector2(150, 200), Vector2(450, 200), Vector2(450, 480)]))
	await K.frames(6)
	K.sm.set_selection([r, ln] as Array[Node2D])
	await K.frames(6)
	K.check("clic derecho en varios: «Repetir»", await menu(scr(o + Vector2(150, 200)), "make_repeat"))
	var gs := get_nodes_in_group(RP.GROUP).filter(func(n): return n.is_inside_tree())
	K.check("objeto + línea = repetición en el trazado", gs.size() == 1 and String(RP.params(gs[0])["mode"]) == "path" and RP.guide_of(gs[0]) == ln, str(gs))
	if gs.is_empty():
		print("RESULT: FAIL")
		quit(1)
		return
	var g = gs[0]
	await K.shot("1_trazado")
	var n0: int = RP.copies(g).size()
	await click(pill(g, 0, 1.0))
	K.check("botón + en el trazado", RP.copies(g).size() == n0 + 1, "%d → %d" % [n0, RP.copies(g).size()])
	var p0: Vector2 = scr(lay(g)["pts"]["offset"])
	await drag(p0, p0 + Vector2(50, 0))
	K.check("arrastrar el punto desplaza las copias por la línea", float(RP.params(g)["offset"]) > 40.0, str(RP.params(g)["offset"]))
	var panel := btn("repeat")
	K.check("panel abierto", panel != null)
	if panel:
		var ob: OptionButton = panel.find_child("Repeat_path_mode", true, false)
		ob.select(1)
		ob.item_selected.emit(1)
		await K.frames(6)
		K.check("cada cierta distancia: aparece «Distancia», se esconde «Copias»", panel.find_child("Repeat_spacing", true, false).visible and not panel.find_child("Repeat_count", true, false).visible)
		await K.shot("2_distancia")
		var ps: Array = ([r] + RP.copies(g)).map(func(c): return c.position)
		var near := 0
		for i in ps.size():
			for j in range(i + 1, ps.size()):
				near += int(ps[i].distance_to(ps[j]) < 20.0)
		K.check("ninguna copia amontonada en la punta", near == 0, str(near))
		var f = panel.find_child("Repeat_offset", true, false)
		K.check("el campo «Desfase» enseña el valor entero", String(f._line_edit.text).begins_with("4") and String(f._line_edit.text).length() >= 2, String(f._line_edit.text))
	# ── fórmula CAD ──
	var r2 = a.add_rect(Vector2(200, 600), Vector2(20, 40))
	var g2 = a.make_repeat([r2], {"mode": "grid", "cols": 3, "rows": 1, "gap_x": 6.0})
	await K.frames(4)
	var S = load("res://script_gdscript/cad/parametric_solver.gd")
	var sys: Dictionary = S.new_system()
	S.set_variable(sys, "ancho", 320.0)
	S.add_constraint(sys, {"type": "expr_prop", "a": String(g2.name), "prop": "repeat:cols", "value_expr": "ancho / 40"})
	S.solve(sys, {String(g2.name): g2})
	K.check("«columnas = ancho / 40» con 320 → 8", int(RP.params(g2)["cols"]) == 8 and RP.copies(g2).size() == 7, str(RP.params(g2)["cols"]))
	S.set_variable(sys, "ancho", 480.0)
	S.solve(sys, {String(g2.name): g2})
	K.check("con 480 → 12, solo", RP.copies(g2).size() == 11, str(RP.copies(g2).size()))
	await K.shot("3_formula")
	# ── soltar y expandir con el ratón ──
	K.sm.set_selection([g] as Array[Node2D])
	await K.frames(6)
	K.check("clic derecho: «Quitar repetición»", await menu(scr(r.global_position), "release_repeat"))
	K.check("quedan el objeto y la línea sueltos", not is_instance_valid(g) or not g.is_inside_tree() and r.is_inside_tree() and ln.is_inside_tree() and ln.visible, str(sel()))
	K.hm.undo(); await K.frames(6)
	K.check("deshacer: vuelve la repetición", get_nodes_in_group(RP.GROUP).filter(func(n): return n.is_inside_tree()).size() == 2)
	K.sm.set_selection([g2] as Array[Node2D])
	await K.frames(6)
	K.check("clic derecho: «Expandir repetición»", await menu(scr(r2.global_position), "expand_repeat"))
	await K.frames(4)
	var kids: Array = g2.get_children().filter(func(c): return c is VectorShape) if is_instance_valid(g2) and g2.is_inside_tree() else r2.get_parent().get_children().filter(func(c): return c is VectorShape and c.size.is_equal_approx(r2.size))
	K.check("12 rectángulos normales", kids.size() == 12 and not kids.any(func(c): return c.has_meta(RP.COPY_META)), str(kids.size()))
	await K.wait(0.5) if K.has_method("wait") else await K.frames(40)
	var rows := 0
	for t in root.find_children("*", "Tree", true, false):
		if t.is_visible_in_tree():
			var it: TreeItem = t.get_root()
			while it:
				rows += int(String(it.get_text(0)).begins_with("Rect"))
				it = it.get_next_visible()
	K.check("los 12 salen en Capas", rows == 12, str(rows))
	await K.shot("4_final")
	print("RESULT: %s" % ("OK" if K.fails == 0 else "FAIL (%d)" % K.fails))
	quit(1 if K.fails else 0)
