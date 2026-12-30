## TRAZADOS con el RATÓN: Recortar (clic, arrastre, puntas sueltas), Unión
## inteligente con la pluma y el pincel, y Simplificar / Desplazar con vista
## previa desde el panel «Bézier y nodos». Cada paso se deshace.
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
func paths() -> Array:
	return api.page_paths(ab)
func line(a: Vector2, b: Vector2, n := "L"):
	a.x += dx
	b.x += dx
	var l = api.add_path(PackedVector2Array([a, b]), false, n)
	l.stroke_width = 4.0
	l.stroke_color = Color("1f2937")
	return l
func wipe() -> void:
	api.select([])
	for n in paths():
		n.free()
	root.get_node("HistoryManager").clear()
	await K.frames(3)
func undo() -> void:
	await key(KEY_Z, true)
	await K.frames(3)
func preview():
	return K.canvas.get_node_or_null("PathPreview")
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://ui_path_tools")
	K.check("arranque", await K.boot("smart"))
	dx = 260.0 if OS.get_environment("FORCE_MODE") == "professional" else 0.0
	api = K.api
	for k in Settings.DEFAULTS:
		Settings.store(k, Settings.DEFAULTS[k])
	ab = await K.artboard(Vector2(1200, 800), "Trazados")
	await K.look_at(ab, 0.8)
	root.get_node("PerformanceManager").set_idle_render(false)
	root.get_node("GlobalEvents").emit_safe("request_tool_panel", "bezier")
	await K.frames(8)
	# ── RECORTAR ──
	line(Vector2(100, 200), Vector2(500, 200), "H")
	line(Vector2(200, 100), Vector2(200, 300), "A")
	line(Vector2(400, 100), Vector2(400, 300), "B")
	api.select([])
	root.get_node("HistoryManager").clear()
	await press("Tool_trim")
	var tool = K.canvas.current_tool
	K.check("la herramienta Recortar está activa", tool.get_class_name() == "TrimTool")
	await move(scr(Vector2(300, 203)))
	K.check("al pasar por encima se marca el tramo", tool._hover.size() == 2 and tool._lines.size() == 1, str(tool._lines))
	await K.shot("1_recortar_marca")
	await click(scr(Vector2(300, 203)))
	K.check("un clic quita el tramo entre los dos cruces", paths().size() == 4, str(paths()))
	await undo()
	K.check("un Ctrl+Z lo devuelve", paths().size() == 3, str(paths()))
	await drag([scr(Vector2(130, 170)), scr(Vector2(130, 240)), scr(Vector2(180, 260)), scr(Vector2(230, 260))])
	K.check("arrastrando se quitan varias puntas y la esquina queda unida", paths().size() == 2, str(paths()))
	await K.shot("2_recortar_esquina")
	await undo()
	K.check("el arrastre es un solo paso", paths().size() == 3, str(paths()))
	await click(scr(Vector2(300, 400)))
	K.check("un clic en vacío no toca nada", paths().size() == 3)
	await key(KEY_ESCAPE)
	K.check("Esc vuelve a Mover", K.canvas.current_tool.get_class_name() == "MoveTool")
	# ── PUNTAS SUELTAS (una almohadilla → un marco cerrado) ──
	line(Vector2(100, 270), Vector2(500, 270), "C")
	await K.frames(3)
	api.select(paths())
	await K.frames(16)
	await press("TrimEnds")
	K.check("las puntas sueltas se van de una vez y queda un marco cerrado", paths().size() == 1 and paths()[0].closed and paths()[0].curve.point_count == 4, str(paths()))
	await K.shot("3_puntas_sueltas")
	await undo()
	K.check("y se deshace en un paso", paths().size() == 4)
	# ── UNIÓN INTELIGENTE con la pluma ──
	await wipe()
	var base = line(Vector2(100, 300), Vector2(450, 300), "Base")
	base.stroke_color = Color.RED
	await press("JoinOn")
	K.check("el interruptor la enciende", Settings.value("join_on") and ctl("JoinReach") != null)
	K.canvas.switch_tool("bezier")
	await K.frames(4)
	root.get_node("HistoryManager").clear()
	await click(scr(Vector2(420, 100)))
	await click(scr(Vector2(420, 330)))
	await key(KEY_ENTER)
	await K.frames(4)
	var ps := paths()
	K.check("la pluma: sobra la punta y queda una esquina", ps.size() == 1 and ps[0].curve.point_count == 3 and ps[0].stroke_color == Color.RED, str(ps))
	await K.shot("4_union_pluma")
	await undo()
	K.check("Ctrl+Z deja el trazo suelto", paths().size() == 2, str(paths()))
	await undo()
	K.check("otro Ctrl+Z quita el trazo", paths().size() == 1, str(paths()))
	# apagada: no toca nada
	Settings.store("join_on", false)
	await click(scr(Vector2(420, 100)))
	await click(scr(Vector2(420, 330)))
	await key(KEY_ENTER)
	K.check("apagada, el trazo se queda como se dibujó", paths().size() == 2, str(paths()))
	# ── UNIÓN con el pincel ──
	await wipe()
	Settings.store("join_on", true)
	K.canvas.switch_tool("brush")
	await K.frames(6)
	await drag([scr(Vector2(100, 500)), scr(Vector2(420, 500))])
	await drag([scr(Vector2(400, 350)), scr(Vector2(400, 520))])
	K.check("el pincel: dos trazos cruzados quedan en uno", paths().size() == 1 and paths()[0] is Line2D, str(paths()))
	await K.shot("5_union_pincel")
	Settings.store("join_on", false)
	K.canvas.switch_tool("move")
	# ── SIMPLIFICAR ──
	await wipe()
	var c := Curve2D.new()
	for i in 80:
		var x := i * 6.0
		c.add_point(Vector2(100 + dx + x, 300 + sin(x * 0.02) * 90.0 + sin(x * 1.7) * 0.8))
	var w = api.add_path(PackedVector2Array([Vector2.ZERO, Vector2.ONE]), false, "Mano")
	w.position = Vector2.ZERO
	w.curve = c
	w.stroke_width = 3.0
	root.get_node("HistoryManager").clear()
	root.get_node("GlobalEvents").emit_safe("request_tool_panel", "bezier")
	api.select([w])
	await K.frames(8)
	await press("Tab_simplify")
	await K.frames(20)
	var pv = preview()
	K.check("vista previa: nodos de ahora y del resultado", pv and pv.visible and pv._old.size() == 80 and pv._new.size() >= 3 and pv._new.size() < 20, str([pv._old.size(), pv._new.size()] if pv else []))
	K.check("el original no cambia hasta aplicar", w.curve.point_count == 80)
	K.check("dice cuántos nodos quedan", ctl("SimplifyInfo") and (ctl("SimplifyInfo") as Label).text.contains("80"), (ctl("SimplifyInfo") as Label).text)
	await K.shot("6_simplificar")
	var n1: int = pv._new.size()
	await press("Mode_light")
	await K.frames(20)
	K.check("«Ligero» deja más nodos que «Equilibrado»", pv._new.size() >= n1, "%d %d" % [pv._new.size(), n1])
	await press("Mode_balanced")
	await K.frames(20)
	await press("SimplifyApply")
	K.check("aplicar deja los de la vista previa", w.curve.point_count == n1, "%d %d" % [w.curve.point_count, n1])
	K.check("y quita la vista previa", not pv.visible)
	await undo()
	K.check("se deshace", w.curve.point_count == 80)
	# ── DESPLAZAR ──
	await wipe()
	var r = api.add_rect(Vector2(300 + dx, 350), Vector2(240, 160))
	r.fill_color = Color("f59e0b")
	root.get_node("HistoryManager").clear()
	api.select([r])
	await K.frames(4)
	await press("Tab_offset")
	await K.frames(20)
	K.check("vista previa del contorno", pv.visible and pv._lines.size() == 1 and pv._new.size() == 8, str(pv._new.size()))
	K.check("en una figura cerrada: fuera o dentro", ctl("Dir_out") != null and ctl("Dir_left") == null)
	await K.shot("7_desplazar")
	await press("Dir_in")
	await K.frames(10)
	K.check("dentro: más pequeño, con esquinas vivas", pv._new.size() == 4)
	await press("Dir_out")
	await K.frames(10)
	await press("OffsetMake")
	K.check("crea un trazado independiente", paths().size() == 2 and paths()[0] is VectorPath and paths()[0].curve.point_count == 8, str(paths()))
	await K.shot("8_desplazado")
	await undo()
	K.check("se deshace", paths().size() == 1)
	api.select([r])
	await K.frames(4)
	await press("Tab_offset")
	await K.frames(10)
	await press("OffsetLive")
	K.check("en vivo: el objeto lleva el efecto", r.effects.size() == 1 and r.effects[0]["type"] == "Offset Path" and is_equal_approx(r.effects[0]["distance"], 10.0), str(r.effects))
	await K.shot("9_en_vivo")
	await undo()
	K.check("y se deshace", r.effects.is_empty())
	# línea abierta: a un lado
	var o = line(Vector2(100, 600), Vector2(400, 600), "Abierta")
	api.select([o])
	await K.frames(4)
	await press("Tab_offset")
	await K.frames(10)
	K.check("en una línea: los dos lados, izquierda o derecha", ctl("Dir_left") != null and ctl("Dir_out") == null)
	await press("Dir_right")
	await K.frames(10)
	K.check("a la derecha: una línea paralela", pv._new.size() == 2, str(pv._new))
	await K.shot("10_paralela")
	await press("OffsetLive")
	K.check("en vivo, a la derecha: sigue siendo una línea", o.effects.size() == 1 and int(o.effects[0]["side"]) == 2, str(o.effects))
	if OS.get_environment("FORCE_MODE") == "professional":
		for n in root.find_children("*", "", true, false):
			if n.get_script() and String(n.get_script().resource_path).ends_with("pro_studio.gd"):
				n._select_tab_b(2)
	else:
		root.get_node("GlobalEvents").emit_safe("request_floating_panel", "panel__effects")
	await K.frames(12)
	K.check("la tarjeta del efecto ofrece el lado en una línea", ctl("Row_side") != null and ctl("Row_miter") == null)
	if ctl("Row_side"):
		await K.shot("11_tarjeta_efecto")
	api.select([r])
	await K.frames(6)
	await press("Tab_offset")
	(ctl("Join") as OptionButton).select(0)
	(ctl("Join") as OptionButton).item_selected.emit(0)
	await K.frames(6)
	K.check("con unión en ángulo aparece su límite", ctl("MiterLimit") != null)
	await press("OffsetLive")
	await K.frames(12)
	K.check("y en una figura cerrada, no; con pico, su límite", ctl("Row_side") == null and ctl("Row_miter") != null, str([ctl("Row_side"), ctl("Row_miter"), r.effects, api.selection().size()]))
	for k in Settings.DEFAULTS:
		Settings.store(k, Settings.DEFAULTS[k])
	print("RESULT: ", "PASS" if K.fails == 0 else "FAIL")
	quit(0 if K.fails == 0 else 1)
