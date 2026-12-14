## E2E del CURSOR MODERNO (Modern y Smart, ventana real):
##   · instalado como cursor del sistema (estado normal);
##   · gota de color: etiqueta pegada al cursor con «RGB #RRGGBB» y la muestra
##     del color real de debajo; Esc la quita y destella en rojo;
##   · gris sobre un botón desactivado; verde al confirmar una acción;
##   · tooltips con el estilo nuevo (captura).
extends SceneTree

var K

func _init() -> void:
	_run.call_deferred()
	create_timer(240.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func mv(at: Vector2) -> void:
	var m := InputEventMouseMotion.new()
	m.position = at
	m.global_position = at
	Input.parse_input_event(m)
	Input.flush_buffered_events()
	root.warp_mouse(at)
	await process_frame

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://modern_cursor")
	for mode in ["modern", "smart"]:
		if not await K.boot(mode):
			quit(1)
			return
		var sc = root.get_node("SmartCursor")
		sc.modern_enabled = true
		sc.apply_modern()
		var ab: Node2D = await K.artboard(Vector2(800, 600), "Cursor " + mode, Color(0.95, 0.3, 0.1))
		await K.look_at(ab)
		await K.frames(3)
		# Crear la página es una acción: el cursor destella en verde 0,35 s
		# (flash «confirm»). Se mira cuando el destello ha pasado.
		await create_timer(0.5).timeout
		await K.frames(2)
		K.check("%s: cursor moderno instalado (normal)" % mode, sc._arrow_state == "normal", sc._arrow_state)
		# gota de color
		var eb: Button = root.find_child("BtnEyedropper", true, false)
		K.check("%s: hay botón de cuentagotas" % mode, eb != null)
		if eb:
			eb.button_pressed = true
			await K.frames(2)
			var center: Vector2 = K.canvas.get_viewport().get_canvas_transform() * ab.to_global(Vector2(400, 300))
			await mv(center)
			await mv(center + Vector2(3, 2))
			await K.frames(3)
			var pill: Control = sc._pill
			K.check("%s: la gota muestra la etiqueta junto al cursor" % mode, sc.is_eyedropper_active() and is_instance_valid(pill) and pill.visible and pill.position.x > center.x, "%s" % [pill.position if pill else null])
			var txt: String = sc._pill_text.text if is_instance_valid(sc._pill_text) else ""
			var col := Color.html(txt.get_slice("#", 1)) if txt.contains("#") else Color.BLACK
			K.check("%s: la etiqueta dice RGB + el color de debajo (naranja de la página)" % mode, txt.begins_with("RGB") and col.r > 0.8 and col.g < 0.5 and col.b < 0.3, txt)
			await K.shot("gota_" + mode)
			var esc := InputEventKey.new()
			esc.keycode = KEY_ESCAPE
			esc.pressed = true
			Input.parse_input_event(esc)
			Input.flush_buffered_events()
			await K.frames(2)
			K.check("%s: Esc quita la gota y destella en rojo" % mode, not sc.is_eyedropper_active() and not pill.visible and sc.current_arrow_state() == "cancel", sc.current_arrow_state())
		# botón desactivado → gris
		var b := Button.new()
		b.text = "Desactivado"
		b.disabled = true
		b.tooltip_text = "Título Corporativo"
		b.position = Vector2(40, 200)
		b.size = Vector2(160, 40)
		var lay := CanvasLayer.new()
		lay.layer = 100
		root.add_child(lay)
		lay.add_child(b)
		await K.frames(2)
		await mv(b.get_global_rect().get_center())
		await create_timer(0.5).timeout
		K.check("%s: gris sobre un botón desactivado" % mode, sc.current_arrow_state() == "disabled", sc.current_arrow_state())
		b.disabled = false
		await create_timer(1.2).timeout      # tooltip (retardo de Godot)
		await K.shot("tooltip_" + mode)
		lay.queue_free()
		await mv(Vector2(700, 500))
		await create_timer(0.5).timeout
		# confirmar una acción → verde
		K.api.add_rect(Vector2(400, 300), Vector2(100, 80), 0.0, "R")
		await K.frames(1)
		K.check("%s: verde al confirmar una acción" % mode, sc.current_arrow_state() == "confirm", sc.current_arrow_state())
		await create_timer(0.5).timeout
		K.check("%s: vuelve a normal" % mode, sc.current_arrow_state() == "normal", sc.current_arrow_state())
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
