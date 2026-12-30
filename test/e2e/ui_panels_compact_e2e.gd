## PANELES COMPACTOS con el RATÓN (Bézier, Pincel, Texto, Relleno inteligente):
## alto máximo, ningún texto cortado en 10 idiomas, interruptores del lado
## correcto en árabe, y «Cerrado» y «Grosor» con su deshacer.
extends SceneTree
var K
var ab: Node2D
var api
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
func panel(n: String) -> Control:
	for c in root.find_children(n, "Control", true, false):
		if c is PanelContainer and c.is_visible_in_tree() and c.size.x > 60:
			return c
	return null
func open(n: String) -> Control:
	root.get_node("GlobalEvents").emit_safe("request_tool_panel", n)
	await K.frames(20)
	return panel(n)

## Textos que piden más ancho del que tienen.
func cut(p: Control) -> Array:
	var out := []
	for c in p.find_children("*", "Control", true, false):
		if not (c is Button or c is Label) or not c.is_visible_in_tree() or c.text == "" or (c is Label and c.autowrap_mode != TextServer.AUTOWRAP_OFF):
			continue
		var t: String = c.tr(c.text) if c.can_auto_translate() else c.text
		var need: float = c.get_theme_font("font").get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, c.get_theme_font_size("font_size")).x
		var space: float = c.size.x
		if c is Button:
			var sb: StyleBox = c.get_theme_stylebox("normal")
			space -= sb.get_margin(SIDE_LEFT) + sb.get_margin(SIDE_RIGHT)
			if c is CheckBox:
				space -= 34.0
			elif c.icon and c.vertical_icon_alignment == VERTICAL_ALIGNMENT_CENTER:
				space -= c.icon.get_width() + c.get_theme_constant("h_separation")
			if c.has_node("Sample"):
				space = c.size.x * c.get_node("Sample").anchor_left - 4.0
		if need > space + 0.6:
			out.append("%s (%d de %d)" % [t, need, space])
	return out

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://panels_compact")
	var mode := OS.get_environment("FORCE_MODE")
	if mode == "":
		mode = "smart"
	await K.boot(mode)
	api = K.api
	dx = 250.0 if mode == "professional" else 0.0
	root.get_node("PerformanceManager").set_idle_render(false)
	ab = await K.artboard(Vector2(900, 600), "Paneles")
	await K.look_at(ab, 0.6)
	var path: Path2D = api.add_path(PackedVector2Array([Vector2(300, 200), Vector2(400, 350), Vector2(550, 220)]), false)
	var tx: Node2D = api.add_text(Vector2(450, 420), "Hola", 40, Color.BLACK)
	# alto de antes: 723 / 792 / 561 / 399 (Modern 869 / 1039 / — / —)
	var most := {"bezier": 520.0, "brush": 610.0, "text": 540.0, "smartfill": 250.0}
	if mode == "modern":
		most = {"bezier": 670.0, "brush": 860.0, "text": 560.0, "smartfill": 330.0}
	for n in most:
		api.select([path] if n == "bezier" else [tx] if n == "text" else [])
		var p := await open(n)
		K.check("%s: se abre" % n, p != null)
		if p == null:
			continue
		K.check("%s: compacto" % n, p.size.y <= most[n], "%d px" % p.size.y)
		await K.shot(n + "_" + mode)
		var bad := []
		for l in ["en", "fr", "de", "pt", "ru", "zh", "ja", "ar", "hi", "es"]:
			TranslationServer.set_locale(l)
			await K.frames(6)
			for t in cut(p):
				bad.append(l + ": " + t)
			if l == "ar" and n == "bezier":
				var sw: CheckBox = ctl("PathClosed")
				K.check("en árabe el interruptor pasa a la izquierda", sw.layout_direction == Control.LAYOUT_DIRECTION_LTR and sw.text_direction == Control.TEXT_DIRECTION_RTL)
		K.check("%s: ningún texto cortado en 10 idiomas" % n, bad.is_empty(), str(bad))
	var sw2: CheckBox = null
	# Cerrado y Grosor, con el ratón y con deshacer
	api.select([path])
	await open("bezier")
	await click(scr(Vector2(400, 350)))
	K.check("el trazado elegido llega al panel", ctl("Status") and (ctl("Status") as Label).text.begins_with("3"), (ctl("Status") as Label).text if ctl("Status") else "-")
	K.check("nada repetido: un solo «Simplificar»", panel("bezier").find_children("*", "Button", true, false).filter(func(b) -> bool: return b.text == "Simplificar" and b.is_visible_in_tree()).size() == 1)
	sw2 = ctl("PathClosed")
	await press("PathClosed")
	K.check("«Cerrado» cierra el trazado", path.closed and sw2.button_pressed)
	api.undo()
	await K.frames(20)
	K.check("deshacer lo abre y apaga el interruptor", not path.closed and not sw2.button_pressed)
	var w0: float = path.stroke_width
	var f: NumericField = panel("bezier")._spin_stroke_width
	var c := f.get_global_rect().get_center()
	await drag([c, c + Vector2(30, 0), c + Vector2(60, 0)])
	K.check("arrastrar «Grosor» lo cambia", path.stroke_width > w0 + 1.0, "%.1f → %.1f" % [w0, path.stroke_width])
	api.undo()
	await K.frames(20)
	K.check("UN deshacer devuelve el grosor", is_equal_approx(path.stroke_width, w0) and is_equal_approx(f.value, w0), "%.1f (campo %.1f)" % [path.stroke_width, f.value])
	print("RESULT: %s" % ("FAIL" if K.fails > 0 else "PASS"))
	quit(1 if K.fails > 0 else 0)
