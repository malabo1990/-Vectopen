# =============================================================================
# TRAZADO COMPUESTO (varias partes en un VectorPath) con RATÓN:
#   · su caja, el clic y el recuadro de selección cuentan TODAS las partes
#     (antes, solo la primera: el punto de una «i» quedaba fuera);
#   · agrandar con el tirador escala todas; deshacer las devuelve;
#   · abierto (muchas líneas en un objeto): se dibujan todas, sin cerrarse;
#     guardar / abrir y SVG las conservan.
# =============================================================================
extends SceneTree
var K
var mt

func _init() -> void:
	_run.call_deferred()
	create_timer(80.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func scr(p: Vector2) -> Vector2:
	return K.canvas.get_viewport().get_canvas_transform() * p

func mouse(p: Vector2, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.position = p
	ev.global_position = p
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	Input.parse_input_event(ev)

func motion(p: Vector2, held: bool) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = p
	mm.global_position = p
	mm.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	Input.parse_input_event(mm)

func click(p: Vector2) -> void:
	motion(p, false)
	await K.frames(3)
	mouse(p, true)
	await K.frames(2)
	mouse(p, false)
	await K.frames(5)

func drag(a: Vector2, b: Vector2) -> void:
	motion(a, false)
	await K.frames(3)
	mouse(a, true)
	await K.frames(3)
	for i in range(1, 9):
		motion(a.lerp(b, i / 8.0), true)
		await K.frames(2)
	mouse(b, false)
	await K.frames(6)

func ring(c: Vector2, r: float) -> Curve2D:
	var o := Curve2D.new()
	for p in [Vector2(-r, -r), Vector2(r, -r), Vector2(r, r), Vector2(-r, r)]:
		o.add_point(c + p)
	return o

func extent(p: Path2D) -> Rect2:
	var out := Rect2()
	var first := true
	for c in [p.curve] + Array(p.subpaths):
		for i in c.point_count:
			var q: Vector2 = p.to_global(c.get_point_position(i))
			if first:
				out = Rect2(q, Vector2.ZERO)
				first = false
			else:
				out = out.expand(q)
	return out

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://compound_path")
	if not await K.boot("modern"):
		quit(1)
		return
	var ab: Node2D = await K.artboard(Vector2(900, 600), "Compuesto", Color.WHITE)
	await K.look_at(ab, 0.8)
	var api = K.api
	for x in root.find_children("*", "", true, false):
		if x.get_script() and String(x.get_script().resource_path).ends_with("/MoveTool.gd"):
			mt = x
	# tres cuadros separados y un hueco en el primero
	var p = api.add_path(PackedVector2Array([Vector2(100, 200), Vector2(200, 200), Vector2(200, 300), Vector2(100, 300)]), true, "Partes")
	var subs: Array[Curve2D] = [ring(Vector2(150, 250), 20.0), ring(Vector2(400, 250), 50.0), ring(Vector2(400, 450), 50.0)]
	var off: Vector2 = Vector2(100, 200) - p.curve.get_point_position(0)
	for c in subs:
		for i in c.point_count:
			c.set_point_position(i, c.get_point_position(i) - off)
	p.subpaths = subs
	p.fill_color = Color("2a7f9e")
	p.stroke_width = 0.0
	api.select([p])
	await K.frames(8)
	var gr: Rect2 = mt._global_rect(p)
	K.check("la caja abarca todas las partes", gr.grow(1.0).encloses(extent(p)) and absf(gr.size.x - 350.0) < 3.0 and absf(gr.size.y - 300.0) < 3.0, "%s / %s" % [gr, extent(p)])
	await K.shot("1_caja")
	api.select([])
	await K.frames(3)
	var sm = root.get_node("SelectionManager")
	await click(scr(ab.to_global(Vector2(400, 450))))
	K.check("clic en la última parte la selecciona", p in sm.get_selected(), str(sm.get_selected()))
	api.select([])
	await click(scr(ab.to_global(Vector2(150, 250))))
	K.check("clic en el hueco no", not p in sm.get_selected(), str(sm.get_selected()))
	api.select([])
	await K.frames(3)
	await drag(scr(ab.to_global(Vector2(330, 380))), scr(ab.to_global(Vector2(470, 520))))
	K.check("recuadro sobre una parte la selecciona", p in sm.get_selected(), str(sm.get_selected()))
	api.select([p])
	await K.frames(6)
	var e0 := extent(p)
	var d0: float = p.subpaths[1].get_point_position(0).distance_to(p.curve.get_point_position(0))
	await drag(scr(e0.end), scr(e0.end + e0.size * 0.5))
	var e1 := extent(p)
	K.check("agrandar ×1,5: todas las partes", absf(e1.size.x / e0.size.x - 1.5) < 0.04 and absf(e1.size.y / e0.size.y - 1.5) < 0.04, "%s → %s" % [e0, e1])
	await K.shot("2_grande")
	K.hm.undo()
	await K.frames(6)
	K.check("deshacer: como estaba", extent(p).position.distance_to(e0.position) < 0.5 and extent(p).size.distance_to(e0.size) < 0.5 and absf(p.subpaths[1].get_point_position(0).distance_to(p.curve.get_point_position(0)) - d0) < 0.5, "%s" % extent(p))
	K.hm.redo()
	await K.frames(6)
	K.check("rehacer", extent(p).size.distance_to(e1.size) < 0.5, "%s" % extent(p))
	K.hm.undo()
	await K.frames(4)
	# abierto: líneas sueltas en un objeto
	var l = api.add_path(PackedVector2Array([Vector2(550, 100), Vector2(800, 100)]), false, "Líneas")
	var off2: Vector2 = Vector2(550, 100) - l.curve.get_point_position(0)
	var ls: Array[Curve2D] = []
	for k in range(1, 6):
		var c := Curve2D.new()
		c.add_point(Vector2(550, 100 + k * 40) - off2)
		c.add_point(Vector2(800, 100 + k * 40 + 30) - off2)
		c.add_point(Vector2(700, 100 + k * 40 + 60) - off2)
		ls.append(c)
	l.subpaths = ls
	l.stroke_width = 4.0
	l.stroke_color = Color("c0392b")
	l.fill_color = Color(0, 0, 0, 0)
	api.select([])
	await K.frames(6)
	await K.shot("3_abierto")
	RenderingServer.force_draw()
	var img := root.get_texture().get_image()
	var red := func(q: Vector2) -> bool:
		var s := scr(ab.to_global(q))
		var c := img.get_pixelv(Vector2i(s))
		return c.r > 0.6 and c.g < 0.45
	K.check("se dibujan todas las líneas", range(1, 6).all(func(k): return red.call(Vector2(551 + 124, 100 + k * 40 + 15))))
	K.check("abiertas: no se cierran", range(1, 6).all(func(k): return not red.call(Vector2(625, 100 + k * 40 + 31))))
	await click(scr(ab.to_global(Vector2(675, 100 + 5 * 40 + 15))))
	K.check("clic en la última línea la selecciona", l in sm.get_selected(), str(sm.get_selected()))
	var VE = load("res://script_gdscript/system/vector_export.gd")
	var svg: String = VE.to_svg(VE.collect(ab, true, [l]))
	K.check("SVG: 6 tramos sin cerrar", svg.count("M") >= 6 and not svg.contains("Z\"") and not svg.contains(" Z "), svg.substr(svg.find("<path"), 300))
	var path := OS.get_cache_dir().path_join("vectopen_comp.vtp")
	var dr = root.get_node("DataRepository")
	dr.load_project(dr.save_project(path))
	await K.frames(10)
	var found: Array = []
	for a in K.canvas.get_node("ArtboardsContainer").get_children():
		if a.has_method("wake_now"):
			a.wake_now()
			found.append_array(a.find_children("*", "Path2D", true, false).filter(func(n): return "subpaths" in n and n.subpaths.size() == 5 and not n.closed))
	K.check("al abrir siguen las líneas abiertas", found.size() == 1, str(found.size()))
	DirAccess.remove_absolute(path)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "FAIL (%d)" % K.fails))
	quit(1 if K.fails else 0)
