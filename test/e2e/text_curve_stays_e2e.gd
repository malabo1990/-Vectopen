## El texto en curva NUNCA se sale de su trazado: da la vuelta en los cerrados y,
## si no cabe, se ajusta o se oculta lo que sobra. Muchas formas y opciones, y
## los tiradores con el ratón. (2026-12-23, «Título Corporativo» en un círculo)
extends "res://test/e2e/ui_text_curve_edit_e2e.gd"
func en_curva(ab: Node, forma: Node2D, txt: String, fs := 40) -> Line2D:
	var t = K.api.add_text(Vector2(100, 60), txt, fs, Color.BLACK); await K.frames(3)
	var l: Line2D = K.api.text_on_path(t, forma); await K.frames(3)
	return l
## [peor distancia de una letra a la curva / alto de letra, nº de letras, span]
func mide(l: Line2D) -> Array:
	var ax: Array = TPH._axis(l)
	var bo: Dictionary = l.get_meta("brush_obj")
	var src: Array = OB.from_data(bo["src"])
	var peor := 0.0
	var alto := 0.0
	var n := {}
	var piezas: Array = OB.outlines(ax[0], ax[1], src, bo["params"])
	for p in piezas:
		var c := Vector2.ZERO
		for q in p["pts"]: c += q
		c /= maxf(p["pts"].size(), 1)
		var d := INF
		for i in ax[0].size() - 1: d = minf(d, Geometry2D.get_closest_point_to_segment(c, ax[0][i], ax[0][i + 1]).distance_to(c))
		peor = maxf(peor, d)
	alto = float(ax[1][0]) * 2.0
	return [peor / maxf(alto, 0.01), piezas.size(), OB.text_span(ax[0], ax[1], src, bo["params"])]
