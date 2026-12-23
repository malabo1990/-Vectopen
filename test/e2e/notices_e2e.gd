# Avisos (UserNotices): tarjeta con el estilo de Vectopen en los tres modos,
# claro y oscuro. bash par.sh e2e notices_e2e
extends SceneTree
var K
func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://notices")
	if not await K.boot("modern"):
		quit(1); return
	var un = root.get_node("UserNotices")
	var tm = root.get_node("ThemeManager")
	var P = load("res://script_gdscript/ui/pro/pro_ui_style.gd")
	await K.artboard(Vector2(1000, 700), "Avisos", Color.WHITE)
	un._queue.clear()
	if is_instance_valid(un._current):
		un._finish_by_id(un._current.get_instance_id())
	await K.frames(4)
	var msgs := {"info": "3 archivos exportados en Descargas", "success": "Guardado «libro.vtp»",
		"warning": "Selecciona una o varias figuras para usarlas como pincel",
		"error": "La página «Pag 2» de «libro.vtp» está dañada y no se puede mostrar. Se conservará tal cual al guardar."}
	var frames_seen := 999
	for theme in ["light", "dark"]:
		var t0 := Time.get_ticks_msec()
		tm.set_mode(theme)
		print("INFO tema ", theme, " ", Time.get_ticks_msec() - t0, " ms · desde el inicio ", Time.get_ticks_msec())
		for mode in ["modern", "professional", "smart"]:
			root.get_node("GlobalUI").set_ui_mode(mode)
			await K.frames(20)
			for lv in msgs:
				var id := "%s %s %s" % [theme, mode, lv]
				var f0 := Engine.get_process_frames()
				un.show_notice(lv, msgs[lv])
				await create_timer(0.3).timeout
				frames_seen = mini(frames_seen, Engine.get_process_frames() - f0)
				var c: Control = un._current
				if c == null:
					K.check(id + ": se muestra", false); continue
				var vw := root.get_visible_rect().size.x
				var sb := c.get_theme_stylebox("panel") as StyleBoxFlat
				var lbl := c.find_child("Message", true, false) as Label
				K.check(id + ": color del tema, centrada y legible", sb.bg_color == P.col("PANEL_BG")
					and absf(c.get_global_rect().get_center().x - vw / 2.0) < 1.5
					and un._contrast(un.accent(lv), sb.bg_color) >= 4.5
					and un._contrast(lbl.get_theme_color("font_color"), sb.bg_color) >= 4.5
					and c.size.x <= 540.0 and lbl.get_line_count() == lbl.get_visible_line_count(), "%s texto %.1f icono %.1f líneas %d/%d" % [c.get_global_rect(), un._contrast(lbl.get_theme_color("font_color"), sb.bg_color), un._contrast(un.accent(lv), sb.bg_color), lbl.get_visible_line_count(), lbl.get_line_count()])
				await RenderingServer.frame_post_draw
				root.get_texture().get_image().get_region(Rect2i(int(vw / 2) - 480, 0, 960, 170)).save_png("user://notices/%s_%s_%s.png" % [theme, mode, lv])
				(c.find_child("Close", true, false) as Button).pressed.emit()
				await create_timer(0.25).timeout
				K.check(id + ": la X la cierra", not is_instance_valid(un._current))
	K.check("fundido fluido (≥ 8 fotogramas en 0,3 s)", frames_seen >= 8, str(frames_seen))
	# clic con acción; la X no la ejecuta
	var hits := [0]
	un.show_notice("info", "con acción", func() -> void: hits[0] += 1)
	await create_timer(0.3).timeout
	(un._current.find_child("Close", true, false) as Button).pressed.emit()
	await create_timer(0.25).timeout
	K.check("la X no ejecuta la acción", hits[0] == 0)
	un.show_notice("info", "con acción", func() -> void: hits[0] += 1)
	await create_timer(0.3).timeout
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	un._current.gui_input.emit(ev)
	await create_timer(0.25).timeout
	K.check("clic en la tarjeta: acción una vez", hits[0] == 1)
	# cola, cambio de tema a la vista y cierre solo
	un.show_notice("success", "uno")
	un.show_notice("success", "dos")
	await create_timer(0.3).timeout
	tm.set_mode("light")
	await K.frames(3)
	K.check("cambia de tema a la vista", (un._current.get_theme_stylebox("panel") as StyleBoxFlat).bg_color == P.col("PANEL_BG"))
	K.check("uno cada vez", un.get_node("Notices").get_child_count() == 1)
	un._hide_timer.start(0.05)
	await create_timer(0.6).timeout
	K.check("al terminar pasa al siguiente", un._current != null and (un._current.find_child("Message", true, false) as Label).text == "dos")
	print("RESULT: ", "OK" if K.fails == 0 else "%d FAIL" % K.fails)
	quit(0 if K.fails == 0 else 1)
