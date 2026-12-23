## Seleccionar LETRAS al editar: arrastrando, con doble clic (palabra), con
## Mayús+flechas y Mayús+clic; en título, párrafo y texto de una Fusión 3D.
extends SceneTree
var K
func _init() -> void:
	_run.call_deferred()
	create_timer(58.0).timeout.connect(func() -> void: print("RESULT: TIMEOUT"); quit(2))
func send(e: InputEvent) -> void:
	Input.parse_input_event(e)
	Input.flush_buffered_events()
func move(at: Vector2, held := false) -> void:
	Input.warp_mouse(at)
	var m := InputEventMouseMotion.new()
	m.position = at; m.global_position = at
	m.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	send(m)
	await process_frame
func btn(at: Vector2, down: bool, dbl := false, shift := false) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT; e.pressed = down; e.double_click = dbl; e.shift_pressed = shift
	e.position = at; e.global_position = at; e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	send(e)
	await process_frame
func click(at: Vector2, dbl := false, shift := false) -> void:
	await move(at)
	await K.frames(3)
	await btn(at, true, dbl, shift)
	await btn(at, false)
	await K.frames(3)
func key(k: Key, shift := false) -> void:
	for d in [true, false]:
		var e := InputEventKey.new()
		e.keycode = k; e.physical_keycode = k; e.pressed = d; e.shift_pressed = shift
		send(e)
		await process_frame
	await K.frames(2)
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://sel")
	K.check("arranque", await K.boot("smart"))
	root.get_node("PerformanceManager").set_idle_render(false)
	var ab = await K.artboard(Vector2(1000, 700), "T")
	var t1 = K.api.add_text(ab.to_global(Vector2(80, 60)), "Hola mundo", 70)
	var t2 = K.api.add_text_box(Rect2(ab.to_global(Vector2(80, 230)), Vector2(500, 120)), "Hola mundo", 60)
	var t3 = K.api.add_text(ab.to_global(Vector2(80, 420)), "Hola mundo", 90, Color.RED)
	# borde grueso + degradado opaco: tapaban la marca de selección
	var ic = root.get_node("InspectorCore")
	ic._write(t3, "stroke_color", Color.BLACK)
	ic._write(t3, "stroke_width", 24.0)
	K.api.add_effect(t3, "Gradient Overlay", {})
	await K.frames(6)
	K.sm.set_selection([t3] as Array[Node2D])
	await K.frames(3)
	load("res://script_gdscript/ui/context_menu_actions.gd").execute("make_blend_3d", K.canvas)
	await K.frames(10)
	await K.look_at(ab)
	await create_timer(0.6).timeout
	for t in [t1, t2, t3]:
		var nm: String = {t1: "título", t2: "párrafo", t3: "fusión"}[t]
		K.sm.set_selection([])
		await create_timer(0.55).timeout
		var v = t.get_node("VectorRichText")
		var lr: Rect2 = v.get_line_rect(0)
		var xf: Transform2D = v.get_screen_transform()
		var at := func(k: float) -> Vector2: return xf * (lr.position + Vector2(lr.size.x * k, lr.size.y * 0.5))
		await click(at.call(0.4))
		await create_timer(0.55).timeout
		await click(at.call(0.4), true)
		if t == t3:
			await create_timer(0.6).timeout
			await click(at.call(0.4), true)
		await K.frames(8)
		K.check(nm + ": doble clic edita", v.is_editing())
		print("INFO %s al entrar: selección %s" % [nm, v.get_selection_range()])
		await create_timer(0.6).timeout
		await move(at.call(0.05))
		await K.frames(4)
		var hc = root.gui_get_hovered_control()
		await btn(at.call(0.05), true)
		for i in range(1, 9):
			await move(at.call(lerpf(0.05, 0.37, i / 8.0)), true)
		await btn(at.call(0.37), false)
		await K.frames(3)
		var r: Vector2i = v.get_selection_range()
		await K.frames(3)
		var ov = K.canvas.find_child("TextEditOverlay", true, false)
		if ov == null: ov = root.find_child("TextEditOverlay", true, false)
		K.check(nm + ": la marca está visible encima", ov != null and ov.is_visible_in_tree() and ov._rects.size() == 1 and ov._caret.size.y > 0.0)
		var im: Image = root.get_texture().get_image()
		var edge: Vector2 = ov.get_global_transform_with_canvas() * Vector2(ov._rects[0].position.x + 4.0, ov._rects[0].position.y)
		var bright := 0.0
		for dy in range(-3, 3): bright = maxf(bright, im.get_pixelv(Vector2i(edge) + Vector2i(0, dy)).v)
		var top: Color = im.get_pixelv(Vector2i(edge) + Vector2i(0, 6))
		K.check(nm + ": se ve azul en pantalla", top.b > top.r + 0.15 and bright > 0.8, "%s %s" % [top, bright])
		await K.shot("marca_" + nm)
		K.check(nm + ": arrastrar selecciona letras", v.is_editing() and absi(r.y - r.x) in range(2, 6), "%s · encima %s" % [r, hc.get_path() if hc else null])
		await create_timer(0.6).timeout
		await click(at.call(0.7), false)
		r = v.get_selection_range()
		K.check(nm + ": un clic pone el cursor", v.is_editing() and r.x == r.y, str(r))
		await create_timer(0.6).timeout
		await click(at.call(0.7), false)
		await click(at.call(0.7), true)
		r = v.get_selection_range()
		K.check(nm + ": doble clic elige la palabra", v.is_editing() and absi(r.y - r.x) == 5, str(r))
		await create_timer(0.6).timeout
		await click(at.call(0.05))
		await key(KEY_HOME)
		for i in 4: await key(KEY_RIGHT, true)
		r = v.get_selection_range()
		K.check(nm + ": Mayús+flechas", absi(r.y - r.x) == 4, str(r))
		await create_timer(0.6).timeout
		await click(at.call(0.05))
		await create_timer(0.6).timeout
		await move(at.call(0.75))
		await K.frames(3)
		hc = root.gui_get_hovered_control()
		print("INFO ", nm, " en 0.75: ", at.call(0.75), " encima ", hc.get_path() if hc else null, " editando ", v.is_editing())
		await click(at.call(0.75), false, true)
		r = v.get_selection_range()
		K.check(nm + ": Mayús+clic", absi(r.y - r.x) >= 6, str(r))
		await key(KEY_ESCAPE)
		await K.frames(4)
		K.check(nm + ": al salir desaparece la marca", ov._rects.is_empty() and not ov.is_processing())
	print("RESULT: ", K.fails)
	quit(K.fails)
