## Color PROPIO del pincel: negro la primera vez (no el gris / azul del
## selector); seleccionar otras figuras no lo cambia; el color que elige el
## usuario con el pincel activo se recuerda (también tras volver a abrir).
extends SceneTree

var K
var api

func _init() -> void:
	_run.call_deferred()
	create_timer(240.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _send(ev: InputEvent) -> void:
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func stroke(ab: Node2D, a: Vector2, b: Vector2) -> Line2D:
	var xf: Transform2D = K.canvas.get_viewport().get_canvas_transform()
	var sa: Vector2 = xf * ab.to_global(a)
	var sb: Vector2 = xf * ab.to_global(b)
	var m := InputEventMouseMotion.new(); m.position = sa; m.global_position = sa
	_send(m)
	await process_frame
	var p := InputEventMouseButton.new(); p.position = sa; p.global_position = sa
	p.button_index = MOUSE_BUTTON_LEFT; p.pressed = true; p.button_mask = MOUSE_BUTTON_MASK_LEFT
	_send(p)
	await process_frame
	for i in range(1, 13):
		var mm := InputEventMouseMotion.new(); mm.position = sa.lerp(sb, i / 12.0); mm.global_position = mm.position
		mm.button_mask = MOUSE_BUTTON_MASK_LEFT; mm.pressure = 1.0
		_send(mm)
		await process_frame
	var r := InputEventMouseButton.new(); r.position = sb; r.global_position = sb
	r.button_index = MOUSE_BUTTON_LEFT; r.pressed = false
	_send(r)
	await K.frames(4)
	var lines: Array = ab.find_children("*", "Line2D", true, false).filter(func(l): return not String(l.name).begins_with("_"))
	return lines[-1] if not lines.is_empty() else null

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://brush_color")
	var BT = load("res://script_gdscript/tools/brushtool.gd")
	BT.brush_color = Color.BLACK   # ajustes de fábrica (run_e2e borra los .cfg)
	for mode in ["modern", "smart", "professional"]:
		if not await K.boot(mode):
			quit(1)
			return
		api = K.api
		var ab: Node2D = await K.artboard(Vector2(900, 600), "Pincel " + mode, Color.WHITE)
		await K.look_at(ab)
		var cc = root.get_node("ColorCore")
		if mode == "modern":
			# una figura GRIS seleccionada (el selector toma su color)
			var r = api.add_rect(Vector2(700, 450), Vector2(100, 80), 0.0, "Gris")
			r.fill_color = Color(0.6, 0.6, 0.6)
			api.select([r])
			await K.frames(4)
			K.canvas.switch_tool("brush")
			await K.frames(4)
			var l1 := await stroke(ab, Vector2(100, 100), Vector2(400, 150))
			K.check("modern: el primer trazo sale NEGRO (no gris ni azul)", l1 != null and (l1.default_color as Color).is_equal_approx(Color(0, 0, 0, l1.default_color.a)), str(l1.default_color if l1 else null))
			K.check("modern: el selector muestra el color del pincel", (cc.stroke_color as Color).is_equal_approx(Color.BLACK) and cc.active_target == "stroke", "%s %s" % [cc.stroke_color, cc.active_target])
			# el usuario elige rojo con el pincel activo
			api.select([])
			await K.frames(2)
			cc.set_color(Color(0.9, 0.1, 0.1), "stroke")
			await K.frames(2)
			var l2 := await stroke(ab, Vector2(100, 250), Vector2(400, 300))
			K.check("modern: elegir un color lo usa el pincel", l2 != null and absf((l2.default_color as Color).r - 0.9) < 0.02)
			# seleccionar otra figura y volver al pincel: sigue rojo
			K.canvas.switch_tool("move")
			api.select([r])
			await K.frames(3)
			K.canvas.switch_tool("brush")
			await K.frames(3)
			var l3 := await stroke(ab, Vector2(100, 400), Vector2(400, 450))
			K.check("modern: al volver al pincel recuerda el último color (rojo)", l3 != null and absf((l3.default_color as Color).r - 0.9) < 0.02, str(l3.default_color if l3 else null))
		else:
			# otra «sesión» (color de fábrica): empieza en NEGRO aunque se
			# guardara otro color (pedido del usuario: cada sesión en negro)
			BT.brush_color = Color.BLACK
			K.canvas.switch_tool("brush")
			await K.frames(3)
			var l4 := await stroke(ab, Vector2(100, 100), Vector2(400, 150))
			K.check("%s: una sesión nueva dibuja en NEGRO (no recupera el guardado)" % mode, l4 != null and (l4.default_color as Color).is_equal_approx(Color(0, 0, 0, l4.default_color.a)), str(l4.default_color if l4 else null))
		K.canvas.switch_tool("move")
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
