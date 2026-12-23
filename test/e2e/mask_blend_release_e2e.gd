## Texto-máscara con trazo, hijos con fusión 3D y separar la curva sin perder
## nada (patrón, efectos, fusión…). Informe del usuario 2026-12-23.
extends "res://test/e2e/linked_text_fx_e2e.gd"
func negro(c: Color) -> bool: return c.v < 0.2
func texto(ab, x: float, y: float, txt := "MASK") -> Node2D:
	var t = K.api.add_text(Vector2(x + 130, y), txt, 80, Color.WHITE)
	ic._write(t, "font_weight", 900); ic._write(t, "stroke_width", 10.0); ic._write(t, "stroke_color", Color.BLACK)
	await K.frames(6)
	return t
func caja(n) -> Rect2: return K.canvas.get_current_tool()._global_rect(n)
func bl(n: Node) -> Node2D:
	K.api.select([n]); await K.frames(3)
	ContextMenuActions.execute("make_blend_3d", K.canvas); await K.frames(8)
	return root.get_node("SelectionManager").get_selected()[0]
## Pasos del volumen: el de un texto en curva es UN trazo que los lleva todos.
func pasos(g: Node) -> int:
	var n := 0
	for c in g.get_children():
		if c.has_meta("_vol_tint"): n += c.get_meta("_vol_tint")["steps"].size()
		elif c.has_meta("_blend_step"): n += 1
	return n
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://mask_blend")
	if not await K.boot("smart"): quit(1); return
	ic = root.get_node("InspectorCore")
	OB = load("res://script_gdscript/shapes/object_brush.gd")
	var MM = load("res://script_gdscript/shapes/mask_mode.gd")
	for ly in root.find_children("*", "CanvasLayer", true, false): ly.visible = false
	var ab: Node2D = await K.artboard(Vector2(1400, 1000), "MB")
	await K.look_at(ab); K.canvas.switch_tool("move"); await K.frames(5)
	var MS := func(p: Node) -> int: return p.get_children().filter(func(c): return String(c.name).begins_with("_MaskStroke_")).size()
	var P = load("res://script_gdscript/shapes/patterns.gd")
	var BL = load("res://script_gdscript/shapes/blend.gd")
	var im: Image
	# tipos de máscara: el texto en curva se ve como el normal
	var n1 := {}
	for tipo in ["normal", "curva"]:
		var t: Node2D
		var y := 60 if tipo == "normal" else 330
		if tipo == "normal":
			t = await texto(ab, 60, y)
		else:
			var a = await nuevo(ab, 60, y, "MASK")
			ic._write(a[1], "font_size", 80); ic._write(a[1], "font_weight", 900); ic._write(a[1], "stroke_width", 10.0); ic._write(a[1], "stroke_color", Color.BLACK); ic._write(a[1], "text_color", Color.WHITE); ic._write(a[1], "fill_color", Color.WHITE); await K.frames(6)
			t = a[0]
		var r = K.api.add_rect(ab.to_local(caja(t).get_center()), caja(t).size * 1.4); ic._write(r, "fill_color", Color.RED); ic._write(r, "stroke_width", 0.0); await K.frames(3)
		ck(tipo + ": máscara", K.api.make_mask(t, [r]))
		ck(tipo + ": tres tipos", MM.allowed(t) == ["fill", "stroke", "both"] and MM.mode_of(t) == "fill", MM.allowed(t))
		for m in ["fill", "stroke", "both"]:
			MM.apply(t, m); im = await img()
			n1[tipo + m] = [px(im, caja(t).grow(12), rojo), px(im, caja(t).grow(12), negro)]
		print("NOTA ", tipo, " ", n1)
		ck(tipo + ": relleno = contenido en las letras y contorno negro", n1[tipo + "fill"][1] > 2500 and n1[tipo + "fill"][0] > 2000, n1[tipo + "fill"])
		ck(tipo + ": relleno y trazo = sin negro", n1[tipo + "both"][1] < 400 and n1[tipo + "both"][0] > n1[tipo + "fill"][0] * 1.3, n1[tipo + "both"])
		ck(tipo + ": trazo = hueco en las letras", n1[tipo + "stroke"][0] < n1[tipo + "both"][0] * 0.9 and n1[tipo + "stroke"][1] < 400, n1[tipo + "stroke"])
		if tipo == "curva":
			var nsub := {}
			for m in ["fill", "stroke", "both"]:
				MM.apply(t, m); await K.frames(3)
				var its: Array = load("res://script_gdscript/system/vector_export.gd").collect(ab)["items"].filter(func(q): return q.get("clip") != null)
				nsub[m] = its[-1]["clip"]["subs"].size() if not its.is_empty() else 0
			ck("exportar: recorta según el tipo", nsub["fill"] > 0 and nsub["stroke"] > 0 and nsub["both"] == nsub["fill"] + nsub["stroke"], nsub)
		if tipo == "normal": MM.apply(t, "fill")
	# elemento que llena la máscara → 3D
	var t1 = await texto(ab, 420, 60)
	var e1 = K.api.add_rect(ab.to_local(caja(t1).get_center()), caja(t1).size * 1.2); ic._write(e1, "fill_color", Color.RED); await K.frames(3)
	K.api.make_mask(t1, [e1]); await K.frames(4)
	var g1 = await bl(e1); im = await img()
	ck("3D del elemento que llena el texto: se ve en el texto", BL.is_blend(g1) and t1.get_parent() == g1 and px(im, caja(t1).grow(45), negro) > 7000 and px(im, caja(t1), rojo) > 2000, [px(im, caja(t1).grow(45), negro), px(im, caja(t1), rojo)])
	ck("3D: los pasos no son máscaras", MS.call(g1) == 1 and g1.get_child_count() == 26, [MS.call(g1), g1.get_child_count()])
	await undo(); ck("3D: Ctrl+Z", t1.get_parent() == ab and e1.get_parent() == t1)
	# elemento pequeño → 3D dentro del texto
	var t2 = await texto(ab, 420, 240)
	var e2 = K.api.add_ellipse(ab.to_local(caja(t2).get_center()) - Vector2(50, 10), Vector2(80, 40)); ic._write(e2, "fill_color", Color.RED); ic._write(e2, "stroke_width", 0.0); await K.frames(3)
	K.api.make_mask(t2, [e2]); await K.frames(4)
	im = await img(); var n0 := px(im, caja(t2), func(c): return c.r > c.b + 0.08 or (c.v < 0.45 and c.v > 0.2))
	var g2 = await bl(e2); im = await img(); var n2 := px(im, caja(t2), func(c): return c.r > c.b + 0.08 or (c.v < 0.45 and c.v > 0.2))
	ck("3D de un elemento pequeño: dentro de las letras", g2.get_parent() == t2 and n2 > n0 * 1.15, [n0, n2])
	# separar no pierde nada
	var s = await nuevo(ab, 420, 560, "SUELTO")
	K.api.set_pattern(s[0], K.api.pattern_ids()[0]); K.api.add_effect(s[0], "Drop Shadow"); ic._write(s[0], "opacity", 0.8); await K.frames(4)
	K.api.release_text_on_path(s[0]); im = await img()
	ck("separar: sigue el patrón, la sombra y la opacidad", P.has_fill(s[1]) and (ic._read(s[1], "effects") as Array).size() == 1 and absf(s[1].modulate.a - 0.8) < 0.01 and px(im, caja(s[1]), azul) < 50, px(im, caja(s[1]), azul))
	await undo()
	ck("separar: Ctrl+Z", s[0].is_inside_tree() and not s[1].visible and P.has_fill(s[0]) and not P.has_fill(s[1]))
	K.api.redo(); await K.frames(4)
	ck("separar: rehacer", s[1].visible and P.has_fill(s[1]))
	var l2 = K.api.text_on_path(s[1], s[2]); await K.frames(5)
	ck("volver a la curva: sigue el patrón y la sombra", P.has_fill(l2) and (ic._read(l2, "effects") as Array).size() == 1)
	# separar un texto con fusión 3D
	var s2 = await nuevo(ab, 780, 200, "SUELTO")
	var gb = await bl(s2[0]); K.api.release_text_on_path(s2[0]); im = await img()
	ck("separar con 3D: el 3D sigue con el texto", s2[1].get_parent() == gb and BL.keys(gb) == [s2[1]] and gb.get_child_count() == 25 and px(im, caja(s2[1]).grow(40), func(c): return c.v < 0.5 and c.b < 0.45) > 1500, [gb.get_child_count(), s2[1].get_parent().name])
	ic._write(s2[1], "text", "NUEVO"); BL.sync_soon(s2[1]); await create_timer(0.4).timeout
	ck("separar con 3D: se puede seguir editando", BL.keys(gb) == [s2[1]] and String(gb.get_child(3).get_meta("text", "")) == "NUEVO", gb.get_child(3).get_meta("text", ""))
	await undo()
	ck("separar con 3D: Ctrl+Z", BL.keys(gb) == [s2[0]] and s2[1].get_parent() == ab and pasos(gb) == 24, [BL.keys(gb), gb.get_child_count()])
	K.api.redo(); await K.frames(5)
	var l3 = K.api.text_on_path(s2[1], s2[2]); await K.frames(6)
	ck("a la curva con 3D: el 3D sigue", l3 != null and l3.get_parent() == gb and BL.keys(gb) == [l3], BL.keys(gb))
	BL.release(gb); await K.frames(6)
	ck("soltar el 3D: no pierde el texto", l3.is_inside_tree() and s2[1].is_inside_tree() and ic.path_text_source(l3) == s2[1])
	# como el documento del usuario: máscara + trazo, soltar, patrón y 3D
	var u = await nuevo(ab, 780, 480, "TITULO")
	ic._write(u[1], "font_weight", 900); ic._write(u[1], "stroke_width", 10.0); ic._write(u[1], "stroke_color", Color.BLACK); await K.frames(5)
	var ur = K.api.add_rect(ab.to_local(caja(u[0]).get_center()), Vector2(130, 200)); ic._write(ur, "fill_color", Color.RED); await K.frames(3)
	K.api.make_mask(u[0], [ur]); MM.apply(u[0], "both"); await K.frames(3)
	K.api.release_text_on_path(u[0]); im = await img()
	ck("soltar la máscara: el contenido sigue en las letras", ur.get_parent() == u[1] and MM.mode_of(u[1]) == "both" and px(im, caja(u[1]), rojo) > 1500, [MM.mode_of(u[1]), px(im, caja(u[1]), rojo)])
	MM.apply(u[1], "fill"); im = await img(); var az := px(im, caja(u[1]), azul)
	K.api.set_pattern(u[1], K.api.pattern_ids()[0]); im = await img()
	ck("soltar: patrón", az > 300 and px(im, caja(u[1]), azul) < az * 0.2, [az, px(im, caja(u[1]), azul)])
	var ug = await bl(u[1]); im = await img()
	ck("soltar: 3D", BL.is_blend(ug) and u[1].get_parent() == ug and px(im, caja(u[1]).grow(45), negro) > 5000, px(im, caja(u[1]).grow(45), negro))
	# máscara en curva con patrón y con 3D
	var v = await nuevo(ab, 780, 760, "TITULO")
	ic._write(v[1], "font_weight", 900); ic._write(v[1], "stroke_width", 10.0); ic._write(v[1], "stroke_color", Color.BLACK); await K.frames(5)
	var vr = K.api.add_rect(ab.to_local(caja(v[0]).get_center()), Vector2(130, 200)); ic._write(vr, "fill_color", Color.RED); await K.frames(3)
	K.api.make_mask(v[0], [vr]); K.api.set_pattern(v[0], K.api.pattern_ids()[0]); im = await img()
	ck("curva, máscara y patrón: contorno negro y contenido", px(im, caja(v[0]).grow(8), azul) < 60 and px(im, caja(v[0]).grow(8), rojo) > 800 and px(im, caja(v[0]).grow(8), negro) > 2000, [px(im, caja(v[0]).grow(8), azul), px(im, caja(v[0]).grow(8), rojo), px(im, caja(v[0]).grow(8), negro)])
	var vg = await bl(vr if false else v[0]); im = await img()
	ck("curva, máscara y 3D", BL.keys(vg) == [v[0]] and px(im, caja(v[0]).grow(45), negro) > 5000 and px(im, caja(v[0]), rojo) > 800, px(im, caja(v[0]).grow(45), negro))
	K.api.select([]); await K.frames(5)
	await K.shot("todo")
	# guardar y abrir
	var aspecto := func(r: Node) -> Dictionary:
		var d := {}
		for x in r.find_children("*", "Node2D", true, false):
			if (OB.is_linked(x) or String(x.get_meta("shape_type", "")).begins_with("text")) and not x.has_meta("_blend_step") and x.is_visible_in_tree(): d[String(x.name)] = OB.look_of(x)
		return d
	var br := Line2D.new()
	br.name = "Pincel"; br.points = PackedVector2Array([Vector2(80, 900), Vector2(300, 920)]); br.width = 30.0; br.default_color = Color.RED
	br.set_meta("brush_style", "marker"); ab.add_child(br); load("res://script_gdscript/shapes/brush_stroke_render.gd").attach(br)
	if br: P.apply(br, K.api.pattern_ids()[1])
	var grupos := ab.get_children().filter(func(x): return BL.is_blend(x))
	ck("fusiones con nombre propio", grupos.size() >= 2 and grupos.all(func(x): return String(x.name).begins_with("Fusión")), grupos)
	var antes: Dictionary = aspecto.call(ab)
	var abs: Array = await K.save_reload("mb"); await K.frames(10)
	var des: Dictionary = aspecto.call(abs[-1])
	for k in antes: ck("guardar y abrir: aspecto de " + k, JSON.stringify(antes[k], "", true) == JSON.stringify(des.get(k), "", true), [antes[k], des.get(k)] if JSON.stringify(antes[k], "", true) != JSON.stringify(des.get(k), "", true) else "")
	if br: ck("guardar y abrir: patrón del pincel", abs[-1].get_children().any(func(x): return x is Line2D and not OB.is_linked(x) and P.has_fill(x)))
	var ms: Array = abs[-1].find_children("*", "Node2D", true, false).filter(func(x): return x.has_meta("mask_by") and MM.mode_of(x) != "")
	ck("guardar y abrir: tipo «relleno y trazo»", ms.any(func(x): return MM.mode_of(x) == "both" and OB.is_linked(x)), ms.map(func(x): return [String(x.name), MM.mode_of(x)]))
	im = await img(); await K.shot("abierto")
	print("RESULT: ", "OK" if K.fails == 0 else "FAIL %d" % K.fails)
	quit(1 if K.fails else 0)
