## Patrón, trazo, efectos, filtro y shader juntos en un texto en curva AGUANTAN
## lo que hace el usuario: deshacer, color, zoom, máscara, copiar, guardar,
## exportar; y el patrón de trazo del panel pone un trazo si no lo hay. (2026-12-23)
extends "res://test/e2e/text_curve_layers_e2e.gd"
func en(n: Node2D, s) -> Image:
	marco = K.canvas.get_current_tool()._global_rect(n).grow(22) if s == null else s_rect
	z = K.canvas.get_viewport().get_canvas_transform().get_scale().x
	return await foto(n)
var s_rect := Rect2()
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://capas_keep")
	if not await K.boot("smart"): quit(1); return
	ic = root.get_node("InspectorCore"); OB = load("res://script_gdscript/shapes/object_brush.gd")
	var hm = root.get_node("HistoryManager"); FILTRO = "duotone"
	for ly in root.find_children("*", "CanvasLayer", true, false): ly.visible = false
	var ab: Node2D = await K.artboard(Vector2(900, 600), "FX")
	await K.look_at(ab); K.canvas.switch_tool("move"); await K.frames(5)
	var A = await nuevo(ab, 60, 260, "CURVA"); var n: Node2D = A[0]; var t: Node2D = A[1]
	ic._write(t, "font_weight", 900); A[2].visible = false; await K.frames(4)
	K.api.select([]); await K.frames(3)
	s_rect = K.canvas.get_current_tool()._global_rect(n).grow(24)
	var P = load("res://script_gdscript/shapes/patterns.gd"); var PP = load("res://script_gdscript/ui/panels/patterns/pattern_panel.gd")
	var limpio := await en(n, t)
	# patrón de trazo sin trazo → lo pone; deshacer lo quita
	PP.apply_with_undo([n], K.api.pattern_ids()[3], {}, "stroke"); await K.frames(4)
	var w := float(ic._read(t, "stroke_width"))
	ck("patrón de trazo pone un trazo", w > 0.0 and P.has_stroke(n), w)
	hm.undo(); await K.frames(4)
	ck("deshacer quita patrón y trazo", float(ic._read(t, "stroke_width")) == 0.0 and not P.has_stroke(n), dif(await en(n, t), limpio))
	ck("deshacer deja el texto como estaba", dif(await en(n, t), limpio) < 10)
	hm.redo(); await K.frames(4)
	ck("rehacer lo repone", float(ic._read(t, "stroke_width")) == w and P.has_stroke(n))
	hm.undo(); await K.frames(4)
	var q := ["patrón", "trazo", "sombra", "sombra interior", "contorno", "desenfoque", "filtro", "shader"]
	await pon(n, t, q); var todo := await en(n, t); todo.save_png("user://capas_keep/todo.png")
	ck("todo junto se ve", dif(todo, limpio) > 500, dif(todo, limpio))
	# cambios en vivo con todo puesto
	ic._write(t, "stroke_width", 14.0); var gordo := await en(n, t)
	ck("trazo más ancho se nota con todo puesto", dif(gordo, todo) > 80, dif(gordo, todo))
	ic._write(t, "stroke_width", 7.0); await K.frames(3)
	ck("y vuelve igual", dif(await en(n, t), todo) < 60, dif(await en(n, t), todo))
	await pon(n, t, ["trazo", "desenfoque", "filtro"]); var az := await en(n, t)
	ic._write(t, "fill_color", Color.YELLOW); var am := await en(n, t)
	ck("color nuevo dentro del desenfoque", dif(az, am) > 200, dif(az, am))
	await pon(n, t, q); await K.frames(3)
	# zoom: ida y vuelta
	var z0: float = K.canvas.get_viewport().get_canvas_transform().get_scale().x
	var cam = K.canvas.get_viewport().get_camera_2d()
	if cam:
		var zz = cam.zoom; cam.zoom = zz * 2.5; await create_timer(0.9).timeout
		var b := root.get_texture().get_image(); b.save_png("user://capas_keep/zoom.png")
		cam.zoom = zz; await create_timer(0.9).timeout
	ck("tras el zoom, igual", dif(await en(n, t), todo) < 80, [z0, dif(await en(n, t), todo)])
	# máscara: un hijo recortado por las letras y vuelta atrás
	var r = K.api.add_rect(Vector2(200, 210), Vector2(300, 60)); await K.frames(3)
	r.reparent(n); n.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW; await K.frames(8)
	var mk := await en(n, t); mk.save_png("user://capas_keep/mascara.png")
	ck("como máscara sigue viéndose", dif(mk, limpio) > 300, dif(mk, limpio))
	n.clip_children = CanvasItem.CLIP_CHILDREN_DISABLED; r.free(); await K.frames(8)
	ck("al quitar la máscara, igual", dif(await en(n, t), todo) < 80, dif(await en(n, t), todo))
	# exportar
	var ruta := ProjectSettings.globalize_path("user://capas_keep/exp.png")
	var okk = await K.api.export(ruta, ab); await create_timer(0.5).timeout
	var e := Image.load_from_file(ruta) if FileAccess.file_exists(ruta) else null
	var cols := {}
	if e:
		for y in range(0, e.get_height(), 4):
			for x in range(0, e.get_width(), 4): cols[e.get_pixel(x, y).to_html()] = true
	ck("exportar PNG con todo", okk and cols.size() > 30, cols.size())
	var azules := 0   # el duotono no deja azul ni rojo puros: si los hay, se perdió el filtro
	for c in cols: if azul(Color(c)) or rojo(Color(c)): azules += 1
	ck("exportar PNG lleva el filtro y el shader", azules == 0, azules)
	# guardar y reabrir
	await K.save_reload("todo"); await K.frames(12)
	for ly in root.find_children("*", "CanvasLayer", true, false): ly.visible = false
	var m: Node2D = null
	for c in K.cont.find_children("*", "Line2D", true, false):
		if c.has_meta("brush_ref"): m = c
	ck("reabrir: está el texto en curva", m != null)
	if m:
		await create_timer(0.6).timeout
		var re := await en(m, K.cont); re.save_png("user://capas_keep/reabierto.png")
		ck("reabrir: se ve igual", dif(re, todo) < 120, dif(re, todo))
	print("RESULT: ", "OK" if K.fails == 0 else "FAIL %d" % K.fails); quit(1 if K.fails else 0)
