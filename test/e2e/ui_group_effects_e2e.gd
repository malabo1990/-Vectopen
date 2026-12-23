## Con RATÓN y TECLADO: texto en curva con patrón, máscara (rectángulo en
## perspectiva con otro patrón) y fusión 3D; sobre el GRUPO se ponen desde el
## menú «Añadir efecto» los efectos de apariencia, uno a uno y luego varios a la
## vez con un filtro, se mueve, se deshace todo y se reabre. (2026-12-23)
extends "res://test/e2e/ui_mask_filter_e2e.gd"
const PANTALLA := "smart"
var g: Node2D
const TODOS := ["Bevel Emboss", "Drop Shadow", "Inner Shadow", "Outline", "Blur", "Color Overlay", "Gradient Overlay", "Inner Glow", "3D", "Extrusion", "Mirror", "Hatch"]
func foto() -> Image:
	await create_timer(0.35).timeout; RenderingServer.force_draw(false); await K.frames(2); RenderingServer.force_draw(false)
	var z: float = K.canvas.get_viewport().get_canvas_transform().get_scale().x
	return root.get_texture().get_image().get_region(Rect2i(Rect2(scr(ab0.to_global(Vector2(150, 100))), Vector2(560, 560) * z)).intersection(Rect2i(0, 0, 1920, 1080)))
## Centro del círculo, a la derecha (lo que tapaba el trapecio blanco): su gris.
func circulo_limpio(im: Image) -> bool:
	var p := im.get_pixel(int(im.get_width() * 0.58), int(im.get_height() * 0.46))
	return absf(p.r - 0.5) < 0.06 and absf(p.g - 0.8) < 0.06
func abre_efectos() -> Control:
	var af := boton(["AddEffect", "EffectsAdd"])
	if af == null:
		var bp := boton(["ButtonPatterns"])
		if VISTA == "smart" and bp: await toca(bp.get_parent().get_node("ButtonEffects") if bp.get_parent().has_node("ButtonEffects") else bp.get_parent().get_node("Button2"))
		elif VISTA == "professional":
			for pr in root.find_children("*", "", true, false):
				if pr.get_script() and String(pr.get_script().resource_path).ends_with("pro_studio.gd"): await toca(pr._tab_button("b", "Efectos")); break
		af = boton(["AddEffect", "EffectsAdd"])
	if af == null: await abre(["Efectos", "Effects", "SecEffects", "Efecto"]); af = boton(["AddEffect", "EffectsAdd"])
	return af
func pon(tipo: String) -> bool:
	var af := await abre_efectos()
	if af == null: return false
	await toca(af); await K.frames(6)
	var nom: String = load("res://script_gdscript/ui/panels/effects/fx_ui.gd").t(tipo)
	for w in root.find_children("*", "PopupPanel", true, false):
		if not w.visible: continue
		for b in w.find_children("*", "Button", true, false):
			if b.text == nom and not b.disabled: await toca(b); await K.frames(10); return true
	return false
