## Contenedor: relleno y trazo elegidos desde los selectores se VEN (también
## partiendo de transparente / grosor 0) y los tiradores de margen derecho e
## inferior siguen al ratón. En los tres modos. (2026-12-22)
extends SceneTree
const AL = preload("res://script_gdscript/shapes/auto_layout.gd")
var K
func _init() -> void:
	_run.call_deferred()
	create_timer(170.0).timeout.connect(func() -> void: print("RESULT: TIMEOUT"); quit(2))
func send(e: InputEvent) -> void:
	Input.parse_input_event(e)
	Input.flush_buffered_events()
func mouse(at: Vector2, held: bool) -> void:
	if not held: Input.warp_mouse(at)   # con el botón pulsado, el sistema mandaría un movimiento SIN botón
	var m := InputEventMouseMotion.new()
	m.position = at; m.global_position = at; m.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	m.ctrl_pressed = _mod == KEY_CTRL; m.shift_pressed = _mod == KEY_SHIFT
	send(m)
	await process_frame
func btn(at: Vector2, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT; e.pressed = down; e.position = at; e.global_position = at
	e.ctrl_pressed = _mod == KEY_CTRL; e.shift_pressed = _mod == KEY_SHIFT
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	send(e)
	await process_frame
func drag(a: Vector2, b: Vector2) -> void:
	await create_timer(0.55).timeout
	await mouse(a, false)
	await K.frames(6)
	await btn(a, true)
	for i in range(1, 9): await mouse(a.lerp(b, i / 8.0), true)
	await btn(b, false)
	await K.frames(4)
func hold(k: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = k; e.physical_keycode = k; e.pressed = down
	e.ctrl_pressed = down and k == KEY_CTRL; e.shift_pressed = down and k == KEY_SHIFT
	_mod = k if down else KEY_NONE
	send(e)
	await process_frame
var _mod: Key = KEY_NONE
func hide_over(at: Vector2) -> Array:
	await mouse(at, false)
	await K.frames(3)
	var hc = root.gui_get_hovered_control()
	var out: Array = []
	if hc != null and "CanvasLayer" in String(hc.get_path()):
		for l in root.find_children("*", "CanvasLayer", true, false):
			if l.visible and l.is_ancestor_of(hc): l.visible = false; out.append(l)
	return out
## Mayús+arrastrar = grosor · Ctrl+margen = los cuatro iguales · selector real
func gestures(g, ab, tag: String) -> void:
	var api = K.api
	var ic = root.get_node("InspectorCore")
	var pads := func() -> Array:
		var p: Dictionary = AL.params(g)
		return [p["pad_left"], p["pad_right"], p["pad_top"], p["pad_bottom"]]
	AL.write_prop(g, "layout_pad_individual", true)
	var i0 := 0
	for s in ["left", "right", "top", "bottom"]:
		AL.write_prop(g, "layout_pad_" + s, 40.0 + i0 * 10.0); i0 += 1
	api.select([g])
	await K.look_at(ab)
	await K.frames(4)
	var h = K.canvas.current_tool._lyh
	h.layout = g
	var ct: Transform2D = K.canvas.get_viewport().get_canvas_transform()
	var z: float = ct.get_scale().x
	var from: Vector2 = ct * (h.points()["pad_right"] as Vector2)
	var hidden: Array = await hide_over(from)
	await hold(KEY_CTRL, true)
	await drag(from, from + Vector2(30.0 * z, 0))
	await hold(KEY_CTRL, false)
	var v: Array = pads.call()
	K.check(tag + "Ctrl + margen: los cuatro iguales", v[0] == v[1] and v[1] == v[2] and v[2] == v[3] and v[1] > 55.0, str(v))
	api.undo()
	await K.frames(3)
	K.check(tag + "un deshacer devuelve los cuatro", pads.call() == [40.0, 50.0, 60.0, 70.0], str(pads.call()))
	api.select([g])
	await K.frames(3)
	from = ct * (h.points()["pad_right"] as Vector2)
	await drag(from, from + Vector2(15.0 * z, 0))
	v = pads.call()
	K.check(tag + "sin Ctrl: solo ese lado", v[0] == 40.0 and v[2] == 60.0 and v[3] == 70.0 and v[1] > 70.0, str(v))
	api.undo()
	# grosor del trazo
	ic.apply("stroke_width", 0.0)
	await K.frames(3)
	for start in [0.0, 6.0]:
		ic.apply("stroke_width", start)
		api.select([g])
		await K.frames(3)
		var o: Rect2 = h._geom()["outer"]
		var item0: Rect2 = AL.box(AL.items(g)[0])
		var body: Vector2 = ct * (g.global_transform * (item0.get_center() if start == 0.0 else o.position + Vector2(20, 20)))
		var pos0: Vector2 = AL.items(g)[0].global_position
		await hold(KEY_SHIFT, true)
		await drag(body, body + Vector2(48, 0))
		await hold(KEY_SHIFT, false)
		var w := float(ic._read(g, "stroke_width"))
		K.check("%sMayús + arrastrar engrosa desde %.0f" % [tag, start], w > start + 2.0 and AL.items(g)[0].global_position.is_equal_approx(pos0), str(w))
		if w <= start: continue
		api.undo()
		await K.frames(3)
		K.check("%sse deshace a %.0f" % [tag, start], is_equal_approx(float(ic._read(g, "stroke_width")), start), str(ic._read(g, "stroke_width")))
	for l in hidden: l.visible = true
	# campo del panel: Ctrl + arrastrar
	api.select([g])
	await K.frames(8)
	var lp: Control = root.find_child("layout", true, false)
	var nf: Control = lp.find_child("Layout_pad_left", true, false)
	var c0: Vector2 = nf.get_global_rect().get_center()
	await hold(KEY_CTRL, true)
	await drag(c0, c0 + Vector2(24, 0))
	await hold(KEY_CTRL, false)
	v = pads.call()
	K.check(tag + "panel: Ctrl + arrastrar iguala los cuatro", v[0] == v[1] and v[1] == v[2] and v[2] == v[3] and v[0] > 41.0, str(v))
	api.undo()
	await K.frames(3)
	K.check(tag + "panel: un deshacer", pads.call() == [40.0, 50.0, 60.0, 70.0], str(pads.call()))
	# selector REAL de la app sobre un relleno transparente
	api.select([g])
	ic.apply("fill_color", Color(1, 1, 1, 0))
	await K.frames(6)
	var cp: Control = lp.find_child("Layout_fill_color", true, false)
	await create_timer(0.55).timeout
	await mouse(cp.get_global_rect().get_center(), false)
	await btn(cp.get_global_rect().get_center(), true)
	await btn(cp.get_global_rect().get_center(), false)
	await K.frames(10)
	var layer = root.find_child("TextColorPopoverLayer", true, false)
	var hp = layer.find_children("*", "Control", true, false).filter(func(n): return n.has_method("_pick_figma_sv") and n.is_visible_in_tree())
	K.check(tag + "se abre el selector de Vectopen", hp.size() == 1)
	if hp.size() == 1:
		var pk: Control = hp[0]
		var r: Rect2 = pk._figma_sv_rect if pk.current_mode == pk.PickerMode.SQUARE else pk._sq
		var at: Vector2 = pk.get_global_transform_with_canvas() * (r.position + r.size * Vector2(0.8, 0.3))
		await drag(at, at + Vector2(4, 0))
		await K.frames(3)
		K.check(tag + "elegir en el selector real deja el relleno visible", (ic._read(g, "fill_color") as Color).a > 0.99, str(ic._read(g, "fill_color")))
		await K.shot("selector")
		layer.get_child(0).hide_popover()
	await K.frames(3)
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://lay_col")
	for mode in ["smart", "modern", "professional"]:
		if not await K.boot(mode):
			quit(1); return
		var api = K.api
		var ic = root.get_node("InspectorCore")
		var cc = root.get_node("ColorCore")
		var ab = await K.artboard(Vector2(1400, 1000), "C " + mode)
		await K.look_at(ab)
		var o: Vector2 = ab.global_position
		var a = api.add_rect(o + Vector2(300, 300), Vector2(100, 80), 0.0, "A")
		var b = api.add_rect(o + Vector2(450, 300), Vector2(100, 80), 0.0, "B")
		var g = api.make_layout([a, b], {"mode": "row", "gap": 40.0, "padding": 60.0})
		K.canvas.switch_tool("move")
		api.select([g])
		await K.frames(6)
		if OS.get_environment("SOLO_GESTOS") != "":
			await gestures(g, ab, mode + ": ")
			continue
		for with_bg in [false, true]:
			var tag: String = "%s %s: " % [mode, "con fondo" if with_bg else "sin fondo"]
			if with_bg:
				# selector principal: rueda de tono sobre un relleno transparente
				var hp: Control = root.find_children("*", "Control", true, false).filter(func(n): return n.has_method("_pick_figma_sv"))[0]
				hp.set_color(Color(1, 1, 1, 0))
				hp.current_h = 0.6
				hp._pick_figma_sv(hp._figma_sv_rect.position + hp._figma_sv_rect.size * Vector2(0.9, 0.1))
				K.check(tag + "el selector pasa a opaco al elegir tono", hp._final_color().a > 0.99)
				cc.set_color(Color(0.9, 0.2, 0.1), "fill")
				await K.frames(2)
				var bg = AL.background(g)
				K.check(tag + "relleno visible", bg != null and bg.fill_color.is_equal_approx(Color(0.9, 0.2, 0.1)))
				cc.set_color(Color.BLACK, "stroke")
				await K.frames(2)
				K.check(tag + "trazo negro visible", bg.stroke_width >= 1.0 and bg.stroke_color.a > 0.99, "%s %s" % [bg.stroke_width, bg.stroke_color])
				api.undo()
				await K.frames(2)
				K.check(tag + "un deshacer quita el trazo", bg.stroke_width == 0.0, str(bg.stroke_width))
				root.get_node("HistoryManager").redo()
				await K.frames(2)
				K.check(tag + "rehacer lo devuelve", bg.stroke_width >= 1.0, str(bg.stroke_width))
				api.select([g])
				ic.apply("stroke_width", 0.0)
				# arrastrando en el selector (modo en vivo)
				cc._begin_live("stroke")
				cc._stroke_paint = {"type": "solid", "color": Color.BLUE}; cc.stroke_color = Color.BLUE
				cc._apply_live("stroke")
				cc.end_live()
				await K.frames(2)
				K.check(tag + "trazo en vivo visible", bg.stroke_width >= 1.0 and bg.stroke_color.is_equal_approx(Color.BLUE))
				api.undo()
				await K.frames(2)
				K.check(tag + "deshacer el trazo en vivo", bg.stroke_width == 0.0, str(bg.stroke_width))
			# todos los ajustes del trazo llegan al fondo y se deshacen
			if not with_bg:
				K.check(tag + "sin fondo, el trazo ya ofrece sus ajustes", ic._read(g, "stroke_dash_len") != null and ic._read(g, "stroke_join") != null and ic._read(g, "stroke_width") == 0.0 and AL.background(g) == null)
			else:
				var fb = AL.background(g)
				api.select([g])
				ic.apply("stroke_style", 1)
				K.check(tag + "discontinuo sin grosor: se ve", fb.stroke_style == 1 and fb.stroke_width >= 1.0)
				for pr in [["stroke_dash_len", 25.0], ["stroke_dash_gap", 9.0], ["stroke_join", 1], ["stroke_align", 1], ["stroke_width", 6.0], ["stroke_behind_fill", true]]:
					var old = fb.get(pr[0])
					ic.apply(pr[0], pr[1])
					var now = fb.get(pr[0])
					api.undo()
					K.check("%s%s llega al fondo y se deshace" % [tag, pr[0]], now == pr[1] and fb.get(pr[0]) == old, "%s → %s → %s" % [old, now, fb.get(pr[0])])
					api.select([g])
				var QA = load("res://script_gdscript/ui/quick_access/quick_access.gd")
				K.check(tag + "la barra rápida ofrece relleno y trazo", QA.values_for({"kind": "group", "target": g}) == ["fill", "stroke_full"] and QA.values_for({"kind": "group", "target": ab}) == [])
				await K.shot("contenedor_" + mode)
				var lp: Control = root.find_child("layout", true, false)
				for md in ["column", "grid", "wrap"]:
					ic.apply("layout_mode", md)
					await K.frames(6)
					await K.shot("panel_%s_%s" % [md, mode])
				ic.apply("layout_mode", "row")
				api.select([a])
				await K.frames(6)
				await K.shot("panel_item_" + mode)
				for b2 in lp.find_children("*", "Button", true, false):
					if b2.is_visible_in_tree(): K.check("%s%s tiene nombre" % [tag, b2.name], b2.accessibility_name != "" or b2.text != "")
				api.select([g])
				await K.frames(6)
				K.check(tag + "panel compacto", lp.size.y < 380.0, str(lp.size))
			for one_side in [false, true]:
				for key in ["pad_right", "pad_bottom", "pad", "pad_top"]:
					AL.write_prop(g, "layout_pad_individual", one_side)
					AL.write_prop(g, "layout_padding", 60.0)
					for s in ["left", "right", "top", "bottom"]: AL.write_prop(g, "layout_pad_" + s, 60.0)
					api.select([g])
					await K.look_at(ab)
					await K.frames(4)
					var h = K.canvas.current_tool._lyh
					h.layout = g
					var ct: Transform2D = K.canvas.get_viewport().get_canvas_transform()
					var ax := Vector2(1, 0) if key in ["pad", "pad_right"] else Vector2(0, 1)
					var from: Vector2 = ct * (h.points()[key] as Vector2)
					# apartar los paneles que tapen el tirador
					await mouse(from, false)
					await K.frames(3)
					var hc = root.gui_get_hovered_control()
					var hidden: Array = []
					if hc != null and "CanvasLayer" in String(hc.get_path()):
						for l in root.find_children("*", "CanvasLayer", true, false):
							if l.visible and l.is_ancestor_of(hc): l.visible = false; hidden.append(l)
					var to: Vector2 = from + ax * 30.0 * ct.get_scale().x
					await drag(from, to)
					for l in hidden: l.visible = true
					var p: Dictionary = AL.params(g)
					var side: String = {"pad": "pad_left", "pad_right": "pad_right", "pad_top": "pad_top", "pad_bottom": "pad_bottom"}[key]
					var val := float(p[side] if one_side else p["padding"])
					h.layout = g
					var off: float = absf(((ct * (h.points()[key] as Vector2)) - to).dot(ax))
					K.check("%s%s %s: hacia dentro/fuera sigue al ratón" % [tag, key, "un lado" if one_side else "los cuatro"], val > 65.0 and off < 4.0, "60 → %.0f · tirador a %.1f px" % [val, off])
		await gestures(g, ab, mode + ": ")
	print("RESULT: ", K.fails)
	quit(K.fails)
