## Degradado en TEXTOS con la tecla G: la línea sale, sus puntos se arrastran,
## la imagen cambia con ellos, se deshace, se guarda y se exporta.
extends SceneTree
var K
func _init() -> void:
	_run.call_deferred()
	create_timer(60.0).timeout.connect(func() -> void: quit(2))

func key(k: Key) -> void:
	for p in [true, false]:
		var e := InputEventKey.new()
		e.keycode = k
		e.physical_keycode = k
		e.pressed = p
		root.push_input(e)
	await K.frames(4)

func mouse(pos: Vector2, pressed = null) -> void:
	var e: InputEventMouse
	if pressed == null:
		e = InputEventMouseMotion.new()
		e.button_mask = MOUSE_BUTTON_MASK_LEFT
	else:
		e = InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		e.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	e.position = pos
	e.global_position = pos
	Input.warp_mouse(pos)
	Input.parse_input_event(e)
	Input.flush_buffered_events()

func ends(b) -> Array:
	var d: Dictionary = b._get_gradient_annotator_data()
	if d.is_empty(): return []
	var x: Transform2D = b.get_screen_transform()
	return [x * d.p0, x * d.p1]

func drag(from: Vector2, to: Vector2) -> void:
	Input.warp_mouse(from)   # como una mano: primero llega, luego pulsa
	await K.frames(6)
	mouse(from, true)
	await K.frames(2)
	for i in range(1, 9):
		mouse(from.lerp(to, i / 8.0))
		await process_frame
	mouse(to, false)
	await K.frames(6)

func snap(n: Node2D, name: String) -> Image:
	await K.frames(4)
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png("user://text_grad/%s.png" % name)
	return img

