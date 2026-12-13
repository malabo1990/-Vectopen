# =============================================================================
# TEXTO CON SOMBRA, con ratón y teclado REALES (tiradores del cuadro):
#  1) Shift + arrastrar el borde derecho → cambia el GROSOR (peso de letra).
#     Ctrl+Z lo deshace.
#  2) Arrastrar la esquina (cambia el tamaño de letra), editar el texto,
#     tamaño por inspector… y en cada paso la SOMBRA mide lo mismo que el
#     texto (texto rojo, sombra azul, se comparan anchos en la captura).
#   flatpak run --command=godot org.godotengine.Godot --path . --screen 1 \
#       -s res://test/e2e/text_shadow_weight_e2e.gd
# =============================================================================
extends SceneTree

var K
var api
var fails := 0
var SH: Node2D
const OFF := Vector2(0, 90)

func _init() -> void:
	_run.call_deferred()
	create_timer(400.0).timeout.connect(func() -> void:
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

func drag(a: Vector2, b: Vector2, shift := false) -> void:
	if shift:
		await key(KEY_SHIFT, true)
	await move(a, false, shift)
	await btn(a, true, shift)
	for i in range(1, 13):
		await move(a.lerp(b, i / 12.0), true, shift)
	await btn(b, false, shift)
	if shift:
		await key(KEY_SHIFT, false)
	await K.frames(6)

func check(name: String, ok: bool, extra := "") -> void:
	print(("E2E OK   " if ok else "E2E FAIL ") + name + ("  " + extra if extra != "" else ""))
	if not ok:
		fails += 1

## Centro en pantalla de un tirador del cuadro de selección.
func handle(nm: String) -> Vector2:
	var bb: Node = null
	for n in root.find_children("PANEL_BOUNDINGBOX", "", true, false):
		if (n as CanvasItem).is_visible_in_tree():
			bb = n
	if bb == null:
		return Vector2(-1, -1)
	var h := bb.find_child(nm, true, false) as Control
	if h == null or not h.is_visible_in_tree():
		return Vector2(-1, -1)
	return h.get_global_transform_with_canvas() * (h.size * 0.5)

## Anchos (en px de pantalla) del texto rojo y de la sombra azul.
func widths(tag: String) -> Vector2:
	var sm = root.get_node("SelectionManager")
	var was: Array = sm.get_selected() if sm.has_method("get_selected") else []
	if sm.has_method("clear_selection"):
		sm.clear_selection()
	elif sm.has_method("clear"):
		sm.clear()
	await K.frames(4)
	await create_timer(0.6).timeout   # deja hornear la sombra
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var sp: Vector2 = SH.get_global_transform_with_canvas().origin
	var r := Rect2i(Vector2i(sp) - Vector2i(60, 60), Vector2i(900, 420)).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
	var rx := Vector2i(100000, -1)
	var bx := Vector2i(100000, -1)
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var c := img.get_pixel(x, y)
			if c.r > 0.6 and c.g < 0.35 and c.b < 0.35:
				rx = Vector2i(mini(rx.x, x), maxi(rx.y, x))
			elif c.b > 0.6 and c.r < 0.35 and c.g < 0.35:
				bx = Vector2i(mini(bx.x, x), maxi(bx.y, x))
	img.save_png(ProjectSettings.globalize_path("user://e2e_tsw_%s.png" % tag))
	var w := Vector2(maxi(0, rx.y - rx.x), maxi(0, bx.y - bx.x))
	print("  %s: texto %d px, sombra %d px" % [tag, int(w.x), int(w.y)])
	for n in was:
		sm.select(n)
	await K.frames(4)
	return w

func same_size(tag: String) -> void:
	var w := await widths(tag)
	check("%s: sombra del mismo tamaño que el texto" % tag, w.x > 20 and absf(w.x - w.y) <= maxf(4.0, w.x * 0.03), "texto %d / sombra %d" % [int(w.x), int(w.y)])

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://e2e_tsw")
	if not await K.boot("modern"):
		quit(1)
		return
	api = K.api
	var ab: Node2D = await K.artboard(Vector2(1400, 800), "T", Color.WHITE)
	await K.look_at(ab, 1.0)
	SH = api.add_text(ab.global_position + Vector2(300, 250), "Título Corporativo", 40, Color(0.9, 0.1, 0.1))
	await K.frames(6)
	api.add_effect(SH, "Drop Shadow", {"offset_x": OFF.x, "offset_y": OFF.y, "blur": 0.0, "color": Color(0.1, 0.1, 0.95, 1.0), "opacity": 100.0})
	K.canvas.switch_tool("select")
	await K.frames(3)
	root.get_node("SelectionManager").select(SH)
	await K.frames(6)
	await same_size("inicio")

	# 1) Shift + borde derecho → grosor
	var w0 := int(SH.get_meta("font_weight", 400))
	var rc := handle("handle_DM")
	check("hay tirador del borde derecho", rc.x > 0, str(rc))
	var wid0: float = float(SH.get_meta("width", 0.0))
	await drag(rc, rc + Vector2(110, 0), true)
	var w1 := int(SH.get_meta("font_weight", 400))
	check("Shift+arrastrar borde sube el grosor", w1 > w0, "%d → %d" % [w0, w1])
	await same_size("tras grosor")
	await key(KEY_CTRL, true)
	await key(KEY_Z, true, true)
	await key(KEY_Z, false, true)
	await key(KEY_CTRL, false)
	await K.frames(6)
	check("Ctrl+Z devuelve el grosor", int(SH.get_meta("font_weight", 400)) == w0, str(SH.get_meta("font_weight", 400)))

	# 2) esquina → tamaño de letra; la sombra lo sigue
	root.get_node("SelectionManager").select(SH)
	await K.frames(4)
	var br := handle("handle_DB")
	var fs0 := int(SH.get_meta("font_size", 0))
	await drag(br, br + Vector2(160, 40))
	check("arrastrar esquina cambia el tamaño", int(SH.get_meta("font_size", 0)) != fs0, "%d → %d" % [fs0, int(SH.get_meta("font_size", 0))])
	await same_size("tras esquina")
	br = handle("handle_DB")
	await drag(br, br - Vector2(260, 60))
	await same_size("tras esquina hacia dentro")

	# 3) inspector: tamaño
	root.get_node("InspectorCore").apply("font_size", 30)
	await same_size("tamaño 30 por inspector")

	# 3b) herramienta Texto: Ctrl + arrastrar hacia arriba sobre el texto
	var fsb := int(SH.get_meta("font_size", 0))
	var wb := (await widths("antes de Ctrl+arrastrar")).x
	K.canvas.switch_tool("text")
	await K.frames(4)
	var pc: Vector2 = SH.get_global_transform_with_canvas() * Vector2(30, 15)
	await key(KEY_CTRL, true)
	await move(pc, false)
	await btn(pc, true)
	for i in range(1, 11):
		await move(pc - Vector2(0, 6 * i), true)
	await btn(pc - Vector2(0, 60), false)
	await key(KEY_CTRL, false)
	await K.frames(6)
	K.canvas.switch_tool("select")
	await K.frames(4)
	root.get_node("SelectionManager").select(SH)
	var fsa := int(SH.get_meta("font_size", 0))
	check("Ctrl+arrastrar con Texto cambia el tamaño", fsa > fsb, "%d → %d" % [fsb, fsa])
	var wa := await widths("tras Ctrl+arrastrar")
	check("Ctrl+arrastrar: el texto VISIBLE crece", wa.x > wb * 1.1, "%d → %d" % [int(wb), int(wa.x)])
	await same_size("tras Ctrl+arrastrar")

	# 4) editar con doble clic, escribir y salir con Esc
	var p: Vector2 = SH.get_global_transform_with_canvas() * Vector2(20, 15)
	await move(p, false)
	for i in 2:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.position = p
		e.global_position = p
		e.double_click = i == 1
		e.pressed = true
		e.button_mask = MOUSE_BUTTON_MASK_LEFT
		_send(e)
		await process_frame
		e = e.duplicate()
		e.pressed = false
		e.button_mask = 0
		_send(e)
		await process_frame
	await K.frames(6)
	await key(KEY_END, true)
	await key(KEY_END, false)
	for ch in "ES":
		var k := InputEventKey.new()
		k.keycode = OS.find_keycode_from_string(ch)
		k.unicode = ch.unicode_at(0)
		k.pressed = true
		_send(k)
		await process_frame
		k = k.duplicate()
		k.pressed = false
		_send(k)
		await process_frame
	await K.frames(4)
	await key(KEY_ESCAPE, true)
	await key(KEY_ESCAPE, false)
	await K.frames(8)
	print("  texto ahora: ", SH.get_meta("text", ""))
	await same_size("tras editar")

	# 5) dos textos DISTINTOS a 3D: las letras con hueco conservan el hueco
	var X = load("res://script_gdscript/shapes/extrude3d.gd")
	var ta: Node2D = api.add_text(SH.get_parent().to_global(Vector2(200, 600)), "Hola", 60, Color(0.9, 0.1, 0.1))
	var tb: Node2D = api.add_text(SH.get_parent().to_global(Vector2(600, 600)), "do", 60, Color(0.1, 0.1, 0.9))
	await K.frames(6)
	var na := 0
	for pz in X.pieces_of(ta, ta.get_parent()):
		na += (pz["rings"] as Array).size()
	check("3D: «Hola» da 6 contornos (o y a con su hueco)", na == 6, str(na))
	var g3 = api.group([ta, tb], "Grupo 3D")
	await K.frames(3)
	var m3 = api.to_3d(g3)
	await K.frames(10)
	check("3D: dos textos distintos se convierten juntos", m3 != null and is_instance_valid(m3))

	print("RESULT: %s" % ("OK" if fails == 0 else "FAIL (%d)" % fails))
	quit(0 if fails == 0 else 1)
