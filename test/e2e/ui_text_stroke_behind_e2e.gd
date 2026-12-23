## Con RATÓN: el trazo grueso de un texto queda DETRÁS de todas las letras, en
## curva (con y sin fusión 3D) y recto, también en un texto recién creado y al
## engrosarlo con Mayús + arrastrar; y en el SVG exportado. (2026-12-23)
extends "res://test/e2e/ui_mask_modes_blend_e2e.gd"
func foto() -> Image:
	await create_timer(0.35).timeout; RenderingServer.force_draw(false); await K.frames(2); RenderingServer.force_draw(false); return root.get_texture().get_image()
## Píxeles blancos (letras) y rojos (trazo) de la zona, y caja de los rojos
func cuenta_z(z: Rect2) -> Array:
	var im: Image = await foto(); var r := Rect2i(z).intersection(Rect2i(0, 0, 1920, 1080)); var b := 0; var ro := 0; var bx := Rect2()
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var p := im.get_pixel(x, y)
			if p.r > 0.8 and p.g > 0.8 and p.b > 0.8: b += 1
			elif p.r > 0.8 and p.g < 0.25 and p.b < 0.3:
				ro += 1; bx = Rect2(x, y, 1, 1) if not bx.has_area() else bx.merge(Rect2(x, y, 1, 1))
	return [b, ro, bx]
func zona(n: Rect2) -> Rect2: return Rect2(scr(n.position), scr(n.end) - scr(n.position)).grow(2)
## ¿La letra se ve entera? centro de cada triángulo de relleno, blanco
func tapadas(n: Node2D) -> Array:
	var im: Image = await foto(); var m: Dictionary = n.get_node("StrokeRender")._geom["m"]; var bad := 0; var tot := 0
	for t in range(0, m["indices"].size(), 3):
		if m["edge"][m["indices"][t]] == 1: continue
		var a: Vector2 = scr(n.to_global(m["points"][m["indices"][t]])); var b: Vector2 = scr(n.to_global(m["points"][m["indices"][t + 1]])); var d: Vector2 = scr(n.to_global(m["points"][m["indices"][t + 2]]))
		if absf((b - a).cross(d - a)) < 30.0: continue   # fino: el borde suave lo mezcla
		var p := im.get_pixelv(Vector2i((a + b + d) / 3.0)); tot += 1
		if not (p.r > 0.75 and p.g > 0.75 and p.b > 0.75): bad += 1
	return [bad, tot]
