## Abrir la app con una altura YA guardada: el panel sale con esa altura y
## siempre dentro de la ventana (salía de 1600 px, tapándolo todo).
## PANEL_H = altura guardada antes de arrancar.
extends SceneTree
var K
func _init() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("height", "files", saved())
	cfg.save("user://panel_heights.cfg")
	_run.call_deferred()
	create_timer(60.0).timeout.connect(func() -> void: quit(2))
func saved() -> float:
	return float(OS.get_environment("PANEL_H")) if OS.has_environment("PANEL_H") else 300.0
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://files_panel_restart")
	K.check("arranque", await K.boot("smart"))
	root.get_node("PerformanceManager").set_idle_render(false)
	var bad := 0
	# PRIMERA apertura tras arrancar, tal cual (aquí estaba el fallo)
	root.get_node("GlobalEvents").emit_safe("request_export_dialog")
	await K.frames(15)
	var first: Control = root.find_child("Panel_export", true, false)
	var fr := first.get_global_rect()
	var good: bool = first.visible and absf(fr.size.y - saved()) < 2.0 and fr.position.y >= 0.0
	K.check("primera apertura con la altura guardada", good, str(fr))
	if not good: bad += 1
	for mode in ["smart", "modern", "professional", "smart"]:
		root.get_node("GlobalUI").set_ui_mode(mode)
		await K.frames(12)
		var panel: Control = root.find_child("Panel_export", true, false)
		for h in [saved(), 420.0, 99999.0, 300.0]:
			panel.set_meta("user_height", h)
			for again in 2:
				panel.visible = false
				await K.frames(3)
				panel.visible = true
				await K.frames(8)
			var vp := root.get_visible_rect().size
			var want := minf(maxf(h, panel.get_combined_minimum_size().y), vp.y - 56.0)
			var r := panel.get_global_rect()
			var ok: bool = absf(r.size.y - want) < 2.0 and r.position.y >= 0.0 and r.end.y <= vp.y + 0.5
			K.check("%s guardada %d" % [mode, h], ok, str(r))
			if not ok: bad += 1
		# plegar y desplegar los ajustes de formato no deja el panel crecido
		var t: Button = panel.find_child("FormatSettingsToggle", true, false)
		var h0 := panel.size.y
		t.pressed.emit()
		await K.frames(6)
		K.check(mode + " ajustes de formato dentro de la ventana", panel.global_position.y >= 0.0)
		t.pressed.emit()
		await K.frames(6)
		K.check(mode + " al plegarlos vuelve a su altura", absf(panel.size.y - h0) < 1.0, "%s → %s" % [h0, panel.size.y])
	# ventana pequeña con altura grande guardada
	var panel2: Control = root.find_child("Panel_export", true, false)
	panel2.set_meta("user_height", 800.0)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	await K.frames(10)
	root.size = Vector2i(1300, 640)
	await K.frames(40)
	K.check("la ventana es pequeña", root.get_visible_rect().size.y < 760.0, str(root.get_visible_rect().size))
	K.check("ventana pequeña: no se sale", panel2.global_position.y >= 0.0 and panel2.get_global_rect().end.y <= root.get_visible_rect().size.y + 0.5, "%s en %s" % [panel2.get_global_rect(), root.get_visible_rect().size])
	print("RESULT: ", "OK" if bad == 0 else "FAIL")
	quit(bad)
