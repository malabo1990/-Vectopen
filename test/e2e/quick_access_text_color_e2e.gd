extends SceneTree
## Tarjeta de acceso rápido de un TEXTO: el color del texto (y del trazo) se
## elige en el selector de color de la app, que vive en su propia capa.
## regression: pulsar o arrastrar en ese selector contaba como «clic fuera»
## de la tarjeta → se cerraba, y con ella la muestra: el arrastre se cortaba
## y no se podía cambiar el color varias veces seguidas (2026-12-21).
var K
func _init() -> void:
	_run.call_deferred()
	create_timer(200.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT"); quit(2))
func ev_move(sp: Vector2, held: bool) -> void:
	Input.warp_mouse(sp)
	var m := InputEventMouseMotion.new()
	m.position = sp; m.global_position = sp
	m.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	Input.parse_input_event(m); Input.flush_buffered_events()
	await K.frames(1)
func ev_btn(sp: Vector2, idx: int, pressed: bool) -> void:
	var b := InputEventMouseButton.new()
	b.position = sp; b.global_position = sp
	b.button_index = idx; b.pressed = pressed
	b.button_mask = (MOUSE_BUTTON_MASK_LEFT if idx == MOUSE_BUTTON_LEFT else MOUSE_BUTTON_MASK_RIGHT) if pressed else 0
	Input.parse_input_event(b); Input.flush_buffered_events()
	await K.frames(2)
func card() -> Control:
	return root.find_child("QuickAccessCard", true, false) as Control
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://quick_access_text_color")
	await K.boot("smart")
	var ab: Node2D = await K.artboard(Vector2(1200, 800), "P", Color.WHITE)
	var t: Node2D = K.api.add_text(ab.global_position + Vector2(200, 200), "Texto", 120, Color.BLACK)
	await K.frames(5)
	await K.look_at(ab)
	K.api.select([t])
	await K.frames(4)
	var r: Rect2 = K.canvas.get_current_tool()._global_rect(t)
	var sp: Vector2 = K.canvas.get_viewport().get_canvas_transform() * r.get_center()
	await ev_move(sp, false)
	await ev_btn(sp, MOUSE_BUTTON_RIGHT, true); await ev_btn(sp, MOUSE_BUTTON_RIGHT, false)
	await K.frames(4)
	var c := card()
	K.check("clic derecho en el texto abre su tarjeta", c != null and String(c.ctx.get("kind", "")) == "text")
	if c == null:
		print("RESULT: FAIL")
		quit(1)
		return
	var fcp: Control = c.find_child("FontColorPicker", true, false)
	var fc := fcp.get_global_rect().get_center()
	await ev_move(fc, false)
	await ev_btn(fc, MOUSE_BUTTON_LEFT, true); await ev_btn(fc, MOUSE_BUTTON_LEFT, false)
	await K.frames(6)
	var pop: Control = root.get_node_or_null("TextColorPopoverLayer/TextColorPopover")
	K.check("la muestra de color abre el selector", pop != null and pop.visible)
	var pk: Control = pop.find_children("*", "Panel", true, false).filter(func(x): return x.has_signal("color_changed") or x.has_method("mostrar_color")).front() if pop else null
	if pk == null: pk = pop
	var colors := []
	for i in 4:
		if card() == null or not pop.visible:
			break
		var pr := pk.get_global_rect()
		var a := pr.position + pr.size * Vector2(0.3 + i * 0.1, 0.35)
		var z := a + Vector2(30, 25)
		await ev_move(a, false)
		await ev_btn(a, MOUSE_BUTTON_LEFT, true)
		for s2 in 6:
			await ev_move(a.lerp(z, (s2 + 1) / 6.0), true)
		await ev_btn(z, MOUSE_BUTTON_LEFT, false)
		await K.frames(4)
		var col = t.get_meta("text_color", null)
		colors.append(col)
	K.check("4 arrastres seguidos: la tarjeta y el selector siguen abiertos", card() != null and pop.visible and colors.size() == 4, "%d arrastres" % colors.size())
	var distinct := {}
	for cl in colors:
		distinct[str(cl)] = true
	K.check("cada arrastre cambia el color del texto", distinct.size() == colors.size() and not (colors[0] as Color).is_equal_approx(Color.BLACK), str(colors))
	# otros desplegables de la tarjeta (se abren fuera de ella): elegir una
	# opción con el ratón no debe cerrar la tarjeta
	for nm in ["OptionButton", "TextStyleOption"]:
		var ob: OptionButton = card().find_child(nm, true, false) if card() else null
		if ob == null or ob.item_count < 2 or not ob.is_visible_in_tree():
			print("NOTE sin desplegable ", nm)
			continue
		var oc := ob.get_global_rect().get_center()
		await ev_move(oc, false)
		await ev_btn(oc, MOUSE_BUTTON_LEFT, true); await ev_btn(oc, MOUSE_BUTTON_LEFT, false)
		await K.frames(6)
		var pm: PopupMenu = ob.get_popup()
		var target_i := 1 if ob.selected != 1 else 0
		var ok_open := pm.visible
		if ok_open:
			# punto de la opción en pantalla (la ventana del menú está incrustada)
			var item_h := pm.get_contents_minimum_size().y / maxf(1.0, pm.item_count)
			var ip := Vector2(pm.position) + Vector2(pm.size.x * 0.5, item_h * (target_i + 0.5) + 4.0)
			await ev_move(ip, false)
			await ev_btn(ip, MOUSE_BUTTON_LEFT, true); await ev_btn(ip, MOUSE_BUTTON_LEFT, false)
			await K.frames(6)
		K.check("desplegable %s: se abre y elegir no cierra la tarjeta" % nm, ok_open and card() != null, "abierto=%s sel=%d" % [ok_open, ob.selected])
		if card() == null:
			break
	if card():
		card().close()
	await K.frames(3)
	K.check("cerrar la tarjeta cierra también su selector de color", not pop.visible)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "FAIL %d" % K.fails))
	quit(0 if K.fails == 0 else 1)
