## E2E de las ACCIONES DE NODOS con ratón real (Modern y Pro):
##   · seleccionar nodos con clic / Mayús+clic y «Eliminar» del panel: el
##     círculo conserva su forma; Ctrl+Z lo devuelve;
##   · «Unir» (Mayús+J) junta un extremo con el del otro trazado (uno solo);
##   · «Unir con línea» conecta con un tramo recto; cerrar uniendo extremos;
##   · «Dividir» (Mayús+B): dos trazados con el MISMO estilo; deshacer;
##   · los botones se activan según la selección y el panel explica qué harán.
extends SceneTree

var K
var api
var CMA

func _init() -> void:
	_run.call_deferred()
	create_timer(300.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _send(ev: InputEvent) -> void:
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func scr(gp: Vector2) -> Vector2:
	return K.canvas.get_viewport().get_canvas_transform() * gp

func click(at: Vector2, shift := false) -> void:
	if shift:
		var k := InputEventKey.new(); k.keycode = KEY_SHIFT; k.physical_keycode = KEY_SHIFT; k.pressed = true; k.shift_pressed = true
		_send(k)
		await process_frame
	var m := InputEventMouseMotion.new(); m.position = at; m.global_position = at
	_send(m)
	await process_frame
	for down in [true, false]:
		var b := InputEventMouseButton.new()
		b.position = at; b.global_position = at
		b.button_index = MOUSE_BUTTON_LEFT; b.pressed = down; b.shift_pressed = shift
		b.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
		_send(b)
		await process_frame
	if shift:
		var k2 := InputEventKey.new(); k2.keycode = KEY_SHIFT; k2.pressed = false
		_send(k2)
	await create_timer(0.35).timeout     # que no cuente como doble clic

func key(code: int, shift := false, alt := false, ctrl := false) -> void:
	for down in [true, false]:
		var k := InputEventKey.new()
		k.keycode = code; k.physical_keycode = code; k.pressed = down
		k.shift_pressed = shift; k.alt_pressed = alt; k.ctrl_pressed = ctrl
		_send(k)
		await process_frame

func click_node(path: Node2D, i: int, shift := false) -> void:
	await click(scr(path.to_global(path.curve.get_point_position(i))), shift)

func press_button(name: String) -> bool:
	var b: Button = root.find_child(name, true, false)
	if b == null or not b.is_visible_in_tree() or b.disabled:
		return false
	await click(b.get_global_rect().get_center())
	return true

func btn(name: String) -> Button:
	return root.find_child(name, true, false)

func circle(c: Vector2, r: float, n: int) -> Curve2D:
	var cv := Curve2D.new()
	var d := TAU / n
	var k := 4.0 / 3.0 * tan(d / 4.0) * r
	for i in n:
		var a := d * i
		cv.add_point(c + Vector2(cos(a), sin(a)) * r, -Vector2(-sin(a), cos(a)) * k, Vector2(-sin(a), cos(a)) * k)
	return cv

func radial(path: Node2D, c: Vector2, r: float) -> float:
	var cv: Curve2D = path.curve.duplicate()
	cv.add_point(cv.get_point_position(0), cv.get_point_in(0), Vector2.ZERO)
	cv.bake_interval = 0.5
	var m := 0.0
	for q in cv.get_baked_points():
		m = maxf(m, absf(q.distance_to(c) - r))
	return m

func edit(path: Node2D) -> Object:
	K.canvas.switch_tool("move")
	await K.frames(2)
	api.select([path])
	await K.frames(2)
	CMA.open_node_editor(K.canvas, path)
	await K.frames(6)
	var t = K.canvas.current_tool
	t.selected_nodes.clear()
	return t

func paths_in(ab: Node) -> Array:
	return ab.get_children().filter(func(n) -> bool: return n is Path2D and n.name != "_BrushNodeProxy")

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://node_ops")
	CMA = load("res://script_gdscript/ui/context_menu_actions.gd")
	for mode in ["modern", "professional"]:
		if not await K.boot(mode):
			quit(1)
			return
		api = K.api
		var ab: Node2D = await K.artboard(Vector2(1200, 800), "Nodos " + mode, Color.WHITE)
		await K.look_at(ab)
		K.canvas.zoom_at_point(0.8, ab.to_global(Vector2(600, 400)))
		await K.frames(3)
		# 1. círculo de 8 nodos: borrar 4 conservando la forma
		var cen := Vector2(600, 400)
		var circ = api.add_curve(circle(cen, 180, 8), true, "Círculo")
		circ.stroke_width = 3.0
		circ.fill_color = Color(0.95, 0.6, 0.2)
		await K.frames(3)
		var t = await edit(circ)
		K.check("%s: con nada seleccionado, «Eliminar» está desactivado" % mode, btn("NodeDelete") != null and btn("NodeDelete").disabled)
		await click_node(circ, 1)
		for i in [3, 5, 7]:
			await click_node(circ, i, true)
		await create_timer(0.3).timeout
		K.check("%s: clic + Mayús+clic seleccionan 4 nodos" % mode, t.selected_nodes.size() == 4, str(t.selected_nodes))
		var hint: Label = root.find_child("NodeHint", true, false)
		K.check("%s: el panel explica qué hará" % mode, hint != null and hint.text.contains("conserva"), hint.text if hint else "-")
		await K.shot("panel_" + mode)
		var ok := await press_button("NodeDelete")
		await K.frames(3)
		K.check("%s: «Eliminar» del panel quita 4 nodos" % mode, ok and circ.curve.point_count == 4, str(circ.curve.point_count))
		K.check("%s: el círculo conserva la forma (≤ 1 px)" % mode, radial(circ, ab.to_global(cen) - circ.global_position if false else cen, 180) <= 1.0, "%.2f px" % radial(circ, cen, 180))
		api.undo()
		await K.frames(3)
		K.check("%s: Ctrl+Z devuelve los 8 nodos" % mode, circ.curve.point_count == 8)
		# 2. unir con otro trazado (Mayús+J)
		var a = api.add_path(PackedVector2Array([Vector2(200, 650), Vector2(350, 600), Vector2(500, 650)]), false, "Línea A")
		var b = api.add_path(PackedVector2Array([Vector2(520, 655), Vector2(650, 700), Vector2(800, 650)]), false, "Línea B")
		await K.frames(3)
		t = await edit(a)
		await click_node(a, 2)
		K.check("%s: un extremo: «Unir» activo (con el otro trazado)" % mode, t.join_kind() == "other" and not btn("NodeJoin").disabled, t.join_kind())
		await key(KEY_J, true)
		await K.frames(3)
		K.check("%s: Mayús+J une A con B en un solo trazado" % mode, a.curve.point_count == 5 and not b.is_inside_tree(), "%d nodos, B en árbol=%s" % [a.curve.point_count, b.is_inside_tree()])
		api.undo()
		await K.frames(3)
		K.check("%s: deshacer devuelve B y A" % mode, a.curve.point_count == 3 and b.is_inside_tree())
		# 3. unir con línea (botón)
		t = await edit(a)
		await click_node(a, 2)
		ok = await press_button("NodeJoinLine")
		await K.frames(3)
		K.check("%s: «Unir con línea» conecta A y B con un tramo recto" % mode, ok and a.curve.point_count == 6 and not b.is_inside_tree() and a.curve.get_point_out(2) == Vector2.ZERO and a.curve.get_point_in(3) == Vector2.ZERO, str(a.curve.point_count))
		api.undo()
		await K.frames(3)
		# 4. cerrar uniendo los dos extremos
		t = await edit(a)
		await click_node(a, 0)
		await click_node(a, 2, true)
		K.check("%s: los dos extremos → «cerrar»" % mode, t.join_kind() == "close", t.join_kind())
		ok = await press_button("NodeJoin")
		await K.frames(3)
		K.check("%s: «Unir» con los dos extremos cierra el trazado" % mode, ok and a.closed and a.curve.point_count == 2, "%s %d" % [a.closed, a.curve.point_count])
		api.undo()
		await K.frames(3)
		# 5. dividir (Mayús+B) conservando el estilo
		var w = api.add_path(PackedVector2Array([Vector2(150, 150), Vector2(300, 100), Vector2(450, 150), Vector2(600, 100), Vector2(750, 150)]), false, "Onda")
		w.stroke_width = 6.0
		w.stroke_color = Color(0.2, 0.4, 0.9)
		await K.frames(3)
		t = await edit(w)
		await click_node(w, 2)
		var before := paths_in(ab).size()
		await key(KEY_B, true)
		await K.frames(3)
		var after := paths_in(ab)
		var piece: Node = null
		for p in after:
			if p != w and String(p.name).begins_with("Onda"):
				piece = p
		K.check("%s: Mayús+B divide en dos trazados" % mode, after.size() == before + 1 and w.curve.point_count == 3 and piece != null and piece.curve.point_count == 3, "%d→%d" % [before, after.size()])
		if piece:
			K.check("%s: el trozo conserva el estilo" % mode, absf(piece.stroke_width - 6.0) < 0.01 and (piece.stroke_color as Color).is_equal_approx(Color(0.2, 0.4, 0.9)))
		api.undo()
		await K.frames(3)
		K.check("%s: deshacer la división" % mode, paths_in(ab).size() == before and w.curve.point_count == 5)
		K.canvas.switch_tool("move")
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
