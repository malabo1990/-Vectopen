# =============================================================================
# ÓRBITA 3D COMO BLENDER: sin tope vertical (se pasa por encima del modelo y
# sigue), sin PARPADEO al soltar (nunca se dibuja la imagen vieja) y la
# sombra proyectada siempre detrás del modelo, de cara a la cámara.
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
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://model3d_orbit")
	if not await K.boot("modern"):
		quit(1); return
	var api = K.api
	var ab: Node2D = await K.artboard(Vector2(900, 600), "O", Color(0.96, 0.96, 0.97))
	var m = api.add_primitive("cube", Vector2(450, 300), 360.0)
	m.ground_shadow = true
	await K.look_at(ab, 1.0)
	K.canvas.camera.position = m.global_position
	for i in 30: await process_frame
	var c: Vector2 = m.get_global_transform_with_canvas() * Vector2.ZERO
	await _btn(c, true); await _btn(c, false)
	await _btn(c, true, true); await _btn(c, false)
	await K.frames(6)
	K.check("doble clic → modo 3D", m.is_3d_editing)
	# fondo para el arrastre: un punto del recuadro lejos del sol y de los ejes
	var p0: Vector2 = m.get_global_transform_with_canvas() * Vector2(0, m.size.y * 0.3)
	var pitch0: float = m.view_pitch
	# arrastrar hacia abajo mucho: la inclinación pasa de 90° y sigue
	var old_tex = m._cached_render_texture
	var stale := 0
	await _move(p0, false)
	await _btn(p0, true)
	for i in 50:
		await _move(p0 + Vector2(0, -8.0 * (i + 1)), true)
	await _btn(p0 + Vector2(0, -400), false)
	var passed: bool = absf(m.view_pitch - pitch0) > 120.0 or absf(wrapf(m.view_pitch, -180, 180)) > 95.0
	K.check("órbita sin tope: pasa por encima del modelo (> 90°)", passed, "%.0f° → %.0f°" % [pitch0, m.view_pitch])
	# al soltar: hasta que llegue la copia nueva se dibuja la imagen viva
	for i in 20:
		if not m._is_live() and m._cached_render_texture == old_tex:
			stale += 1
		await process_frame
	K.check("al soltar no se dibuja la imagen vieja (sin parpadeo)", stale == 0, "%d fotogramas con la copia vieja" % stale)
	K.check("el suavizado no se apaga al girar", m._viewport.msaa_3d == Viewport.MSAA_4X)
	await K.shot("boca_abajo")
	# la sombra: el fondo mira a la cámara y está detrás del modelo
	var cb: Basis = m._camera.transform.basis
	var g: Transform3D = m._ground.transform
	K.check("sombra: el fondo mira a la cámara", g.basis.z.dot(cb.z) > 0.99)
	K.check("sombra: el fondo queda detrás del modelo", (g.origin - m.view_target).dot(cb.z) < -0.1)
	# una vista normal con sombra
	m.view_pitch = 25.0
	m.view_yaw = 35.0
	for i in 30: await process_frame
	await K.shot("con_sombra")
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
