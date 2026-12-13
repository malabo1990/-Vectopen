## Los 32 FILTROS NUEVOS (filter_stack.gd) sobre la app real:
##   · cada uno se guarda, SE VE y cuesta poco por fotograma;
##   · el menú «Añadir filtro» los lista por familias; tarjeta con sus filas;
##   · pila de 8 a la vez; deshacer; guardar en el archivo.
##   godot --path . --screen 1 -s res://test/e2e/filters_stack_e2e.gd   (E2E_OUT=carpeta)
extends SceneTree

const FilterFx = preload("res://script_gdscript/shapes/filter_fx.gd")
const FilterStack = preload("res://script_gdscript/shapes/filter_stack.gd")

var canvas: Node2D
var out := "user://filters_stack"
var fails: Array[String] = []

## Valores para que los filtros neutros por defecto se noten en la prueba.
const OVERRIDES := {
	"brightness_contrast": {"brightness": 30.0, "contrast": 40.0},
	"exposure": {"exposure": 1.0},
	"hue_saturation": {"hue": 90.0},
	"oil_paint": {"radius": 12.0},
	"sharpen": {"amount": 400.0, "radius": 4.0},
}

func _check(cond: bool, msg: String) -> void:
	if not cond:
		fails.append(msg)
		print("E2E FAIL ", msg)

func _initialize() -> void:
	_run.call_deferred()

func _frames(n: int = 3) -> void:
	for i in n:
		await process_frame

func _find_script_node(n: Node, suffix: String) -> Node:
	if n.get_script() and String(n.get_script().resource_path).ends_with(suffix):
		return n
	for c in n.get_children():
		var r := _find_script_node(c, suffix)
		if r:
			return r
	return null

func _grab(r: Rect2i) -> Image:
	await _frames(5)
	var img := root.get_texture().get_image()
	return img.get_region(r.intersection(Rect2i(Vector2i.ZERO, img.get_size())))

func _diff(a: Image, b: Image) -> int:
	var n := 0
	for y in range(0, mini(a.get_height(), b.get_height()), 2):
		for x in range(0, mini(a.get_width(), b.get_width()), 2):
			var ca := a.get_pixel(x, y)
			var cb := b.get_pixel(x, y)
			if absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b) > 0.08:
				n += 1
	return n

func _frame_ms(n: int) -> float:
	var best := INF
	for r in 3:
		var t0 := Time.get_ticks_usec()
		await _frames(n)
		best = minf(best, (Time.get_ticks_usec() - t0) / 1000.0 / n)
	return best

func _set_all(shapes: Array, list: Array) -> void:
	for s in shapes:
		s.set_meta("filters", list.duplicate(true))
		FilterFx.sync(s)

