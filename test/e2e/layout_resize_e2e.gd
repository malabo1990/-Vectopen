## Arrastrar los BORDES de un contenedor cambia su ancho / alto en los cuatro
## modos (en «salto», más o menos por fila), con deshacer y rehacer. (2026-12-23)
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
func case_(tag: String, g, h: String, d: Vector2, sizes_same := true) -> void:
	var s0 := state(g)
	var o0: Rect2 = AL.outer_box(g)
	var it0: Array = AL.items(g).map(func(n): return AL.box(n).size)
	var d0 := depth()
	await pull(g, h, d)
	var o1: Rect2 = AL.outer_box(g)
	var want := o0
	if "r" in h: want.size.x += d.x
	if h == "lc" or h == "tl" or h == "bl": want.position.x += d.x; want.size.x -= d.x
	if h[0] == "b": want.size.y += d.y
	if h[0] == "t": want.position.y += d.y; want.size.y -= d.y
	K.check(tag + ": el borde sigue al ratón", o1.position.distance_to(want.position) < 2.5 and o1.size.distance_to(want.size) < 2.5, "%s → %s, esperado %s" % [o0, o1, want])
	var inside := true
	for it in AL.items(g): inside = inside and o1.grow(0.6).encloses(AL.box(it))
	K.check(tag + ": todo queda dentro", inside)
	if sizes_same:
		K.check(tag + ": los elementos no se deforman", it0 == AL.items(g).map(func(n): return AL.box(n).size))
	K.check(tag + ": un paso", depth() == d0 + 1, str(depth() - d0))
	var s1 := state(g)
	if depth() > d0:
		hm.undo(); await K.frames(4)
		K.check(tag + ": deshacer", state(g) == s0, "" if state(g) == s0 else "\n   " + s0 + "\n   " + state(g))
		hm.redo(); await K.frames(4)
		K.check(tag + ": rehacer", state(g) == s1, "" if state(g) == s1 else "\n   " + s1 + "\n   " + state(g))
	K.api.select([g]); await K.frames(3)
