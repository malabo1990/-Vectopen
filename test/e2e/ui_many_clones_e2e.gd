## Con RATÓN y TECLADO: 60 clones de un texto en curva con contorno, onda,
## máscara, fusión 3D de 61 pasos y glitch. Los que no se tocan comparten una
## imagen: tiene que verse IGUAL que el dibujo de verdad, y elegir, mover,
## duplicar, editar, deshacer y mover todos tiene que ir fluido. (2026-12-23)
extends "res://test/e2e/ui_mask_filter_e2e.gd"
const N := 60
var os: Node
var cs: Array = []
var ab1: Node2D
func pesado() -> Node2D:
	var c = K.api.add_ellipse(Vector2(200, 200), Vector2(100, 100)); var t = K.api.add_text(Vector2(100, 60), "Título Corporativo", 34, Color.WHITE); await K.frames(3)
	ic._write(t, "font_weight", 900); ic._write(t, "stroke_width", 6.0); ic._write(t, "stroke_color", Color.BLACK); await K.frames(3)
	K.api.text_on_path(t, c, {}); await K.frames(5)
	for x in ab1.get_children(): if OB.is_linked(x): l = x
	ic._write(l, "effects", [{"type":"Wave","amplitude":5.0,"length":56.0,"vertical":false,"enabled":true}])
	var r = K.api.add_rect(ab1.to_local(caja(l).get_center()), Vector2(60, 100)); ic._write(r, "fill_color", Color.RED); await K.frames(3)
	r.reparent(l, true); load("res://script_gdscript/shapes/mask_mode.gd").apply(l, "fill"); await K.frames(3)
	var o: Node2D = load("res://script_gdscript/shapes/blend.gd").make_transform(l, {"steps": 61, "offset_x": -22.0, "offset_y": 16.5, "end_scale": 108.0}); await K.frames(6)
	K.api.add_filter(o, "glitch"); await K.frames(4)
	return o
## Arrastrar sin mover el puntero del sistema: su propio aviso llega sin botón
## pulsado y cortaba el gesto sobre el cuerpo del objeto.
func raton(p: Vector2, tipo: int, boton := MOUSE_BUTTON_LEFT, held := false, shift := false) -> void:
	if tipo == 0 and held:
		var e := InputEventMouseMotion.new(); e.position = p; e.global_position = p; e.relative = p - _ult; e.screen_relative = p - _ult; e.button_mask = 1; e.shift_pressed = shift
		_ult = p; send(e); await K.frames(2); return
	await super.raton(p, tipo, boton, held, shift)
func cara(o: Node) -> Line2D:
	for x in o.get_children(): if x is Line2D and OB.is_linked(x): return x
	return null
func foto() -> Image:
	await K.frames(4); RenderingServer.force_draw(false); await K.frames(2); RenderingServer.force_draw(false)
	return root.get_texture().get_image()
func quietos() -> int:
	return cs.filter(func(c): return is_instance_valid(c) and os.is_cached(c)).size()
func espera(n: int) -> bool:
	for i in 200:
		if quietos() >= n: return true
		await K.frames(3)
	return false
## Un punto sobre las letras de `o`, en pantalla.
func en_letras(o: Node) -> Vector2:
	var f := cara(o); var ps: Array = OB.letter_polys(f); ps.sort_custom(func(a, b): return a.size() > b.size())
	for p in ps:
		var tr := Geometry2D.triangulate_polygon(p)
		for i in range(0, tr.size(), 3):
			var c: Vector2 = (p[tr[i]] + p[tr[i + 1]] + p[tr[i + 2]]) / 3.0
			if absf((p[tr[i + 1]] - p[tr[i]]).cross(p[tr[i + 2]] - p[tr[i]])) > 6.0: return scr(f.get_global_transform() * c)
	return scr(caja(f).get_center())
