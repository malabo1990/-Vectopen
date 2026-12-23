## Texto sobre un Bézier, un pincel o un polígono, y dentro de una forma: el
## acceso rápido lo ofrece con los dos seleccionados, doble clic o Intro lo
## editan, se deshace en un paso, se guarda y se exporta. (2026-12-23)
extends SceneTree
var ATE
var TIS
var TOP
var TPH
var VX
var K
var tag := ""
func _init() -> void:
	_run.call_deferred()
	create_timer(170.0).timeout.connect(func() -> void: print("RESULT: TIMEOUT"); quit(2))
func ck(n: String, ok: bool, x = "") -> void: K.check(tag + n, ok, str(x))
func send(e: InputEvent) -> void:
	Input.parse_input_event(e); Input.flush_buffered_events()
func scr(g: Vector2) -> Vector2: return K.canvas.get_viewport().get_canvas_transform() * g
func click(g: Vector2, b := MOUSE_BUTTON_LEFT, times := 1) -> void:
	await create_timer(0.5).timeout
	var p := scr(g)
	Input.warp_mouse(p)
	var m := InputEventMouseMotion.new()
	m.position = p; m.global_position = p
	send(m)
	await K.frames(3)
	var hc = root.gui_get_hovered_control()   # un panel encima del punto: apartarlo
	var tapa: Array = []
	if hc != null and "CanvasLayer" in String(hc.get_path()):
		for ly in root.find_children("*", "CanvasLayer", true, false):
			if ly.visible and ly.is_ancestor_of(hc): ly.visible = false; tapa.append(ly)
		await K.frames(2)
	var hh = root.gui_get_hovered_control()
	print("NOTA clic en ", p, " sobre ", hc.get_path() if hc else "lienzo", " → ", hh.get_path() if is_instance_valid(hh) else "lienzo")
	for i in times:
		for d in [true, false]:
			var e := InputEventMouseButton.new()
			e.position = p; e.global_position = p; e.button_index = b; e.pressed = d
			e.double_click = d and i == 1
			e.button_mask = (1 << (b - 1)) if d else 0
			send(e)
			await K.frames(1)
	for ly in tapa: ly.visible = true
	await K.frames(4)
func key(k: Key, uni := 0, shift := false) -> void:
	for d in [true, false]:
		var e := InputEventKey.new()
		e.keycode = k; e.physical_keycode = k; e.pressed = d; e.shift_pressed = shift
		if d: e.unicode = uni
		send(e)
		await K.frames(1)
func type(t: String) -> void:
	for c in t: await key(OS.find_keycode_from_string(c.to_upper()) if c != " " else KEY_SPACE, c.unicode_at(0))
func undo() -> void:
	K.api.undo(); await K.frames(5)
func card() -> Control: return root.find_child("QuickAccessCard", true, false) as Control
func has_btn(id: String) -> bool: return card() != null and card().find_child("A_" + id, true, false) != null
## Punto global sobre el texto colocado
func on_text(l: Line2D) -> Vector2:
	var lay: Dictionary = TPH.layout(l)
	return lay["mid"]["p"] - Vector2(lay["mid"]["n"]).normalized() * l.width * 0.3   # sobre las letras, no en el rombo
