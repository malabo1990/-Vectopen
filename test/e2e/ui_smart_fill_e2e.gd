## RELLENO INTELIGENTE con el RATÓN: botón de la barra, clic en zonas de un
## dibujo con huecos, recolorear, arrastrar por varias, Alt para quitar,
## degradado, patrón, varios colores, «Rellenar todas», cerrar huecos y las
## zonas que siguen a la línea que se arrastra.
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
func ctl(n: String) -> Control:
	for c in root.find_children(n, "", true, false):
		if c is Control and c.is_visible_in_tree():
			return c
	return null
## Pulsa un control con el ratón (lo trae a la vista si está más abajo).
func press(n: String) -> bool:
	var c := ctl(n)
	if c == null:
		K.check("está «%s»" % n, false)
		return false
	var p := c.get_parent()
	while p and not p is ScrollContainer:
		p = p.get_parent()
	if p:
		(p as ScrollContainer).ensure_control_visible(c)
		await K.frames(3)
	await click(c.get_global_rect().get_center())
	return true
const S = preload("res://script_gdscript/shapes/fill/smart_fill.gd")
func fills() -> Array:
	return ab.find_children("*", "", true, false).filter(func(n) -> bool: return S.is_fill(n))
func on(q: Vector2) -> Node2D:
	var hit: Node2D = null
	for g in fills():
		if S.Src.covers_point(g, ab.global_transform * (q + Vector2(dx, 0))):
			hit = g
	return hit
func area(g: Node2D) -> float:
	return S.PolySet.total_area(S.PolySet.of_rings_evenodd(S.Src.PathCut.global_polys(g)))
func line(pts: Array, w := 5.0, closed := false) -> Node2D:
	var l = api.add_path(PackedVector2Array(pts.map(func(p: Vector2) -> Vector2: return p + Vector2(dx, 0))), closed)
	l.stroke_width = w
	l.stroke_color = Color("1f2937")
	if closed:
		l.fill_color = Color(0, 0, 0, 0)
	return l
func undo() -> void:
	await key(KEY_Z, true)
	await K.frames(4)
func choose(n: String, value) -> void:
	var ob := ctl(n) as OptionButton
	if ob == null:
		K.check("está «%s»" % n, false)
		return
	for i in ob.item_count:
		if ob.get_item_metadata(i) == value:
			ob.select(i)
			ob.item_selected.emit(i)
	await K.frames(5)
