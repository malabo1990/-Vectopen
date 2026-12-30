## CONTORNOS A VECTOR con el RATÓN, sin complementos: maniquí, articulado, cubo,
## esfera y extrusión. También: giro de una articulación sobre su eje y nombres
## únicos al añadir varios modelos.
extends SceneTree
var K
func _init() -> void:
	_run.call_deferred()
	create_timer(70.0).timeout.connect(func() -> void:
		print("TIMEOUT")
		quit(2))
func click(c: Control) -> void:
	var p: Node = c.get_parent()
	while p:
		if p is ScrollContainer:
			p.ensure_control_visible(c)
		p = p.get_parent()
	await K.frames(8)
	var at := c.get_global_rect().get_center()
	var mv := InputEventMouseMotion.new()
	mv.position = at
	mv.global_position = at
	Input.parse_input_event(mv)
	await K.frames(2)
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.position = at
		e.global_position = at
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.button_mask = 1 if down else 0
		Input.parse_input_event(e)
		await K.frames(2)
	await K.frames(4)
func _run() -> void:
	var mode := OS.get_environment("FORCE_MODE")
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://ui_trace3d")
	K.check("arranque", await K.boot(mode if mode != "" else "smart"))
	var api = K.api
	var sm := root.get_node("SelectionManager")
	var hm := root.get_node("HistoryManager")
	var ab = await K.artboard(Vector2(1500, 900), "Contornos")
	await K.look_at(ab)
	root.get_node("GlobalEvents").emit_safe("request_tool_panel", "model3d")
	await K.frames(15)
	var panel = get_first_node_in_group("vectopen_panel_3d")
	var models: Array = []
	models.append(api.add_mannequin(Vector2(160, 230), "walk", 380.0))
	models.append(api.add_mannequin(Vector2(450, 230), "run", 380.0))
	models.append(api.add_primitive("cube", Vector2(740, 230)))
	models.append(api.add_primitive("sphere", Vector2(1010, 230)))
	models.append(api.add_primitive("torus", Vector2(1290, 230)))
	await K.frames(10)
	var names := {}
	for m in models:
		names[String(m.name)] = true
	K.check("nombres únicos y sin @", names.size() == 5 and not "".join(names.keys()).contains("@"), str(names.keys()))
	var d1: Dictionary = models[1].mannequin.duplicate(true)
	d1["style"] = "wood"
	models[1].set_mannequin(d1)
	models[2].model_rotation = Vector3(25, 35, 0)
	models[4].model_rotation = Vector3(50, 0, 20)
	await K.frames(10)
	var want := [6, 6, 3, 1, 2]     # líneas mínimas
	var most := [40, 60, 11, 3, 8]     # y máximas
	var n := 0
	for m in models:
		api.select([m])
		await K.frames(12)
		var b = panel.find_child("Trace3D", true, false)
		if n == 0:
			K.check("botón Contornos a vector a la vista", b != null and b.is_visible_in_tree(), str(b.text if b else ""))
		var kids: int = m.get_parent().get_child_count()
		var t := Time.get_ticks_msec()
		await click(b)
		var ms := Time.get_ticks_msec() - t
		var g = m.get_parent().get_child(mini(m.get_index() + 1, m.get_parent().get_child_count() - 1))
		var ok: bool = m.get_parent().get_child_count() == kids + 1 and sm.is_selected(g)
		K.check("%s: contornos" % m.name, ok and g.get_child_count() >= want[n], "%d trazados, %d ms" % [g.get_child_count(), ms])
		if ok:
			# la línea no puede salir a trozos (una esfera es un solo contorno)
			K.check("%s: líneas enteras" % m.name, g.get_child_count() <= most[n], "%d" % g.get_child_count())
			if n == 0:
				hm.undo()
				await K.frames(4)
				K.check("deshacer los quita", m.get_parent().get_child_count() == kids)
				hm.redo()
				await K.frames(4)
				K.check("rehacer los devuelve", m.get_parent().get_child_count() == kids + 1)
			var box: Rect2 = api.bounds(g) if api.has_method("bounds") else Rect2()
			if box.size.x > 0:
				K.check("%s: del tamaño del dibujo" % m.name, box.size.x <= m.size.x + 8 and box.size.y <= m.size.y + 8, "%s / %s" % [box.size, m.size])
			g.position += Vector2(0, 440)
			if "doc_position" in g:
				g.doc_position = DVec2.from_v2(g.position)
		n += 1
	# ── una articulación sobre su propio eje (la cabeza que dice «no») ──
	var man = models[0]
	var skel: Skeleton3D = man._current_imported_scene.find_children("*", "Skeleton3D", true, false)[0]
	var turn := func(deg: float) -> Transform3D:
		var d: Dictionary = man.mannequin.duplicate(true)
		var pose: Dictionary = d["pose"]
		pose["head"] = [0.0, deg, 0.0]
		man.set_mannequin(d)
		skel = man._current_imported_scene.find_children("*", "Skeleton3D", true, false)[0]
		for i in skel.get_bone_count():
			if skel.get_bone_name(i) == "spine.005":     # la cabeza
				return skel.get_bone_global_pose(i)
		return Transform3D()
	var a: Transform3D = turn.call(0.0)
	var b2: Transform3D = turn.call(45.0)
	var ang := rad_to_deg(a.basis.get_rotation_quaternion().angle_to(b2.basis.get_rotation_quaternion()))
	K.check("girar la cabeza 45° la gira 45°", absf(ang - 45.0) < 2.0, "%.1f°" % ang)
	turn.call(0.0)
	api.select([])
	root.get_node("GlobalEvents").emit_safe("close_tool_panels")
	await K.frames(20)
	await K.shot("1_contornos")
	await K.save_reload("contornos")
	print("RESULT: ", "OK" if K.fails == 0 else "%d FALLOS" % K.fails)
	quit()
