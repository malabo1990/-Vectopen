## AUDITORÍA del contenedor: todo lo que se le puede hacer, con deshacer y
## rehacer exactos. (2026-12-23)
extends SceneTree
const AL = preload("res://script_gdscript/shapes/auto_layout.gd")
var K
var ic
var cc
var hm
func _init() -> void:
	_run.call_deferred()
	create_timer(170.0).timeout.connect(func() -> void: print("RESULT: TIMEOUT"); quit(2))
func send(e: InputEvent) -> void:
	Input.parse_input_event(e)
	Input.flush_buffered_events()
func mouse(at: Vector2, held: bool) -> void:
	if not held: Input.warp_mouse(at)
	var m := InputEventMouseMotion.new()
	m.position = at; m.global_position = at; m.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	send(m)
	await process_frame
func btn(at: Vector2, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT; e.pressed = down; e.position = at; e.global_position = at
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	send(e)
	await process_frame
## Oculta el panel que tape el punto (y lo dice).
func clear_over(at: Vector2) -> Array:
	var hc = root.gui_get_hovered_control()
	var out: Array = []
	if hc != null and "CanvasLayer" in String(hc.get_path()):
		print("INFO tapado por ", String(hc.get_path()).right(110))
		for l in root.find_children("*", "CanvasLayer", true, false):
			if l.visible and l.is_ancestor_of(hc): l.visible = false; out.append(l)
		await mouse(at + Vector2(2, 0), false)
		await mouse(at, false)
		await K.frames(4)
	return out
func depth() -> int:
	return (hm._undo_redo.undo_stack as Array).size()
func state(g) -> String:
	var out := [str(AL.outer_box(g).position.snappedf(0.1)), str(AL.outer_box(g).size.snappedf(0.1)), str(AL.background(g) != null)]
	for it in AL.items(g):
		var b: Rect2 = AL.box(it)
		out.append(str(b.position.snappedf(0.1)) + str(b.size.snappedf(0.1)))
	return " ".join(out)
func rows(g) -> int:
	var ys := {}
	for it in AL.items(g): ys[roundi(AL.box(it).position.y)] = true
	return ys.size()
func first_row(g) -> int:
	var y: float = AL.box(AL.items(g)[0]).position.y
	return AL.items(g).filter(func(n): return absf(AL.box(n).position.y - y) < 1.0).size()
func scr(p: Vector2) -> Vector2:
	return K.canvas.get_viewport().get_canvas_transform() * p
## Arrastra el tirador `h` de la caja de selección `d` px de documento.
func pull(g, h: String, d: Vector2) -> void:
	var bg = AL.background(g)
	var b: Rect2 = AL.box(bg) if bg else AL.items_box(g)
	var at := b.get_center()
	if "r" in h: at.x = b.end.x
	if "l" in h: at.x = b.position.x
	if h[0] == "b": at.y = b.end.y
	if h[0] == "t": at.y = b.position.y
	var from := scr(g.to_global(at))
	var z: float = K.canvas.get_viewport().get_canvas_transform().get_scale().x
	await create_timer(0.45).timeout
	await mouse(from, false)
	await K.frames(4)
	var hid := await clear_over(from)
	await btn(from, true)
	for i in range(1, 9): await mouse(from + d * z * i / 8.0, true)
	await btn(from + d * z, false)
	for l in hid: l.visible = true
	await K.frames(5)
func full(g) -> String:
	if not is_instance_valid(g) or not g.is_inside_tree(): return "(fuera)"
	return state(g) + " " + str((g as Node2D).global_position.snappedf(0.1)) + str(snappedf(g.rotation, 0.001)) + str(AL.params(g)["gap"]) + " " + " ".join(AL.items(g).map(func(n): return String(n.name)))
## Hace `act`, espera un cambio y UN paso; deshace y rehace.
func op(tag: String, g, act: Callable, changes := true) -> void:
	await K.frames(3)
	var s0 := full(g)
	var d0 := depth()
	await act.call()
	await K.frames(5)
	var s1 := full(g)
	var n := depth() - d0
	if changes: K.check(tag + ": cambia, un paso", s1 != s0 and n == 1, "pasos %d%s" % [n, " SIN CAMBIO" if s1 == s0 else ""])
	K.check(tag + ": bien colocado", placed_ok(g))
	for i in n: hm.undo(); await K.frames(3)
	await K.frames(3)
	K.check(tag + ": deshacer", full(g) == s0, "" if full(g) == s0 else "\n   antes " + s0 + "\n   ahora " + full(g))
	for i in n: hm.redo(); await K.frames(3)
	await K.frames(3)
	K.check(tag + ": rehacer", full(g) == s1, "" if full(g) == s1 else "\n   antes " + s1 + "\n   ahora " + full(g))
	for i in n: hm.undo(); await K.frames(3)
	await K.frames(3)
## Volver a colocar no mueve nada (está al día) y nada se sale del fondo.
func placed_ok(g) -> bool:
	if not is_instance_valid(g) or not g.is_inside_tree() or not AL.is_layout(g): return true
	var a := state(g)
	AL.apply(g)
	return state(g) == a
func build(lm: String, n := 6, pos := Vector2(300, 300)):
	var its: Array = []
	for i in n: its.append(K.api.add_rect(pos + Vector2((i % 3) * 90, (i / 3) * 90), Vector2(50 + 8 * i, 60), 0.0, "E%d" % i))
	var g = K.api.make_layout(its, {"mode": lm, "gap": 20.0, "padding": 40.0, "wrap_width": 260.0})
	K.api.select([g]); ic.apply("fill_color", Color(0.85, 0.9, 1.0))
	return g
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://lay_audit")
	if not await K.boot("smart"):
		quit(1); return
	var api = K.api
	ic = root.get_node("InspectorCore"); hm = root.get_node("HistoryManager")
	root.get_node("PerformanceManager").set_idle_render(false)
	var only := OS.get_environment("SOLO_GESTOS")
	for lm in (Array(only.split(",")) if only != "" else ["wrap", "grid", "row", "column"]):
		var ab = await K.artboard(Vector2(1200, 900), "A " + lm)
		await K.look_at(ab)
		var g = build(lm)
		K.canvas.switch_tool("move")
		await K.frames(4)
		var mt = K.canvas.current_tool
		var its := AL.items(g)
		var sel := func(l: Array) -> void: api.select(l); await K.frames(4)
		# ajustes que cambian el tamaño de los elementos
		await sel.call([g])
		for pv in [["layout_cross", "stretch"], ["layout_cross", "center"], ["layout_align", "end"], ["layout_align", "space-between"], ["layout_reverse", true], ["layout_gap", 33.0], ["layout_padding", 12.0], ["layout_mode", "column" if lm != "column" else "row"], ["layout_mode", "grid" if lm != "grid" else "wrap"], ["width", 620.0], ["height", 680.0], ["pos_x", 77.0], ["rotation", 20.0]]:
			await op("%s %s=%s" % [lm, pv[0], pv[1]], g, func() -> void: ic.apply(pv[0], pv[1]), not (pv[0] in ["layout_align", "layout_cross"]))
		# con ancho propio + cada ajuste
		ic.apply("width", 640.0); ic.apply("height", 420.0); await K.frames(3)
		for pv in [["layout_cross", "stretch"], ["layout_align", "end"], ["layout_align", "space-evenly"], ["layout_cross", "end"], ["layout_padding", 70.0], ["layout_mode", "row" if lm != "row" else "grid"]]:
			await op("%s con tamaño propio %s=%s" % [lm, pv[0], pv[1]], g, func() -> void: ic.apply(pv[0], pv[1]), false)
		# ajustes de un elemento
		await sel.call([its[1]])
		for pv in [["layout_item_fill", true], ["layout_item_grow", 2.0], ["layout_item_min", 120.0], ["layout_item_max", 30.0], ["layout_item_margin", 15.0], ["layout_item_align_self", "stretch"], ["layout_item_col_span", 2.0], ["layout_item_row_span", 2.0], ["layout_item_absolute", true], ["width", 130.0], ["height", 100.0], ["rotation", 30.0]]:
			await op("%s elemento %s=%s" % [lm, pv[0], pv[1]], g, func() -> void: ic.apply(pv[0], pv[1]), false)
		# operaciones
		await op(lm + " borrar elemento", g, func() -> void: await sel.call([its[1]]); mt.delete_selected())
		await op(lm + " duplicar elemento", g, func() -> void: await sel.call([its[1]]); mt.duplicate_selected())
		await op(lm + " ocultar elemento", g, func() -> void: await sel.call([its[1]]); ic.apply("visible", false))
		await op(lm + " mover el contenedor", g, func() -> void: await sel.call([g]); mt.nudge_selected(Vector2(1, 0), true))
		await op(lm + " tirador del elemento", g, func() -> void:
			await sel.call([its[2]])
			var b: Rect2 = AL.box(its[2])
			var a := scr(g.to_global(Vector2(b.end.x, b.get_center().y)))
			await create_timer(0.4).timeout
			await mouse(a, false); await K.frames(4)
			await btn(a, true)
			for i in range(1, 6): await mouse(a + Vector2(6 * i, 0), true)
			await btn(a + Vector2(30, 0), false))
		# arrastrar el primer elemento encima del tercero
		var ord0: Array = AL.items(g).map(func(n): return String(n.name))
		var dd := depth()
		await sel.call([its[0]])
		var b0: Rect2 = AL.box(its[0]); var b2: Rect2 = AL.box(its[2])
		var p0 := scr(g.to_global(b0.get_center())); var p2 := scr(g.to_global(b2.get_center() + b2.size * 0.3))
		await create_timer(0.4).timeout
		await mouse(p0, false); await K.frames(4)
		await btn(p0, true)
		for i in range(1, 9): await mouse(p0.lerp(p2, i / 8.0), true)
		await btn(p2, false); await K.frames(6)
		var ord1: Array = AL.items(g).map(func(n): return String(n.name))
		print("DATO %s arrastrar E0 sobre E2: %s → %s, pasos %d, sigue dentro %s, colocado %s" % [lm, ord0, ord1, depth() - dd, its[0].get_parent() == g, placed_ok(g)])
		K.check(lm + " arrastrar elemento: cambia de sitio, un paso", ord1 != ord0 and ord1.find(ord0[0]) == 2 and depth() - dd == 1 and placed_ok(g), str(ord1))
		while depth() > dd: hm.undo(); await K.frames(3)
		await K.frames(3)
		K.check(lm + " arrastrar elemento: deshacer", AL.items(g).map(func(n): return String(n.name)) == ord0, str(AL.items(g).map(func(n): return String(n.name))))
		# clic sin mover, y soltar fuera: ni cambio ni paso
		var st9 := full(g); var d9 := depth()
		await sel.call([its[0]])
		p0 = scr(g.to_global(AL.box(its[0]).get_center()))
		await create_timer(0.4).timeout
		await mouse(p0, false); await K.frames(4); await btn(p0, true)
		for i in range(1, 6): await mouse(p0 + Vector2(0, -60.0 * i), true)
		await btn(p0 + Vector2(0, -300), false); await K.frames(6)
		K.check(lm + " soltar fuera: vuelve a su sitio sin paso", full(g) == st9 and depth() == d9, "%d" % (depth() - d9))
		# estirar y quitar estirar: recuperan su tamaño
		await sel.call([g])
		var z0: Array = AL.items(g).map(func(n): return n.size)
		ic.apply("layout_cross", "stretch"); await K.frames(3)
		ic.apply("layout_cross", "start"); await K.frames(3)
		K.check(lm + " quitar «estirar» devuelve el tamaño", AL.items(g).map(func(n): return n.size) == z0)
		while depth() > d9: hm.undo(); await K.frames(3)
		# duplicar el contenedor: copia independiente
		await sel.call([g])
		var gs0 := full(g)
		var dg := depth()
		mt.duplicate_selected(); await K.frames(5)
		var c = mt.selected_shapes[0] if mt.selected_shapes.size() == 1 else null
		K.check(lm + " duplicar contenedor: es contenedor con fondo", c != null and c != g and AL.is_layout(c) and AL.background(c) != null and c.is_in_group(AL.GROUP), str(c))
		if c != null and c != g:
			ic.apply("layout_gap", 55.0); ic.apply("width", 500.0); await K.frames(3)
			K.check(lm + " la copia no cambia el original", full(g) == gs0)
		while depth() > dg: hm.undo(); await K.frames(2)
		# copiar y pegar
		await sel.call([g]); mt.copy_selected(); mt.paste_clipboard(); await K.frames(6)
		var pg = mt.selected_shapes[0] if mt.selected_shapes.size() == 1 else null
		K.check(lm + " pegar: contenedor vivo", pg != null and pg != g and AL.is_layout(pg) and pg.is_in_group(AL.GROUP) and AL.items(pg).size() == AL.items(g).size(), str(pg))
		while depth() > dg: hm.undo(); await K.frames(2)
		# contenedor dentro de contenedor: el de fuera se recoloca
		await sel.call([g])
		var x = api.add_rect(Vector2(900, 600), Vector2(60, 60), 0.0, "X")
		var og = api.make_layout([g, x], {"mode": "row", "gap": 10.0, "padding": 20.0}); await K.frames(4)
		await sel.call([g])
		await op(lm + " anidado: ancho del de dentro", og, func() -> void: ic.apply("width", 760.0))
		await op(lm + " anidado: separación del de dentro", og, func() -> void: ic.apply("layout_gap", 48.0), false)
		await op(lm + " anidado: relleno", og, func() -> void: ic.apply("fill_color", Color.RED), false)
		# quitar contenedor
		await op(lm + " quitar contenedor", og, func() -> void: api.release_layout(og), false)
	# texto: al escribir más, el contenedor crece
	if only == "" or "text" in only or true:
		var ab2 = await K.artboard(Vector2(1200, 900), "Texto"); await K.look_at(ab2)
		var t1 = api.add_text(Vector2(300, 300), "Hola", 30); var t2 = api.add_text(Vector2(500, 300), "Mundo", 30)
		await K.frames(5)
		var tg = api.make_layout([t1, t2], {"mode": "row", "gap": 20.0, "padding": 20.0}); await K.frames(3)
		api.select([tg]); ic.apply("fill_color", Color.YELLOW); await K.frames(3)
		api.select([t1]); await K.frames(3)
		await op("texto más largo", tg, func() -> void: ic.apply("text", "Hola a todas las personas"))
		await op("texto más grande", tg, func() -> void: ic.apply("font_size", 60))
	# guardar y abrir
	for n in root.get_tree().get_nodes_in_group(AL.GROUP):
		api.select([n]); ic.apply("width", 700.0); break
	await K.frames(3)
	var bef: Array = root.get_tree().get_nodes_in_group(AL.GROUP).map(func(n): return state(n)); bef.sort()
	await K.save_reload("aud"); await K.frames(10)
	var af: Array = root.get_tree().get_nodes_in_group(AL.GROUP).filter(func(n): return not n.is_queued_for_deletion()).map(func(n): return state(n)); af.sort()
	K.check("guardar y abrir: iguales", bef == af, "" if bef == af else "\n   " + str(bef).left(900) + "\n   " + str(af).left(900))
	print("RESULT: ", K.fails)
	quit(K.fails)