func pair(ab, kind: String, i: int) -> void:
	var o: Vector2 = ab.global_position + Vector2(120 + i * 320, 330)
	var ic = root.get_node("InspectorCore")
	var p: Node2D
	if kind == "Bézier":
		var c := Curve2D.new()
		c.add_point(Vector2(0, 0), Vector2.ZERO, Vector2(70, -90)); c.add_point(Vector2(240, 0), Vector2(-70, 90))
		p = K.api.add_path(PackedVector2Array([Vector2.ZERO, Vector2(240, 0)]), false)
		p.curve = c
		p.global_position = o
	elif kind == "pincel":
		var pts := PackedVector2Array()
		for k in 30: pts.append(o - ab.global_position + Vector2(k * 8, sin(k * 0.25) * 25))
		p = K.brush(pts, 6.0, "pen", Color.RED, false, "Pincel")
	else:
		p = K.api.add_polygon(o + Vector2(110, 20), 100.0, 6)
	var t: Node2D = K.api.add_text(o + Vector2(0, -210), "Hola curva", 26, Color.BLUE)
	await K.frames(4)
	ck(kind + ": creado", is_instance_valid(p) and is_instance_valid(t))
	K.sm.select_multiple([t, p]) if K.sm.has_method("select_multiple") else K.api.select([t, p])
	await K.frames(4)
	if tag.begins_with("smart"):
		await click(t.global_position + Vector2(30, 15), MOUSE_BUTTON_RIGHT)
		ck(kind + ": el acceso rápido ofrece «Texto en trazado»", has_btn("text_on_path"), card().action_ids if card() else "sin tarjeta")
		ck(kind + ": «dentro de la forma» solo si está cerrada", has_btn("text_in_shape") == (kind == "polígono"))
		if i == 0 or kind == "pincel": await K.shot("tarjeta_" + kind)
		if has_btn("text_on_path"): (card().find_child("A_text_on_path", true, false) as Button).pressed.emit()
	else:
		ContextMenuActions.execute("universal_text_on_path", K.canvas)
	await K.frames(8)
	var sel: Array = K.sm.get_selected()
	var l = sel[0] if sel.size() == 1 else null
	ck(kind + ": queda el texto enlazado", l is Line2D and l.has_meta("brush_ref"), sel)
	if not (l is Line2D and l.has_meta("brush_ref")): return
	ck(kind + ": conserva color y tamaño", ic._read(l, "path_text_size") == 26 and Color(ic._read(l, "fill_color")).is_equal_approx(Color.BLUE))
	K.api.select([])
	var at := on_text(l)
	var enc = K.canvas.get_current_tool()._shape_at(at)
	ck(kind + ": el clic encuentra el texto", enc == l, [enc, at - l.global_position, l.points[0], l.width])
	await click(at, MOUSE_BUTTON_LEFT, 2)
	var ed = ATE.current()
	ck(kind + ": doble clic abre el editor de texto", ed != null and ed.edit.text == "Hola curva" and ed.edit.has_focus(), K.canvas.get_current_tool().name)
	if ed == null: return
	var src0 := var_to_str(l.get_meta("brush_obj")["src"])
	var hijos: int = ab.get_child_count()
	await type("vgr b")
	await K.frames(3)
	ck(kind + ": se escribe y cambia en vivo", ic._read(l, "path_text_content") == "vgr b" and var_to_str(l.get_meta("brush_obj")["src"]) != src0, ic._read(l, "path_text_content"))
	ck(kind + ": las letras no disparan atajos", ab.get_child_count() == hijos and K.canvas.get_current_tool().has_method("_on_double_click"))
	await K.shot("editor_%s_%s" % [tag.strip_edges().trim_suffix(":"), kind])
	await key(KEY_ENTER)
	ck(kind + ": Intro termina", ATE.current() == null and ic._read(l, "path_text_content") == "vgr b")
	await undo()
	ck(kind + ": un Ctrl+Z devuelve el texto", ic._read(l, "path_text_content") == "Hola curva" and is_instance_valid(l) and l.is_inside_tree(), ic._read(l, "path_text_content"))
	K.api.redo(); await K.frames(5)
	ck(kind + ": rehacer", ic._read(l, "path_text_content") == "vgr b")
	K.api.select([l]); await K.frames(3)
	await key(KEY_ENTER)
	ck(kind + ": Intro sobre el texto lo edita", ATE.current() != null)
	if ATE.current():
		await type("zz")
		await key(KEY_ESCAPE)
	ck(kind + ": Esc lo deja como estaba", ATE.current() == null and ic._read(l, "path_text_content") == "vgr b", ic._read(l, "path_text_content"))
	if tag.begins_with("smart"):
		await click(on_text(l), MOUSE_BUTTON_RIGHT)
		ck(kind + ": tarjeta del texto con «Editar texto»", has_btn("edit_attached_text") and has_btn("release_text_on_path") and card().ctx["kind"] == "path_text", card().action_ids if card() else "")
		if kind == "Bézier": await K.shot("tarjeta_texto")
		if has_btn("edit_attached_text"): (card().find_child("A_edit_attached_text", true, false) as Button).pressed.emit()
		await K.frames(4)
		ck(kind + ": y abre el editor", ATE.current() != null)
		await click(ab.global_position + Vector2(20, 20))
		ck(kind + ": clic fuera termina", ATE.current() == null)
