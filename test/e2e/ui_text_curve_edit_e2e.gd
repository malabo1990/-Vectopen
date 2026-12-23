## Editar con RATÓN y TECLADO un texto en curva: duplicar, copiar y pegar,
## Alt+arrastrar, Supr, patrones, efectos y doble clic en cada estado. (2026-12-23)
extends "res://test/e2e/ui_text_curve_tour_e2e.gd"
func combo(k: Key, ctrl := false, alt := false, shift := false) -> void:
	for d in [true, false]:
		var e := InputEventKey.new()
		e.keycode = k; e.physical_keycode = k; e.pressed = d; e.ctrl_pressed = ctrl; e.alt_pressed = alt; e.shift_pressed = shift
		send(e); await K.frames(2)
	await K.frames(8)
func arrastra(a: Vector2, b: Vector2, alt := false) -> void:
	await create_timer(0.4).timeout
	var pa := scr(a); var pb := scr(b)
	Input.warp_mouse(pa); await K.frames(2)
	if alt:
		var e := InputEventKey.new(); e.keycode = KEY_ALT; e.physical_keycode = KEY_ALT; e.pressed = true; send(e)
	var m0 := InputEventMouseMotion.new(); m0.position = pa; m0.global_position = pa; m0.alt_pressed = alt; send(m0); await K.frames(2)
	var d := InputEventMouseButton.new(); d.position = pa; d.global_position = pa; d.button_index = 1; d.button_mask = 1; d.pressed = true; d.alt_pressed = alt; send(d); await K.frames(2)
	for i in 12:
		var m := InputEventMouseMotion.new(); m.position = pa.lerp(pb, (i + 1) / 12.0); m.global_position = m.position; m.relative = (pb - pa) / 12.0; m.button_mask = 1; m.alt_pressed = alt; send(m); await K.frames(1)
	var u := InputEventMouseButton.new(); u.position = pb; u.global_position = pb; u.button_index = 1; u.pressed = false; u.alt_pressed = alt; send(u); await K.frames(2)
	if alt:
		var e2 := InputEventKey.new(); e2.keycode = KEY_ALT; e2.physical_keycode = KEY_ALT; e2.pressed = false; send(e2)
	await K.frames(8)
