# =============================================================================
# PANEL PATRONES con la interfaz real (Smart, Modern, Pro):
#   · se abre al lado de Efectos (botón de la barra / sección / pestaña);
#   · clic en una miniatura → rectángulo, elipse, estrella y trazado con
#     patrón (se ve: hay dos colores dentro del rectángulo);
#   · escala del objeto, deshacer; «Quitar» y deshacer;
#   · «Desde selección» crea un patrón del documento;
#   · guardar y abrir lo conserva; exportar SVG lleva <pattern>;
#   · 2000 figuras con el mismo patrón: ms por fotograma.
# =============================================================================
extends SceneTree

const P = preload("res://script_gdscript/shapes/patterns.gd")
var K
var api

func _init() -> void:
	_run.call_deferred()
	create_timer(900.0).timeout.connect(func() -> void:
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

func move_to(p: Vector2) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = p
	mm.global_position = p
	Input.parse_input_event(mm)

func reveal(c: Control) -> void:
	var sc: Node = c.get_parent()
	while sc:
		if sc is ScrollContainer:
			(sc as ScrollContainer).ensure_control_visible(c)
		sc = sc.get_parent()
	await K.frames(3)

func click(c: Control) -> void:
	await reveal(c)
	var p := c.get_global_rect().get_center()
	move_to(p)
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
	match mode:
		"smart":
			var b: Button = null
			for x in root.find_children("ButtonPatterns", "Button", true, false):
				if (x as Control).is_visible_in_tree():
					b = x
			K.check("smart: botón Patrones en la barra, al lado de Efectos", b != null)
			if b:
				var fx := b.get_parent().get_node_or_null("Button2")
				K.check("smart: justo después del botón Efectos", fx != null and b.get_index() == fx.get_index() + 1)
				await click(b)
				var tp = b.get("target_panel")
				print("DBG smart: destino=%s visible=%s en_árbol_visible=%s padre=%s rect=%s" % [tp, tp.visible if tp else null, tp.is_visible_in_tree() if tp else null, tp.get_parent().get_path() if tp else null, tp.get_global_rect() if tp else null])
		"modern":
			# ya NO va siempre en el inspector: botón Patrones de la barra
			var mb: Button = null
			for x in root.find_children("BtnPatterns", "Button", true, false):
				if (x as Control).is_visible_in_tree():
					mb = x
			K.check("modern: botón Patrones en la barra de arriba", mb != null)
			if mb:
				await click(mb)
		"professional":
			var pro := root.find_children("*", "", true, false).filter(func(n): return n.get_script() and String(n.get_script().resource_path).ends_with("pro_studio.gd"))
			if not pro.is_empty():
				var tab: Button = pro[0]._tab_button("b", "Patrones")
				K.check("pro: pestaña Patrones al lado de Efectos", tab != null)
				if tab:
					await click(tab)
	await K.frames(6)
	return panel_visible()

func shape_targets(ab: Node2D) -> Array:
	var r = api.add_rect(Vector2(200, 200), Vector2(220, 160), 0.0, "Caja")
	var e = api.add_ellipse(Vector2(520, 200), Vector2(180, 140))
	var s = api.add_star(Vector2(800, 200), 90, 5)
	var pth = api.add_path(PackedVector2Array([Vector2(150, 450), Vector2(400, 420), Vector2(380, 620), Vector2(170, 600)]), true, "Trazo")
	return [r, e, s, pth]

func colors_in(rect: Rect2i, img: Image) -> int:
	var seen := {}
	for y in range(rect.position.y, rect.end.y, 3):
		for x in range(rect.position.x, rect.end.x, 3):
			var c := img.get_pixel(x, y)
			seen["%d,%d,%d" % [int(c.r * 8), int(c.g * 8), int(c.b * 8)]] = true
	return seen.size()

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://pattern_panel")
	for mode in ["smart", "modern", "professional"]:
		if not await K.boot(mode):
			quit(1)
			return
		api = K.api
		var ab: Node2D = await K.artboard(Vector2(1100, 800), "Patrones " + mode, Color.WHITE)
		await K.look_at(ab, 0.7)
		var ts := shape_targets(ab)
		api.select(ts)
		await K.frames(4)
		var panel := await open_panel(mode)
		K.check("%s: panel Patrones visible" % mode, panel != null)
		if panel == null:
			continue
		var thumb: Button = panel.find_child("Pat_lib_stripes", true, false)
		print("DBG %s: seleccionadas antes del clic = %d" % [mode, root.get_node("SelectionManager").get_selected().size()])
		K.check("%s: miniatura «Rayas» con imagen" % mode, thumb != null and thumb.icon != null)
		await click(thumb)
		var ok := ts.all(func(n): return P.has_fill(n) and String(P.fill_of(n)["id"]) == "lib:stripes")
		K.check("%s: clic en la miniatura → las 4 figuras con patrón" % mode, ok, str(ts.map(func(n): return P.fill_of(n).get("id", ""))))
		await K.frames(6)
		await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		var rs := Rect2i(K.canvas.get_viewport().get_canvas_transform() * (ab.to_global(Vector2(130, 140))), Vector2i(100, 100))
		var nc := colors_in(rs, img)
		K.check("%s: se ven las rayas (≥2 colores en la caja)" % mode, nc >= 2, str(nc))
		await K.shot("%s_rayas" % mode)
		# escala del objeto + deshacer
		var f_scale: Control = panel.get("_f")["scale"]
		f_scale.value_changed.emit(250.0)
		await K.frames(3)
		K.check("%s: escala 250 %% en las figuras" % mode, is_equal_approx(float(P.fill_of(ts[0]).get("scale", 0.0)), 2.5), str(P.fill_of(ts[0]).get("scale")))
		api.undo()
		await K.frames(3)
		K.check("%s: deshacer la escala" % mode, is_equal_approx(float(P.fill_of(ts[0]).get("scale", 0.0)), 1.0), str(P.fill_of(ts[0]).get("scale")))
		# color del patrón (copia al documento) → las 4 cambian juntas
		var f_fg: ColorPickerButton = panel.get("_f")["fg"]
		f_fg.color = Color(0.9, 0.1, 0.1)
		f_fg.popup_closed.emit()
		await K.frames(3)
		var id2 := String(P.fill_of(ts[0]).get("id", ""))
		K.check("%s: editar el color crea un patrón del documento usado por las 4" % mode, id2 != "" and not id2.begins_with("lib:") and ts.all(func(n): return String(P.fill_of(n).get("id", "")) == id2), id2)
		K.check("%s: el patrón del documento aparece en «Del documento»" % mode, panel.find_child("Pat_" + id2, true, false) != null)
		# quitar + deshacer
		await click(panel.find_child("Remove", true, false))
		K.check("%s: «Quitar» deja las figuras sin patrón" % mode, ts.all(func(n): return not P.has_fill(n)))
		api.undo()
		await K.frames(3)
		K.check("%s: deshacer «Quitar»" % mode, ts.all(func(n): return P.has_fill(n)))
		# desde selección
		var motif = api.add_star(Vector2(950, 600), 25, 5)
		motif.fill_color = Color(0.1, 0.5, 0.2)
		api.select([motif])
		await K.frames(4)
		var before := P.order().size()
		await click(panel.find_child("FromSelection", true, false))
		K.check("%s: «Desde selección» crea un patrón vectorial" % mode, P.order().size() == before + 1)
		if P.order().is_empty():
			continue
		var vid := String(P.order()[-1])
		K.check("%s: su motivo es SVG" % mode, String(P.get_def(vid).get("kind", "")) == "vector" and P.texture(vid, 1.0) != null)
		api.select([ts[0]])
		await K.frames(3)
		await click(panel.find_child("Pat_" + vid, true, false))
		K.check("%s: aplicarlo a la caja" % mode, String(P.fill_of(ts[0]).get("id", "")) == vid)
		# guardar / abrir
		var path := OS.get_cache_dir().path_join("vectopen_patterns_%s.vtp" % mode)
		var dr = root.get_node("DataRepository")
		var saved: String = dr.save_project(path)
		K.check("%s: se guarda" % mode, saved != "")
		dr.load_project(saved)
		await K.frames(10)
		var ab2: Node2D = null
		var withp: Array = []
		for a in K.canvas.get_node("ArtboardsContainer").get_children():
			if a.has_method("wake_now"):
				a.wake_now()
				var w: Array = a.find_children("*", "", true, false).filter(func(n): return P.has_fill(n))
				if w.size() > withp.size():
					withp = w
					ab2 = a
		K.check("%s: al abrir, las 4 figuras siguen con patrón" % mode, withp.size() >= 4, str(withp.size()))
		K.check("%s: y los patrones del documento" % mode, not P.get_def(vid).is_empty() and not P.get_def(id2).is_empty())
		var VE = load("res://script_gdscript/system/vector_export.gd")
		var svg: String = VE.to_svg(VE.collect(ab2, true)) if ab2 else ""
		K.check("%s: exportar SVG con <pattern>" % mode, svg.contains("<pattern"))
		DirAccess.remove_absolute(path)
	# rendimiento: 2000 figuras con el mismo patrón
	var ab3: Node2D = await K.artboard(Vector2(4000, 3000), "Muchos", Color.WHITE)
	await K.look_at(ab3, 0.25)
	for i in 2000:
		var r = api.add_rect(Vector2(60 + (i % 50) * 78, 60 + int(i / 50) * 70), Vector2(60, 50))
		P.apply(r, "lib:dots" if i % 2 else "lib:bricks", {"scale": 0.8})
	root.get_node("HistoryManager").clear()
	var pm = root.get_node("PerformanceManager")
	pm.set_idle_render(false)
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await K.frames(20)
	var ms: float = await K.frame_ms("patron_2000", 40)
	K.check("2000 figuras con patrón: < 16 ms por fotograma", ms < 16.0, "%.1f ms" % ms)
	await K.shot("muchos")
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
