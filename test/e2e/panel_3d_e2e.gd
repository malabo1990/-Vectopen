# =============================================================================
# PANEL 3D (botón del cubo): abrirlo con clic real, Extruir lo seleccionado,
# cambiar parámetros, Revolución, «Editar forma» NO DESTRUCTIVO (mover un
# nodo y cambiar el color del dibujo → el 3D cambia), terminar, «Volver a
# 2D», guardar / abrir con el dibujo dentro, y en Smart el botón también.
# =============================================================================
extends SceneTree

var K
var api

func _init() -> void:
	_run.call_deferred()
	create_timer(500.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _send(ev: InputEvent) -> void:
	if ev is InputEventMouse:
		Input.warp_mouse((ev as InputEventMouse).position)
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func click(at: Vector2) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = at
	mm.global_position = at
	_send(mm)
	await process_frame
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = at
		e.global_position = at
		e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
		_send(e)
		await process_frame
	await K.frames(6)

func btn(panel: Node, name: String) -> Button:
	return panel.find_child(name, true, false) as Button

## Lleva el control a la vista (el panel va dentro del inspector, que se
## desplaza: con la ventana de prueba, los botones de abajo quedaban fuera
## y el clic real caía en otro sitio).
func reveal(c: Control) -> void:
	var p: Node = c.get_parent()
	while p:      # todos: la barra propia del panel y la del inspector
		if p is ScrollContainer:
			(p as ScrollContainer).ensure_control_visible(c)
		p = p.get_parent()
	await K.frames(3)

func press(b: Button) -> void:
	if b and b.is_visible_in_tree():
		await reveal(b)
		await click(b.get_global_rect().get_center())
	elif b:
		b.pressed.emit()
		await K.frames(6)

func model_in(ab: Node) -> Node:
	for n in ab.find_children("*", "", true, false):
		if n.has_method("is_extruded") and n.is_extruded() and n.is_inside_tree():
			return n
	return null

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://panel_3d")
	if not await K.boot("modern"):
		quit(1)
		return
	api = K.api
	var ab: Node2D = await K.artboard(Vector2(900, 600), "Panel 3D", Color(0.96, 0.96, 0.97))
	await K.look_at(ab, 0.8)
	var star = api.add_star(Vector2(450, 300), 150, 5, 0.5, "Estrella")
	api.set_props(star, {"fill_color": Color("#3182ce"), "stroke_width": 0.0})
	api.select([star])
	await K.frames(4)
	# 1) botón del cubo de la barra (clic real)
	var tb: Node = root.find_child("ModernBottomToolbar", true, false)
	var cube: Button = tb.find_child("Tool_model3d", true, false) as Button
	K.check("la barra tiene el botón 3D", cube != null)
	if cube:
		await click(cube.get_global_rect().get_center())
	for i in 10:
		await process_frame
	var panel: Control = root.find_child("model3d", true, false)
	K.check("el botón 3D abre el panel 3D", panel != null and panel.is_visible_in_tree())
	await K.shot("panel_vacio")
	# 2) Extruir
	await press(btn(panel, "ConvertExtrude"))
	var m = model_in(ab)
	K.check("«Extruir» convierte la estrella en 3D", m != null)
	if m == null:
		print("RESULT: FAIL")
		quit(1)
		return
	K.check("NO destructivo: la estrella sigue dentro del modelo (oculta)", star.get_parent() == m and not star.visible and m.source_2d() == star)
	for i in 20:
		await process_frame
	panel.sync()
	await K.frames(4)
	K.check("el panel muestra los parámetros del modelo", (panel.find_child("Body", true, false) as Control).visible)
	await K.shot("panel_modelo")
	# 3) parámetros: material metal, bisel plano, sombra en el suelo
	await press(btn(panel, "extrude_material_metal"))
	await press(btn(panel, "bevel_shape_flat"))
	var gs: CheckButton = panel.find_child("GroundShadow", true, false)
	await reveal(gs)
	await click(gs.get_global_rect().get_center())
	K.check("material, bisel y sombra cambian", m.extrude_material == "metal" and m.bevel_shape == "flat" and m.ground_shadow, "%s %s %s" % [m.extrude_material, m.bevel_shape, m.ground_shadow])
	for i in 20:
		await process_frame
	await K.shot("metal_sombra")
	api.undo()
	await K.frames(4)
	K.check("Ctrl+Z deshace la sombra", not m.ground_shadow)
	# rendimiento: 30 cambios seguidos de profundidad (como arrastrar el número)
	root.get_node("PerformanceManager").set_idle_render(false)
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	for i in 30:
		await process_frame
	# la copia que pide el propio Ctrl+Z (150–300 ms después) no es del arrastre
	await create_timer(0.8).timeout
	var c0: int = m.capture_count
	var t0 := Time.get_ticks_usec()
	for i in 30:
		panel._preview("extrude_depth", 20.0 + i * 2.0)
		await process_frame
	var ms := (Time.get_ticks_usec() - t0) / 1000.0 / 30.0
	var caps: int = m.capture_count - c0
	panel._put("extrude_depth", 80.0)
	for i in 30:
		await process_frame
	await create_timer(0.5).timeout
	print("BENCH arrastre_ms_fotograma=%.2f copias=%d copias_al_parar=%d" % [ms, caps, m.capture_count - c0 - caps])
	K.check("arrastrar: sin copias a la CPU mientras dura (sin parpadeo)", caps == 0, str(caps))
	K.check("arrastrar: < 8 ms por fotograma (rehacer malla + 3D en vivo)", ms < 8.0, "%.2f ms" % ms)
	K.check("al soltar: una copia final", m.capture_count - c0 - caps >= 1)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
	# 4) Editar forma: mover un nodo y cambiar color
	await press(btn(panel, "EditShape"))
	K.check("«Editar forma»: el dibujo se ve encima y el modelo de frente", m.editing_source and star.visible and m.model_rotation == Vector3.ZERO)
	var area0 := 0.0
	for pc in m.extrude_pieces:
		area0 += absf(load("res://script_gdscript/shapes/extrude3d.gd")._area(pc["rings"][0]))
	star.inner_radius_ratio = 0.8
	star.fill_color = Color("#e53e3e")
	for i in 10:
		await process_frame
	var area1 := 0.0
	for pc in m.extrude_pieces:
		area1 += absf(load("res://script_gdscript/shapes/extrude3d.gd")._area(pc["rings"][0]))
	K.check("cambiar el dibujo rehace el 3D en vivo (forma)", area1 > area0 * 1.2, "%.0f → %.0f" % [area0, area1])
	K.check("… y el color", (m.extrude_pieces[0]["color"] as Color).is_equal_approx(Color("#e53e3e")))
	for i in 20:
		await process_frame
	await K.shot("editando")
	panel.sync()
	await K.frames(2)
	await press(btn(panel, "EditShape"))
	K.check("terminar: vuelve la vista girada y el dibujo se oculta", not m.editing_source and not star.visible and m.model_rotation != Vector3.ZERO)
	# 5) Revolución
	api.select([m])
	await K.frames(4)
	panel.sync()
	await press(btn(panel, "mode3d_revolve"))
	K.check("«Revolución» cambia el tipo", m.mode3d == "revolve")
	for i in 20:
		await process_frame
	await K.shot("revolucion")
	await press(btn(panel, "mode3d_extrude"))
	# 6) guardar / abrir: el dibujo sigue dentro y editable
	var path := OS.get_cache_dir().path_join("vectopen_panel3d.vtp")
	var dr = root.get_node("DataRepository")
	var saved: String = dr.save_project(path)
	K.check("se guarda y se abre", saved != "" and dr.load_project(saved))
	await K.frames(12)
	var m2 = null
	for a in K.canvas.get_node("ArtboardsContainer").get_children():
		if a.has_method("wake_now"):
			a.wake_now()
		for n in a.find_children("*", "", true, false):
			if n.has_method("is_extruded") and n.is_extruded():
				m2 = n
	K.check("al abrir: el modelo conserva su dibujo 2D de origen", m2 != null and m2.source_2d() != null and m2.source_2d().fill_color.is_equal_approx(Color("#e53e3e")), str(m2.source_name if m2 else "-"))
	DirAccess.remove_absolute(path)
	# 7) Volver a 2D
	if m2:
		api.select([m2])
		await K.frames(4)
		var src2 = m2.source_2d()
		var rel = api.release_3d(m2)
		K.check("«Volver a 2D» devuelve la estrella editable", rel == src2 and rel.visible and not m2.is_inside_tree())
		api.undo()
		await K.frames(4)
		K.check("Ctrl+Z vuelve al 3D", m2.is_inside_tree() and src2.get_parent() == m2)
	# 8) Smart: el botón del cubo abre el panel
	if await K.boot("smart"):
		var b3: Button = root.find_child("button_tool3d", true, false)
		if b3:
			await click(b3.get_global_rect().get_center())
		var p3: Control = root.find_child("model3d", true, false)
		K.check("Smart: el cubo abre el panel 3D", p3 != null and p3.is_visible_in_tree())
		await K.shot("smart_panel")
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
