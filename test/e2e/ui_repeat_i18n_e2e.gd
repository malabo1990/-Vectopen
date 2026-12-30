## Panel «Repetir» en los 10 idiomas: nada cortado, etiquetas traducidas.
extends SceneTree
func _init() -> void:
	_run.call_deferred()
	create_timer(80.0).timeout.connect(func() -> void:
		print("TIMEOUT")
		quit(2))
func _run() -> void:
	var K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://ui_repeat_i18n")
	K.check("arranque", await K.boot("smart"))
	var a = K.api
	var ab = await K.artboard(Vector2(1000, 700), "Idiomas")
	await K.look_at(ab)
	var r = a.add_rect(Vector2(200, 260), Vector2(60, 50))
	var g = a.make_repeat([r], {"mode": "scatter"})
	a.select([g])
	await K.frames(10)
	var LM = root.get_node("LanguageManager")
	for lang in ["en", "es", "fr", "de", "pt", "ru", "zh", "ja", "ar", "hi"]:
		LM.set_locale(lang, false)
		await K.frames(4)
		for mode in ["scatter", "path"]:
			a.repeat_set(g, {"mode": mode})
			a.select([])
			await K.frames(3)
			a.select([g])
			await K.frames(8)
			var p: Control = null
			for c in root.find_children("repeat", "", true, false):
				if c is Control and c.is_visible_in_tree():
					p = c
			if p == null:
				K.check("%s · %s: panel" % [lang, mode], false)
				continue
			var bad: Array = []
			for l in p.find_children("*", "Label", true, false) + p.find_children("*", "Button", true, false):
				if l.is_visible_in_tree() and (l.get_combined_minimum_size().x > l.size.x + 0.5 or not p.get_global_rect().grow(1).encloses(l.get_global_rect())):
					bad.append(l.text)
			K.check("%s · %s: nada cortado, ancho ≤ 340" % [lang, mode], bad.is_empty() and p.size.x <= 340.0, "%s %s" % [bad, p.size])
			K.check("%s · %s: dentro de la pantalla" % [lang, mode], root.get_visible_rect().encloses(p.get_global_rect()), str(p.get_global_rect()))
			await K.shot("%s_%s" % [lang, mode])
			root.get_texture().get_image().get_region(Rect2i(p.get_global_rect().grow(6))).save_png("user://ui_repeat_i18n/crop_%s_%s.png" % [lang, mode])
	# los demás paneles de herramienta, en árabe
	LM.set_locale("ar", false)
	a.select([])
	var ui = root.find_children("*", "", true, false).filter(func(n): return n.has_method("_on_request_tool_panel"))
	for n in ["polygon", "bezier", "brush", "blend", "text", "cad"]:
		ui[0]._on_request_tool_panel(n)
		await K.frames(8)
		var q: Control = ui[0]._get_tool_panel(n)
		K.check("ar · panel %s dentro de la pantalla" % n, q and q.visible and root.get_visible_rect().encloses(q.get_global_rect()), str(q.get_global_rect()) if q else "no hay")
		var cp: Control = ui[0].layout_node.get_node("PanelContainer")
		K.check("ar · %s no tapa Capas" % n, q and not q.get_global_rect().intersects(cp.get_global_rect()), "%s %s" % [q.get_global_rect(), cp.get_global_rect()] if q else "")
	await K.shot("ar_cad")
	print("RESULT: %s" % ("OK" if K.fails == 0 else "FAIL (%d)" % K.fails))
	quit(1 if K.fails else 0)
