## Con RATÓN y TECLADO, como lo hace una persona: texto en un círculo desde el
## menú, su distancia arrastrada lejos y cerca (las letras no se amontonan), y
## patrón, patrón de trazo, sombra, desenfoque, filtro y shader puestos uno tras
## otro desde sus paneles; Ctrl+Z hasta el principio. (2026-12-23)
extends "res://test/e2e/ui_text_curve_tour_e2e.gd"
const UI := "smart"
func raton(p: Vector2, tipo: int, boton := MOUSE_BUTTON_LEFT, held := false, shift := false) -> void:
	var e: InputEventMouse = InputEventMouseMotion.new() if tipo == 0 else InputEventMouseButton.new()
	e.position = p; e.global_position = p; e.shift_pressed = shift
	if tipo == 0:
		Input.warp_mouse(p); e.button_mask = 1 if held else 0
	else:
		e.button_index = boton; e.pressed = tipo == 1; e.button_mask = (1 if boton == MOUSE_BUTTON_LEFT else 2) if tipo == 1 else 0
	send(e); await K.frames(2)
func arrastra(a: Vector2, b: Vector2) -> void:
	await raton(a, 0); await K.frames(2); await raton(a, 1)
	for i in range(1, 13): await raton(a.lerp(b, i / 12.0), 0, MOUSE_BUTTON_LEFT, true)
	await raton(b, 2); await K.frames(8)
func mayus(on: bool) -> void:
	var e := InputEventKey.new(); e.keycode = KEY_SHIFT; e.physical_keycode = KEY_SHIFT; e.pressed = on; e.shift_pressed = on; send(e); await K.frames(3)
func centro(c: Control) -> Vector2:
	var p := c.get_global_rect().get_center()
	return p + (Vector2(c.get_window().position) if c.get_window() != root else Vector2.ZERO)
func toca(c: Control) -> void:
	var sc: Node = c.get_parent()
	while sc:
		if sc is ScrollContainer: sc.ensure_control_visible(c)
		sc = sc.get_parent()
	await K.frames(4)
	var p := centro(c)
	await raton(p, 0); await raton(p, 1); await raton(p, 2); await K.frames(8)
## Botón visible por nombre, texto o ayuda (el último que haya)
func boton(quienes: Array) -> Control:
	for q in quienes:
		for b in root.find_children("*", "BaseButton", true, false):
			if b.is_visible_in_tree() and not b.disabled and (String(b.name) == q or ("text" in b and b.text == q) or b.tooltip_text == q or nombre_seguro(b) == q): return b
	return null
func nombre_seguro(b: Node) -> String:
	for l in b.find_children("*", "Label", true, false): return l.text
	return ""
## Pestaña por su título
func pestana(quienes: Array) -> bool:
	for t in root.find_children("*", "TabBar", true, false) + root.find_children("*", "TabContainer", true, false).map(func(x): return x.get_tab_bar()):
		if not t.is_visible_in_tree(): continue
		for i in t.tab_count:
			if t.get_tab_title(i) in quienes:
				var p: Vector2 = t.get_global_rect().position + t.get_tab_rect(i).get_center()
				await raton(p, 0); await raton(p, 1); await raton(p, 2); await K.frames(10); return true
	return false
func abre(que: Array) -> bool:
	var b := boton(que)
	if b: await toca(b); return true
	return await pestana(que)
func tecla(k: Key, ctrl := false, shift := false) -> void:
	for d in [true, false]:
		var e := InputEventKey.new(); e.keycode = k; e.physical_keycode = k; e.pressed = d; e.ctrl_pressed = ctrl; e.shift_pressed = shift
		send(e); await K.frames(2)
