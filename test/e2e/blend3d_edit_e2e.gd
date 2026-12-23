extends SceneTree
## Editar el texto de una Fusión 3D con Contorno (texto y grupo): doble clic
## en la cara SELECCIONA el texto y otro doble clic entra a editar; al escribir el volumen se rehace EN VIVO; al
## salir vuelve a estar seleccionada la fusión entera y el estilo (tamaño,
## color) del texto se conserva. (2026-12-13)
var K
var fails := 0
func check(name: String, ok: bool, extra := "") -> void:
	print(("E2E OK   " if ok else "E2E FAIL ") + name + ("  " + extra if extra != "" else ""))
	if not ok:
		fails += 1
func _init() -> void:
	_run.call_deferred()
func _send(ev: InputEvent) -> void:
	if ev is InputEventMouseMotion and (ev as InputEventMouseMotion).button_mask == 0:
		Input.warp_mouse((ev as InputEventMouse).position)
	Input.parse_input_event(ev)
	Input.flush_buffered_events()
func click(at: Vector2, dbl := false) -> void:
	var mm := InputEventMouseMotion.new(); mm.position = at; mm.global_position = at; _send(mm)
	await process_frame
	for d in [true, false]:
		var e := InputEventMouseButton.new(); e.button_index = MOUSE_BUTTON_LEFT; e.pressed = d; e.position = at; e.global_position = at
		e.button_mask = MOUSE_BUTTON_MASK_LEFT if d else 0
		e.double_click = dbl and d
		_send(e)
		await process_frame
	await K.frames(4)
func key(code: Key, ctrl := false, uni := 0) -> void:
	for d in [true, false]:
		var e := InputEventKey.new(); e.keycode = code; e.physical_keycode = code; e.ctrl_pressed = ctrl; e.pressed = d; e.unicode = uni if d else 0
		_send(e)
		await process_frame
func type_text(s: String) -> void:
	for ch in s:
		var e := InputEventKey.new(); e.pressed = true; e.unicode = ch.unicode_at(0); e.keycode = OS.find_keycode_from_string(ch.to_upper()) if ch != " " else KEY_SPACE
		_send(e)
		await process_frame
		var u := InputEventKey.new(); u.pressed = false; u.keycode = e.keycode
		_send(u)
		await process_frame
func _state(tag: String, g: Node, t: Node) -> void:
	var B = load("res://script_gdscript/shapes/blend.gd")
	var steps: Array = g.get_children().filter(func(c): return c.has_meta(B.STEP_META) and not c.has_meta(&"_blend_shadow"))
	var stxt: Array = steps.map(func(c): return String(c.get_meta("text", "?")))
	var uniq := {}
	for s in stxt: uniq[s] = true
	var vrt = t.get_node_or_null("VectorRichText")
	print("ESTADO %s: cara=«%s» editando=%s pasos=%d textos_pasos=%s sel=%s" % [tag, t.get_meta("text", ""), vrt.get("editor_is_editing") if vrt and "editor_is_editing" in vrt else (vrt.is_editing() if vrt and vrt.has_method("is_editing") else "?"), steps.size(), uniq.keys(), root.get_node("SelectionManager").get_selected().map(func(x): return String(x.name))])
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://blend3d_edit")
	if not await K.boot("modern"):
		quit(1); return
	var ab: Node2D = await K.artboard(Vector2(1000, 600), "T", Color.WHITE)
	await create_timer(0.8).timeout
	var t = K.api.add_text(ab.to_global(Vector2(150, 250)), "Texto", 90, Color(1, 0, 0))
	var ic = root.get_node("InspectorCore")
	ic._write(t, "stroke_color", Color.BLACK)
	ic._write(t, "stroke_width", 12.0)
	K.api.add_effect(t, "Outline", {"color": Color(1, 0.8, 0), "width": 6.0})
	await K.frames(4)
	K.api.select([t])
	await K.frames(2)
	load("res://script_gdscript/ui/context_menu_actions.gd").execute("make_blend_3d", K.canvas)
	await K.frames(10)
	var g = root.get_node("SelectionManager").get_selected()[0]
	K.api.add_effect(g, "Outline", {"color": Color(0, 0.6, 1), "width": 10.0})
	await K.look_at(ab)
	await create_timer(0.8).timeout
	K.api.select([])
	await K.frames(3)
	await create_timer(0.4).timeout
	_state("inicio", g, t)
	var ct: Transform2D = K.canvas.get_viewport().get_canvas_transform()
	var face: Vector2 = ct * (t.global_position + Vector2(60, 45))
	await click(face)
	await create_timer(0.1).timeout
	await click(face, true)
	await K.frames(6)
	_state("tras doble clic", g, t)
	var vrt = t.get_node_or_null("VectorRichText")
	var sm = root.get_node("SelectionManager")
	var one := func(n) -> bool: return sm.get_selected().size() == 1 and sm.get_selected()[0] == n
	check("primer doble clic: selecciona el texto, sin editar", one.call(t) and not vrt.is_editing())
	await create_timer(0.6).timeout
	await click(face)
	check("clic sencillo dentro: sigue el texto elegido", one.call(t) and not vrt.is_editing())
	# otra zona: el volumen (fuera de las letras de la cara) no coge una copia interna
	var steps_hit := 0
	var bad := 0
	for dx in range(-20, 330, 6):
		for dy in range(-40, 130, 6):
			var p: Vector2 = t.global_position + Vector2(dx, dy)
			var h = K.canvas.current_tool._hijo_bajo_punto(g, p)
			if h != null:
				steps_hit += 1
				if h.has_meta(&"_vectopen_internal"): bad += 1
	check("ningún punto de la fusión elige una copia interna", steps_hit > 50 and bad == 0, "%d puntos, %d malos" % [steps_hit, bad])
	await key(KEY_ESCAPE)
	check("Esc sube a la fusión entera", one.call(g), str(sm.get_selected()))
	await create_timer(0.6).timeout
	await click(face)
	await click(face, true)
	check("de nuevo: doble clic elige el texto", one.call(t))
	await create_timer(0.6).timeout
	await click(face)
	await click(face, true)
	await K.frames(6)
	check("segundo doble clic en la Fusión 3D edita el texto de la cara", vrt != null and vrt.is_editing())
	await key(KEY_A, true)
	await type_text("Hola mundo")
	await K.frames(6)
	await create_timer(0.5).timeout
	_state("escribiendo", g, t)
	var B = load("res://script_gdscript/shapes/blend.gd")
	var st_live: Array = g.get_children().filter(func(c): return c.has_meta(B.STEP_META) and c.has_meta("text"))
	check("el volumen se actualiza mientras se escribe", not st_live.is_empty() and st_live.all(func(c): return String(c.get_meta("text")) == "Hola mundo"))
	await key(KEY_ESCAPE)
	await K.frames(6)
	await create_timer(1.0).timeout
	_state("tras Esc", g, t)
	var sel: Array = root.get_node("SelectionManager").get_selected()
	check("al terminar queda seleccionada la Fusión 3D", sel.size() == 1 and sel[0] == g, str(sel.map(func(x): return x.name)))
	var vr2 = t.get_node("VectorRichText")
	var runs: Array = vr2.get_runs_meta() if vr2.has_method("get_runs_meta") else []
	var big := runs.is_empty() or runs.all(func(r): return float(r.get("font_size", 90)) >= 80.0)
	check("escribir sobre todo conserva el estilo (tamaño)", big, str(runs).left(200))
	await K.shot("editado")
	print("RESULT: %s" % ("OK" if fails == 0 else "FAIL (%d)" % fails))
	quit(0 if fails == 0 else 1)