func _run() -> void:
	var PANTALLA := "smart"; VISTA = PANTALLA
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://uitrazo")
	if not await K.boot(VISTA): quit(1); return
	ic = root.get_node("InspectorCore"); sm = root.get_node("SelectionManager"); OB = load("res://script_gdscript/shapes/object_brush.gd")
	var B = load("res://script_gdscript/shapes/blend.gd")
	var ab: Node2D = await K.artboard(Vector2(1000, 800), "S"); ab0 = ab; ic._write(ab, "fill_color", Color(0.1, 0.3, 0.6)); await K.look_at(ab, 1.0); K.canvas.switch_tool("move"); await K.frames(30)
	# 1) curva
	var c = K.api.add_ellipse(Vector2(300, 480), Vector2(240, 240)); ic._write(c, "fill_color", Color(0.1, 0.3, 0.6)); var lt = K.api.add_text(Vector2(40, 40), "Título Corporativo", 50, Color.WHITE)
	ic._write(lt, "font_weight", 900); ic._write(lt, "stroke_width", 6.0); ic._write(lt, "stroke_color", Color.RED); await K.frames(4); K.api.text_on_path(lt, c); await K.frames(10)
	for x in ab.get_children(): if OB.is_linked(x): l = x
	K.api.select([]); await K.frames(6); var t0: Array = await tapadas(l); ck("fino: letras enteras", t0[1] > 40 and t0[0] == 0, t0)
	# engrosar con Mayús + arrastrar, sobre una letra
	var ps: Array = OB.letter_polys(l); var m := Vector2.ZERO
	for v in ps[2]: m += v / ps[2].size()
	var p := scr(l.to_global(m)); await raton(p, 0); await raton(p, 1); await raton(p, 2); await K.frames(8); ck("un clic elige el texto", sm.get_selected() == [l], sm.get_selected())
	var w0 := float(ic._read(l, "stroke_width")); await mayus(true); await raton(p, 1, MOUSE_BUTTON_LEFT, false, true)
	for i in 12:   # sin mover el puntero del sistema: su aviso llega sin Mayús y corta el gesto
		var e := InputEventMouseMotion.new(); e.position = p + Vector2(i + 1, 0) * 5; e.global_position = e.position; e.relative = Vector2(5, 0); e.screen_relative = e.relative; e.button_mask = 1; e.shift_pressed = true; send(e); await K.frames(2)
	await raton(p + Vector2(60, 0), 2, MOUSE_BUTTON_LEFT, false, true); await mayus(false); await K.frames(8)
	var w1 := float(ic._read(l, "stroke_width")); ck("Mayús + arrastrar engorda el trazo", w1 > w0 + 4.0, [w0, w1])
	for w in [w1, 22.0, 34.0]:
		ic._write(l, "stroke_width", w); K.api.select([]); await K.frames(8); var t: Array = await tapadas(l); ck("curva, trazo %.0f: ninguna letra tapada" % w, t[0] == 0 and t[1] > 40, t)
	(await foto()).save_png("user://uitrazo/1_curva.png")
	var g = B.make_transform(l, {"steps": 24, "offset_x": 7.0, "offset_y": 20.0}); K.api.select([]); await K.frames(20); var tg: Array = await tapadas(l); ck("en fusión 3D: ninguna letra tapada", tg[0] == 0, tg)
	var its: String = ProjectSettings.globalize_path("user://uitrazo/t.svg"); await K.api.export(its, ab); var sv := FileAccess.get_file_as_string(its); ck("SVG exportado", sv.length() > 500)
	# 2) recto, creado con la herramienta Texto cuando la app lleva rato abierta
	K.canvas.switch_tool("text"); await K.frames(8); var q := scr(ab.global_position + Vector2(120, 120)); await raton(q, 0); await raton(q, 1); await raton(q, 2); await K.frames(10)
	await tecla(KEY_ESCAPE); await K.frames(6); K.canvas.switch_tool("move"); await K.frames(6)
	var tn: Node2D = null
	for x in ab.get_children(): if x.get_node_or_null("VectorRichText") and x.visible and x != lt: tn = x
	ck("texto creado con la herramienta", tn != null, tn)
	if tn:
		ck("sabe el zoom desde que nace", tn.get_node("VectorRichText").get_oversampling() > 0.0)
		for par in [["font_size", 60], ["fill_color", Color.WHITE], ["stroke_color", Color.RED], ["stroke_width", 0.0]]: ic._write(tn, par[0], par[1])
		K.api.select([]); await K.frames(10); var z := Rect2(scr(tn.global_position) - Vector2(80, 80), Vector2(420, 240)); var n0: Array = await cuenta_z(z)
		ic._write(tn, "stroke_width", 20.0); await K.frames(10); var n1: Array = await cuenta_z(z); (await foto()).save_png("user://uitrazo/2_recto.png")
		ck("recto: el trazo no tapa las letras", n1[0] > n0[0] * 0.9 and n1[1] > 500, [n0, n1])
		var alto: float = n1[2].size.y; ck("recto: mide lo que dice (sin picos)", alto < 60 * 0.8 + 20 + 14, n1[2])
	# 3) un texto más, por el panel/API: el fallo salía desde el segundo
	var t2 = K.api.add_text(Vector2(700, 420), "Hola", 60, Color.WHITE); ic._write(t2, "stroke_color", Color.RED); ic._write(t2, "stroke_width", 20.0); K.api.select([]); await K.frames(12)
	var n2: Array = await cuenta_z(Rect2(scr(t2.global_position) - Vector2(40, 40), Vector2(260, 160))); ck("otro texto nuevo: igual de fino", n2[2].size.y < 60 * 0.8 + 20 + 14, n2[2])
	var dup = K.api.duplicate(t2, Vector2(0, 190)); K.api.select([]); await K.frames(12); var n3: Array = await cuenta_z(Rect2(scr(dup.global_position) - Vector2(40, 40), Vector2(260, 160))); ck("copia: igual", absf(n3[2].size.y - n2[2].size.y) < 2.0, [n2[2], n3[2]])
	print("RESULT: ", "OK" if K.fails == 0 else "FAIL %d" % K.fails); quit(1 if K.fails else 0)