## Hueco entre letras seguidas: ninguna encima de otra
func pisadas(l: Line2D) -> int:
	var R = load("res://script_gdscript/shapes/brush_stroke_render.gd"); var ax: Array = R.centerline(l); var bo: Dictionary = l.get_meta("brush_obj")
	var src: Array = OB.from_data(bo["src"]); var cen := {}; var alto := 0.0
	for o in OB.outlines(ax[0], ax[1], src, bo["params"]):
		if int(o.get("e", 0)) == 1: continue
		var g := int(src[0][int(o["i"])].get("g", -1)); var r: Rect2 = OB._obj_rect([o])
		cen[g] = (cen[g] as Rect2).merge(r) if cen.has(g) else r; alto = maxf(alto, r.size.y)
	var n := 0; var ks: Array = cen.keys()
	for i in ks.size():
		for j in range(i + 1, ks.size()):
			if (cen[ks[i]] as Rect2).get_center().distance_to((cen[ks[j]] as Rect2).get_center()) < alto * 0.16: n += 1
	return n
var l: Line2D
func pos(k: String) -> Vector2:
	var z: float = K.canvas.get_viewport().get_canvas_transform().get_scale().x
	return scr(TPH._handle_pos(TPH.layout(l)[k], k, z))
func lienzo() -> Image:
	await create_timer(0.45).timeout; RenderingServer.force_draw(false)
	var m := scr(caja(l).get_center())
	return root.get_texture().get_image().get_region(Rect2i(Rect2(m - Vector2(150, 150), Vector2(300, 300))).intersection(Rect2i(0, 0, 1920, 1080)))
