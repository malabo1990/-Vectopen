# =============================================================================
# Ningún texto en español cuando la aplicación está en otro idioma.
# Fase 1: arranca en alemán y abre todos los paneles con distintas selecciones.
# Fase 2: cambia a francés con todo ya abierto (los paneles se construyen una
# vez y se reutilizan: un texto traducido al construir se quedaba en el idioma
# anterior).
# Fase 3: vuelve al español; lo que sale IGUAL en español y en alemán no está
# traducido (así se ven también las palabras sin tilde: «Avanzado»).
# De paso: ningún panel puede ser más ancho que su hueco (en Modern se perdían
# botones del pincel por la derecha).
# Mira etiquetas, botones, ayudas, opciones de listas y textos de relleno.
#   bash ~/.local/share/vectopen-dev/invisible.sh ui_sin_espanol_e2e
# =============================================================================
extends SceneTree

const PANELS := ["", "polygon", "text", "Selector", "bezier", "brush", "light", "blend", "repeat", "layout",
	"table", "model3d", "mesh", "smartfill", "cad", "artboard", "pattern", "effects"]
const ONE_SEL := ["polygon", "bezier", "brush", "mesh", "Selector", "table", "repeat", "pattern", "smartfill"]
const PathSettings = preload("res://script_gdscript/shapes/paths/path_settings.gd")
## Palabras que solo son español (ni alemán ni francés).
const WORDS := "\\b(el|los|las|del|con|que|por|para|una|más|arriba|abajo|clic|objetos?|capas?|texto|nuevo|quitar|alinear|vista|voltear|trazo|figuras?|añadir|elige|arrastra|ancho|alto|borrar|página)\\b"
## Nombres propios: se escriben igual en todos los idiomas.
const NAMES := ["Español", "Português", "Zz", "Greek (el)"]

var K
var fails := 0
var es_of := {}        # texto en español → clave
var values := {}       # idioma → {texto: true}
var rx := RegEx.create_from_string(WORDS)
var letters := RegEx.create_from_string("[a-záéíóúñA-ZÁÉÍÓÚÑ]{3}")
var parts := {}        # idioma → {trozo de texto: dónde}
var wide := {}
var flat := {}         # rótulos visibles aplastados (sin alto)
var sels: Array = []
## Se escriben igual en todos los idiomas: marcas, tipos de letra, idiomas.
const SAME := ["Vectopen", "Smart", "Modern", "Inter", "Semibold", "Bold", "Italic", "Bold Italic", "Medium", "Regular", "Light",
	"Black", "Thin", "Noto Sans", "Zoom", "Normal", "Material", "Radial", "Reset", "Glitch", "Shader", "Duplicate", "English", "Deutsch",
	"Français", "Italiano", "Kiswahili", "Horizontal", "Vertical", "Color", "Tablet", "Hexagonal", "Original", "Neutral", "Linear", "Português",
	"Pro", "Alt", "#FFFFFF", "Wacom", "Huion", "Huion Tablet Monitor", "XP-Pen", "Token", "CAD", "PNG", "SVG", "PDF", "JPG", "WEBP", "EPS", "RGB", "HSV", "CMYK", "HEX", "FOV", "VTP", "GIF", "MCP",
	"SemiBold", "Smart Panel", "Modern Panel", "Professional Panel", "Shape Builder (Smart Fusion)", "Tablet (768×1024)", "▾  Pose"]