func enlazados(ab: Node) -> Array: return ab.find_children("*", "Line2D", true, false).filter(func(x): return OB.is_linked(x))
## La copia es independiente: su texto propio, y editarla no cambia el original.
func copia_ok(que: String, ab: Node, l: Line2D) -> Line2D:
	var otros := enlazados(ab).filter(func(x): return x != l)
	ck(que + ": hay una copia en curva", otros.size() == 1, enlazados(ab))
	if otros.is_empty(): return null
	var c: Line2D = otros[0]
	await create_timer(0.3).timeout
	var s0 = ic.path_text_source(l); var s1 = ic.path_text_source(c)
	ck(que + ": la copia tiene su propio texto", s1 != null and s1 != s0, [s0, s1])
	if s1 != null and s1 != s0:
		ic._write(c, "path_text_content", "COPIA"); await K.frames(8)
		ck(que + ": editar la copia no cambia el original", String(s0.get_meta("text", "")) != "COPIA" and String(s1.get_meta("text", "")) == "COPIA")
	return c
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://edit")
	if not await K.boot(MODO): quit(1); return
	ic = root.get_node("InspectorCore"); sm = root.get_node("SelectionManager")
	ATE = load("res://script_gdscript/text/attached_text_editor.gd")
	OB = load("res://script_gdscript/shapes/object_brush.gd"); TPH = load("res://script_gdscript/tools/move/text_path_handles.gd")
	var BL = load("res://script_gdscript/shapes/blend.gd"); var P = load("res://script_gdscript/shapes/patterns.gd")
	for que in ["Ctrl+D", "Copiar y pegar", "Alt+arrastrar", "Menú duplicar", "Guía y texto juntos"]:
		var ab: Node2D = await K.artboard(Vector2(900, 700), que)
		await K.look_at(ab); K.canvas.switch_tool("move"); await K.frames(8)
		var a = await nuevo(ab, 200, 300, "TITULO")
		var l: Line2D = a[0]
		await click(on_text(l)); ck(que + ": elegido", sm.get_selected() == [l], sm.get_selected())
		match que:
			"Ctrl+D": await combo(KEY_D, true)
			"Copiar y pegar": await combo(KEY_C, true); await combo(KEY_V, true)
			"Alt+arrastrar": await arrastra(on_text(l), on_text(l) + Vector2(150, 200), true)
			"Menú duplicar":
				await click(on_text(l), MOUSE_BUTTON_RIGHT); await create_timer(0.4).timeout
				ck(que + ": está", await pulsa(ofrece(), ["duplicate", "Duplicar"])); await cierra()
			"Guía y texto juntos": K.api.select([l, a[2]]); await K.frames(4); await combo(KEY_D, true)
		var n0 := ab.get_child_count()
		var c := await copia_ok(que, ab, l)
		if c:
			ck(que + ": la copia está en su sitio", c.get_global_transform().origin.distance_to(l.get_global_transform().origin) > 5.0 or caja(c).get_center().distance_to(caja(l).get_center()) > 5.0, [caja(c), caja(l)])
			if que == "Guía y texto juntos":
				var pc = c.get_parent().get_node_or_null(NodePath(String(c.get_meta("brush_ref")["path"])))
				ck(que + ": la copia va con la curva copiada", pc != null and pc != a[2] and not (c.get_meta("brush_ref") as Dictionary).has("rel"), pc)
			var ab2: Array = [K.api.duplicate(c)]; await K.frames(6)
			ck(que + ": copia de la copia", ic.path_text_source(ab2[0]) != null and ic.path_text_source(ab2[0]) != ic.path_text_source(c)); K.api.delete(ab2[0]); await K.frames(3)
			K.api.release_text_on_path(c); await K.frames(5); var st: Node = sm.get_selected()[0]
			ck(que + ": separar la copia", st.visible and st.get_parent() == ab and String(st.name) != "Texto original", st)
			await undo(); ck(que + ": Ctrl+Z de separar", ic.path_text_source(c) == st and st.get_parent() == c, st.get_parent())
		await K.shot(que.replace(" ", "_").replace("+", "_"))
		if c:
			K.api.select([c]); await K.frames(4); await combo(KEY_DELETE)
			ck(que + ": Supr borra la copia y deja el original", not c.is_inside_tree() and l.is_inside_tree() and ic.path_text_source(l) == a[1] and enlazados(ab) == [l])
			var ocultos := ab.get_children().filter(func(x): return String(x.get_meta("shape_type", "")).begins_with("text") and x != a[1])
			ck(que + ": no quedan textos ocultos sueltos", ocultos.is_empty(), ocultos)
	# doble clic y patrones en cada estado
	var ab: Node2D = await K.artboard(Vector2(900, 700), "Estados")
	await K.look_at(ab); K.canvas.switch_tool("move"); await K.frames(8)
	var a = await nuevo(ab, 250, 300, "TITULO"); ic._write(a[1], "font_weight", 900); await K.frames(5)
	var l: Line2D = a[0]
	var r = K.api.add_rect(ab.to_local(caja(l).get_center()), Vector2(100, 200)); ic._write(r, "fill_color", Color.RED); await K.frames(3)
	K.api.make_mask(l, [r]); K.api.select([]); await K.frames(4)
	await click(on_text(l), MOUSE_BUTTON_LEFT, 2)
	ck("máscara: doble clic edita el texto", ATE.current() != null, sm.get_selected())
	if ATE.current(): await combo(KEY_A, true); await type("nuevo"); await key(KEY_ENTER)
	await K.frames(8); ck("máscara: texto cambiado", String(a[1].get_meta("text", "")).to_lower() == "nuevo", a[1].get_meta("text", ""))
	K.api.select([l]); await K.frames(3)
	ContextMenuActions.execute("make_blend_3d", K.canvas); await K.frames(8)
	var g: Node2D = l.get_parent(); K.api.select([]); await K.frames(4)
	await click(on_text(l)); ck("3D: un clic elige la fusión", sm.get_selected() == [g], sm.get_selected())
	await click(on_text(l), MOUSE_BUTTON_LEFT, 2); ck("3D: doble clic elige su texto", sm.get_selected() == [l] and ATE.current() == null, [sm.get_selected(), ATE.current()])
	await K.shot("dentro_3d")
	await click(on_text(l), MOUSE_BUTTON_LEFT, 2); ck("3D: otro doble clic lo edita", ATE.current() != null, sm.get_selected())
	if ATE.current(): await combo(KEY_A, true); await type("otro"); await key(KEY_ENTER)
	await create_timer(0.5).timeout
	ck("3D: el volumen sigue al texto", String(a[1].get_meta("text", "")).to_lower() == "otro" and BL.keys(g) == [l], a[1].get_meta("text", ""))
	await K.shot("editado_3d")
	# mover la fusión con el ratón: todo junto
	K.api.select([g]); await K.frames(4)
	var c0: Vector2 = caja(l).get_center(); await arrastra(on_text(l), on_text(l) + Vector2(60, 120))
	ck("3D: se arrastra entera", caja(l).get_center().distance_to(c0 + Vector2(60, 120)) < 8.0, caja(l).get_center() - c0)
	await K.shot("movido_3d")
	await combo(KEY_Z, true); ck("3D: Ctrl+Z lo devuelve", caja(l).get_center().distance_to(c0) < 2.0, caja(l).get_center() - c0)
	# patrón y efecto con el panel real
	K.api.select([l]); await K.frames(4)
	var pp: Control = load("res://script_gdscript/ui/panels/patterns/pattern_panel.gd").new(); var hol := CanvasLayer.new(); root.add_child(hol); hol.add_child(pp); pp.size = Vector2(300, 700); await K.frames(8)
	pp._choose(K.api.pattern_ids()[0]); await K.frames(6)
	ck("patrón desde su panel, dentro del 3D", P.has_fill(l)); await K.shot("patron_3d")
	hol.queue_free()
	await combo(KEY_Z, true); ck("patrón: Ctrl+Z", not P.has_fill(l))
	K.api.select([g]); await K.frames(3); await combo(KEY_DELETE)
	ck("Supr en la fusión: se va el texto entero", not l.is_inside_tree() and not a[1].is_inside_tree(), a[1])
	await combo(KEY_Z, true); ck("Supr: Ctrl+Z", l.is_inside_tree() and a[1].is_inside_tree() and ic.path_text_source(l) == a[1])
	print("RESULT: ", "OK" if K.fails == 0 else "FAIL %d" % K.fails); quit(1 if K.fails else 0)
