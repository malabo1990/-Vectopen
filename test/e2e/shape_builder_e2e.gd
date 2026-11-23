## E2E del CONSTRUCTOR DE FORMAS con ratón real (Modern y Smart):
##   · arrastrar deprisa por 3 regiones las une (no se salta ninguna);
##   · la unión toma el color de la región donde empieza; las originales se
##     recortan (no quedan figuras ocultas); un Ctrl+Z lo deshace todo;
##   · Alt + clic borra una región;
##   · agujero: rectángulo dentro de otro → unir anillo + interior = lleno;
##   · rendimiento: activar con 24 figuras solapadas y pasar el ratón.
extends SceneTree

var K
var api

func _init() -> void:
	_run.call_deferred()
	create_timer(300.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _send(ev: InputEvent) -> void:
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func scr(ab: Node2D, p: Vector2) -> Vector2:
	return K.canvas.get_viewport().get_canvas_transform() * ab.to_global(p)

func mv(at: Vector2, held: bool, alt := false) -> void:
	var m := InputEventMouseMotion.new()
	m.position = at
	m.global_position = at
	m.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	m.alt_pressed = alt
	_send(m)
	await process_frame

func bt(at: Vector2, down: bool, alt := false) -> void:
	var b := InputEventMouseButton.new()
	b.position = at
	b.global_position = at
	b.button_index = MOUSE_BUTTON_LEFT
	b.pressed = down
	b.alt_pressed = alt
	b.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	_send(b)
	await process_frame

func shapes_in(ab: Node) -> Array:
	return ab.get_children().filter(func(n) -> bool: return n is VectorShape or n is VectorPath)

func hidden_count(ab: Node) -> int:
	return shapes_in(ab).filter(func(n) -> bool: return not n.visible).size()

func area_of(n: Node2D) -> float:
	var PS = load("res://script_gdscript/shapes/poly_set.gd")
	var rings: Array = []
	for g in load("res://script_gdscript/shapes/VectorGeometryCore.gd").get_evaluated_geometry(n):
		rings.append(g)
	return PS.total_area(PS.of_rings_evenodd(rings))

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://shape_builder")
	for mode in ["modern", "smart"]:
		if not await K.boot(mode):
			quit(1)
			return
		api = K.api
		var ab: Node2D = await K.artboard(Vector2(1200, 800), "Constructor " + mode, Color.WHITE)
		await K.look_at(ab)
		# un poco más lejos: todo en la zona libre (sin paneles flotantes encima)
		K.canvas.zoom_at_point(0.7, ab.to_global(Vector2(700, 400)))
		await K.frames(3)
		# 1. tres rectángulos en fila, solapados: regiones A | AB | B | BC | C
		var a = api.add_rect(Vector2(550, 300), Vector2(200, 160), 0.0, "A")
		var b = api.add_rect(Vector2(700, 300), Vector2(200, 160), 0.0, "B")
		var c = api.add_rect(Vector2(850, 300), Vector2(200, 160), 0.0, "C")
		api.set_props(a, {"fill_color": Color(0.9, 0.3, 0.2)})
		api.set_props(b, {"fill_color": Color(0.2, 0.7, 0.3)})
		api.set_props(c, {"fill_color": Color(0.2, 0.4, 0.9)})
		await K.frames(3)
		api.select([a, b, c])
		await K.frames(3)
		K.canvas.switch_tool("shape_builder")
		await K.frames(4)
		var sb = K.canvas.current_tool
		K.check("%s: el constructor divide en 5 regiones" % mode, sb._atomic_regions.size() == 5, str(sb._atomic_regions.size()))
		var n0 := shapes_in(ab).size()
		# arrastre RÁPIDO de A-sola a B-C (2 movimientos grandes)
		var p0 := scr(ab, Vector2(480, 300))
		await mv(p0, false)
		await bt(p0, true)
		await mv(scr(ab, Vector2(670, 300)), true)
		await mv(scr(ab, Vector2(790, 300)), true)
		await bt(scr(ab, Vector2(790, 300)), false)
		await K.frames(4)
		var after := shapes_in(ab)
		var union_n: Array = after.filter(func(n) -> bool: return String(n.name).ends_with("(unión)"))
		K.check("%s: arrastrar deprisa une las regiones cruzadas (A, AB, B, BC)" % mode, union_n.size() == 1 and absf(area_of(union_n[0]) - (150 + 50 + 100 + 50) * 160.0) < 400.0, "%s" % [union_n.map(func(n): return area_of(n))])
		if union_n.size() == 1:
			K.check("%s: la unión toma el color de la región donde empieza (A)" % mode, (union_n[0].fill_color as Color).is_equal_approx(Color(0.9, 0.3, 0.2)))
		K.check("%s: no quedan figuras ocultas" % mode, hidden_count(ab) == 0, str(hidden_count(ab)))
		var c_rest: Array = after.filter(func(n) -> bool: return String(n.name).begins_with("C"))
		K.check("%s: C queda recortada (solo su parte libre)" % mode, c_rest.size() == 1 and absf(area_of(c_rest[0]) - 150.0 * 160.0) < 300.0, "%s" % [c_rest.map(func(n): return area_of(n))])
		api.undo()
		await K.frames(4)
		var back := shapes_in(ab)
		K.check("%s: un Ctrl+Z devuelve las 3 figuras originales" % mode, back.size() == n0 and a.is_inside_tree() and b.is_inside_tree() and c.is_inside_tree(), "%d" % back.size())
		# 2. Alt + clic: borrar la intersección A∩B
		K.canvas.switch_tool("move")
		api.select([a, b, c])
		await K.frames(2)
		K.canvas.switch_tool("shape_builder")
		await K.frames(3)
		var pab := scr(ab, Vector2(625, 300))
		await mv(pab, false, true)
		await bt(pab, true, true)
		await bt(pab, false, true)
		await K.frames(4)
		var tot := 0.0
		for n in shapes_in(ab):
			tot += area_of(n)
		K.check("%s: Alt + clic borra la región A∩B" % mode, absf(tot - (3 * 200 * 160.0 - 2 * 50 * 160.0)) < 600.0, "%.0f" % tot)
		api.undo()
		await K.frames(3)
		# 3. agujero: un rectángulo dentro de otro
		K.canvas.switch_tool("move")
		for n in shapes_in(ab):
			api.delete(n)
		await K.frames(2)
		var big = api.add_rect(Vector2(750, 400), Vector2(400, 300), 0.0, "Grande")
		var small = api.add_rect(Vector2(750, 400), Vector2(120, 100), 0.0, "Pequeño")
		api.select([big, small])
		await K.frames(2)
		K.canvas.switch_tool("shape_builder")
		await K.frames(3)
		sb = K.canvas.current_tool
		var ring_ok := false
		for reg in sb._atomic_regions:
			if (reg["pieces"][0]["h"] as Array).size() == 1:
				ring_ok = true
		K.check("%s: el anillo (grande − pequeño) es una región con agujero" % mode, sb._atomic_regions.size() == 2 and ring_ok, str(sb._atomic_regions.size()))
		var q0 := scr(ab, Vector2(580, 400))
		await mv(q0, false)
		await bt(q0, true)
		await mv(scr(ab, Vector2(670, 400)), true)
		await mv(scr(ab, Vector2(750, 400)), true)
		await bt(scr(ab, Vector2(750, 400)), false)
		await K.frames(4)
		var full: Array = shapes_in(ab).filter(func(n) -> bool: return String(n.name).ends_with("(unión)"))
		K.check("%s: unir anillo + interior = rectángulo lleno (sin agujero)" % mode, full.size() == 1 and absf(area_of(full[0]) - 400.0 * 300.0) < 500.0 and shapes_in(ab).size() == 1, "%s / %d" % [full.map(func(n): return area_of(n)), shapes_in(ab).size()])
		await K.shot("constructor_" + mode)
		# 4. rendimiento: 24 círculos solapados
		K.canvas.switch_tool("move")
		for n in shapes_in(ab):
			api.delete(n)
		var many: Array = []
		for i in 24:
			many.append(api.add_ellipse(Vector2(150 + (i % 8) * 110, 200 + int(i / 8) * 110), Vector2(160, 160), "E%d" % i))
		api.select(many)
		await K.frames(3)
		var t0 := Time.get_ticks_usec()
		K.canvas.switch_tool("shape_builder")
		var act_ms := (Time.get_ticks_usec() - t0) / 1000.0
		await K.frames(2)
		sb = K.canvas.current_tool
		var t1 := Time.get_ticks_usec()
		for k in 30:
			await mv(scr(ab, Vector2(150 + k * 25, 300)), false)
		var hov_ms := (Time.get_ticks_usec() - t1) / 1000.0 / 30.0
		print("BENCH constructor_24 activar_ms=%.0f regiones=%d fotograma_hover_ms=%.1f" % [act_ms, sb._atomic_regions.size(), hov_ms])
		K.check("%s: activar con 24 figuras ≤ 1,5 s" % mode, act_ms <= 1500.0, "%.0f ms" % act_ms)
		K.check("%s: pasar el ratón va fluido (≤ 34 ms por fotograma)" % mode, hov_ms <= 34.0, "%.1f ms" % hov_ms)
		K.canvas.switch_tool("move")
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