func area(ab) -> void:
	var o: Vector2 = ab.global_position + Vector2(400, 560)
	var p = K.api.add_ellipse(o, Vector2(240, 200), "Forma")
	var t = K.api.add_text(o + Vector2(260, 0), "uno dos tres", 18, Color.RED)
	await K.frames(3)
	K.api.select([t, p]); await K.frames(3)
	ContextMenuActions.execute("text_in_shape", K.canvas); await K.frames(5)
	ck("forma: texto dentro con su color y tamaño", TIS.is_area_text(p) and int(TIS.params(p)["font_size"]) == 18 and not t.visible and Color.from_string(str(TIS.params(p)["color"]), Color.BLACK).is_equal_approx(Color.RED))
	await undo()
	ck("forma: se deshace en un paso", not TIS.is_area_text(p) and t.visible and p.get_node_or_null("_TextInShapeRender") == null)
	K.api.redo(); await K.frames(5)
	ck("forma: rehacer", TIS.is_area_text(p) and p.get_node_or_null("_TextInShapeRender") != null)
	K.api.select([]); await K.frames(3)
	await click(K.canvas.get_current_tool()._global_rect(p).get_center(), MOUSE_BUTTON_LEFT, 2)
	var ed = ATE.current()
	ck("forma: doble clic abre el editor", ed != null)
	if ed:
		await type("hola")
		await key(KEY_ENTER, 0, true)
		await type("mundo")
		await K.shot("editor_%s_forma" % tag.strip_edges().trim_suffix(":"))
		await key(KEY_ENTER)
	ck("forma: dos líneas escritas", TIS.params(p)["text"] == "hola\nmundo", TIS.params(p)["text"])
	await undo()
	ck("forma: Ctrl+Z", TIS.params(p)["text"] == "uno dos tres")
	K.api.redo(); await K.frames(4)
	# texto propio de una figura (documentos anteriores)
	var q = K.api.add_ellipse(o + Vector2(-300, 0), Vector2(160, 160), "Anillo")
	await K.frames(3)
	K.api.select([q]); ContextMenuActions.execute("universal_text_on_path", K.canvas); await K.frames(4)
	ck("figura sola: texto en su contorno", TOP.is_path_text(q))
	await key(KEY_ENTER)
	if ATE.current():
		await type("anillo"); await key(KEY_ENTER)
	ck("figura sola: se edita", TOP.params(q)["text"] == "anillo", TOP.params(q)["text"])
	var data: Dictionary = VX.collect(ab)
	var letras: int = data["items"].filter(func(it): return it.get("nonzero_glyphs", false)).size()
	ck("exportar: salen las letras de los dos", letras >= 2, letras)
	var abs: Array = await K.save_reload("texto_" + tag.left(5).strip_edges())
	await K.frames(6)
	var a := 0; var b := 0; var c := 0
	for n in abs[0].find_children("*", "", true, false):
		if TIS.is_area_text(n) and TIS.params(n)["text"] == "hola\nmundo" and n.get_node_or_null("_TextInShapeRender") and not n.get_node("_TextInShapeRender")._lines.is_empty(): a += 1
		if TOP.is_path_text(n) and TOP.params(n)["text"] == "anillo" and n.get_node_or_null("_TextOnPathRender") and not n.get_node("_TextOnPathRender")._glyphs.is_empty(): b += 1
		if ATE.kind_of(n) == "linked": c += 1
	ck("guardar y abrir conserva los tres tipos", a == 1 and b == 1 and c == 3, [a, b, c])
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://attached_text")
	var solo := OS.get_environment("SOLO_GESTOS")
	if not await K.boot("smart"): quit(1); return
	ATE = load("res://script_gdscript/text/attached_text_editor.gd")
	TIS = load("res://script_gdscript/text/text_in_shape.gd")
	TOP = load("res://script_gdscript/text/text_on_path.gd")
	TPH = load("res://script_gdscript/tools/move/text_path_handles.gd")
	VX = load("res://script_gdscript/system/vector_export.gd")
	for mode in (solo.split(",") if solo != "" else PackedStringArray(["smart", "modern", "professional"])):
		tag = mode + ": "
		root.get_node("GlobalUI").set_ui_mode(mode); await K.frames(15)
		var ab: Node2D = await K.artboard(Vector2(1100, 820), "P " + mode)
		await K.look_at(ab)
		K.canvas.switch_tool("move"); await K.frames(5)
		var i := 0
		for kind in ["Bézier", "pincel", "polígono"]:
			await pair(ab, kind, i); i += 1
		await area(ab)
		for p in K.cont.get_children():
			if p.is_in_group("artboards"): K.cont.remove_child(p); p.free()
	print("RESULT: ", "OK" if K.fails == 0 else "FAIL %d" % K.fails)
	quit(1 if K.fails else 0)
