## Contenedor (Auto Layout): tiradores en el lienzo (margen y separación,
## arrastrando con el ratón, un paso de deshacer), sección «Elemento» del
## panel con la pieza seleccionada y filas que no aplican ocultas.
extends SceneTree

var K
var api
const AL = preload("res://script_gdscript/shapes/auto_layout.gd")

func _init() -> void:
	_run.call_deferred()
	create_timer(300.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _send(ev: InputEvent) -> void:
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func drag(a: Vector2, b: Vector2) -> void:
	var m := InputEventMouseMotion.new(); m.position = a; m.global_position = a
	_send(m)
	await process_frame
	var p := InputEventMouseButton.new(); p.position = a; p.global_position = a
	p.button_index = MOUSE_BUTTON_LEFT; p.pressed = true; p.button_mask = MOUSE_BUTTON_MASK_LEFT
	_send(p)
	await process_frame
	for i in range(1, 9):
		var mm := InputEventMouseMotion.new()
		mm.position = a.lerp(b, i / 8.0); mm.global_position = mm.position
		mm.button_mask = MOUSE_BUTTON_MASK_LEFT
		_send(mm)
		await process_frame
	var r := InputEventMouseButton.new(); r.position = b; r.global_position = b
	r.button_index = MOUSE_BUTTON_LEFT; r.pressed = false
	_send(r)
	await K.frames(3)

func scr(g: Vector2) -> Vector2:
	return K.canvas.get_viewport().get_canvas_transform() * g

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://layout_handles")
	for mode in ["modern", "professional"]:
		if not await K.boot(mode):
			quit(1)
			return
		api = K.api
		var ab: Node2D = await K.artboard(Vector2(1000, 700), "Contenedor " + mode, Color.WHITE)
		await K.look_at(ab)
		await K.frames(3)
		var a = api.add_rect(Vector2(250, 300), Vector2(100, 80), 0.0, "A")
		var b = api.add_rect(Vector2(400, 300), Vector2(100, 80), 0.0, "B")
		var c = api.add_rect(Vector2(550, 300), Vector2(100, 80), 0.0, "C")
		var g = api.make_layout([a, b, c], {"mode": "row", "gap": 20.0, "padding": 24.0})
		await K.frames(4)
		K.check("%s: contenedor creado" % mode, g != null and AL.is_layout(g))
		K.canvas.switch_tool("move")
		api.select([g])
		await K.frames(4)
		var mt = K.canvas.current_tool
		mt._lyh.layout = g
		var pts: Dictionary = mt._lyh.points()
		K.check("%s: tiradores de margen y de los dos huecos" % mode, pts.has("pad") and pts.has("gap_0") and pts.has("gap_1"), str(pts.keys()))
		var z: float = K.canvas.get_viewport().get_canvas_transform().get_scale().x
		var pad0 := float(AL.params(g)["padding"])
		# Pro: el panel Contenedor flota sobre el lienzo (por diseño) y puede
		# tapar el tirador → desplazar la vista como haría el usuario
		var fl := root.find_child("layout", true, false) as Control
		if fl and fl.is_visible_in_tree() and fl.get_global_rect().has_point(scr(pts["pad"])):
			var cam: Camera2D = K.canvas.camera
			cam.position.x -= (fl.get_global_rect().end.x + 60.0 - scr(pts["pad"]).x) / z
			await K.frames(4)
			pts = mt._lyh.points()
		await drag(scr(pts["pad"]), scr(pts["pad"]) + Vector2(10.0 * z, 0))
		var pad1 := float(AL.params(g)["padding"])
		K.check("%s: arrastrar el tirador del margen lo cambia (+20)" % mode, absf(pad1 - (pad0 + 20.0)) < 1.5, "%.1f → %.1f" % [pad0, pad1])
		api.undo()
		await K.frames(3)
		K.check("%s: un Ctrl+Z devuelve el margen" % mode, absf(float(AL.params(g)["padding"]) - pad0) < 0.01)
		api.select([g])
		await K.frames(3)
		pts = mt._lyh.points()
		await create_timer(0.6).timeout   # que no cuente como doble clic
		var gap0 := float(AL.params(g)["gap"])
		await drag(scr(pts["gap_0"]), scr(pts["gap_0"]) + Vector2(15.0 * z, 0))
		var gap1 := float(AL.params(g)["gap"])
		K.check("%s: arrastrar el tirador del hueco cambia la separación" % mode, absf(gap1 - (gap0 + 15.0)) < 1.5, "%.1f → %.1f" % [gap0, gap1])
		K.check("%s: los elementos se recolocan" % mode, absf(AL.box(b).position.x - AL.box(a).end.x - gap1) < 1.0)
		await K.shot("tiradores_" + mode)
		# pieza seleccionada: sección Elemento del panel Contenedor
		api.select([b])
		await K.frames(6)
		var card: Control = root.find_child("Card_" + tr("ELEMENTO SELECCIONADO"), true, false)
		var lp: Control = root.find_child("layout", true, false)
		K.check("%s: con una pieza seleccionada, el panel muestra «Elemento»" % mode, card != null and card.is_visible_in_tree(), "%s %s" % [card, lp.visible if lp else "-"])
		var ic = root.get_node("InspectorCore")
		ic.apply("layout_item_margin", 12.0)
		await K.frames(3)
		K.check("%s: margen exterior de la pieza desde el inspector" % mode, absf(float(AL.read_prop(b, "layout_item_margin")) - 12.0) < 0.01)
		# relleno y trazo del CONTENEDOR (como un polígono): van a su fondo
		api.select([g])
		await K.frames(6)
		var props: Dictionary = ic.current_props()
		K.check("%s: el contenedor tiene relleno y trazo en el inspector" % mode, props.has("fill_color") and props.has("stroke_color") and props.has("stroke_width"), str(props.keys().filter(func(k): return String(k).begins_with("fill") or String(k).begins_with("stroke"))))
		var look: Control = root.find_child("Card_" + tr("APARIENCIA"), true, false)
		K.check("%s: el panel Contenedor muestra «Apariencia»" % mode, look != null and look.is_visible_in_tree())
		ic.apply("fill_color", Color(0.95, 0.85, 0.3))
		ic.apply("stroke_width", 3.0)
		await K.frames(3)
		var bg = AL.background(g)
		K.check("%s: dar relleno al contenedor crea su fondo con ese color y trazo" % mode, bg != null and (bg.fill_color as Color).is_equal_approx(Color(0.95, 0.85, 0.3)) and absf(float(bg.stroke_width) - 3.0) < 0.01)
		K.check("%s: el fondo abarca los elementos y el margen" % mode, bg != null and AL.box(bg).encloses(AL.box(a)) and AL.box(bg).encloses(AL.box(c)))
		api.undo()
		await K.frames(3)
		K.check("%s: deshacer el grosor" % mode, bg != null and absf(float(bg.stroke_width)) < 0.01)
		# filas que no aplican: «Columnas» oculta en modo fila
		api.select([g])
		await K.frames(6)
		var rows: Array = root.find_children("Row_layout_columns", "", true, false).filter(func(r): return r.is_visible_in_tree())
		K.check("%s: «Columnas» no se ve en modo fila" % mode, rows.is_empty(), str(rows.size()))
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
