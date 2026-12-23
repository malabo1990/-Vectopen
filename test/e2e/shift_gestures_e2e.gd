## Gestos de siempre con el ratón: Mayús + arrastrar = grosor (cuerpo, hueco del
## cuadro y lados), negrita y contorno en textos, también en trazado, y la
## distancia entre el texto y su trazado. (2026-12-23)
extends "res://test/e2e/attached_text_e2e.gd"
const KS := {"shift": KEY_SHIFT, "alt": KEY_ALT, "ctrl": KEY_CTRL}
func mdrag(a: Vector2, b: Vector2, mods: Array = [], foto := "") -> void:
	await create_timer(0.5).timeout
	var tapa: Array = []
	var put := func(e: InputEventWithModifiers) -> void:
		e.shift_pressed = "shift" in mods; e.alt_pressed = "alt" in mods; e.ctrl_pressed = "ctrl" in mods
		send(e)
	Input.warp_mouse(a)
	for i in 3:
		var m := InputEventMouseMotion.new()
		m.position = a; m.global_position = a
		send(m); await K.frames(2)
	for vuelta in 6:
		var hc = root.gui_get_hovered_control()
		if hc == null or not ("CanvasLayer" in String(hc.get_path())): break
		for ly in root.find_children("*", "CanvasLayer", true, false):
			if ly.visible and ly.is_ancestor_of(hc): ly.visible = false; tapa.append(ly)
		await K.frames(2)
	for n in mods:
		var ke := InputEventKey.new()
		ke.keycode = KS[n]; ke.physical_keycode = KS[n]; ke.pressed = true
		put.call(ke)
	await K.frames(1)
	var hv = root.gui_get_hovered_control()
	print("NOTA ", mods, " ", a, " sobre ", hv.get_path() if hv else "lienzo")
	for d in [true, false]:
		if not d:
			for i in 11:
				var m := InputEventMouseMotion.new()
				var q := a.lerp(b, i / 10.0)
				m.position = q; m.global_position = q; m.button_mask = MOUSE_BUTTON_MASK_LEFT
				put.call(m); await K.frames(2)
			if foto != "": await K.shot(foto)
		var e := InputEventMouseButton.new()
		var p := a if d else b
		e.position = p; e.global_position = p; e.button_index = MOUSE_BUTTON_LEFT; e.pressed = d; e.button_mask = 1 if d else 0
		put.call(e); await K.frames(1)
	for n in mods:
		var ke := InputEventKey.new()
		ke.keycode = KS[n]; ke.physical_keycode = KS[n]
		send(ke)
	for ly in tapa: ly.visible = true
	await K.frames(5)
func tool(): return K.canvas.get_current_tool()
func grosor(n: Node2D) -> float:
	return float(n.get_meta("stroke_width", 0.0)) if String(n.get_meta("shape_type", "")).begins_with("text") else tool()._get_shape_stroke_width(n)
func lado(nombre: String) -> Vector2:
	for c in root.find_children(nombre, "Control", true, false):
		if "PANEL_BOUNDINGBOX" in String(c.get_path()) and c.is_visible_in_tree(): return c.get_global_transform_with_canvas() * (c.size * 0.5)
	return Vector2.INF
func elige(n: Node2D) -> void:
	K.api.select([]); await K.frames(2)
	K.api.select([n]); await K.frames(5)
