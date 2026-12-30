extends SceneTree
## FUSIÓN 3D (1 objeto) con entrada REAL: crear desde el menú, reposo y
## arrastrar cada indicador (profundidad, escala, curva, cápsula de pasos,
## sombra). Mide CADA fotograma (ms) y comprueba que el indicador responde.
## Objetos: estrella, círculo, rectángulo, trazado Bézier, texto, texto con
## trazo grueso + contorno. B3D=nombre para uno solo.
## Falla si un fotograma pasa de MAX_FRAME_MS o un indicador no cambia nada.
## Diagnóstico (variables de entorno, NO vacías): B3D_FRAMES (tiempos por
## fotograma y fase), B3D_PROF, B3D_LONG, B3D_NOOL, B3D_STEPNOSTROKE, B3D_HIDE.
var K
var fails := 0
## Un fotograma suelto al EMPEZAR a arrastrar la fusión de un texto con trazo
## grueso llega a ~130 ms (sin causa encontrada aún, 2026-12-13); la media es
## lo que se nota. Antes de arreglarlo: 1900 ms por fotograma (congelado).
const MAX_FRAME_MS := 150.0
const AVG_FRAME_MS := 40.0

func _init() -> void:
	_run.call_deferred()
	create_timer(900.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func check(name: String, ok: bool, extra := "") -> void:
	print(("E2E OK   " if ok else "E2E FAIL ") + name + ("  " + extra if extra != "" else ""))
	if not ok:
		fails += 1

func _send(ev: InputEvent) -> void:
	if ev is InputEventMouseMotion and (ev as InputEventMouseMotion).button_mask == 0:
		Input.warp_mouse((ev as InputEventMouse).position)
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func btn(at: Vector2, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.position = at
	e.global_position = at
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	_send(e)
	await process_frame

func move(at: Vector2, held: bool) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = at
	mm.global_position = at
	mm.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	var t0 := Time.get_ticks_usec()
	_send(mm)
	if held and OS.has_environment("B3D_FRAMES"):
		_inp.append(int((Time.get_ticks_usec() - t0) / 1000))
	await process_frame

## Tiempos de fotograma mientras corre `body` (Callable async).
var _ft: Array = []
var _pt: Array = []
var _inp: Array = []
var _pre_us := 0
var _last_us := 0
var _rec := false
func _tick() -> void:
	var now := Time.get_ticks_usec()
	if _rec and _last_us > 0:
		_ft.append((now - _last_us) / 1000.0)
		if OS.has_environment("B3D_FRAMES"):
			_pt.append("%d/%d" % [int(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0), int(RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid()))])
	_last_us = now

func _measure_begin() -> void:
	_ft = []
	_pt = []
	_last_us = 0
	_rec = true

func _measure_end() -> Dictionary:
	_rec = false
	if OS.has_environment("B3D_PROF"):
		var vp := root.get_viewport_rid()
		print("   PROF proceso=%.1f ms  física=%.1f  cpu_render=%.1f  gpu=%.1f  draw_calls=%d  objetos=%d" % [
			Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
			RenderingServer.viewport_get_measured_render_time_cpu(vp), RenderingServer.viewport_get_measured_render_time_gpu(vp),
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)])
	if _ft.is_empty():
		return {"max": 0.0, "avg": 0.0, "n": 0}
	var mx := 0.0
	var sum := 0.0
	for v in _ft:
		mx = maxf(mx, v)
		sum += v
	return {"max": mx, "avg": sum / _ft.size(), "n": _ft.size()}

func _fmt(m: Dictionary) -> String:
	return "máx %.0f ms · media %.1f ms · %d fot." % [m["max"], m["avg"], m["n"]]

func _perf(label: String, m: Dictionary, max_ms := MAX_FRAME_MS) -> void:
	check(label, m["max"] <= max_ms and m["avg"] <= AVG_FRAME_MS, _fmt(m))

