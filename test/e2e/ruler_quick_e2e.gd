# =============================================================================
# Tarjeta sin repetidos y ordenada · booleanas con varios objetos · acceso
# rápido a la regla · guías gruesas con contraste automático (medido en
# píxeles) · ajustes de la regla que funcionan de verdad.
#   test/run_e2e.sh ruler_quick_e2e
# =============================================================================
extends SceneTree

var QA
var Card
var CMA
var K
var ab: Node2D

func _init() -> void:
	_run.call_deferred()
	create_timer(80.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _lin(c: float) -> float:
	return c / 12.92 if c <= 0.04045 else pow((c + 0.055) / 1.055, 2.4)

func _lum(c: Color) -> float:
	return 0.2126 * _lin(c.r) + 0.7152 * _lin(c.g) + 0.0722 * _lin(c.b)

func ratio(a: Color, b: Color) -> float:
	return (maxf(_lum(a), _lum(b)) + 0.05) / (minf(_lum(a), _lum(b)) + 0.05)

func open_card(kind: String, sel: Array) -> Control:
	K.api.select(sel)
	await K.frames(3)
	var c = Card.new()
	K.canvas.get_node("/root").find_child("AdaptiveUIManager", true, false).get_parent().add_child(c)
	var tg = sel[0] if sel.size() == 1 else (ab if kind == "page" else null)
	c.open({"kind": kind, "target": tg, "count": sel.size(), "name": "Objeto"}, Vector2(620, 260))
	await K.frames(5)
	return c

func _run() -> void:
	QA = load("res://script_gdscript/ui/quick_access/quick_access.gd")
	Card = load("res://script_gdscript/ui/quick_access/quick_access_card.gd")
	CMA = load("res://script_gdscript/ui/context_menu_actions.gd")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://vectopen_ruler.cfg"))
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://ruler_quick")
	if not await K.boot("smart"):
		quit(1)
		return
	var api = K.api
	ab = await K.artboard(Vector2(800, 600), "P", Color.WHITE)
	var a = api.add_rect(Vector2(200, 200), Vector2(120, 100), 0.0, "A")
	var b = api.add_rect(Vector2(260, 260), Vector2(120, 100), 0.0, "B")
	var t = api.add_text(Vector2(450, 100), "Hola", 40, Color.BLACK)
	a.fill_color = Color("ff9500")
	b.fill_color = Color("ff9500")
	await K.look_at(ab)
	# ── tarjetas ──
	var cc = root.get_node("ColorCore")
	for h in ["ff0000", "ffffff", "e60000", "ff9500", "ff9900", "ff9200"]:
		cc._add_recent(Color(h))
	for k in [["multi", [a, b]], ["shape", [a]], ["stroke", [a]], ["corner", [a]], ["text", [t]], ["page", []], ["outside", []]]:
		var c: Control = await open_card(k[0], k[1])
		var ids: Array = c.action_ids
		var uniq := {}
		for id in ids:
			uniq[id] = true
		var has_color := not c.find_children("Current", "Button", true, false).is_empty() or c.find_child("Typography", true, false) != null
		K.check("%s: ninguna acción repetida" % k[0], uniq.size() == ids.size())
		K.check("%s: un solo sitio para el color" % k[0], not (has_color and "qa_panel_fill" in ids) and not "qa_panel_typography" in ids, str(ids))
		var widest := 0.0
		var untitled := 0
		for r in c.find_children("ActionsRow*", "HBoxContainer", true, false):
			widest = maxf(widest, r.size.x)
			if String((r.get_node("GroupLabel") as Label).text) == "":
				untitled += 1
		K.check("%s: cada fila con su rótulo" % k[0], untitled == 0)
		K.check("%s: todos los botones con icono y nombre accesible" % k[0], c.find_children("A_*", "Button", true, false).all(func(x): return x.icon != null and x.accessibility_name != ""))
		if k[0] == "multi":
			var sw: Array = c.find_child("V_fill", true, false).get_children().filter(func(x): return x is Button).map(func(x): return (x.get_theme_stylebox("normal") as StyleBoxFlat).bg_color)
			var dup := 0
			for i in sw.size():
				for j in range(i + 1, sw.size()):
					if QA.same_color(sw[i], sw[j]):
						dup += 1
			K.check("muestras de color sin repetir", dup == 0 and sw.size() == 7, str(sw))
			for id in ["boolean_union", "boolean_subtract", "boolean_intersect", "boolean_exclude"]:
				K.check("varios objetos: %s" % id, id in ids)
		await K.shot("card_" + k[0])
		c.close()
		await K.frames(2)
	# ── booleana desde la tarjeta ──
	var c2: Control = await open_card("multi", [a, b])
	c2.trigger(c2.action_ids.find("boolean_subtract"))
	await K.frames(5)
	var sel: Array = CMA.selection(K.canvas)
	var bc = root.get_node("BooleanCore")
	K.check("Restar crea una figura booleana", sel.size() == 1 and bc.is_boolean(sel[0]), str(sel))
	if sel.size() == 1:
		var c3: Control = await open_card("shape", sel)
		K.check("booleana sola: Aplanar y Separar", "boolean_flatten" in c3.action_ids and "boolean_release" in c3.action_ids)
		c3.close()
	api.undo()
	await K.frames(4)
	K.check("deshacer devuelve las dos", is_instance_valid(a) and a.is_inside_tree() and b.is_inside_tree())
	api.select([])
	# ── guías: grosor y contraste ──
	var R = get_first_node_in_group("regla_lienzo")
	R.color_guia_normal = Color(1, 1, 1, 0.4)   # las del usuario: blancas
	var bgs := {"blanco": Color.WHITE, "negro": Color.BLACK, "naranja": Color("ff9500"), "gris medio": Color(0.5, 0.5, 0.5), "azul": Color("0a3cff")}
	var i := 0
	var tiles := {}
	for n in bgs:
		var q = api.add_rect(Vector2(100 + i * 140, 480), Vector2(120, 160), 0.0, "bg" + str(i))
		q.fill_color = bgs[n]
		q.stroke_width = 0.0
		tiles[n] = Vector2(130 + i * 140, 480)
		i += 1
	api.select([])
	R._poner_guias([ab.global_position.y + 480.0], [ab.global_position.x + 60.0])
	var mv := InputEventMouseMotion.new()   # (sin mover el ratón real: estorba a otras pruebas)
	mv.position = Vector2(900, 60)
	mv.global_position = mv.position
	Input.parse_input_event(mv)
	for auto in [true, false]:
		R.set_contraste_auto(auto)
		await K.frames(6)
		var img: Image = root.get_texture().get_image()
		for n in bgs:
			var p: Vector2 = K.canvas.get_viewport().get_canvas_transform() * (ab.global_position + tiles[n])
			var bg: Color = img.get_pixelv(Vector2i(p) + Vector2i(0, 12))
			var best := 0.0
			var thick := 0
			for dy in range(-5, 6):
				var rr := ratio(img.get_pixelv(Vector2i(p) + Vector2i(0, dy)), bg)
				best = maxf(best, rr)
				if rr > 1.3:
					thick += 1
			if auto:
				K.check("guía sobre %s: contraste ≥ 4,5 y 2 px" % n, best >= 4.4 and thick == 2, "%.2f, %d px" % [best, thick])
			elif n == "blanco":
				K.check("(sin contraste automático la guía blanca no se ve en blanco)", best < 1.3, "%.2f" % best)
		await K.shot("guias_auto_%s" % auto)
	R.set_contraste_auto(true)
	R.set_grosor(4.0)
	R.set_ruler_style("moderna")
	await K.frames(5)
	await K.shot("regla_4px")
	R.set_grosor(2.0)
	# las guías se ocultan, no se borran
	R.toggle_guides_visible(false)
	await K.frames(2)
	var snap = root.get_node("SnapManager")
	K.check("ocultar guías no las borra (ni imantan)", R.guias_horizontales.size() == 1 and snap.guide_y.is_empty() and not R._capa_guias.visible)
	R.toggle_guides_visible(true)
	CMA.execute("clear_guides", K.canvas)
	K.check("limpiar guías", not R.hay_guias())
	api.undo()
	await K.frames(2)
	K.check("y se deshace", R.guias_horizontales.size() == 1 and R.guias_verticales.size() == 1)
	# ── atajo Ctrl+R ──
	for want in [false, true]:
		for down in [true, false]:
			var e := InputEventKey.new()
			e.keycode = KEY_R
			e.physical_keycode = KEY_R
			e.ctrl_pressed = true
			e.pressed = down
			Input.parse_input_event(e)
		await K.frames(3)
		K.check("Ctrl+R: reglas %s" % ("visibles" if want else "ocultas"), R.reglas_visibles() == want)
	# ── clic derecho en la regla ──
	for down in [true, false]:
		var m := InputEventMouseButton.new()
		m.button_index = MOUSE_BUTTON_RIGHT
		m.position = R.regla_horizontal.get_global_rect().position + Vector2(700, 12)
		m.global_position = m.position
		m.pressed = down
		Input.parse_input_event(m)
	await K.frames(4)
	K.check("clic derecho en la regla: menú", is_instance_valid(R._menu) and R._menu.visible and R._menu.item_count >= 10 and absf(R._menu.position.x - (R.regla_horizontal.global_position.x + 700)) < 260, str(R._menu.position if is_instance_valid(R._menu) else ""))
	if is_instance_valid(R._menu):
		var mbg: Color = (R._menu.get_theme_stylebox("panel") as StyleBoxFlat).bg_color
		K.check("menú de la regla legible", ratio(R._menu.get_theme_color("font_color"), mbg) >= 4.5 and ratio(R._menu.get_theme_color("font_separator_color"), mbg) >= 4.5)
	await K.shot("menu_regla")
	if is_instance_valid(R._menu):
		R._menu.hide()
	# ── Configurar reglas ──
	CMA.execute("ruler_settings", K.canvas)
	await K.frames(14)
	var win = root.find_child("MANAGER WINDWS_REGLA", true, false)
	var pg: Control = win.find_child("regla", true, false)
	K.check("Configurar reglas abre su página", win.visible and pg.is_visible_in_tree())
	await K.shot("cfg_regla")
	var ch: CheckButton = pg.find_child("Ruler_h", true, false)
	K.check("los interruptores dicen lo que hay", ch.button_pressed and pg.find_child("Ruler_guides", true, false).button_pressed)
	ch.button_pressed = false
	await K.frames(2)
	K.check("apagar «Regla horizontal» la oculta", not R.is_ruler_h_visible() and R.is_ruler_v_visible())
	ch.button_pressed = true
	(pg.find_child("RulerWidth", true, false) as OptionButton).item_selected.emit(2)
	K.check("grosor desde Configuración", is_equal_approx(R.grosor, 3.0))
	var cf := ConfigFile.new()
	cf.load("user://vectopen_ruler.cfg")
	K.check("se guarda", float(cf.get_value("ruler", "thickness", 0)) == 3.0 and bool(cf.get_value("ruler", "show_h", false)))
	R.set_grosor(2.0)
	# ── Configuración sin repetidos ni textos de «baja visión» ──
	var txt := ""
	var labels := {}
	var rep: Array = []
	for pgx in win._pages:
		for l in pgx.find_children("*", "Label", true, false):
			txt += String(l.text).to_lower() + "|"
			if l.get_parent() is HBoxContainer and l.get_parent().get_child_count() > 1 and String(l.text).length() > 3:
				if labels.has(l.text):
					rep.append(l.text)
				labels[l.text] = true
		for o in pgx.find_children("*", "OptionButton", true, false):
			for q in o.item_count:
				txt += String(o.get_item_text(q)).to_lower() + "|"
	K.check("sin «baja visión» en Configuración", not txt.contains("baja visi"))
	K.check("sin ajustes repetidos entre páginas", rep.is_empty(), str(rep))
	for ci in [0, 5]:
		win._cat_buttons[ci].pressed.emit()
		await K.frames(4)
		await K.shot("cfg_%d" % ci)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