func normales(ab) -> void:
	var o: Vector2 = ab.global_position
	var s_curva := Curve2D.new()
	s_curva.add_point(Vector2(0, 0), Vector2.ZERO, Vector2(60, -110)); s_curva.add_point(Vector2(200, 0), Vector2(-60, -110))
	var pts := PackedVector2Array()
	for k in 26: pts.append(Vector2(60 + k * 8, 640 + sin(k * 0.25) * 50))
	var casos := {
		"rectángulo": K.api.add_rect(o + Vector2(150, 120), Vector2(180, 120)),
		"elipse": K.api.add_ellipse(o + Vector2(420, 120), Vector2(180, 120)),
		"polígono": K.api.add_polygon(o + Vector2(680, 120), 80.0, 6),
		"estrella": K.api.add_star(o + Vector2(930, 120), 80.0),
		"Bézier": K.api.add_curve(s_curva, false),
		"forma": K.api.add_shape(PackedVector2Array([Vector2(330, 300), Vector2(520, 320), Vector2(430, 440)])),
		"pincel": K.brush(pts, 6.0, "pen", Color.RED, false, "Pincel"),
		"texto": K.api.add_text(o + Vector2(620, 330), "Negrita", 60, Color.BLUE),
	}
	casos["Bézier"].global_position = o + Vector2(50, 420)
	await K.frames(5)
	for k in casos:
		var n: Node2D = casos[k]
		await elige(n)
		var r: Rect2 = tool()._global_rect(n)
		var c := scr(r.get_center())
		var g0 := grosor(n); var p0 := n.global_position
		await mdrag(c, c + Vector2(50, 0), ["shift"])
		var g1 := grosor(n)
		ck(k + ": Mayús+arrastrar en el centro cambia el grosor", g1 > g0 + 0.05 and n.global_position.is_equal_approx(p0), [g0, g1])
		ck(k + ": sigue seleccionado", K.sm.get_selected() == [n], K.sm.get_selected())
		await undo()
		ck(k + ": Ctrl+Z del grosor", is_equal_approx(grosor(n), g0), [g0, grosor(n)])
		await elige(n)
		var esq := scr(r.position) + (Vector2(40, 16) if k == "rectángulo" else Vector2(16, 16))   # sin el tirador de la esquina
		await mdrag(esq, esq + Vector2(50, 0), ["shift"])
		ck(k + ": Mayús+arrastrar en un hueco del cuadro", grosor(n) > g0 + 0.05, [g0, grosor(n)])
		if grosor(n) != g0: await undo()
		await elige(n)
		var h := lado("handle_DM")
		var w0 := int(n.get_meta("font_weight", 400))
		var s0 := var_to_str(n.get("stroke_sides"))
		await mdrag(h, h + Vector2(80, 0), ["shift"])
		if k == "texto":
			ck("texto: Mayús+lado = negrita", int(n.get_meta("font_weight", 400)) > w0, n.get_meta("font_weight", 400))
		else:
			ck(k + ": Mayús+lado = grosor", grosor(n) > g0 + 0.05 or var_to_str(n.get("stroke_sides")) != s0, [g0, grosor(n)])
		await undo()
		ck(k + ": Ctrl+Z del lado", is_equal_approx(grosor(n), g0) and int(n.get_meta("font_weight", 400)) == w0 and var_to_str(n.get("stroke_sides")) == s0)
		await elige(n)
		var x0: Vector2 = tool()._global_rect(n).position
		var fx := h + Vector2(38, 0)
		await mdrag(fx, fx + Vector2(40, 30))
		var x1: Vector2 = tool()._global_rect(n).position
		ck(k + ": la flecha mueve solo en horizontal", x1.x > x0.x + 10 and absf(x1.y - x0.y) < 0.5, [x0, x1])
		await undo()
	# varios a la vez
	var dos: Array = [casos["rectángulo"], casos["elipse"]]
	K.api.select(dos); await K.frames(5)
	var a0 := grosor(dos[0]); var b0 := grosor(dos[1])
	var cc := scr(tool()._global_rect(dos[0]).get_center())
	await mdrag(cc, cc + Vector2(50, 0), ["shift"])
	ck("dos figuras: Mayús+arrastrar cambia las dos", grosor(dos[0]) > a0 + 0.05 and grosor(dos[1]) > b0 + 0.05)
	await undo()
	K.api.select([dos[0], dos[1]]); await K.frames(4)
	await mdrag(cc, cc, ["shift"])
	ck("Mayús+clic quieto quita de la selección", K.sm.get_selected() == [dos[1]], K.sm.get_selected())
	# con un fondo detrás: arrastrar ajusta lo elegido; el clic quieto añade el fondo
	var fondo: Node2D = K.api.add_rect(o + Vector2(550, 410), Vector2(1080, 800))
	fondo.get_parent().move_child(fondo, 0); await K.frames(3)
	var cv: Node2D = casos["Bézier"]
	await elige(cv)
	var m := scr(tool()._global_rect(cv).get_center())
	var gc := grosor(cv); var gf := grosor(fondo)
	await mdrag(m, m + Vector2(50, 0), ["shift"])
	ck("con fondo detrás: solo cambia la curva", grosor(cv) > gc + 0.05 and is_equal_approx(grosor(fondo), gf) and K.sm.get_selected() == [cv], K.sm.get_selected())
	await undo()
	await mdrag(m, m, ["shift"])
	ck("con fondo detrás: el clic quieto lo añade", K.sm.get_selected().size() == 2 and fondo in K.sm.get_selected(), K.sm.get_selected())