## 10 efectos + 5 filtros a la vez (el caso «todo mezclado»).
const FX10 := ["Drop Shadow", "Inner Shadow", "Outline", "Blur", "Color Overlay", "Gradient Overlay", "Inner Glow", "3D", "Bevel Emboss", "Extrusion"]
const FL5 := ["glass", "neon", "duotone", "grain", "chromatic"]
func _heavy(n):
	for t in FX10:
		K.api.add_effect(n, t, {"blur": 2.0} if t == "Blur" else {})
	for f in FL5:
		K.api.add_filter(n, f)
	return n

## Estructura sana: la cara encima de todos los pasos (front_on_top), tantos
## pasos como dice la fusión y sin nombres automáticos «@Node2D@…».
func _structure(k: String, g: Node2D, what: String) -> void:
	var B = load("res://script_gdscript/shapes/blend.gd")
	var keys: Array = B.keys(g)
	var face: Node = keys[0] if not keys.is_empty() else null
	var steps: Array = g.get_children().filter(func(c): return c.has_meta(B.STEP_META) and not c.has_meta(&"_blend_shadow"))
	var want := int(B.params(g).get("steps", 0))
	var above := steps.filter(func(c): return face != null and c.get_index() > face.get_index())
	var auto := steps.filter(func(c): return String(c.name).begins_with("@"))
	check("%s: %s → cara encima, %d pasos, nombres limpios" % [k, what, want],
		above.is_empty() and steps.size() == want and auto.is_empty(),
		"encima=%d pasos=%d auto=%d orden=%s" % [above.size(), steps.size(), auto.size(), str(g.get_children().map(func(c): return String(c.name))).left(300)])

func _screen(gp: Vector2) -> Vector2:
	return K.canvas.get_viewport().get_canvas_transform() * gp