func _init() -> void:
	_run.call_deferred()
	create_timer(200.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _load_csv() -> void:
	var f := FileAccess.open("res://translations/vectopen.csv", FileAccess.READ)
	var head := f.get_csv_line()
	for loc in ["de", "fr", "es"]:
		values[loc] = {}
	while not f.eof_reached():
		var r := f.get_csv_line()
		if r.size() < head.size():
			continue
		es_of[r[head.find("es")].strip_edges()] = r[0]
		for loc in values:
			values[loc][r[head.find(loc)].strip_edges()] = true

func _add(out: Dictionary, c: Control, t: String, what: String) -> void:
	t = t.strip_edges()
	if t.length() > 2:
		var shown := String(c.atr(t)) if c.can_auto_translate() else t
		out[shown] = "%s de %s/%s" % [what, c.get_parent().name, c.name]

func _texts() -> Dictionary:
	var out := {}
	for n in root.find_children("*", "Control", true, false):
		var c := n as Control
		if not c.is_visible_in_tree():
			continue
		_add(out, c, c.tooltip_text, "ayuda")
		if c is Label or c is Button:
			_add(out, c, String(c.get("text")), "texto")
		if c is LineEdit:
			_add(out, c, (c as LineEdit).placeholder_text, "relleno")
		if c is OptionButton:
			for i in (c as OptionButton).item_count:
				_add(out, c, (c as OptionButton).get_item_text(i), "opción")
	return out

func _is_spanish(t: String, loc: String) -> bool:
	for n in NAMES:
		if t.contains(n):
			return false
	if values[loc].has(t):
		return false
	if es_of.has(t):
		return String(TranslationServer.translate(es_of[t])) != t
	return rx.search(t.to_lower()) != null or t.contains("ñ") or t.contains("¿")

## Texto que sigue en el idioma anterior tras cambiar de idioma.
func _is_left(t: String, before: String, loc: String) -> bool:
	return values[before].has(t) and not values[loc].has(t)

func _sweep(loc: String, sels: Array, before := "") -> void:
	var bad := {}
	var left := {}
	var total := {}
	for p in PANELS:
		for s in sels:
			if p in ONE_SEL and s != sels[0] and not (p == "polygon" and s == sels[1]):
				continue
			K.api.select(s)
			if p != "":
				root.get_node("GlobalEvents").emit_safe("request_tool_panel", p)
			await K.frames(4)
			_collect(p, loc, before, bad, left, total)
			if p == "smartfill":   # cada pintura enseña otros campos
				for pair in [["gradient", "custom"], ["pattern", "medium"], ["palette", "exact"], ["color", "auto"]]:
					PathSettings.store("fill_kind", pair[0])
					PathSettings.store("fill_mode", pair[1])
					root.find_child("smartfill", true, false).sync()
					await K.frames(3)
					_collect(p, loc, before, bad, left, total)
	# Ajustes: todas sus páginas
	root.get_node("GlobalEvents").emit_safe("request_settings_dialog")
	await K.frames(20)
	var win: Control = null
	for n in root.find_children("*", "ManagerWindowsRegla", true, false):
		if (n as Control).is_visible_in_tree():
			win = n
	check("%s: se abre Ajustes" % loc, win != null)
	if win:
		for i in win._cat_buttons.size():
			win._cat_buttons[i].pressed.emit()
			await K.frames(6)
			_collect("Ajustes %d" % i, loc, before, bad, left, total)
			await K.shot("ajustes_%s_%d" % [loc, i])
		win.hide()
		await K.frames(4)
	for t in bad:
		print("ESPAÑOL|%s|%s|%s" % [loc, String(t).replace("\n", "\\n"), bad[t]])
	if loc != "es":
		check("%s: ningún texto en español (%d textos vistos)" % [loc, total.size()], bad.is_empty(), "%d" % bad.size())
	for t in left:
		print("ANTERIOR|%s|%s|%s" % [loc, String(t).replace("\n", "\\n"), left[t]])
	if before != "":
		check("%s: nada se queda en el idioma anterior (%s)" % [loc, before], left.is_empty(), "%d" % left.size())
	check("%s: la prueba ha abierto los paneles" % loc, total.size() > 250)

## Apunta los textos a la vista y clasifica los que no tocan.
func _collect(p: String, loc: String, before: String, bad: Dictionary, left: Dictionary, total: Dictionary) -> void:
	var tx := _texts()
	_check_width(loc, p)
	for full in tx:
		if loc == "es" and values["de"].has(full):
			continue
		for bit in String(full).replace("\n", "|").replace(" — ", "|").replace(" · ", "|").replace(": ", "|").split("|"):
			if letters.search(bit):
				parts.get_or_add(loc, {})[bit.strip_edges()] = "%s · panel «%s»" % [tx[full], p]
	total.merge(tx)
	for t in tx:
		if loc != "es" and _is_spanish(t, loc) and not bad.has(t):
			bad[t] = "%s · panel «%s»" % [tx[t], p]
		elif before != "" and _is_left(t, before, loc) and not left.has(t):
			left[t] = "%s · panel «%s»" % [tx[t], p]

func _check_width(loc: String, panel: String) -> void:
	for n in root.find_children("*", "ScrollContainer", true, false):
		var sc := n as ScrollContainer
		if not sc.is_visible_in_tree() or sc.size.x < 60.0 or sc.horizontal_scroll_mode == ScrollContainer.SCROLL_MODE_AUTO:
			continue
		for c in sc.get_children():
			if c is Control and c.visible and c.size.x > sc.size.x + 6.0:
				wide["%s · %s: %d en un hueco de %d (%s)" % [loc, panel, c.size.x, sc.size.x, c.name]] = true
	# rótulos que están pero no se ven: recortados y con salto de línea a la vez
	for l in root.find_children("*", "Label", true, false):
		if l.is_visible_in_tree() and String(l.text).strip_edges() != "" and l.size.y < 6.0:
			flat["%s · %s: «%s»" % [loc, panel, l.text]] = true

## Lo que sale idéntico en español y en alemán y no figura en el diccionario
## como igual en los dos.
func _check_same() -> void:
	var bad := 0
	for bit: String in parts.get("es", {}):
		if not parts["de"].has(bit) or values["de"].has(bit) or bit in SAME or bit.contains("Zz"):
			continue
		if RegEx.create_from_string("\\([a-z]{2,3}(-[a-z]+)?\\)$").search(bit) or bit.begins_with("Artboard") or bit.contains("."):
			continue
		bad += 1
		print("IGUAL|%s|%s" % [bit, parts["es"][bit]])
	check("nada sale igual en español y en alemán", bad == 0, "%d" % bad)

func check(n: String, ok: bool, extra := "") -> void:
	print(("PASS " if ok else "FAIL ") + n + ("" if ok or extra == "" else "  [" + extra + "]"))
	if not ok:
		fails += 1

func _run() -> void:
	await process_frame
	var lm := root.get_node("LanguageManager")
	lm.set_locale("de", false)
	_load_csv()
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://sin_espanol")
	await K.boot(OS.get_environment("FORCE_MODE") if OS.get_environment("FORCE_MODE") != "" else "smart")
	check("arranca en alemán", TranslationServer.get_locale() == "de")
	var ab = await K.artboard(Vector2(900, 700), "Zz")
	await K.look_at(ab)
	var a = K.api
	var r = a.add_rect(Vector2(200, 200), Vector2(120, 120), 0.0, "Zz1")
	var s = a.add_star(Vector2(400, 200), 60, 5, 0.5, "Zz2")
	var t = a.add_text(Vector2(200, 400), "Zz")
	t.name = "Zz3"
	var m = a.add_mannequin(Vector2(600, 400), "stand", 200.0)
	m.name = "Zz4"
	sels = [[r], [r, s], [t], [m], []]
	await _sweep("de", sels)
	var t0 := Time.get_ticks_msec()
	lm.set_locale("fr", false)
	print("INFO cambio de idioma en %d ms" % (Time.get_ticks_msec() - t0))
	await K.frames(6)
	await _sweep("fr", sels, "de")
	lm.set_locale("es", false)
	await K.frames(6)
	await _sweep("es", sels, "fr")
	_check_same()
	for w in wide:
		print("ANCHO|", w)
	check("ningún panel es más ancho que su hueco", wide.is_empty(), "%d" % wide.size())
	for w in flat:
		print("APLASTADO|", w)
	check("ningún rótulo se queda sin alto", flat.is_empty(), "%d" % flat.size())
	print("RESULT: OK" if fails == 0 else "RESULT: %d" % fails)
	quit(0 if fails == 0 else 1)
