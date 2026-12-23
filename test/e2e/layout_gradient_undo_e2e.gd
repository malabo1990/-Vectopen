## Degradado de un CONTENEDOR (y de un rectángulo, como referencia): cada vía
## deja UN paso de historial, se deshace y se rehace. (2026-12-23)
extends SceneTree
const AL = preload("res://script_gdscript/shapes/auto_layout.gd")
var K
var ic
var cc
var hm
func _init() -> void:
	_run.call_deferred()
	create_timer(85.0).timeout.connect(func() -> void: print("RESULT: TIMEOUT"); quit(2))
func send(e: InputEvent) -> void:
	Input.parse_input_event(e)
	Input.flush_buffered_events()
func mouse(at: Vector2, held: bool) -> void:
	if not held: Input.warp_mouse(at)
	var m := InputEventMouseMotion.new()
	m.position = at; m.global_position = at; m.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	send(m)
	await process_frame
func btn(at: Vector2, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT; e.pressed = down; e.position = at; e.global_position = at
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	send(e)
	await process_frame
func key(k: Key) -> void:
	for d in [true, false]:
		var e := InputEventKey.new()
		e.keycode = k; e.physical_keycode = k; e.pressed = d
		send(e)
		await process_frame
	await K.frames(4)
## Oculta el panel que tape el punto (y lo dice).
func clear_over(at: Vector2) -> Array:
	var hc = root.gui_get_hovered_control()
	var out: Array = []
	if hc != null and "CanvasLayer" in String(hc.get_path()):
		print("INFO tapado por ", String(hc.get_path()).right(110))
		for l in root.find_children("*", "CanvasLayer", true, false):
			if l.visible and l.is_ancestor_of(hc): l.visible = false; out.append(l)
		await mouse(at + Vector2(2, 0), false)
		await mouse(at, false)
		await K.frames(4)
	return out
func depth() -> int:
	return (hm._undo_redo.undo_stack as Array).size()
## Estado del relleno en texto (los Gradient se comparan por contenido).
func st(n) -> String:
	var p: Dictionary = (ic._read(n, "fill_paint") as Dictionary).duplicate()
	if p.get("stops") is Gradient:
		var g: Gradient = p["stops"]
		p["stops"] = [g.offsets, g.colors]
	for k in p:
		if p[k] is float: p[k] = snappedf(p[k], 0.001)
		if p[k] is Vector2: p[k] = (p[k] as Vector2).snappedf(0.001)
	if p.get("type") == "solid": return "solid " + str(p.get("color"))
	return str(p)
func step(tag: String, n, act: Callable) -> void:
	var s0 := st(n)
	var d0 := depth()
	await act.call()
	await K.frames(4)
	var s1 := st(n)
	var d1 := depth()
	K.check(tag + ": cambia y deja un paso", s0 != s1 and d1 == d0 + 1, "pasos %d%s" % [d1 - d0, "" if s0 != s1 else " · NO CAMBIA " + s0.left(60)])
	if d1 > d0:
		hm.undo()
		await K.frames(3)
		K.check(tag + ": deshacer", st(n) == s0, "\n     antes %s\n     ahora %s" % [s0.left(230), st(n).left(230)] if st(n) != s0 else "")
		hm.redo()
		await K.frames(3)
		K.check(tag + ": rehacer", st(n) == s1, "\n     antes %s\n     ahora %s" % [s1.left(230), st(n).left(230)] if st(n) != s1 else "")
	K.api.select([n])
	await K.frames(3)
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://lay_grad")
	for mode in (["smart", "modern", "professional"] if OS.get_environment("SOLO_GESTOS") == "" else Array(OS.get_environment("SOLO_GESTOS").split(","))):
		if not await K.boot(mode):
			quit(1); return
		var api = K.api
		ic = root.get_node("InspectorCore"); cc = root.get_node("ColorCore"); hm = root.get_node("HistoryManager")
		root.get_node("PerformanceManager").set_idle_render(false)
		var ab = await K.artboard(Vector2(1200, 900), "G " + mode)
		var o: Vector2 = ab.global_position
		var r = api.add_rect(o + Vector2(250, 200), Vector2(300, 160), 0.0, "R")
		var a = api.add_rect(o + Vector2(200, 550), Vector2(80, 80), 0.0, "A")
		var b = api.add_rect(o + Vector2(330, 550), Vector2(80, 80), 0.0, "B")
		var g = api.make_layout([a, b], {"mode": "row", "gap": 40.0, "padding": 50.0})
		var a2 = api.add_rect(o + Vector2(650, 550), Vector2(80, 80), 0.0, "A2")
		var g2 = api.make_layout([a2], {"mode": "row", "padding": 50.0})
		await K.look_at(ab)
		await K.frames(6)
		K.canvas.switch_tool("move")
		for n in [r, g]:
			var nm: String = mode + (" rectángulo" if n == r else " contenedor")
			api.select([n])
			await K.frames(6)
			var stops := [[0.0, Color.RED], [1.0, Color.BLUE]]
			await step(nm + " lineal", n, func() -> void: cc.set_paint(cc.make_linear(stops, 0.0, Vector2(0.1, 0.5), Vector2(0.9, 0.5)), "fill"))
			await step(nm + " cambiar a radial", n, func() -> void: cc.set_paint(cc.make_radial([[0.0, Color.GREEN], [1.0, Color.BLUE]]), "fill"))
			await step(nm + " cónico", n, func() -> void: cc.set_paint(cc.make_conic(stops), "fill"))
			await step(nm + " color liso encima", n, func() -> void: ic.apply("fill_color", Color(0.2, 0.8, 0.3)))
			await step(nm + " selector: color liso → degradado", n, func() -> void: cc.set_fill_mode("linear") if cc.active_target == "fill" else cc.set_paint(cc.make_linear(stops), "fill"))
			await step(nm + " selector: a color liso", n, func() -> void: cc.set_color(Color(0.9, 0.7, 0.1), "fill"))
			# arrastrando una parada en el panel (en vivo, Gradient como objeto)
			await step(nm + " en vivo", n, func() -> void:
				cc._begin_live("fill")
				for i in 4:
					var gr := Gradient.new(); gr.offsets = PackedFloat32Array([0.0, 0.5 + i * 0.1]); gr.colors = PackedColorArray([Color.RED, Color.YELLOW])
					cc._fill_paint = cc.make_linear(gr, 0.0, Vector2(0.1, 0.5), Vector2(0.9, 0.5)); cc._apply_live("fill")
				cc.end_live())
			await step(nm + " otra vez en vivo", n, func() -> void:
				cc._begin_live("fill")
				var gr2 := Gradient.new(); gr2.offsets = PackedFloat32Array([0.2, 0.6]); gr2.colors = PackedColorArray([Color.RED, Color.CYAN])
				cc._fill_paint = cc.make_linear(gr2, 0.0, Vector2(0.1, 0.5), Vector2(0.9, 0.5)); cc._apply_live("fill")
				cc.end_live())
			# línea en el lienzo: mover el extremo con el ratón
			var mt = K.canvas.current_tool
			if not mt.is_gradient_mode: mt._toggle_gradient_mode()
			await K.frames(6)
			var bb = mt._bounding_box
			K.check(nm + ": hay línea de degradado en el lienzo", is_instance_valid(bb._grad_target) and bb.has_gradient_annotator())
			if is_instance_valid(bb._grad_target):
				await step(nm + " arrastrar el extremo", n, func() -> void:
					var fill = bb._grad_target
					var bx: Rect2 = AL.box(fill)
					var pt: Vector2 = (fill as Node2D).get_parent().global_transform * (bx.position + bx.size * fill.get_gradient_p1_norm())
					var from: Vector2 = K.canvas.get_viewport().get_canvas_transform() * pt
					await create_timer(0.5).timeout
					await mouse(from, false)
					await K.frames(5)
					var hid := await clear_over(from)
					await btn(from, true)
					for i in range(1, 7): await mouse(from + Vector2(-6.0 * i, -4.0 * i), true)
					await btn(from + Vector2(-36, -24), false)
					for l in hid: l.visible = true
					await create_timer(0.3).timeout)
				await step(nm + " arrastrar el inicio", n, func() -> void:
					var fill = bb._grad_target
					var bx: Rect2 = AL.box(fill)
					var from: Vector2 = K.canvas.get_viewport().get_canvas_transform() * ((fill as Node2D).get_parent().global_transform * (bx.position + bx.size * fill.get_gradient_p0_norm()))
					await create_timer(0.5).timeout
					await mouse(from, false)
					await K.frames(5)
					var hid := await clear_over(from)
					await btn(from, true)
					for i in range(1, 7): await mouse(from + Vector2(4.0 * i, 3.0 * i), true)
					await btn(from + Vector2(24, 18), false)
					for l in hid: l.visible = true
					await create_timer(0.3).timeout)
				await K.shot("linea_" + nm.replace(" ", "_"))
			if mt.is_gradient_mode: mt._toggle_gradient_mode()
			await K.frames(3)
		# tecla G sobre un relleno liso / contenedor sin fondo
		var a3 = api.add_rect(o + Vector2(950, 550), Vector2(70, 70), 0.0, "A3")
		var a4 = api.add_rect(o + Vector2(1040, 550), Vector2(70, 70), 0.0, "A4")
		var g3 = api.make_layout([a3, a4], {"mode": "row", "padding": 30.0})
		var r2 = api.add_rect(o + Vector2(650, 200), Vector2(200, 120), 0.0, "R2")
		for n in [r2, g2, g3]:
			api.select([n])
			await K.frames(6)
			await step(mode + {r2: " rectángulo", g2: " contenedor", g3: " contenedor sin fondo"}[n] + " tecla G", n, func() -> void: await key(KEY_G))
			var mt2 = K.canvas.current_tool
			if mt2.is_gradient_mode: mt2._toggle_gradient_mode()
			await K.frames(3)
	print("RESULT: ", K.fails)
	quit(K.fails)
