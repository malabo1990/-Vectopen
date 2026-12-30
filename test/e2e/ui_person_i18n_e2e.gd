## Tarjeta «Persona» y «Dibujo de línea» en los 10 idiomas: nada cortado ni en
## español.
extends SceneTree
var K
func _init() -> void:
	_run.call_deferred()
	create_timer(70.0).timeout.connect(func() -> void:
		print("TIMEOUT")
		quit(2))
func _run() -> void:
	var mode := OS.get_environment("FORCE_MODE")
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://ui_person_i18n")
	K.check("arranque", await K.boot(mode if mode != "" else "smart"))
	var ab = await K.artboard(Vector2(1000, 800), "Idiomas")
	await K.look_at(ab)
	root.get_node("GlobalEvents").emit_safe("request_tool_panel", "model3d")
	await K.frames(15)
	var panel = get_first_node_in_group("vectopen_panel_3d")
	K.api.add_mannequin()
	await K.frames(15)
	var m = K.api.selection()[0]
	var es := {}
	var LM = root.get_node("LanguageManager")
	for ready in [true]:
		for lang in ["es", "en", "fr", "de", "pt", "ru", "zh", "ja", "ar", "hi"]:
			LM.set_locale(lang, false)
			await K.frames(3)
			K.api.select([])
			await K.frames(2)
			K.api.select([m])
			await K.frames(8)
			var card = panel.find_child("PersonCard", true, false)
			for tab in ["body", "face", "mood", "hand"]:
				card.find_child("Person_" + tab, true, false).pressed.emit()
				await K.frames(3)
				var bad: Array = []
				var left: Array = []
				var seen := 0
				var line = panel.find_child("Trace3D", true, false).get_parent().get_parent()
				for l in card.find_children("*", "Label", true, false) + card.find_children("*", "Button", true, false) + line.find_children("*", "Label", true, false) + line.find_children("*", "Button", true, false):
					if not l.is_visible_in_tree() or String(l.text) == "":
						continue
					seen += 1
					var txt := String(l.atr(l.text)) if l.can_auto_translate() else String(l.text)
					var box: Rect2 = panel.get_global_rect().grow(1)
					if l.global_position.x < box.position.x or l.get_global_rect().end.x > box.end.x:
						bad.append("fuera: " + txt)
					if l.size.y < 12.0:
						bad.append("aplastado: " + txt)
					var tw: float = l.get_theme_font("font").get_string_size(txt, 0, -1, l.get_theme_font_size("font_size")).x
					if (l is Button or l.autowrap_mode == TextServer.AUTOWRAP_OFF) and tw > l.size.x + 1.0:
						bad.append("cortado: %s (%d > %d)" % [txt, tw, l.size.x])
					if lang == "es":
						es[txt] = true
					elif es.has(txt) and txt.length() > 3 and String(TranslationServer.translate(txt)) != txt and lang != "pt":
						left.append(txt)
				K.check("%s %s: %d textos, nada cortado" % [lang, tab, seen], seen > 5 and bad.is_empty(), str(bad.slice(0, 6)))
				K.check("%s %s: traducido" % [lang, tab], left.is_empty(), str(left.slice(0, 6)))
				var fold: Button = panel.find_child("Card_Rotación", true, false).find_child("Fold", true, false)
				K.check("%s %s: título de sección traducido" % [lang, tab], fold.text.ends_with(TranslationServer.translate("Rotación")), fold.text)
				if lang in ["de", "ar", "ru", "ja", "pt"] and tab == "face":
					root.get_texture().get_image().get_region(Rect2i(panel.get_global_rect().grow(6)).intersection(Rect2i(Vector2i.ZERO, root.size))).save_png("user://ui_person_i18n/%s_%s.png" % [lang, tab])
	print("RESULT: ", "OK" if K.fails == 0 else "%d FALLOS" % K.fails)
	quit()
