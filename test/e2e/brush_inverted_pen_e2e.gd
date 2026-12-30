extends SceneTree
# regresión: un movimiento suelto con «lápiz invertido» (goma) llegaba a medio
# trazo, el pincel pasaba a goma y BORRABA la línea que se estaba dibujando.
# Fuera de un trazo, dar la vuelta al lápiz sigue borrando.
var K

func _init() -> void:
	_run.call_deferred()
	create_timer(90.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://brush_inverted")
	if not await K.boot("modern"):
		quit(1); return
	var ab: Node2D = await K.artboard(Vector2(900, 600), "P", Color.WHITE)
	await K.look_at(ab)
	K.api.select([])
	K.canvas.switch_tool("brush")
	await K.frames(8)
	var at := func(p: Vector2) -> Vector2: return K.canvas.get_viewport().get_canvas_transform() * ab.to_global(p)
	await _button(at.call(Vector2(200, 200)), true)
	for i in range(1, 30):
		await _move(at.call(Vector2(200 + i * 8, 200 + sin(i * 0.3) * 40.0)), true, 1.0, false)
		if i % 7 == 0:
			await _move(at.call(Vector2(200 + i * 8, 200 + sin(i * 0.3) * 40.0)), true, 0.0, true)
	await _button(at.call(Vector2(440, 200)), false)
	await K.frames(8)
	var line := _drawn(ab)
	K.check("el trazo sobrevive a los avisos de lápiz invertido", line != null)
	K.check("…entero, de punta a punta", line != null and _width_of(line) > 200.0, "%.0f px" % (_width_of(line) if line else 0.0))
	# con el lápiz dado la vuelta de verdad (antes de tocar) sí borra
	await _move(at.call(Vector2(180, 200)), false, 0.0, true)
	await K.frames(2)
	await _button(at.call(Vector2(200, 200)), true)
	for i in range(1, 12):
		await _move(at.call(Vector2(200 + i * 8, 200 + sin(i * 0.3) * 40.0)), true, 1.0, true)
	await _button(at.call(Vector2(290, 200)), false)
	await K.frames(6)
	K.check("lápiz dado la vuelta antes de tocar: borra", _drawn(ab) == null)
	# y al volver a la punta, dibuja otra vez
	await _move(at.call(Vector2(300, 400)), false, 0.0, false)
	await _button(at.call(Vector2(300, 400)), true)
	for i in range(1, 12):
		await _move(at.call(Vector2(300 + i * 8, 400)), true, 1.0, false)
	await _button(at.call(Vector2(390, 400)), false)
	await K.frames(6)
	K.check("de nuevo con la punta: dibuja", _drawn(ab) != null)
	print("RESULT: OK" if K.fails == 0 else "RESULT: %d FAIL" % K.fails)
	quit(1 if K.fails else 0)

func _drawn(ab: Node) -> Line2D:
	for n in ab.find_children("*", "Line2D", true, false):
		if String(n.name).begins_with("Dibujo") and not n.is_queued_for_deletion():
			return n
	return null

func _width_of(l: Line2D) -> float:
	var r := Rect2(l.points[0], Vector2.ZERO)
	for p in l.points:
		r = r.expand(p)
	return r.size.x

func _button(p: Vector2, down: bool) -> void:
	var b := InputEventMouseButton.new()
	b.position = p
	b.global_position = p
	b.button_index = MOUSE_BUTTON_LEFT
	b.pressed = down
	b.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	Input.parse_input_event(b)
	Input.flush_buffered_events()
	await process_frame

func _move(p: Vector2, down: bool, pressure: float, inverted: bool) -> void:
	var m := InputEventMouseMotion.new()
	m.position = p
	m.global_position = p
	m.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	m.pressure = pressure
	m.pen_inverted = inverted
	Input.parse_input_event(m)
	Input.flush_buffered_events()
	await process_frame
