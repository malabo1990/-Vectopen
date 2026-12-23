## Con RATÓN y TECLADO: un rectángulo metido en un texto en curva desde Capas,
## máscara con el botón de su fila y un filtro (glitch) desde el panel. El
## rectángulo se recorta a las letras; también al mover, ampliar, poner patrón,
## deshacer y rehacer, exportar y con el filtro en el hijo. (2026-12-23)
extends "res://test/e2e/ui_text_curve_layers_e2e.gd"
const VISTA := "smart"
var tree: Tree
## Como el de la otra prueba, con el movimiento RELATIVO: sin él, Godot no
## empieza a arrastrar una fila.
var _ult := Vector2.ZERO
func raton(p: Vector2, tipo: int, boton := MOUSE_BUTTON_LEFT, held := false, shift := false) -> void:
	if tipo == 0 and held:
		var e := InputEventMouseMotion.new(); e.position = p; e.global_position = p; e.relative = p - _ult; e.screen_relative = p - _ult; e.button_mask = 1; e.shift_pressed = shift
		_ult = p; Input.warp_mouse(p); send(e); await K.frames(2); return
	_ult = p; await super.raton(p, tipo, boton, held, shift)
func fila(n: Node) -> TreeItem:
	var st: Array = [tree.get_root()]
	while not st.is_empty():
		var it: TreeItem = st.pop_back()
		if it == null: continue
		if it.get_metadata(1) is Node and it.get_metadata(1) == n: return it
		st.append_array(it.get_children())
	return null
func en_fila(n: Node, boton_id := -1) -> Vector2:
	var it := fila(n)
	if it == null: return Vector2.ZERO
	tree.scroll_to_item(it)
	var r := tree.get_item_area_rect(it, 0)
	if boton_id >= 0:
		for c in tree.columns:
			for b in it.get_button_count(c):
				if it.get_button_id(c, b) == boton_id: r = tree.get_item_area_rect(it, c, b)
	# la altura de verdad de la fila, como la ve el ratón
	var x := r.get_center().x; var ys: Array = []
	for y in int(tree.size.y):
		if tree.get_item_at_position(Vector2(60, y)) == it: ys.append(y)
	return tree.get_global_rect().position + Vector2(x, (ys[0] + ys[-1]) * 0.5 if not ys.is_empty() else r.get_center().y)
func rojos() -> int:
	await create_timer(0.5).timeout; RenderingServer.force_draw(false); await K.frames(3); RenderingServer.force_draw(false)
	var im := root.get_texture().get_image(); var z: float = K.canvas.get_viewport().get_canvas_transform().get_scale().x
	var r := Rect2i(Rect2(scr(ab0.global_position), Vector2(1000, 800) * z)).intersection(Rect2i(0, 0, 1920, 1080)); var n := 0
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var p := im.get_pixel(x, y)
			if p.r > 0.8 and p.g < 0.25 and p.b < 0.3: n += 1
	return int(n / (z * z))