## Tiradores de margen y separación: lejos (≥ 17 px; se cogen a 11) de los de tamaño, giro y
## flechas, y entre sí; en salto y rejilla, columnas y filas por separado.
func handles_(tag: String, g, lm: String) -> void:
	var lh = K.canvas.current_tool._lyh
	lh.layout = g
	var pts: Dictionary = lh.points()
	var bg = AL.background(g)
	var b: Rect2 = AL.box(bg) if bg else AL.items_box(g)
	var z: float = K.canvas.get_viewport().get_canvas_transform().get_scale().x
	var others: Array = []
	for fx in [0.0, 0.5, 1.0]:
		for fy in [0.0, 0.5, 1.0]:
			if fx != 0.5 or fy != 0.5: others.append(scr(g.to_global(b.position + b.size * Vector2(fx, fy))))
	others.append(scr(g.to_global(Vector2(b.end.x, b.get_center().y))) + Vector2(41, 0))
	others.append(scr(g.to_global(Vector2(b.get_center().x, b.end.y))) + Vector2(0, 41))
	var least := 9999.0
	var who := ""
	for k in pts:
		for q in others:
			var dd: float = scr(pts[k]).distance_to(q)
			if dd < least: least = dd; who = k
		for k2 in pts:
			if k2 != k and scr(pts[k]).distance_to(scr(pts[k2])) < least: least = scr(pts[k]).distance_to(scr(pts[k2])); who = k + "/" + k2
	K.check(tag + ": tiradores separados", least >= 17.0, "%.1f px, %s" % [least, who])
	if not lm in ["wrap", "grid"]: return
	for kk in [["col_gap", "gap", Vector2(12, 0)], ["row_gap", "row_gap", Vector2(0, 14)]]:
		if not pts.has(kk[0]):
			K.check(tag + ": tirador " + kk[0], false); continue
		var p0 := AL.params(g)
		var c0: float = p0["gap"]; var r0: float = AL.effective_row_gap(p0)
		var d0 := depth()
		var from := scr(lh.points()[kk[0]])
		await create_timer(0.45).timeout
		await mouse(from, false); await K.frames(4)
		var hid := await clear_over(from)
		await btn(from, true)
		for i in range(1, 5): await mouse(from + kk[2] * z * i / 4.0, true)
		await btn(from + kk[2] * z, false)
		for l in hid: l.visible = true
		await K.frames(4)
		var p1 := AL.params(g)
		var dc: float = p1["gap"] - c0; var dr: float = AL.effective_row_gap(p1) - r0
		K.check(tag + " " + kk[0] + ": solo cambia la suya", (absf(dc - 12) < 1.6 and dr == 0.0) if kk[0] == "col_gap" else (absf(dr - 14) < 1.6 and dc == 0.0), "columnas %+.1f filas %+.1f" % [dc, dr])
		K.check(tag + " " + kk[0] + ": un paso", depth() == d0 + 1)
		hm.undo(); await K.frames(3)
		K.check(tag + " " + kk[0] + ": deshacer", AL.params(g)["gap"] == c0 and AL.effective_row_gap(AL.params(g)) == r0)
		K.api.select([g]); await K.frames(3); lh.layout = g
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://lay_resize")
	var only := OS.get_environment("SOLO_GESTOS")
	for mode in (Array(only.split(",")) if only != "" else ["smart", "modern", "professional"]):
		if not await K.boot(mode):
			quit(1); return
		var api = K.api
		ic = root.get_node("InspectorCore"); hm = root.get_node("HistoryManager")
		root.get_node("PerformanceManager").set_idle_render(false)
		for lm in ["wrap", "grid", "row", "column"]:
			for with_bg in [true, false]:
				var tag: String = "%s %s %s" % [mode, lm, "con fondo" if with_bg else "sin fondo"]
				var ab = await K.artboard(Vector2(1200, 900), tag)
				var its: Array = []
				for i in 6: its.append(api.add_rect(Vector2(300 + (i % 3) * 90, 300 + (i / 3) * 90), Vector2(70, 60), 0.0, "E%d" % i))
				var g = api.make_layout(its, {"mode": lm, "gap": 20.0, "padding": 40.0, "wrap_width": 260.0})
				await K.look_at(ab)
				await K.frames(4)
				K.canvas.switch_tool("move")
				if with_bg:
					api.select([g]); await K.frames(2)
					ic.apply("fill_color", Color(0.85, 0.9, 1.0))
				api.select([g])
				await K.frames(6)
				await handles_(tag, g, lm)
				var r0 := first_row(g)
				await case_(tag + " derecha", g, "rc", Vector2(120, 0))
				if lm == "wrap":
					K.check(tag + ": más ancho, más por fila", first_row(g) > r0 and is_equal_approx(AL.params(g)["wrap_width"], AL.outer_box(g).size.x - 80.0), "%d → %d" % [r0, first_row(g)])
				if not with_bg: continue
				await case_(tag + " abajo", g, "bc", Vector2(0, 80))
				await case_(tag + " izquierda", g, "lc", Vector2(-60, 0))
				await case_(tag + " esquina", g, "br", Vector2(40, 30))
				await K.shot((mode + "_" + lm))
				# encoger mucho: se para en el contenido
				var top: float = AL.outer_box(g).position.x
				await pull(g, "rc", Vector2(-AL.outer_box(g).size.x + 30, 0))
				var oo: Rect2 = AL.outer_box(g)
				var ok := absf(oo.position.x - top) < 1.0
				for it in AL.items(g): ok = ok and oo.grow(0.6).encloses(AL.box(it))
				K.check(tag + ": al encoger de más, el contenido no se sale", ok, str(oo))
				if lm == "wrap": K.check(tag + ": una por fila", rows(g) == 6, str(rows(g)))
				# botón Automático: vuelve a ajustarse, y se deshace
				var sa := state(g)
				ic.apply("layout_auto", true); await K.frames(3)
				K.check(tag + ": Automático", AL.read_prop(g, "layout_auto") == true)
				hm.undo(); await K.frames(3)
				K.check(tag + ": deshacer Automático", state(g) == sa, "" if state(g) == sa else "\n   " + sa + "\n   " + state(g))
				# estirar: los elementos llenan el hueco y al deshacer recuperan su tamaño
				if lm != "wrap":
					ic.apply("layout_cross", "stretch"); await K.frames(3)
					await case_(tag + " estirando", g, "br", Vector2(150, 90), false)
	print("RESULT: ", K.fails)
	quit(K.fails)
