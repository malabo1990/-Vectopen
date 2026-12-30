## Clic derecho ▸ «Desplazar trazado…» y «Recortar trazados», con el RATÓN, en
## los tres modos (en Smart, iconos de la tarjeta rápida).
extends "res://test/e2e/ui_path_tools_e2e.gd"

func rclick(p: Vector2) -> void:
	await move(p)
	ev(p, 2, true)
	await K.frames(2)
	ev(p, 2, false)
	await K.frames(12)

## [botón, menú, índice] de una entrada visible con ese texto.
func entry(text: String) -> Array:
	for l in root.find_children("*", "", true, false):
		if l is Control and "text" in l and String(l.text) == text and l.is_visible_in_tree():
			var b: Node = l
			while b and not b is BaseButton:
				b = b.get_parent()
			if b:
				return [b]
	for m in root.find_children("*", "PopupMenu", true, false):
		for i in m.item_count:
			if m.visible and m.get_item_text(i) == text:
				return [null, m, i]
	return []

func choose(node: Node2D, at: Vector2, text: String, shot: String) -> void:
	api.select([])
	await K.frames(4)
	await rclick(at)
	K.check("el clic derecho selecciona la figura", api.selection() == [node], str(api.selection()))
	var qa := ctl("A_offset_path" if text.begins_with("Desplazar") else "A_trim_paths" if text.begins_with("Recortar") else "A_smart_fill" if text.begins_with("Relleno") else "A_smooth_options")   # Smart: icono en la tarjeta
	var e := [qa] if qa else entry(text)
	K.check("«%s» está en el clic derecho" % text, not e.is_empty())
	await K.shot(shot)
	if e.is_empty():
		return
	if e[0]:
		var p: Node = e[0].get_parent()
		while p and not p is ScrollContainer:
			p = p.get_parent()
		if p:
			(p as ScrollContainer).ensure_control_visible(e[0])
			await K.frames(3)
		await click((e[0] as Control).get_global_rect().get_center())
	else:   # Pro: menú nativo, con el teclado
		(e[1] as PopupMenu).set_focused_item(e[2])
		await key(KEY_ENTER)
	await K.frames(14)

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://ui_path_menu")
	K.check("arranque", await K.boot("smart"))
	api = K.api
	ab = await K.artboard(Vector2(1000, 700), "Menú")
	await K.look_at(ab)
	root.get_node("PerformanceManager").set_idle_render(false)
	var r: Node2D = api.add_rect(Vector2(500, 300), Vector2(200, 140))
	r.set("fill_color", Color("f59e0b"))
	var at := scr(Vector2(500, 300))
	await choose(r, at, "Desplazar trazado…", "1_menu")
	K.check("abre Desplazar con la figura elegida", ctl("Distance") != null and ctl("OffsetMake") != null and not (ctl("OffsetMake") as Button).disabled)
	await K.shot("2_desplazar")
	await choose(r, scr(Vector2(500, 300)), "Recortar trazados", "3_menu")
	K.check("queda puesta la herramienta Recortar", K.canvas.current_tool != null and String(K.canvas.current_tool.get_script().resource_path).ends_with("trim_tool.gd"))
	await K.shot("4_recortar")
	K.canvas.switch_tool("move")
	await K.frames(6)
	await choose(r, scr(Vector2(500, 300)), "Relleno inteligente", "5_menu")
	K.check("queda puesto el cubo", K.canvas.current_tool != null and String(K.canvas.current_tool.get_script().resource_path).ends_with("smart_fill_tool.gd"))
	K.check("con su panel", ctl("Kinds") != null)
	print("RESULT: ", "PASS" if K.fails == 0 else "FAIL")
	quit(0 if K.fails == 0 else 1)
