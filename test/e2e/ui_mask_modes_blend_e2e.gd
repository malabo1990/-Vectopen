## Con RATÓN: los tres tipos de máscara (relleno, trazos, los dos) desde el botón
## de su fila en Capas, en un texto en curva, un texto normal y un rectángulo, todos
## con patrón: «trazos» deja ver el patrón y el resto del borde. Después, el texto
## en curva en fusión 3D con contorno y glitch: mover el grupo y arrastrar sus
## tiradores sin saltos y sin fotogramas lentos; deshacer lo deja igual. (2026-12-23)
extends "res://test/e2e/ui_mask_filter_e2e.gd"
const PANTALLA := "smart"
var LS
var MM
func toma() -> Image:
	await create_timer(0.35).timeout; RenderingServer.force_draw(false); await K.frames(2); RenderingServer.force_draw(false)
	var z: float = K.canvas.get_viewport().get_canvas_transform().get_scale().x
	return root.get_texture().get_image().get_region(Rect2i(Rect2(scr(ab0.global_position), Vector2(1000, 800) * z)).intersection(Rect2i(0, 0, 1920, 1080)))
## [rojo, azul oscuro del patrón, negro del borde] en la mitad con contenido de `r` (página)
func cuenta(im: Image, r: Rect2) -> Array:
	var z: float = K.canvas.get_viewport().get_canvas_transform().get_scale().x; var n := [0, 0, 0]
	for y in range(int(r.position.y * z), int(r.end.y * z)):
		for x in range(int(r.position.x * z), int(r.end.x * z)):
			if x < 0 or y < 0 or x >= im.get_width() or y >= im.get_height(): continue
			var p := im.get_pixel(x, y)
			if p.r > 0.8 and p.g < 0.25 and p.b < 0.3: n[0] += 1
			elif p.b > 0.22 and p.b > p.r + 0.08 and p.r < 0.3: n[1] += 1
			elif p.r < 0.08 and p.g < 0.08 and p.b < 0.08: n[2] += 1
	return n
func elige(n: Node, modo: String) -> bool:
	var p := en_fila(n, LS._BTN_CLIP)
	await raton(p, 0); await raton(p, 1, MOUSE_BUTTON_RIGHT); await raton(p, 2, MOUSE_BUTTON_RIGHT); await K.frames(6)
	var pk = root.get_node_or_null("MaskPicker")
	if pk == null: return false
	var b: Control = pk.tiles[modo]; var q := centro(b)
	await raton(q, 0); await raton(q, 1); await raton(q, 2); await K.frames(12)
	if is_instance_valid(root.get_node_or_null("MaskPicker")): await tecla(KEY_ESCAPE)
	return MM.mode_of(n) == modo
## Arrastra midiendo cada fotograma: [media, peor] en ms
func arrastra_midiendo(a: Vector2, b: Vector2, mover_raton := true) -> Array:
	await raton(a, 0); await K.frames(3); await raton(a, 1); await K.frames(2)
	var l: Array = []; _ult = a
	for i in range(1, 41):
		var p := a.lerp(b, i / 40.0); var e := InputEventMouseMotion.new(); e.position = p; e.global_position = p; e.relative = p - _ult; e.screen_relative = e.relative; e.button_mask = 1; _ult = p
		var t0 := Time.get_ticks_usec(); if mover_raton: Input.warp_mouse(p)
		send(e); await process_frame; await process_frame; l.append((Time.get_ticks_usec() - t0) / 2000.0)
	await raton(b, 2); await K.frames(10); l.sort()
	return [snappedf(l.reduce(func(x, y): return x + y) / l.size(), 0.1), snappedf(l[-1], 0.1)]
