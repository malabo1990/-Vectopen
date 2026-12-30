## Panel PATRONES (las dos pestañas) en los 10 idiomas, cambiando el idioma en
## vivo: nada cortado ni fuera del panel, y ningún texto en español.
extends SceneTree
func _init() -> void:
	_run.call_deferred()
	create_timer(60.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _run() -> void:
	var K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://pattern_i18n")
	var mode := OS.get_environment("FORCE_MODE") if OS.get_environment("FORCE_MODE") != "" else "smart"
	K.check("arranque", await K.boot(mode))
	var a = K.api
	var ab = await K.artboard(Vector2(1000, 700), "Idiomas")
	await K.look_at(ab, 0.6)
	var r = a.add_rect(Vector2(300, 300), Vector2(260, 220))
	a.apply_pattern(r, "lib:dots") if a.has_method("apply_pattern") else null
	var g = a.make_art("dot_matrix")
	a.select([g])
	await K.frames(4)
	var PP = load("res://script_gdscript/ui/panels/patterns/pattern_panel.gd")
	PP.reveal("art")
	await K.frames(8)
	var es := {}   # textos en español, para ver si queda alguno
	var csv := FileAccess.open("res://translations/vectopen.csv", FileAccess.READ)
	var LM = root.get_node("LanguageManager")
	for lang in ["en", "es", "fr", "de", "pt", "ru", "zh", "ja", "ar", "hi"]:
		LM.set_locale(lang, false)
		await K.frames(4)
		var p: Control = null
		for c in get_nodes_in_group(PP.GROUP):
			if c.is_visible_in_tree():
				p = c
		if p == null:
			K.check(lang + ": panel", false)
			continue
		for tab in ["art", "pattern"]:
			p.show_tab(tab)
			a.select([g if tab == "art" else r])
			await K.frames(12)
			var bad: Array = []
			var left: Array = []
			for l in p.find_children("*", "Label", true, false) + p.find_children("*", "Button", true, false):
				if not l.is_visible_in_tree():
					continue
				var t := String(l.text)
				var w: float = l.get_combined_minimum_size().x
				var box: Rect2 = p.get_global_rect().grow(1)
				if w > l.size.x + 0.5 or l.global_position.x < box.position.x or l.get_global_rect().end.x > box.end.x:
					bad.append("%s (%d > %d)" % [t, w, l.size.x])
				if lang == "es":
					es[t] = true
				elif l is Label and l.autowrap_mode == TextServer.AUTOWRAP_OFF and l.clip_text and l.get_theme_font("font").get_string_size(t, 0, -1, l.get_theme_font_size("font_size")).x > l.size.x + 1.0:
					bad.append("recortado: " + t)
				if lang != "es" and (es.has(t) or t.contains("ó") and lang in ["en", "ja", "zh", "ar", "ru", "hi", "de"]) and t.length() > 3 and TranslationServer.translate(t) != t:
					left.append(t)
			K.check("%s · %s: nada cortado" % [lang, tab], bad.is_empty(), str(bad.slice(0, 6)))
			if not left.is_empty():
				K.check("%s · %s: sin textos en español" % [lang, tab], false, str(left.slice(0, 6)))
			if tab == "pattern":
				var le: Label = p.get("_lbl_doc_empty")
				K.check(lang + ": los avisos se leen", le.size.y > 14.0 and (p.get("_sel_info") as Label).size.y > 14.0, "%s %s" % [le.size, p.get("_sel_info").size])
			else:
				K.check(lang + ": la ayuda se lee", (p._art.get("_info") as Label).size.y > 14.0)
			if lang in ["ar", "de", "ru", "ja", "es"]:
				root.get_texture().get_image().get_region(Rect2i(p.get_global_rect().grow(6)).intersection(Rect2i(Vector2i.ZERO, root.size))).save_png("user://pattern_i18n/crop_%s_%s.png" % [lang, tab])
	print("RESULT: %s" % ("OK" if K.fails == 0 else "FAIL (%d)" % K.fails))
	quit(1 if K.fails else 0)
