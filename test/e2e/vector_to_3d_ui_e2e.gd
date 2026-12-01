# =============================================================================
# VECTOR → 3D desde la interfaz: clic derecho real sobre una figura ›
# «Convertir en 3D» (Modern y Pro); el inspector muestra Profundidad, Bisel y
# Material, cambian el modelo y un Ctrl+Z lo deshace.
# =============================================================================
extends SceneTree

var K
var api

func _init() -> void:
	_run.call_deferred()
	create_timer(400.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _send(ev: InputEvent) -> void:
	if ev is InputEventMouse:
		Input.warp_mouse((ev as InputEventMouse).position)
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func click(at: Vector2, button: int) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = at
	mm.global_position = at
	_send(mm)
	await process_frame
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = button
		e.pressed = down
		e.position = at
		e.global_position = at
		e.button_mask = (MOUSE_BUTTON_MASK_LEFT if button == MOUSE_BUTTON_LEFT else MOUSE_BUTTON_MASK_RIGHT) if down else 0
		_send(e)
		await process_frame
	await K.frames(6)

func find_item(text: String) -> Variant:
	for l in root.find_children("*", "Label", true, false):
		if l.is_visible_in_tree() and l.text == text:
			var b = l.get_parent()
			while b and not (b is Button):
				b = b.get_parent()
			if b:
				return b
	for b in root.find_children("*", "Button", true, false):
		if b.is_visible_in_tree() and b.text == text:
			return b
	for pm in root.find_children("*", "PopupMenu", true, false):
		if pm.visible:
			for i in pm.item_count:
				if pm.get_item_text(i) == text:
					return [pm, i]
	return null

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://vector_to_3d_ui")
	for mode in ["modern", "pro"]:
		if not await K.boot(mode):
			quit(1)
			return
		api = K.api
		var ab: Node2D = await K.artboard(Vector2(900, 600), "3D " + mode, Color(0.96, 0.96, 0.97))
		await K.look_at(ab, 0.8)
		var star = api.add_star(Vector2(450, 300), 160, 5, 0.5, "Estrella")
		api.set_props(star, {"fill_color": Color("#e53e3e"), "stroke_width": 0.0})
		api.select([star])
		await K.frames(4)
		var vp: Transform2D = K.canvas.get_viewport().get_canvas_transform()
		await click(vp * star.global_position, MOUSE_BUTTON_RIGHT)
		var it = find_item(TranslationServer.translate("Convertir en 3D"))
		K.check("%s: el clic derecho ofrece «Convertir en 3D»" % mode, it != null)
		await K.shot("menu_" + mode)
		if it is Button:
			await click((it as Button).get_global_rect().get_center(), MOUSE_BUTTON_LEFT)
		elif it is Array:
			it[0].id_pressed.emit(it[0].get_item_id(it[1]))
			await K.frames(6)
		var m = null
		for n in ab.find_children("*", "", true, false):
			if n.has_method("is_extruded") and n.is_extruded():
				m = n
		K.check("%s: la estrella es ahora un modelo 3D (y se guarda dentro)" % mode, m != null and star.get_parent() == m and not star.visible)
		if m == null:
			continue
		api.select([m])
		for i in 20:
			await process_frame
		K.check("%s: con el modelo seleccionado se puede «Exportar modelo 3D…»" % mode, ContextMenuActions.can_export_3d(K.canvas))
		var ic = root.get_node("InspectorCore")
		var cur: Dictionary = ic.current_props()
		K.check("%s: el inspector tiene Profundidad, Bisel y Material" % mode, cur.has("extrude_depth") and cur.has("extrude_bevel") and cur.has("extrude_material"), str(cur.keys().filter(func(k): return String(k).begins_with("extrude"))))
		var row_ok := false
		for l in root.find_children("*", "Label", true, false):
			if l.is_visible_in_tree() and l.text == TranslationServer.translate("Profundidad"):
				row_ok = true
		K.check("%s: la fila «Profundidad» se ve en el panel" % mode, row_ok)
		var d0: float = m.extrude_depth
		ic.apply("extrude_depth", d0 * 2.0)
		ic.apply("extrude_material", "metal")
		await K.frames(10)
		K.check("%s: cambiar la profundidad y el material rehace el modelo" % mode, is_equal_approx(m.extrude_depth, d0 * 2.0) and m.extrude_material == "metal")
		await K.shot("inspector_" + mode)
		api.undo()
		api.undo()
		await K.frames(6)
		K.check("%s: Ctrl+Z vuelve a la profundidad anterior" % mode, is_equal_approx(m.extrude_depth, d0) and m.extrude_material == "glossy", "%.1f %s" % [m.extrude_depth, m.extrude_material])
		api.undo()
		await K.frames(6)
		K.check("%s: otro Ctrl+Z devuelve la estrella 2D" % mode, star.is_inside_tree() and star.visible and star.get_parent() == ab.get_node_or_null("VectorDrawingLayer") if ab.get_node_or_null("VectorDrawingLayer") else star.visible and not m.is_inside_tree())
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
