## Con RATÓN: tiradores de inicio (verde), final (rojo) y deslizar / girar (azul)
## del texto en curva y de los ángulos, en círculo, elipse, anillo, sector y arco:
## siguen al ratón, no saltan, cruzan la unión, se deshacen y se guardan. (2026-12-23)
extends "res://test/e2e/ui_text_curve_layers_e2e.gd"
var VISTA := "smart"
var SH; var ab: Node2D; var _u := Vector2.ZERO
func sigue(p: Vector2) -> void:   # sin mover el puntero del sistema: corta el arrastre
	var e := InputEventMouseMotion.new(); e.position = p; e.global_position = p; e.relative = p - _u; e.screen_relative = e.relative; e.button_mask = 1; _u = p; send(e); await K.frames(1)
func coge(p: Vector2) -> void: _u = scr(p); await raton(_u, 0); await raton(_u, 1)
func suelta() -> void: await raton(_u, 2); await K.frames(6)
func foto(n) -> Image:
	await create_timer(0.35).timeout; RenderingServer.force_draw(false); await K.frames(2); RenderingServer.force_draw(false); var im := root.get_texture().get_image(); im.save_png("user://uigira/%s.png" % n); return im
func zo() -> float: return K.canvas.get_viewport().get_canvas_transform().get_scale().x
func tira(l, key) -> Vector2: return TPH._handle_pos(TPH.layout(l)[key], key, zo())
func prm(l) -> Dictionary: return l.get_meta("brush_obj")["params"]
func grados(l, c, key) -> float: return rad_to_deg(((TPH.layout(l)[key]["p"] as Vector2) - c.global_position).angle())
func forma(p, m, s := Vector2(200, 200)) -> Node2D:
	var c = K.api.add_ellipse(p, s); c.shape_mode = m[0]; c.start_angle_deg = m[1]; c.end_angle_deg = m[2]; c.inner_radius_ratio = 0.6; return c
func rotulo(c) -> Line2D:
	var t = K.api.add_text(Vector2(10, 10), "Título Corporativo", 26, Color.WHITE); ic._write(t, "font_weight", 900); ic._write(t, "fill_color", Color(0.1, 0.2, 0.6)); await K.frames(2); var r = K.api.text_on_path(t, c); await K.frames(6); return r
