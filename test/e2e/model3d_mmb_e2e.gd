# =============================================================================
# CLIC MEDIO / RUEDA sobre un modelo 3D: sin seleccionar → mueven / acercan el
# LIENZO (no lo hacen orbitar); seleccionado → orbita y zoom de su cámara.
# =============================================================================
extends SceneTree
var K
func _init() -> void:
	_run.call_deferred()
	create_timer(120.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _send(ev: InputEvent) -> void:
	if ev is InputEventMouse:
		Input.warp_mouse((ev as InputEventMouse).position)
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func _btn(at: Vector2, idx: int, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = idx
	e.pressed = down
	e.position = at
	e.global_position = at
	e.button_mask = (MOUSE_BUTTON_MASK_MIDDLE if idx == MOUSE_BUTTON_MIDDLE else 0) if down else 0
	_send(e)
	await process_frame

func mdrag(a: Vector2, b: Vector2) -> void:
	await _btn(a, MOUSE_BUTTON_MIDDLE, true)
	for i in 12:
		var mm := InputEventMouseMotion.new()
		mm.position = a.lerp(b, float(i + 1) / 12.0)
		mm.global_position = mm.position
		mm.relative = (b - a) / 12.0
		mm.button_mask = MOUSE_BUTTON_MASK_MIDDLE
		_send(mm)
		await process_frame
	await _btn(b, MOUSE_BUTTON_MIDDLE, false)
	await K.frames(4)

func wheel(at: Vector2) -> void:
	await _btn(at, MOUSE_BUTTON_WHEEL_UP, true)
	await _btn(at, MOUSE_BUTTON_WHEEL_UP, false)
	await K.frames(4)

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://model3d_mmb")
	if not await K.boot("modern"):
		quit(1); return
	var api = K.api
	var ab: Node2D = await K.artboard(Vector2(900, 600), "M", Color.WHITE)
	var m = api.add_mannequin(Vector2(450, 300), "stand", 450.0)
	await K.look_at(ab, 1.0)
	api.select([])
	await K.frames(10)
	var cam: Camera2D = K.canvas.camera
	var at: Vector2 = m.get_global_transform_with_canvas() * Vector2.ZERO
	var yaw0: float = m.view_yaw
	var cpos: Vector2 = cam.position
	await mdrag(at, at + Vector2(120, 40))
	K.check("sin seleccionar: el clic medio NO orbita el 3D", is_equal_approx(m.view_yaw, yaw0), "yaw %.1f" % m.view_yaw)
	K.check("…y mueve el lienzo", cam.position.distance_to(cpos) > 20.0, str(cam.position - cpos))
	var dist0: float = m.camera_distance
	var z0: float = cam.zoom.x
	at = m.get_global_transform_with_canvas() * Vector2.ZERO
	await wheel(at)
	K.check("sin seleccionar: la rueda no acerca la cámara 3D", is_equal_approx(m.camera_distance, dist0))
	K.check("…y hace zoom del lienzo", not is_equal_approx(cam.zoom.x, z0), "%.3f → %.3f" % [z0, cam.zoom.x])
	api.select([m])
	await K.frames(6)
	at = m.get_global_transform_with_canvas() * Vector2.ZERO
	cpos = cam.position
	await mdrag(at, at + Vector2(120, 0))
	K.check("seleccionado: el clic medio orbita el 3D", not is_equal_approx(m.view_yaw, yaw0), "yaw %.1f" % m.view_yaw)
	K.check("…sin mover el lienzo", cam.position.distance_to(cpos) < 2.0)
	dist0 = m.camera_distance
	await wheel(at)
	K.check("seleccionado: la rueda acerca la cámara 3D", not is_equal_approx(m.camera_distance, dist0))
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
