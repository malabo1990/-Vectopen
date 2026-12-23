## Con RATÓN y TECLADO: las letras con varios huecos («B», «8», «&») o con
## contornos solapados («ç») se pintan enteras en un texto en curva: la misma
## tinta que el texto recto. Al escribir más letras, deshacer, en fusión 3D y al
## exportar a SVG, igual. (2026-12-24)
extends "res://test/e2e/ui_text_curve_edit_e2e.gd"
var ab0: Node2D
var l: Line2D
const T0 := "BATCH ç8&Rg"
func tinta(r: Rect2) -> int:   # píxeles oscuros en `r` (página)
	await create_timer(0.35).timeout; RenderingServer.force_draw(false); await K.frames(2); RenderingServer.force_draw(false)
	var q := Rect2(scr(r.position), Vector2.ZERO).expand(scr(r.end)); var im := root.get_texture().get_image().get_region(Rect2i(q).intersection(Rect2i(0, 0, 1920, 1080))); var n := 0
	for y in im.get_height():
		for x in im.get_width(): if im.get_pixel(x, y).get_luminance() < 0.45: n += 1
	return n
func toma() -> Image:
	await create_timer(0.35).timeout; RenderingServer.force_draw(false); await K.frames(2); return root.get_texture().get_image()
func tinta_svg(n: Node) -> int:
	var VE = load("res://script_gdscript/system/vector_export.gd"); var im := Image.new(); im.load_svg_from_string(VE.to_svg(VE.collect(ab0, true, [n])), 1.0); var k := 0
	for y in im.get_height():
		for x in im.get_width(): var q := im.get_pixel(x, y); if q.a > 0.5 and q.get_luminance() < 0.45: k += 1
	return k
func enlazado() -> Line2D:
	for x in ab0.find_children("*", "Line2D", true, false): if OB.is_linked(x): return x
	return null
func recto(s: String, fam: String) -> Array:   # [texto, tinta]
	var t = K.api.add_text(Vector2(60, 40), s, 58, Color.BLACK); ic._write(t, "font_family", fam); ic._write(t, "font_weight", 700); await K.frames(6); K.api.select([]); await K.frames(4)
	return [t, await tinta(Rect2(ab0.global_position + Vector2(20, 20), Vector2(950, 130)))]
func _run() -> void:
	var VISTA := "smart"
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://uiletras")
	if not await K.boot(VISTA): quit(1); return
	ic = root.get_node("InspectorCore"); sm = root.get_node("SelectionManager"); OB = load("res://script_gdscript/shapes/object_brush.gd"); ATE = load("res://script_gdscript/text/attached_text_editor.gd"); TPH = load("res://script_gdscript/tools/move/text_path_handles.gd")
	ab0 = await K.artboard(Vector2(1000, 800), "L"); await K.look_at(ab0, 0.8); K.canvas.switch_tool("move"); await K.frames(8)
	var zona := Rect2(ab0.global_position + Vector2(20, 160), Vector2(950, 620))
	for fam in ["Merriweather", "Playfair Display", "Inter"]:
		var a := await recto(T0, fam); 
		var solo: int = a[1]
		var c = K.api.add_ellipse(Vector2(500, 480), Vector2(420, 420)); c.fill_color = Color(0, 0, 0, 0); K.api.set_props(c, {"stroke_width": 0.0}); await K.frames(3)
		K.api.text_on_path(a[0], c); await K.frames(10); l = enlazado(); ck(fam + ": en curva", l != null)
		if l == null: continue
		K.api.select([]); await K.frames(6); var n0 := await tinta(zona); ck(fam + ": la misma tinta que recto", absf(n0 / float(solo) - 1.0) < 0.08, [n0, solo])
		if fam != "Inter": (await toma()).save_png("user://uiletras/%s.png" % fam)
		# un clic la elige; doble clic edita; escribir al final
		await click(on_text(l)); ck(fam + ": un clic la elige", sm.get_selected() == [l], sm.get_selected()); await create_timer(0.5).timeout
		await click(on_text(l), MOUSE_BUTTON_LEFT, 2); ck(fam + ": doble clic la edita", ATE.current() != null)
		if ATE.current(): await key(KEY_END); await type("B8"); await key(KEY_ENTER)
		await K.frames(8)
		var src = ic.path_text_source(l); ck(fam + ": se escribe en la curva", String(src.get_meta("text", "")) == T0 + "B8", src.get_meta("text", "")); K.api.select([]); await K.frames(8)
		var largo := await recto(T0 + "B8", fam); largo[0].free(); await K.frames(3); var n1 := await tinta(zona); ck(fam + ": lo escrito se pinta entero", absf(n1 / float(largo[1]) - 1.0) < 0.08, [n1, largo[1]])
		for i in 12:
			if String(ic.path_text_source(l).get_meta("text", "")) == T0: break
			await combo(KEY_Z, true)
		K.api.select([]); await K.frames(6); ck(fam + ": Ctrl+Z", absf(await tinta(zona) / float(n0) - 1.0) < 0.02)
		var sv := tinta_svg(l); var suma := 0.0
		for q in OB.letter_polys(l): suma += load("res://script_gdscript/shapes/stroke_geom.gd")._fill_area([q])
		ck(fam + ": el SVG lleva las letras enteras", absf(sv / suma - 1.0) < 0.05, [sv, suma])
		var g = load("res://script_gdscript/shapes/blend.gd").make_transform(l, {"steps": 12, "offset_x": 6.0, "offset_y": 12.0, "end_color": "#ff0000"}); await K.frames(14); K.api.select([]); await K.frames(6)
		var n3 := await tinta(zona); ck(fam + ": en fusión 3D la cara está entera", n3 > n0 * 0.95, [n3, n0]); (await toma()).save_png("user://uiletras/%s_3d.png" % fam)
		g.free(); if is_instance_valid(c): c.free()
		for x in ab0.get_children(): if x is Node2D and not String(x.name).begins_with("_"): x.free()
		await K.frames(6)
	print("RESULT: ", "OK" if K.fails == 0 else "FAIL %d" % K.fails); quit(1 if K.fails else 0)
