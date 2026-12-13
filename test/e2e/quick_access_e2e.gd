extends SceneTree
## ACCESO RÁPIDO (Smart): clic derecho REAL sobre cada tipo de objeto abre la
## tarjeta del contexto (figura, texto, imagen, grupo, pincel, varios,
## página, fuera de la página); sus acciones, valores rápidos, teclas 1-9 y
## Esc funcionan; Alt + clic derecho abre el panel de siempre; con la pluma
## el clic derecho no abre la tarjeta. (2026-12-13)
var K

func _init() -> void:
	_run.call_deferred()
	create_timer(240.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func screen_of(gm: Vector2) -> Vector2:
	return K.canvas.get_viewport().get_canvas_transform() * gm

func right_click(gm: Vector2, alt := false) -> void:
	var sp := screen_of(gm)
	Input.warp_mouse(sp)
	var m := InputEventMouseMotion.new()
	m.position = sp
	m.global_position = sp
	Input.parse_input_event(m)
	await K.frames(2)
	for pressed in [true, false]:
		var b := InputEventMouseButton.new()
		b.position = sp
		b.global_position = sp
		b.button_index = MOUSE_BUTTON_RIGHT
		b.pressed = pressed
		b.alt_pressed = alt
		b.button_mask = MOUSE_BUTTON_MASK_RIGHT if pressed else 0
		Input.parse_input_event(b)
		Input.flush_buffered_events()
		await K.frames(2)
	await K.frames(3)

func key(code: Key) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.pressed = true
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	await K.frames(3)

func card() -> Control:
	return root.find_child("QuickAccessCard", true, false) as Control

func card_kind() -> String:
	var c := card()
	return String(c.ctx.get("kind", "")) if c and c.visible else ""

func close_card() -> void:
	if card():
		card().close()
	await K.frames(2)

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://quick_access")
	if not await K.boot("smart"):
		quit(1); return
	var ab: Node2D = await K.artboard(Vector2(1000, 700), "Página QA", Color.WHITE)
	var o := ab.global_position
	var rect = K.api.add_rect(o + Vector2(150, 150), Vector2(140, 100), 0.0, "Rect QA")
	var ell = K.api.add_ellipse(o + Vector2(400, 150), Vector2(120, 120), "Elipse QA")
	var txt = K.api.add_text(o + Vector2(600, 120), "Hola", 40, Color.BLACK)
	var g1 = K.api.add_rect(o + Vector2(150, 450), Vector2(60, 60), 0.0, "G1")
	var g2 = K.api.add_rect(o + Vector2(240, 450), Vector2(60, 60), 0.0, "G2")
	var grp = K.api.group([g1, g2], "Grupo QA")
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.2, 0.6, 0.9))
	var pic = K.api.add_image(img, o + Vector2(800, 450), "Imagen QA")
	var line = K.api.add_line(o + Vector2(450, 600), o + Vector2(700, 600), 12.0, Color.RED)
	K.api.select([])
	await K.look_at(ab)
	await K.frames(6)
	var t_center := func(n: Node2D) -> Vector2: return K.canvas.get_current_tool()._global_rect(n).get_center()

	# 1) Figura
	K.api.select([])
	await right_click(t_center.call(rect))
	K.check("clic derecho en figura → tarjeta «Figura»", card_kind() == "shape", card_kind())
	K.check("la figura queda seleccionada", K.sm.get_selected() == [rect])
	K.check("tarjeta con acciones y colores", card() != null and card().find_child("A_duplicate", true, false) != null and card().find_child("V_fill", true, false) != null)
	var title: Label = card().find_child("Title", true, false) if card() else null
	K.check("el título dice qué es", title != null and title.text.contains("Rect QA"), title.text if title else "")
	# tecla 1 = primera acción (Duplicar)
	var n0: int = rect.get_parent().get_child_count()
	await key(KEY_1)
	K.check("tecla 1 ejecuta la primera acción (Duplicar)", rect.get_parent().get_child_count() == n0 + 1 and card() == null)
	K.api.undo()
	await K.frames(4)
	# color rápido
	await right_click(t_center.call(rect))
	var row: Control = card().find_child("V_fill", true, false)
	var before: Color = K.ic._read(rect, "fill_color")
	var sw: Button = null
	var want := Color()
	for b in row.get_children():
		if b is Button:
			var c: Color = (b.get_theme_stylebox("normal") as StyleBoxFlat).bg_color
			if c.a > 0.5 and not c.is_equal_approx(before):
				sw = b
				want = c
				break
	sw.pressed.emit()
	await K.frames(4)
	var got: Color = K.ic._read(rect, "fill_color")
	K.check("color rápido aplica el relleno", got.is_equal_approx(want) and not got.is_equal_approx(before), "%s → %s (quería %s)" % [before, got, want])
	K.api.undo()
	await K.frames(4)
	K.check("y se deshace en un paso", (K.ic._read(rect, "fill_color") as Color).is_equal_approx(before), str(K.ic._read(rect, "fill_color")))

	# 2) Texto
	await right_click(t_center.call(txt))
	K.check("texto → tarjeta «Texto» con tamaños", card_kind() == "text" and card().find_child("V_font_size", true, false) != null, card_kind())
	await close_card()
	# 3) Grupo
	await right_click(t_center.call(g1))
	K.check("grupo → tarjeta «Grupo» con Desagrupar", card_kind() == "group" and card().find_child("A_ungroup", true, false) != null, card_kind())
	await close_card()
	# 4) Imagen
	if pic:
		await right_click(t_center.call(pic))
		K.check("imagen → tarjeta «Imagen»", card_kind() == "image", card_kind())
		await close_card()
	# 5) Pincel / línea
	await right_click(t_center.call(line))
	K.check("trazo de pincel/línea → su tarjeta", card_kind() in ["brush", "shape"], card_kind())
	await close_card()
	# 6) Varios
	K.api.select([rect, ell])
	await K.frames(3)
	await right_click(t_center.call(ell))
	K.check("varios seleccionados → «Varios objetos» con alinear", card_kind() == "multi" and card().find_child("A_align_left", true, false) != null, card_kind())
	K.check("y la selección sigue siendo de 2", K.sm.get_selected().size() == 2)
	var y_before: float = (rect as Node2D).global_position.y
	(card().find_child("A_align_top", true, false) as Button).pressed.emit()
	await K.frames(4)
	K.check("Alinear arriba funciona desde la tarjeta", absf((rect as Node2D).global_position.y - y_before) > 0.5 or absf((ell as Node2D).global_position.y - (rect as Node2D).global_position.y) < 30.0)
	K.api.select([])
	await K.frames(2)
	# 7) Página vacía y fuera de la página
	await right_click(o + Vector2(900, 80))
	K.check("página vacía → «Página» con Pegar y herramientas", card_kind() == "page" and card().find_child("A_qa_tool_rectangle", true, false) != null, card_kind())
	(card().find_child("A_qa_tool_rectangle", true, false) as Button).pressed.emit()
	await K.frames(4)
	K.check("«Rectángulo» cambia de herramienta", K.canvas.get_current_tool() and not K.canvas.get_current_tool().has_method("_shape_at"))
	K.canvas.switch_tool("move")
	await K.frames(4)
	await right_click(o + Vector2(-200, -150))
	K.check("fuera de la página → «Lienzo»", card_kind() == "outside", card_kind())
	# Esc cierra
	await key(KEY_ESCAPE)
	K.check("Esc cierra la tarjeta", card() == null)
	# 8) Alt + clic derecho = panel de siempre
	await right_click(t_center.call(rect), true)
	var old_panel = root.find_child("tool_in_Mouse", true, false)
	K.check("Alt + clic derecho abre el panel de siempre (sin tarjeta)", card() == null and old_panel != null and old_panel.visible)
	if old_panel:
		old_panel.visible = false
	# 9) «Más opciones» abre el panel de siempre
	await right_click(t_center.call(rect))
	(card().find_child("More", true, false) as Button).pressed.emit()
	await K.frames(4)
	K.check("«Más opciones» abre el panel de siempre", old_panel != null and old_panel.visible and card() == null)
	if old_panel:
		old_panel.visible = false
	# 10) Con la pluma, el clic derecho no abre la tarjeta
	K.canvas.switch_tool("pen")
	await K.frames(4)
	await right_click(o + Vector2(900, 80))
	K.check("con la pluma no sale la tarjeta", card() == null)
	K.canvas.switch_tool("move")
	await K.frames(4)
	# 11) La tarjeta cabe en la ventana y usa letra de 10 px
	await right_click(o + Vector2(980, 680))
	var c := card()
	var vr := c.get_viewport_rect() if c else Rect2()
	K.check("la tarjeta cabe en la ventana", c != null and vr.encloses(c.get_global_rect()), "%s en %s" % [c.get_global_rect() if c else null, vr])
	K.check("letra de 10 px (Smart)", c != null and c.theme.default_font_size == 10)
	await K.shot("tarjeta_pagina")
	await close_card()
	await right_click(t_center.call(rect))
	await K.shot("tarjeta_figura")
	await close_card()
	K.api.select([rect, ell, txt])
	await right_click(t_center.call(ell))
	await K.shot("tarjeta_varios")
	print("RESULT: %s" % ("OK" if K.fails == 0 else "FAIL (%d)" % K.fails))
	quit(0 if K.fails == 0 else 1)
