# =============================================================================
# VENTANA DE CONFIGURACIÓN (2026-11-30): compacta (680 × 480) y centrada en
# Pro, Smart y Modern; se ARRASTRA desde la cabecera y, al cerrarla y volver
# a abrirla, sigue donde la dejó el usuario. Pro: «Exportar» con texto.
# =============================================================================
extends SceneTree

var K

func _init() -> void:
	_run.call_deferred()
	create_timer(400.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func mouse_btn(p: Vector2, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.position = p
	ev.global_position = p
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	Input.parse_input_event(ev)

func motion(p: Vector2, rel: Vector2) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = p
	mm.global_position = p
	mm.relative = rel
	mm.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(mm)

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://settings_window")
	var vp := Vector2.ZERO
	for m in ["professional", "smart", "modern"]:
		if not await K.boot(m):
			quit(1)
			return
		await K.artboard(Vector2(800, 600), "C", Color.WHITE)
		vp = root.get_visible_rect().size
		var ge = root.get_node("GlobalEvents")
		ge.emit_safe("request_settings_dialog")
		await K.frames(12)
		var w: Control = root.find_child("MANAGER WINDWS_REGLA", true, false)
		w.user_moved = false
		ge.emit_safe("request_settings_dialog")
		await K.frames(3)
		ge.emit_safe("request_settings_dialog")
		await K.frames(8)
		var r := w.get_global_rect()
		K.check("%s: tamaño compacto 680 × 480" % m, r.size.is_equal_approx(Vector2(680, 480)), str(r.size))
		K.check("%s: centrada" % m, absf(r.get_center().x - vp.x / 2.0) < 4.0 and absf(r.get_center().y - vp.y / 2.0) < 20.0, "%s / %s" % [r.get_center(), vp / 2.0])
		await K.shot("cfg_%s" % m)
		if m == "professional":
			var bar: Node = root.find_children("*", "", true, false).filter(func(n): return n.get_script() and String(n.get_script().resource_path).ends_with("pro_top_bar.gd") and (n as Control).is_visible_in_tree())[0]
			var ex: Button = bar.find_child("BtnExport", true, false)
			K.check("pro: «Exportar» con texto, como Modern", ex != null and ex.text != "" and ex.icon == null, ex.text if ex else "")
		# arrastrar desde la cabecera
		var head: Control = w.find_child("HeaderMargin", true, false)
		var p0 := head.get_global_rect().position + Vector2(120, head.size.y / 2.0)
		motion(p0, Vector2.ZERO)
		await K.frames(1)
		mouse_btn(p0, true)
		await K.frames(1)
		for i in 10:
			motion(p0 + Vector2(-20 * (i + 1), -8 * (i + 1)), Vector2(-20, -8))
			await K.frames(1)
		mouse_btn(p0 + Vector2(-200, -80), false)
		await K.frames(3)
		var r2 := w.get_global_rect()
		K.check("%s: se arrastra desde la cabecera" % m, (r2.position - r.position).distance_to(Vector2(-200, -80)) < 6.0, str(r2.position - r.position))
		ge.emit_safe("request_settings_dialog")
		await K.frames(3)
		ge.emit_safe("request_settings_dialog")
		await K.frames(5)
		K.check("%s: al volver a abrirla sigue donde la dejé" % m, w.get_global_rect().position.is_equal_approx(r2.position), str(w.get_global_rect().position))
		ge.emit_safe("request_settings_dialog")
		await K.frames(3)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
