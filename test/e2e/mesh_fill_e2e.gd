# =============================================================================
# DEGRADADO DE MALLA: botón de la barra (clic real) → panel; clic dentro de
# la figura = crea la malla; arrastrar un punto (ratón real) curva el color;
# color del punto desde el panel; deshacer; guardar / abrir; anillo con hueco
# (recorte); rendimiento.
# =============================================================================
extends SceneTree

const MF = preload("res://script_gdscript/shapes/mesh_fill.gd")
var Tool   # se carga tras arrancar la app (depende de los autoloads)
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

func mouse(at: Vector2, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.position = at
	e.global_position = at
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	_send(e)
	await process_frame

func move(at: Vector2, held: bool) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = at
	mm.global_position = at
	mm.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	_send(mm)
	await process_frame

func click(at: Vector2) -> void:
	await move(at, false)
	await mouse(at, true)
	await mouse(at, false)
	await K.frames(4)

func px(at: Vector2) -> Color:
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image().get_pixelv(Vector2i(at))

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://mesh_fill")
	if not await K.boot("modern"):
		quit(1)
		return
	api = K.api
	Tool = load("res://script_gdscript/tools/MeshFillTool.gd")
	var ab: Node2D = await K.artboard(Vector2(900, 600), "Malla", Color.WHITE)
	await K.look_at(ab, 0.8)
	var circ = api.add_ellipse(Vector2(450, 300), Vector2(360, 360), "Círculo")
	api.set_props(circ, {"fill_color": Color("#2b6cb0"), "stroke_width": 0.0})
	api.select([circ])
	await K.frames(4)
	var tb: Node = root.find_child("ModernBottomToolbar", true, false)
	var bt: Button = tb.find_child("Tool_mesh", true, false)
	K.check("la barra tiene la herramienta de malla", bt != null)
	await click(bt.get_global_rect().get_center())
	var panel: Control = root.find_child("mesh", true, false)
	K.check("el botón abre el panel «Degradado de malla»", panel != null and panel.is_visible_in_tree())
	K.check("y activa la herramienta de malla", K.canvas.current_tool.get_script() == Tool)
	K.check("conserva la figura que estaba seleccionada", Tool.target(self) == circ)
	var vp: Transform2D = K.canvas.get_viewport().get_canvas_transform()
	var center: Vector2 = vp * circ.global_position
	await click(center)
	K.check("clic dentro de la figura crea la malla (3×3)", MF.has(circ) and int(MF.of(circ)["cols"]) == 3)
	for i in 6:
		await process_frame
	# dentro de las celdas (no sobre la rejilla ni los puntos de la herramienta)
	var c_mid := await px(center + Vector2(25, 25) * vp.get_scale().y)
	var c_edge := await px(center + Vector2(25, 140) * vp.get_scale().y)
	K.check("se ve el degradado (centro más claro que el borde)", c_mid.get_luminance() > c_edge.get_luminance() + 0.08, "%s / %s" % [c_mid, c_edge])
	await K.shot("malla_creada")
	# elegir y arrastrar el punto central (índice 4)
	var p4: Vector2 = vp * circ.to_global(MF.of(circ)["pts"][4])
	await move(p4, false)
	await mouse(p4, true)
	for k in 10:
		await move(p4 + Vector2(-8, -6) * (k + 1), true)
	await mouse(p4 + Vector2(-80, -60), false)
	await K.frames(4)
	var moved: Vector2 = vp * circ.to_global(MF.of(circ)["pts"][4])
	K.check("arrastrar un punto lo mueve (y el color se curva)", moved.distance_to(p4 + Vector2(-80, -60)) < 6.0 and Tool.selected == 4, str(moved))
	# color del punto elegido desde el panel
	panel.sync()
	await K.frames(2)
	panel._cp_before = MF.of(circ)["colors"][4]
	panel._on_point_color_live(Color("#f6e05e"))
	panel._on_point_color_done()
	for i in 6:
		await process_frame
	var c_hot := await px(moved)
	K.check("el color del punto elegido se ve en ese lugar (amarillo)", c_hot.r > 0.75 and c_hot.g > 0.7 and c_hot.b < 0.6, str(c_hot))
	await K.shot("malla_editada")
	api.undo()
	await K.frames(3)
	K.check("Ctrl+Z deshace el color", not (MF.of(circ)["colors"][4] as Color).is_equal_approx(Color("#f6e05e")))
	api.undo()
	await K.frames(3)
	K.check("otro Ctrl+Z devuelve el punto", (vp * circ.to_global(MF.of(circ)["pts"][4])).distance_to(p4) < 2.0)
	# el color de RELLENO del inspector colorea el punto elegido (como Illustrator)
	Tool.selected = 0
	var ic = root.get_node("InspectorCore")
	var fill0: Color = circ.fill_color
	ic.apply("fill_color", Color("#38a169"))
	await K.frames(3)
	K.check("relleno del inspector → color del punto elegido", (MF.of(circ)["colors"][0] as Color).is_equal_approx(Color("#38a169")) and circ.fill_color.is_equal_approx(fill0))
	K.check("la muestra del inspector enseña el color del punto", (ic._read(circ, "fill_color") as Color).is_equal_approx(Color("#38a169")))
	api.undo()
	await K.frames(3)
	K.check("Ctrl+Z devuelve el color del punto", not (MF.of(circ)["colors"][0] as Color).is_equal_approx(Color("#38a169")))
	# doble clic real en un punto: se abre su selector de color
	var p2: Vector2 = vp * circ.to_global(MF.of(circ)["pts"][2])
	await move(p2, false)
	await mouse(p2, true)
	await mouse(p2, false)
	var dc := InputEventMouseButton.new()
	dc.button_index = MOUSE_BUTTON_LEFT
	dc.pressed = true
	dc.double_click = true
	dc.position = p2
	dc.global_position = p2
	dc.button_mask = MOUSE_BUTTON_MASK_LEFT
	_send(dc)
	await process_frame
	await mouse(p2, false)
	await K.frames(6)
	var pop: Window = (panel.find_child("PointColor", true, false) as ColorPickerButton).get_popup()
	K.check("doble clic en un punto abre su selector de color", Tool.selected == 2 and pop.visible)
	await K.shot("doble_clic_color")
	pop.hide()
	await K.frames(2)
	# rejilla 5×5 desde el panel (conserva colores)
	panel._set_grid("cols", 5)
	panel._set_grid("rows", 5)
	K.check("5×5 desde el panel", int(MF.of(circ)["cols"]) == 5 and int(MF.of(circ)["rows"]) == 5)
	# guardar / abrir
	var path := OS.get_cache_dir().path_join("vectopen_mesh.vtp")
	var dr = root.get_node("DataRepository")
	var saved: String = dr.save_project(path)
	K.check("se guarda y se abre", saved != "" and dr.load_project(saved))
	await K.frames(10)
	var found := false
	for a in K.canvas.get_node("ArtboardsContainer").get_children():
		if a.has_method("wake_now"):
			a.wake_now()
		for n in a.find_children("*", "", true, false):
			if MF.has(n) and int(MF.of(n)["cols"]) == 5:
				found = true
	K.check("al abrir sigue la malla 5×5", found)
	DirAccess.remove_absolute(path)
	# anillo con hueco: el hueco queda sin color
	var ab2: Node2D = await K.artboard(Vector2(800, 600), "Anillo", Color.WHITE)
	await K.look_at(ab2, 0.8)
	var ring = api.add_ellipse(Vector2(400, 300), Vector2(360, 360), "Anillo")
	api.set_props(ring, {"fill_color": Color("#e53e3e"), "stroke_width": 0.0, "shape_mode": "donut", "inner_radius_ratio": 0.5})
	api.select([ring])
	await K.frames(3)
	Tool.create_on(ring, self)
	K.canvas.switch_tool("move")   # sin la rejilla encima para medir
	for i in 6:
		await process_frame
	var vp2: Transform2D = K.canvas.get_viewport().get_canvas_transform()
	var hole := await px(vp2 * ring.global_position)
	var band := await px(vp2 * ring.to_global(Vector2(135, 30)))
	var band_out := await px(vp2 * ring.to_global(Vector2(172, 30)))
	K.check("anillo: el hueco sigue vacío y la banda con color", hole.get_luminance() > 0.95 and band.r > 0.6 and band.g < 0.7, "%s / %s" % [hole, band])
	K.check("anillo: la malla se ve (más claro hacia dentro que en el borde)", band.get_luminance() > band_out.get_luminance() + 0.03, "%s / %s" % [band, band_out])
	await K.shot("anillo")
	# rendimiento: malla 8×8 sobre una estrella de 60 puntas
	var st = api.add_star(Vector2(400, 300), 250, 60, 0.7, "Estrella")
	var t0 := Time.get_ticks_usec()
	var big: Dictionary = MF.make(Tool.fill_bounds(st), Color("#38a169"), 8, 8, "corners")
	var pts: PackedVector2Array = VectorPath.closed_points(st.curve) if st is VectorPath else st.get_effect_points()
	var mesh: Dictionary = MF.build(big, [pts])
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	print("BENCH malla_8x8_estrella60_ms=%.1f tris=%d" % [ms, (mesh["indices"] as PackedInt32Array).size() / 3])
	K.check("malla 8×8 recortada a una estrella de 60 puntas < 60 ms", ms < 60.0, "%.1f ms" % ms)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