func distintos(a: Image, b: Image, zona: Rect2i) -> float:
	var n := 0; var t := 0
	for y in range(zona.position.y, zona.end.y, 2):
		for x in range(zona.position.x, zona.end.x, 2):
			var p := a.get_pixel(x, y); var q := b.get_pixel(x, y); t += 1
			if absf(p.r - q.r) + absf(p.g - q.g) + absf(p.b - q.b) > 0.45: n += 1
	return 100.0 * n / maxi(t, 1)
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://uiclon")
	if not await K.boot(VISTA): quit(1); return
	ic = root.get_node("InspectorCore"); sm = root.get_node("SelectionManager"); OB = load("res://script_gdscript/shapes/object_brush.gd"); TPH = load("res://script_gdscript/tools/move/text_path_handles.gd")
	var BH = load("res://script_gdscript/tools/move/blend_handles.gd"); var BL = load("res://script_gdscript/shapes/blend.gd")
	os = root.find_child("ObjectSnapshots", true, false)
	var pm := root.get_node("PerformanceManager"); pm.set_process(false); pm.set_physics_process(false)   # sin bajar a 1 fps en reposo
	for t in pm.find_children("*", "Timer", true, false): t.stop()
	Engine.max_fps = 0; OS.low_processor_usage_mode = false
	ab1 = await K.artboard(Vector2(3600, 1900), "C"); await K.look_at(ab1, 0.8); K.canvas.switch_tool("move"); await K.frames(8)
	var o := await pesado(); cs = [o]
	for i in range(1, N): cs.append(K.api.duplicate(o, Vector2((i % 12) * 290, (i / 12) * 340)))
	K.api.select([]); ck("los 60 pasan a imagen", await espera(N), quietos()); ck("todos comparten la misma imagen", os.image_count() <= 2, os.image_count())
	# misma vista, con imagen y de verdad
	var zona := Rect2i(520, 130, 620, 620); var con := await foto(); con.save_png("user://uiclon/con_imagen.png")
	os.enabled = false; os.clear_all(); await K.frames(40); var sin := await foto(); sin.save_png("user://uiclon/de_verdad.png")
	var df := distintos(con, sin, zona); ck("se ve igual que el dibujo de verdad", df < 6.0, "%.2f %%" % df)
	os.enabled = true; await espera(N)
	# elegir y mover uno con el ratón
	var a: Node2D = cs[17]; var p := en_letras(a); await raton(p, 0); await raton(p, 1); await raton(p, 2); await K.frames(12)
	ck("un clic elige ese clon", sm.get_selected().size() == 1 and (sm.get_selected()[0] == a or a.is_ancestor_of(sm.get_selected()[0])), sm.get_selected())
	K.api.select([a]); await K.frames(14); ck("el elegido se dibuja de verdad; los demás, imagen", not os.is_cached(a) and quietos() == N - 1, quietos())
	var pos0: Array = cs.map(func(c): return c.position); var forma: Vector2 = caja(cara(cs[20])).size
	p = en_letras(a); var peor := 0.0; await create_timer(0.7).timeout   # que no cuente como doble clic
	await raton(p, 0); await raton(p, 1)
	for i in 12:
		var t := Time.get_ticks_usec(); await raton(p + Vector2(4, 5) * (i + 1), 0, MOUSE_BUTTON_LEFT, true); peor = maxf(peor, (Time.get_ticks_usec() - t) / 2000.0)
	await raton(p + Vector2(48, 60), 2); await K.frames(6)
	ck("arrastrar lo mueve", (a.position - pos0[17]).length() > 30, a.position - pos0[17])
	var otros := 0
	for i in N: if i != 17 and cs[i].position != pos0[i]: otros += 1
	ck("los demás no se mueven ni se deforman", otros == 0 and caja(cara(cs[20])).size.distance_to(forma) < 0.5, [otros, caja(cara(cs[20])).size, forma])
	ck("moverlo es fluido", peor < 40.0, "%.1f ms por fotograma, el peor" % peor); await K.shot("1_movido")
	root.gui_release_focus(); await tecla(KEY_Z, true); await K.frames(8); ck("Ctrl+Z lo devuelve", a.position.distance_to(pos0[17]) < 0.6, a.position - pos0[17])
	# tiradores del volumen, sobre las letras
	K.api.select([a]); await K.frames(8); var z: float = K.canvas.get_viewport().get_canvas_transform().get_scale().x
	var lay: Dictionary = BH.layout(a, z); var cj := caja(cara(a))
	ck("el tirador del volumen sale de las letras", cj.grow(4).has_point(lay["a"]), [lay["a"], cj])
	var ox: float = BL.params(a)["offset_x"]; var m := scr(lay["b"]); await arrastra(m, m + Vector2(-40, 0)); await K.frames(8)
	ck("arrastrarlo cambia el volumen", absf(float(BL.params(a)["offset_x"]) - ox) > 10.0 and is_equal_approx(float(BL.params(cs[20])["offset_x"]), ox), [ox, BL.params(a)["offset_x"]]); await K.shot("2_volumen")
	# soltado: su imagen es otra; deshacer con todo suelto la devuelve
	K.api.select([]); await K.frames(20); await espera(N); ck("suelto, tiene su propia imagen", quietos() == N and os.image_count() == 3, [quietos(), os.image_count()])
	root.gui_release_focus(); await tecla(KEY_Z, true); await K.frames(50); await espera(N); ck("deshacer lo vuelve igual a los demás", is_equal_approx(float(BL.params(a)["offset_x"]), ox) and os.image_count() == 2, [BL.params(a)["offset_x"], os.image_count()])
	# duplicar con el teclado
	K.api.select([a]); await K.frames(8); var hijos := ab1.get_child_count(); root.gui_release_focus(); await tecla(KEY_D, true); await K.frames(12)
	ck("Ctrl+D duplica", ab1.get_child_count() > hijos, [hijos, ab1.get_child_count()])
	var nuevo = sm.get_selected()[0] if not sm.get_selected().is_empty() else null
	ck("el clon nace visible y con sus letras", nuevo != null and nuevo != a and cara(nuevo) != null and caja(cara(nuevo)).size.distance_to(forma) < 0.5, nuevo)
	await tecla(KEY_Z, true); await K.frames(8); ck("Ctrl+Z lo quita", ab1.get_child_count() <= hijos, ab1.get_child_count())
	# filtro desde el panel, a uno solo
	K.api.select([a]); await K.frames(10); var nf: int = (a.get_meta("filters", []) as Array).size()
	ck("filtro desde el panel", await filtro("grain") and (a.get_meta("filters", []) as Array).size() == nf + 1 and (cs[20].get_meta("filters", []) as Array).size() == nf, [nf, (a.get_meta("filters", []) as Array).size()]); await K.shot("3_filtro")
	root.gui_release_focus(); await tecla(KEY_Z, true); await K.frames(8); ck("Ctrl+Z quita el filtro", (a.get_meta("filters", []) as Array).size() == nf)
	# todos a la vez
	K.api.select(cs); await K.frames(16); pos0 = cs.map(func(c): return c.position); p = en_letras(cs[17]); peor = 0.0
	await raton(p, 0); await raton(p, 1)
	for i in 8:
		var t := Time.get_ticks_usec(); await raton(p + Vector2(5, 4) * (i + 1), 0, MOUSE_BUTTON_LEFT, true); peor = maxf(peor, (Time.get_ticks_usec() - t) / 2000.0)
	await raton(p + Vector2(40, 32), 2); await K.frames(10); var d0: Vector2 = cs[0].position - pos0[0]; var mal := 0
	for i in N: if (cs[i].position - pos0[i]).distance_to(d0) > 0.6: mal += 1
	ck("mover los 60 juntos", d0.length() > 20 and mal == 0, [d0, mal]); ck("moverlos es fluido", peor < 60.0, "%.1f ms por fotograma, el peor" % peor); await K.shot("4_todos")
	root.gui_release_focus(); await tecla(KEY_Z, true); await K.frames(10); ck("Ctrl+Z los devuelve", cs[40].position.distance_to(pos0[40]) < 0.6)
	print("RESULT: ", "OK" if K.fails == 0 else "FAIL %d" % K.fails); quit(1 if K.fails else 0)
