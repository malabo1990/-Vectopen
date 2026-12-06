# =============================================================================
# LUZ DEL 3D: gizmo del sol en el lienzo (arrastrar = mover la luz, deshacer),
# suavidad de la sombra, color y luz ambiente desde el panel, guardar / abrir.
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
func _btn(at: Vector2, down: bool, dbl := false) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.double_click = dbl
	e.position = at
	e.global_position = at
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	_send(e)
	await process_frame
func _move(at: Vector2, held: bool) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = at
	mm.global_position = at
	mm.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	_send(mm)
	await process_frame
func drag(a: Vector2, b: Vector2) -> void:
	await _move(a, false)
	await _btn(a, true)
	for i in 14:
		await _move(a.lerp(b, float(i + 1) / 14.0), true)
	await _btn(b, false)
	await K.frames(4)
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://model3d_light")
	if not await K.boot("modern"):
		quit(1); return
	var api = K.api
	var ab: Node2D = await K.artboard(Vector2(900, 600), "L", Color(0.96, 0.96, 0.97))
	var m = api.add_primitive("cube", Vector2(450, 300), 420.0)
	m.ground_shadow = true
	await K.look_at(ab, 1.0)
	K.canvas.camera.position = m.global_position
	for i in 20: await process_frame
	var c: Vector2 = m.get_global_transform_with_canvas() * Vector2.ZERO
	await _btn(c, true); await _btn(c, false)
	await _btn(c, true, true); await _btn(c, false)
	await K.frames(6)
	K.check("doble clic → modo 3D", m.is_3d_editing)
	var sun: Vector2 = m._sun_local()[0]
	K.check("se ve el sol del gizmo de luz", m.light_hit(sun))
	await K.shot("gizmo_luz")
	var r0: Vector3 = m.light_rotation
	var to: Vector2 = Vector2(-sun.x, sun.y) * 0.9
	await drag(m.get_global_transform_with_canvas() * sun, m.get_global_transform_with_canvas() * to)
	K.check("arrastrar el sol mueve la luz", not m.light_rotation.is_equal_approx(r0), "%s → %s" % [r0, m.light_rotation])
	K.check("…y el sol queda donde se suelta", (m._sun_local()[0] as Vector2).distance_to(to) < 12.0, str((m._sun_local()[0] as Vector2).distance_to(to)))
	K.check("arrastrar el sol NO orbita la cámara", is_equal_approx(m.view_yaw, 0.0) and is_equal_approx(m.view_pitch, 0.0))
	for i in 20: await process_frame
	await K.shot("luz_movida")
	api.undo()
	await K.frames(4)
	K.check("Ctrl+Z devuelve la luz", m.light_rotation.is_equal_approx(r0))
	api.redo()
	await K.frames(4)
	# panel: suavidad, color, ambiente
	var tb: Node = root.find_child("ModernBottomToolbar", true, false)
	(tb.find_child("Tool_model3d", true, false) as Button).pressed.emit()
	await K.frames(6)
	var panel: Control = root.find_child("model3d", true, false)
	panel.sync()
	await K.frames(3)
	K.check("el panel tiene Color, Luz ambiente, Inclinación, Dirección y Suavidad", panel.find_child("LightColor", true, false) != null and panel._nums.has("shadow_softness") and panel._nums.has("ambient_energy") and panel._nums.has("light_rotation_x"))
	panel._put("shadow_softness", 90.0)
	await K.frames(3)
	K.check("suavidad 90 % → sombra difusa (penumbra)", m._light.shadow_blur > 3.5 and m._light.directional_shadow_max_distance > (m.camera_distance + 5.0) * 5.0)
	api.undo()
	await K.frames(3)
	K.check("Ctrl+Z la suavidad", is_equal_approx(m.shadow_softness, 30.0))
	api.redo()
	panel._put("light_color", Color(1.0, 0.6, 0.3))
	panel._put("ambient_energy", 0.4)
	await K.frames(3)
	K.check("color de la luz", m.light_color.is_equal_approx(Color(1.0, 0.6, 0.3)))
	for i in 25: await process_frame
	await K.shot("suave_color")
	var lr: Vector3 = m.light_rotation
	var path := OS.get_cache_dir().path_join("vectopen_light.vtp")
	var dr = root.get_node("DataRepository")
	var saved: String = dr.save_project(path)
	K.check("guardar y abrir", saved != "" and dr.load_project(saved))
	await K.frames(10)
	var m2 = null
	for a in K.canvas.get_node("ArtboardsContainer").get_children():
		if a.has_method("wake_now"):
			a.wake_now()
		for n in a.find_children("*", "", true, false):
			if n.has_method("is_primitive") and n.is_primitive():
				m2 = n
	K.check("al abrir: suavidad, color y dirección de la luz", m2 != null and is_equal_approx(m2.shadow_softness, 90.0) and m2.light_color.is_equal_approx(Color(1.0, 0.6, 0.3)) and m2.light_rotation.is_equal_approx(lr))
	DirAccess.remove_absolute(path)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
