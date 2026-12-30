# =============================================================================
# MANIQUÍ 3D: desde el panel 3D (clic real) se añade; poses, articulación,
# complexión, deshacer, guardar / abrir y rendimiento al girar una
# articulación.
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

func press(panel: Node, name: String) -> void:
	var b: Button = panel.find_child(name, true, false)
	if b and b.is_visible_in_tree():
		await click(b.get_global_rect().get_center())
	elif b:
		b.pressed.emit()
		await K.frames(6)

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://mannequin")
	if not await K.boot("modern"):
		quit(1)
		return
	api = K.api
	var ab: Node2D = await K.artboard(Vector2(900, 700), "Maniquí", Color(0.96, 0.96, 0.97))
	await K.look_at(ab, 0.8)
	api.select([])
	var tb: Node = root.find_child("ModernBottomToolbar", true, false)
	await click((tb.find_child("Tool_model3d", true, false) as Button).get_global_rect().get_center())
	var panel: Control = root.find_child("model3d", true, false)
	await press(panel, "AddMannequin")
	var m = null
	for n in ab.find_children("*", "", true, false):
		if n.has_method("is_mannequin") and n.is_mannequin():
			m = n
	K.check("«Maniquí 3D» añade la figura", m != null)
	if m == null:
		print("RESULT: 1 FAIL")
		quit(1)
		return
	for i in 25:
		await process_frame
	panel.sync()
	await K.frames(3)
	K.check("el panel muestra Pose y Articulación", (panel.find_child("Card_Pose", true, false) as Control).visible and (panel.find_child("Card_Articulación", true, false) as Control).visible)
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var vp: Transform2D = K.canvas.get_viewport().get_canvas_transform()
	var r := Rect2i(Rect2(vp * (m.global_position - m.size * 0.5), m.size * vp.get_scale().x))
	var fig := 0
	for y in range(r.position.y, r.end.y, 3):
		for x in range(r.position.x, r.end.x, 3):
			var c := img.get_pixel(x, y)
			if absf(c.r - 0.96) + absf(c.g - 0.96) + absf(c.b - 0.97) > 0.08:
				fig += 1
	K.check("se ve la figura (cuerpo entero en el recuadro)", fig > 400, str(fig))
	K.check("por defecto, la PERSONA (person3d.gd, con esqueleto)", load("res://script_gdscript/shapes/person3d.gd").is_person(m.mannequin) and not m._current_imported_scene.find_children("*", "Skeleton3D", true, false).is_empty())
	await K.shot("de_pie")
	await press(panel, "Pose_walk")
	K.check("pose «Caminar»", is_equal_approx(m.mannequin["pose"]["hip_l"][0], -25.0))
	for i in 15:
		await process_frame
	await K.shot("caminar")
	await press(panel, "Pose_sit")
	for i in 15:
		await process_frame
	await K.shot("sentado")
	api.undo()
	await K.frames(4)
	K.check("Ctrl+Z vuelve a «Caminar»", is_equal_approx(m.mannequin["pose"]["hip_l"][0], -25.0))
	# articulación: codo derecho
	var oj: OptionButton = panel.find_child("Joint", true, false)
	for i in oj.item_count:
		if String(oj.get_item_metadata(i)) == "elbow_r":
			oj.select(i)
	panel.sync()
	panel._joint_nums["X"].set_value_silent(-110.0)
	panel._joint_change(true)   # lo que hace el campo al escribir / soltar
	await K.frames(4)
	K.check("girar una articulación (codo der. -110°)", is_equal_approx(m.mannequin["pose"]["elbow_r"][0], -110.0))
	var skel: Skeleton3D = m._current_imported_scene.find_children("*", "Skeleton3D", true, false)[0]
	var fa := skel.get_bone_global_pose(skel.find_bone("forearm.R")).basis.y
	var ua := skel.get_bone_global_pose(skel.find_bone("upper_arm.R")).basis.y
	K.check("humano: el antebrazo se dobla respecto al brazo", rad_to_deg(fa.angle_to(ua)) > 60.0, "%.0f°" % rad_to_deg(fa.angle_to(ua)))
	await K.shot("humano_codo")
	# figura articulada
	await press(panel, "Style_wood")
	var fig_node: Node3D = m._current_imported_scene.find_child("elbow_r", true, false)
	K.check("«Articulado»: maniquí de piezas con la misma pose", String(m.mannequin["style"]) == "wood" and fig_node != null and is_equal_approx(fig_node.rotation_degrees.x, -110.0))
	for i in 10:
		await process_frame
	await K.shot("articulado")
	await create_timer(1.0).timeout
	await K.shot("articulado_1s")
	await press(panel, "Style_figure")
	# rendimiento: girar una articulación
	root.get_node("PerformanceManager").set_idle_render(false)
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var t0 := Time.get_ticks_usec()
	for i in 30:
		m.set_joint("shoulder_l", Vector3(i * 3.0, 0, 20))
		await process_frame
	var ms := (Time.get_ticks_usec() - t0) / 1000.0 / 30.0
	print("BENCH articulacion_ms_fotograma=%.2f" % ms)
	K.check("girar una articulación: < 8 ms por fotograma", ms < 8.0, "%.2f ms" % ms)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
	# complexión
	panel._man_prop("build", 1.4, true)
	K.check("complexión 1,4", is_equal_approx(float(m.mannequin["build"]), 1.4))
	for i in 15:
		await process_frame
	await K.shot("complexion")
	# guardar / abrir
	var path := OS.get_cache_dir().path_join("vectopen_mannequin.vtp")
	var dr = root.get_node("DataRepository")
	var saved: String = dr.save_project(path)
	K.check("se guarda y se abre", saved != "" and dr.load_project(saved))
	await K.frames(10)
	var m2 = null
	for a in K.canvas.get_node("ArtboardsContainer").get_children():
		if a.has_method("wake_now"):
			a.wake_now()
		for n in a.find_children("*", "", true, false):
			if n.has_method("is_mannequin") and n.is_mannequin():
				m2 = n
	K.check("al abrir: el maniquí con su pose y complexión", m2 != null and is_equal_approx(m2.mannequin["pose"]["elbow_r"][0], -110.0) and is_equal_approx(float(m2.mannequin["build"]), 1.4))
	DirAccess.remove_absolute(path)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