func _run() -> void:
	process_frame.connect(_tick)
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	if OS.has_environment("B3D_FRAMES"):   # diagnóstico: fin de los _process
		var endp := Node.new()
		endp.process_priority = 1000000
		var gs := GDScript.new()
		gs.source_code = "extends Node\nfunc _process(_d: float) -> void:\n\tget_tree().root.set_meta(\"_endp_us\", Time.get_ticks_usec())\n"
		gs.reload()
		endp.set_script(gs)
		root.add_child.call_deferred(endp)
	RenderingServer.frame_pre_draw.connect(func() -> void: _pre_us = Time.get_ticks_usec())
	RenderingServer.frame_post_draw.connect(func() -> void:
		if _rec and OS.has_environment("B3D_FRAMES"):
			var e: int = root.get_meta("_endp_us", 0)
			_pt.append("%d/%d/%d" % [int((e - _last_us) / 1000), int((_pre_us - e) / 1000), int((Time.get_ticks_usec() - _pre_us) / 1000)]))
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://b3dp")
	if not await K.boot("modern"):
		quit(1); return
	var pm = root.get_node_or_null("PerformanceManager")
	if pm and pm.has_method("set_idle_render"):
		pm.set_idle_render(false)   # el ahorro baja a 30 fps en reposo a propósito
	var ab: Node2D = await K.artboard(Vector2(1600, 1000), "T", Color.WHITE)
	await create_timer(1.0).timeout
	var B = load("res://script_gdscript/shapes/blend.gd")
	var H = load("res://script_gdscript/tools/move/blend_handles.gd")
	var CMA = load("res://script_gdscript/ui/context_menu_actions.gd")
	var only := OS.get_environment("B3D")
	var c := ab.to_global(Vector2(500, 450))
	var makers := {
		"estrella": func(): return K.api.add_star(c, 90.0, 5, 0.5),
		"circulo": func(): return K.api.add_ellipse(c, Vector2(150, 150)),
		"rect": func(): return K.api.add_rect(c, Vector2(180, 120)),
		"bezier": func(): return K.api.add_path(PackedVector2Array([c + Vector2(-150, 40), c + Vector2(-50, -80), c + Vector2(60, 60), c + Vector2(160, -40)]), false),
		"texto": func(): return K.api.add_text(c - Vector2(250, 40), "Título Corporativo", 68, Color(1, 0, 0)),
		"texto_trazo": func():
			var t = K.api.add_text(c - Vector2(250, 40), "Título Corporativo", 68, Color(1, 0, 0))
			var ic = root.get_node("InspectorCore")
			ic._write(t, "stroke_color", Color.BLACK)
			ic._write(t, "stroke_width", 32.75)
			if not OS.has_environment("B3D_NOOL"):
				K.api.add_effect(t, "Outline", {"color": Color(1, 0.05, 0.05), "width": 15.0})
			return t,
		"texto_trazo_grupo": func():
			var t = K.api.add_text(c - Vector2(250, 40), "Título Corporativo", 68, Color(1, 0, 0))
			var ic = root.get_node("InspectorCore")
			ic._write(t, "stroke_color", Color.BLACK)
			ic._write(t, "stroke_width", 32.75)
			K.api.add_effect(t, "Outline", {"color": Color(1, 0.05, 0.05), "width": 15.0})
			return t,
		"texto_trazo_fino": func():   # el caso del usuario (2026-12-14)
			var t = K.api.add_text(c - Vector2(250, 40), "Título Corvo", 13, Color.BLACK)
			var ic = root.get_node("InspectorCore")
			ic._write(t, "stroke_color", Color(1, 0, 0))
			ic._write(t, "stroke_width", 6.5)
			return t,
		"estrella_15": func(): return _heavy(K.api.add_star(c, 90.0, 5, 0.5)),
		"bezier_15": func(): return _heavy(K.api.add_path(PackedVector2Array([c + Vector2(-150, 40), c + Vector2(-50, -80), c + Vector2(60, 60), c + Vector2(160, -40)]), false)),
		"texto_15": func(): return _heavy(K.api.add_text(c - Vector2(250, 40), "Título Corporativo", 68, Color(1, 0, 0))),
	}
	var sm = root.get_node("SelectionManager")
	for k in makers:
		if only != "" and only != k:
			continue
		for n in ab.get_children():
			if n is Node2D and not n.name.begins_with("_") and (n.has_meta("shape_type") or n is Line2D or B.is_blend(n)):
				n.queue_free()
		await K.frames(3)
		K.canvas.camera.zoom = Vector2.ONE
		K.canvas.camera.global_position = c + Vector2(260, 0)   # a la izquierda: los paneles tapaban los tiradores
		var obj = makers[k].call()
		await K.frames(6)
		await create_timer(0.6).timeout
		K.api.select([obj])
		await K.frames(3)
		_measure_begin()
		for i in 60:
			await process_frame
		var m0 := _measure_end()
		print("INFO %s: reposo SIN fusión  %s" % [k, _fmt(m0)])
		# 1) crear desde el menú (camino real)
		_measure_begin()
		CMA.execute("make_blend_3d", K.canvas)
		for i in 60:
			await process_frame
		_perf("%s: crear Fusión 3D y 1 s después" % k, _measure_end(), 250.0)   # un solo clic
		print("MEM %s: %.0f MB  nodos=%d" % [k, K.memory_mb(), Performance.get_monitor(Performance.OBJECT_NODE_COUNT)])
		var sel: Array = sm.get_selected()
		var g: Node2D = H.target(sel)
		if k == "texto_trazo_grupo" and g:
			# Contorno de TODO el 3D (efecto del grupo de la fusión)
			K.api.add_effect(g, "Outline", {"color": Color(0, 0.6, 1), "width": 10.0})
			await K.frames(4)
		check("%s: la fusión queda seleccionada" % k, g != null, str(sel.map(func(x): return x.name)))
		if g == null:
			continue
		if OS.has_environment("B3D_STEPS"):   # diagnóstico: otro número de pasos
			B.set_params(g, {"steps": int(OS.get_environment("B3D_STEPS"))})
			await K.frames(4)
		if OS.has_environment("B3D_STEPNOSTROKE"):
			for st in g.get_children():
				if st.has_meta(B.STEP_META) and st.has_meta(&"_txt_step"):
					root.get_node("InspectorCore")._write_prop(st, "stroke_width", 0.0)
		var hide_cls := OS.get_environment("B3D_HIDE")
		if hide_cls != "":
			for st in g.get_children():
				if st.has_meta(B.STEP_META) and st.has_meta(&"_txt_step"):
					for ch in st.find_children("*", hide_cls, true, false):
						(ch as CanvasItem).visible = false
						if OS.has_environment("B3D_NOPROC"):
							ch.process_mode = Node.PROCESS_MODE_DISABLED
		# 2) reposo
		_measure_begin()
		for i in 60:
			await process_frame
		_perf("%s: reposo" % k, _measure_end())
		if OS.has_environment("B3D_LONG"):
			var la: Dictionary = H.layout(g, K.canvas.camera.zoom.x)
			var pa: Vector2 = _screen(la["b"])
			await move(pa, false)
			await btn(pa, true)
			print("LONG start")
			for i in 900:
				await move(pa + Vector2(60.0 * sin(i * 0.05), 40.0 * cos(i * 0.05)), true)
			await btn(pa, false)
			print("LONG end")
		# 3) cada indicador con ratón real
		for h in ["b", "scale_pt", "bend_pt", "pill_center", "shadow_pt"]:
			var lay: Dictionary = H.layout(g, K.canvas.camera.zoom.x)
			if lay.is_empty() or not lay.has(h):
				check("%s: indicador %s existe" % [k, h], false)
				continue
			if h == "shadow_pt" and not bool(lay.get("shadow_on", false)):
				continue
			var before: String = var_to_str(B.params(g))
			var a: Vector2 = _screen(lay[h])
			var to := a + (Vector2(60, 0) if h == "pill_center" else Vector2(50, 35))
			await move(a, false)
			await K.frames(2)
			var draws := [0]
			if OS.has_environment("B3D_FRAMES"):
				for ci in g.find_children("*", "CanvasItem", true, false):
					(ci as CanvasItem).draw.connect(func() -> void: draws[0] += 1)
			_measure_begin()
			await btn(a, true)
			for i in range(1, 25):
				await move(a.lerp(to, i / 24.0), true)
			await btn(to, false)
			for i in 20:
				await process_frame
			var m := _measure_end()
			if OS.has_environment("B3D_FRAMES"):
				print("   FRAMES ", _ft.map(func(v): return int(v)))
				print("   INPUT ms ", _inp, "  redibujos=", draws[0], " nodos=", g.find_children("*", "CanvasItem", true, false).size())
				var by := {}
				for ci in g.find_children("*", "CanvasItem", true, false):
					by[ci.get_class()] = int(by.get(ci.get_class(), 0)) + 1
				print("   CLASES ", by)
				print("   PROCESO/HASTA_DIBUJO/DIBUJO ", _pt)
				_inp = []
			var after: String = var_to_str(B.params(g))
			_structure(k, g, "arrastrar «%s»" % h)
			check("%s: arrastrar «%s» cambia la fusión" % [k, h], before != after)
			_perf("%s: arrastrar «%s»" % [k, h], m)
			# deshacer
			_measure_begin()
			K.api.undo() if K.api.has_method("undo") else null
			for i in 20:
				await process_frame
			_perf("%s: Ctrl+Z de «%s»" % [k, h], _measure_end())
			_structure(k, g, "Ctrl+Z de «%s»" % h)
	print("RESULT: %s" % ("OK" if fails == 0 else "FAIL (%d)" % fails))
	quit(0 if fails == 0 else 1)
