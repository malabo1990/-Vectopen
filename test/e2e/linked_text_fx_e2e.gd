## El texto en trazado es UN objeto: una sola fila en Capas y admite máscara,
## fusión 3D, shader, patrón, efectos… como cualquier texto. (2026-12-23)
extends "res://test/e2e/attached_text_e2e.gd"
var ic
var OB
func nuevo(ab, x: float, y: float, txt := "CURVA") -> Array:
	var c := Curve2D.new()
	c.add_point(Vector2.ZERO, Vector2.ZERO, Vector2(80, -100)); c.add_point(Vector2(280, 0), Vector2(-80, -100))
	var p = K.api.add_curve(c, false); p.global_position = ab.global_position + Vector2(x, y)
	var t = K.api.add_text(p.position + Vector2(0, -160), txt, 60, Color.BLUE)
	await K.frames(4)
	var l: Line2D = K.api.text_on_path(t, p)
	await K.frames(5)
	return [l, t, p]
func img() -> Image:
	await K.frames(6)
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()
## Colores distintos y píxeles «c» en la caja global del texto
func px(im: Image, r: Rect2, f: Callable) -> int:
	var a := scr(r.position); var b := scr(r.end); var n := 0
	for y in range(int(a.y), int(b.y)):
		for x in range(int(a.x), int(b.x)):
			if x >= 0 and y >= 0 and x < im.get_width() and y < im.get_height() and f.call(im.get_pixel(x, y)): n += 1
	return n
