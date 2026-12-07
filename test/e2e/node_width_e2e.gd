# =============================================================================
# GROSOR POR NODO: con la herramienta de nodos y nodos seleccionados,
# Mayús + arrastrar cambia el grosor SOLO en esos nodos (perfil de grosor);
# un Ctrl+Z lo deshace entero. Con Ctrl+Mayús, igual. Mide el coste.
# =============================================================================
extends SceneTree

var K
const SP = preload("res://script_gdscript/shapes/stroke_profile.gd")

func _init() -> void:
	_run.call_deferred()
	create_timer(300.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func send(ev: InputEvent) -> void:
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func mb(p: Vector2, down: bool, shift := true, ctrl := false) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.position = p
	e.global_position = p
	e.shift_pressed = shift
	e.ctrl_pressed = ctrl
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	send(e)

func mm(p: Vector2, shift := true, ctrl := false) -> void:
	var e := InputEventMouseMotion.new()
	e.position = p
	e.global_position = p
	e.shift_pressed = shift
	e.ctrl_pressed = ctrl
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	send(e)

func drag(from: Vector2, delta: Vector2, ctrl := false) -> float:
	mm(from, true, ctrl)
	await K.frames(1)
	mb(from, true, true, ctrl)
	await K.frames(1)
	var t0 := Time.get_ticks_usec()
	for i in range(1, 21):
		mm(from + delta * (i / 20.0), true, ctrl)
		await process_frame
	var ms := (Time.get_ticks_usec() - t0) / 1000.0 / 20.0
	mb(from + delta, false, true, ctrl)
	await K.frames(3)
	return ms

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://node_width")
	if not await K.boot("modern"):
		quit(1)
		return
	var api = K.api
	var ab: Node2D = await K.artboard(Vector2(1000, 700), "Nodos", Color.WHITE)
	await K.look_at(ab, 0.8)
	var p = api.add_path(PackedVector2Array([Vector2(150, 350), Vector2(400, 250), Vector2(650, 450), Vector2(850, 350)]), false, "Onda")
	api.set_props(p, {"stroke_width": 10.0, "stroke_color": Color("#3b1d63"), "fill_color": Color(0, 0, 0, 0)})
	api.select([p])
	await K.frames(4)
	K.canvas.switch_tool("node")
	await K.frames(3)
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	root.get_node("PerformanceManager").set_idle_render(false)
	var tool = K.canvas.current_tool
	tool.edit_path = p
	tool.selected_nodes.clear()
	tool.selected_nodes.append(1)
	await K.frames(3)
	var vp: Transform2D = K.canvas.get_viewport().get_canvas_transform()
	var start: Vector2 = vp * p.to_global(Vector2(500, 330))   # sobre el trazo, lejos de los nodos
	var ms := await drag(start, Vector2(160, -60))
	print("BENCH ms_por_movimiento=%.2f" % ms)
	var prof: PackedVector2Array = SP.normalize(p.stroke_profile)
	var ts = load("res://script_gdscript/tools/stroke_width_gesture.gd").node_ts(p)
	K.check("se crea un perfil de grosor", prof.size() >= 3, str(prof))
	var w1 := SP.sample(prof, ts[1]) * float(p.stroke_width)
	var w0 := SP.sample(prof, 0.0) * float(p.stroke_width)
	var w3 := SP.sample(prof, 1.0) * float(p.stroke_width)
	K.check("el nodo seleccionado engorda (sin pasarse)", w1 > 18.0 and w1 < 200.0, "%.1f px" % w1)
	K.check("los demás nodos conservan su grosor (10 px)", absf(w0 - 10.0) < 0.6 and absf(w3 - 10.0) < 0.6, "%.1f / %.1f" % [w0, w3])
	K.check("cada movimiento es rápido (< 8 ms)", ms < 8.0, "%.2f ms" % ms)
	await K.shot("grosor_nodo")
	api.undo()
	await K.frames(3)
	K.check("un Ctrl+Z lo deshace entero", SP.is_uniform(p.stroke_profile) and is_equal_approx(float(p.stroke_width), 10.0),
		"%s · %.1f" % [p.stroke_profile, p.stroke_width])
	# Ctrl + Mayús hace lo mismo; adelgazar el nodo 2
	tool.selected_nodes.clear()
	tool.selected_nodes.append(2)
	await drag(start, Vector2(-120, 40), true)
	prof = SP.normalize(p.stroke_profile)
	var w2 := SP.sample(prof, ts[2]) * float(p.stroke_width)
	K.check("Ctrl+Mayús adelgaza el nodo 2", w2 < 6.0 and w2 > 0.0, "%.1f px" % w2)
	# sin nodos seleccionados, Mayús+arrastrar cambia el trazo entero (como antes)
	api.undo()
	await K.frames(2)
	# Sin nodos seleccionados (pedido del usuario): sobre el TRAZO = grosor
	# EXACTAMENTE en ese punto (herramienta de ancho); fuera del trazo pero
	# dentro de la figura = grosor de todo el trazo, como siempre.
	tool.selected_nodes.clear()
	root.get_node("HistoryManager").undo()
	await K.frames(3)
	var prof_before: PackedVector2Array = SP.normalize(p.stroke_profile)
	await drag(start, Vector2(0, 40))
	var here := false
	var t_start: float = load("res://script_gdscript/tools/width_engine.gd").project(
		load("res://script_gdscript/tools/width_engine.gd").axis(p)["pts"], Vector2(500, 330)).get("t", -1.0)
	for q in SP.normalize(p.stroke_profile):
		if absf(q.x - t_start) < 0.03:
			here = true
	K.check("sin nodos, sobre el trazo: grosor EXACTAMENTE en ese punto", here and SP.normalize(p.stroke_profile) != prof_before,
		"%s · t=%.3f" % [p.stroke_profile, t_start])
	root.get_node("HistoryManager").undo()
	await K.frames(3)
	var off: Vector2 = vp * p.to_global(Vector2(500, 380))   # dentro de la figura, fuera del trazo
	var w_before := float(p.stroke_width)
	await drag(off, Vector2(100, 0))
	K.check("sin nodos, fuera del trazo: grosor de todo el trazo, sin perfil", SP.is_uniform(p.stroke_profile) and float(p.stroke_width) > w_before + 1.0,
		"%s · %.1f" % [p.stroke_profile, p.stroke_width])
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
