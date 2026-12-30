# =============================================================================
# PATTERN STUDIO, pestaña «Arte procedural», con RATÓN en el modo FORCE_MODE:
#   · un clic en la galería crea el dibujo (página o figura elegida) y lo elige;
#   · solo salen los ajustes que ese generador usa; arrastrar un campo dibuja
#     en vivo y cuenta como un deshacer;
#   · semilla al azar, paleta, color suelto, añadir color, sin fondo;
#   · otro generador conserva colores; tirador de esquina; trazados.
# =============================================================================
extends SceneTree
var K
var P
var api

func _init() -> void:
	_run.call_deferred()
	create_timer(45.0).timeout.connect(func() -> void:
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

func drag(from: Vector2, to: Vector2, steps := 12) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = from
	mm.global_position = from
	Input.parse_input_event(mm)
	await K.frames(2)
	mouse(from, true)
	await K.frames(2)
	for i in steps:
		var m := InputEventMouseMotion.new()
		m.position = from.lerp(to, (i + 1.0) / steps)
		m.global_position = m.position
		m.relative = (to - from) / steps
		m.button_mask = MOUSE_BUTTON_MASK_LEFT
		Input.parse_input_event(m)
		await K.frames(1)
	mouse(to, false)
	await K.frames(4)

func see(c: Control) -> void:
	var sc: Node = c.get_parent()
	while sc:
		if sc is ScrollContainer:
			(sc as ScrollContainer).ensure_control_visible(c)
		sc = sc.get_parent()
	await K.frames(3)

func finish() -> void:
	print("RESULT: %s" % ("OK" if K.fails == 0 else "FAIL (%d)" % K.fails))
	quit(1 if K.fails else 0)

func rows(panel: Control) -> Array:
	return panel.find_child("ArtControls", true, false).get_children().filter(func(c): return String(c.name).begins_with("Row_")).map(func(c): return String(c.name).trim_prefix("Row_"))

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://art_panel")
	P = load("res://script_gdscript/shapes/art_object.gd")
	var mode := OS.get_environment("FORCE_MODE")
	if mode == "":
		mode = "modern"
	if not await K.boot(mode):
		quit(1)
		return
	api = K.api
	var ab: Node2D = await K.artboard(Vector2(1000, 700), "Arte", Color.WHITE)
	await K.look_at(ab, 0.6)
	var sm = root.get_node("SelectionManager")
	var star = api.add_star(Vector2(500, 350), 300.0, 6)
	api.select([star])
	await K.frames(4)
	var panel := await open_panel(mode)
	K.check("panel abierto", panel != null)
	if panel == null:
		finish()
		return
	var t0 := Time.get_ticks_msec()
	await click(panel.find_child("Tab_art", true, false))
	print("BENCH abrir la pestaña: %d ms" % (Time.get_ticks_msec() - t0))
	await K.frames(20)
	var gal: Container = panel.find_child("ArtGallery", true, false)
	K.check("galería con miniaturas", gal != null and gal.get_child_count() == 13 and gal.get_children().all(func(b): return b.icon != null))
	await K.shot(mode + "_0_galeria")
	# ── crear dentro de la estrella ──
	await click(gal.get_node("Gen_ht_radial"))
	await K.frames(6)
	var g = sm.get_active()
	K.check("un clic: dibujo dentro de la estrella y elegido", P.is_art(g) and (P.params(g).get("clip", []) as Array).size() == 24 and g.get_index() == star.get_index() + 1, str(g))
	if not P.is_art(g):
		finish()
		return
	K.check("sus ajustes: sin semilla ni frecuencia", rows(panel) == ["tone", "shape", "cell", "size", "angle", "contrast", "inks"], str(rows(panel)))
	await K.shot(mode + "_1_creado")
	# ── arrastrar un campo ──
	var art: Control = panel.find_child("ArtPage", true, false)
	var f: Control = art.get("_f")["cell"]
	await see(f)
	var c0 := float(P.params(g)["cell"])
	var at := f.get_global_rect().get_center()
	await drag(at, at + Vector2(40, 0))
	await K.frames(10)
	var c1 := float(P.params(g)["cell"])
	K.check("arrastrar «Separación» la aumenta", c1 > c0 + 5.0 and is_equal_approx(float(f.value), c1), "%s → %s" % [c0, c1])
	K.hm.undo(); await K.frames(6)
	K.check("un arrastre = un deshacer", is_equal_approx(float(P.params(g)["cell"]), c0) and is_equal_approx(float((art.get("_f")["cell"]).value), snappedf(c0, 0.01)), str(P.params(g)["cell"]))
	# ── otro generador ──
	var cat: OptionButton = panel.find_child("ArtCategory", true, false)
	cat.select(2)
	cat.item_selected.emit(2)
	await K.frames(12)
	await click(gal.get_node("Gen_voronoi"))
	K.check("con el dibujo elegido, lo cambia (no crea otro)", String(P.params(g)["type"]) == "voronoi" and ab.get_children().filter(func(n): return P.is_art(n)).size() == 1 and P.params(g)["colors"].size() == 1)
	K.check("conserva la figura que llena", (P.params(g).get("clip", []) as Array).size() == 24)
	# ── colores ──
	await click(panel.find_child("Pal_Océano", true, false))
	K.check("paleta: 5 colores y fondo", P.params(g)["colors"].size() == 5 and P.layers_of(g).size() == 6, str(P.layers_of(g).size()))
	await click(panel.find_child("ArtMore", true, false))
	K.check("añadir color", P.params(g)["colors"].size() == 6 and P.layers_of(g).size() == 7)
	await click(panel.find_child("ArtLess", true, false))
	await click(panel.find_child("ArtNoBg", true, false))
	K.check("quitar color y fondo", P.params(g)["colors"].size() == 5 and P.layers_of(g).size() == 5 and String(P.params(g)["bg"]) == "", str(P.layers_of(g).size()))
	K.hm.undo(); await K.frames(6)
	K.check("deshacer devuelve el fondo", P.layers_of(g).size() == 6)
	var cp: ColorPickerButton = panel.find_child("Col_2", true, false)
	cp.color_changed.emit(Color("ff3366"))
	await K.frames(10)
	cp.color_changed.emit(Color("ff6699"))
	cp.color = Color("ff6699")
	await K.frames(10)
	cp.popup_closed.emit()
	await K.frames(6)
	K.check("color suelto", P.params(g)["colors"][1] == "#ff6699" and P.layers_of(g)[2].fill_color.is_equal_approx(Color("ff6699")))
	K.hm.undo(); await K.frames(6)
	K.check("un deshacer", P.params(g)["colors"][1] == "#13717e", str(P.params(g)["colors"]))
	var s0 := int(P.params(g)["seed"])
	await click(panel.find_child("ArtRandom", true, false))
	K.check("semilla al azar", int(P.params(g)["seed"]) != s0 and int(art.get("_f")["seed"].value) == int(P.params(g)["seed"]))
	await click(panel.find_child("ArtHarmony", true, false))
	K.check("armonía al azar: 5 colores nuevos", P.params(g)["colors"].size() == 5 and P.params(g)["colors"][0] != "#0b3c49")
	await K.shot(mode + "_2_voronoi")
	# ── página entera (sin nada elegido) ──
	api.delete([star])
	api.select([])
	await K.frames(4)
	K.check("sin selección: solo la galería", not art.get("_card_set").visible and art.get("_info").text != "")
	cat.select(3)
	cat.item_selected.emit(3)
	await K.frames(8)
	await click(gal.get_node("Gen_flow_field"))
	await K.frames(4)
	var g2 = sm.get_active()
	K.check("llena la página", P.is_art(g2) and P.params(g2)["size_px"] == [1000.0, 700.0], str(P.params(g2).get("size_px")) if P.is_art(g2) else "")
	await K.shot(mode + "_3_flujo")
	# ── tirador de esquina ──
	var cam: Transform2D = ab.get_viewport().get_canvas_transform() * ab.get_global_transform()
	await drag(cam * Vector2(1000, 700), cam * Vector2(600, 420))
	await K.frames(30)
	var sz: Array = P.params(g2)["size_px"]
	K.check("tirador: el dibujo se rehace a esa medida", absf(float(sz[0]) - 600.0) < 12.0 and absf(float(sz[1]) - 420.0) < 12.0 and P.layers_of(g2).all(func(c): return c.scale == Vector2.ONE) and not P.busy(), str(sz))
	await K.shot(mode + "_4_tirador")
	K.hm.undo(); await K.frames(8)
	K.check("deshacer el tirador", P.params(g2)["size_px"] == [1000.0, 700.0] and P.layers_of(g2)[0].subpaths.is_empty(), str(P.params(g2)["size_px"]))
	# ── trazados ──
	api.select([g2])
	await K.frames(3)
	await click(panel.find_child("ArtExpand", true, false))
	K.check("en trazados: ya es un grupo normal", not P.is_art(g2) and g2.get_child_count() == 6 and not art.get("_card_set").visible)
	finish()