static func azul(c: Color) -> bool: return c.b > 0.7 and c.r < 0.3 and c.g < 0.3
static func rojo(c: Color) -> bool: return c.r > 0.7 and c.b < 0.3 and c.g < 0.3
static func verde(c: Color) -> bool: return c.g > 0.7 and c.r < 0.3 and c.b < 0.3
func filas() -> Array:
	var out: Array = []
	for t in root.find_children("*", "Tree", true, false):
		var p: Node = t
		while p and not p.has_method("sincronizar_arbol_completo"): p = p.get_parent()
		if p == null or p.layer_tree != t: continue
		var it: TreeItem = t.get_root()
		while it:
			var n = it.get_metadata(1)
			if is_instance_valid(n): out.append([it.get_text(0), n, p._clave_icono(n, "shape")])
			it = it.get_next_in_tree()
		break
	return out
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://linked_fx")
	if not await K.boot("smart"): quit(1); return
	ic = root.get_node("InspectorCore")
	OB = load("res://script_gdscript/shapes/object_brush.gd")
	VX = load("res://script_gdscript/system/vector_export.gd")
	for ly in root.find_children("*", "CanvasLayer", true, false): ly.visible = false
	var ab: Node2D = await K.artboard(Vector2(1200, 900), "FX")
	await K.look_at(ab); K.canvas.switch_tool("move"); await K.frames(5)
	var g: Callable = func(l): return K.canvas.get_current_tool()._global_rect(l).grow(20)
	var loc: Callable = func(l): return ab.to_local(K.canvas.get_current_tool()._global_rect(l).get_center())
	var osc := func(c): return c.v < 0.5 and c.b < 0.45
	var im: Image
	# patrón
	var A = await nuevo(ab, 40, 200)
	im = await img(); ck("base: letras azules", px(im, g.call(A[0]), azul) > 500)
	ck("patrón: se acepta", K.api.set_pattern(A[0], K.api.pattern_ids()[0]))
	im = await img(); ck("patrón: se ve en las letras", px(im, g.call(A[0]), azul) < 50 and A[0].get_node_or_null("_BrushFill") == null, px(im, g.call(A[0]), azul))
	# shader (invierte el color: azul → amarillo)
	var B = await nuevo(ab, 340, 200)
	ck("shader: se acepta", K.api.apply_shader([B[0]], K.api.shader_code("Invertir") if K.api.shader_code("Invertir") != "" else K.api.shader_templates()[1]), K.api.shader_templates())
	im = await img(); ck("shader: cambia las letras y no pinta un cuadro", px(im, g.call(B[0]), azul) < 50 and px(im, g.call(B[0]), func(c): return c.r > 0.95 and c.g > 0.95 and c.b > 0.95) > 5000, px(im, g.call(B[0]), azul))
	# máscara
	var C = await nuevo(ab, 640, 200)
	var r = K.api.add_rect(loc.call(C[0]), Vector2(330, 240)); ic._write(r, "fill_color", Color.RED); await K.frames(3)
	ck("máscara: el texto recorta", K.api.make_mask(C[0], [r]))
	im = await img(); var nr := px(im, g.call(C[0]), rojo); ck("máscara: rojo solo en las letras", nr > 1500 and nr < 9000, nr)
	await undo(); im = await img(); ck("máscara: Ctrl+Z", r.get_parent() == ab and C[0].clip_children == 0 and px(im, g.call(C[0]), rojo) > 15000)
	K.api.redo(); im = await img(); ck("máscara: rehacer", absf(px(im, g.call(C[0]), rojo) - nr) < 60)
	ic._write(C[1], "text", "NUEVO"); im = await img()
	ck("máscara: el texto se sigue editando", ic.path_text_source(C[0]) == C[1] and px(im, g.call(C[0]), rojo) > 1500 and absf(px(im, g.call(C[0]), rojo) - nr) > 60)
	# fusión 3D
	var D = await nuevo(ab, 40, 480)
	K.api.select([D[0]]); await K.frames(3)
	var t0 := Time.get_ticks_usec()
	ContextMenuActions.execute("make_blend_3d", K.canvas)
	print("NOTA fusión 3D en ms: ", (Time.get_ticks_usec() - t0) / 1000.0)
	im = await img(); ck("fusión 3D: volumen con su color", px(im, g.call(D[0]).grow(40), osc) > 1500 and px(im, g.call(D[0]), azul) > 500, [px(im, g.call(D[0]).grow(40), osc), px(im, g.call(D[0]), azul)])
	ck("fusión 3D: sigue enlazado y elegir su texto elige el visible", ic.path_text_source(D[0]) == D[1])
	var w0: float = D[0].width; ic._write(D[1], "font_size", 80); await create_timer(0.4).timeout
	ck("fusión 3D: cambiar el tamaño actualiza el volumen", D[0].width > w0 * 1.2 and D[0].get_parent().get_children().filter(func(q): return q.has_meta("_vol_tint") and is_equal_approx(q.width, D[0].width) and q.get_meta("_vol_tint")["steps"].size() > 5).size() == 1, D[0].get_parent().get_children().size())
	# dentro de una máscara
	var E = await nuevo(ab, 340, 480)
	var e = K.api.add_ellipse(loc.call(E[0]), Vector2(150, 150)); await K.frames(3)
	var gx: Rect2 = g.call(E[0])
	ck("dentro de máscara: se acepta", K.api.make_mask(e, [E[0]])); await K.frames(6)
	ck("dentro de máscara: no se mueve", g.call(E[0]).position.distance_to(gx.position) < 1.0)
	ic._write(E[1], "text", "OTRO"); await K.frames(8)
	ck("dentro de máscara: el texto sigue enlazado", ic.path_text_source(E[0]) == E[1])
	e.global_position += Vector2(30, 40); await K.frames(6)
	ck("dentro de máscara: va con ella", g.call(E[0]).position.distance_to(gx.position + Vector2(30, 40)) < 12.0, [gx, g.call(E[0])])
	im = await img(); ck("dentro de máscara: se ve", px(im, g.call(E[0]), azul) > 300, px(im, g.call(E[0]), azul))
	# efectos y degradado
	var F = await nuevo(ab, 640, 480)
	K.api.add_effect(F[0], "Drop Shadow"); im = await img()
	var gris := func(c): return c.s < 0.25 and c.v < 0.9 and c.v > 0.2
	ck("sombra: se ve", px(im, g.call(F[0]), gris) > 150, px(im, g.call(F[0]), gris))
	var fin: Vector2 = F[2].to_global(F[2].curve.sample_baked(F[2].curve.get_baked_length() * 0.88))
	ck("sombra: de las letras, no de la curva", px(im, Rect2(fin, Vector2.ZERO).grow(16), gris) < 60, px(im, Rect2(fin, Vector2.ZERO).grow(16), gris))
	for ef in ["Outline", "Inner Shadow", "Gradient Overlay", "Extrusion", "Blur"]:
		ic._write(F[0], "effects", []); await K.frames(4)
		var limpio := await img()
		K.api.add_effect(F[0], ef); im = await img()
		var dif := 0
		var rf: Rect2 = g.call(F[0]); var a0 := scr(rf.position); var b0 := scr(rf.end)
		for yy in range(int(a0.y), int(b0.y)):
			for xx in range(int(a0.x), int(b0.x)):
				if not limpio.get_pixel(xx, yy).is_equal_approx(im.get_pixel(xx, yy)): dif += 1
		var dc := 0
		var c0 := scr(fin)
		for yy in range(-12, 12):
			for xx in range(-12, 12):
				if not limpio.get_pixel(int(c0.x) + xx, int(c0.y) + yy).is_equal_approx(im.get_pixel(int(c0.x) + xx, int(c0.y) + yy)): dc += 1
		ck("efecto %s: en las letras" % ef, dif > 100 and dc < 20, [dif, dc])
	ic._write(F[0], "effects", []); K.api.add_effect(F[0], "Drop Shadow")
	var G = await nuevo(ab, 40, 760)
	K.api.select([G[0]]); await K.frames(3)
	ic.apply("fill_paint", {"type": "linear", "angle": 0.0, "stops": [[0.0, Color.RED], [1.0, Color.BLUE]]}); im = await img()
	ck("degradado: en las letras", px(im, g.call(G[0]), rojo) > 80 and px(im, g.call(G[0]), azul) > 80, [px(im, g.call(G[0]), rojo), px(im, g.call(G[0]), azul)])
	await undo(); im = await img(); ck("degradado: Ctrl+Z", px(im, g.call(G[0]), rojo) == 0 and px(im, g.call(G[0]), azul) > 500)
	K.api.redo()
	# material y grupo
	var H = await nuevo(ab, 340, 760)
	K.api.select([H[0]]); await K.frames(3)
	ContextMenuActions.execute("mat_gold", K.canvas); im = await img()
	ck("material: oro en las letras", px(im, g.call(H[0]), azul) < 200, px(im, g.call(H[0]), azul))
	var I = await nuevo(ab, 640, 760)
	var rr = K.api.add_rect(loc.call(I[0]) + Vector2(0, 60), Vector2(60, 40)); await K.frames(3)
	var gg: Node2D = K.api.group([I[0], rr]); await K.frames(5)
	ck("grupo: sigue enlazado", ic.path_text_source(I[0]) == I[1])
	gg.scale = Vector2(1.2, 1.2); await K.frames(5); var wi: float = I[0].width
	ic._write(I[1], "text", "GRUPO"); await K.frames(8)
	ck("grupo ampliado: no cambia de tamaño al editar", absf(I[0].width - wi) < wi * 0.1, [wi, I[0].width])
	# Capas: una fila por texto
	await create_timer(1.0).timeout
	for ly in root.find_children("*", "CanvasLayer", true, false): ly.visible = true
	await K.frames(20)
	var fs := filas()
	print("NOTA filas: ", fs.map(func(q): return [q[0], q[2]]))
	ck("Capas: el texto original no tiene fila", fs.size() > 5 and not fs.any(func(q): return q[1] in [A[1], B[1], C[1], F[1], G[1], H[1]]))
	ck("Capas: icono y nombre de texto", fs.any(func(q): return q[1] == A[0] and q[2] == "text" and not ("trazado" in q[0])))
	await K.shot("todo")
	# exportar
	var svg: Dictionary = VX.collect(ab)
	ck("exportar: máscara con las letras", svg["items"].any(func(q): return q.get("clip") != null))
	ck("exportar: patrón en las letras", svg["items"].any(func(q): return q.get("pattern") != null))
	# borrar y deshacer
	K.api.delete(A[0]); await K.frames(4)
	ck("borrar: se va el texto entero", not A[0].is_inside_tree() and not A[1].is_inside_tree() and A[2].is_inside_tree())
	await undo(); ck("borrar: Ctrl+Z", A[0].is_inside_tree() and A[1].is_inside_tree() and not A[1].visible and ic.path_text_source(A[0]) == A[1])
	# documento anterior: figura metida en el texto oculto
	var J = await nuevo(ab, 850, 330, "VIEJO")
	var q = K.api.add_rect(loc.call(J[0]), Vector2(300, 200)); ic._write(q, "fill_color", Color.GREEN); await K.frames(3)
	q.reparent(J[1], true); await K.frames(6)
	ck("documento anterior: lo metido en el texto oculto pasa al visible", q.get_parent() == J[0] and q.is_visible_in_tree())
	# separar del trazado devuelve el contenido
	K.api.release_text_on_path(C[0]); await K.frames(5)
	ck("separar: el texto normal conserva su máscara", r.get_parent() == C[1] and C[1].visible and C[1].clip_children != 0)
	await undo()
	ck("separar: Ctrl+Z", r.get_parent() == C[0] and C[0].clip_children != 0 and not C[1].visible)
	# guardar y abrir
	var abs: Array = await K.save_reload("fx"); await K.frames(10)
	var ls: Array = abs[-1].find_children("*", "Line2D", true, false).filter(func(x): return OB.is_linked(x))
	ck("guardar y abrir: todos enlazados", ls.size() >= 9 and ls.all(func(x): return ic.path_text_source(x) != null), ls.map(func(x): return [String(x.name), ic.path_text_source(x) != null]))
	ck("guardar y abrir: máscara", ls.any(func(x): return x.clip_children != 0 and x.get_children().any(func(y): return y is VectorShape)))
	print("RESULT: ", "OK" if K.fails == 0 else "FAIL %d" % K.fails)
	quit(1 if K.fails else 0)
