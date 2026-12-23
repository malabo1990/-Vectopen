## Recorrido con RATÓN: texto en curva, máscara, 3D y soltar, por la interfaz
## (acceso rápido, menú contextual y Capas) en cada estado. (2026-12-23)
extends "res://test/e2e/mask_blend_release_e2e.gd"
const MODO := "smart"
var sm
var ls
func nombre(b: Button) -> String:
	if b.text != "": return b.text
	for l in b.find_children("*", "Label", true, false): return l.text
	return b.tooltip_text if b.tooltip_text != "" else String(b.name)
## Lo que se ofrece ahora mismo: {texto o acción: dónde pulsar}
func ofrece() -> Dictionary:
	var out := {}
	if card() and card().is_visible_in_tree():
		for b in card().find_children("A_*", "Button", true, false):
			if b.is_visible_in_tree(): out[String(b.name).trim_prefix("A_")] = b
	var cont: Array = root.find_children("*", "Popup", true, false) + root.find_children("*ontext*enu*", "", true, false) + root.find_children("*lickrig*", "", true, false) + root.find_children("*ool_in_mouse*", "", true, false)
	for c in cont:
		if not c.visible: continue
		if c is PopupMenu:
			for i in c.item_count:
				if not c.is_item_separator(i): out[c.get_item_text(i)] = [c, i]
		else:
			for b in c.find_children("*", "Button", true, false):
				if b.is_visible_in_tree(): out[nombre(b)] = b
	return out
func pulsa(o: Dictionary, nombres: Array) -> bool:
	for n in nombres:
		if not o.has(n): continue
		if o[n] is Array:
			var pm: PopupMenu = o[n][0]
			pm.id_pressed.emit(pm.get_item_id(o[n][1])); pm.index_pressed.emit(o[n][1]); pm.hide()
		else:
			var b: Button = o[n]
			var p: Vector2 = b.get_global_rect().get_center()
			if b.get_window() != root: p += Vector2(b.get_window().position)
			for d in [0, 1, 2]:
				var e: InputEventMouse = InputEventMouseMotion.new() if d == 0 else InputEventMouseButton.new()
				e.position = p; e.global_position = p
				if d == 0: Input.warp_mouse(p)
				else:
					e.button_index = MOUSE_BUTTON_LEFT; e.pressed = d == 1; e.button_mask = 1 if d == 1 else 0
				send(e); await K.frames(2)
		await K.frames(12)
		return true
	return false
func cierra() -> void:
	if card(): card().close()
	await key(KEY_ESCAPE)
	for w in root.find_children("*", "Popup", true, false): if w.visible: w.hide()
	await K.frames(4)
## Clic derecho real en `at` con `quien` elegido.
func menu(n: String, quien: Node2D, at: Vector2) -> Dictionary:
	await cierra()
	K.api.select([quien]); await create_timer(0.3).timeout
	await click(at, MOUSE_BUTTON_RIGHT); await create_timer(0.4).timeout
	var o := ofrece()
	print("UI ", n, " | ", o.keys(), " | sel ", sm.get_selected().map(func(x): return String(x.name)))
	await K.shot(n.replace(" ", "_"))
	return o
