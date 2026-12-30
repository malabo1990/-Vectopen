## DEGRADADO en un trazado Bézier cerrado, con el RATÓN: tecla G, tiradores en
## el lienzo y deshacer. El agujero del trazado no se pinta.
extends SceneTree
var K
var ab: Node2D
var api
const Settings = preload("res://script_gdscript/shapes/paths/path_settings.gd")
func _init() -> void:
	_run.call_deferred()
	create_timer(100.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))
var dx := 0.0   # en Pro el panel flota a la izquierda: todo más a la derecha
func scr(q: Vector2) -> Vector2:
	q.x += dx
	return K.canvas.get_viewport().get_canvas_transform() * (ab.global_transform * q)
func ev(p: Vector2, btn := 0, down := false) -> void:
	var e: InputEventMouse
	if btn == 0:
		e = InputEventMouseMotion.new()
		e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	else:
		e = InputEventMouseButton.new()
		e.button_index = btn
		e.pressed = down
		e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	e.position = p
	e.global_position = p
	Input.parse_input_event(e)
	Input.flush_buffered_events()
func move(p: Vector2) -> void:
	Input.warp_mouse(p)
	await K.frames(3)
	ev(p)
	await K.frames(3)
func click(p: Vector2) -> void:
	await move(p)
	ev(p, 1, true)
	await K.frames(2)
	ev(p, 1, false)
	await K.frames(5)
func drag(pts: Array) -> void:
	await move(pts[0])
	ev(pts[0], 1, true)
	await K.frames(2)
	for k in pts.size() - 1:
		for i in range(1, 11):
			ev((pts[k] as Vector2).lerp(pts[k + 1], i / 10.0), 0, true)
			await process_frame
	ev(pts[pts.size() - 1], 1, false)
	await K.frames(6)
func key(code: Key, ctrl := false) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.ctrl_pressed = ctrl
		e.pressed = down
		Input.parse_input_event(e)
		await K.frames(3)
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://ui_path_gradient")
	K.check("arranque", await K.boot("smart"))
	api = K.api
	ab = await K.artboard(Vector2(1200, 800), "Degradado")
	await K.look_at(ab, 0.8)
	root.get_node("PerformanceManager").set_idle_render(false)
	if OS.get_environment("FORCE_MODE") == "professional":
		dx = 260.0
	# un corazón Bézier con un agujero
	var c := Curve2D.new()
	c.add_point(Vector2(300 + dx, 470), Vector2(60, -60), Vector2(-60, -60))
	c.add_point(Vector2(180 + dx, 260), Vector2(0, 90), Vector2(0, -90))
	c.add_point(Vector2(300 + dx, 240), Vector2(-20, -70), Vector2(20, -70))
	c.add_point(Vector2(420 + dx, 260), Vector2(0, -90), Vector2(0, 90))
	var p: VectorPath = api.add_curve(c, true, "Corazón")
	p.fill_color = Color("e76f51")
	p.stroke_color = Color("3d1f1a")
	p.stroke_width = 6.0
	var hole := Curve2D.new()
	for q in [Vector2(280, 300), Vector2(320, 300), Vector2(320, 340), Vector2(280, 340)]:
		hole.add_point(q + Vector2(dx, 0))
	p.subpaths = [hole]
	api.select([])
	root.get_node("HistoryManager").clear()
	await K.frames(6)
	await click(scr(Vector2(230, 320)))
	K.check("se elige el trazado", api.selection() == [p], str(api.selection()))
	await key(KEY_G)
	await K.frames(8)
	K.check("la tecla G le pone un degradado", p.has_gradient_fill())
	await K.shot("1_degradado")
	var bb: Control = K.canvas.current_tool._bounding_box
	var d: Dictionary = bb._get_gradient_annotator_data()
	K.check("con sus tiradores en el lienzo", not d.is_empty())
	if not d.is_empty():
		var from: Vector2 = bb.get_global_transform_with_canvas() * (d["p1"] as Vector2)
		var was := p.fill_gradient_p1
		await drag([from, from + Vector2(-40, 90)])
		K.check("arrastrar la punta cambia la dirección", p.fill_gradient_p1.distance_to(was) > 0.1, "%s → %s" % [was, p.fill_gradient_p1])
		await K.shot("2_girado")
		await key(KEY_Z, true)
		await K.frames(6)
		K.check("y se deshace", p.fill_gradient_p1.distance_to(was) < 0.01, str(p.fill_gradient_p1))
	# un rectángulo: en Modern el selector de color borraba el degradado al nacer
	K.canvas.current_tool.is_gradient_mode = false
	var r: Node2D = api.add_rect(Vector2(620 + dx, 330), Vector2(160, 160))
	r.fill_color = Color("2a9d8f")
	await click(scr(Vector2(620, 380)))
	await key(KEY_G)
	await K.frames(8)
	K.check("y en un rectángulo también", api.selection() == [r] and r.has_gradient_fill(), str(api.selection()))
	print("RESULT: ", "PASS" if K.fails == 0 else "FAIL")
	quit(0 if K.fails == 0 else 1)
