## Con RATÓN: un texto en un círculo, en fusión 3D (con máscara, contorno y
## filtro), sigue al círculo cuando se arrastra o se cambia su tamaño, igual que
## sin fusión; deshacer lo devuelve; el grupo se puede separar y conserva la
## distancia; también tras guardar y abrir y al soltar la fusión. (2026-12-23)
extends "res://test/e2e/ui_mask_modes_blend_e2e.gd"
var c: Node2D
var g: Node2D
## Distancia de las letras al borde del círculo: [menor, mayor], en la página
func a_circulo() -> Array:
	var lo := 1e9; var hi := 0.0
	for pl in OB.letter_polys(l):
		var m := Vector2.ZERO
		for v in pl: m += v / pl.size()
		var q: Vector2 = c.to_local(l.to_global(m)); var d: float = (q - q.normalized() * c.size.x * 0.5).length(); lo = minf(lo, d); hi = maxf(hi, d)
	return [lo, hi]
func junto(a: Array, b: Array, t := 3.0) -> bool: return absf(a[0] - b[0]) < t and absf(a[1] - b[1]) < t
func caja_l() -> Rect2: return l.get_global_transform() * l.get_node("StrokeRender").visual_bounds()
func al_dia() -> bool:
	var B = load("res://script_gdscript/shapes/blend.gd"); return B.signature(g) == int(g.get_meta("_blend_sig"))
