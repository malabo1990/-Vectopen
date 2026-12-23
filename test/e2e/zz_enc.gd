## Cambiar el tamaño de un GRUPO: con los tiradores (ratón) y con W/H del
## inspector escala sus piezas (también grupos dentro y textos); se deshace.
extends SceneTree
var K
func _init() -> void:
	_run.call_deferred()
	create_timer(55.0).timeout.connect(func() -> void: quit(2))
func mouse(pos: Vector2, pressed = null) -> void:
	var e: InputEventMouse = InputEventMouseMotion.new() if pressed == null else InputEventMouseButton.new()
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed != false else 0
	if pressed != null:
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
	e.position = pos
	e.global_position = pos
	Input.warp_mouse(pos)
	Input.parse_input_event(e)
	Input.flush_buffered_events()
func drag(from: Vector2, to: Vector2) -> void:
	Input.warp_mouse(from)
	await K.frames(6)
	mouse(from, true)
	await K.frames(2)
	for i in range(1, 9):
		mouse(from.lerp(to, i / 8.0))
		await process_frame
	mouse(to, false)
	await K.frames(8)
func rects(l: Array) -> Array:
	return l.map(func(n): return root.get_node("InspectorCore")._mt._global_rect(n))
func close(a: Array, b: Array, tol := 1.5) -> bool:
	for i in a.size():
		if a[i].position.distance_to(b[i].position) > tol or a[i].size.distance_to(b[i].size) > tol: return false
	return true
