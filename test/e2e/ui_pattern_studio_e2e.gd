# =============================================================================
# PATTERN STUDIO, pestaña «Patrón», con RATÓN en el modo FORCE_MODE:
#   · categorías: elegir una enseña sus miniaturas (con imagen);
#   · clic en un motivo nuevo → la caja lo lleva; se dibuja en el lienzo;
#   · separación, filas desplazadas, columnas (excluyentes) y simetría;
#   · «Veces a lo ancho / a lo alto» encaja repeticiones enteras;
#   · un cambio = un deshacer; exportar SVG lleva el mosaico vectorial;
#   · guardar y abrir conserva la colocación y el alto relativo.
# =============================================================================
extends SceneTree
var K
var P
var api

func _init() -> void:
	_run.call_deferred()
	create_timer(110.0).timeout.connect(func() -> void:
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

func panel_visible() -> Control:
	for n in root.find_children("*", "PanelContainer", true, false):
		var s: Script = n.get_script()
		if s and String(s.resource_path).ends_with("pattern_panel.gd") and (n as Control).is_visible_in_tree():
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

func set_num(panel: Control, key: String, v: float) -> void:
	(panel.get("_f")[key] as Control).value_changed.emit(v)
	await K.frames(4)

func finish() -> void:
	print("RESULT: %s" % ("OK" if K.fails == 0 else "FAIL (%d)" % K.fails))
	quit(1 if K.fails else 0)

func _run() -> void:
	P = load("res://script_gdscript/shapes/patterns.gd")
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://pattern_studio")
	var mode := OS.get_environment("FORCE_MODE")
	if mode == "":
		mode = "modern"
	if not await K.boot(mode):
		quit(1)
		return
	api = K.api
	var ab: Node2D = await K.artboard(Vector2(1000, 700), "Patrones", Color.WHITE)
	await K.look_at(ab, 0.7)
	var box = api.add_rect(Vector2(300, 300), Vector2(400, 300), 0.0, "Caja")
	var el = api.add_ellipse(Vector2(750, 300), Vector2(300, 300))
	api.select([box, el])
	await K.frames(4)
	var t0 := Time.get_ticks_msec()
	var panel := await open_panel(mode)
	K.check("panel abierto", panel != null)
	if panel == null:
		finish()
		return
	print("BENCH abrir panel: %d ms" % (Time.get_ticks_msec() - t0))
	K.check("dos pestañas", panel.find_child("Tab_pattern", true, false) != null and panel.find_child("Tab_art", true, false) != null)
	var cat: OptionButton = panel.find_child("Category", true, false)
	K.check("9 categorías", cat.item_count == 9, str(cat.item_count))
	var grid: Container = panel.find_child("LibGrid", true, false)
	for i in cat.item_count:
		cat.select(i)
		cat.item_selected.emit(i)
		await K.frames(2)
		var c := String(cat.get_item_metadata(i))
		K.check("categoría %s: %d miniaturas con imagen" % [c, grid.get_child_count()], grid.get_child_count() == P.LIBRARY[c].size() and grid.get_children().all(func(b): return b.icon != null))
	var pick := func(category: String, id: String) -> void:
		for i in cat.item_count:
			if cat.get_item_metadata(i) == category:
				cat.select(i)
				cat.item_selected.emit(i)
		await K.frames(3)
		await click(panel.find_child("Pat_lib_" + id, true, false))
	await pick.call("Ornamentales", "azulejo")
	K.check("clic en «Azulejo» → las dos figuras", [box, el].all(func(n): return String(P.fill_of(n).get("id", "")) == "lib:azulejo"))
	await K.shot(mode + "_azulejo")
	await pick.call("Florales", "leaves")
	await set_num(panel, "gap_x", 20.0)
	var id := String(P.fill_of(box).get("id", ""))
	K.check("separación: copia en el documento, para las dos", not id.begins_with("lib:") and String(P.fill_of(el)["id"]) == id and is_equal_approx(P.tile_size(P.get_def(id)).x, 68.0), str(P.tile_size(P.get_def(id))))
	await set_num(panel, "row_shift", 50.0)
	K.check("filas desplazadas: mosaico de 2 filas", P.tile_size(P.get_def(id)).is_equal_approx(Vector2(68, 96)), str(P.tile_size(P.get_def(id))))
	await set_num(panel, "col_shift", 25.0)
	var d: Dictionary = P.get_def(id)
	K.check("columnas en lugar de filas", float(d["row_shift"]) == 0.0 and is_equal_approx(float(d["col_shift"]), 0.25) and is_zero_approx(float(panel.get("_f")["row_shift"].value)))
	api.undo()
	await K.frames(4)
	K.check("un deshacer = un cambio", is_equal_approx(float(P.get_def(id)["row_shift"]), 0.5) and is_equal_approx(float(panel.get("_f")["row_shift"].value), 50.0), str(P.get_def(id).get("row_shift")))
	var sym: OptionButton = panel.get("_f")["symmetry"]
	for i in sym.item_count:
		if sym.get_item_metadata(i) == "x":
			sym.select(i)
			sym.item_selected.emit(i)
	await K.frames(4)
	K.check("simetría horizontal: 2 × 2 motivos", P.tile_size(P.get_def(id)).is_equal_approx(Vector2(136, 96)), str(P.tile_size(P.get_def(id))))
	await K.shot(mode + "_hojas_simetria")
	api.select([box])
	await K.frames(4)
	await set_num(panel, "reps_x", 4.0)
	await set_num(panel, "reps_y", 3.0)
	var f: Dictionary = P.fill_of(box)
	var t: Vector2 = P.tile_size(P.get_def(id))
	K.check("4 veces a lo ancho y 3 a lo alto, justas", is_equal_approx(t.x * float(f["scale"]) * 4.0, 400.0) and is_equal_approx(t.y * float(f["scale"]) * float(f["sy"]) * 3.0, 300.0), str(f))
	K.check("los campos lo dicen", is_equal_approx(float(panel.get("_f")["reps_x"].value), 4.0) and is_equal_approx(float(panel.get("_f")["reps_y"].value), 3.0))
	K.check("la otra figura no cambia", is_equal_approx(float(P.fill_of(el)["scale"]), 1.0))
	await K.shot(mode + "_veces")
	var VE = load("res://script_gdscript/system/vector_export.gd")
	var svg: String = VE.to_svg(VE.collect(ab, true))
	K.check("SVG: mosaico vectorial, sin imagen", svg.contains("<pattern") and svg.contains("clipPath") and not svg.contains("data:image"))
	FileAccess.open("user://pattern_studio/sale.svg", FileAccess.WRITE).store_string(svg)
	var path := OS.get_cache_dir().path_join("vectopen_pstudio_%s.vtp" % mode)
	var dr = root.get_node("DataRepository")
	dr.load_project(dr.save_project(path))
	await K.frames(10)
	var found: Array = []
	for a in K.canvas.get_node("ArtboardsContainer").get_children():
		if a.has_method("wake_now"):
			a.wake_now()
			found.append_array(a.find_children("*", "", true, false).filter(func(n): return P.has_fill(n) and String(P.fill_of(n)["id"]) == id))
	K.check("al abrir: colocación y alto relativo", found.size() >= 2 and String(P.get_def(id).get("symmetry", "")) == "x" and found.any(func(n): return is_equal_approx(float(P.fill_of(n).get("sy", 1.0)), float(f["sy"]))), str(found.size()))
	DirAccess.remove_absolute(path)
	finish()
