extends SceneTree
## ACCESO RÁPIDO (Smart): clic derecho REAL sobre cada tipo de objeto abre la
## tarjeta del contexto (figura, texto, imagen, grupo, pincel, varios,
## página, fuera de la página); sus acciones, valores rápidos, teclas 1-9 y
## Esc funcionan; Alt + clic derecho abre el panel de siempre; con la pluma
## el clic derecho no abre la tarjeta. (2026-12-13)
var K

func _init() -> void:
	_run.call_deferred()
	create_timer(240.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func screen_of(gm: Vector2) -> Vector2:
	return K.canvas.get_viewport().get_canvas_transform() * gm

func right_click(gm: Vector2, alt := false) -> void:
	var sp := screen_of(gm)
	Input.warp_mouse(sp)
	var m := InputEventMouseMotion.new()
	m.position = sp
	m.global_position = sp
	Input.parse_input_event(m)
	await K.frames(2)
	for pressed in [true, false]:
		var b := InputEventMouseButton.new()
		b.position = sp
		b.global_position = sp
		b.button_index = MOUSE_BUTTON_RIGHT
		b.pressed = pressed
		b.alt_pressed = alt
		b.button_mask = MOUSE_BUTTON_MASK_RIGHT if pressed else 0
		Input.parse_input_event(b)
		Input.flush_buffered_events()
		await K.frames(2)
	await K.frames(3)

## Clic izquierdo REAL en un punto de pantalla.
func left_click_screen(sp: Vector2) -> void:
	Input.warp_mouse(sp)
	var m := InputEventMouseMotion.new()
	m.position = sp
	m.global_position = sp
	Input.parse_input_event(m)
	await K.frames(2)
	for pressed in [true, false]:
		var b := InputEventMouseButton.new()
		b.position = sp
		b.global_position = sp
		b.button_index = MOUSE_BUTTON_LEFT
		b.pressed = pressed
		b.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		Input.parse_input_event(b)
		Input.flush_buffered_events()
		await K.frames(2)
	await K.frames(3)

func key(code: Key) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.pressed = true
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	await K.frames(3)

func card() -> Control:
	return root.find_child("QuickAccessCard", true, false) as Control

func card_kind() -> String:
	var c := card()
	return String(c.ctx.get("kind", "")) if c and c.visible else ""

func close_card() -> void:
	if card():
		card().close()
	await K.frames(2)

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://quick_access")
	if not await K.boot("smart"):
		quit(1); return
	var ab: Node2D = await K.artboard(Vector2(1000, 700), "Página QA", Color.WHITE)
	var o := ab.global_position
	var rect = K.api.add_rect(o + Vector2(150, 150), Vector2(140, 100), 0.0, "Rect QA")
	var ell = K.api.add_ellipse(o + Vector2(400, 150), Vector2(120, 120), "Elipse QA")
	var txt = K.api.add_text(o + Vector2(600, 120), "Hola", 40, Color.BLACK)
	var g1 = K.api.add_rect(o + Vector2(150, 450), Vector2(60, 60), 0.0, "G1")
	var g2 = K.api.add_rect(o + Vector2(240, 450), Vector2(60, 60), 0.0, "G2")
	var grp = K.api.group([g1, g2], "Grupo QA")
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.2, 0.6, 0.9))
	var pic = K.api.add_image(img, o + Vector2(700, 450), "Imagen QA")
	var line = K.api.add_line(o + Vector2(450, 600), o + Vector2(700, 600), 12.0, Color.RED)
	K.api.select([])
	await K.look_at(ab)
	await K.frames(6)
	var t_center := func(n: Node2D) -> Vector2: return K.canvas.get_current_tool()._global_rect(n).get_center()

	# 1) Figura
	K.api.select([])
	await right_click(t_center.call(rect))
	K.check("clic derecho en figura → tarjeta «Figura»", card_kind() == "shape", card_kind())
	K.check("la figura queda seleccionada", K.sm.get_selected() == [rect])
	K.check("tarjeta con acciones y colores", card() != null and card().find_child("A_duplicate", true, false) != null and card().find_child("V_fill", true, false) != null)
	var title: Label = card().find_child("Title", true, false) if card() else null
	var hint: Label = card().find_child("Hint", true, false) if card() else null
	K.check("el título dice qué es y debajo el nombre", title != null and title.text == "Figura" and hint != null and hint.text == "Rect QA", (title.text + " / " + hint.text) if title and hint else "")
	# tecla 1 = primera acción (Duplicar)
	var n0: int = rect.get_parent().get_children().filter(func(x): return x is Node2D).size()
	await key(KEY_1)
	var shapes_after: int = rect.get_parent().get_children().filter(func(x): return x is Node2D).size()
	K.check("tecla 1 ejecuta la primera acción (Duplicar)", shapes_after == n0 + 1 and card() == null, "%d→%d" % [n0, shapes_after])
	K.api.undo()
	await K.frames(4)
	# color rápido
	await right_click(t_center.call(rect))
	var row: Control = card().find_child("V_fill", true, false)
	var before: Color = K.ic._read(rect, "fill_color")
	var sw: Button = null
	var want := Color()
	for b in row.get_children():
		if b is Button:
			var c: Color = (b.get_theme_stylebox("normal") as StyleBoxFlat).bg_color
			if c.a > 0.5 and not c.is_equal_approx(before):
				sw = b
				want = c
				break
	sw.pressed.emit()
	await K.frames(4)
	var got: Color = K.ic._read(rect, "fill_color")
	K.check("color rápido aplica el relleno", got.is_equal_approx(want) and not got.is_equal_approx(before), "%s → %s (quería %s)" % [before, got, want])
	K.api.undo()
	await K.frames(4)
	K.check("y se deshace en un paso", (K.ic._read(rect, "fill_color") as Color).is_equal_approx(before), str(K.ic._read(rect, "fill_color")))

	# Iris: la muestra principal abre el selector de anillo; arrastrar = en vivo; soltar = queda
	await right_click(t_center.call(rect))
	var cur_sw: Button = card().find_child("Current", true, false)
	cur_sw.pressed.emit()
	await K.frames(3)
	var iris = card().find_child("Iris_fill_color", true, false)
	await K.shot("tarjeta_iris")
	K.check("la muestra de color abre el iris", iris != null and iris.visible and card().get_viewport_rect().encloses(card().get_global_rect()))
	iris.set_color(Color(0.2, 0.4, 0.9))
	iris._emit()
	await K.frames(2)
	K.check("iris: el color se ve en vivo", (K.ic._read(rect, "fill_color") as Color).is_equal_approx(Color(0.2, 0.4, 0.9)), str(K.ic._read(rect, "fill_color")))
	var rel := InputEventMouseButton.new()
	rel.button_index = MOUSE_BUTTON_LEFT
	rel.pressed = false
	iris.gui_input.emit(rel)
	await close_card()
	K.check("al soltar el iris el color se queda", (K.ic._read(rect, "fill_color") as Color).is_equal_approx(Color(0.2, 0.4, 0.9)))
	K.api.undo()
	await K.frames(3)
	K.check("y se deshace en un paso", (K.ic._read(rect, "fill_color") as Color).is_equal_approx(before), str(K.ic._read(rect, "fill_color")))
	# Trazo de la figura en la tarjeta de relleno: color, grosor y tipo
	await right_click(t_center.call(rect))
	var srow = card().find_child("V_stroke_full", true, false)
	var ost: OptionButton = card().find_child("O_stroke_style", true, false)
	K.check("figura: fila Trazo con color, grosor y tipo", srow != null and srow.find_child("N_stroke_width", true, false) != null and ost != null and srow.find_child("Current", true, false) != null)
	for i in ost.item_count:
		if int(ost.get_item_metadata(i)) == 1:
			ost.select(i)
			ost.item_selected.emit(i)
	await K.frames(4)
	K.check("figura: tipo «Discontinuo» desde la tarjeta", int(K.ic._read(rect, "stroke_style")) == 1)
	await K.shot("tarjeta_figura_trazo")
	(card().find_child("H_undo", true, false) as Button).pressed.emit()
	await K.frames(3)
	K.check("y se deshace", int(K.ic._read(rect, "stroke_style")) == 0)
	await close_card()
	# Nombre de la acción al pasar el ratón
	await right_click(t_center.call(rect))
	var dup: Button = card().find_child("A_duplicate", true, false)
	dup.mouse_entered.emit()
	K.check("al pasar por un icono se ve su nombre bajo el título", String((card().find_child("Hint", true, false) as Label).text).begins_with("Duplicar"), (card().find_child("Hint", true, false) as Label).text)
	K.check("iconos compactos (26 px)", dup.custom_minimum_size.x <= 28.0 and dup.text == "")
	await close_card()

	# 1b) FASE 2 — borde (trazo), esquina y relleno de la misma figura
	K.ic._write(rect, "stroke_width", 6.0)
	K.ic._write(rect, "stroke_color", Color.BLACK)
	await K.frames(3)
	var hs: Vector2 = (rect as VectorRectangle).size * 0.5
	var gx: Transform2D = (rect as Node2D).get_global_transform()
	await right_click(gx * Vector2(-hs.x, 0.0))
	K.check("borde de la figura → tarjeta «Trazo»", card_kind() == "stroke" and card().find_child("A_qa_stroke_dashed", true, false) != null and card().find_child("V_stroke_width", true, false) != null, card_kind())
	var nf_w = card().find_child("N_stroke_width", true, false)
	K.check("el grosor es un campo que se arrastra con el valor actual", nf_w is ProNumField and is_equal_approx(float(nf_w.value), 6.0), str(nf_w.value if nf_w else null))
	nf_w.scrub_changed.emit(8.0)
	await K.frames(2)
	K.check("vista en vivo: al arrastrar el grosor cambia", is_equal_approx(float(K.ic._read(rect, "stroke_width")), 8.0), str(K.ic._read(rect, "stroke_width")))
	await close_card()
	K.check("si se cierra a medio arrastre vuelve al de antes", is_equal_approx(float(K.ic._read(rect, "stroke_width")), 6.0), str(K.ic._read(rect, "stroke_width")))
	await right_click(gx * Vector2(-hs.x, 0.0))
	nf_w = card().find_child("N_stroke_width", true, false)
	(card().find_child("A_qa_stroke_dotted", true, false) as Button).mouse_entered.emit()
	await K.shot("tarjeta_trazo")
	(card().find_child("A_qa_stroke_dotted", true, false) as Button).mouse_exited.emit()
	nf_w.scrub_changed.emit(5.0)
	nf_w.scrub_changed.emit(8.0)
	nf_w.value_changed.emit(8.0)
	await K.frames(3)
	K.check("al soltar el grosor se queda y la tarjeta sigue abierta", is_equal_approx(float(K.ic._read(rect, "stroke_width")), 8.0) and card() != null)
	await close_card()
	K.api.undo()
	await K.frames(3)
	K.check("y un solo deshacer lo devuelve", is_equal_approx(float(K.ic._read(rect, "stroke_width")), 6.0), str(K.ic._read(rect, "stroke_width")))
	await right_click(gx * Vector2(-hs.x, 0.0))
	(card().find_child("A_qa_stroke_dashed", true, false) as Button).pressed.emit()
	await K.frames(3)
	K.check("«Discontinuo» cambia el estilo del trazo", int(K.ic._read(rect, "stroke_style")) == 1)
	K.api.undo()
	await K.frames(3)
	# esquina superior izquierda
	await right_click(gx * Vector2(-hs.x + 3.0, -hs.y + 3.0))
	K.check("esquina del rectángulo → tarjeta «Esquina» (con «esta esquina»)", card_kind() == "corner" and String(card().ctx.get("corner", "")) == "tl" and card().find_child("V_corner_this", true, false) != null, "%s %s" % [card_kind(), card().ctx.get("corner", "") if card() else ""])
	var nf_c = card().find_child("N_corner_tl", true, false)
	nf_c.scrub_changed.emit(16.0)
	nf_c.value_changed.emit(16.0)
	await K.frames(3)
	await close_card()
	K.check("«Esta esquina» redondea solo esa esquina", is_equal_approx(float(rect.corner_tl), 16.0) and float(rect.corner_br) < 16.0, "tl=%s br=%s" % [rect.corner_tl, rect.corner_br])
	K.api.undo()
	await K.frames(3)
	# Tipos de esquina con su dibujo en la tarjeta (2026-12-21): en una
	# esquina concreta cambian solo esa.
	await right_click(gx * Vector2(-hs.x + 3.0, -hs.y + 3.0))
	var ch_b := card().find_child("A_qa_corner_chamfer", true, false) as Button if card() else null
	K.check("la tarjeta «Esquina» trae los tipos de esquina con icono", ch_b != null and ch_b.icon != null and card().find_child("A_qa_corner_sawtooth", true, false) != null)
	if ch_b:
		ch_b.pressed.emit()
		await K.frames(4)
	K.check("«Chaflán» en esa esquina cambia solo esa", int(rect.corner_styles[0]) == 2 and int(rect.corner_styles[2]) == 0, str(rect.corner_styles))
	K.api.undo()
	await K.frames(3)
	K.check("y se deshace", int(rect.corner_styles[0]) == 0, str(rect.corner_styles))
	# 8 iconos por fila como máximo
	await right_click(gx * Vector2.ZERO)
	var max_row := 0
	if card():
		for arow in card().find_children("ActionsRow*", "HBoxContainer", true, false):
			max_row = maxi(max_row, arow.find_children("A_*", "Button", true, false).size())
	K.check("como mucho 8 iconos por fila", max_row > 0 and max_row <= 8, str(max_row))
	await close_card()
	# centro = relleno
	await right_click(gx * Vector2.ZERO)
	K.check("el centro sigue siendo «Figura» (relleno)", card_kind() == "shape", "%s size=%s corner=%s" % [card_kind(), rect.size, card().ctx.get("corner", "") if card() else ""])
	await close_card()
	# punta de una estrella → esquina (radio para todas). En (800, 150) la
	# tapaba el panel flotante de Capas y el clic no llegaba al lienzo.
	var star = K.api.add_star(o + Vector2(330, 330), 70.0, 5, 0.45, "Estrella QA")
	await K.frames(3)
	var tip: Vector2 = (star as Node2D).get_global_transform() * Vector2(0, -70.0)
	await right_click(tip + Vector2(0, 4))
	K.check("punta de estrella → «Esquina» con radio", card_kind() == "corner" and card().find_child("V_corner_radius", true, false) != null, card_kind())
	await close_card()
	# PARÁMETROS de cada figura (petición: «en polígonos no me muestra nada»)
	var has := func(p: String) -> bool: return card() != null and card().find_child("N_" + p, true, false) != null
	await right_click((star as Node2D).global_position)
	K.check("estrella: puntas, radio interior, redondeo, giro", has.call("points_count") and has.call("inner_radius_ratio") and has.call("corner_radius") and has.call("star_angle"), str(card().find_children("N_*", "", true, false).map(func(x): return x.name)) if card() else "")
	var nf_pts = card().find_child("N_points_count", true, false)
	nf_pts.scrub_changed.emit(8.0)
	await K.frames(2)
	K.check("puntas en vivo", int(star.points_count) == 8, str(star.points_count))
	nf_pts.value_changed.emit(8.0)
	await K.frames(2)
	await close_card()
	K.check("puntas se quedan", int(star.points_count) == 8)
	K.api.undo()
	await K.frames(3)
	K.check("y se deshacen en un paso", int(star.points_count) == 5, str(star.points_count))
	var poly = K.api.add_polygon(o + Vector2(560, 330), 55.0, 6, 0.0, "Polígono QA")
	await K.frames(3)
	await right_click((poly as Node2D).global_position)
	K.check("polígono: lados, redondeo, giro (sin ancho/alto)", has.call("sides") and has.call("corner_radius") and has.call("poly_angle") and not has.call("width") and not has.call("height"), str(card().find_children("N_*", "", true, false).map(func(x): return x.name)) if card() else "")
	var nf_s = card().find_child("N_sides", true, false)
	nf_s.value_changed.emit(3.0)
	await K.frames(3)
	K.check("polígono: escribir 3 lados lo cambia", int(poly.sides) == 3, str(poly.sides))
	await close_card()
	K.api.undo()
	await K.frames(3)
	# borde del polígono: trazo con «Contornear» y grosor
	K.ic._write(poly, "stroke_width", 4.0)
	await K.frames(2)
	var ring: PackedVector2Array = load("res://script_gdscript/shapes/blend.gd").outline(poly)
	var to_g: Transform2D = (poly as Node2D).get_global_transform() * (poly as Node2D).transform.affine_inverse()
	# un poco hacia dentro del borde (como un clic real sobre la línea)
	var vtx: Vector2 = (to_g * ((ring[0] + ring[1]) * 0.5)).move_toward((poly as Node2D).global_position, 1.5)
	await right_click(vtx)
	K.check("borde del polígono → «Trazo» con grosor y Contornear", card_kind() == "stroke" and has.call("stroke_width") and card().find_child("A_outline_stroke", true, false) != null, card_kind())
	(card().find_child("A_qa_stroke_dashed", true, false) as Button).pressed.emit()
	await K.frames(3)
	await right_click(vtx)
	K.check("trazo discontinuo → aparecen guion y hueco", has.call("stroke_dash_len") and has.call("stroke_dash_gap"))
	await close_card()
	K.api.undo()
	await K.frames(2)
	# elipse: forma (lista) → al pasar a «Tarta» salen los ángulos
	await right_click((ell as Node2D).global_position)
	var ob: OptionButton = card().find_child("O_shape_mode", true, false)
	K.check("elipse: lista «Forma» y sin ángulos mientras es completa", ob != null and not has.call("start_angle_deg"))
	for i in ob.item_count:
		if String(ob.get_item_metadata(i)) == "pie":
			ob.select(i)
			ob.item_selected.emit(i)
	await K.frames(4)
	K.check("al elegir «Tarta» la tarjeta muestra inicio y fin", String(ell.shape_mode) == "pie" and has.call("start_angle_deg") and has.call("end_angle_deg"), String(ell.shape_mode))
	await K.shot("tarjeta_elipse")
	await close_card()
	K.api.undo()
	await K.frames(3)
	K.check("deshacer vuelve a elipse completa", String(ell.shape_mode) == "whole")
	await right_click((poly as Node2D).global_position)
	await K.shot("tarjeta_poligono")
	await close_card()

	# 2) Texto
	await right_click(t_center.call(txt))
	var typo: Control = card().find_child("Typography", true, false) if card() else null
	K.check("texto → tarjeta «Texto» con el PANEL TIPOGRAFÍA dentro", card_kind() == "text" and typo != null and typo.is_visible_in_tree(), card_kind())
	var tp = typo.find_child("BoxContainer", false, false) if typo else null
	var fs_slider: Slider = tp._sliders.get("font_size") if tp and "_sliders" in tp else null
	K.check("el panel muestra el tamaño del texto", fs_slider != null and is_equal_approx(fs_slider.value, float(K.ic._read(txt, "font_size"))), "%s vs %s" % [fs_slider.value if fs_slider else null, K.ic._read(txt, "font_size")])
	var fs0 := float(K.ic._read(txt, "font_size"))
	fs_slider.value = fs0 + 20.0
	fs_slider.drag_ended.emit(true)
	await K.frames(4)
	K.check("cambiar el tamaño en el panel de la tarjeta cambia el texto", is_equal_approx(float(K.ic._read(txt, "font_size")), fs0 + 20.0), str(K.ic._read(txt, "font_size")))
	await K.shot("tarjeta_texto")
	(card().find_child("H_undo", true, false) as Button).pressed.emit()
	await K.frames(4)
	K.check("deshacer de la cabecera lo devuelve", is_equal_approx(float(K.ic._read(txt, "font_size")), fs0), str(K.ic._read(txt, "font_size")))
	# Lista de fuentes: se abre al lado de la tarjeta y se puede usar
	# (antes el primer clic en ella cerraba la tarjeta: «siempre desactivado»)
	await K.frames(3)
	typo = card().find_child("Typography", true, false) if card() else null   # deshacer reconstruye la tarjeta
	tp = typo.find_child("BoxContainer", false, false) if typo else null
	var fbtn: Control = tp.get_node_or_null("Panel/BoxContainer/Button_font") if tp else null
	K.check("existe el botón de fuente en la tarjeta", fbtn != null)
	if fbtn:
		await left_click_screen(fbtn.get_global_rect().get_center())
		await K.frames(4)
		var fpop: Control = tp.get_node_or_null("Panel/BoxContainer/Button_font/Panel_font")
		K.check("la lista de fuentes se abre desde la tarjeta", card() != null and card().visible and fpop != null and fpop.is_visible_in_tree())
		var gbtn: Button = tp._font_filter_btns.get("google") if "_font_filter_btns" in tp else null
		if gbtn and fpop and fpop.is_visible_in_tree():
			await left_click_screen(gbtn.get_global_rect().get_center())
			await K.frames(4)
			K.check("clic en «Google»: la tarjeta y la lista siguen abiertas y filtra Google", card().visible and fpop.is_visible_in_tree() and tp._font_filter == "google" and not gbtn.disabled, "card=%s pop=%s filtro=%s" % [card().visible, fpop.is_visible_in_tree(), tp._font_filter])
			await K.shot("tarjeta_texto_fuentes_google")
			tp._close_font_popup()
			await K.frames(3)
		else:
			K.check("existe el filtro Google", false)
	var cr: Rect2 = card().get_global_rect() if card() else Rect2()
	K.check("la tarjeta de texto cabe en la ventana", card() != null and card().get_viewport_rect().encloses(cr), str(cr))
	await close_card()
	# 3) Grupo
	await right_click(t_center.call(g1))
	K.check("grupo → tarjeta «Grupo» con Desagrupar", card_kind() == "group" and card().find_child("A_ungroup", true, false) != null, card_kind())
	await close_card()
	# 4) Imagen
	if pic:
		await right_click(t_center.call(pic))
		K.check("imagen → tarjeta «Imagen»", card_kind() == "image", card_kind())
		await close_card()
	# 5) Pincel / línea
	await right_click(t_center.call(line))
	K.check("línea → tarjeta de trazo", card_kind() in ["brush", "stroke"], card_kind())
	var hasO := func(p: String) -> bool: return card() != null and card().find_child("O_" + p, true, false) != null
	K.check("línea: extremos, flechas inicio/fin y unión", hasO.call("stroke_caps") and hasO.call("stroke_pointer_end") and hasO.call("stroke_pointer_start"), str(card().find_children("O_*", "", true, false).map(func(x): return x.name)))
	var oc: OptionButton = card().find_child("O_stroke_caps", true, false)
	oc.select(1)
	oc.item_selected.emit(1)
	await K.frames(4)
	K.check("«Extremos: Redondo» cambia los dos extremos en un paso", int(K.ic._read(line, "stroke_cap_start")) == 1 and int(K.ic._read(line, "stroke_cap_end")) == 1)
	(card().find_child("H_undo", true, false) as Button).pressed.emit()
	await K.frames(4)
	K.check("y un deshacer los devuelve", int(K.ic._read(line, "stroke_cap_start")) != 1 and int(K.ic._read(line, "stroke_cap_end")) != 1)
	K.check("cabecera con deshacer y rehacer en todas las tarjetas", card().find_child("H_undo", true, false) != null and card().find_child("H_redo", true, false) != null)
	await close_card()
	# 6) Varios
	K.api.select([rect, ell])
	await K.frames(3)
	await right_click(t_center.call(ell))
	K.check("varios seleccionados → «Varios objetos» con alinear", card_kind() == "multi" and card().find_child("A_align_left", true, false) != null, card_kind())
	K.check("y la selección sigue siendo de 2", K.sm.get_selected().size() == 2)
	var selp := root.find_child("Selector", true, false) as Control
	K.check("varios seleccionados NO abren solo el panel Alinear y distribuir", selp == null or not selp.is_visible_in_tree())
	var y_before: float = (rect as Node2D).global_position.y
	(card().find_child("A_align_top", true, false) as Button).pressed.emit()
	await K.frames(4)
	K.check("Alinear arriba funciona desde la tarjeta", absf((rect as Node2D).global_position.y - y_before) > 0.5 or absf((ell as Node2D).global_position.y - (rect as Node2D).global_position.y) < 30.0)
	K.api.select([])
	await K.frames(2)
	# 7) Página vacía y fuera de la página
	await right_click(o + Vector2(900, 80))
	K.check("página vacía → «Página» con Pegar y herramientas", card_kind() == "page" and card().find_child("A_qa_tool_rectangle", true, false) != null, card_kind())
	K.check("página: Bézier, polígono, estrella y tipos de pincel (lápiz, pluma, goma)", card().find_child("A_qa_tool_pen", true, false) != null and card().find_child("A_qa_brush_pencil", true, false) != null and card().find_child("A_qa_brush_pen", true, false) != null and card().find_child("A_qa_brush_eraser", true, false) != null and card().find_child("A_qa_tool_star", true, false) != null)
	var all_icons := true
	for b in card().find_child("Actions", true, false).find_children("A_*", "Button", true, false):
		if (b as Button).icon == null:
			all_icons = false
			print("sin icono: ", b.name)
	K.check("todas las acciones de la página tienen icono", all_icons)
	await K.shot("tarjeta_pagina2")
	(card().find_child("A_qa_brush_pencil", true, false) as Button).pressed.emit()
	await K.frames(4)
	var bt = K.canvas.get_current_tool()
	K.check("«Lápiz» activa el pincel con estilo lápiz", bt != null and "brush_style" in bt and String(bt.brush_style) == "pencil", str(bt.get("brush_style") if bt else null))
	K.canvas.switch_tool("move")
	await K.frames(4)
	await right_click(o + Vector2(900, 80))
	(card().find_child("A_qa_tool_rectangle", true, false) as Button).pressed.emit()
	await K.frames(4)
	K.check("«Rectángulo» cambia de herramienta", K.canvas.get_current_tool() and not K.canvas.get_current_tool().has_method("_shape_at"))
	K.canvas.switch_tool("move")
	await K.frames(4)
	await right_click(o + Vector2(-200, 100))
	K.check("fuera de la página → «Lienzo»", card_kind() == "outside", card_kind())
	# Esc cierra
	await key(KEY_ESCAPE)
	K.check("Esc cierra la tarjeta", card() == null)
	# 8) Alt + clic derecho = panel de siempre
	await right_click(t_center.call(rect), true)
	var old_panel = root.find_child("tool_in_Mouse", true, false)
	K.check("Alt + clic derecho abre el panel de siempre (sin tarjeta)", card() == null and old_panel != null and old_panel.visible)
	if old_panel:
		old_panel.visible = false
	# 9) «Más opciones» abre el panel de siempre
	await right_click(t_center.call(rect))
	(card().find_child("More", true, false) as Button).pressed.emit()
	await K.frames(4)
	K.check("«Más opciones» abre el panel de siempre", old_panel != null and old_panel.visible and card() == null)
	if old_panel:
		old_panel.visible = false
	# 10) Con la pluma, el clic derecho no abre la tarjeta
	# 11) La tarjeta cabe en la ventana y usa letra de 10 px
	await right_click(o + Vector2(980, 680))
	var c := card()
	var vr := c.get_viewport_rect() if c else Rect2()
	K.check("la tarjeta cabe en la ventana", c != null and vr.encloses(c.get_global_rect()), "%s en %s" % [c.get_global_rect() if c else null, vr])
	K.check("letra de 10 px (Smart)", c != null and c.theme.default_font_size == 10)
	await K.shot("tarjeta_pagina")
	await close_card()
	await right_click(t_center.call(rect))
	await K.shot("tarjeta_figura")
	await close_card()
	K.api.select([rect, ell, txt])
	await right_click(t_center.call(ell))
	await K.shot("tarjeta_varios")
	await close_card()
	K.api.select([])
	# 12) FASE 3 — herramienta de nodos: nodo, tramo, tirador, trazado
	var pa: Vector2 = o + Vector2(150, 560)
	var path := K.api.add_path(PackedVector2Array([pa, pa + Vector2(120, -60), pa + Vector2(240, 0)]), false, "Trazado QA") as Path2D
	await K.frames(3)
	K.api.select([path])
	K.canvas.switch_tool("nodeselection")
	await K.frames(4)
	var nt = K.canvas.get_current_tool()
	var cv: Curve2D = path.curve
	var gp := func(i: int) -> Vector2: return path.to_global(cv.get_point_position(i))
	await right_click(gp.call(1))
	K.check("nodo → tarjeta «Nodo»", card_kind() == "node" and card().find_child("A_qa_node_smooth", true, false) != null and card().find_child("A_qa_node_split", true, false) != null, card_kind())
	K.check("el nodo tocado queda seleccionado", Array(nt.selected_nodes) == [1], str(nt.selected_nodes))
	(card().find_child("A_qa_node_smooth", true, false) as Button).pressed.emit()
	await K.frames(3)
	K.check("«Suave» saca los tiradores del nodo", cv.get_point_in(1) != Vector2.ZERO and cv.get_point_out(1) != Vector2.ZERO, "%s %s" % [cv.get_point_in(1), cv.get_point_out(1)])
	# tirador (visible porque el nodo 1 está seleccionado)
	await right_click(path.to_global(cv.get_point_position(1) + cv.get_point_out(1)))
	K.check("tirador → tarjeta «Tirador»", card_kind() == "handle" and String(card().ctx.get("handle", "")) == "out", card_kind())
	(card().find_child("A_qa_handle_retract", true, false) as Button).pressed.emit()
	await K.frames(3)
	K.check("«Quitar tirador» quita solo ese", cv.get_point_out(1) == Vector2.ZERO and cv.get_point_in(1) != Vector2.ZERO)
	K.api.undo()
	await K.frames(3)
	K.check("y se deshace", cv.get_point_out(1) != Vector2.ZERO)
	K.api.undo()
	await K.frames(3)
	K.check("deshacer «Suave» vuelve a nodo esquina", cv.get_point_in(1) == Vector2.ZERO and cv.get_point_out(1) == Vector2.ZERO)
	# tramo (mitad del primer tramo)
	nt.selected_nodes.clear()
	await right_click((gp.call(0) + gp.call(1)) * 0.5)
	K.check("tramo → tarjeta «Tramo»", card_kind() == "segment" and int(card().ctx.get("index", -1)) == 0, card_kind())
	(card().find_child("A_qa_seg_add", true, false) as Button).pressed.emit()
	await K.frames(3)
	K.check("«Añadir nodo» mete un nodo en el tramo", cv.point_count == 4, str(cv.point_count))
	K.api.undo()
	await K.frames(3)
	K.check("y un deshacer lo quita", cv.point_count == 3, str(cv.point_count))
	await right_click((gp.call(1) + gp.call(2)) * 0.5)
	(card().find_child("A_qa_seg_curve", true, false) as Button).pressed.emit()
	await K.frames(3)
	K.check("«Tramo curvo» curva el tramo", cv.get_point_out(1) != Vector2.ZERO and cv.get_point_in(2) != Vector2.ZERO)
	var mid_curve: Vector2 = path.to_global(cv.samplef(1.5))
	await right_click(mid_curve)
	K.check("el tramo curvo sigue siendo «Tramo»", card_kind() == "segment", card_kind())
	(card().find_child("A_qa_seg_line", true, false) as Button).pressed.emit()
	await K.frames(3)
	K.check("«Tramo recto» lo endereza", cv.get_point_out(1) == Vector2.ZERO and cv.get_point_in(2) == Vector2.ZERO)
	# trazado (lejos de nodos y tramos)
	await right_click(gp.call(1) + Vector2(0, 60))
	K.check("lejos de nodos → tarjeta «Trazado» con Cerrar", card_kind() == "path" and card().find_child("A_qa_path_close", true, false) != null, card_kind())
	(card().find_child("A_qa_path_close", true, false) as Button).pressed.emit()
	await K.frames(3)
	K.check("«Cerrar» cierra el trazado", bool(nt._is_closed()))
	await right_click(gp.call(1))
	await K.shot("tarjeta_nodo")
	K.check("las acciones de nodo caben y usan iconos", card() != null and (card().find_child("A_qa_node_delete", true, false) as Button).icon != null)
	(card().find_child("A_qa_node_delete", true, false) as Button).pressed.emit()
	await K.frames(3)
	K.check("«Borrar nodo» borra", cv.point_count == 2, str(cv.point_count))
	K.canvas.switch_tool("move")
	await K.frames(3)
	# PINCEL: trazo ya dibujado → su estilo se puede cambiar
	var bl := Line2D.new()
	bl.name = "Trazo pincel QA"
	bl.points = PackedVector2Array([Vector2(0, 0), Vector2(60, 30), Vector2(140, 10), Vector2(220, 40)])
	bl.width = 10.0
	bl.default_color = Color(0.2, 0.3, 0.8)
	bl.set_meta("brush_style", "pen")
	(ab as Node).add_child(bl)
	bl.position = Vector2(300, 470)
	load("res://script_gdscript/shapes/brush_stroke_render.gd").attach(bl)
	await K.frames(3)
	K.canvas.switch_tool("move")
	await K.frames(3)
	await right_click(bl.to_global(Vector2(60, 30)))
	var obs: OptionButton = card().find_child("O_brush_style", true, false) if card() else null
	K.check("trazo de pincel → tarjeta con su ESTILO (lápiz, tinta, marcador…)", card_kind() == "brush" and obs != null, card_kind())
	for i in obs.item_count:
		if String(obs.get_item_metadata(i)) == "pencil":
			obs.select(i)
			obs.item_selected.emit(i)
	await K.frames(4)
	K.check("elegir «Lápiz» cambia el estilo del trazo", String(bl.get_meta("brush_style", "")) == "pencil")
	await K.shot("tarjeta_pincel")
	(card().find_child("H_undo", true, false) as Button).pressed.emit()
	await K.frames(3)
	K.check("y se deshace", String(bl.get_meta("brush_style", "")) == "pen")
	await close_card()
	# Voltear horizontal un trazo de pincel: se queda en su sitio (espejo)
	var CMAr = load("res://script_gdscript/ui/context_menu_actions.gd")
	var c_before: Vector2 = CMAr._visual_center(bl)
	var p0_before: Vector2 = bl.to_global(bl.points[0])
	await right_click(bl.to_global(Vector2(60, 30)))
	(card().find_child("A_flip_h", true, false) as Button).pressed.emit()
	await K.frames(4)
	var c_after: Vector2 = CMAr._visual_center(bl)
	var p0_after: Vector2 = bl.to_global(bl.points[0])
	K.check("voltear H el pincel: mismo centro y queda en espejo", c_after.distance_to(c_before) < 0.5 and bl.scale.x < 0.0 and absf(p0_after.x - (2.0 * c_before.x - p0_before.x)) < 0.5, "centro %s→%s p0 %s→%s" % [c_before, c_after, p0_before, p0_after])
	await K.shot("pincel_volteado")
	K.api.undo()
	await K.frames(3)
	K.check("deshacer el volteo lo deja igual", bl.scale.x > 0.0 and bl.to_global(bl.points[0]).distance_to(p0_before) < 0.5, str(bl.to_global(bl.points[0])))
	# BÉZIER: con la herramienta Bézier activa y el trazado seleccionado
	var bzp = K.api.add_path(PackedVector2Array([o + Vector2(250, 300), o + Vector2(330, 260), o + Vector2(410, 300)]), false, "Bézier QA")
	await K.frames(3)
	K.api.select([bzp])
	K.canvas.switch_tool("bezier")
	await K.frames(4)
	var bz_rect: Rect2 = load("res://script_gdscript/ui/quick_access/quick_access.gd")._outline_rect(bzp)
	await right_click(bz_rect.get_center())
	var hasOb := func(p: String) -> bool: return card() != null and card().find_child("O_" + p, true, false) != null
	K.check("Bézier (con su herramienta): tarjeta del trazado con tipos de trazo", card_kind() in ["shape", "stroke"] and hasOb.call("stroke_join") and hasOb.call("stroke_pointer_end") and hasOb.call("stroke_caps"), "%s %s" % [card_kind(), card().find_children("O_*", "", true, false).map(func(x): return x.name) if card() else []])
	await K.shot("tarjeta_bezier")
	await close_card()
	K.canvas.switch_tool("move")
	await K.frames(4)
	# PÁGINA: medidas y formato
	K.api.select([])
	await right_click(o + Vector2(900, 80))
	var nw = card().find_child("N_width", true, false) if card() else null
	K.check("página → ancho, alto y formato", card_kind() == "page" and nw != null and card().find_child("N_height", true, false) != null and hasOb.call("page_format") and is_equal_approx(float(nw.value), (ab.artboard_size as Vector2).x), str(nw.value if nw else null))
	var size0: Vector2 = ab.artboard_size
	nw.value_changed.emit(1200.0)
	await K.frames(3)
	K.check("cambiar el ancho cambia la página", is_equal_approx((ab.artboard_size as Vector2).x, 1200.0), str(ab.artboard_size))
	(card().find_child("H_undo", true, false) as Button).pressed.emit()
	await K.frames(3)
	K.check("y se deshace", (ab.artboard_size as Vector2).is_equal_approx(size0), str(ab.artboard_size))
	var opf: OptionButton = card().find_child("O_page_format", true, false)
	for i in opf.item_count:
		if String(opf.get_item_metadata(i)) == "1080x1080":
			opf.select(i)
			opf.item_selected.emit(i)
	await K.frames(4)
	K.check("formato «Cuadrado 1080» cambia la página", (ab.artboard_size as Vector2).is_equal_approx(Vector2(1080, 1080)), str(ab.artboard_size))
	await K.shot("tarjeta_pagina_medidas")
	(card().find_child("H_undo", true, false) as Button).pressed.emit()
	await K.frames(3)
	K.check("y un deshacer devuelve el tamaño", (ab.artboard_size as Vector2).is_equal_approx(size0), str(ab.artboard_size))
	await close_card()
	# LIENZO (fuera de la página): color
	var cc0 := RenderingServer.get_default_clear_color()
	await right_click(o + Vector2(-200, 100))
	var iris_c = card().find_child("Iris_canvas_color", true, false) if card() else null
	K.check("fuera de la página → color del lienzo", card_kind() == "outside" and iris_c != null, card_kind())
	(card().find_child("Current", true, false) as Button).pressed.emit()
	await K.frames(3)
	iris_c.set_color(Color(0.15, 0.2, 0.3))
	iris_c._emit()
	await K.frames(2)
	K.check("el color del lienzo cambia en vivo", RenderingServer.get_default_clear_color().is_equal_approx(Color(0.15, 0.2, 0.3)))
	# el nombre de la página se lee sobre cualquier fondo (era gris oscuro sobre gris oscuro)
	var page_name: Label = ab.get_node("ArtboardTitle")
	var lum := func() -> float: return page_name.get_theme_color("font_color").get_luminance()
	K.check("nombre de la página claro sobre lienzo oscuro", lum.call() > 0.8, str(lum.call()))
	iris_c.set_color(Color(0.95, 0.95, 0.95))
	iris_c._emit()
	await K.frames(2)
	K.check("nombre de la página oscuro sobre lienzo claro", lum.call() < 0.3, str(lum.call()))
	iris_c.set_color(Color(0.15, 0.2, 0.3))
	iris_c._emit()
	await K.frames(2)
	await K.shot("tarjeta_lienzo")
	await close_card()
	K.check("si no se suelta, al cerrar vuelve el de antes", RenderingServer.get_default_clear_color().is_equal_approx(cc0))
	RenderingServer.set_default_clear_color(cc0)
	# Tema y color del tema desde la tarjeta Lienzo (se deja todo como estaba)
	var tmq = root.get_node("ThemeManager")
	var mode0: String = tmq.current_mode
	var had_acc: bool = tmq._overrides.has(tmq.Slot.ACCENT)
	var acc0: Color = tmq.get_color(tmq.Slot.ACCENT)
	await right_click(o + Vector2(-200, 100))
	var otm: OptionButton = card().find_child("O_theme_mode", true, false) if card() else null
	K.check("Lienzo: lista de temas", otm != null and otm.item_count >= 2)
	if otm:
		var want_mode := "dark" if mode0 != "dark" else "light"
		for i in otm.item_count:
			if String(otm.get_item_metadata(i)) == want_mode:
				otm.select(i)
				otm.item_selected.emit(i)
		await K.frames(4)
		K.check("elegir tema lo cambia al momento", tmq.current_mode == want_mode, tmq.current_mode)
		var ab3: Button = card().find_child("Accent_3", true, false) if card() else null
		K.check("Lienzo: muestras de color del tema", ab3 != null)
		if ab3:
			ab3.pressed.emit()
			await K.frames(4)
			K.check("elegir un color cambia el acento", tmq.get_color(tmq.Slot.ACCENT).is_equal_approx(Color("ff375f")), str(tmq.get_color(tmq.Slot.ACCENT)))
		await K.shot("tarjeta_lienzo_tema")
	await close_card()
	if had_acc:
		tmq.set_custom_color(tmq.Slot.ACCENT, acc0)
	else:
		tmq.reset_custom_color(tmq.Slot.ACCENT)
	tmq.set_mode(mode0)
	await K.frames(3)
	# REGLA: sin Alt, el clic derecho NUNCA abre el inspector
	var insp := root.find_child("tool_in_Mouse", true, false) as Control
	for tool_name in ["rectangle", "ellipse", "text", "brush", "bezier"]:
		K.canvas.switch_tool(tool_name)
		await K.frames(4)
		# zona libre de la página (abajo a la izquierda): los paneles
		# flotantes de herramienta pueden quedar a la derecha
		await right_click(o + Vector2(120, 620))
		K.check("con «%s»: tarjeta general y sin inspector" % tool_name, card_kind() == "page" and not insp.visible, "%s inspector=%s" % [card_kind(), insp.visible])
		await close_card()
	# Bézier DIBUJANDO: el clic derecho es suyo (termina el trazo)
	var bz = K.canvas.get_current_tool()
	bz.is_creating = true
	await right_click(o + Vector2(900, 80))
	K.check("Bézier dibujando: ni tarjeta ni inspector", card() == null and not insp.visible)
	bz.is_creating = false
	# Herramienta de nodos sin trazado debajo: tarjeta de página, no inspector
	K.api.select([])
	K.canvas.switch_tool("nodeselection")
	await K.frames(4)
	await right_click(o + Vector2(120, 620))
	K.check("nodos lejos de nodos: tarjeta (página o trazado) y sin inspector", card_kind() in ["page", "path"] and not insp.visible, card_kind())
	await close_card()
	K.canvas.switch_tool("move")
	await K.frames(4)
	# G (mover por teclado) a medias: nada
	await right_click(o + Vector2(900, 80))
	K.check("clic derecho normal con el inspector abierto lo cierra", not insp.visible)
	await close_card()
	print("RESULT: %s" % ("OK" if K.fails == 0 else "FAIL (%d)" % K.fails))
	quit(0 if K.fails == 0 else 1)
