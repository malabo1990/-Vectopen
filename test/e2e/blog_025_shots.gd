# =============================================================================
# CAPTURAS DEL BLOG 0.2.5-beta, con la interfaz en INGLÉS. Guarda PNG en
# user://blog_025/ (recortes del panel o de la zona útil); luego se pasan a
# .webp para la web. No guarda nada del usuario (run_e2e.sh protege sus .cfg).
#   E2E_TIMEOUT=900 bash test/run_e2e.sh blog_025_shots
# =============================================================================
extends SceneTree

var K
var api
var OUT := "user://blog_025"

func _init() -> void:
	_run.call_deferred()
	create_timer(880.0).timeout.connect(func() -> void:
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
	var p := c.get_global_rect().get_center()
	var mm := InputEventMouseMotion.new()
	mm.position = p
	mm.global_position = p
	Input.parse_input_event(mm)
	await K.frames(1)
	mouse(p, true)
	await K.frames(1)
	mouse(p, false)
	await K.frames(6)

## Guarda la pantalla entera o solo `rect` (con margen).
func snap(name: String, rect: Rect2 = Rect2(), pad: float = 0.0) -> void:
	await K.frames(4)
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	if rect.size != Vector2.ZERO:
		var r := Rect2i(rect.grow(pad)).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
		img = img.get_region(r)
	img.save_png(OUT.path_join(name + ".png"))
	print("SHOT ", name, " ", img.get_size())

func by_script(suffix: String) -> Control:
	for n in root.find_children("*", "", true, false):
		if n.get_script() and String(n.get_script().resource_path).ends_with(suffix) and (n as Control).is_visible_in_tree():
			return n
	return null

func grad(cols: Array) -> Gradient:
	var g := Gradient.new()
	var off := PackedFloat32Array()
	var cs := PackedColorArray()
	for i in cols.size():
		off.append(float(i) / maxf(1, cols.size() - 1))
		cs.append(cols[i])
	g.offsets = off
	g.colors = cs
	return g

func boot(mode: String) -> bool:
	root.get_node("LanguageManager").set_locale("en", false)
	var ok: bool = await K.boot(mode)
	api = K.api
	root.get_node("LanguageManager").set_locale("en", false)
	await K.frames(10)
	return ok

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, OUT)
	# ── 1. PATRONES (Modern) ────────────────────────────────────────────────
	if not await boot("modern"):
		quit(1)
		return
	var ab: Node2D = await K.artboard(Vector2(1200, 800), "Patterns", Color("#fbf7ef"))
	await K.look_at(ab, 0.62)
	var specs := [["lib:stripes_diag", Vector2(220, 230), "rect", "Stripes"], ["lib:dots", Vector2(600, 230), "ellipse", "Dots"],
		["lib:hexagons", Vector2(980, 230), "star", "Hexagons"], ["lib:bricks", Vector2(220, 580), "rect", "Bricks"],
		["lib:waves", Vector2(600, 580), "ellipse", "Waves"], ["lib:stars", Vector2(980, 580), "star", "Stars"]]
	var shapes: Array = []
	for sp in specs:
		var n
		match String(sp[2]):
			"rect": n = api.add_rect(sp[1], Vector2(300, 260), 24.0)
			"ellipse": n = api.add_ellipse(sp[1], Vector2(300, 260))
			_: n = api.add_star(sp[1], 150, 6, 0.55)
		n.name = String(sp[3])
		api.set_props(n, {"stroke_width": 3.0, "stroke_color": Color("#2b2f3a")})
		api.set_pattern(n, String(sp[0]), {"scale": 1.0})
		shapes.append(n)
	api.select([shapes[4]])
	await K.frames(10)
	root.get_node("GlobalEvents").emit_safe("request_floating_panel", "panel__patterns")
	await K.frames(20)
	await snap("01_patterns")
	root.get_node("GlobalEvents").emit_safe("request_floating_panel", "panel__patterns")
	await K.frames(5)

	# ── 2. EFECTOS DE FORMA (Modern) ────────────────────────────────────────
	var ab2: Node2D = await K.artboard(Vector2(1200, 800), "Shape effects", Color.WHITE)
	ab.visible = false
	await K.look_at(ab2, 0.62)
	var title = api.add_text(Vector2(250, 90), "SHAPE EFFECTS", 92, Color("#3b1d63"))
	title.name = "Title (Arc)"
	api.add_path_effect(title, "Arc", {"bend": 35.0})
	var flower = api.add_ellipse(Vector2(250, 520), Vector2(120, 46))
	flower.name = "Petal (Radial repeat)"
	api.set_props(flower, {"stroke_width": 0.0})
	flower.fill_color = Color("#ff7a59")
	api.add_path_effect(flower, "Radial Repeat", {"copies": 10, "radius": 120.0})
	var waver = api.add_rect(Vector2(620, 520), Vector2(260, 260), 0.0)
	waver.name = "Square (Wave)"
	api.set_props(waver, {"stroke_width": 0.0})
	waver.fill_color = Color("#2fb3a6")
	api.add_path_effect(waver, "Wave", {"amplitude": 18.0, "length": 70.0})
	var tw = api.add_star(Vector2(980, 520), 150, 5, 0.45)
	tw.name = "Star (Twist)"
	api.set_props(tw, {"stroke_width": 0.0})
	tw.fill_color = Color("#3366e6")
	api.add_path_effect(tw, "Twist", {"angle": 70.0})
	api.select([flower])
	await K.frames(15)
	await snap("02_shape_effects")
	ab.visible = true

	# ── 3. CONFIGURACIÓN ────────────────────────────────────────────────────
	root.get_node("GlobalEvents").emit_safe("request_settings_dialog")
	await K.frames(20)
	var win: Control = root.find_child("MANAGER WINDWS_REGLA", true, false)
	win.user_moved = false
	root.get_node("GlobalEvents").emit_safe("request_settings_dialog")
	await K.frames(3)
	root.get_node("GlobalEvents").emit_safe("request_settings_dialog")
	await K.frames(10)
	await snap("03_settings", win.get_global_rect(), 18)
	win._search.text = "guide"
	win._on_search("guide")
	await K.frames(8)
	await snap("03b_settings_search", win.get_global_rect(), 18)
	win._search.text = ""
	win._on_search("")
	root.get_node("GlobalEvents").emit_safe("request_settings_dialog")
	await K.frames(5)

	# ── 4. IMPRIMIR ─────────────────────────────────────────────────────────
	await K.look_at(ab, 0.62)
	var pw: Window = api.print_dialog()
	await K.frames(20)
	pw.ui_marks.button_pressed = true
	await K.frames(6)
	await snap("04_print", Rect2(Vector2(pw.position) - Vector2(0, 30), Vector2(pw.size) + Vector2(0, 30)), 0)
	pw.queue_free()
	await K.frames(4)

	# ── 6. SMART: relleno / trazo y pincel a relleno ────────────────────────
	if not await boot("smart"):
		quit(1)
		return
	var ab3: Node2D = await K.artboard(Vector2(1000, 700), "Smart", Color.WHITE)
	await K.look_at(ab3, 0.75)
	var blob = api.add_ellipse(Vector2(380, 330), Vector2(320, 240))
	blob.name = "Badge"
	blob.fill_color = Color("#ffd36b")
	api.set_props(blob, {"stroke_width": 10.0, "stroke_color": Color("#c2456b")})
	api.select([blob])
	await K.frames(6)
	root.get_node("GlobalEvents").emit_safe("request_floating_panel", "pickr_color_windows")
	await K.frames(15)
	var pick: Control = null
	for n in root.find_children("pickr_color_windows", "Control", true, false):
		if n.is_visible_in_tree():
			pick = n
	var sw: Control = null
	for n in root.find_children("FillStrokeSwatches", "", true, false):
		if (n as Control).is_visible_in_tree():
			sw = n
	if sw:
		await click(sw.get("stroke_sw"))
	if pick:
		await snap("06_smart_fill_stroke", pick.get_global_rect(), 8)
	if sw:
		await click(sw.get("fill_sw"))
	root.get_node("GlobalEvents").emit_safe("request_floating_panel", "pickr_color_windows")
	await K.frames(5)
	# ── 5. TECLADO: esquema Illustrator ─────────────────────────────────────
	var kb: Control = null
	for n in root.find_children("*", "PanelContainer", true, false):
		if n.get_script() and String(n.get_script().resource_path).ends_with("InputConfigPanel.gd"):
			kb = n
	if kb:
		kb.visible = true
		kb.call("ensure_built")
		await K.frames(6)
		var opt: OptionButton = kb.find_child("Scheme", true, false)
		for i in opt.item_count:
			if String(opt.get_item_metadata(i)) == "illustrator":
				opt.select(i)
				opt.item_selected.emit(i)
		await K.frames(8)
		print("KB rect ", kb.get_global_rect())
		await snap("05_shortcuts", kb.get_global_rect(), 10)
		for i in opt.item_count:
			if String(opt.get_item_metadata(i)) == "vectopen":
				opt.select(i)
				opt.item_selected.emit(i)
		kb.visible = false

	# pincel → relleno
	var BT = load("res://script_gdscript/tools/brushtool.gd")
	BT.auto_fill = true
	K.canvas.switch_tool("brush")
	root.get_node("GlobalEvents").emit_safe("request_tool_panel", "brush")
	await K.frames(10)
	for cbx in root.find_children("AutoFill", "CheckBox", true, false):
		(cbx as CheckBox).set_pressed_no_signal(true)
	var bpn: Control = by_script("panel_brush.gd")
	if bpn:
		bpn._spin_size.value = 16.0
		bpn._on_size_spin_changed(16.0)
		bpn._sync_from_tool()
	var vp: Transform2D = K.canvas.get_viewport().get_canvas_transform()
	var a: Vector2 = vp * ab3.to_global(Vector2(560, 520))
	var mm := InputEventMouseMotion.new()
	mm.position = a
	mm.global_position = a
	Input.parse_input_event(mm)
	await K.frames(2)
	mouse(a, true)
	await K.frames(1)
	for i in range(1, 40):
		var m2 := InputEventMouseMotion.new()
		m2.position = a + Vector2(i * 7, sin(i * 0.35) * 45)
		m2.global_position = m2.position
		m2.relative = Vector2(7, 0)
		m2.button_mask = MOUSE_BUTTON_MASK_LEFT
		m2.pressure = 0.4 + 0.6 * sin(i / 39.0 * PI)
		Input.parse_input_event(m2)
		await process_frame
	mouse(a + Vector2(273, 0), false)
	await K.frames(12)
	BT.auto_fill = false
	var bp: Control = by_script("panel_brush.gd")
	if bp:
		var shape_rect := Rect2(a - Vector2(30, 90), Vector2(340, 180))
		await snap("07_brush_vector_fill", bp.get_global_rect().merge(shape_rect), 12)
	K.canvas.switch_tool("move")
	await K.frames(4)

	# ── 7. PANELES DE HERRAMIENTA UNIFICADOS ────────────────────────────────
	var i_p := 0
	for pn in ["polygon", "text", "bezier", "light", "blend", "table"]:
		root.get_node("GlobalEvents").emit_safe("request_tool_panel", pn)
		await K.frames(12)
		for c in root.find_children(pn, "Control", true, false):
			if c.is_visible_in_tree():
				await snap("08_panel_%d_%s" % [i_p, pn], c.get_global_rect(), 0)
				i_p += 1
				break
	root.get_node("GlobalEvents").emit_safe("request_tool_panel", "")

	# ── 8. PRO ──────────────────────────────────────────────────────────────
	if not await boot("professional"):
		quit(1)
		return
	for old in K.cont.get_children():
		if old.has_method("wake_now"):
			old.visible = false
	var ab4: Node2D = await K.artboard(Vector2(1200, 800), "Poster", Color("#141a3a"))
	await K.look_at(ab4, 0.55)
	var bg = api.add_rect(Vector2(600, 400), Vector2(1200, 800), 0.0, "Background")
	bg.name = "Background"
	api.set_props(bg, {"stroke_width": 0.0})
	bg.fill_gradient = grad([Color("#141a3a"), Color("#3b1d63"), Color("#c2456b")])
	bg.fill_gradient_type = 0
	bg.fill_gradient_angle = 90.0
	var sun = api.add_ellipse(Vector2(600, 360), Vector2(420, 420), "Sun")
	sun.name = "Sun"
	api.set_props(sun, {"stroke_width": 0.0})
	sun.fill_gradient = grad([Color("#ffd36b"), Color("#ff7a59"), Color("#ff3d77")])
	sun.fill_gradient_type = 0
	sun.fill_gradient_angle = 90.0
	api.set_pattern(sun, "lib:stripes", {"scale": 2.0, "opacity": 0.35})
	var t2 = api.add_text(Vector2(300, 600), "SUMMER NIGHTS", 84, Color.WHITE)
	t2.name = "Title"
	api.add_effect(t2, "Drop Shadow", {"distance": 6.0})
	api.select([sun])
	await K.frames(20)
	await snap("09_pro")

	# ── 9. 50 000 FIGURAS ───────────────────────────────────────────────────
	ab4.visible = false
	var ab5: Node2D = await K.artboard(Vector2(6000, 6000), "50,000 shapes", Color.WHITE)
	var B = load("res://test/e2e/bulk_benchmark_e2e.gd")
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var data: Array = []
	for i in 50000:
		data.append(B.make_item(rng, i, 15.0 + (i % 224) * 26.5, 15.0 + int(i / 224) * 26.5))
	load("res://scripts/canvas/canvas_serializer.gd").instantiate_elements(ab5, data)
	api.select([])
	await K.look_at(ab5, 0.42)
	K.canvas.camera.position = ab5.global_position + Vector2(1500, 1000)
	await K.frames(30)
	await snap("10_50k_shapes")
	print("RESULT: OK")
	quit(0)
