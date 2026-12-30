## REPETIR (0.3.3): motor. Los cinco modos, deshacer, original vivo, guardar y
## abrir, exportar, expandir, soltar, texto, grupos, imágenes y rendimiento.
extends SceneTree
var K
var RP
func _init() -> void:
	_run.call_deferred()
	create_timer(100.0).timeout.connect(func() -> void:
		print("TIMEOUT")
		quit(2))
func pos(g) -> Array:
	return RP.copies(g).map(func(c): return (c.position as Vector2).round())
func near(a: Vector2, b: Vector2, t := 0.6) -> bool:
	return a.distance_to(b) <= t
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://repeat")
	K.check("arranque", await K.boot("smart"))
	RP = load("res://script_gdscript/shapes/repeat.gd")
	var a = K.api
	var ab = await K.artboard(Vector2(1200, 900), "Repetir")
	await K.look_at(ab)
	# ── cuadrícula ──
	var r = a.add_rect(Vector2(100, 100), Vector2(40, 30))
	r.fill_color = Color("e11d48")
	var c0: Vector2 = r.position
	var g = a.make_repeat([r], {"mode": "grid", "cols": 4, "rows": 3, "gap_x": 10.0, "gap_y": 20.0})
	await K.frames(3)
	K.check("cuadrícula 4 × 3: 11 copias", RP.copies(g).size() == 11, str(RP.copies(g).size()))
	K.check("separación exacta", near(RP.copies(g)[0].position, c0 + Vector2(50, 0)) and near(RP.copies(g)[-1].position, c0 + Vector2(150, 100)), str(pos(g)))
	K.check("el original no se mueve", near(r.position, c0))
	K.check("las copias no salen en Capas", RP.copies(g).all(func(c): return c.has_meta("_vectopen_internal")))
	await K.shot("1_cuadricula")
	var first = RP.copies(g)[0]
	a.repeat_set(g, {"gap_x": 30.0, "shift": 50.0})
	await K.frames(3)
	K.check("cambiar la separación recoloca, no recrea", RP.copies(g)[0] == first and near(first.position, c0 + Vector2(70, 0)) and near(RP.copies(g)[3].position, c0 + Vector2(35, 50)), str(pos(g)))
	K.hm.undo(); await K.frames(4)
	K.check("deshacer el ajuste", near(first.position, c0 + Vector2(50, 0)), str(first.position))
	K.hm.redo(); await K.frames(4)
	K.check("rehacer el ajuste", near(first.position, c0 + Vector2(70, 0)))
	# el original manda
	K.sm.set_selection([r] as Array[Node2D])
	K.ic.apply("fill_color", Color("2563eb"))
	await K.frames(6)
	K.check("cambiar el color del original cambia las copias", RP.copies(g).all(func(c): return c.fill_color.is_equal_approx(Color("2563eb"))), str(RP.copies(g)[0].fill_color))
	K.hm.undo(); await K.frames(6)
	K.check("y deshacer también", RP.copies(g).all(func(c): return c.fill_color.is_equal_approx(Color("e11d48"))))
	a.repeat_set(g, {"flip_cols": true, "end_scale": 50.0, "end_opacity": 20.0, "end_rotation": 90.0})
	await K.frames(3)
	var l = RP.copies(g)[-1]
	K.check("progresión: la última a mitad de tamaño, girada y al 20 %", absf(absf(l.scale.x) - 0.5) < 0.01 and absf(l.modulate.a - 0.2) < 0.01, "%s %s" % [l.scale, l.modulate.a])
	await K.shot("2_progresion")
	# ── expandir y soltar ──
	a.expand_repeat(g)
	await K.frames(3)
	K.check("expandir: 12 objetos normales", not RP.is_repeat(g) and g.get_children().filter(func(c): return c is Node2D and not c.has_meta("_vectopen_internal")).size() == 12)
	K.hm.undo(); await K.frames(4)
	K.check("deshacer expandir", RP.is_repeat(g) and RP.copies(g).size() == 11)
	var loose: Array = a.release_repeat(g)
	await K.frames(3)
	K.check("soltar: queda el original en la página", loose == [r] and r.get_parent() == ab and near(r.position, c0), str(loose))
	K.hm.undo(); await K.frames(4)
	K.check("deshacer soltar", r.get_parent() == g and RP.copies(g).size() == 11)
	a.delete([g])
	await K.frames(2)
	# ── radial con anillos ──
	var e = a.add_ellipse(Vector2(585, 185), Vector2(30, 30))
	e.fill_color = Color("f59e0b")
	var ec: Vector2 = RP.bounds(e).get_center()
	var gr = a.make_repeat([e], {"mode": "radial", "count": 12, "radius": 100.0, "rings": 2, "ring_gap": 10.0})
	await K.frames(3)
	var o: Vector2 = ec + Vector2(0, 100)
	var ds: Array = RP.copies(gr).map(func(c): return snappedf(RP.bounds(c).get_center().distance_to(o), 0.1))
	K.check("radial: 12 a 100 px y 17 a 140 px del centro", ds.count(100.0) == 11 and ds.count(140.0) == 17, str(ds))
	await K.shot("3_radial")
	a.repeat_set(gr, {"rings": 1, "sweep": 180.0, "count": 5})
	await K.frames(3)
	K.check("medio arco: la última, justo enfrente", near(RP.bounds(RP.copies(gr)[-1]).get_center(), o + Vector2(0, 100)), str(RP.bounds(RP.copies(gr)[-1])))
	# ── espejo ──
	var tri = a.add_path(PackedVector2Array([Vector2(800, 100), Vector2(860, 100), Vector2(800, 180)]), true)
	tri.fill_color = Color("16a34a")
	await K.frames(2)
	var tb: Rect2 = RP.bounds(tri)
	var gm = a.make_repeat([tri], {"mode": "mirror", "axis_gap": 20.0})
	await K.frames(3)
	var mb: Rect2 = RP.bounds(RP.copies(gm)[0])
	K.check("espejo: una copia a 20 px, del revés", RP.copies(gm).size() == 1 and absf(mb.position.x - tb.end.x - 20.0) < 0.6 and RP.copies(gm)[0].transform.determinant() < 0.0, "%s %s" % [tb, mb])
	a.repeat_set(gm, {"axes": 3})
	await K.frames(3)
	K.check("3 ejes: 6 en total (caleidoscopio)", RP.copies(gm).size() == 5)
	await K.shot("4_espejo")
	# ── a lo largo de un trazado ──
	var path = a.add_path(PackedVector2Array([Vector2(100, 500), Vector2(400, 500), Vector2(400, 700)]), false)
	var s2 = a.add_rect(Vector2(20, 820), Vector2(20, 10))
	s2.fill_color = Color("7c3aed")
	var home: Vector2 = s2.position
	await K.frames(2)
	var gp = a.make_repeat([s2], {"mode": "path", "count": 6}, path)
	await K.frames(3)
	var ce: Array = ([s2] + RP.copies(gp)).map(func(c): return RP.bounds(c).get_center().round())
	K.check("en un trazado: de punta a punta y a distancias iguales", ce.size() == 6 and near(ce[0], Vector2(100, 500), 1.5) and near(ce[5], Vector2(400, 700), 1.5) and near(ce[3], Vector2(400, 500), 1.5), str(ce))
	K.check("giran con el trazado", absf(absf(RP.copies(gp)[-1].rotation) - PI / 2) < 0.02, str(RP.copies(gp)[-1].rotation))
	a.repeat_set(gp, {"corners": true, "path_mode": "distance", "spacing": 90.0})
	await K.frames(3)
	ce = ([s2] + RP.copies(gp)).map(func(c): return RP.bounds(c).get_center().round())
	K.check("adaptado a las esquinas: una cae en la esquina", ce.any(func(q): return near(q, Vector2(400, 500), 1.5)), str(ce))
	await K.shot("5_trazado")
	K.hm.undo(); await K.frames(4)
	K.hm.undo(); await K.frames(4)
	K.check("deshacer crear: el original vuelve a su sitio", s2.get_parent() == ab and near(s2.position, home), str(s2.position))
	K.hm.redo(); await K.frames(4)
	a.repeat_set(gp, {"mode": "grid"})
	await K.frames(3)
	K.check("quitar la guía devuelve el original a su sitio", near(s2.position, home), str(s2.position))
	a.repeat_set(gp, {"mode": "path"})
	await K.frames(3)
	# ── disperso ──
	var dot = a.add_ellipse(Vector2(790, 590), Vector2(20, 20))
	dot.fill_color = Color("0891b2")
	var gs = a.make_repeat([dot], {"mode": "scatter", "count": 200, "area_w": 300.0, "area_h": 300.0, "min_gap": 5.0, "seed": 7})
	await K.frames(3)
	var pc: Array = ([dot] + RP.copies(gs)).map(func(c): return RP.bounds(c).get_center())
	var mind := 1e9
	for i in pc.size():
		for j in range(i + 1, pc.size()):
			mind = minf(mind, pc[i].distance_to(pc[j]))
	K.check("disperso: ninguna se toca (≥ 25 px)", mind >= 24.99 and pc.size() > 60, "%d puntos, mínimo %.2f" % [pc.size(), mind])
	var rs = a.add_rect(Vector2(1000, 760), Vector2(50, 14))
	var gq = a.make_repeat([rs], {"mode": "scatter", "count": 35, "area_w": 300.0, "area_h": 220.0, "min_gap": 4.0})
	await K.frames(3)
	var bx: Array = ([rs] + RP.copies(gq)).map(func(c): return RP.bounds(c))
	var hits := 0
	for i in bx.size():
		for j in range(i + 1, bx.size()):
			hits += int((bx[i] as Rect2).grow(1.9).intersects((bx[j] as Rect2).grow(1.9)))
	K.check("rectángulos alargados: ninguno pisa a otro", hits == 0 and bx.size() == 35, "%d cruces de %d" % [hits, bx.size()])
	a.delete([gq])
	var before := pos(gs)
	a.repeat_set(gs, {"seed": 8}); await K.frames(2)
	var other := pos(gs)
	a.repeat_set(gs, {"seed": 7}); await K.frames(2)
	K.check("misma semilla, mismo resultado", pos(gs) == before and other != before)
	await K.shot("6_disperso")
	# ── texto y grupos ──
	var t = a.add_text(Vector2(60, 640), "Hola", 24)
	await K.frames(4)
	var gt = a.make_repeat([t], {"mode": "grid", "cols": 2, "rows": 4, "gap_x": 12.0, "gap_y": 4.0})
	await K.frames(8)
	await K.shot("7_texto")
	# ── guardar y abrir ──
	var n_before := [gr, gm, gp, gs, gt].map(func(x): return RP.copies(x).size())
	var pages: Array = await K.save_reload("repetir")
	await K.frames(20)
	var again: Array = []
	for g2 in get_nodes_in_group(RP.GROUP):
		if g2.is_inside_tree():
			again.append(RP.copies(g2).size())
	K.check("guardar y abrir: las mismas copias", again == n_before, "%s → %s" % [n_before, again])
	await K.shot("8_reabierto")
	# ── exportar: lo mismo que en el lienzo ──
	var svg := ProjectSettings.globalize_path("user://repeat/r.svg")
	K.check("exportar SVG", await a.export(svg, pages[0]))
	var txt := FileAccess.get_file_as_string(svg)
	var want: int = n_before.reduce(func(x, y): return x + y, 0) + 5
	K.check("el SVG lleva todas las copias", txt.count("<path") + txt.count("<ellipse") + txt.count("<rect") + txt.count("<text") + txt.count("<use") >= want, "%d de %d" % [txt.count("<path") + txt.count("<ellipse") + txt.count("<rect") + txt.count("<text") + txt.count("<use"), want])
	# ── rendimiento ──
	var ab2 = a.add_artboard(Vector2(1200, 900), "Muchas")
	a.set_active_artboard(ab2)
	await K.look_at(ab2)
	var q = a.add_star(Vector2(20, 20), 10)
	await K.frames(3)
	var t0 := Time.get_ticks_usec()
	var gb = a.make_repeat([q], {"mode": "grid", "cols": 40, "rows": 25, "gap_x": 6.0, "gap_y": 6.0})
	print("BENCH crear_1000=%.1f ms" % ((Time.get_ticks_usec() - t0) / 1000.0))
	await K.frames(20)
	var tot := 0
	for i in 20:
		t0 = Time.get_ticks_usec()
		RP.write_prop(gb, "repeat_gap_x", 6.0 + i * 0.5)
		tot += Time.get_ticks_usec() - t0
		await process_frame
	print("BENCH ajustar_1000=%.1f ms" % (tot / 20000.0))
	K.check("ajustar 1.000 copias va fluido (< 16 ms)", tot / 20000.0 < 16.0, "%.1f ms" % (tot / 20000.0))
	await K.shot("9_mil")
	print("RESULT: %s" % ("OK" if K.fails == 0 else "FAIL (%d)" % K.fails))
	quit(1 if K.fails else 0)
