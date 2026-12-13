# =============================================================================
# TEXTO Y SU CUADRO DE SELECCIÓN — análisis a fondo con ratón y teclado REALES.
# Para título, título grande, texto largo, girado, párrafo y tres zooms:
#   · clic en una rejilla de puntos de TODO el cuadro → se selecciona
#   · arrastrar desde varios puntos del cuadro → se mueve lo mismo que el ratón
#   · los 8 tiradores → cambian la caja (y no dan saltos al empezar)
#   · Shift + los 4 bordes → grosor de letra (hacia fuera sube, hacia dentro baja)
#   · Ctrl+Z deshace cada paso
#   flatpak run --command=godot org.godotengine.Godot --path . --screen 1 \
#       -s res://test/e2e/text_bb_ux_e2e.gd     (TBB_ONLY=nombre para uno)
# =============================================================================
extends SceneTree

var K
var api
var ab: Node2D
var fails := 0
var TB
var sm
var hm

const HANDLES := {"tl": "handle_IA", "tr": "handle_DA", "bl": "handle_IB", "br": "handle_DB",
	"tc": "handle_MA", "bc": "MB", "lc": "handle_IM", "rc": "handle_DM"}

func _init() -> void:
	_run.call_deferred()
	create_timer(900.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _send(ev: InputEvent) -> void:
	# Solo al MOVER: mover el puntero del sistema al pulsar provoca un
	# movimiento «sin botón» que cancela el arrastre (pruebas inestables).
	if ev is InputEventMouseMotion and (ev as InputEventMouseMotion).button_mask == 0:
		Input.warp_mouse((ev as InputEventMouse).position)
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func key(code: Key, down: bool, ctrl := false) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.ctrl_pressed = ctrl
	e.pressed = down
	_send(e)
	await process_frame

func btn(at: Vector2, down: bool, shift := false) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.position = at
	e.global_position = at
	e.shift_pressed = shift
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	_send(e)
	await process_frame

func move(at: Vector2, held: bool, shift := false) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = at
	mm.global_position = at
	mm.shift_pressed = shift
	mm.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	_send(mm)
	await process_frame

func click(at: Vector2) -> void:
	await move(at, false)
	await btn(at, true)
	await btn(at, false)
	await K.frames(3)
	# que el siguiente clic no cuente como doble clic (entraría a editar)
	await create_timer(0.35).timeout

func drag(a: Vector2, b: Vector2, shift := false) -> void:
	if shift:
		await key(KEY_SHIFT, true)
	await move(a, false, shift)
	await btn(a, true, shift)
	if OS.has_environment("TBB_DEBUG"):
		var hov := root.gui_get_hovered_control() if root.has_method("gui_get_hovered_control") else null
		print("DBG gui bajo el ratón: ", hov, " ", hov.get_path() if hov else "")
		if hov and "_is_dragging_canvas_area" in hov:
			var gmw: Vector2 = K.canvas.get_global_mouse_position()
			print("DBG bb area_drag=", hov._is_dragging_canvas_area, " hitgeo=", hov._hit_selected_geometry(gmw), " passthrough=", hov.is_gesture_passthrough(), " states=", K.canvas.current_tool.transform_initial_states.size(), " gm=", gmw, " node=", TB.global_rect(sm.get_selected()[0]) if not sm.get_selected().is_empty() else "")
		var t = K.canvas.current_tool
		print("DBG press %s tool=%s drag=%s resize=%s handle=%s sel=%s hit=%s" % [a, t.name if t else "-", t.get("is_dragging_shape"), t.get("is_resizing"), t.get("resize_handle"), sm.get_selected().map(func(x): return x.name), t._shape_at(K.canvas.get_global_mouse_position()) if t and t.has_method("_shape_at") else "-"])
	for i in range(1, 11):
		await move(a.lerp(b, i / 10.0), true, shift)
	await btn(b, false, shift)
	if shift:
		await key(KEY_SHIFT, false)
	await K.frames(4)
	await create_timer(0.35).timeout

func check(name: String, ok: bool, extra := "") -> void:
	print(("E2E OK   " if ok else "E2E FAIL ") + name + ("  " + extra if extra != "" else ""))
	if not ok:
		fails += 1

func to_screen(n: Node2D, lp: Vector2) -> Vector2:
	return n.get_global_transform_with_canvas() * lp

func handle(code: String) -> Vector2:
	for n in root.find_children("PANEL_BOUNDINGBOX", "", true, false):
		if (n as CanvasItem).is_visible_in_tree():
			var h := n.find_child(HANDLES[code], true, false) as Control
			if h and h.is_visible_in_tree():
				return h.get_global_transform_with_canvas() * (h.size * 0.5)
	return Vector2(-1, -1)

func select_only(n: Node2D) -> void:
	sm.clear()
	await K.frames(2)
	sm.select(n)
	await K.frames(4)

func undo() -> void:
	await key(KEY_Z, true, true)
	await key(KEY_Z, false, true)
	await K.frames(6)

func state(n: Node2D) -> Dictionary:
	return {"pos": n.global_position, "rot": n.global_rotation, "w": float(n.get_meta("width", 0.0)),
		"h": float(n.get_meta("height", 0.0)), "fs": int(n.get_meta("font_size", 0)),
		"fw": int(n.get_meta("font_weight", 400)), "box": TB.local_rect(n).size}

func same(a: Dictionary, b: Dictionary) -> bool:
	return (a["pos"] as Vector2).distance_to(b["pos"]) < 0.5 and absf(a["rot"] - b["rot"]) < 0.01 \
		and absf(a["w"] - b["w"]) < 0.5 and a["fs"] == b["fs"] and a["fw"] == b["fw"]

## Un caso completo sobre el texto `n` (ya en pantalla).
func probe(tag: String, n: Node2D) -> void:
	print("E2E CASO ", tag)
	K.canvas.switch_tool("select")
	await K.frames(3)
	var r: Rect2 = TB.local_rect(n)
	# 1) clic en rejilla 7×5 dentro del cuadro (y con 2 px de margen en el borde)
	var miss: Array = []
	var total := 0
	for j in 5:
		for i in 7:
			var lp := r.position + Vector2(r.size.x * (0.03 + 0.94 * i / 6.0), r.size.y * (0.05 + 0.9 * j / 4.0))
			sm.clear()
			await K.frames(2)
			await click(to_screen(n, lp))
			total += 1
			if not sm.is_selected(n):
				miss.append("(%d,%d)" % [i, j])
	check("%s: clic en TODO el cuadro selecciona el texto" % tag, miss.is_empty(), "%d/%d fallan %s" % [miss.size(), total, " ".join(miss)])

	# 2) arrastrar desde varios puntos del cuadro mueve exactamente lo mismo
	var bad_drag: Array = []
	for f in [Vector2(0.5, 0.5), Vector2(0.1, 0.3), Vector2(0.9, 0.3), Vector2(0.1, 0.75), Vector2(0.9, 0.75)]:
		await select_only(n)
		var s0 := state(n)
		var a := to_screen(n, r.position + r.size * f)
		# lejos de los tiradores (a menos de 12 px son los tiradores, como debe ser)
		var near := false
		for hc in HANDLES:
			var hp0 := handle(hc)
			if hp0.x >= 0 and hp0.distance_to(a) < 12.0:
				near = true
		if near:
			continue
		await drag(a, a + Vector2(40, 25))
		var moved: Vector2 = n.global_position - s0["pos"]
		var want: Vector2 = (n.get_viewport().get_canvas_transform().affine_inverse().basis_xform(Vector2(40, 25)))
		var tol: float = 12.0 / float(K.canvas.camera.zoom.x)   # el imán puede ajustar unos px
		if moved.distance_to(want) > tol:
			bad_drag.append("%s→%s" % [f, moved])
		await undo()
		if not same(state(n), s0):
			bad_drag.append("%s: Ctrl+Z no vuelve" % f)
	check("%s: arrastrar desde cualquier zona mueve el texto (y Ctrl+Z vuelve)" % tag, bad_drag.is_empty(), " ".join(bad_drag))

	# 3) los 8 tiradores: al pulsar SIN mover no salta; arrastrar cambia la caja
	var bad_h: Array = []
	for code in HANDLES:
		await select_only(n)
		var s0 := state(n)
		var hp := handle(code)
		if hp.x < 0:
			bad_h.append("%s: no está" % code)
			continue
		# pulsar y soltar sin mover: nada cambia
		await move(hp, false)
		await btn(hp, true)
		await move(hp, true)
		await btn(hp, false)
		await K.frames(3)
		await create_timer(0.35).timeout
		if not same(state(n), s0) or (TB.local_rect(n).size - (s0["box"] as Vector2)).length() > 1.0:
			bad_h.append("%s: salta al pulsar %s→%s" % [code, s0, state(n)])
			await undo()
			continue
		var out := Vector2.ZERO
		if code.contains("r"): out.x = 50
		if code.contains("l"): out.x = -50
		if code.begins_with("b"): out.y = 40
		if code.begins_with("t"): out.y = -40
		await drag(hp, hp + out)
		var s1 := state(n)
		if same(s1, s0) and (s1["box"] as Vector2).is_equal_approx(s0["box"]):
			bad_h.append("%s: no cambia nada" % code)
		# el borde arrastrado sigue al ratón (lado derecho / abajo)
		if code == "rc" and absf(n.global_rotation) < 0.01:
			var right := to_screen(n, Vector2(TB.local_rect(n).end.x, 0)).x
			if absf(right - (hp.x + 50)) > 8.0:
				bad_h.append("rc: el borde no sigue al ratón (%d vs %d)" % [int(right), int(hp.x + 50)])
		await undo()
		if not same(state(n), s0):
			bad_h.append("%s: Ctrl+Z no vuelve %s → %s" % [code, s0, state(n)])
	check("%s: los 8 tiradores funcionan, sin saltos, con deshacer" % tag, bad_h.is_empty(), " ".join(bad_h))

	# 4) Shift + bordes → grosor
	var bad_w: Array = []
	for code in ["rc", "lc", "tc", "bc"]:
		await select_only(n)
		var s0 := state(n)
		var hp := handle(code)
		if hp.x < 0:
			bad_w.append("%s: no está" % code)
			continue
		var out: Vector2 = {"rc": Vector2(80, 0), "lc": Vector2(-80, 0), "tc": Vector2(0, -80), "bc": Vector2(0, 80)}[code]
		await drag(hp, hp + out, true)
		var w1 := int(n.get_meta("font_weight", 400))
		if w1 <= int(s0["fw"]):
			bad_w.append("%s hacia fuera: %d→%d" % [code, s0["fw"], w1])
		if (n.global_position - (s0["pos"] as Vector2)).length() > 0.5:
			bad_w.append("%s: se movió" % code)
		await undo()
		if int(n.get_meta("font_weight", 400)) != int(s0["fw"]):
			bad_w.append("%s: Ctrl+Z no vuelve" % code)
		# hacia dentro adelgaza (desde negrita)
	await select_only(n)
	root.get_node("InspectorCore").apply("font_weight", 700)
	await K.frames(4)
	var hp2 := handle("rc")
	await drag(hp2, hp2 - Vector2(60, 0), true)
	var w2 := int(n.get_meta("font_weight", 400))
	if w2 >= 700:
		bad_w.append("rc hacia dentro no adelgaza: 700→%d" % w2)
	await undo()
	root.get_node("InspectorCore").apply("font_weight", 400)
	await K.frames(4)
	check("%s: Shift + borde cambia el grosor (con deshacer)" % tag, bad_w.is_empty(), " ".join(bad_w))

	# 5) Shift + arrastrar ENCIMA del texto → trazo de las letras (como en
	#    polígonos, trazos y pincel): hacia la derecha/arriba más grueso
	var bad_s: Array = []
	await select_only(n)
	var s0b := state(n)
	var sw0 := float(n.get_meta("stroke_width", 0.0))
	var ink0 := await _ink(n)
	var c0 := to_screen(n, r.get_center())
	await drag(c0, c0 + Vector2(90, -30), true)
	var sw1 := float(n.get_meta("stroke_width", 0.0))
	if sw1 <= sw0 + 1.0:
		bad_s.append("trazo %.1f→%.1f" % [sw0, sw1])
	if (n.global_position - (s0b["pos"] as Vector2)).length() > 0.5:
		bad_s.append("se movió")
	var ink1 := await _ink(n)
	if ink1 <= ink0 * 1.15:
		bad_s.append("no se ve más grueso (%d→%d px)" % [ink0, ink1])
	await undo()
	if absf(float(n.get_meta("stroke_width", 0.0)) - sw0) > 0.01:
		bad_s.append("Ctrl+Z no vuelve (%.1f)" % float(n.get_meta("stroke_width", 0.0)))
	check("%s: Shift + arrastrar encima cambia el trazo de las letras (con deshacer)" % tag, bad_s.is_empty(), " ".join(bad_s))

## Píxeles oscuros del texto en pantalla (sin el cuadro de selección).
func _ink(n: Node2D) -> int:
	var was: Array = sm.get_selected()
	sm.clear()
	await K.frames(4)
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var gr: Rect2 = TB.global_rect(n).grow(20.0)
	var xf := n.get_viewport().get_canvas_transform()
	var sr := Rect2(xf * gr.position, Vector2.ZERO).expand(xf * gr.end)
	var cnt := 0
	for y in range(maxi(0, int(sr.position.y)), mini(img.get_height(), int(sr.end.y))):
		for x in range(maxi(0, int(sr.position.x)), mini(img.get_width(), int(sr.end.x))):
			if img.get_pixel(x, y).get_luminance() < 0.4:
				cnt += 1
	for x in was:
		sm.select(x)
	await K.frames(3)
	return cnt

func _view(n: Node2D, zoom: float) -> void:
	K.canvas.camera.zoom = Vector2(zoom, zoom)
	var r: Rect2 = TB.global_rect(n)
	K.canvas.camera.global_position = r.get_center()
	await K.frames(6)

func _fresh(txt: String, fs: int) -> Node2D:
	var n: Node2D = api.add_text(ab.to_global(Vector2(300, 300)), txt, fs, Color(0.1, 0.1, 0.1))
	await K.frames(6)
	return n

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://e2e_tbb")
	if not await K.boot("modern"):
		quit(1)
		return
	api = K.api
	TB = load("res://script_gdscript/text/text_box.gd")
	sm = root.get_node("SelectionManager")
	hm = root.get_node("HistoryManager")
	ab = await K.artboard(Vector2(1600, 1000), "T", Color.WHITE)
	# la ventana termina de colocarse/maximizarse: si no, las coordenadas del
	# ratón del primer caso no cuadran con la imagen
	await create_timer(2.0).timeout
	await K.frames(10)
	print("E2E ventana ", root.get_window().size, " ", root.get_window().position)
	var only := OS.get_environment("TBB_ONLY")
	var cases := ["titulo", "titulo_grande", "texto_largo", "girado", "parrafo", "zoom_0.5", "zoom_2", "con_sombra"]
	for c in cases:
		if only != "" and c != only:
			continue
		var n: Node2D
		var z := 1.0
		match c:
			"titulo":
				n = await _fresh("Título Corporativo", 40)
			"titulo_grande":
				n = await _fresh("Título", 30)
				sm.select(n)
				root.get_node("InspectorCore").apply("font_size", 96)
			"texto_largo":
				n = await _fresh("Hola", 40)
				sm.select(n)
				root.get_node("InspectorCore").apply("text", "Hola mundo, esto es un título largo")
			"girado":
				n = await _fresh("Girado", 48)
				n.rotation_degrees = 25.0
			"parrafo":
				n = api.add_text_box(Rect2(ab.to_global(Vector2(300, 300)), Vector2(420, 200)), "Un párrafo de varias líneas para probar el cuadro de selección con texto que se reparte.", 22, Color(0.1, 0.1, 0.1))
			"zoom_0.5":
				n = await _fresh("Zoom pequeño", 40)
				z = 0.5
			"zoom_2":
				n = await _fresh("Zoom", 40)
				z = 2.0
			"con_sombra":
				n = await _fresh("Con sombra", 48)
				api.add_effect(n, "Drop Shadow", {"offset_x": 10.0, "offset_y": 14.0, "blur": 4.0})
		await K.frames(8)
		await _view(n, z)
		await probe(c, n)
		sm.clear()
		n.queue_free()
		await K.frames(4)
	print("RESULT: %s" % ("OK" if fails == 0 else "FAIL (%d)" % fails))
	quit(0 if fails == 0 else 1)