func cambia(a: Image, b: Image) -> int:
	var n := 0
	for y in range(0, mini(a.get_height(), b.get_height()), 2):
		for x in range(0, mini(a.get_width(), b.get_width()), 2):
			var p := a.get_pixel(x, y); var q := b.get_pixel(x, y)
			if absf(p.r - q.r) + absf(p.g - q.g) + absf(p.b - q.b) > 0.12: n += 1
	return n
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://uicapas")
	if not await K.boot(UI): quit(1); return
	ic = root.get_node("InspectorCore"); sm = root.get_node("SelectionManager")
	OB = load("res://script_gdscript/shapes/object_brush.gd"); TPH = load("res://script_gdscript/tools/move/text_path_handles.gd")
	var P = load("res://script_gdscript/shapes/patterns.gd"); var hm = root.get_node("HistoryManager")
	var ab: Node2D = await K.artboard(Vector2(1000, 800), "T"); await K.look_at(ab, 0.8); K.canvas.switch_tool("move"); await K.frames(10)
	var c = K.api.add_ellipse(Vector2(420, 400), Vector2(200, 200)); var t = K.api.add_text(Vector2(250, 120), "Título Corporativo", 51, Color.WHITE); await K.frames(4)
	ic._write(t, "font_weight", 900); ic._write(t, "stroke_width", 13.67); ic._write(t, "stroke_color", Color.BLACK); await K.frames(6)
	K.api.select([]); await K.frames(4)
	# texto + círculo con clic y Mayús+clic; menú contextual
	var pt := scr(caja(t).get_center()); var pc := scr(c.global_position)
	await raton(pt, 0); await raton(pt, 1); await raton(pt, 2); await create_timer(0.5).timeout
	await mayus(true); await raton(pc, 0, MOUSE_BUTTON_LEFT, false, true); await raton(pc, 1, MOUSE_BUTTON_LEFT, false, true); await raton(pc, 2, MOUSE_BUTTON_LEFT, false, true); await mayus(false); await create_timer(0.5).timeout
	ck("clic y Mayús+clic eligen texto y círculo", sm.get_selected().size() == 2, sm.get_selected())
	await raton(pc, 0); await raton(pc, 1, MOUSE_BUTTON_RIGHT); await raton(pc, 2, MOUSE_BUTTON_RIGHT); await create_timer(0.4).timeout
	var o := ofrece(); var TP := ["text_on_path", "universal_text_on_path", "Texto en trazado (Path)", "Texto en trazado"]
	ck("el menú ofrece texto en trazado", tiene(o, TP), o.keys()); await K.shot("0_menu"); await pulsa(o, TP); await K.frames(10)
	for x in ab.get_children(): if OB.is_linked(x): l = x
	ck("se crea el texto en curva", l != null)
	if l == null: print("RESULT: FAIL sin texto"); quit(1); return
	await cierra(); K.api.select([]); await K.frames(3)
	await click(on_text(l)); ck("un clic elige el texto", sm.get_selected() == [l], sm.get_selected())
	# DISTANCIA con el ratón, lejos y cerca
	var z: float = K.canvas.get_viewport().get_canvas_transform().get_scale().x
	for px in [101.0, 60.0, 160.0, -45.0, 20.0, 0.0]:
		await create_timer(0.3).timeout
		var h := pos("dist"); var n: Vector2 = -(TPH.layout(l)["dist"]["n"] as Vector2)
		await arrastra(h, h + n * (px - float(ic._read(l, "path_text_shift"))) * z)
		var v := float(ic._read(l, "path_text_shift"))
		ck("distancia %d con el ratón" % px, absf(v - px) <= 3.0, v)
		ck("distancia %d: letras sin amontonar" % px, pisadas(l) == 0, pisadas(l))
		ck("distancia %d: el tirador sigue junto al texto" % px, Rect2(scr(caja(l).position), caja(l).size * z).grow(90).has_point(pos("dist")), pos("dist"))
		await K.shot("1_dist_%d" % px)
	# la flecha roja y ◆ están cerca: cada uno hace lo suyo
	var bx := caja(l); var p0: Vector2 = l.global_position
	var fl := scr(Vector2(bx.end.x, bx.get_center().y)) + Vector2(40, 0)
	await arrastra(fl, fl + Vector2(40, 0))
	ck("la flecha roja mueve el texto, no la distancia", absf(float(ic._read(l, "path_text_shift"))) < 0.5 and caja(l).position.x > bx.position.x + 20.0, [ic._read(l, "path_text_shift"), caja(l).position.x - bx.position.x])
	await tecla(KEY_Z, true); await K.frames(6)
	ck("Ctrl+Z devuelve el texto a su sitio", caja(l).position.distance_to(bx.position) < 1.0, caja(l).position - bx.position)
	bx = caja(l); fl = scr(Vector2(bx.get_center().x, bx.end.y)) + Vector2(0, 40)
	await arrastra(fl, fl + Vector2(0, 40))
	ck("la flecha verde mueve el texto, no la distancia", absf(float(ic._read(l, "path_text_shift"))) < 0.5 and caja(l).position.y > bx.position.y + 20.0, [ic._read(l, "path_text_shift"), caja(l).position.y - bx.position.y])
	await tecla(KEY_Z, true)
	await K.frames(6); K.api.select([l]); await K.frames(6)
	var base := await lienzo(); var antes := base
	var pasos := 0
	var registro: Array = []; hm.action_committed.connect(func(n: String) -> void: registro.append(n))
	# PATRONES
	ck("abrir Patrones", await abre(["ButtonPatterns", "BtnPatterns", "Patrones"])); await K.shot("2_patrones")
	for s in [["fill", 0], ["stroke", 3]]:
		var sb := boton(["Slot_" + s[0]]); if sb: await toca(sb)
		var id: String = K.api.pattern_ids()[s[1]]; var b := boton(["Pat_" + id.replace(":", "_")])
		ck("patrón de %s: miniatura a la vista" % s[0], b != null)
		if b: await toca(b); pasos += 1
		var im := await lienzo(); ck("patrón de %s puesto y se ve" % s[0], P.has_fill(l, s[0]) and cambia(im, antes) > 60, cambia(im, antes)); antes = im
	await K.shot("3_con_patrones")
	# EFECTOS
	var bp := boton(["ButtonPatterns"])
	var fx := false
	if UI == "smart" and bp: await toca(bp.get_parent().get_node("Button2")); fx = true
	elif UI == "professional":
		for pr in root.find_children("*", "", true, false):
			if pr.get_script() and String(pr.get_script().resource_path).ends_with("pro_studio.gd"): await toca(pr._tab_button("b", "Efectos")); fx = true; break
	for q in [["Drop Shadow", "Sombra paralela"], ["Blur", "Desenfoque"]]:
		var add := boton(["AddEffect", "EffectsAdd"])
		ck("botón de añadir efecto (%s)" % q[1], add != null, fx)
		if add == null: await K.shot("sin_efectos"); break
		await toca(add); await create_timer(0.2).timeout
		var hecho := false
		for w in root.find_children("EffectsColumnPopup", "", true, false) + root.find_children("*", "PopupMenu", true, false) + root.find_children("*", "PopupPanel", true, false):
			if hecho or not w.visible: continue
			if w is PopupMenu:
				for i in w.item_count:
					if w.get_item_text(i) in q or w.get_item_text(i) == root.get_node("UIText").t(q[0]) if root.has_node("UIText") else w.get_item_text(i) in q:
						w.set_focused_item(i); await tecla(KEY_ENTER); hecho = true; break
			else:
				for b in w.find_children("*", "BaseButton", true, false):
					if String(b.name) == q[0] or nombre_seguro(b) in q or ("text" in b and b.text in q) or b.tooltip_text in q: await toca(b); hecho = true; break
		if not hecho:
			print("NOTA menú: ", root.find_children("*", "Window", true, false).filter(func(w): return w.visible).map(func(w): return [w.name, w.find_children("*", "BaseButton", true, false).map(func(b): return [b.name, b.text if "text" in b else "", nombre_seguro(b)])])); await K.shot("sin_opcion")
		await K.frames(10); pasos += 1
		var tipos: Array = (l.get_meta("effects", []) as Array).map(func(e): return e.get("type"))
		var im := await lienzo(); ck("%s puesto y se ve" % q[1], tipos.any(func(x): return x in q) and cambia(im, antes) > 60, [tipos, cambia(im, antes)]); antes = im
	await K.shot("4_con_efectos")
	# FILTRO
	var af := boton(["AddFilter"])
	if af == null: await abre(["Filtros", "Filters", "SecFilters", "Filtro"]); af = boton(["AddFilter"])
	ck("botón de añadir filtro", af != null)
	if af:
		await toca(af); var pm: PopupMenu = null
		for w in root.find_children("AddFilterPopup", "PopupMenu", true, false): if w.visible: pm = w
		ck("el menú de filtros se abre", pm != null)
		if pm: pm.set_focused_item(K.api.filter_types().find("duotone")); await tecla(KEY_ENTER); await K.frames(10); pasos += 1
		var im := await lienzo(); ck("filtro puesto y se ve", not (l.get_meta("filters", []) as Array).is_empty() and cambia(im, antes) > 60, cambia(im, antes)); antes = im
	await K.shot("5_con_filtro")
	# SHADER
	var ap := func() -> Control:
		for b in root.find_children("*", "Button", true, false):
			if b.is_visible_in_tree() and b.text == "Aplicar" and b.tooltip_text.begins_with("Aplicar al objeto"): return b
		return null
	if ap.call() == null: await abre(["Shader", "Shaders", "SecShader"])
	ck("panel Shader a la vista", ap.call() != null)
	if ap.call():
		for tp in root.find_children("Templates", "VBoxContainer", true, false):
			if tp.is_visible_in_tree(): await toca(tp.get_child(1)); break
		await toca(ap.call()); await K.frames(10); pasos += 1
		var im := await lienzo(); ck("shader puesto y se ve con todo lo demás", not (l.get_meta("custom_shader", {}) as Dictionary).is_empty() and cambia(im, antes) > 60, cambia(im, antes)); antes = im
	await K.shot("6_todo")
	# Ctrl+Z hasta el principio, con el foco en el lienzo
	root.gui_release_focus()
	for i in pasos: await tecla(KEY_Z, true); await K.frames(6)
	var fin := await lienzo()
	print("NOTA historial ", registro)
	ck("un paso de historial por acción", registro.size() == pasos, [registro.size(), pasos, registro])
	ck("Ctrl+Z × %d deja el texto como al principio" % pasos, cambia(fin, base) < 30, [cambia(fin, base), l.get_meta("effects", []), l.get_meta("filters", []), P.has_fill(l), P.has_fill(l, "stroke")])
	await K.shot("7_deshecho")
	print("RESULT: ", "OK" if K.fails == 0 else "FAIL %d" % K.fails); quit(1 if K.fails else 0)