func tool_paint_alpha() -> float:
	return (K.canvas.current_tool.paint().get("color", Color(0, 0, 0, 0)) as Color).a
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://ui_smart_fill")
	K.check("arranque", await K.boot("smart"))
	var pro := OS.get_environment("FORCE_MODE") == "professional"
	dx = 260.0 if pro else 0.0
	api = K.api
	for k in Settings.DEFAULTS:
		Settings.store(k, Settings.DEFAULTS[k])
	ab = await K.artboard(Vector2(1200, 800), "Zonas")
	await K.look_at(ab, 0.8)
	root.get_node("PerformanceManager").set_idle_render(false)
	# una casa a línea: la pared no llega al suelo (hueco de 9) y el tejado
	# no llega a la pared (hueco de 6)
	var ground = line([Vector2(60, 560), Vector2(560, 560)])
	var walls = line([Vector2(120, 551), Vector2(120, 300), Vector2(440, 300), Vector2(440, 560)])
	line([Vector2(90, 306), Vector2(280, 150), Vector2(470, 306)])
	line([Vector2(120, 300), Vector2(90, 306)])
	line([Vector2(440, 300), Vector2(470, 306)])
	line([Vector2(240, 560), Vector2(240, 430), Vector2(320, 430), Vector2(320, 560)])
	line([Vector2(160, 350), Vector2(220, 350), Vector2(220, 405), Vector2(160, 405)], 4.0, true)
	line([Vector2(190, 344), Vector2(190, 411)], 3.0)
	api.select([])
	root.get_node("HistoryManager").clear()
	root.get_node("ColorCore").set_color(Color("e9b872"), "fill")
	await K.frames(4)
	var btn: Control = null
	for c in root.find_children("*", "Button", true, false):
		if (c as Control).is_visible_in_tree() and String(c.tooltip_text).contains("(K)"):
			btn = c
	K.check("hay un botón del cubo en la barra", btn != null)
	if btn:
		await click(btn.get_global_rect().get_center())
	var tool = K.canvas.current_tool
	K.check("el botón activa la herramienta", tool.get_class_name() == "SmartFillTool", tool.get_class_name())
	await K.frames(8)
	K.check("y se abre su panel", ctl("Kinds") != null)
	await move(scr(Vector2(300, 370)))
	K.check("al pasar por encima se marca la zona", tool._hover >= 0)
	await K.shot("1_zonas")
	await click(scr(Vector2(380, 400)))
	var wall := on(Vector2(380, 400))
	K.check("un clic pinta la pared aunque no llegue al suelo", wall != null and fills().size() == 1, str(fills()))
	if wall == null:
		print("RESULT: FAIL")
		quit(1)
		return
	K.check("con el color elegido", wall.fill_color.is_equal_approx(Color("e9b872")), str(wall.fill_color))
	K.check("debajo de las líneas", wall.get_index() < ground.get_index())
	K.check("sin tocar el dibujo", walls.curve.point_count == 4)
	K.check("la puerta y la ventana quedan fuera", on(Vector2(280, 500)) == null and on(Vector2(175, 380)) == null)
	# recolorear
	root.get_node("ColorCore").set_color(Color("c8553d"), "fill")
	await click(scr(Vector2(380, 480)))
	K.check("otro clic cambia el color, no apila", fills().size() == 1 and wall.fill_color.is_equal_approx(Color("c8553d")))
	await undo()
	K.check("Ctrl+Z devuelve el color", wall.fill_color.is_equal_approx(Color("e9b872")), str(wall.fill_color))
	# arrastrar por varias: tejado → pared → puerta
	root.get_node("ColorCore").set_color(Color("7fb069"), "fill")
	await drag([scr(Vector2(280, 230)), scr(Vector2(280, 500))])
	K.check("arrastrando se pintan el tejado, la pared y la puerta", fills().size() == 3, str(fills()))
	await K.shot("2_arrastre")
	await undo()
	K.check("en un solo paso", fills().size() == 1, str(fills()))
	# Alt quita
	var alt := InputEventMouseButton.new()
	for down in [true, false]:
		alt = InputEventMouseButton.new()
		alt.button_index = MOUSE_BUTTON_LEFT
		alt.pressed = down
		alt.alt_pressed = true
		alt.position = scr(Vector2(380, 400))
		alt.global_position = alt.position
		Input.parse_input_event(alt)
		await K.frames(4)
	K.check("Alt+clic lo quita", fills().is_empty(), str(fills()))
	await undo()
	K.check("y vuelve al deshacer", fills().size() == 1)
	# degradado y patrón
	await press("Kind_gradient")
	await K.frames(4)
	await click(scr(Vector2(280, 240)))
	var roof := on(Vector2(280, 240))
	K.check("el tejado, con degradado", roof != null and roof.has_gradient_fill())
	await press("Kind_pattern")
	await K.frames(4)
	await click(scr(Vector2(280, 500)))
	var door := on(Vector2(280, 500))
	K.check("la puerta, con patrón", door != null and not S.Patterns.fill_of(door).is_empty())
	await move(scr(Vector2(700, 200)))
	await K.shot("3_degradado_patron")
	# todas, con varios colores
	await press("Kind_palette")
	await K.frames(4)
	K.check("se ven los colores de la armonía", ctl("Swatches") != null and ctl("Swatches").get_child_count() >= 5)
	await press("FillAll")
	await K.frames(6)
	K.check("«Rellenar todas» completa las que faltan", fills().size() >= 5, str(fills().size()))
	K.check("y respeta las pintadas", roof.has_gradient_fill() and not S.Patterns.fill_of(door).is_empty())
	await K.shot("4_todas")
	# fuera no hay zona
	var before := fills().size()
	await click(scr(Vector2(700, 200)))
	K.check("un clic fuera no pinta nada", fills().size() == before)
	# huecos: con «Exacto» la pared deja de ser una zona
	await choose("SF_fill_mode", "exact")
	K.check("con «Exacto» no se salta ningún hueco", (tool.map()["links"] as Array).is_empty())
	K.check("y la pared ya no es una zona", tool.region_at(K.canvas.get_canvas_transform().affine_inverse() * scr(Vector2(380, 400))) < 0)
	await choose("SF_fill_mode", "medium")
	K.check("con «Mediano», sí", (tool.map()["links"] as Array).size() >= 1)
	await press("CloseGaps")
	await K.frames(6)
	await choose("SF_fill_mode", "exact")
	K.check("«Cerrar los huecos de verdad» alarga las líneas", tool.region_at(K.canvas.get_canvas_transform().affine_inverse() * scr(Vector2(380, 400))) >= 0)
	await undo()
	# Esc y arrastrar una línea: la zona la sigue
	await key(KEY_ESCAPE)
	K.check("Esc vuelve a Mover", K.canvas.current_tool.get_class_name() == "MoveTool")
	var was := area(wall)
	await click(scr(Vector2(500, 560)))
	await K.frames(6)
	K.check("se elige la línea del suelo, no el relleno", api.selection() == [ground], str(api.selection()))
	var a := scr(Vector2(500, 560))
	await move(a)
	ev(a, 1, true)
	await K.frames(2)
	for i in range(1, 11):
		ev(a + Vector2(0, -4.0 * i), 0, true)
		await process_frame
	await K.frames(4)
	var mid := area(wall)
	ev(a + Vector2(0, -40), 1, false)
	await K.frames(8)
	K.check("la pared sigue al suelo mientras se arrastra", mid < was - 3000.0, "%.0f → %.0f" % [was, mid])
	K.check("y al soltar", area(wall) < was - 3000.0 and S.is_live(wall), "%.0f → %.0f" % [was, area(wall)])
	await K.shot("5_sigue")
	await undo()
	K.check("al deshacer vuelve", absf(area(wall) - was) < 50.0, "%.0f → %.0f" % [was, area(wall)])
	# el relleno se elige y se borra solo
	api.select([])
	await click(scr(Vector2(400, 470)))
	K.check("con Mover se elige el relleno", api.selection() == [wall], str(api.selection()))
	await key(KEY_DELETE)
	K.check("y se borra sin tocar las líneas", not wall.is_inside_tree() and walls.is_inside_tree())
	await undo()
	# la tecla K
	api.select([ground])
	await K.frames(10)
	await key(KEY_K)
	K.check("la tecla K lo activa", K.canvas.current_tool.get_class_name() == "SmartFillTool")
	K.check("con un color que se ve, aunque antes hubiera una línea elegida", tool_paint_alpha() > 0.9, str(tool_paint_alpha()))
	for k in Settings.DEFAULTS:
		Settings.store(k, Settings.DEFAULTS[k])
	print("RESULT: ", "PASS" if K.fails == 0 else "FAIL")
	quit(0 if K.fails == 0 else 1)