func en_curva(ab, kind: String, i: int) -> void:
	var o: Vector2 = ab.global_position + Vector2(60 + i * 290, 330)
	var ic = root.get_node("InspectorCore")
	var p: Node2D
	if kind == "Bézier":
		var c := Curve2D.new()
		c.add_point(Vector2.ZERO, Vector2.ZERO, Vector2(70, -90)); c.add_point(Vector2(240, 0), Vector2(-70, 90))
		p = K.api.add_curve(c, false); p.global_position = o
	elif kind == "pincel":
		var pts := PackedVector2Array()
		for k in 30: pts.append(o - ab.global_position + Vector2(k * 8, sin(k * 0.25) * 25))
		p = K.brush(pts, 22.0, "pen", Color.RED, false, "Pincel")
	else:
		p = K.api.add_polygon(o + Vector2(110, 20), 100.0, 6)
	var t: Node2D = K.api.add_text(o + Vector2(0, -210), "Hola curva", 26, Color.BLUE)
	await K.frames(4)
	K.api.select([t, p]); await K.frames(3)
	ContextMenuActions.execute("universal_text_on_path", K.canvas); await K.frames(8)
	var l: Line2D = K.sm.get_selected()[0]
	var src: Node2D = ic.path_text_source(l)
	var z: float = K.canvas.get_viewport().get_canvas_transform().get_scale().x
	var pos := func(k: String) -> Vector2: return scr(TPH._handle_pos(TPH.layout(l)[k], k, z))
	var todos: Array = []
	for k in ["start", "end", "mid", "dist"]: todos.append(pos.call(k))
	for k in ["handle_IM", "handle_DM", "handle_MA", "MB", "handle_IA", "handle_DA", "handle_IB", "handle_DB"]: todos.append(lado(k))
	var cerca := INF
	for a in 4:
		for b in range(a + 1, todos.size()):
			cerca = minf(cerca, (todos[a] as Vector2).distance_to(todos[b]))
	ck(kind + ": los tiradores del texto no tapan los lados", cerca >= 10.0, [cerca, todos])
	await K.shot("tiradores_%s_%s" % [tag.trim_suffix(": "), kind])
	# negrita
	var ap := var_to_str(l.get_meta("brush_obj")["src"])
	var h := lado("handle_DM")
	var caja: float = tool()._global_rect(l).size.x
	await mdrag(h, h + Vector2(80, 0), ["shift"], "negrita_%s_%s" % [tag.trim_suffix(": "), kind])
	ck(kind + ": Mayús+lado = negrita variable", int(src.get_meta("font_weight", 400)) == 700 and var_to_str(l.get_meta("brush_obj")["src"]) != ap, src.get_meta("font_weight", 400))
	ck(kind + ": el cuadro sigue ceñido al texto", tool()._global_rect(l).size.x < caja * 1.35, [caja, tool()._global_rect(l).size.x])
	await undo()
	ck(kind + ": Ctrl+Z de la negrita", int(src.get_meta("font_weight", 400)) == 400 and var_to_str(l.get_meta("brush_obj")["src"]) == ap)
	# contorno
	await elige(l)
	var at := scr(on_text(l))
	var w0 := l.width
	await mdrag(at, at + Vector2(24, 0), ["shift"], "contorno_%s_%s" % [tag.trim_suffix(": "), kind])
	ck(kind + ": Mayús+arrastrar = contorno de las letras", float(src.get_meta("stroke_width", 0.0)) > 1.0 and var_to_str(l.get_meta("brush_obj")["src"]) != ap and l.width >= w0 - 0.01, src.get_meta("stroke_width", 0.0))
	await undo()
	ck(kind + ": Ctrl+Z del contorno", float(src.get_meta("stroke_width", 0.0)) < 0.01 and var_to_str(l.get_meta("brush_obj")["src"]) == ap)
	# distancia
	await elige(l)
	var n: Vector2 = TPH.layout(l)["dist"]["n"]
	var d: Vector2 = pos.call("dist")
	var g0: Rect2 = tool()._global_rect(l)
	await mdrag(d, d - n * 30.0, [], "distancia_%s_%s" % [tag.trim_suffix(": "), kind])
	var v := float(ic._read(l, "path_text_shift"))
	ck(kind + ": el tirador naranja separa el texto", absf(v - 30.0 / z) <= 2.5, [v, 30.0 / z])
	ck(kind + ": el tirador sigue al ratón", (pos.call("dist") as Vector2).distance_to(d - n * 30.0) < 4.0, [pos.call("dist"), d - n * 30.0])
	await undo()
	ck(kind + ": Ctrl+Z de la distancia", absf(float(ic._read(l, "path_text_shift"))) < 0.01)
	K.api.redo(); await K.frames(5)
	ck(kind + ": rehacer la distancia", is_equal_approx(float(ic._read(l, "path_text_shift")), v))
	await elige(l)
	d = pos.call("dist")
	await mdrag(d, d + n * 60.0)
	ck(kind + ": también hacia el otro lado", float(ic._read(l, "path_text_shift")) < -5.0, ic._read(l, "path_text_shift"))
	await undo()
	# flecha y esquina
	await elige(l)
	h = lado("handle_DM") + Vector2(38, 0)
	# con la página activa el tirador también manda (antes movía la página)
	ab.is_selected = true
	d = pos.call("dist"); var ap0: Vector2 = ab.global_position
	await mdrag(d, d + n * 20.0)
	ck(kind + ": con la página activa no se mueve la página", ab.global_position.is_equal_approx(ap0) and not is_equal_approx(float(ic._read(l, "path_text_shift")), v), [ap0, ab.global_position])
	await undo(); await elige(l)
	h = lado("handle_DM") + Vector2(38, 0)
	var x0: Vector2 = tool()._global_rect(l).position
	await mdrag(h, h + Vector2(40, 30))
	print("NOTA flecha en texto en trazado: ", tool()._global_rect(l).position - x0)
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://shift_gestures")
	if not await K.boot("smart"): quit(1); return
	TPH = load("res://script_gdscript/tools/move/text_path_handles.gd")
	var solo := OS.get_environment("SOLO_GESTOS")
	for mode in (solo.split(",") if solo != "" else PackedStringArray(["smart", "modern", "professional"])):
		tag = mode + ": "
		root.get_node("GlobalUI").set_ui_mode(mode); await K.frames(15)
		for parte in 2:
			var ab: Node2D = await K.artboard(Vector2(1100, 820), "P %s %d" % [mode, parte])
			await K.look_at(ab)
			K.canvas.switch_tool("move"); await K.frames(5)
			if parte == 0: await normales(ab)
			elif "dist" in FileAccess.get_file_as_string("res://script_gdscript/tools/move/text_path_handles.gd"):
				var i := 0
				for kind in ["Bézier", "pincel", "polígono"]:
					await en_curva(ab, kind, i); i += 1
				var antes: Array = ab.get_children().filter(func(x): return x is Line2D and x.has_meta("brush_ref")).map(func(x): return root.get_node("InspectorCore")._read(x, "path_text_shift"))
				var abs: Array = await K.save_reload("dist_" + mode)
				await K.frames(6)
				var tras: Array = abs[-1].find_children("*", "Line2D", true, false).filter(func(x): return x.has_meta("brush_ref")).map(func(x): return root.get_node("InspectorCore")._read(x, "path_text_shift"))
				ck("guardar y abrir conserva la distancia", antes == tras and antes.size() == 3, [antes, tras])
			for p in K.cont.get_children():
				if p.is_in_group("artboards"): K.cont.remove_child(p); p.free()
	print("RESULT: ", "OK" if K.fails == 0 else "FAIL %d" % K.fails)
	quit(1 if K.fails else 0)
