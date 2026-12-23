## TEXTO COMO MÁSCARA Y CON PATRÓN (petición del usuario 2026-12-21: «el
## texto no puede ser máscara para sus hijos ni mostrar un patrón, solo
## colores»).
## regression: la máscara de texto recortaba con su etiqueta TRANSPARENTE (el
## texto visible lo pinta el editor nativo) → el contenido desaparecía; y
## mask_stroke.wants() rompía con float(null) en el «stroke_width» del texto.
## regression: el panel Patrones no aceptaba textos.
##   bash test/run_e2e.sh text_mask_pattern_e2e
extends SceneTree
var K

func _init() -> void:
	_run.call_deferred()
	create_timer(240.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func img() -> Image:
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()

func px(im: Image, g: Vector2) -> Color:
	var sp: Vector2 = K.canvas.get_viewport().get_canvas_transform() * g
	return im.get_pixelv(Vector2i(sp))

## Puntos (globales) DENTRO de las letras: rejilla sobre cada glifo.
func letter_points(txt: Node2D) -> Array:
	var dl = txt.get_node("DisplayLabel")
	var k := float(maxi(1, dl.get_theme_font_size("font_size"))) / float(dl._outline_fs)
	var xf: Transform2D = dl.get_global_transform() * Transform2D(0.0, Vector2(k, k), 0.0, Vector2.ZERO)
	var out: Array = []
	for p in dl._get_triangle_polys():
		var poly: PackedVector2Array = p["poly"]
		var r := Rect2(poly[0], Vector2.ZERO)
		for v in poly:
			r = r.expand(v)
		for iy in 7:
			for ix in 7:
				var q := r.position + r.size * Vector2((ix + 0.5) / 7.0, (iy + 0.5) / 7.0)
				if Geometry2D.is_point_in_polygon(q, poly):
					out.append(xf * q)
	return out

func drag_screen(a: Vector2, b: Vector2) -> void:
	Input.warp_mouse(a)
	var m := InputEventMouseMotion.new(); m.position = a; m.global_position = a
	Input.parse_input_event(m)
	await K.frames(2)
	var e := InputEventMouseButton.new()
	e.position = a; e.global_position = a; e.button_index = MOUSE_BUTTON_LEFT; e.pressed = true; e.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(e); Input.flush_buffered_events()
	await K.frames(2)
	for i in 8:
		var q := a.lerp(b, (i + 1) / 8.0)
		var mm := InputEventMouseMotion.new(); mm.position = q; mm.global_position = q; mm.button_mask = MOUSE_BUTTON_MASK_LEFT
		mm.relative = (b - a) / 8.0
		Input.parse_input_event(mm); Input.flush_buffered_events()
		await K.frames(1)
	var u := InputEventMouseButton.new()
	u.position = b; u.global_position = b; u.button_index = MOUSE_BUTTON_LEFT; u.pressed = false
	Input.parse_input_event(u); Input.flush_buffered_events()
	await K.frames(4)

func is_red(c: Color) -> bool:
	return c.r > 0.8 and c.g < 0.25 and c.b < 0.25

func red_share(im: Image, pts: Array) -> float:
	var n := 0
	for g in pts:
		if is_red(px(im, g)):
			n += 1
	return float(n) / maxf(1.0, pts.size())

func find_text(root_n: Node, nm: String) -> Node2D:
	for n in root_n.find_children("*", "Node2D", true, false):
		if String(n.get_meta("shape_type", "")).begins_with("text_") and String(n.get_meta("text", "")) == nm:
			return n
	return null

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://text_mask_pattern")
	K.check("arranque", await K.boot("modern"))
	var ab: Node2D = await K.artboard(Vector2(900, 800), "P", Color.WHITE)
	var o := ab.global_position
	var txt: Node2D = K.api.add_text(o + Vector2(80, 120), "HOLA", 170, Color.BLACK)
	await K.look_at(ab)
	await K.frames(10)
	var tb: Rect2 = K.canvas.get_current_tool()._global_rect(txt)
	var r = K.api.add_rect(tb.get_center(), tb.size * 3.0, 0.0, "Contenido")
	K.api.set_prop(r, "fill_color", Color(1, 0, 0))
	K.api.set_prop(r, "stroke_width", 0.0)
	await K.frames(6)
	var outside := tb.position - Vector2(14, 14)   # dentro del rojo, fuera de las letras
	var im := await img()
	K.check("contenido rojo bajo el texto (antes de la máscara)", is_red(px(im, outside)), str(px(im, outside)))

	# 1) Máscara con la API (antes: «la máscara tiene que ser una figura»)
	K.check("make_mask acepta un texto", K.api.make_mask(txt, [r]))
	await K.frames(8)
	var pts := letter_points(txt)
	im = await img()
	var share := red_share(im, pts)
	K.check("el contenido se ve DENTRO de las letras", pts.size() > 20 and share > 0.8, "%d puntos, %.0f %% rojo" % [pts.size(), share * 100.0])
	K.check("y FUERA de las letras queda recortado", not is_red(px(im, outside)), str(px(im, outside)))
	var vrt := txt.get_node_or_null("VectorRichText") as CanvasItem
	K.check("el texto sigue visible con la máscara puesta", vrt == null or vrt.self_modulate.a > 0.99)
	K.check("el contenido sigue siendo hijo del texto (no de una pieza interna)", r.get_parent() == txt, str(r.get_parent().name))
	var ls = root.find_children("*", "", true, false).filter(func(n): return n.has_method("sincronizar_arbol_completo"))
	if not ls.is_empty():
		ls[0].sincronizar_arbol_completo()
		await K.frames(4)
		K.check("Capas muestra el hijo del texto", ls[0]._node_to_item_map.has(r))
	# seleccionar el hijo y arrastrarlo con el ratón (antes no se podía)
	K.api.select([r])
	await K.frames(3)
	var g0: Vector2 = r.global_position
	var sp0: Vector2 = K.canvas.get_viewport().get_canvas_transform() * pts[0]
	await drag_screen(sp0, sp0 + Vector2(40, 0))
	K.check("el hijo se arrastra con el ratón", r.global_position.distance_to(g0) > 10.0, "%s → %s" % [g0, r.global_position])
	K.api.undo()
	await K.frames(4)

	# regression: con máscara, el recorte se comía el TRAZO del texto. Trazo
	# verde: se ve, por encima del contenido rojo.
	K.api.set_prop(txt, "stroke_color", Color(0, 0.8, 0))
	K.api.set_prop(txt, "stroke_width", 8.0)
	await K.frames(12)
	var mim := await img()
	var mg := 0
	var mtb: Rect2 = K.canvas.get_current_tool()._global_rect(txt)
	var ma: Vector2 = K.canvas.get_viewport().get_canvas_transform() * mtb.position
	var mb: Vector2 = K.canvas.get_viewport().get_canvas_transform() * mtb.end
	for y in range(int(ma.y), int(mb.y), 2):
		for x in range(int(ma.x), int(mb.x), 2):
			var c := mim.get_pixel(clampi(x, 0, mim.get_width() - 1), clampi(y, 0, mim.get_height() - 1))
			if c.g > 0.6 and c.r < 0.3 and c.b < 0.3:
				mg += 1
	K.check("máscara: el trazo del texto se ve", mg > 50, "%d píxeles verdes" % mg)
	# regression (documento del usuario: letra gruesa con trazo de 9 px): el
	# trazo se pintaba ENCIMA del contenido y tapaba las letras enteras. Ahora
	# va detrás, como en un texto normal: el contenido llena las letras.
	var sh_sk := red_share(mim, letter_points(txt))
	K.check("máscara con trazo: el contenido se ve dentro de las letras", sh_sk > 0.7, "%.0f %% rojo" % (sh_sk * 100.0))
	var ovs := txt.get_parent().get_children().filter(func(c): return String(c.name).begins_with("_MaskStroke_"))
	K.check("máscara con trazo: el trazo va detrás del texto", ovs.size() == 1 and ovs[0].get_index() == txt.get_index() - 1)
	K.check("máscara: el trazo no es una capa (no sale en Capas ni se guarda)", txt.get_children().all(func(c): return String(c.name) != "TextMaskStroke"))
	K.api.undo()   # los dos pasos del trazo: la prueba deshace luego la máscara
	K.api.undo()
	await K.frames(8)
	K.check("sin trazo: fuera el trazo de encima", txt.get_parent().get_children().all(func(c): return not String(c.name).begins_with("_MaskStroke_") or c.is_queued_for_deletion()))
	# regression: «a curvas» con el texto como máscara borraba el contenido
	K.check("a curvas se niega si el texto es máscara (no pierde el contenido)", K.api.text_to_curves(txt) == null and is_instance_valid(r) and r.get_parent() == txt)
	K.api.undo()
	await K.frames(8)
	im = await img()
	K.check("deshacer: sin recorte y el texto vuelve a verse", is_red(px(im, outside)) and (vrt == null or vrt.self_modulate.a > 0.99), "%s a=%.2f" % [px(im, outside), vrt.self_modulate.a if vrt else 1.0])
	K.api.redo()
	await K.frames(8)
	K.check("soltar máscara devuelve el contenido", K.api.release_mask(txt).size() == 1)
	await K.frames(8)
	im = await img()
	K.check("tras soltar: rojo fuera de las letras y texto visible", is_red(px(im, outside)) and (vrt == null or vrt.self_modulate.a > 0.99))

	# 1b) La misma máscara desde el botón de Capas (hijo arrastrado dentro del texto)
	if not ls.is_empty():
		r.reparent(txt, true)
		await K.frames(3)
		ls[0]._activar_mascara(null, txt)
		await K.frames(8)
		im = await img()
		var sh_l := red_share(im, letter_points(txt))
		K.check("Capas: máscara de texto muestra el contenido en las letras", int(txt.clip_children) != 0 and sh_l > 0.8 and not is_red(px(im, outside)), "%.0f %% rojo" % (sh_l * 100.0))
		K.check("Capas: el texto sigue visible y el hijo sigue en su sitio", r.get_parent() == txt and (vrt == null or vrt.self_modulate.a > 0.99))
		ls[0]._desactivar_mascara(null, txt)
		await K.frames(8)
		im = await img()
		K.check("Capas: quitar la máscara", int(txt.clip_children) == 0 and is_red(px(im, outside)))
		# regression: el clic DERECHO en el botón de máscara de un texto no
		# abría el selector de tipo (relleno / trazo / los dos), como en las figuras
		var it_t = ls[0]._node_to_item_map.get(txt)
		ls[0]._on_tree_button_clicked(it_t, 0, 3, MOUSE_BUTTON_RIGHT)
		await K.frames(4)
		var pk := root.get_node_or_null("MaskPicker")
		K.check("Capas: clic derecho en la máscara del texto abre el selector de tipo", pk != null)
		if pk:
			pk.queue_free()
			await K.frames(2)
		K.api.set_prop(txt, "stroke_color", Color(0, 0.8, 0))
		K.api.set_prop(txt, "stroke_width", 3.0)
		await K.frames(8)
		var MM = load("res://script_gdscript/shapes/mask_mode.gd")
		K.check("texto con trazo: los tres tipos de máscara", MM.allowed(txt).size() == 3, str(MM.allowed(txt)))
		ls[0]._aplicar_modo_mascara(it_t, txt, "fill")
		await K.frames(10)
		im = await img()
		var sh_fill := red_share(im, letter_points(txt))
		K.check("máscara de RELLENO del texto: contenido en las letras", MM.mode_of(txt) == "fill" and sh_fill > 0.5 and not is_red(px(im, outside)), "%.0f %%" % (sh_fill * 100.0))
		var sib := txt.get_parent().get_children().filter(func(c): return String(c.name).begins_with("_MaskStroke_"))
		K.check("máscara de relleno: el trazo del texto se pinta (detrás)", sib.size() == 1)
		ls[0]._aplicar_modo_mascara(it_t, txt, "stroke")
		await K.frames(10)
		im = await img()
		var sh_st := red_share(im, letter_points(txt))
		# las letras (con su patrón) van encima: el contenido solo en la línea (2026-12-23)
		var rojos := 0
		for y in range(0, im.get_height(), 2):
			for x in range(0, im.get_width(), 2):
				rojos += int(is_red(im.get_pixel(x, y)))
		K.check("máscara de TRAZO del texto: el contenido solo en la línea", MM.mode_of(txt) == "stroke" and sh_st < 0.1 and rojos > 40, "%.0f %% (relleno %.0f %%), %d px en la línea" % [sh_st * 100.0, sh_fill * 100.0, rojos])
		K.api.undo()
		await K.frames(8)
		K.check("deshacer vuelve a la máscara de relleno", MM.mode_of(txt) == "fill")
		ls[0]._aplicar_modo_mascara(it_t, txt, "")
		await K.frames(6)
		K.api.set_prop(txt, "stroke_width", 0.0)
		await K.frames(6)
		K.check("quitar desde el selector", int(txt.clip_children) == 0)
		r.reparent(ab, true)
		await K.frames(3)

	# 2) Patrón en el texto (antes el panel Patrones no aceptaba textos)
	var ids: Array = K.api.pattern_ids()
	var pid := ""
	for id in ids:
		if String(id).contains("stripe") or String(id).contains("raya"):
			pid = String(id)
			break
	if pid == "" and not ids.is_empty():
		pid = String(ids[0])
	K.api.delete([r])
	await K.frames(4)
	K.check("set_pattern acepta un texto", K.api.set_pattern(txt, pid, {"scale": 2.0}), pid)
	await K.frames(10)
	var fx := txt.get_node_or_null("TextFx")
	var front := txt.get_node_or_null("TextFxFront")
	var has_drawer := front != null and front.get_children().any(func(c): return String(c.get_meta("kind", "")) == "pattern_fill")
	K.check("las letras se pintan con el patrón", fx != null and has_drawer)
	im = await img()
	var cols := {}
	for g in letter_points(txt):
		var c := px(im, g)
		cols[c.to_html(false)] = true
	K.check("dentro de las letras se ven varios colores (no solo el del texto)", cols.size() >= 2, "%d colores" % cols.size())
	# regression: con el patrón (texto original oculto) el TRAZO del texto
	# desaparecía. Trazo verde: tiene que seguir viéndose alrededor.
	K.api.set_prop(txt, "stroke_color", Color(0, 0.8, 0))
	K.api.set_prop(txt, "stroke_width", 8.0)
	await K.frames(12)
	var dl_s = txt.get_node("DisplayLabel")
	K.check("el texto tiene trazo", dl_s.has_stroke(), str(dl_s.stroke_width()))
	var front2 := txt.get_node_or_null("TextFxFront")
	K.check("con patrón, el trazo se redibuja", front2 != null and front2.get_child(0).get_meta("kind", "") == "text_stroke")
	im = await img()
	var tb2: Rect2 = K.canvas.get_current_tool()._global_rect(txt)
	var greens := 0
	var tl2: Vector2 = K.canvas.get_viewport().get_canvas_transform() * tb2.position
	var br2: Vector2 = K.canvas.get_viewport().get_canvas_transform() * tb2.end
	for y in range(int(tl2.y), int(br2.y), 2):
		for x in range(int(tl2.x), int(br2.x), 2):
			var c := im.get_pixel(clampi(x, 0, im.get_width() - 1), clampi(y, 0, im.get_height() - 1))
			if c.g > 0.6 and c.r < 0.3 and c.b < 0.3:
				greens += 1
	K.check("el trazo verde se ve con el patrón puesto", greens > 50, "%d píxeles verdes" % greens)
	K.api.set_prop(txt, "stroke_width", 0.0)
	await K.frames(6)
	# regression: «a curvas» perdía el patrón (letras en su color)
	var cv = K.api.text_to_curves(txt)
	await K.frames(6)
	var with_pat := 0
	if cv:
		for ch in cv.get_children():
			if ch.has_meta("fill_pattern"):
				with_pat += 1
	K.check("a curvas: cada letra conserva el patrón", cv != null and with_pat > 0 and with_pat == cv.get_child_count(), "%d letras con patrón" % with_pat)
	K.api.undo()
	await K.frames(8)
	K.api.clear_pattern(txt)
	await K.frames(8)
	K.check("quitar el patrón: vuelve el color y se quita la capa", txt.get_node_or_null("TextFx") == null and (vrt == null or vrt.self_modulate.a > 0.99))

	# 3) Guardar y abrir con patrón y con máscara
	K.api.set_pattern(txt, pid, {"scale": 2.0})
	var r2 = K.api.add_rect(o + Vector2(450, 600), Vector2(900, 400), 0.0, "Contenido2")
	K.api.set_prop(r2, "fill_color", Color(1, 0, 0))
	K.api.set_prop(r2, "stroke_width", 0.0)
	var txt2: Node2D = K.api.add_text(o + Vector2(80, 470), "MAR", 100, Color.BLACK)
	await K.frames(6)
	K.api.make_mask(txt2, [r2])
	await K.frames(8)
	# Exportar a SVG: el patrón y el recorte con las letras (antes: texto negro
	# y el contenido de la máscara entero)
	var svg_p := ProjectSettings.globalize_path("user://text_mask_pattern/texto.svg")
	DirAccess.make_dir_recursive_absolute(svg_p.get_base_dir())
	var exported: bool = await K.api.export(svg_p, ab)
	var svg := FileAccess.get_file_as_string(svg_p) if exported else ""
	K.check("SVG: el texto lleva el patrón", svg.contains("<pattern") and svg.contains("url(#pt"), str(svg.length()))
	K.check("SVG: la máscara de texto recorta el contenido", svg.contains("<clipPath") and svg.contains("clip-path="))
	var abs: Array = await K.save_reload("texto_mascara_patron")
	if not abs.is_empty():
		await K.look_at(abs[0])
	await K.frames(10)
	var a := find_text(root, "HOLA")
	var b := find_text(root, "MAR")
	K.check("al abrir, el texto conserva el patrón", a != null and a.has_meta("fill_pattern") and a.get_node_or_null("TextFx") != null)
	if b:
		var pts2 := letter_points(b)
		im = await img()
		var sh2 := red_share(im, pts2)
		K.check("al abrir, la máscara de texto sigue mostrando el contenido", sh2 > 0.8, "%.0f %% rojo" % (sh2 * 100.0))
	else:
		K.check("al abrir, existe el texto con máscara", false)
	await K.shot("texto_mascara_patron")
	print("RESULT: %s" % ("OK" if K.fails == 0 else "FAIL %d" % K.fails))
	quit(0 if K.fails == 0 else 1)