func _run() -> void:
	VISTA = PANTALLA
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://uigrupo")
	if not await K.boot(VISTA): quit(1); return
	ic = root.get_node("InspectorCore"); sm = root.get_node("SelectionManager"); OB = load("res://script_gdscript/shapes/object_brush.gd")
	var ab: Node2D = await K.artboard(Vector2(1000, 800), "G"); ab0 = ab; await K.look_at(ab, 0.8); K.canvas.switch_tool("move"); await K.frames(8)
	var c = K.api.add_ellipse(Vector2(420, 400), Vector2(200, 200)); ic._write(c, "fill_color", Color(0.5, 0.8, 0.5)); var t = K.api.add_text(Vector2(250, 120), "Título Corporativo", 51, Color.WHITE); await K.frames(4)
	ic._write(t, "font_weight", 900); ic._write(t, "stroke_width", 8.0); ic._write(t, "stroke_color", Color.BLACK); await K.frames(4)
	K.api.text_on_path(t, c); await K.frames(10)
	for x in ab.get_children(): if OB.is_linked(x): l = x
	ck("texto en curva", l != null)
	if l == null: print("RESULT: FAIL"); quit(1); return
	var bx := caja(l); var ids: Array = K.api.pattern_ids()
	var r = K.api.add_rect(ab.to_local(bx.get_center()) + Vector2(bx.size.x * 0.25, 60), Vector2(bx.size.x * 0.5, 300)); await K.frames(4)
	K.api.set_pattern(r, "lib:scales" if "lib:scales" in ids else ids[0]); K.api.set_props(r, {"effects": [{"type": "Perspective", "enabled": true, "horizontal": 40.0, "vertical": 0.0}]})
	K.api.set_pattern(l, ids[2]); await K.frames(6)
	for q in root.find_children("*", "Tree", true, false): if q.is_visible_in_tree() and q.has_method("_drop_data"): tree = q
	if tree == null: await abre(["Capas"]); for q in root.find_children("*", "Tree", true, false): if q.is_visible_in_tree() and q.has_method("_drop_data"): tree = q
	await arrastra(en_fila(r), en_fila(l)); await K.frames(12)
	ck("el rectángulo entra en el texto desde Capas", r.get_parent() == l)
	var LS = load("res://script_gdscript/ui/layers_system.gd"); var MM = load("res://script_gdscript/shapes/mask_mode.gd")
	if MM.mode_of(l) == "": var p := en_fila(l, LS._BTN_CLIP); await raton(p, 0); await raton(p, 1); await raton(p, 2); await K.frames(10)
	ck("máscara activada", MM.mode_of(l) != "")
	K.api.select([l]); await K.frames(8)
	var af := await abre_efectos(); ck("panel Efectos a la vista", af != null)
	if af == null: await K.shot("x_sin_panel"); print("RESULT: FAIL"); quit(1); return
	await toca(af); var b3: Control = null
	for w in root.find_children("*", "PopupPanel", true, false): if w.visible: for b in w.find_children("*", "Button", true, false): if b.text.begins_with("Fusión 3D"): b3 = b
	ck("Fusión 3D en el menú", b3 != null and not b3.disabled)
	if b3: await toca(b3)
	await K.frames(20)
	for x in ab.get_children(): if x.has_meta("blend"): g = x
	ck("fusión 3D creada", g != null)
	if g == null: print("RESULT: FAIL"); quit(1); return
	K.api.select([g]); await K.frames(15)
	var base := await foto(); base.save_png("user://uigrupo/0_base.png"); ck("base: el círculo se ve entero", circulo_limpio(base), base.get_pixel(int(base.get_width() * 0.58), int(base.get_height() * 0.46)))
	for e in TODOS:
		var ok := await pon(e); var im := await foto(); im.save_png("user://uigrupo/1_%s.png" % e.replace(" ", ""))
		var d := cambia(im, base); ck("%s: se pone desde el menú y se ve" % e, ok and (g.get_meta("effects", []) as Array).size() == 1 and d > 60, [ok, d])
		ck("%s: no tapa el círculo" % e, circulo_limpio(im))
		root.gui_release_focus(); await tecla(KEY_Z, true); await K.frames(10); d = cambia(await foto(), base)
		ck("%s: Ctrl+Z lo quita del todo" % e, (g.get_meta("effects", []) as Array).is_empty() and d < 40, [g.get_meta("effects", []), d])
	for e in ["Bevel Emboss", "Drop Shadow", "Extrusion", "Inner Glow"]: await pon(e)
	var v := await foto(); v.save_png("user://uigrupo/2_varios.png")
	ck("cuatro efectos a la vez", (g.get_meta("effects", []) as Array).size() == 4 and cambia(v, base) > 300 and circulo_limpio(v), cambia(v, base))
	if boton(["AddFilter"]) == null: await pon("Filtros…")   # como una persona: desde el mismo menú
	ck("y un filtro encima", await filtro("glitch") and (g.get_meta("filters", []) as Array).size() == 1)
	var f := await foto(); f.save_png("user://uigrupo/3_filtro.png"); ck("con filtro: cambia y no tapa", cambia(f, v) > 100 and circulo_limpio(f), cambia(f, v))
	# mover con el teclado y volver
	root.gui_release_focus(); var p0 := g.position
	K.canvas.grab_focus() if K.canvas is Control else null
	for i in 5: await tecla(KEY_DOWN, false, true)
	var m := await foto(); m.save_png("user://uigrupo/4_movido.png"); ck("al mover el grupo todo va con él", g.position != p0 and cambia(m, f) > 100, g.position - p0)
	for i in 5: await tecla(KEY_Z, true)
	await K.frames(10); ck("deshacer el movimiento: igual que antes", cambia(await foto(), f) < 60, cambia(await foto(), f))
	# guardar y reabrir
	K.api.select([]); await K.frames(12); var a := await foto(); a.save_png("user://uigrupo/5_suelto.png")
	var CS = load("res://scripts/canvas/canvas_serializer.gd"); var d2 = CS._serialize_element(g); var i0 := g.get_index()
	ab.remove_child(g); g.queue_free(); await K.frames(4); CS.instantiate_elements(ab, [d2]); await K.frames(3); load("res://script_gdscript/shapes/nested_masks.gd").refresh_under(ab); await K.frames(30); ab.move_child(ab.get_child(ab.get_child_count() - 1), i0); await K.frames(10)
	var a2 := await foto(); a2.save_png("user://uigrupo/6_reabierto.png"); ck("guardado y reabierto: igual", cambia(a, a2) < 80, cambia(a, a2))
	var exp := ProjectSettings.globalize_path("user://uigrupo/g.png"); await K.api.export(exp, ab); var ie := Image.load_from_file(exp); ck("PNG: el círculo no queda tapado", ie != null and absf(ie.get_pixel(int(ie.get_width() * 0.464), int(ie.get_height() * 0.5)).g - 0.8) < 0.06)
	print("RESULT: ", "OK" if K.fails == 0 else "FAIL %d" % K.fails); quit(1 if K.fails else 0)