## Color medio de las letras en la franja `a`..`b` (0..1) del ancho del texto.
func strip(img: Image, box: Rect2, a: float, b: float) -> Color:
	var s := Vector3.ZERO
	var n := 0
	for x in range(int(box.position.x + box.size.x * a), int(box.position.x + box.size.x * b)):
		for y in range(int(box.position.y), int(box.end.y)):
			var c := img.get_pixel(clampi(x, 0, img.get_width() - 1), clampi(y, 0, img.get_height() - 1))
			if c.s > 0.5 and c.v > 0.3:
				s += Vector3(c.r, c.g, c.b)
				n += 1
	return Color(s.x / maxi(n, 1), s.y / maxi(n, 1), s.z / maxi(n, 1), 1.0 if n > 5 else 0.0)

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://text_grad")
	K.check("arranque", await K.boot("smart"))
	root.get_node("PerformanceManager").set_idle_render(false)
	var TG = load("res://script_gdscript/text/text_gradient.gd")
	var ab: Node2D = await K.artboard(Vector2(1000, 700), "Textos")
	await K.frames(6)
	var title: Node2D = K.api.add_text(Vector2(120, 120), "MMMMMMMM", 90, Color(0.9, 0.1, 0.1))
	var para: Node2D = K.api.add_text_box(Rect2(120, 330, 600, 220), "MMMM MMMM MMMM MMMM MMMM MMMM MMMM MMMM", 44, Color(0.9, 0.1, 0.1))
	await K.frames(20)
	await K.look_at(ab)
	await K.frames(20)
	var mt = K.canvas.get("current_tool")
	var box = null
	var rect: Node2D = K.api.add_rect(Vector2(760, 330), Vector2(180, 150))
	for t in [rect, title, para]:
		var nm: String = "título" if t == title else "párrafo"
		if t == rect:   # control: así se comporta una figura
			K.sm.set_selection([t] as Array[Node2D])
			await K.frames(10)
			for c in root.find_children("*", "Control", true, false):
				if c.has_method("_get_gradient_annotator_data") and c.visible and c._grad_target == t: box = c
			await key(KEY_G)
			var q := ends(box)
			await drag(q[1], q[0].lerp(q[1], 0.5))
			print("INFO figura: p1 ", t.get_gradient_p1_norm())
			t.set_gradient_points(Vector2(0, 0.5), Vector2(1, 0.5))
			await K.frames(4)
			q = ends(box)
			var w0: Vector2 = t.size
			await drag(q[1], q[0].lerp(q[1], 0.5))
			K.check("figura: punto sobre el tirador lateral mueve el degradado, no el tamaño", t.size.is_equal_approx(w0) and absf(t.get_gradient_p1_norm().x - 0.5) < 0.05, "%s %s" % [t.size, t.get_gradient_p1_norm()])
			await key(KEY_G)
			continue
		K.sm.set_selection([t] as Array[Node2D])
		await K.frames(10)
		if box == null:
			for c in root.find_children("*", "Control", true, false):
				if c.has_method("_get_gradient_annotator_data") and c.visible: box = c
		K.check(nm + ": hay caja de selección", box != null)
		if box == null: break
		mt = box.move_tool_reference
		K.check(nm + ": sin G no hay línea", not box.has_gradient_annotator())
		await key(KEY_G)
		K.check(nm + ": G muestra la línea", box.has_gradient_annotator() and ends(box).size() == 2, str(ends(box)))
		if ends(box).is_empty(): continue
		K.check(nm + ": G crea el degradado", t.has_meta("text_fill_grad"))
		# colores claros de medir: rojo → azul
		K.ic._write_text_fill_grad(t, {"type": "linear", "angle": 0.0, "p0": Vector2(0, 0.5), "p1": Vector2(1, 0.5), "stops": [[0.0, Color.RED], [1.0, Color.BLUE]]})
		await K.frames(4)
		var r: Rect2 = box.get_screen_transform() * Rect2(Vector2.ZERO, box.size)
		var img := await snap(t, nm + "_1")
		var l := strip(img, r, 0.05, 0.2)
		var rr := strip(img, r, 0.8, 0.95)
		K.check(nm + ": rojo a la izquierda, azul a la derecha", l.r > l.b + 0.4 and (rr.b > rr.r + 0.3 or rr.a == 0.0), "%s %s" % [l, rr])
		var e := ends(box)
		var layer = t.get_node("TextFx")._front.get_child(0)
		var t0 := Time.get_ticks_usec()
		await drag(e[1], e[0].lerp(e[1], 0.4))
		var g1: Dictionary = t.get_meta("text_fill_grad")
		K.check(nm + ": arrastrar el final lo mueve", absf(g1["p1"].x - 0.4) < 0.03, str(g1["p1"]))
		K.check(nm + ": arrastrar no rehace las capas", is_instance_valid(layer) and layer == t.get_node("TextFx")._front.get_child(0))
		img = await snap(t, nm + "_2")
		var mid := strip(img, r, 0.45, 0.6)
		K.check(nm + ": pasado el final, azul pleno", mid.b > 0.85 and mid.r < 0.15, str(mid))
		K.hm.undo()
		await K.frames(6)
		K.check(nm + ": deshacer", absf(t.get_meta("text_fill_grad")["p1"].x - 1.0) < 0.01, str(t.get_meta("text_fill_grad")["p1"]))
		K.hm.redo()
		await K.frames(6)
		K.check(nm + ": rehacer", absf(t.get_meta("text_fill_grad")["p1"].x - 0.4) < 0.03)
		# mover el inicio y añadir un color en la línea
		e = ends(box)
		await drag(e[0], e[0] + Vector2(0, r.size.y * 0.4))
		K.check(nm + ": arrastrar el inicio lo mueve", t.get_meta("text_fill_grad")["p0"].y > 0.75, str(t.get_meta("text_fill_grad")["p0"]))
		e = ends(box)
		Input.warp_mouse(e[0].lerp(e[1], 0.5))
		await K.frames(6)
		mouse(e[0].lerp(e[1], 0.5), true)
		await K.frames(2)
		mouse(e[0].lerp(e[1], 0.5), false)
		await K.frames(6)
		K.check(nm + ": clic en la línea añade un color", t.get_meta("text_fill_grad")["stops"].size() == 3, str(t.get_meta("text_fill_grad")["stops"].size()))
		K.check(nm + ": el texto no se ha movido", t.position.distance_to(title.position if t == title else para.position) < 0.01)
		await snap(t, nm + "_3")
		# círculo
		K.ic._write_text_fill_grad(t, {"type": "radial", "angle": 0.0, "p0": Vector2(0.5, 0.5), "p1": Vector2(0.8, 0.5), "stops": [[0.0, Color.RED], [1.0, Color.BLUE]]})
		img = await snap(t, nm + "_radial")
		var a := strip(img, r, 0.0, 0.15)
		var c2 := strip(img, r, 0.45, 0.55)
		K.check(nm + ": círculo", a.b > a.r + 0.3 and c2.r > c2.b, "%s %s" % [a, c2])
		await key(KEY_G)
		K.check(nm + ": G otra vez la oculta", not box.has_gradient_annotator())
	# degradado antiguo (solo ángulo): se ve igual y la línea aparece
	K.sm.set_selection([title] as Array[Node2D])
	K.ic._write_text_fill_grad(title, {"type": "linear", "angle": 0.0, "stops": [[0.0, Color.RED], [1.0, Color.BLUE]]})
	await K.frames(8)
	var before := await snap(title, "antiguo")
	await key(KEY_G)
	K.check("antiguo: G muestra la línea", box.has_gradient_annotator())
	var ad = TG.new(title)
	ad.queue_redraw()
	await key(KEY_G)
	var after := await snap(title, "antiguo_puntos")
	var r2: Rect2 = box.get_screen_transform() * Rect2(Vector2.ZERO, box.size)
	var worst := 0.0
	for i in 6:
		var x := strip(before, r2, i / 6.0, (i + 1) / 6.0)
		var y := strip(after, r2, i / 6.0, (i + 1) / 6.0)
		worst = maxf(worst, absf(x.r - y.r) + absf(x.b - y.b))
	K.check("antiguo: pasar a puntos no cambia el color", worst < 0.06, "%.3f" % worst)
	# deshacer el degradado recién creado: vuelve al color liso
	K.ic._write_text_fill_grad(title, null)
	await K.frames(4)
	await key(KEY_G)
	K.check("nuevo degradado", title.has_meta("text_fill_grad"))
	await key(KEY_G)
	K.hm.undo()
	await K.frames(6)
	K.check("deshacer vuelve al color liso", not title.has_meta("text_fill_grad"))
	# copia independiente, guardar y reabrir, exportar
	K.ic._write_text_fill_grad(title, {"type": "linear", "angle": 0.0, "p0": Vector2(0.2, 0.5), "p1": Vector2(0.6, 0.5), "stops": [[0.0, Color.RED], [1.0, Color.BLUE]]})
	await K.frames(4)
	var ex: Dictionary = await K.export_all(ab, "texto")
	K.check("exporta", not ex.is_empty(), str(ex))
	var abs: Array = await K.save_reload("texto")
	var found := false
	for n in K.cont.find_children("*", "Node2D", true, false):
		if n.has_meta("text_fill_grad") and String(n.get_meta("text", "")) == "MMMMMMMM":
			var m: Dictionary = n.get_meta("text_fill_grad")
			var fe = n.get_meta("effects")[0]
			found = m.get("p1") is Vector2 and m["p1"].is_equal_approx(Vector2(0.6, 0.5)) and fe.get("p1") is Vector2 and TG.new(n).has_gradient_fill()
	K.check("guardar y reabrir conserva los puntos", found)
	await snap(title if is_instance_valid(title) else null, "reabierto")
	print("RESULT: ", K.fails)
	quit(K.fails)
