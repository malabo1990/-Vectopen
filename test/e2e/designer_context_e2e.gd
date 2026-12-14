## E2E — trabajo de diseñador en la mesa: llegar a los hijos sin pelear con
## el padre y editar en contexto (2026-12-14). Ratón y teclado reales:
##   · clic = grupo; doble clic = hijo; otro doble clic = editar el texto
##   · dentro de un grupo, el clic elige el hermano; Ctrl+clic = la hoja
##   · Esc sube un nivel; Intro = hijos / editar; Mayús+Intro = padre
##   · editando, un clic en otro objeto lo selecciona (no se queda el texto)
##   · contenedor de Diseño automático, figura dentro de figura, máscara
##     (la parte tapada no capta el clic)
##   test/run_e2e.sh designer_context_e2e
extends SceneTree

var K
var api
var canvas

func _init() -> void:
	_run.call_deferred()
	create_timer(300.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _send(ev: InputEvent) -> void:
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func scr(gp: Vector2) -> Vector2:
	return canvas.get_viewport().get_canvas_transform() * gp

func _btn(p: Vector2, pressed: bool, dbl := false, ctrl := false) -> void:
	var mb := InputEventMouseButton.new()
	mb.position = p
	mb.global_position = p
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = pressed
	mb.double_click = dbl
	mb.ctrl_pressed = ctrl
	mb.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	_send(mb)

func _move(p: Vector2, rel: Vector2, held: bool) -> void:
	var m := InputEventMouseMotion.new()
	m.position = p
	m.global_position = p
	m.relative = rel
	m.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	_send(m)

func click(g: Vector2, dbl := false) -> void:
	var a := scr(g)
	_move(a, Vector2.ZERO, false)
	await K.frames(2)
	if dbl:   # doble clic real: pulsar-soltar y pulsar (double_click)
		_btn(a, true, false)
		_btn(a, false)
		await K.frames(1)
	_btn(a, true, dbl)
	await K.frames(2)
	_btn(a, false)
	await K.frames(3)

func drag(a_g: Vector2, b_g: Vector2, ctrl := false) -> void:
	var a := scr(a_g)
	var b := scr(b_g)
	_move(a, Vector2.ZERO, false)
	await K.frames(2)
	if ctrl:
		var k := InputEventKey.new()
		k.keycode = KEY_CTRL
		k.pressed = true
		_send(k)
	_btn(a, true, false, ctrl)
	await K.frames(2)
	for i in range(1, 11):
		_move(a.lerp(b, i / 10.0), (b - a) / 10.0, true)
		await process_frame
	_btn(b, false)
	if ctrl:
		var k2 := InputEventKey.new()
		k2.keycode = KEY_CTRL
		k2.pressed = false
		_send(k2)
	await K.frames(4)


func key(k: Key, shift := false) -> void:
	for p in [true, false]:
		var e := InputEventKey.new()
		e.keycode = k; e.physical_keycode = k; e.pressed = p; e.shift_pressed = shift
		_send(e)
		await K.frames(2)
	await K.frames(3)

func names() -> String:
	var t = canvas.get_current_tool()
	var tn: String = t.get_class_name() if t.has_method("get_class_name") else str(t.get_script().resource_path.get_file())
	var s := ", ".join(sel().map(func(n): return String(n.name)))
	var ed := ""
	for n in root.find_children("*", "", true, false):
		if n.has_method("is_editing") and not (n is LineEdit or n is TextEdit) and n.is_editing():
			ed += " EDITANDO=" + String(n.name)
	return "[%s] herramienta=%s%s" % [s, tn, ed]

func sel() -> Array:
	var t = canvas.get_current_tool()
	if not ("selected_shapes" in t):
		return root.get_node("SelectionManager").get_selected() if root.has_node("SelectionManager") else []
	return t.selected_shapes.filter(func(s) -> bool: return is_instance_valid(s))

func step(label: String) -> void:
	print("PASO %-58s %s" % [label, names()])

func editing() -> bool:
	for n in root.find_children("*", "", true, false):
		if n.has_method("is_editing") and not (n is LineEdit or n is TextEdit) and n.is_editing():
			return true
	return false

## Comprueba la selección (nombres) y si se está editando texto.
func expect(label: String, want: Array, edit := false) -> void:
	var got: Array = sel().map(func(n): return String(n.name))
	got.sort()
	var w := want.duplicate()
	w.sort()
	K.check(label, got == w and editing() == edit, names())

func reset() -> void:
	for i in 3:
		var e := InputEventKey.new(); e.keycode = KEY_ESCAPE; e.physical_keycode = KEY_ESCAPE; e.pressed = true
		_send(e); await K.frames(2)
		e = e.duplicate(); e.pressed = false; _send(e); await K.frames(2)
	if canvas.has_method("change_tool_by_name"):
		canvas.change_tool_by_name("move")
	await K.frames(3)
	api.select([])
	await K.frames(3)

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://designer_context")
	if not await K.boot("modern"):
		quit(1); return
	api = K.api
	canvas = K.canvas
	# X11 puede dejar Ctrl/Meta «pulsadas» al arrancar: soltarlas (si no,
	# todo clic sería Ctrl+clic = selección profunda)
	for kk in [KEY_CTRL, KEY_META, KEY_SHIFT, KEY_ALT]:
		var ku := InputEventKey.new(); ku.keycode = kk; ku.physical_keycode = kk; ku.pressed = false
		_send(ku)
	var ab: Node2D = await K.artboard(Vector2(1000, 700), "Mesa", Color.WHITE)
	var P := func(x: float, y: float) -> Vector2: return ab.to_global(Vector2(x, y))
	# S1 tarjeta = grupo[fondo, título, botón(grupo)]
	var bg = api.add_rect(P.call(250, 200), Vector2(360, 260), 12.0, "Fondo")
	var title = api.add_text(P.call(110, 110), "Título tarjeta", 28)
	title.name = "Titulo"
	var brect = api.add_rect(P.call(250, 290), Vector2(160, 44), 8.0, "BotonFondo")
	var btxt = api.add_text(P.call(200, 278), "Comprar", 18)
	btxt.name = "BotonTexto"
	var boton = api.group([brect, btxt], "Boton")
	var card = api.group([bg, title, boton], "Tarjeta")
	# S2 contenedor de Diseño automático con 3 textos
	var t1 = api.add_text(P.call(620, 100), "Uno", 22); t1.name = "L1"
	var t2 = api.add_text(P.call(620, 150), "Dos", 22); t2.name = "L2"
	var t3 = api.add_text(P.call(620, 200), "Tres", 22); t3.name = "L3"
	var lg = api.group([t1, t2, t3], "Lista")
	load("res://script_gdscript/shapes/auto_layout.gd").make(lg, {"mode": "column", "gap": 12.0, "padding": 16.0})
	# S3 figura dentro de figura
	var outer = api.add_rect(P.call(250, 520), Vector2(300, 140), 0.0, "Marco")
	var inner = api.add_rect(Vector2.ZERO, Vector2(80, 60), 0.0, "Dentro")
	inner.reparent(outer, false)
	inner.position = Vector2(-60, 0)
	# S4 máscara
	var photo = api.add_rect(P.call(700, 500), Vector2(240, 180), 0.0, "Foto")
	var circ = api.add_ellipse(P.call(700, 500), Vector2(160, 160), "Circulo")
	K.mask(circ, photo)
	await K.look_at(ab)
	await reset()
	await K.frames(10)
	await K.shot("escena")
	var tc: Vector2 = title.global_position + Vector2(40, 15)
	var bt: Vector2 = btxt.global_position + Vector2(20, 10)

	# ---- S1
	var tool = canvas.get_current_tool()
	await click(tc); expect("S1 clic en el título", ["Tarjeta"], false)
	await click(tc, true); expect("S1 doble clic en el título", ["Titulo"], false)
	await click(tc, true); expect("S1 segundo doble clic en el título", ["Titulo"], true)
	await reset()
	await click(tc, true); expect("S1 doble clic directo (sin clic previo) título", ["Titulo"], false)
	await click(tc, true); expect("S1  …otro doble clic", ["Titulo"], true)
	await click(tc, true); expect("S1  …otro doble clic", ["Titulo"], true)
	await click(bt); expect("S1 editando título → clic en el botón", ["Boton"], false)
	await reset()
	api.select([title]); await K.frames(3)
	expect("S1 (antes) título elegido por Capas", ["Titulo"], false)
	await click(bt); expect("S1 título elegido → clic en texto del botón", ["Boton"], false)
	await click(bt, true); expect("S1  …doble clic en texto del botón", ["BotonTexto"], false)
	await key(KEY_ESCAPE); expect("S1  Esc", ["Boton"], false)
	await key(KEY_ESCAPE); expect("S1  Esc otra vez", ["Tarjeta"], false)
	await reset()
	api.select([card]); await K.frames(3)
	await key(KEY_ENTER); expect("S1 tarjeta + Intro", ["Fondo", "Titulo", "Boton"], false)
	await key(KEY_ENTER, true); expect("S1  Mayús+Intro", ["Tarjeta"], false)
	await reset()
	api.select([title]); await K.frames(3)
	await key(KEY_ENTER); expect("S1 título + Intro → editar", ["Titulo"], true)
	await key(KEY_ESCAPE); expect("S1  Esc sale de la edición", ["Titulo"], false)
	await reset()
	await click(tc); await click(P.call(880, 30)); expect("S1 clic fuera tras tarjeta", [], false)
	# ---- Ctrl+clic profundo
	await reset()
	var a := scr(bt)
	_move(a, Vector2.ZERO, false); await K.frames(2)
	var kc := InputEventKey.new(); kc.keycode = KEY_CTRL; kc.pressed = true; _send(kc)
	_btn(a, true, false, true); await K.frames(2); _btn(a, false); await K.frames(2)
	kc = kc.duplicate(); kc.pressed = false; _send(kc); await K.frames(3)
	expect("S1 Ctrl+clic en texto del botón", ["BotonTexto"], false)
	# ---- S2
	await reset()
	var l2: Vector2 = t2.global_position + Vector2(15, 10)
	await click(l2); expect("S2 clic en «Dos» (contenedor auto)", ["Lista"], false)
	await click(l2, true); expect("S2 doble clic en «Dos»", ["L2"], false)
	await click(l2, true); expect("S2 doble clic otra vez", ["L2"], true)
	# ---- S5 editando «Dos» → clic en otro objeto
	await click(inner.global_position); expect("S5 editando «Dos» → clic en el Marco", ["Marco"], false)
	# ---- S3
	await reset()
	var ic: Vector2 = inner.global_position
	await click(ic); expect("S3 clic en figura dentro de figura", ["Marco"], false)
	await click(ic, true); expect("S3 doble clic", ["Dentro"], false)
	# ---- S4
	await reset()
	var tl = canvas.get_current_tool()
	var mp: Vector2 = photo.global_position
	await click(mp); expect("S4 clic en foto enmascarada (centro)", ["Circulo"], false)
	await click(mp, true); expect("S4 doble clic", ["Foto"], false)
	await reset()
	await click(mp + Vector2(110, -80)); expect("S4 clic en zona oculta por la máscara", [], false)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "FAIL (%d)" % K.fails))
	quit(0 if K.fails == 0 else 1)
