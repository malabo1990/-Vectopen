## Rendimiento al TRANSFORMAR arrastrando (Modern y Pro), con un rectángulo
## seleccionado y 200 figuras de fondo: escalar con el asa de la esquina y
## arrastrar el campo W del panel Transformar. Mide ms del manejador y del
## fotograma (sin vsync). Umbral: fotograma medio < 16 ms.
extends SceneTree
var K
var api
var fails := 0
func _init() -> void:
	_run.call_deferred()
	create_timer(260.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))
func _send(ev: InputEvent) -> float:
	var t := Time.get_ticks_usec()
	if ev is InputEventMouse:
		Input.warp_mouse((ev as InputEventMouse).position)
	Input.parse_input_event(ev)
	Input.flush_buffered_events()
	return (Time.get_ticks_usec() - t) / 1000.0
func btn(at: Vector2, down: bool) -> void:
	var b := InputEventMouseButton.new()
	b.position = at
	b.global_position = at
	b.button_index = MOUSE_BUTTON_LEFT
	b.pressed = down
	b.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	_send(b)
func drag(label: String, from: Vector2, delta: Vector2, steps: int) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = from
	mm.global_position = from
	_send(mm)
	await K.frames(2)
	btn(from, true)
	await K.frames(2)
	var pm := root.get_node_or_null("PerformanceManager")
	if pm and pm.has_method("set_idle_render"):
		pm.set_idle_render(false)
	if pm and "low_latency_drag" in pm:
		pm.low_latency_drag = false
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var e_sum := 0.0
	var e_max := 0.0
	var f_sum := 0.0
	var f_max := 0.0
	for i in range(1, steps + 1):
		var m := InputEventMouseMotion.new()
		m.position = from + delta * (float(i) / steps)
		m.global_position = m.position
		m.relative = delta / steps
		m.button_mask = MOUSE_BUTTON_MASK_LEFT
		var e := _send(m)
		e_sum += e
		e_max = maxf(e_max, e)
		var t := Time.get_ticks_usec()
		await process_frame
		var f := (Time.get_ticks_usec() - t) / 1000.0
		f_sum += f
		f_max = maxf(f_max, f)
	btn(from + delta, false)
	await K.frames(4)
	var f_avg := f_sum / steps
	print("BENCH %-28s evento_medio=%.2f evento_peor=%.2f fotograma_medio=%.2f fotograma_peor=%.2f %s" % [label, e_sum / steps, e_max, f_avg, f_max, "OK" if f_avg < 16.0 else "LENTO"])
	if f_avg >= 16.0:
		fails += 1
func _run() -> void:
	for mode in ["modern", "professional"]:
		K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://transform_drag_perf")
		if not await K.boot(mode):
			quit(1); return
		api = K.api
		var ab: Node2D = await K.artboard(Vector2(1200, 800), "T", Color.WHITE)
		await K.look_at(ab)
		for i in 200:
			api.add_polygon(Vector2(40 + (i % 20) * 58, 520 + int(i / 20) * 26), 10.0, 6)
		var r: Node2D = api.add_rect(Vector2(300, 150), Vector2(240, 160), 8.0)
		K.canvas.switch_tool("select")
		api.select([r])
		await K.frames(12)
		var tf := func(g: Vector2) -> Vector2: return K.canvas.get_viewport().get_canvas_transform() * ab.to_global(g)
		# asa de la esquina inferior derecha (bounds globales del rectángulo)
		var bb: Rect2 = api.bounds(r) if api.has_method("bounds") else Rect2(Vector2(300, 150), Vector2(240, 160))
		await drag(mode + " escalar_asa", tf.call(bb.end), Vector2(120, 80), 60)
		api.select([r])
		await K.frames(8)
		# campo W del panel Transformar
		var w_field: Control = null
		if mode == "modern":
			for tp in root.find_children("*", "", true, false):
				if tp.get_script() and String(tp.get_script().resource_path).ends_with("transform_panel.gd") and (tp as Control).is_visible_in_tree():
					w_field = tp._fields["width"]
					break
		else:
			var ps: Node = root.find_child("ProStudio", true, false)
			ps._select_tab_b(0)
			await K.frames(6)
			w_field = ps._spin_w
		if w_field and w_field.is_visible_in_tree():
			var ic: Node = root.get_node("InspectorCore")
			var w0: float = float(ic._read(r, "width"))
			var g := w_field.get_global_rect()
			await drag(mode + " campo_W", g.position + Vector2(10, g.size.y * 0.5), Vector2(150, 0), 60)
			await K.frames(4)
			var w1: float = float(ic._read(r, "width"))
			var field_ok: bool = absf(float(w_field.value) - w1) < 0.6
			print("CHECK %s arrastrar W cambia el ancho: %.1f → %.1f %s · el campo muestra %.1f %s" % [mode, w0, w1, "OK" if absf(w1 - w0) > 5.0 else "FAIL", float(w_field.value), "OK" if field_ok else "FAIL"])
			if absf(w1 - w0) <= 5.0 or not field_ok:
				fails += 1
			root.get_node("HistoryManager").undo()
			await K.frames(4)
			var w2: float = float(ic._read(r, "width"))
			print("CHECK %s un solo Deshacer vuelve al ancho inicial: %.1f %s" % [mode, w2, "OK" if absf(w2 - w0) < 0.6 else "FAIL"])
			if absf(w2 - w0) >= 0.6:
				fails += 1
		else:
			print("INFO %s: campo W no visible" % mode)
	print("RESULT: %s" % ("OK" if fails == 0 else "%d FAIL" % fails))
	quit(1 if fails else 0)