## [mayor diferencia de hueco (en altos de letra) entre un par y el recto, par]
func huecos(l: Line2D) -> Array:
	var ax: Array = TPH._axis(l); var bo: Dictionary = l.get_meta("brush_obj")
	var pr: Dictionary = OB.DEFAULTS.duplicate(); pr.merge(bo["params"], true)
	var t: Dictionary = OB._to_tile(OB.from_data(bo["src"])[0])
	var ctx: Dictionary = OB._pattern_ctx(ax[0], ax[1], [t["aspect"]], pr)
	var gs: Array = OB._rigid_groups(ctx, t["polys"], t["aspect"], pr)
	var peor := [0.0, -1]; var pisan := 0
	for i in range(1, gs.size()):
		var xa: Transform2D = OB._glyph_xf(ctx, 0, gs[i - 1], t["aspect"]); var xb: Transform2D = OB._glyph_xf(ctx, 0, gs[i], t["aspect"])
		var pa: Array = gs[i - 1]["polys"].map(func(k): return xa * t["polys"][k]["pts"]); var pb: Array = gs[i]["polys"].map(func(k): return xb * t["polys"][k]["pts"])
		for x in pa:
			for y in pb:
				if not Geometry2D.intersect_polygons(x, y).is_empty(): pisan += 1
		if absf(xa.x.angle_to(xb.x)) > 0.6: continue   # esquina: no comparable
		var d := 0.0
		var tg: Vector2 = (xa.x.normalized() + xb.x.normalized()).normalized()
		for k in OB.GAP_AT.size():
			var v := lerpf(ctx["v_base"], ctx["v_top"], OB.GAP_AT[k])
			d += ((xb * Vector2(gs[i]["l"][k], v) - xa * Vector2(gs[i - 1]["r"][k], v)).dot(tg) / xb.x.length() - (gs[i]["l"][k] - gs[i - 1]["r"][k])) / OB.GAP_AT.size()
		if absf(d) > absf(peor[0]): peor = [absf(d), i]
	if pisan > 0: peor[0] = 9.0
	return peor + ["se pisan %d" % pisan]
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://stays")
	if not await K.boot(MODO): quit(1); return
	ic = root.get_node("InspectorCore"); sm = root.get_node("SelectionManager")
	OB = load("res://script_gdscript/shapes/object_brush.gd"); TPH = load("res://script_gdscript/tools/move/text_path_handles.gd")
	var ab: Node2D = await K.artboard(Vector2(1200, 800), "Formas")
	await K.look_at(ab); K.canvas.switch_tool("move"); await K.frames(6)
	var formas := {
		"círculo pequeño": K.api.add_ellipse(Vector2(150, 200), Vector2(90, 90)),
		"círculo grande": K.api.add_ellipse(Vector2(450, 200), Vector2(240, 240)),
		"cuadrado": K.api.add_rect(Vector2(750, 200), Vector2(120, 120)),
		"triángulo": K.api.add_polygon(Vector2(1000, 200), 80, 3),
		"estrella": K.api.add_star(Vector2(200, 580), 100),
		"Bézier cerrado": K.api.add_path(PackedVector2Array([Vector2(420, 520), Vector2(560, 500), Vector2(540, 640), Vector2(430, 660)]), true),
		"línea corta": K.api.add_path(PackedVector2Array([Vector2(650, 600), Vector2(850, 560)]), false),
		"Bézier abierto": K.api.add_path(PackedVector2Array([Vector2(920, 640), Vector2(1000, 540), Vector2(1140, 620)]), false)}
	await K.frames(4)
	var lineas := {}
	for f in formas:
		var l := await en_curva(ab, formas[f], "Título Corporativo")
		if l == null: ck(f + ": se crea", false); continue
		lineas[f] = l
	await K.shot("formas_ajuste")
	for f in lineas:
		var l: Line2D = lineas[f]
		var malos: Array = []; var casos := 0
		var todas: int = (await mide(l))[1]
		for ov in ["fit", "hide"]:
			for al in ["start", "center", "end"]:
				for rev in [false, true]:
					for va in ["baseline", "top", "center"]:
						for st in [0.0, 0.6]:
							for p in [["path_text_overflow", ov], ["path_text_align", al], ["path_text_reverse", rev], ["path_text_valign", va], ["path_text_start", st]]: ic._write(l, p[0], p[1])
							var m := mide(l); casos += 1
							var sp: Dictionary = m[2]
							var largo: float = sp["text"].y - sp["text"].x
							var fuera: bool = not sp["loop"] and (sp["text"].x < -0.1 or sp["text"].y > sp["total"] + 0.1)
							if m[0] > 1.6 or largo > sp["total"] + 0.1 or fuera or (ov == "fit" and m[1] != todas): malos.append([ov, al, rev, va, st, m])
		ck("%s: %d casos, siempre sobre la curva" % [f, casos], malos.is_empty(), malos.slice(0, 2))
		for p in [["path_text_overflow", "hide"], ["path_text_align", "start"], ["path_text_reverse", false], ["path_text_valign", "baseline"], ["path_text_start", 0.0]]: ic._write(l, p[0], p[1])
	await K.frames(4); await K.shot("formas_ocultar")
	for f in lineas: ic._write(lineas[f], "path_text_overflow", "fit")
	# separación visible: el hueco medio de cada par, frente al del texto recto
	for f in lineas:
		var h: Array = huecos(lineas[f])
		ck(f + ": separación igual entre letras", h[0] < 0.08, h)
	var t0 := Time.get_ticks_usec()
	for i in 20: mide(lineas["estrella"])
	print("NOTA ms por cálculo: ", (Time.get_ticks_usec() - t0) / 20000.0)
	# corto: no cambia de tamaño
	var l2: Line2D = lineas["círculo grande"]
	ic._write(l2, "path_text_content", "Hola"); await K.frames(4)
	ck("texto corto: sin ajustar", is_equal_approx(mide(l2)[2]["fit"], 1.0))
	# ratón: rombo y aviso en el círculo pequeño
	var l: Line2D = lineas["círculo pequeño"]
	ic._write(l, "path_text_size", 56); await K.frames(4)   # más grande: ya no cabe
	K.api.select([l]); await K.frames(6)
	var z: float = K.canvas.get_current_tool()._view_zoom()
	var lay: Dictionary = TPH.layout(l)
	ck("círculo pequeño: ajustado", lay["fit"] < 0.9, lay["fit"])
	var nt: Dictionary = TPH.note(l, lay, z)
	ck("aviso a la vista", not nt.is_empty()); await K.shot("aviso")
	await click(nt["rect"].get_center())
	ck("clic en el aviso: oculta", ic._read(l, "path_text_overflow") == "hide" and TPH.layout(l)["hidden"] > 0 and sm.get_selected() == [l], [ic._read(l, "path_text_overflow"), sm.get_selected()])
	await K.shot("aviso_oculta")
	nt = TPH.note(l, TPH.layout(l), z)
	await click(nt["rect"].get_center()); ck("otro clic: ajusta", ic._read(l, "path_text_overflow") == "fit")
	await undo(); ck("Ctrl+Z", ic._read(l, "path_text_overflow") == "hide"); ic._write(l, "path_text_overflow", "fit"); await K.frames(3)
	lay = TPH.layout(l)
	var a0: Vector2 = TPH._handle_pos(lay["mid"], "mid", z); var cen: Vector2 = formas["círculo pequeño"].global_position
	await arrastra(a0, cen + (a0 - cen).rotated(PI * 0.5))
	var v: float = ic._read(l, "path_text_start")
	ck("el rombo gira el texto alrededor del círculo", absf(v - 0.25) < 0.08 and mide(l)[0] < 1.6 and absf(TPH.layout(l)["fit"] - lay["fit"]) < 0.02, [v, mide(l)[0], TPH.layout(l)["fit"], lay["fit"]])
	await K.shot("girado")
	await undo(); ck("girar: Ctrl+Z", is_equal_approx(ic._read(l, "path_text_start"), 0.0), ic._read(l, "path_text_start"))
	ic._write(l, "path_text_start", 0.3); ic._write(l, "path_text_overflow", "hide"); await K.frames(3)
	K.api.select([l]); await click(l.to_global(OB.outlines(TPH._axis(l)[0], TPH._axis(l)[1], OB.from_data(l.get_meta("brush_obj")["src"]), l.get_meta("brush_obj")["params"])[2]["pts"][0]), MOUSE_BUTTON_LEFT, 2)
	ck("doble clic en una letra: editar", ATE_abierto(), sm.get_selected()); await key(KEY_ESCAPE)
	var abs: Array = await K.save_reload("stays"); await K.frames(10)
	var ok: Array = abs[0].find_children("*", "Line2D", true, false).filter(func(x): return OB.is_linked(x) and ic._read(x, "path_text_overflow") == "hide" and is_equal_approx(ic._read(x, "path_text_start"), 0.3))
	ck("guardar y reabrir conserva la opción", ok.size() == 1, ok)
	print("RESULT: ", "OK" if K.fails == 0 else "FAIL %d" % K.fails); quit(1 if K.fails else 0)
func ATE_abierto() -> bool: return load("res://script_gdscript/text/attached_text_editor.gd").current() != null
