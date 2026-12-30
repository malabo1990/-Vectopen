# =============================================================================
# PATRÓN FUNDIDO CON UNA FOTO, con RATÓN en el modo FORCE_MODE:
#   · foto elegida → el panel Patrones lo dice; clic en un motivo la funde (se
#     ve en el lienzo; la foto no cambia; no sale el Relleno / Trazo);
#   · modo de fusión, dónde (un color: el de la foto), alcance, relieve;
#   · cada cambio, un deshacer; quitar y deshacer;
#   · editar el patrón del documento cambia también en la foto;
#   · el filtro «Patrón fundido» del panel Filtros: su menú de patrones;
#   · guardar y abrir; exportar SVG y PNG lo llevan; zoom y sin gasto en reposo.
# =============================================================================
extends SceneTree
var K
var P
var api

func _init() -> void:
	_run.call_deferred()
	create_timer(100.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func mouse(p: Vector2, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.position = p
	ev.global_position = p
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	Input.parse_input_event(ev)

func click(c: Control) -> void:
	var sc: Node = c.get_parent()
	while sc:
		if sc is ScrollContainer:
			(sc as ScrollContainer).ensure_control_visible(c)
		sc = sc.get_parent()
	await K.frames(3)
	var p := c.get_global_rect().get_center()
	var mm := InputEventMouseMotion.new()
	mm.position = p
	mm.global_position = p
	Input.parse_input_event(mm)
	await K.frames(1)
	mouse(p, true)
	await K.frames(1)
	mouse(p, false)
	await K.frames(4)

func panel_visible(file := "pattern_panel.gd") -> Control:
	for n in root.find_children("*", "Control", true, false):
		var s: Script = n.get_script()
		if s and String(s.resource_path).ends_with(file) and (n as Control).is_visible_in_tree():
			return n
	return null

func open_panel(mode: String) -> Control:
	if mode == "professional":
		for n in root.find_children("*", "", true, false):
			if n.get_script() and String(n.get_script().resource_path).ends_with("pro_studio.gd"):
				await click(n._tab_button("b", "Patrones"))
	else:
		for x in root.find_children("ButtonPatterns" if mode == "smart" else "BtnPatterns", "Button", true, false):
			if (x as Control).is_visible_in_tree():
				await click(x)
				break
	await K.frames(6)
	return panel_visible()

func field(panel: Control, key: String) -> Control:
	return panel.get("_f")[key]

func row_visible(panel: Control, key: String) -> bool:
	return (field(panel, key).get_parent() as Control).is_visible_in_tree()

func set_num(panel: Control, key: String, v: float) -> void:
	field(panel, key).value_changed.emit(v)
	await K.frames(4)

func pick_option(ob: OptionButton, value: String) -> void:
	for i in ob.item_count:
		if String(ob.get_item_metadata(i)) == value:
			ob.select(i)
			ob.item_selected.emit(i)
	await K.frames(5)

## Camiseta roja con pliegues sobre pared gris (dibujada aquí: sin archivos).
static func photo() -> Image:
	var w := 900
	var h := 700
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var n := FastNoiseLite.new()
	n.seed = 5
	n.frequency = 0.006
	for y in h:
		for x in w:
			var u := (x - w * 0.5) / (w * 0.5)
			var v := float(y) / h
			var body := absf(u) < 0.46 and v > 0.12
			var sleeve := v > 0.12 and v < 0.42 and absf(u) < 0.46 + (0.42 - absf(v - 0.27)) * 0.62
			var neck := Vector2(u * 1.0, (v - 0.12) * 1.5).length() < 0.17
			var fold := 0.5 + 0.5 * sin(u * 9.0 + n.get_noise_2d(x * 0.6, y * 1.6) * 7.0 + v * 2.0)
			var c := Color(0.62, 0.63, 0.65).lerp(Color(0.42, 0.43, 0.46), v)
			if (body or sleeve) and not neck:
				c = Color(0.82, 0.13, 0.15) * (0.42 + 0.62 * fold)
				c.a = 1.0
			img.set_pixel(x, y, c)
	return img

## Media de diferencia de color entre dos capturas en un punto de la página.
func grab() -> Image:
	await process_frame
	RenderingServer.force_draw()
	return root.get_texture().get_image()

func diff(a: Image, b: Image, r: Rect2i) -> float:
	var s := 0.0
	var k := 0
	for y in range(r.position.y, r.end.y, 4):
		for x in range(r.position.x, r.end.x, 4):
			var p := a.get_pixel(x, y)
			var q := b.get_pixel(x, y)
			s += absf(p.r - q.r) + absf(p.g - q.g) + absf(p.b - q.b)
			k += 1
	return s / maxi(k, 1)

func on_screen(sp: Node2D, r: Rect2) -> Rect2i:
	var xf: Transform2D = sp.get_viewport().get_final_transform() * sp.get_global_transform_with_canvas()
	return Rect2i(xf * Rect2(r.position + (sp as Sprite2D).get_rect().get_center(), r.size))

func finish() -> void:
	print("RESULT: %s" % ("OK" if K.fails == 0 else "FAIL (%d)" % K.fails))
	quit(1 if K.fails else 0)

func _run() -> void:
	P = load("res://script_gdscript/shapes/patterns.gd")
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://photo_pattern")
	var mode := OS.get_environment("FORCE_MODE")
	if mode == "":
		mode = "modern"
	if not await K.boot(mode):
		quit(1)
		return
	api = K.api
	var ab: Node2D = await K.artboard(Vector2(1000, 800), "Foto", Color.WHITE)
	await K.look_at(ab, 0.7)
	var path := OS.get_environment("PHOTO")
	var file := "user://camiseta.png"
	if path != "":
		file = path
	else:
		photo().save_png(file)
	var sp: Sprite2D = api.add_image(file, Vector2(500, 400))
	K.check("foto en la página", sp != null)
	if sp == null:
		finish()
		return
	if sp.get_rect().size.x > 900.0:
		sp.scale = Vector2.ONE * 900.0 / sp.get_rect().size.x
	var ref := hash(sp.texture.get_image().get_data())
	api.select([sp])
	await K.frames(6)
	var panel := await open_panel(mode)
	K.check("panel abierto", panel != null)
	if panel == null:
		finish()
		return
	K.check("sin patrón: el panel habla de la foto", String(panel.get("_sel_info").text) == panel.tr("Foto: elige un patrón para fundirlo con ella."), String(panel.get("_sel_info").text))
	K.check("una foto no tiene Relleno / Trazo", not (panel.find_child("SlotRow", true, false) as Control).is_visible_in_tree())
	var side: Vector2 = sp.get_rect().size
	var shirt := on_screen(sp, Rect2(-side * Vector2(0.15, 0.1), side * Vector2(0.3, 0.3)))
	var wall := on_screen(sp, Rect2(side * Vector2(-0.48, -0.48), side * Vector2(0.1, 0.1)))
	var clean := await grab()
	var cat: OptionButton = panel.find_child("Category", true, false)
	var pick := func(category: String, id: String) -> void:
		for i in cat.item_count:
			if cat.get_item_metadata(i) == category:
				cat.select(i)
				cat.item_selected.emit(i)
		await K.frames(3)
		await click(panel.find_child("Pat_lib_" + id, true, false))
	await pick.call("Florales", "flowers")
	var f: Dictionary = P.fill_of(sp)
	K.check("clic en «Flores»: su filtro", String(f.get("id", "")) == "lib:flowers" and sp.get_meta("filters", []).size() == 1, str(f))
	K.check("la foto no cambia", hash(sp.texture.get_image().get_data()) == ref)
	K.check("de fábrica, multiplicar", String(f.get("mode", "")) == "multiply")
	K.check("unas 12 veces a lo ancho", absf(P.tile_size(P.get_def("lib:flowers")).x * float(f["scale"]) * 12.0 / side.x - 1.0) < 0.1, str(f["scale"]))
	var with := await grab()
	K.check("se ve en la foto", diff(clean, with, shirt) > 0.03 and diff(clean, with, wall) > 0.03, "%.3f / %.3f" % [diff(clean, with, shirt), diff(clean, with, wall)])
	K.check("filas de foto a la vista; las del color, no", row_visible(panel, "mode") and row_visible(panel, "relief") and row_visible(panel, "keep") and row_visible(panel, "zone") and not row_visible(panel, "color") and not row_visible(panel, "range"))
	await K.shot(mode + "_1_multiplicar")
	# solo la camiseta
	await pick_option(field(panel, "zone"), "color")
	f = P.fill_of(sp)
	K.check("«Un color»: empieza por el del centro de la foto", (f["color"] as Color).r > 0.35 and (f["color"] as Color).g < 0.3 if path == "" else true, str(f["color"]))
	K.check("aparecen color y alcance", row_visible(panel, "color") and row_visible(panel, "range"))
	await K.frames(4)
	with = await grab()
	if path == "":
		K.check("la camiseta sí, la pared no", diff(clean, with, shirt) > 0.03 and diff(clean, with, wall) < 0.004, "%.3f / %.4f" % [diff(clean, with, shirt), diff(clean, with, wall)])
	await K.shot(mode + "_2_solo_color")
	var before := with
	await set_num(panel, "relief", 60.0)
	with = await grab()
	K.check("el relieve mueve el dibujo", diff(before, with, shirt) > 0.02, "%.3f" % diff(before, with, shirt))
	await pick_option(field(panel, "mode"), "soft_light")
	await K.shot(mode + "_3_relieve_luz_suave")
	api.undo()
	await K.frames(5)
	K.check("deshacer: un paso cada vez", String(P.fill_of(sp)["mode"]) == "multiply" and is_equal_approx(float(P.fill_of(sp)["relief"]), 60.0) and is_equal_approx(float(field(panel, "relief").value), 60.0), str(P.fill_of(sp)))
	for m in ["normal", "screen", "overlay", "darken", "lighten", "color", "difference"]:
		await pick_option(field(panel, "mode"), m)
		await K.frames(3)
		await K.shot(mode + "_modo_" + m)
	await pick_option(field(panel, "mode"), "multiply")
	# editar el patrón: copia del documento, y la foto se entera
	before = await grab()
	field(panel, "fg").color = Color(0.05, 0.1, 0.8)
	panel._on_field("fg", Color(0.05, 0.1, 0.8), true)
	await K.frames(5)
	var id := String(P.fill_of(sp)["id"])
	with = await grab()
	K.check("editar el patrón: copia propia y se ve en la foto", not id.begins_with("lib:") and diff(before, with, shirt) > 0.005, "%s %.4f" % [id, diff(before, with, shirt)])
	K.check("la foto cuenta como objeto que lo usa", sp in P.users_of(id))
	# quitar / deshacer
	await click(panel.find_child("Remove", true, false))
	with = await grab()
	K.check("Quitar: la foto, como estaba", not sp.has_meta("filters") and diff(clean, with, shirt) < 0.002, "%.4f" % diff(clean, with, shirt))
	api.undo()
	await K.frames(5)
	K.check("deshacer: vuelve con sus ajustes", String(P.fill_of(sp).get("id", "")) == id and String(P.fill_of(sp).get("zone", "")) == "color", str(P.fill_of(sp)))
	# panel Filtros: la misma tarjeta, con su menú
	var fp: Control = null
	for n in root.find_children("*", "", true, false):
		if n.get_script() and String(n.get_script().resource_path).ends_with("filters_panel.gd"):
			fp = n
	K.check("panel Filtros", fp != null)
	if fp:
		fp.sync_from_selection()
		await K.frames(3)
		var card: Node = fp.find_child("Filter_pattern", true, false)
		K.check("tarjeta «Patrón fundido» en Filtros", card != null)
		if card:
			var b: Button = card.find_child("Row_id", true, false).get_node("Value")
			K.check("dice qué patrón es y lo enseña", b.text != "" and b.icon != null, b.text)
			b.pressed.emit()
			await K.frames(3)
			var pm: PopupMenu = b.get_node("Menu")
			K.check("menú: los del documento y 9 categorías", pm.item_count == 11, str(pm.item_count))
			var sub: PopupMenu = pm.get_item_submenu_node(3)
			sub.about_to_popup.emit()
			K.check("submenú con dibujos", sub.item_count > 3 and sub.get_item_icon(0) != null, str(sub.item_count))
			sub.index_pressed.emit(1)
			pm.hide()
			await K.frames(6)
			K.check("elegir en el menú cambia el patrón", String(P.fill_of(sp)["id"]) == "lib:" + String(P.LIBRARY[P.LIBRARY.keys()[1]][1]), String(P.fill_of(sp)["id"]))
			api.undo()
			await K.frames(5)
	# API: la misma puerta que para las figuras
	K.check("API set_pattern en una foto", api.set_pattern(sp, id, {"mode": "overlay", "scale": 1.5}) and String(P.fill_of(sp)["mode"]) == "overlay" and is_equal_approx(float(P.fill_of(sp)["scale"]), 1.5))
	await K.frames(3)
	# guardar y abrir
	var S = load("res://scripts/canvas/canvas_serializer.gd")
	var d: Dictionary = JSON.parse_string(JSON.stringify(S._serialize_element(sp)))
	var back: Node2D = S._element_from(d)
	ab.add_child(back)
	S._apply_transform(back, d)
	await K.frames(4)
	var g: Dictionary = P.fill_of(back)
	K.check("guardar y abrir", String(g.get("id", "")) == id and String(g.get("mode", "")) == "overlay" and (g["color"] as Color).is_equal_approx(P.fill_of(sp)["color"]), str(g))
	K.check("abierto: con su filtro puesto", back.get_node_or_null("FilterFx") != null)
	back.free()
	await K.frames(3)
	# zoom: textura a la medida
	await K.look_at(ab, 3.0)
	await K.frames(6)
	await K.shot(mode + "_4_zoom")
	await K.look_at(ab, 0.7)
	await K.frames(6)
	# exportar
	var VE = load("res://script_gdscript/system/vector_export.gd")
	var ER = load("res://script_gdscript/system/export_raster.gd")
	K.check("exportar: la foto va como imagen con el patrón", ER.mode_for(sp, "SVG") == "full")
	var out: Dictionary = await K.export_all(ab, "foto_" + mode)
	print("INFO exportado: ", out)
	# coste
	var t0 := Time.get_ticks_usec()
	for i in 20:
		sp.get_node("FilterFx").refresh(false)
	print("BENCH refresco en reposo: %d us" % ((Time.get_ticks_usec() - t0) / 20))
	finish()