var ab0: Node2D
func filtro(tipo: String) -> bool:
	var af := boton(["AddFilter"])
	if af == null:
		var bp := boton(["ButtonPatterns"])
		if VISTA == "smart" and bp: await toca(bp.get_parent().get_node("Button2"))
		elif VISTA == "professional":
			for pr in root.find_children("*", "", true, false):
				if pr.get_script() and String(pr.get_script().resource_path).ends_with("pro_studio.gd"): await toca(pr._tab_button("b", "Efectos")); break
		af = boton(["AddFilter"])
	if af == null: await abre(["Filtros", "Filters", "SecFilters", "Filtro"]); af = boton(["AddFilter"])
	if af == null: return false
	await toca(af)
	for w in root.find_children("AddFilterPopup", "PopupMenu", true, false):
		if w.visible: w.set_focused_item(K.api.filter_types().find(tipo)); await tecla(KEY_ENTER); await K.frames(10); return true
	return false
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://uimasc")
	if not await K.boot(VISTA): quit(1); return
	ic = root.get_node("InspectorCore"); sm = root.get_node("SelectionManager"); OB = load("res://script_gdscript/shapes/object_brush.gd"); TPH = load("res://script_gdscript/tools/move/text_path_handles.gd")
	var MM = load("res://script_gdscript/shapes/mask_mode.gd")
	var ab: Node2D = await K.artboard(Vector2(1000, 800), "M"); ab0 = ab; await K.look_at(ab, 0.8); K.canvas.switch_tool("move"); await K.frames(8)
	var c = K.api.add_ellipse(Vector2(420, 400), Vector2(200, 200)); var t = K.api.add_text(Vector2(250, 120), "Título Corporativo", 51, Color.WHITE); await K.frames(4)
	ic._write(t, "font_weight", 900); ic._write(t, "stroke_width", 8.0); ic._write(t, "stroke_color", Color.BLACK); await K.frames(4)
	K.api.text_on_path(t, c) if K.api.has_method("text_on_path") else ic.trigger_action("text_on_path", [t, c]); await K.frames(10)
	for x in ab.get_children(): if OB.is_linked(x): l = x
	if l == null:
		K.api.select([t, c]); await K.frames(3); K.canvas.get_tree().root.get_node("InspectorCore").set("_x", 0)
		print("FAIL sin texto en curva"); print("RESULT: FAIL"); quit(1); return
	var bx := caja(l)
	var r = K.api.add_rect(ab.to_local(bx.get_center()) + Vector2(bx.size.x * 0.25, 0), Vector2(bx.size.x * 0.5, bx.size.y * 1.3)); ic._write(r, "fill_color", Color.RED); await K.frames(10)
	for q in root.find_children("*", "Tree", true, false): if q.is_visible_in_tree() and q.get_script() and q.has_method("_drop_data"): tree = q
	if tree == null: await abre(["Capas"]); for q in root.find_children("*", "Tree", true, false): if q.is_visible_in_tree() and q.has_method("_drop_data"): tree = q
	ck("Capas a la vista", tree != null and fila(r) != null)
	await K.shot("0_antes")
	await arrastra(en_fila(r), en_fila(l)); await K.frames(15)
	ck("arrastrar en Capas mete el rectángulo en el texto", r.get_parent() == l, r.get_parent())
	await K.shot("1_dentro")
	var lleno := await rojos()
	if MM.mode_of(l) == "":
		var LS = load("res://script_gdscript/ui/layers_system.gd"); var p := en_fila(l, LS._BTN_CLIP); await raton(p, 0); await raton(p, 1); await raton(p, 2); await K.frames(12)
	ck("el botón de la fila activa la máscara", MM.mode_of(l) != "", MM.mode_of(l))
	var rec := await rojos(); ck("sin filtro: recortado a las letras", rec > 300 and rec < lleno * 0.5, [rec, lleno]); await K.shot("2_mascara")
	K.api.select([l]); await K.frames(8)
	ck("glitch desde el panel", await filtro("glitch") and not (l.get_meta("filters", []) as Array).is_empty())
	var n := await rojos(); ck("CON FILTRO: el rectángulo sigue recortado", n > rec * 0.4 and n < rec * 1.5, [n, rec]); await K.shot("3_filtro")
	# mover con la flecha verde
	bx = caja(l); var fl := scr(Vector2(bx.get_center().x, bx.end.y)) + Vector2(0, 40); var y0 := bx.position.y
	await arrastra(fl, fl + Vector2(0, 50)); n = await rojos()
	ck("al mover: recortado y se ve", caja(l).position.y > y0 + 20 and n > rec * 0.4 and n < rec * 1.5, [n, caja(l).position.y - y0]); await K.shot("4_movido")
	# ampliar con Ctrl+rueda
	var zc: Transform2D = K.canvas.get_viewport().get_canvas_transform(); var m := scr(caja(l).get_center())
	await raton(m, 0)
	for i in 3:
		for d in [true, false]:
			var e := InputEventMouseButton.new(); e.button_index = MOUSE_BUTTON_WHEEL_UP; e.pressed = d; e.ctrl_pressed = true; e.position = m; e.global_position = m; send(e); await K.frames(2)
	await K.frames(30); n = await rojos()
	ck("al ampliar: recortado y se ve", K.canvas.get_viewport().get_canvas_transform().get_scale().x > zc.get_scale().x * 1.05 and n > rec * 0.4 and n < rec * 1.5, [n, K.canvas.get_viewport().get_canvas_transform().get_scale().x]); await K.shot("5_ampliado")
	root.gui_release_focus()
	await tecla(KEY_Z, true); await K.frames(6); await tecla(KEY_Z, true); await K.frames(10); n = await rojos()
	ck("Ctrl+Z × 2 quita el filtro y deja la máscara", (l.get_meta("filters", []) as Array).is_empty() and MM.mode_of(l) != "" and absf(n - rec) < rec * 0.15, [n, rec])
	await tecla(KEY_Z, true, true); await K.frames(10); n = await rojos()
	ck("rehacer: filtro y recorte", not (l.get_meta("filters", []) as Array).is_empty() and n > rec * 0.4 and n < rec * 1.5, [n, rec])
	if VISTA != "professional":   # el panel de filtros tapa Capas
		var bf := boton(["ButtonPatterns"]); if VISTA == "smart" and bf: await toca(bf.get_parent().get_node("Button2"))
	# quitar y poner la máscara con el filtro puesto
	var LS2 = load("res://script_gdscript/ui/layers_system.gd"); var pb := en_fila(l, LS2._BTN_CLIP)
	await raton(pb, 0); await raton(pb, 1); await raton(pb, 2); n = await rojos(); ck("sin máscara: el rectángulo entero", MM.mode_of(l) == "" and n > lleno * 0.7, [n, lleno])
	pb = en_fila(l, LS2._BTN_CLIP); await raton(pb, 0); await raton(pb, 1); await raton(pb, 2); n = await rojos(); ck("con máscara otra vez: recortado", MM.mode_of(l) != "" and n > rec * 0.4 and n < rec * 1.5, [n, rec])
	await K.shot("6_final")
	# exportar
	var ruta := ProjectSettings.globalize_path("user://uimasc/exp.png"); await K.api.export(ruta, ab)
	var im := Image.load_from_file(ruta); var ne := 0
	if im:
		for y in im.get_height():
			for x in im.get_width():
				var p := im.get_pixel(x, y)
				if p.r > 0.8 and p.g < 0.25 and p.b < 0.3: ne += 1
		ne = int(ne / pow(im.get_width() / 1000.0, 2))
	ck("PNG exportado: recortado", ne > rec * 0.4 and ne < rec * 1.5, [ne, rec])
	print("RESULT: ", "OK" if K.fails == 0 else "FAIL %d" % K.fails); quit(1 if K.fails else 0)