func _run() -> void:
	VISTA = PANTALLA
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://uimodos")
	if not await K.boot(VISTA): quit(1); return
	ic = root.get_node("InspectorCore"); sm = root.get_node("SelectionManager"); OB = load("res://script_gdscript/shapes/object_brush.gd")
	LS = load("res://script_gdscript/ui/layers_system.gd"); MM = load("res://script_gdscript/shapes/mask_mode.gd")
	var ab: Node2D = await K.artboard(Vector2(1000, 800), "M"); ab0 = ab; await K.look_at(ab, 0.8); K.canvas.switch_tool("move"); await K.frames(8)
	var c = K.api.add_ellipse(Vector2(280, 520), Vector2(220, 220)); var lt = K.api.add_text(Vector2(40, 40), "Título Corporativo", 51, Color.WHITE)
	var tx = K.api.add_text(Vector2(560, 90), "Abc", 130, Color.WHITE); var s = K.api.add_rect(Vector2(760, 560), Vector2(280, 220))
	for q in [[lt, 9.0], [tx, 14.0], [s, 26.0]]:
		if q[0] != s: ic._write(q[0], "font_weight", 900)
		ic._write(q[0], "stroke_width", q[1]); ic._write(q[0], "stroke_color", Color.BLACK)
	await K.frames(4); K.api.text_on_path(lt, c); await K.frames(10)
	for x in ab.get_children(): if OB.is_linked(x): l = x
	ck("texto en curva", l != null)
	if l == null: print("RESULT: FAIL"); quit(1); return
	var ids: Array = K.api.pattern_ids()
	var casos := []
	for o in [l, tx, s]:
		K.api.set_pattern(o, ids[0]); await K.frames(2)
		var bx: Rect2 = caja(l) if o == l else (Rect2(s.position - s.size * 0.5, s.size).grow(14) if o == s else Rect2(tx.position, Vector2(300, 170)).grow(12))
		if o == l: bx.position = ab.to_local(bx.position)
		var mitad := Rect2(bx.position + Vector2(bx.size.x * 0.5, 0), Vector2(bx.size.x * 0.5, bx.size.y))
		var r = K.api.add_rect(mitad.get_center(), mitad.size + Vector2(20, 60)); ic._write(r, "fill_color", Color.RED); ic._write(r, "stroke_width", 0.0); await K.frames(2)
		K.check("contenido dentro", K.api.make_mask(o, [r])); casos.append([o, bx, r])
	for q in root.find_children("*", "Tree", true, false): if q.is_visible_in_tree() and q.has_method("_drop_data"): tree = q
	if tree == null: await abre(["Capas"]); for q in root.find_children("*", "Tree", true, false): if q.is_visible_in_tree() and q.has_method("_drop_data"): tree = q
	ck("Capas a la vista", tree != null)
	if tree == null: print("RESULT: FAIL"); quit(1); return
	var nombres := ["texto en curva", "texto normal", "rectángulo"]
	var n := {}
	for m in ["fill", "stroke", "both"]:
		for i in 3: ck("%s: elegir «%s» con el ratón" % [nombres[i], m], await elige(casos[i][0], m), MM.mode_of(casos[i][0]))
		K.api.select([]); var im := await toma(); im.save_png("user://uimodos/1_%s.png" % m)
		for i in 3:
			var bx: Rect2 = casos[i][1]; n["%d%s" % [i, m]] = cuenta(im, Rect2(bx.position + Vector2(bx.size.x * 0.53, 0), Vector2(bx.size.x * 0.47, bx.size.y))); n["%d%so" % [i, m]] = cuenta(im, Rect2(bx.position, Vector2(bx.size.x * 0.45, bx.size.y)))
	for i in 3:
		var f: Array = n["%dfill" % i]; var t: Array = n["%dstroke" % i]; var b: Array = n["%dboth" % i]; var nm: String = nombres[i]
		ck(nm + " · relleno: contenido dentro y borde negro", f[0] > 300 and f[2] > 200, f)
		ck(nm + " · trazos: rojo en el borde y el patrón se ve encima", t[0] > 200 and t[1] > 100 and t[2] < f[2] * 0.3, t)
		ck(nm + " · trazos: menos rojo que los dos juntos", t[0] < b[0] * 0.85, [t, b])
		ck(nm + " · los dos: sin borde negro ni patrón", b[2] < f[2] * 0.3 and b[1] < 60 and b[0] > f[0], b)
		var fo: Array = n["%dfillo" % i]; var to: Array = n["%dstrokeo" % i]
		ck(nm + " · fuera del contenido, patrón y borde siguen", to[1] > 60 and absi(to[1] - fo[1]) < maxi(60, fo[1] * 0.25) and absi(to[2] - fo[2]) < maxi(60, fo[2] * 0.25), [fo, to])
	# deshacer: vuelve a «trazos» el último
	root.gui_release_focus(); await tecla(KEY_Z, true); await K.frames(8); ck("Ctrl+Z vuelve a «trazos»", MM.mode_of(s) == "stroke", MM.mode_of(s))
	# ── fusión 3D con contorno y glitch
	await elige(l, "stroke"); K.api.select([l]); await K.frames(4)
	var g: Node2D = load("res://script_gdscript/shapes/blend.gd").make_transform(l, {"steps": 24, "offset_x": 7.0, "offset_y": -23.0, "end_scale": 40.0}); await K.frames(12)
	ck("fusión 3D creada", g != null)
	if g == null: print("RESULT: FAIL"); quit(1); return
	K.api.set_props(g, {"effects": [{"type": "Outline", "enabled": true, "width": 9.5, "color": Color(0.53, 0.53, 0.53)}], "filters": [{"type": "glitch", "enabled": true, "amount": 47.0, "band": 6.0, "seed": 1.0, "shift": 10.0}]})
	K.api.select([g]); await K.frames(25)
	OS.low_processor_usage_mode = false; Engine.max_fps = 0; DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED); await K.frames(20)
	var BH = load("res://script_gdscript/tools/move/blend_handles.gd"); var B = load("res://script_gdscript/shapes/blend.gd")
	var z: float = K.canvas.get_viewport().get_canvas_transform().get_scale().x
	var a0 := await toma(); a0.save_png("user://uimodos/2_fusion.png"); var k0 := cuenta(a0, casos[0][1].grow(30)); ck("en fusión 3D siguen el rojo y el patrón", k0[0] > 150 and k0[1] > 60, k0)
	for h in [["offset", "b", Vector2(60, 40)], ["scale", "scale_pt", Vector2(0, -40)], ["steps_scrub", "pill_center", Vector2(90, 0)], ["bend", "bend_pt", Vector2(30, 30)]]:
		var antes: Dictionary = B.params(g).duplicate(); var la: Dictionary = BH.layout(g, z); var p := scr(la[h[1]])
		await raton(p, 0); await raton(p, 1); var e := InputEventMouseMotion.new(); e.position = p + Vector2(1, 0); e.global_position = e.position; e.relative = Vector2(1, 0); e.button_mask = 1; Input.warp_mouse(e.position); send(e); await K.frames(3)
		var ya: Dictionary = B.params(g); ck("tirador «%s»: sin salto al empezar" % h[0], Vector2(ya["offset_x"] - antes["offset_x"], ya["offset_y"] - antes["offset_y"]).length() < 4.0 and absf(ya["end_scale"] - antes["end_scale"]) < 5.0 and absi(int(ya["steps"]) - int(antes["steps"])) < 2, [antes["offset_x"], ya["offset_x"], antes["offset_y"], ya["offset_y"]])
		await raton(p, 2); await K.frames(6)
		var ms := await arrastra_midiendo(scr(BH.layout(g, z)[h[1]]), scr(BH.layout(g, z)[h[1]]) + h[2]); var des: Dictionary = B.params(g)
		ck("tirador «%s»: cambia" % h[0], des.hash() != antes.hash()); ck("tirador «%s»: fluido" % h[0], ms[0] < 16.0 and ms[1] < 50.0, ms); print("NOTA ms «%s» %s" % [h[0], ms])
		root.gui_release_focus()
		for i in 3: if B.params(g).hash() != antes.hash(): await tecla(KEY_Z, true); await K.frames(6)
		ck("tirador «%s»: Ctrl+Z lo devuelve" % h[0], absf(B.params(g)["offset_x"] - antes["offset_x"]) < 1.0 and absf(B.params(g)["end_scale"] - antes["end_scale"]) < 1.0 and int(B.params(g)["steps"]) == int(antes["steps"]))
	# mover el grupo por una letra
	K.api.select([g]); await K.frames(10); var p0 := g.position; var asa := Vector2.ZERO
	for pl in OB.letter_polys(l):
		var cc := Vector2.ZERO
		for v in pl: cc += v / pl.size()
		var w := scr(l.to_global(cc)); var la2: Dictionary = BH.layout(g, z)
		if ["b", "scale_pt", "pill_center", "bend_pt", "dec_pt", "inc_pt"].all(func(k): return scr(la2[k]).distance_to(w) > 40.0): asa = w; break
	var mv := await arrastra_midiendo(asa, asa + Vector2(90, 50), false); print("NOTA ms mover %s" % [mv])
	ck("el grupo se mueve con el ratón", g.position.distance_to(p0) > 40.0, g.position - p0); ck("mover el grupo: fluido", mv[0] < 16.0 and mv[1] < 50.0, mv)
	(await toma()).save_png("user://uimodos/3_movido.png")
	await tecla(KEY_Z, true); await K.frames(12); ck("Ctrl+Z: vuelve a su sitio", g.position.distance_to(p0) < 0.5)
	print("RESULT: ", "OK" if K.fails == 0 else "FAIL %d" % K.fails); quit(1 if K.fails else 0)
