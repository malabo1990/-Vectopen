# =============================================================================
# PETICIONES DE UI (2026-12-01), con la interfaz real en Smart:
#   · «Insertar tabla» ya no está en el menú contextual (está en panel Texto);
#   · panel Teclado: letra base como Capas (11) y selector de esquema
#     (Vectopen / Affinity / Illustrator / Inkscape) que cambia las teclas;
#   · selector de color: Relleno / Trazo (como Pro); elegir Trazo y un color
#     pinta el TRAZO de la figura; ⇄ intercambia;
#   · pincel: «Relleno vectorial al terminar» → el trazo queda como figura
#     rellena; botón para convertir los seleccionados.
# =============================================================================
extends SceneTree

var K
var api

func _init() -> void:
	_run.call_deferred()
	create_timer(500.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func mouse(p: Vector2, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.position = p
	ev.global_position = p
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	Input.parse_input_event(ev)

func click(c: Control) -> void:
	var p := c.get_global_rect().get_center()
	var mm := InputEventMouseMotion.new()
	mm.position = p
	mm.global_position = p
	Input.parse_input_event(mm)
	await K.frames(1)
	mouse(p, true)
	await K.frames(1)
	mouse(p, false)
	await K.frames(4)

func visible_node(nm: String, type := "") -> Node:
	for n in root.find_children(nm, type, true, false):
		if (n as CanvasItem).is_visible_in_tree():
			return n
	return null

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://peticiones_ui")
	if not await K.boot("smart"):
		quit(1)
		return
	api = K.api
	var ab: Node2D = await K.artboard(Vector2(1000, 700), "Peticiones", Color.WHITE)
	await K.look_at(ab, 0.7)
	# ── tabla fuera del menú contextual ──
	var extras := load("res://script_gdscript/ui/smart_menu_extras.gd")
	var ids: Array = (extras._ITEMS as Array).map(func(it): return String(it[1]))
	K.check("«Insertar tabla» ya no está en el menú contextual", not ("insert_table" in ids))
	# ── selector de color: relleno / trazo ──
	var r = api.add_rect(Vector2(300, 300), Vector2(240, 160), 0.0, "Caja")
	r.stroke_width = 6.0
	api.select([r])
	await K.frames(4)
	root.get_node("GlobalEvents").emit_safe("request_floating_panel", "pickr_color_windows")
	await K.frames(10)
	var sw: Control = visible_node("FillStrokeSwatches")
	K.check("selector de color de Smart con Relleno / Trazo", sw != null)
	if sw:
		await click(sw.get("stroke_sw"))
		var cc = root.get_node("ColorCore")
		K.check("clic en Trazo → el color va al trazo", String(cc.active_target) == "stroke", String(cc.active_target))
		cc.set_color(Color(0.9, 0.1, 0.1))
		await K.frames(3)
		K.check("el trazo de la figura cambia de color", (r.stroke_color as Color).is_equal_approx(Color(0.9, 0.1, 0.1)), str(r.stroke_color))
		var f0: Color = r.fill_color
		await click(sw.find_child("Swap", true, false))
		K.check("⇄ intercambia relleno y trazo", (r.fill_color as Color).is_equal_approx(Color(0.9, 0.1, 0.1)) and (r.stroke_color as Color).is_equal_approx(f0), "%s / %s" % [r.fill_color, r.stroke_color])
		await K.shot("color_relleno_trazo")
		await click(sw.get("fill_sw"))
	root.get_node("GlobalEvents").emit_safe("request_floating_panel", "pickr_color_windows")
	await K.frames(4)
	# ── teclado: tamaño de letra y esquemas ──
	var kb: Control = null
	for n in root.find_children("*", "PanelContainer", true, false):
		var s: Script = n.get_script()
		if s and String(s.resource_path).ends_with("InputConfigPanel.gd"):
			kb = n
	K.check("panel Teclado existe", kb != null)
	if kb:
		kb.visible = true
		kb.call("ensure_built")
		await K.frames(6)
		K.check("panel Teclado con la letra de Capas (11)", kb.theme != null and kb.theme.default_font_size == 11, str(kb.theme.default_font_size if kb.theme else -1))
		var opt: OptionButton = kb.find_child("Scheme", true, false)
		K.check("selector de esquema con 4 opciones", opt != null and opt.item_count == 4, str(opt.item_count if opt else 0))
		if opt:
			var ill := -1
			for i in opt.item_count:
				if String(opt.get_item_metadata(i)) == "illustrator":
					ill = i
			opt.select(ill)
			opt.item_selected.emit(ill)
			await K.frames(3)
			var keys: Array = InputMap.action_get_events("tool_ellipse").map(func(e): return (e as InputEventKey).keycode if e is InputEventKey else 0)
			K.check("esquema Illustrator: elipse con L", KEY_L in keys, str(keys))
			await K.shot("teclado_illustrator")
			for i in opt.item_count:
				if String(opt.get_item_metadata(i)) == "vectopen":
					opt.select(i)
					opt.item_selected.emit(i)
			await K.frames(3)
		kb.visible = false
	# ── pincel: relleno vectorial ──
	var BT = load("res://script_gdscript/tools/brushtool.gd")
	BT.auto_fill = true
	var before := ab.get_children().size()
	K.canvas.switch_tool("brush")
	await K.frames(4)
	var vp: Transform2D = K.canvas.get_viewport().get_canvas_transform()
	var a: Vector2 = vp * ab.to_global(Vector2(600, 450))
	var mm := InputEventMouseMotion.new()
	mm.position = a
	mm.global_position = a
	Input.parse_input_event(mm)
	await K.frames(2)
	mouse(a, true)
	await K.frames(1)
	for i in range(1, 20):
		var m2 := InputEventMouseMotion.new()
		m2.position = a + Vector2(i * 9, sin(i * 0.5) * 25)
		m2.global_position = m2.position
		m2.relative = Vector2(9, 0)
		m2.button_mask = MOUSE_BUTTON_MASK_LEFT
		m2.pressure = 1.0
		Input.parse_input_event(m2)
		await process_frame
	mouse(a + Vector2(171, 0), false)
	await K.frames(8)
	var news: Array = ab.get_children().slice(before)
	var lines := news.filter(func(n): return n is Line2D)
	var fills := news.filter(func(n): return n is Path2D)
	K.check("pincel con «relleno al terminar» → figura rellena, sin trazo suelto", fills.size() >= 1 and lines.is_empty(), "%d trazados, %d líneas" % [fills.size(), lines.size()])
	await K.shot("pincel_relleno")
	api.undo()
	await K.frames(4)
	K.check("un Ctrl+Z quita el dibujo entero", ab.get_children().size() == before, "%d → %d" % [before, ab.get_children().size()])
	BT.auto_fill = false
	K.canvas.switch_tool("move")
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
