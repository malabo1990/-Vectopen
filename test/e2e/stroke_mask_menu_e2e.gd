# =============================================================================
# MÁSCARA DE TRAZO desde el CLIC DERECHO (como lo haría el usuario): dos
# figuras seleccionadas → «Crear máscara con el trazo». En Modern, Pro y Smart.
# =============================================================================
extends SceneTree

var K
var api

func _init() -> void:
	_run.call_deferred()
	create_timer(400.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func rclick(p: Vector2) -> void:
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_RIGHT
		e.pressed = down
		e.position = p
		e.global_position = p
		Input.parse_input_event(e)
		Input.flush_buffered_events()
		await process_frame

func find_item(text: String) -> Variant:
	# Button (Modern/Smart) o entrada de PopupMenu (Pro)
	for n in root.find_children("*", "Button", true, false):
		if n.is_visible_in_tree() and n.text == text:
			return n
	for l in root.find_children("*", "Label", true, false):
		if l.is_visible_in_tree() and l.text == text:
			var b = l.get_parent()
			while b and not (b is Button):
				b = b.get_parent()
			if b:
				return b
	for pm in root.find_children("*", "PopupMenu", true, false):
		if pm.visible:
			for i in pm.item_count:
				if pm.get_item_text(i) == text:
					return [pm, i]
	return null

func setup(mode: String) -> Array:
	var ab: Node2D = await K.artboard(Vector2(900, 600), "Máscara " + mode, Color.WHITE)
	await K.look_at(ab, 0.8)
	var content = api.add_ellipse(Vector2(450, 300), Vector2(600, 420))
	api.set_props(content, {"fill_color": Color(0.95, 0.35, 0.1), "stroke_width": 0.0})
	var frame = api.add_rect(Vector2(450, 300), Vector2(380, 260), 30.0)
	api.set_props(frame, {"fill_color": Color(0.85, 0.85, 0.9), "stroke_width": 50.0, "stroke_color": Color.BLACK})
	api.select([content, frame])
	await K.frames(4)
	return [content, frame]

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://stroke_mask_menu")
	for mode in ["modern", "pro", "smart"]:
		if not await K.boot(mode):
			quit(1)
			return
		api = K.api
		var pair: Array = await setup(mode)
		var frame: Node2D = pair[1]
		var vp: Transform2D = K.canvas.get_viewport().get_canvas_transform()
		await rclick(vp * frame.global_position)
		await K.frames(8)
		var it = find_item(TranslationServer.translate("Crear máscara con el trazo"))
		K.check("%s: el clic derecho ofrece «Crear máscara con el trazo»" % mode, it != null)
		await K.shot("menu_" + mode)
		if it is Button:
			# clic de ratón real en el centro de la opción
			var c: Vector2 = (it as Button).get_global_rect().get_center()
			for down in [true, false]:
				var e := InputEventMouseButton.new()
				e.button_index = MOUSE_BUTTON_LEFT
				e.pressed = down
				e.position = c
				e.global_position = c
				e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
				Input.parse_input_event(e)
				Input.flush_buffered_events()
				await process_frame
		elif it is Array:
			it[0].id_pressed.emit(it[0].get_item_id(it[1]))
		await K.frames(8)
		K.check("%s: el marco recorta con su trazo" % mode, String(frame.get_meta("mask_by", "")) == "stroke" and int(frame.clip_children) != 0)
		# cerrar menús que queden
		var esc := InputEventKey.new()
		esc.keycode = KEY_ESCAPE
		esc.pressed = true
		Input.parse_input_event(esc)
		await K.frames(4)
		await K.shot("resultado_" + mode)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