func paso(a: float, b: float) -> float: return absf(wrapf(a - b, -180.0, 180.0))
func _run() -> void:
	var PANTALLA := "smart"; VISTA = PANTALLA
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://uigira")
	if not await K.boot(VISTA): quit(1); return
	ic = root.get_node("InspectorCore"); sm = root.get_node("SelectionManager"); OB = load("res://script_gdscript/shapes/object_brush.gd"); SH = load("res://script_gdscript/tools/move/shape_handles.gd"); TPH = load("res://script_gdscript/tools/move/text_path_handles.gd")
	ab = await K.artboard(Vector2(1300, 720), "G"); await K.look_at(ab, 0.8); K.canvas.switch_tool("move"); await K.frames(8)
	# 1) ángulos de la figura
	for m in [["pie", 0.0, 270.0], ["donut", 30.0, 240.0], ["arc", 0.0, 200.0]]:
		var c := forma(Vector2(300, 300), m, Vector2(300, 180)); c.rotation_degrees = 20.0; K.api.select([c]); await K.frames(6); var h = SH.new(); h.shape = c
		for key in ["arc_end", "arc_start", "arc_spin"]:
			var a0 := [c.start_angle_deg, c.end_angle_deg]; await coge(h.points()[key]); var peor := 0.0; var lejos := 0.0; var span0: float = rad_to_deg(c.arc_span(a0[0], a0[1])); var ant := span0
			var th := deg_to_rad(c.start_angle_deg + (span0 if key == "arc_end" else (span0 * 0.5 if key == "arc_spin" else 0.0))); var gira := 80.0 if key != "arc_end" else -80.0
			for i in 41:   # 80° y vuelta a pasarse: cruza al otro
				var t := th + deg_to_rad(gira * i / 20.0); await sigue(scr(c.to_global(c.eval_point(t, c.size * 0.5) * 0.84))); var sp: float = rad_to_deg(c.arc_span(c.start_angle_deg, c.end_angle_deg)); peor = maxf(peor, absf(sp - ant)); ant = sp
				if i <= 20: lejos = maxf(lejos, (h.points()[key] as Vector2).distance_to(c.to_global(c.eval_point(t, c.size * 0.5) * 0.84)))
			await suelta(); ck("%s %s: sigue al ratón sin saltos" % [m[0], key], peor < 10.0 and lejos < 8.0, [peor, lejos])
			ck("%s %s: cambia lo suyo" % [m[0], key], (absf(ant - span0) < 1.5) if key == "arc_spin" else ant < span0 - 40.0, [span0, ant])
			await tecla(KEY_Z, true); await K.frames(6); ck("%s %s: Ctrl+Z" % [m[0], key], a0 == [c.start_angle_deg, c.end_angle_deg], [a0, c.start_angle_deg, c.end_angle_deg])
		K.api.select([]); c.free(); await K.frames(3)
	# 2) texto en círculo y anillo
	for m in [["whole", 0.0, 360.0], ["donut", 0.0, 360.0]]:
		var c := forma(Vector2(300, 330), m, Vector2(360, 360)); var l := await rotulo(c); var lay: Dictionary = TPH.layout(l)
		ck("%s: la guía es el borde de fuera" % m[0], absf(lay["total"] - PI * 360) < 3.0 and lay["loop"], lay["total"]); K.api.select([l]); await K.frames(6)
		var im: Image = await foto(m[0]); for kv in [["start", Color(0.09, 0.64, 0.33)], ["end", Color(0.88, 0.18, 0.20)]]:
			var pp := Vector2i(scr(tira(l, kv[0]))); var n := 0
			for y in range(-9, 10):
				for x in range(-9, 10):
					var q := im.get_pixel(pp.x + x, pp.y + y); if absf(q.r - kv[1].r) + absf(q.g - kv[1].g) + absf(q.b - kv[1].b) < 0.15: n += 1
			ck("%s: %s con su color" % [m[0], kv[0]], n > 60, n)
		for key in ["start", "end", "mid"]:
			var p0 := prm(l).duplicate(); var h := tira(l, key); var v: Vector2 = h - c.global_position; await coge(h); var lejos := 0.0; var salto := 0.0; var ant := grados(l, c, key)
			for i in range(1, 91):
				await sigue(scr(c.global_position + v.rotated(deg_to_rad(i * 4.0)))); var g := grados(l, c, key); salto = maxf(salto, paso(g, ant)); ant = g
				if i > 12: lejos = maxf(lejos, paso(g, rad_to_deg(v.rotated(deg_to_rad(i * 4.0)).angle())))
			await suelta(); ck("%s %s: una vuelta entera, sin saltos" % [m[0], key], lejos < 12.0 and salto < 12.0, [lejos, salto])
			l.set_meta("brush_obj", l.get_meta("brush_obj").merged({"params": p0}, true)); await K.frames(4)
		# un tramo que cruza la unión: final hacia atrás y luego deslizar
		var e0 := tira(l, "end"); var ve: Vector2 = e0 - c.global_position; await coge(e0)
		for i in range(1, 41): await sigue(scr(c.global_position + ve.rotated(deg_to_rad(-i * 4.0))))
		await suelta(); var r0: Vector2 = TPH.layout(l)["range"]; ck("%s: el final hacia atrás acorta el tramo" % m[0], r0.y - r0.x < lay["total"] * 0.7, r0)
		var md := tira(l, "mid"); var vm: Vector2 = md - c.global_position; await coge(md)
		for i in range(1, 61): await sigue(scr(c.global_position + vm.rotated(deg_to_rad(i * 4.0))))
		await suelta(); var r1: Vector2 = TPH.layout(l)["range"]; ck("%s: deslizar cruza la unión y conserva el largo" % m[0], absf((r1.y - r1.x) - (r0.y - r0.x)) < 6.0 and r1.y > lay["total"], [r0, r1]); await foto(m[0] + "_cruza")
		await tecla(KEY_Z, true); await K.frames(6); var r2: Vector2 = TPH.layout(l)["range"]; ck("%s: Ctrl+Z" % m[0], r2.distance_to(r0) < 1.0, [r0, r2]); await tecla(KEY_Z, true, true); await K.frames(6); ck("%s: rehacer" % m[0], (TPH.layout(l)["range"] as Vector2).distance_to(r1) < 1.0)
		# girar la figura: el texto va con ella
		var g0 := grados(l, c, "start"); K.api.set_props(c, {"rotation": 50.0}); await K.frames(6); ck("%s: girar la figura gira el texto" % m[0], absf(paso(grados(l, c, "start"), g0) - absf(c.rotation_degrees)) < 1.0 and absf(c.rotation_degrees) > 1.0, [g0, grados(l, c, "start"), c.rotation_degrees])
		K.api.select([]); l.free(); c.free(); await K.frames(3)
	# 3) sector y arco: solo su curva
	for m in [["pie", 0.0, 270.0], ["arc", 20.0, 290.0], ["donut", 0.0, 270.0]]:
		var c := forma(Vector2(300, 330), m, Vector2(360, 360)); var l := await rotulo(c); var lay: Dictionary = TPH.layout(l)
		ck("%s abierto: del inicio al final del arco" % m[0], not lay["loop"] and absf(lay["total"] - PI * 270) < 3.0 and paso(grados(l, c, "start"), m[1]) < 1.0 and paso(grados(l, c, "end"), m[2]) < 1.0, [lay["total"], grados(l, c, "start"), grados(l, c, "end")])
		K.api.select([l]); await K.frames(6); await foto(m[0] + "_abierto"); var a0 := float(prm(l).get("start_at", 0.0)); var md := tira(l, "mid"); var vm: Vector2 = md - c.global_position; await coge(md)
		for i in range(1, 11): await sigue(scr(c.global_position + vm.rotated(deg_to_rad(i * 5.0))))
		await suelta(); ck("%s abierto: el azul desliza el texto" % m[0], float(prm(l).get("start_at", 0.0)) > a0 + 0.12 and float(TPH.layout(l)["fit"]) > 0.99, prm(l))
		var s := tira(l, "start"); var vs: Vector2 = s - c.global_position; await coge(s); var salto := 0.0; var ant := float(prm(l)["start_at"])
		for i in range(1, 61): await sigue(scr(c.global_position + vs.rotated(deg_to_rad(-i * 4.0)))); salto = maxf(salto, absf(float(prm(l)["start_at"]) - ant)); ant = float(prm(l)["start_at"])
		await suelta(); ck("%s abierto: no brinca por el hueco" % m[0], salto < 0.1, salto); K.api.select([]); l.free(); c.free(); await K.frames(3)
	# 4) documento de antes (guía = los dos bordes del anillo): el texto no se mueve
	var c := forma(Vector2(300, 330), ["donut", 0.0, 360.0], Vector2(360, 360)); var l := await rotulo(c); var viejo: PackedVector2Array = c.get_effect_points().duplicate(); viejo.append(viejo[0]); var r: Dictionary = l.get_meta("brush_ref").duplicate(); r.erase("arc"); l.set_meta("brush_ref", r)
	l.points = l.get_global_transform().affine_inverse() * c.get_global_transform() * viejo; l.set_meta("brush_obj", l.get_meta("brush_obj").merged({"params": prm(l).merged({"start_at": 0.105, "shift": -60.0}, true)}, true)); var tot := 0.0
	for i in viejo.size() - 1: tot += viejo[i].distance_to(viejo[i + 1])
	OB.refresh_ref(l, false); await K.frames(6); var esp := rad_to_deg(0.105 * tot / 180.0); ck("documento de antes: mismo sitio", paso(grados(l, c, "start"), esp) < 1.5 and is_equal_approx(prm(l)["shift"], -60.0), [grados(l, c, "start"), esp])
	print("RESULT: ", "OK" if K.fails == 0 else "FAIL %d" % K.fails); quit(1 if K.fails else 0)
