# =============================================================================
# Ventanitas del modo SMART (capturas del usuario, 2026-12-07):
#  · «Tamaño de página o elemento» se abría ENCIMA del inspector flotante
#    (se colocaba según el bloque «Diseño», más estrecho que la tarjeta).
#  · «Tonos del color»: mucho espacio vacío debajo y el código «#3366E6» se
#    salía de la muestra.
#   test/run_e2e.sh smart_popups_e2e
# =============================================================================
extends SceneTree

var K

func _init() -> void:
	_run.call_deferred()
	create_timer(200.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _script_ends(n: Node, tail: String) -> bool:
	return n.get_script() != null and String(n.get_script().resource_path).ends_with(tail)

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://smart_popups")
	if not await K.boot("smart"):
		quit(1)
		return
	var api = K.api
	var ab: Node2D = await K.artboard(Vector2(900, 600), "P", Color.WHITE)
	var r: Node2D = api.add_rect(ab.global_position + Vector2(300, 300), Vector2(160, 120))
	api.select([r])
	await K.frames(10)

	# ── Tamaño de página: al lado del inspector, sin taparlo ─────────────────
	# en Smart el bloque «Diseño» está en el menú flotante del clic derecho
	# (clickrigth_nodo): se abre a la izquierda, como en la captura
	var tp: Control = null
	for n in root.find_children("*", "", true, false):
		if _script_ends(n, "clickrigth_nodo.gd"):
			(n as Control).visible = true
			(n as Control).global_position = Vector2(60, 60)
			for c in n.find_children("TransformPanel", "", true, false):
				tp = c
	if tp:
		var up: Node = tp
		while up and up is Control:
			(up as Control).visible = true
			up = up.get_parent()
		await K.frames(8)
	K.check("hay panel Diseño visible en Smart", tp != null)
	if tp:
		if not is_instance_valid(tp._config_window):
			tp._init_config_window()
		tp._config_window.visible = true
		tp._position_config_window()
		await K.frames(6)
		var host: Rect2 = tp._host_rect(tp.get_viewport_rect())
		var win: Rect2 = (tp._config_window as Control).get_global_rect()
		print("E2E inspector=%s ventana=%s" % [host, win])
		K.check("Tamaño de página no tapa el inspector", not win.grow(-2).intersects(host), "%s / %s" % [host, win])
		K.check("Tamaño de página entera en la ventana", tp.get_viewport_rect().encloses(win))
		var orient: Button = tp._config_window.btn_orientation
		K.check("«Girar 90°»: texto a la izquierda, tras el dibujo", orient.alignment == HORIZONTAL_ALIGNMENT_LEFT)
		await K.shot("tamano_pagina")
		tp._config_window.visible = false
		await K.frames(3)

	# ── Tonos del color ──────────────────────────────────────────────────────
	var pk: Control = null
	for n in root.find_children("pickr_color_windows", "Control", true, false):
		pk = n
	K.check("hay selector de color", pk != null)
	if pk:
		pk.visible = true
		await K.frames(6)
		var pal: Control = pk.get_node_or_null("palleteColor")
		if pal:
			pal.visible = true
			await K.frames(10)
			var panel: Control = pal.get_node("Panel_ multicolor")
			var flow: Container = panel.container_samples
			var content_bottom := 0.0
			for c in panel.find_children("*", "Control", true, false):
				if (c as Control).is_visible_in_tree() and not c is MarginContainer and not c is BoxContainer and c != flow.get_parent():
					content_bottom = maxf(content_bottom, (c as Control).get_global_rect().end.y)
			var empty := panel.get_global_rect().end.y - content_bottom
			K.check("Tonos del color: sin hueco vacío debajo (≤ 24 px)", empty <= 24.0, "%.0f px" % empty)
			# 11 colores: el código cabe en su muestra (no se sale)
			panel.slider_palette_size.value = 11
			await K.frames(10)
			var over := 0
			for cell in flow.get_children():
				var lbl := cell.find_children("*", "Label", true, false)
				if lbl.is_empty():
					continue
				var l := lbl[0] as Label
				var font := l.get_theme_font("font")
				var w := font.get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, l.get_theme_font_size("font_size")).x
				if w > (cell as Control).size.x + 0.5:
					over += 1
			K.check("Tonos del color: los códigos caben en su muestra", over == 0 and flow.get_child_count() == 11, "%d se salen de %d" % [over, flow.get_child_count()])
			K.check("Tonos del color: dentro de la ventana", panel.get_viewport_rect().encloses(panel.get_global_rect()))
			await K.shot("tonos")
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