const N3D := ["make_blend_3d", "Fusión 3D Falso / Interpolación"]
const SEP := ["release_text_on_path", "Separar texto del trazado"]
const QF := ["release_blend", "Quitar fusión (conserva los originales)"]
func tiene(o: Dictionary, l: Array) -> bool: return l.any(func(x): return o.has(x))
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://tour")
	if not await K.boot(MODO): quit(1); return
	ic = root.get_node("InspectorCore"); sm = root.get_node("SelectionManager")
	OB = load("res://script_gdscript/shapes/object_brush.gd"); TPH = load("res://script_gdscript/tools/move/text_path_handles.gd")
	var BL = load("res://script_gdscript/shapes/blend.gd"); var MM = load("res://script_gdscript/shapes/mask_mode.gd")
	var P = load("res://script_gdscript/shapes/patterns.gd")
	var ab: Node2D = await K.artboard(Vector2(900, 700), "T")
	await K.look_at(ab); K.canvas.switch_tool("move"); await K.frames(10)
	var a = await nuevo(ab, 250, 300, "TITULO")
	ic._write(a[1], "font_weight", 900); ic._write(a[1], "stroke_width", 8.0); ic._write(a[1], "stroke_color", Color.BLACK); ic._write(a[1], "fill_color", Color.WHITE); await K.frames(6)
	var l: Line2D = a[0]; var t: Node2D = a[1]
	await click(on_text(l)); ck("un clic elige el texto en curva", sm.get_selected() == [l], sm.get_selected())
	var o := await menu("1 texto en curva", l, on_text(l))
	ck("menú: 3D, separar, editar y curvas", tiene(o, N3D) and tiene(o, SEP) and (o.has("edit_attached_text") or o.has("Editar texto")))
	ck("menú: nada de pincel", not o.has("Convertir trazo en contorno") and not o.has("Texto en trazado (Path)") and not o.has("Contornear trazo"))
	await cierra()
	# máscara desde Capas
	var r = K.api.add_rect(ab.to_local(caja(l).get_center()), Vector2(130, 200)); ic._write(r, "fill_color", Color.RED); await K.frames(3)
	r.reparent(l, true); await create_timer(0.8).timeout
	var lsn: Node = null
	for x in root.find_children("*", "Tree", true, false):
		var p: Node = x
		while p and not p.has_method("sincronizar_arbol_completo"): p = p.get_parent()
		if p and p.layer_tree == x: lsn = p; break
	if lsn and lsn is Control and not lsn.is_visible_in_tree():
		var c: Node = lsn
		while c and c != root:
			if "visible" in c: c.visible = true
			c = c.get_parent()
	await K.frames(10)
	var tree: Tree = lsn.layer_tree
	var it: TreeItem = lsn._node_to_item_map.get(l)
	ck("Capas: fila del texto", it != null)
	var im: Image
	if it:
		tree.scroll_to_item(it); await K.frames(4)
		var y := tree.get_item_area_rect(it).get_center().y - tree.get_scroll().y
		var at := Vector2(-1, 0)
		for x in range(int(tree.size.x) - 2, 0, -1):
			if tree.get_button_id_at_position(Vector2(x, y)) == 3: at = tree.get_global_rect().position + Vector2(x - 6, y); break
		ck("Capas: botón de máscara", at.x > 0)
		for m in [["fill", 0], ["stroke", 0], ["both", 0]]:
			for d in [0, 1, 2]:
				var e: InputEventMouse = InputEventMouseMotion.new() if d == 0 else InputEventMouseButton.new()
				e.position = at; e.global_position = at
				if d == 0: Input.warp_mouse(at)
				else: e.button_index = MOUSE_BUTTON_RIGHT; e.pressed = d == 1; e.button_mask = 2 if d == 1 else 0
				send(e); await K.frames(2)
			await K.frames(8)
			var mp = root.get_node_or_null("MaskPicker")
			ck("Capas: clic derecho abre los tipos (%s)" % m[0], mp != null)
			if mp == null: print("NOTA sobre ", root.gui_get_hovered_control(), " árbol ", tree.get_path(), " en ", at, " ids ", tree.get_button_id_at_position(tree.get_local_mouse_position())); await K.shot("sin_selector"); break
			var b: Button = mp.find_child("Mask_" + m[0], true, false)
			ck("Capas: «%s» se puede elegir" % m[0], b != null and not b.disabled)
			if m[0] == "both": await K.shot("mascara_tipos")
			b.pressed.emit(); await K.frames(10)
			ck("Capas: queda en «%s»" % m[0], MM.mode_of(l) == m[0], MM.mode_of(l))
			await K.shot("mascara_" + m[0])
	MM.apply(l, "fill"); await K.frames(4)
	o = await menu("2 texto máscara", l, on_text(l))
	ck("texto máscara: ofrece 3D", tiene(o, N3D)); await pulsa(o, N3D)
	var g: Node2D = l.get_parent()
	ck("texto máscara: el 3D se crea desde el menú", BL.is_blend(g))
	ck("Capas: el texto original no vuelve a salir tras el 3D", lsn._node_to_item_map.get(t) == null and lsn._node_to_item_map.get(l) != null)
	await K.shot("tras_3d")
	o = await menu("3 fusión 3D", g, on_text(l)); ck("fusión: ofrece quitarla", tiene(o, QF))
	o = await menu("4 texto dentro de la fusión", l, on_text(l)); ck("texto en la fusión: ofrece quitarla", tiene(o, QF))
	K.api.release_text_on_path(l); await K.frames(8); await K.shot("tras_separar")
	o = await menu("5 texto suelto en la fusión", t, caja(t).get_center()); ck("suelto en la fusión: ofrece quitarla", tiene(o, QF)); await pulsa(o, QF)
	ck("quitar fusión: el texto sigue, elegido y con su máscara", t.is_inside_tree() and t.get_parent() == ab and sm.get_selected() == [t] and r.get_parent() == t and not g.is_inside_tree(), sm.get_selected())
	o = await menu("6 texto suelto", t, caja(t).get_center()); ck("suelto: ofrece 3D otra vez", tiene(o, N3D)); await pulsa(o, N3D)
	ck("suelto: el 3D se crea otra vez", BL.is_blend(t.get_parent()))
	o = await menu("7 hijo", r, caja(t).get_center())
	# separar desde el menú y convertir en curvas
	var c2 = await nuevo(ab, 520, 600, "CURVAS")
	o = await menu("8 otro texto en curva", c2[0], on_text(c2[0])); await pulsa(o, SEP)
	ck("separar desde el menú", c2[1].visible and sm.get_selected() == [c2[1]], sm.get_selected())
	await undo(); K.api.select([c2[0]]); await K.frames(4)
	ContextMenuActions.execute("text_to_curves", K.canvas); await K.frames(6)
	var gc: Node2D = sm.get_selected()[0] if not sm.get_selected().is_empty() else null
	ck("a curvas: grupo con sus letras y sin texto oculto suelto", gc != null and gc.get_child_count() >= 6 and not c2[0].is_inside_tree() and not c2[1].is_inside_tree(), gc)
	await undo(); ck("a curvas: Ctrl+Z", c2[0].is_inside_tree() and c2[1].is_inside_tree() and not c2[1].visible and ic.path_text_source(c2[0]) == c2[1])
	await cierra(); K.api.select([]); await K.shot("final")
	print("RESULT: ", "OK" if K.fails == 0 else "FAIL %d" % K.fails); quit(1 if K.fails else 0)