func _run() -> void:
	var PANTALLA := "smart"; VISTA = PANTALLA
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://uisigue")
	if not await K.boot(VISTA): quit(1); return
	ic = root.get_node("InspectorCore"); sm = root.get_node("SelectionManager"); OB = load("res://script_gdscript/shapes/object_brush.gd"); MM = load("res://script_gdscript/shapes/mask_mode.gd")
	var B = load("res://script_gdscript/shapes/blend.gd")
	var ab: Node2D = await K.artboard(Vector2(1000, 800), "S"); ab0 = ab; await K.look_at(ab, 0.8); K.canvas.switch_tool("move"); await K.frames(8)
	c = K.api.add_ellipse(Vector2(300, 420), Vector2(240, 240)); var lt = K.api.add_text(Vector2(40, 40), "Título Corporativo", 44, Color.WHITE)
	ic._write(lt, "font_weight", 900); ic._write(lt, "stroke_width", 8.0); ic._write(lt, "stroke_color", Color.BLACK); await K.frames(4); K.api.text_on_path(lt, c); await K.frames(10)
	for x in ab.get_children(): if OB.is_linked(x): l = x
	ck("texto en curva", l != null)
	if l == null: print("RESULT: FAIL"); quit(1); return
	# sin fusión, el tamaño del círculo ya se sigue
	var d0 := a_circulo(); K.api.set_props(c, {"size": Vector2(300, 300)}); await K.frames(6); ck("sin fusión: sigue el tamaño", junto(a_circulo(), d0, 6.0), [d0, a_circulo()]); K.api.undo(); await K.frames(6)
	var bx := caja_l(); var r = K.api.add_rect(ab.to_local(bx.get_center()) + Vector2(60, 0), Vector2(120, 260)); ic._write(r, "fill_color", Color.RED); await K.frames(2); K.api.make_mask(l, [r]); K.api.set_pattern(l, K.api.pattern_ids()[0]); await K.frames(4)
	g = B.make_transform(l, {"steps": 24, "offset_x": 7.0, "offset_y": 20.0, "end_scale": 90.0})
	K.api.set_props(g, {"effects": [{"type": "Outline", "enabled": true, "width": 6.0, "color": Color(0.5, 0.5, 0.5)}], "filters": [{"type": "glitch", "enabled": true, "amount": 20.0, "band": 6.0, "seed": 1.0, "shift": 6.0}]})
	await K.frames(20); d0 = a_circulo(); var c0: Vector2 = c.position; var l0 := caja_l(); var r0: Vector2 = r.global_position
	OS.low_processor_usage_mode = false; Engine.max_fps = 0; DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED); await K.frames(20)
	# 1) arrastrar el círculo
	K.api.select([]); await K.frames(6); var p := scr(c.global_position + Vector2(0, -60))
	await raton(p, 0); await raton(p, 1); await raton(p, 2); await K.frames(6); ck("un clic elige el círculo", sm.get_selected() == [c], sm.get_selected())
	var ms := await arrastra_midiendo(p, p + Vector2(140, -60), false); print("NOTA ms arrastrar el círculo %s" % [ms])
	ck("el círculo se movió", c.position.distance_to(c0) > 80, c.position - c0)
	ck("la fusión va con él", junto(a_circulo(), d0) and (caja_l().position - l0.position).distance_to(c.position - c0) < 2.0, [d0, a_circulo(), caja_l().position - l0.position])
	ck("y el contenido de la máscara", (r.global_position - r0).distance_to(c.position - c0) < 2.0); ck("volumen al día", al_dia()); ck("arrastrar: fluido", ms[0] < 16.0 and ms[1] < 50.0, ms)
	(await toma()).save_png("user://uisigue/1_movido.png")
	await tecla(KEY_Z, true); await K.frames(12); ck("Ctrl+Z: los dos vuelven", c.position.distance_to(c0) < 1.0 and caja_l().position.distance_to(l0.position) < 1.5, [c.position - c0, caja_l().position - l0.position])
	# 2) tamaño, por la esquina de su caja
	K.api.select([c]); await K.frames(8); var esq := scr(c.global_position + c.size * 0.5); var s0: Vector2 = c.size
	ms = await arrastra_midiendo(esq, esq + Vector2(80, 80), false); print("NOTA ms cambiar tamaño %s" % [ms])
	ck("el círculo cambió de tamaño", c.size.x > s0.x + 40, c.size); ck("las letras siguen en su borde", a_circulo()[1] < d0[1] + 8.0, [d0, a_circulo()]); ck("volumen al día (tamaño)", al_dia()); ck("cambiar tamaño: fluido", ms[0] < 16.0 and ms[1] < 60.0, ms)
	(await toma()).save_png("user://uisigue/2_tamano.png")
	await tecla(KEY_Z, true); await K.frames(12); ck("Ctrl+Z: vuelve el tamaño y las letras", c.size.is_equal_approx(s0) and caja_l().position.distance_to(l0.position) < 1.5, [c.size, caja_l().position - l0.position])
	# 3) separar el grupo: el círculo se queda; luego la distancia se conserva
	K.api.set_props(g, {"position": g.position + Vector2(180, -90)}); await K.frames(8); ck("separar el grupo no mueve el círculo", c.position.distance_to(c0) < 0.5)
	var sep := caja_l().position - c.global_position; K.api.set_props(c, {"position": c.position + Vector2(50, 30)}); await K.frames(8); ck("separados: conserva la distancia", (caja_l().position - c.global_position).distance_to(sep) < 1.0)
	# 4) los dos elegidos: no se mueve el doble
	K.api.select([c, g]); await K.frames(4); root.gui_release_focus(); var g1 := caja_l().position; var c1 := c.global_position
	for i in 3: await tecla(KEY_RIGHT, false, true)
	await K.frames(8); ck("los dos a la vez: lo mismo", c.global_position != c1 and (caja_l().position - g1).distance_to(c.global_position - c1) < 1.0, [caja_l().position - g1, c.global_position - c1])
	# 5) soltar la fusión: nada salta; deshacer
	var q0 := caja_l(); B.release(g); await K.frames(8); ck("soltar la fusión: las letras no saltan", caja_l().position.distance_to(q0.position) < 1.0, caja_l().position - q0.position)
	sep = caja_l().position - c.global_position; K.api.set_props(c, {"position": c.position + Vector2(-30, 40)}); await K.frames(8); ck("suelto: sigue unido", (caja_l().position - c.global_position).distance_to(sep) < 1.0); K.api.undo(); await K.frames(4); K.api.undo(); await K.frames(12)
	ck("deshacer soltar: igual", l.get_parent() == g and caja_l().position.distance_to(q0.position) < 1.0, caja_l().position - q0.position)
	# 6) guardar y abrir
	sep = caja_l().position - c.global_position; var abs: Array = await K.save_reload("sigue"); await K.frames(20)
	for a in abs:
		for x in a.find_children("*", "Line2D", true, false): if OB.is_linked(x): l = x
		for x in a.get_children(): if x is VectorCircle: c = x
	await K.frames(10); ck("abierto: en su sitio", (caja_l().position - c.global_position).distance_to(sep) < 1.5, [sep, caja_l().position - c.global_position])
	K.api.set_props(c, {"position": c.position + Vector2(60, 20)}); await K.frames(10); ck("abierto: sigue unido", (caja_l().position - c.global_position).distance_to(sep) < 1.5, caja_l().position - c.global_position - sep)
	print("RESULT: ", "OK" if K.fails == 0 else "FAIL %d" % K.fails); quit(1 if K.fails else 0)
