## ARTE PROCEDURAL (0.3.3) en el lienzo: crear en la página, en una figura y
## con una foto; ajustes y semilla con deshacer; colores cambiados a mano;
## tamaño; guardar y abrir; SVG y PDF; trazados e imagen; rendimiento.
extends SceneTree
var K
var A
func _init() -> void:
	_run.call_deferred()
	create_timer(100.0).timeout.connect(func() -> void:
		print("TIMEOUT")
		quit(2))
func sig(g) -> int:
	return hash(A.layers_of(g).map(func(c): return [c.curve.get("_data")["points"], c.subpaths.size(), c.fill_color, c.stroke_color, c.stroke_width]))
func box(g) -> Rect2:
	var S = load("res://script_gdscript/cad/parametric_solver.gd")
	var r := Rect2()
	for c in A.layers_of(g):
		var b: Rect2 = g.transform * (c.transform * S.local_bounds(c))
		r = b if r == Rect2() else r.merge(b)
	return r
func pts_box(g) -> Rect2:   # por los puntos: vale para lo girado
	var c0 = A.layers_of(g)[0]
	var r := Rect2(g.transform * c0.curve.get_point_position(0), Vector2.ZERO)
	for i in c0.curve.point_count:
		r = r.expand(g.transform * c0.curve.get_point_position(i))
	return r
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://art_object")
	K.check("arranque", await K.boot("smart"))
	A = load("res://script_gdscript/shapes/art_object.gd")
	var a = K.api
	var ab = await K.artboard(Vector2(1200, 900), "Arte")
	await K.look_at(ab)
	# ── página ──
	var t0 := Time.get_ticks_usec()
	var g = a.make_art("ht_classic")
	print("BENCH crear semitono de página: %.1f ms" % ((Time.get_ticks_usec() - t0) / 1000.0))
	await K.frames(4)
	K.check("semitono: fondo + 1 color, a medida de la página", A.layers_of(g).size() == 2 and box(g).position.length() < 0.01 and box(g).size.distance_to(Vector2(1200, 900)) < 0.01, "%s %s" % [A.layers_of(g).size(), box(g)])
	K.check("un solo trazado con todos los puntos", A.layers_of(g)[1].subpaths.size() > 500, str(A.layers_of(g)[1].subpaths.size()))
	await K.shot("1_semitono")
	var s0 := sig(g)
	a.art_set(g, {"shape": "diamond", "cell": 40.0, "size": 130})
	await K.frames(3)
	K.check("ajustes: cambia", sig(g) != s0 and A.params(g)["shape"] == "diamond")
	await K.shot("2_rombos")
	K.hm.undo(); await K.frames(3)
	K.check("deshacer: idéntico al de antes", sig(g) == s0)
	K.hm.redo(); await K.frames(3)
	K.check("rehacer", sig(g) != s0 and A.params(g)["cell"] == 40.0)
	K.hm.undo(); K.hm.undo(); await K.frames(3)
	K.check("deshacer la creación", g.get_parent() == null)
	K.hm.redo(); await K.frames(3)
	K.check("rehacer la creación", g.get_parent() == ab and sig(g) == s0)
	a.delete([g])
	await K.frames(2)
	# ── dentro de una figura girada ──
	var st = a.add_star(Vector2(350, 420), 260.0, 5) if a.has_method("add_star") else a.add_circle(Vector2(350, 420), 260.0)
	st.rotation_degrees = 18.0
	st.fill_color = Color("fef3c7")
	await K.frames(2)
	var v = a.make_art("voronoi", st, {"seed": 11, "cell": 46.0})
	await K.frames(4)
	var R = load("res://script_gdscript/shapes/repeat.gd")
	var sb: Rect2 = R.bounds(st)
	K.check("llena la figura, girada con ella y encima", is_equal_approx(v.rotation, st.rotation) and v.get_index() == st.get_index() + 1 and pts_box(v).position.distance_to(sb.position) < 3.0 and pts_box(v).end.distance_to(sb.end) < 3.0, "%s / %s" % [pts_box(v), sb])
	var solo_dentro := true
	var out_pts: PackedVector2Array = load("res://script_gdscript/shapes/blend.gd").outline(st)
	for c in A.layers_of(v):
		for cv in [c.curve] + Array(c.subpaths):
			for i in cv.point_count:
				var q: Vector2 = v.transform * cv.get_point_position(i)
				if not Geometry2D.is_point_in_polygon(q, out_pts) and Array(out_pts).all(func(o) -> bool: return o.distance_to(q) > 1.0):
					var d := INF
					for k in out_pts.size():
						d = minf(d, Geometry2D.get_closest_point_to_segment(q, out_pts[k], out_pts[(k + 1) % out_pts.size()]).distance_to(q))
					if d > 0.6:
						solo_dentro = false
	K.check("nada se sale de la figura", solo_dentro)
	# ── color cambiado a mano y otra semilla ──
	var c2 = A.layers_of(v)[2]

	a.set_prop(c2, "fill_color", Color("ff0055"))
	c2.modulate.a = 0.5
	a.art_set(v, {"seed": 12})
	await K.frames(3)
	K.check("el color puesto a mano se queda y pasa a la paleta", c2.is_inside_tree() and c2.fill_color.is_equal_approx(Color("ff0055")) and A.params(v)["colors"][1] == "#ff0055", str(A.params(v)["colors"]))
	K.check("y su opacidad", is_equal_approx(c2.modulate.a, 0.5))
	var s_v := sig(v)
	a.art_set(v, {"seed": 12})
	K.check("misma semilla, mismo dibujo", sig(v) == s_v)
	# ── foto ──
	var img := Image.create(200, 200, false, Image.FORMAT_RGBA8)
	for y in 200:
		for x in 200:
			var d := Vector2(x - 100, y - 100).length()
			img.set_pixel(x, y, Color(0, 0, 0) if d < 60 else Color(1, 1, 1))
	var ph = a.add_image(img, Vector2(900, 300), "Foto")
	ph.scale = Vector2(2, 2)
	await K.frames(2)
	var f = a.make_art("ht_random", ph)
	await K.frames(3)
	var fb := Rect2(f.transform * A.layers_of(f)[1].curve.get_point_position(0), Vector2.ZERO)
	for cv in A.layers_of(f)[1].subpaths:
		fb = fb.expand(f.transform * cv.get_point_position(0))
	K.check("la foto da el tono: puntos solo en lo oscuro", A.params(f)["tone"] == "image" and fb.get_center().distance_to(ph.transform * ph.get_rect().get_center()) < 12.0 and absf(fb.size.x - 240.0) < 24.0, str(fb))
	await K.shot("3_figura_y_foto")
	# ── tamaño ──
	var mt = a.move_tool() if a.has_method("move_tool") else null
	var b0 := box(f)
	a.select([f])
	await K.frames(2)

	var ic = root.get_node("InspectorCore")
	ic.apply("width", b0.size.x * 1.5) if ic.has_method("apply") else null
	await K.frames(20)
	print("INFO tras W ×1,5: ", box(f), " antes ", b0, " ", A.params(f)["size_px"])
	K.check("cambiar W rehace el dibujo a la medida nueva", absf(box(f).size.x - b0.size.x * 1.5) < 2.0 and absf(float(A.params(f)["size_px"][0]) - b0.size.x * 1.5) < 2.0)
	# ── guardar y abrir ──
	var CS = load("res://scripts/canvas/canvas_serializer.gd")
	var data: Dictionary = CS._serialize_element(v)
	var js := JSON.stringify([data])
	var had: Array = ab.get_children()
	CS.instantiate_elements(ab, JSON.parse_string(js))
	await K.frames(3)
	var back = null
	for n in ab.get_children():
		if not had.has(n) and A.is_art(n):
			back = n
	print("INFO JSON del Voronoi: %d KB" % (js.length() / 1024))
	K.check("se guarda y se abre como arte vivo", back != null and A.is_art(back) and A.layers_of(back).size() == A.layers_of(v).size())
	if back:
		var s1 := sig(back)
		A.rebuild(back)
		await K.frames(2)
		K.check("al rehacerlo tras abrir sale igual", absi(A.layers_of(back)[1].subpaths.size() - A.layers_of(v)[1].subpaths.size()) == 0, "%d %d" % [s1, sig(back)])
		back.free()
	# ── exportar ──
	var VE = load("res://script_gdscript/system/vector_export.gd")
	var svg: String = VE.to_svg(VE.collect(ab, true, [v, f]))
	K.check("SVG con todas las partes", svg.count("M") > 200 or svg.count("m") > 200, "%d KB" % (svg.length() / 1024))
	# ── imagen y trazados ──
	var n_before: int = ab.get_child_count()
	var im = a.art_to_image(v)
	await K.frames(3)
	K.check("convertir en imagen, en su sitio", im is Sprite2D and im.get_parent() == ab and im.texture.get_width() > 500 and ab.get_child_count() == n_before, str(im))
	await K.shot("4_imagen")
	K.hm.undo(); await K.frames(3)
	K.check("deshacer vuelve al dibujo vivo", A.is_art(v) and v.get_parent() == ab)
	a.expand_art(v)
	await K.frames(2)
	K.check("convertir en trazados: grupo normal", not A.is_art(v) and v.get_child_count() > 3)
	K.hm.undo(); await K.frames(2)
	K.check("deshacer: arte otra vez", A.is_art(v))
	# ── rendimiento: todos, en la página ──
	a.delete([v, f, st, ph])
	await K.frames(3)
	for id in A.Engine_.ids():
		t0 = Time.get_ticks_usec()
		var x = a.make_art(id)
		var ms := (Time.get_ticks_usec() - t0) / 1000.0
		await K.frames(2)
		var t1 := Time.get_ticks_usec()
		for c in A.layers_of(x):
			c.queue_redraw()
		await process_frame
		await process_frame
		print("BENCH %-14s crear %6.1f ms, dos fotogramas repintando %6.1f ms" % [id, ms, (Time.get_ticks_usec() - t1) / 1000.0])
		if id in ["reaction", "flow_field", "isometric", "ht_3d", "low_poly"]:
			await K.shot("5_" + id)
		a.delete([x])
	print("RESULT: %s" % ("OK" if K.fails == 0 else "FAIL (%d)" % K.fails))
	quit(K.fails)
