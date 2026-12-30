extends SceneTree
## La tarjeta de clic derecho (y la tabla de parámetros que comparte con el
## inspector) está traducida ENTERA en los 10 idiomas, con el sentido correcto.
## Hasta la 0.3.2 unos 150 textos salían en español, y «Exterior» (trazo) decía
## «Outdoor». Abre las tarjetas con clic derecho REAL. (2026-12-29)
const LOCALES := ["en", "fr", "de", "pt", "ru", "zh", "ja", "ar", "hi"]
## Nombres propios de idioma y numeraciones: iguales en todos.
const SAME := ["English", "Español", "Français", "Deutsch", "Português", "Italiano", "Русский", "العربية", "עברית", "فارسی",
	"हिन्दी", "বাংলা", "日本語", "中文", "한국어", "ไทย", "Türkçe", "Kiswahili", "1. 2. 3.", "1) 2) 3)", "a. b. c.", "A. B. C.",
	"i. ii. iii.", "I. II. III.", "space-between"]
var K
var QA   # se cargan con la app arrancada (usan sus autoloads)
var EP

func _init() -> void:
	_run.call_deferred()
	create_timer(100.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

## Todos los textos de la tarjeta (claves de traducción).
func keys() -> Array:
	var out := {}
	for d in [QA.LABELS, QA.TITLES, QA.GROUP_TITLES, QA._SHORT, root.get_node("ThemeManager").THEME_LABELS]:
		for v in d.values():
			out[String(v)] = true
	for specs in [QA._EXTRA_SPECS, EP.SPECS]:
		for sp in specs.values():
			if not (sp is Array) or sp.size() < 2:
				continue
			out[String(sp[0])] = true
			if String(sp[1]) == "option":
				for it in sp[2]:
					out[String(it[1])] = true
	return out.keys().filter(func(k: String) -> bool: return k.strip_edges() != "" and not k in SAME)

func right_click(gm: Vector2) -> void:
	var sp: Vector2 = K.canvas.get_viewport().get_canvas_transform() * gm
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
		b.button_mask = MOUSE_BUTTON_MASK_RIGHT if pressed else 0
		Input.parse_input_event(b)
		Input.flush_buffered_events()
		await K.frames(2)
	await K.frames(4)

func card() -> Control:
	return root.find_child("QuickAccessCard", true, false) as Control

## Textos de la tarjeta abierta que siguen en español.
func spanish_in_card(es: Dictionary) -> Array:
	var bad := []
	for n in card().find_children("*", "Control", true, false):
		var texts := [(n as Control).tooltip_text]
		if n is Label or n is Button:
			texts.append(String(n.text))
		if n is OptionButton:
			for i in n.item_count:
				texts.append(n.get_item_text(i))
		for t in texts:
			# Lo que se VE: los nodos con traducción automática guardan el original.
			var shown := (n as Control).atr(t) if n.can_auto_translate() else String(t)
			var s := shown.get_slice("  ·  ", 0).strip_edges()
			if es.has(s) and not s in bad:
				bad.append(s)
	return bad

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://quick_access_i18n")
	if not await K.boot("smart"):
		quit(1); return
	QA = load("res://script_gdscript/ui/quick_access/quick_access.gd")
	EP = load("res://script_gdscript/ui/components/inspector_extra_props.gd")
	var all := keys()
	for loc in LOCALES + ["es"]:
		var tr_o := TranslationServer.get_translation_object(loc)
		var missing := all.filter(func(k: String) -> bool: return String(tr_o.get_message(k)) == "")
		K.check("%s: %d textos de la tarjeta traducidos" % [loc, all.size()], missing.is_empty(), str(missing))
	# Las claves con paréntesis no se ven nunca, tampoco en español.
	var es_o := TranslationServer.get_translation_object("es")
	for k in ["Atrás (capa)", "Adelante (capa)", "Exterior (trazo)", "Interior (trazo)", "Suave (nodo)", "Fondo (3D)", "Light (letra)"]:
		K.check("es: «%s» se ve sin el paréntesis" % k, String(es_o.get_message(k)) == k.get_slice(" (", 0), String(es_o.get_message(k)))
	var en_o := TranslationServer.get_translation_object("en")
	K.check("en: el trazo por fuera es «Outside», no «Outdoor»", String(en_o.get_message(QA.LABELS["qa_align_outside"])) == "Outside")

	var ab: Node2D = await K.artboard(Vector2(1000, 700), "QA", Color.WHITE)
	var o := ab.global_position
	var rect = K.api.add_rect(o + Vector2(150, 150), Vector2(140, 100), 0.0, "R")
	var star = K.api.add_star(o + Vector2(330, 330), 70.0, 5, 0.45, "S")
	var txt = K.api.add_text(o + Vector2(600, 120), "Hola", 40, Color.BLACK)
	var line = K.api.add_line(o + Vector2(450, 560), o + Vector2(700, 560), 12.0, Color.RED)
	K.ic._write(rect, "stroke_width", 6.0)
	K.ic._write(rect, "stroke_color", Color.BLACK)
	K.api.select([])
	await K.look_at(ab)
	await K.frames(6)
	var g: Transform2D = (rect as Node2D).get_global_transform()
	var points := {"figura": g * Vector2.ZERO, "borde": g * Vector2(-70, 0), "esquina": g * Vector2(-67, -47), "estrella": (star as Node2D).global_position,
		"texto": K.canvas.get_current_tool()._global_rect(txt).get_center(), "linea": o + Vector2(500, 560),
		# libre con el panel a la derecha y también a la izquierda (árabe)
		"pagina": o + Vector2(280, 480), "lienzo": o + Vector2(-200, 20)}   # por encima del panel flotante, que en árabe está a la izquierda
	var lm = root.get_node("LanguageManager")
	for loc in ["en", "de", "ru", "ar"]:
		lm.set_locale(loc, false)
		await K.frames(12)
		# Textos en español que en este idioma se escriben distinto.
		var es := {}
		for k in all:
			var e := String(es_o.get_message(k))
			if e != "" and String(TranslationServer.get_translation_object(loc).get_message(k)) != e:
				es[e] = true
		for k in all:   # pero no los que coinciden con otra traducción válida
			es.erase(String(TranslationServer.get_translation_object(loc).get_message(k)))
		for where in points:
			await right_click(points[where])
			var c := card()
			if c == null or not c.visible:
				K.check("%s: se abre la tarjeta en «%s»" % [loc, where], false)
				continue
			var bad := spanish_in_card(es)
			K.check("%s: tarjeta «%s» sin español" % [loc, where], bad.is_empty(), str(bad))
			var r := c.get_global_rect()
			K.check("%s: tarjeta «%s» cabe en la ventana" % [loc, where], Rect2(Vector2.ZERO, root.get_visible_rect().size).grow(1.0).encloses(r), str(r))
			var cut := []
			for l in c.find_children("*", "Label", true, false):
				if l.clip_text and l.name != "Hint" and l.is_visible_in_tree() and not c.find_child("Typography", true, false):
					var need: float = l.get_theme_font("font").get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, l.get_theme_font_size("font_size")).x
					if need > l.size.x + 0.5:
						cut.append(l.text)
			K.check("%s: tarjeta «%s» sin rótulos cortados" % [loc, where], cut.is_empty(), str(cut))
			var xs := {}
			for l in c.find_children("GroupLabel", "Label", true, false):
				xs[roundi((l.get_parent().get_child(1) as Control).global_position.x if loc != "ar" else (l as Control).global_position.x)] = true
			K.check("%s: tarjeta «%s» con los iconos en la misma columna" % [loc, where], xs.size() <= 1, str(xs.keys()))
			for ob in c.find_children("*", "OptionButton", true, false):
				if loc == "ar" and ob.has_theme_stylebox("normal_mirrored"):
					K.check("ar: la lista «%s» usa el estilo de Vectopen" % ob.name, false)
			await K.shot("%s_%s" % [loc, where])
			c.close()
			await K.frames(3)
	lm.set_locale("es", false)
	await K.frames(4)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "FAIL (%d)" % K.fails))
	quit(0 if K.fails == 0 else 1)
