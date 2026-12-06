# =============================================================================
# LUZ 2D «SOLO OBJETOS ELEGIDOS»: desde el panel de luz, «Elegir en el lienzo»
# → clic en una estrella y Mayús+clic en un círculo → «Listo». Solo ellos se
# iluminan y dan sombra con esa luz; el rectángulo grande, no. Deshacer y
# guardar / abrir.
# =============================================================================
extends SceneTree
var K
func _init() -> void:
	_run.call_deferred()
	create_timer(150.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))
func _send(ev: InputEvent) -> void:
	if ev is InputEventMouse:
		Input.warp_mouse((ev as InputEventMouse).position)
	Input.parse_input_event(ev)
	Input.flush_buffered_events()
func _shift(down: bool) -> void:
	var k := InputEventKey.new()
	k.keycode = KEY_SHIFT
	k.physical_keycode = KEY_SHIFT
	k.pressed = down
	_send(k)
	await process_frame

func click(at: Vector2, shift := false) -> void:
	if shift:
		await _shift(true)
	var mm := InputEventMouseMotion.new()
	mm.position = at
	mm.global_position = at
	_send(mm)
	await process_frame
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.shift_pressed = shift
		e.position = at
		e.global_position = at
		e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
		_send(e)
		await process_frame
	if shift:
		await _shift(false)
	await K.frames(4)
func scr(n: Node2D) -> Vector2:
	return n.get_global_transform_with_canvas() * Vector2.ZERO
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://light_targets")
	if not await K.boot("modern"):
		quit(1); return
	var api = K.api
	var ab: Node2D = await K.artboard(Vector2(1200, 600), "L", Color(0.35, 0.37, 0.42))
	var big: Node2D = api.add_rect(Vector2(420, 320), Vector2(500, 340), 12.0, "Grande")
	api.set_prop(big, "fill_color", Color(0.8, 0.8, 0.84))
	var star: Node2D = api.add_star(Vector2(420, 320), 70.0, 5, 0.5, "Estrella")
	api.set_prop(star, "fill_color", Color(0.95, 0.6, 0.2))
	var circ: Node2D = api.add_ellipse(Vector2(900, 300), Vector2(140, 140), "Círculo")
	api.set_prop(circ, "fill_color", Color(0.3, 0.6, 0.95))
	var L: Node2D = api.add_light(Vector2(150, 90), "point", {"radius": 1500.0, "energy": 1.3})
	await K.look_at(ab, 0.0)
	for i in 20: await process_frame
	api.select([L])
	await K.frames(10)
	var panel: Control = null
	for n in root.find_children("light", "", true, false):
		if n.has_method("selected_light"):
			panel = n
	K.check("panel de luz", panel != null)
	panel.visible = true
	panel.sync()
	await K.frames(3)
	var pick: Button = panel.find_child("PickTargets", true, false)
	K.check("botón «Elegir en el lienzo»", pick != null and pick.is_visible_in_tree())
	pick.pressed.emit()
	await K.frames(4)
	var tool = K.canvas.get("current_tool")
	print("  herramienta en modo elegir: ", tool.get_script().resource_path.get_file() if tool and tool.get_script() else str(tool), " panel visible: ", panel.is_visible_in_tree())
	K.check("modo elegir: el panel sigue visible y pide «Listo»", panel.is_visible_in_tree() and pick.text.begins_with(tr("Listo").left(4)), pick.text)
	await click(scr(star))
	await click(scr(circ), true)
	var sel: Array = K.ic.selection() if K.ic else []
	K.check("clic + Mayús+clic seleccionan estrella y círculo", sel.has(star) and sel.has(circ) and sel.size() == 2, str(sel.size()))
	K.check("«Listo (2)»", pick.text.contains("2"), pick.text)
	pick.pressed.emit()
	await K.frames(10)
	K.check("la luz queda «solo objetos elegidos» con 2", L.lamp_targets_only and L.lamp_targets.size() == 2)
	K.check("vuelve a quedar seleccionada la luz", K.ic.selection() == [L])
	var tb: int = L.target_bit()
	K.check("la luz solo alumbra su capa", L._light.range_item_cull_mask == tb)
	K.check("estrella y círculo en la capa de la luz; el grande no", (star.light_mask & tb) != 0 and (circ.light_mask & tb) != 0 and (big.light_mask & tb) == 0)
	await K.frames(4)
	K.check("sombra: estrella sí, grande no", star.get_node_or_null("_LightShadow") != null and (big.get_node_or_null("_LightShadow") == null or (big.get_node("_LightShadow").shadows as Array).is_empty()))
	api.select([])
	for i in 30: await process_frame
	await K.shot("elegidos")
	api.undo()
	await K.frames(10)
	K.check("Ctrl+Z: vuelve a alumbrar toda la página", not L.uses_targets() and big.get_node_or_null("_LightShadow") != null and not (big.get_node("_LightShadow").shadows as Array).is_empty())
	api.redo()
	await K.frames(10)
	var path := OS.get_cache_dir().path_join("vectopen_ltargets.vtp")
	var dr = root.get_node("DataRepository")
	var saved: String = dr.save_project(path)
	K.check("guardar y abrir", saved != "" and dr.load_project(saved))
	await K.frames(15)
	var L2 = null
	var star2 = null
	for a in K.canvas.get_node("ArtboardsContainer").get_children():
		if a.has_method("wake_now"):
			a.wake_now()
		for n in a.find_children("*", "", true, false):
			if String(n.get_meta("shape_type", "")) == "light":
				L2 = n
			if String(n.name) == "Estrella":
				star2 = n
	for i in 10: await process_frame
	K.check("al abrir: la luz conserva sus objetos y los alumbra", L2 != null and L2.uses_targets() and star2 != null and L2.is_target(star2) and (star2.light_mask & L2.target_bit()) != 0)
	DirAccess.remove_absolute(path)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