func _run() -> void:
	var env_out := OS.get_environment("E2E_OUT")
	if env_out != "": out = env_out
	DirAccess.make_dir_recursive_absolute(out)
	DisplayServer.window_set_current_screen(mini(1, DisplayServer.get_screen_count() - 1))
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MAXIMIZED)
	change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
	for _w in 600:
		if Engine.has_meta(&"vectopen_startup_done"): break
		await process_frame
	await _frames(30)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	OS.low_processor_usage_mode = false
	var pm = root.get_node_or_null("PerformanceManager")
	if pm:
		pm.target_fps = 0
	canvas = get_first_node_in_group("_vectopen_canvas")
	var ic = root.get_node("InspectorCore")
	var hm = root.get_node("HistoryManager")
	var sm = root.get_node("SelectionManager")
	root.get_node("ThemeManager").set_mode("light")
	var ab: Node2D = canvas.get_node("manager_script").get_active_artboard()
	var shapes: Array = []
	var cols := [Color(0.9, 0.25, 0.2), Color(0.2, 0.5, 0.9), Color(0.95, 0.8, 0.2)]
	for i in 3:
		var r = load("res://script_gdscript/shapes/VectorRectangle.gd").new()
		r.size = Vector2(90, 150)
		r.fill_color = cols[i]
		r.stroke_width = 8.0
		r.stroke_color = Color(0.1, 0.1, 0.15)
		ab.add_child(r)
		r.position = Vector2(100 + i * 90, 100)
		shapes.append(r)
	canvas.switch_tool("move")
	var cam = canvas.get_node_or_null("Camera2D")
	if cam:
		cam.zoom = Vector2.ONE
		cam.global_position = ab.global_position + Vector2(235, 175)
	await _frames(8)
	var xf := canvas.get_viewport().get_canvas_transform()
	var p0: Vector2 = xf * (ab.global_position + Vector2(40, 40))
	var p1: Vector2 = xf * (ab.global_position + Vector2(430, 310))
	var region := Rect2i(Rect2(p0, p1 - p0))

	# ── 1. Cada filtro se ve y cuesta poco ───────────────────────────────
	_set_all(shapes, [])
	var base := await _grab(region)
	var base_ms := await _frame_ms(20)
	var order := FilterStack.order()
	_check(order.size() == 32, "hay 32 filtros nuevos (%d)" % order.size())
	var sheet := Image.create(6 * 200, ceili(order.size() / 6.0) * 140, false, Image.FORMAT_RGBA8)
	sheet.fill(Color.WHITE)
	var worst_ms := 0.0
	var worst := ""
	for i in order.size():
		var t: String = order[i]
		var f := FilterFx.make(t)
		f.merge(OVERRIDES.get(t, {}), true)
		_set_all(shapes, [f])
		var img := await _grab(region)
		var d := _diff(base, img)
		_check(d > 25, "«%s» se ve (%d píxeles distintos)" % [t, d])
		var ms := await _frame_ms(20)
		if ms > worst_ms:
			worst_ms = ms
			worst = t
		print("STACK %-20s diff=%5d  %.2f ms (base %.2f)" % [t, d, ms, base_ms])
		var tile: Image = img.duplicate()
		tile.convert(Image.FORMAT_RGBA8)
		tile.resize(200, 140)
		sheet.blit_rect(tile, Rect2i(0, 0, 200, 140), Vector2i((i % 6) * 200, (i / 6) * 140))
	sheet.save_png(out + "/filtros_32.png")
	print("STACK peor: %s %.2f ms" % [worst, worst_ms])
	_check(worst_ms < base_ms + 8.0, "ningún filtro sube más de 8 ms por fotograma (peor %s %.2f / base %.2f)" % [worst, worst_ms, base_ms])

	# ── 2. Pila de 8 a la vez ────────────────────────────────────────────
	var pile: Array = []
	for t in ["twirl", "sharpen", "oil_paint", "bloom", "hue_saturation", "vignette", "posterize", "scanlines"]:
		var f := FilterFx.make(t)
		f.merge(OVERRIDES.get(t, {}), true)
		pile.append(f)
	_set_all(shapes, pile)
	var pimg := await _grab(region)
	pimg.save_png(out + "/pila_8.png")
	_check(_diff(base, pimg) > 25, "la pila de 8 se ve")
	var pile_ms := await _frame_ms(20)
	print("STACK pila de 8 en 3 objetos: %.2f ms (base %.2f)" % [pile_ms, base_ms])
	_check(pile_ms < base_ms + 12.0, "pila de 8 en 3 objetos < base + 12 ms (%.2f)" % pile_ms)
	_set_all(shapes, [])
	await _frames(3)

	# ── 3. Panel: menú, tarjeta, deshacer, archivo ───────────────────────
	var fx_panel = _find_script_node(root, "panels/effects/effects.gd")
	var panel = fx_panel.get_parent().get_node_or_null("Filters") if fx_panel else null
	_check(panel != null, "existe la pestaña Filtros")
	if panel:
		var items := 0
		var subs := 0
		for k in panel._add_popup.item_count:
			var sub = panel._add_popup.get_item_submenu_node(k)
			if sub:
				subs += 1
				items += sub.item_count
			elif not panel._add_popup.is_item_separator(k):
				items += 1
		_check(items == 40, "el menú tiene 8 + 32 filtros (%d)" % items)
		_check(subs == 4 and panel._add_popup.item_count <= 14, "menú compacto: 4 submenús por familia (%d filas)" % panel._add_popup.item_count)
		# Captura del menú abierto con el submenú Color
		var win: Node = fx_panel.get_parent().owner
		var anc: Node = win
		while anc is CanvasItem:
			(anc as CanvasItem).visible = true
			anc = anc.get_parent()
		fx_panel.get_parent().get_parent().get_node("MarginContainer/HBoxContainer/ButtonFilters").pressed.emit()
		sm.select(shapes[0]); ic._sync_selection()
		panel.sync_from_selection()
		await _frames(4)
		panel._on_add_pressed()
		await _frames(4)
		var subc: PopupMenu = panel._add_popup.get_node("Sub_color")
		subc.position = panel._add_popup.position + Vector2i(panel._add_popup.size.x, 0)
		subc.popup()
		await _frames(6)
		var shot := Image.create(panel._add_popup.size.x + subc.size.x, maxi(panel._add_popup.size.y, subc.size.y), false, Image.FORMAT_RGBA8)
		shot.fill(Color.WHITE)
		for pm2 in [panel._add_popup, subc]:
			var im: Image = pm2.get_texture().get_image() if pm2.get_texture() else null
			if im:
				im.convert(Image.FORMAT_RGBA8)
				shot.blit_rect(im, Rect2i(Vector2i.ZERO, im.get_size()), Vector2i(0 if pm2 == panel._add_popup else panel._add_popup.size.x, 0))
		shot.save_png(out + "/menu.png")
		subc.hide()
		panel._add_popup.hide()
		sm.select(shapes[0]); ic._sync_selection()
		panel.sync_from_selection()
		hm.clear()
		var id: int = panel.menu_order().find("split_toning")
		panel._on_add_id(id)
		await _frames(3)
		var now = ic._read(shapes[0], "filters")
		_check(now is Array and (now as Array).size() == 1 and String(now[0]["type"]) == "split_toning", "añadir desde el menú guarda el filtro")
		var card: Node = panel._list.get_child(0) if panel._list.get_child_count() > 0 else null
		_check(card != null and card.find_children("Row_*", "", true, false).size() == 4, "la tarjeta de Virado partido tiene 4 filas")
		hm.undo()
		await _frames(3)
		now = ic._read(shapes[0], "filters")
		_check(not (now is Array) or (now as Array).is_empty(), "deshacer quita el filtro")
		hm.redo()
		await _frames(2)
		var CS = load("res://scripts/canvas/canvas_serializer.gd")
		var data = CS.serialize_container(ab)
		_check(var_to_str(data).contains("split_toning"), "el filtro se guarda en el archivo")
	_finish()

func _finish() -> void:
	print("E2E RESULT: ", "PASS" if fails.is_empty() else "FAIL (%d)" % fails.size())
	quit(0 if fails.is_empty() else 1)
