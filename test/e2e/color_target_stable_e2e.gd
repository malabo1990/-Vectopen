## RELLENO / TRAZO estable: lo elegido no salta solo a «trazo». Clics reales en
## las muestras de cada modo, con texto en curva, línea abierta, figura y pincel. (2026-12-23)
extends "res://test/e2e/ui_text_curve_tour_e2e.gd"
var cc: Node
func muestra(t: String) -> Control:
	for n in root.find_children("*", "", true, false):
		if not (n is Control) or not n.is_visible_in_tree(): continue
		var sc := String(n.get_script().resource_path) if n.get_script() else ""
		if sc.ends_with("fill_stroke_swatches.gd") and n.get_global_rect().size.x > 0: return n.fill_sw if t == "fill" else n.stroke_sw
		if sc.ends_with("pro_studio.gd"): return n._swatch_fill if t == "fill" else n._swatch_stroke
		if sc.ends_with("docked_inspector.gd"):
			var p: Control = n.picker_fill if t == "fill" else n.picker_stroke
			if p and p.is_visible_in_tree(): return p
	return null
func pulsa_muestra(t: String) -> bool:
	var c := muestra(t)
	if c == null: return false
	var p := c.get_global_rect().get_center()
	Input.warp_mouse(p); await K.frames(2)
	for d in [0, 1, 2]:
		var e: InputEventMouse = InputEventMouseMotion.new() if d == 0 else InputEventMouseButton.new()
		e.position = p; e.global_position = p
		if d > 0: e.button_index = 1; e.pressed = d == 1; e.button_mask = 1 if d == 1 else 0
		send(e); await K.frames(2)
	await K.frames(4)
	return true
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://color")
	if not await K.boot(MODO): quit(1); return
	ic = root.get_node("InspectorCore"); sm = root.get_node("SelectionManager"); cc = root.get_node("ColorCore")
	OB = load("res://script_gdscript/shapes/object_brush.gd"); TPH = load("res://script_gdscript/tools/move/text_path_handles.gd")
	var ab: Node2D = await K.artboard(Vector2(900, 700), "C")
	await K.look_at(ab); K.canvas.switch_tool("move"); await K.frames(8)
	var a = await nuevo(ab, 150, 300, "TITULO")
	var l: Line2D = a[0]; var guia: Node2D = a[2]
	var r = K.api.add_rect(Vector2(450, 550), Vector2(160, 90)); await K.frames(3)
	var pc := root.find_child("pickr_color_windows", true, false) as Control
	if MODO == "smart" and pc:   # selector de color a la vista
		pc.visible = true
		pc.global_position = Vector2(1100, 120); await K.frames(8)
	cc.set_target("fill")
	for caso in [["figura", r, "fill"], ["texto en curva", l, "fill"], ["línea abierta", guia, "stroke"]]:
		K.api.select([caso[1]]); await K.frames(8)
		ck("%s: empieza en %s" % [caso[0], caso[2]], cc.active_target == caso[2], cc.active_target)
		for t in ["fill", "stroke", "fill"]:
			var hay := await pulsa_muestra(t)
			if not hay: cc.set_target(t); print("NOTA sin muestra visible: ", MODO, " ", caso[0], " ", t)
			await K.frames(4)
			ck("%s: queda en %s al pulsarlo" % [caso[0], t], cc.active_target == t, cc.active_target)
			var otro := "stroke_color" if t == "fill" else "fill_color"
			var antes = ic.current_props().get(otro, {}).get("value")
			var col := Color.from_hsv(randf(), 0.8, 0.7)
			cc.set_color(col); await K.frames(3); cc.set_color(col.darkened(0.3)); await K.frames(6)
			ic.apply("opacity", 0.9); await K.frames(4); await undo(); await K.frames(4)
			ck("%s: tras colorear, retocar y deshacer sigue en %s" % [caso[0], t], cc.active_target == t, cc.active_target)
			var p: Dictionary = ic.current_props()
			ck("%s: se pinta %s" % [caso[0], t], p.has(t + "_color") and (p[t + "_color"]["value"] as Color).is_equal_approx(col.darkened(0.3)), p.get(t + "_color"))
			ck("%s: el otro color no cambia (%s)" % [caso[0], t], ic.current_props().get(otro, {}).get("value") == antes, [antes, ic.current_props().get(otro)])
		if caso[1] == l: await K.shot("texto_" + MODO)
	K.api.select([r]); await K.frames(6); ck("vuelve a la figura: relleno", cc.active_target == "fill", cc.active_target)
	K.canvas.switch_tool("brush"); await K.frames(8); ck("pincel: trazo", cc.active_target == "stroke", cc.active_target)
	K.canvas.switch_tool("move"); await K.frames(8); ck("al dejar el pincel: relleno", cc.active_target == "fill", cc.active_target)
	K.api.select([r]); cc.set_target("stroke"); K.api.select([l]); await K.frames(6); ck("trazo elegido en una figura se mantiene en el texto", cc.active_target == "stroke", cc.active_target)
	print("RESULT: ", "OK" if K.fails == 0 else "FAIL %d" % K.fails); quit(1 if K.fails else 0)
