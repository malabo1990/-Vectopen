## Patrón, trazo, patrón de trazo, efectos, filtros y shader A LA VEZ en un
## texto en curva: cada uno se tiene que notar con los demás puestos. Se compara
## con el mismo montaje en un texto normal. (2026-12-23)
extends "res://test/e2e/linked_text_fx_e2e.gd"
const LADO := "curva"
const PARTE := -1   # -1 = todas las parejas; 0 / 1 = mitad de ellas
const PZ := ["patrón", "trazo", "patrón de trazo", "sombra", "sombra interior", "contorno", "desenfoque", "degradado encima", "filtro", "shader"]
var hoja: Array = []
func pon(n: Node2D, s: Node2D, q: Array) -> void:
	K.api.clear_effects(n); K.api.clear_filters(n); K.api.remove_shader([n])
	var P = load("res://script_gdscript/shapes/patterns.gd"); P.clear(n, "fill"); P.clear(n, "stroke")
	ic._write(s, "stroke_width", 0.0); ic._write(s, "fill_color", Color.BLUE)
	await K.frames(2)
	for x in q:
		match x:
			"patrón": K.api.set_pattern(n, K.api.pattern_ids()[0])
			"trazo": ic._write(s, "stroke_width", 7.0); ic._write(s, "stroke_color", Color.RED)
			"patrón de trazo": K.api.set_stroke_pattern(n, K.api.pattern_ids()[3])
			"sombra": K.api.add_effect(n, "Drop Shadow")
			"sombra interior": K.api.add_effect(n, "Inner Shadow")
			"contorno": K.api.add_effect(n, "Outline")
			"desenfoque": K.api.add_effect(n, "Blur")
			"degradado encima": K.api.add_effect(n, "Gradient Overlay")
			"filtro": K.api.add_filter(n, FILTRO)
			"shader": K.api.apply_shader([n], K.api.shader_templates()[0])
	await K.frames(3)
var FILTRO := ""
func foto(n: Node2D) -> Image:
	var r := Rect2(scr(marco.position), marco.size * z)
	await create_timer(0.38).timeout; await K.frames(3); RenderingServer.force_draw(false)   # quieto, Vectopen no dibuja
	return root.get_texture().get_image().get_region(Rect2i(r))
var marco := Rect2()
var z := 1.0
func dif(a: Image, b: Image) -> int:
	var n := 0
	for y in range(0, a.get_height(), 2):
		for x in range(0, a.get_width(), 2):
			var p := a.get_pixel(x, y); var q := b.get_pixel(x, y)
			if absf(p.r - q.r) + absf(p.g - q.g) + absf(p.b - q.b) > 0.12: n += 1
	return n
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://capas_fx")
	if not await K.boot("smart"): quit(1); return
	ic = root.get_node("InspectorCore"); OB = load("res://script_gdscript/shapes/object_brush.gd")
	print("NOTA filtros ", K.api.filter_types(), " efectos ", K.api.effect_types(), " shaders ", K.api.shader_templates())
	FILTRO = "duotone"
	for ly in root.find_children("*", "CanvasLayer", true, false): ly.visible = false
	var ab: Node2D = await K.artboard(Vector2(900, 600), "FX")
	await K.look_at(ab); K.canvas.switch_tool("move"); await K.frames(5)
	z = K.canvas.get_viewport().get_canvas_transform().get_scale().x
	var A = await nuevo(ab, 60, 260, "CURVA")
	var T = K.api.add_text(Vector2(560, 200), "CURVA", 60, Color.BLUE); await K.frames(4)
	for x in [A[1], T]: ic._write(x, "font_weight", 900)
	A[2].visible = false; await K.frames(4)
	K.api.select([]); await K.frames(3)
	for caso in [["curva", A[0], A[1]], ["normal", T, T]]:
		if caso[0] != LADO: continue
		marco = K.canvas.get_current_tool()._global_rect(caso[1]).grow(22)
		var solo := {}
		await pon(caso[1], caso[2], []); var base := await foto(caso[1])
		for x in PZ:
			await pon(caso[1], caso[2], [x]); solo[x] = await foto(caso[1])
			var d := dif(solo[x], base)
			ck("%s: %s solo se ve" % [caso[0], x], d > 40, d)
		for i in PZ.size():
			for j in range(i + 1, PZ.size()):
				if PARTE >= 0 and (i + j) % 2 != PARTE: continue
				await pon(caso[1], caso[2], [PZ[i], PZ[j]])
				var im := await foto(caso[1])
				var d1 := dif(im, solo[PZ[i]]); var d2 := dif(im, solo[PZ[j]])
				var mal: Array = []
				if absf(im.get_pixel(3, 3).get_luminance() - base.get_pixel(3, 3).get_luminance()) > 0.05: mal.append("FONDO")
				# un degradado opaco encima tapa el patrón: es lo que se le pide
				if i == 0 and j == 7: d2 = 999
				if d1 <= 25: mal.append(PZ[j])
				if d2 <= 25: mal.append(PZ[i])
				ck("%s: %s + %s" % [caso[0], PZ[i], PZ[j]], mal.is_empty(), ["no se nota", mal, d1, d2])
				im.save_png("user://capas_fx/%s_%d%d.png" % [caso[0], i, j])
		if PARTE == 1: continue
		# TODO a la vez: quitar cualquiera tiene que notarse
		var todos: Array = PZ.filter(func(x): return x != "degradado encima")
		await pon(caso[1], caso[2], todos); var junto := await foto(caso[1])
		junto.save_png("user://capas_fx/%s_todo.png" % LADO)
		for tpl in K.api.shader_templates():
			for fl in ["duotone", "invert", "neon"]:
				await pon(caso[1], caso[2], ["trazo"]); K.api.add_filter(caso[1], fl); var a := await foto(caso[1])
				K.api.apply_shader([caso[1]], tpl); var b := await foto(caso[1])
				var bg := b.get_pixel(3, 3); var g0 := base.get_pixel(3, 3)
				ck("%s: filtro %s + shader %s" % [LADO, fl, tpl], dif(b, base) > 300 and dif(a, b) > 5 and dif(b, base) < 14000 and absf(bg.get_luminance() - g0.get_luminance()) < 0.05, [dif(b, base), dif(a, b), bg])
				if fl == "duotone": b.save_png("user://capas_fx/%s_s%d.png" % [LADO, K.api.shader_templates().find(tpl)])
		for x in todos:
			await pon(caso[1], caso[2], todos.filter(func(y): return y != x))
			var im2 := await foto(caso[1]); var d := dif(im2, junto)
			ck("%s: todo a la vez, se nota %s" % [LADO, x], d > 25, d)
	print("RESULT: ", "OK" if K.fails == 0 else "FAIL %d" % K.fails); quit(1 if K.fails else 0)