func scaled(a: Array, pv: Vector2, k: Vector2) -> Array:
	return a.map(func(r: Rect2): return Rect2(pv + (r.position - pv) * k, r.size * k))
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://group_resize")
	K.check("arranque", await K.boot("smart"))
	root.get_node("PerformanceManager").set_idle_render(false)
	var ab = await K.artboard(Vector2(900, 700), "Grupo")
	var a = K.api
	var r1 = a.add_rect(Vector2(200, 200), Vector2(100, 80))
	var el = a.add_ellipse(Vector2(330, 220), Vector2(80, 60))
	var st = a.add_star(Vector2(240, 330), 40)
	var br = K.brush(PackedVector2Array([Vector2(300, 300), Vector2(340, 340), Vector2(400, 310)]), 6.0, "", Color.BLACK)
	var inner = a.group([el, st])
	var g = a.group([r1, inner, br])
	await K.frames(10)
	await K.look_at(ab)
	K.sm.set_selection([g] as Array[Node2D])
	await K.frames(10)
	var mt = K.ic._mt
	var parts := [r1, el, st, br]
	var before := rects(parts)
	var box: Rect2 = mt._global_rect(g)
	# de la página a la pantalla, por la propia caja de selección
	var bb = mt._bounding_box
	var bx: Transform2D = bb.get_screen_transform()
	var kz: Vector2 = (bx * bb.size - bx * Vector2.ZERO) / box.size
	var xf := Transform2D(0.0, kz, 0.0, bx * Vector2.ZERO - box.position * kz)
	var ho = K.hm
	print("INFO caja ", bx * Vector2.ZERO, " a ", bx * bb.size, " visible ", bb.visible)
	await drag(xf * box.end, xf * (box.position + box.size * 1.5))
	var now: Rect2 = mt._global_rect(g)
	K.check("tirador de esquina: el grupo crece ×1,5", now.size.distance_to(box.size * 1.5) < 14.0, "%s → %s" % [box, now])
	K.check("la esquina contraria no se mueve", now.position.distance_to(box.position) < 6.0)
	K.check("la pieza interior también", absf(rects([el])[0].size.x / before[1].size.x - 1.5) < 0.1, str(rects([el])[0]))
	var after := rects(parts)
	ho.undo()
	await K.frames(4)
	K.check("deshacer", close(rects(parts), before), "%s | %s" % [rects(parts), before])
	ho.redo()
	await K.frames(4)
	K.check("rehacer", close(rects(parts), after))
	ho.undo()
	await K.frames(4)
	# mover y girar el grupo
	Input.warp_mouse(xf * r1.global_position)
	await K.frames(6)
	var hc = root.gui_get_hovered_control()
	print("INFO encima ", hc.get_path() if hc else null, " punto ", xf * r1.global_position, " caja ahora ", bb.get_screen_transform() * Vector2.ZERO, " ventana ", root.size)
	await K.shot("encima")
	await drag(xf * r1.global_position, xf * (r1.global_position + Vector2(60, 30)))
	K.check("mover el grupo", rects(parts)[1].position.distance_to(before[1].position + Vector2(60, 30)) < 8.0, str(rects(parts)[1]))
	ho.undo()
	await K.frames(4)
	K.check("deshacer mover", close(rects(parts), before))
	# inspector
	K.sm.set_selection([g] as Array[Node2D])
	await K.frames(4)
	var w0: float = K.ic._read(g, "width")
	K.ic.apply("width", w0 * 2.0)
	await K.frames(4)
	K.check("inspector: ancho ×2", absf(K.ic._read(g, "width") - w0 * 2.0) < 1.0, "%s → %s" % [w0, K.ic._read(g, "width")])
	K.check("inspector: el alto no cambia", absf(mt._global_rect(g).size.y - box.size.y) < 1.0)
	ho.undo()
	await K.frames(4)
	K.check("inspector: deshacer", close(rects(parts), before))
	# escala con el teclado (Mayús+S): grupo y Esc para cancelar
	K.ic._mt._start_key_mode(K.ic._mt.KeyMode.SCALE)
	var m0: Vector2 = K.ic._mt.transform_initial_mouse
	K.ic._mt._process_key_motion(m0 + Vector2(100, 100))
	K.check("Mayús+S: el grupo crece ×1,5", mt._global_rect(g).size.distance_to(box.size * 1.5) < 14.0, str(mt._global_rect(g)))
	K.ic._mt._cancel_key_transform()
	K.check("Mayús+S: Esc lo deja igual", close(rects(parts), before))
	K.ic._mt._start_key_mode(K.ic._mt.KeyMode.SCALE)
	K.ic._mt._process_key_motion(m0 + Vector2(100, 100))
	K.ic._mt._confirm_key_transform()
	ho.undo()
	await K.frames(4)
	K.check("Mayús+S: deshacer", close(rects(parts), before))
	# mover con el teclado (Mayús+G) NO cambia el tamaño; girar (Mayús+R) gira
	K.ic._mt._start_key_mode(K.ic._mt.KeyMode.TRANSLATE)
	m0 = K.ic._mt.transform_initial_mouse
	K.ic._mt._process_key_motion(m0 + Vector2(100, 50))
	var mv: Rect2 = mt._global_rect(g)
	K.check("Mayús+G: mueve sin cambiar el tamaño", mv.size.distance_to(box.size) < 0.5 and mv.position.distance_to(box.position + Vector2(100, 50)) < 12.0, str(mv))
	K.ic._mt._cancel_key_transform()
	K.sm.set_selection([r1] as Array[Node2D])
	await K.frames(3)
	for m in [K.ic._mt.KeyMode.TRANSLATE, K.ic._mt.KeyMode.SCALE, K.ic._mt.KeyMode.ROTATE]:
		K.ic._mt._start_key_mode(m)
		m0 = K.ic._mt.transform_initial_mouse
		K.ic._mt._process_key_motion(m0 + Vector2(100, 100))
		var s1: Vector2 = r1.size
		var did: bool = {K.ic._mt.KeyMode.TRANSLATE: s1.is_equal_approx(before[0].size), K.ic._mt.KeyMode.SCALE: absf(s1.x / before[0].size.x - 1.5) < 0.05, K.ic._mt.KeyMode.ROTATE: absf(r1.rotation) > 0.5 and s1.is_equal_approx(before[0].size)}[m]
		K.ic._mt._confirm_key_transform()
		ho.undo()
		await K.frames(4)
		K.check("rectángulo, teclado modo %d y deshacer" % m, did and close(rects([r1]), [before[0]]), "%s %s" % [s1, r1.rotation])
	# grupo con texto e imagen
	var im := Image.create(80, 60, false, Image.FORMAT_RGBA8)
	im.fill(Color.ORANGE)
	var t = a.add_text(Vector2(500, 420), "Hola", 40)
	var pic = a.add_image(im, Vector2(620, 540))
	await K.frames(10)
	var g2 = a.group([t, pic])
	await K.frames(6)
	K.sm.set_selection([g2] as Array[Node2D])
	await K.frames(6)
	var b2: Rect2 = mt._global_rect(g2)
	var q0 := rects([t, pic])
	await drag(xf * b2.end, xf * (b2.position + b2.size * 1.5))
	K.check("grupo con texto e imagen: la letra crece", absf(float(t.get_meta("font_size")) - 60.0) <= 2.0, str(t.get_meta("font_size")))
	K.check("grupo con texto e imagen: la imagen crece", absf(rects([pic])[0].size.x / q0[1].size.x - 1.5) < 0.1, str(rects([pic])[0]))
	ho.undo()
	await K.frames(6)
	K.check("grupo con texto e imagen: deshacer", close(rects([t, pic]), q0) and int(t.get_meta("font_size")) == 40)
	print("RESULT: ", K.fails)
	quit(K.fails)
