## FUSIÓN con muchos pasos: el objeto único (blend_steps_view.gd) tiene que
## verse IGUAL que con una figura por paso. Compara píxel a píxel formas,
## líneas, transparencia, degradados de todos los tipos, guía, curvatura, giro y
## escala. También SVG, expandir y clic sobre un paso.
##   bash ~/.local/share/vectopen-dev/invisible.sh blend_view_e2e
extends SceneTree
const B = preload("res://script_gdscript/shapes/blend.gd")
var K
var api
var ab: Node2D

func _init() -> void:
	_run.call_deferred()
	create_timer(100.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func curve(pts: Array, closed: bool, round_k := 0.0) -> Node2D:
	var c := Curve2D.new()
	for i in pts.size():
		var h: Vector2 = ((pts[(i + 1) % pts.size()] as Vector2) - (pts[(i - 1 + pts.size()) % pts.size()] as Vector2)) * round_k
		c.add_point(pts[i], -h, h)
	return api.add_curve(c, closed, "Trazo")

func blob(o: Vector2, r: float, n: int, k: float) -> Node2D:
	var pts: Array = []
	for i in n:
		var a := TAU * i / n
		pts.append(o + Vector2.from_angle(a) * r * (1.0 + 0.25 * sin(a * k) + 0.05 * sin(a * k * 7.0)))
	return curve(pts, true, 0.16)

func paint(n: Node2D, fill: Color, line: Color, w: float) -> Node2D:
	if "fill_color" in n:
		n.fill_color = fill
	n.stroke_color = line
	n.stroke_width = w
	return n

func grad(n: Node2D, type: int, c0: Color, c1: Color, p0 := Vector2(-1, -1), p1 := Vector2(-1, -1)) -> Node2D:
	var g := Gradient.new()
	g.set_color(0, c0)
	g.set_color(1, c1)
	g.add_point(0.4, c0.lerp(Color.WHITE, 0.5))
	n.fill_gradient = g
	n.fill_gradient_type = type
	if p0.x >= 0.0:
		n.fill_gradient_p0 = p0
		n.fill_gradient_p1 = p1
	return n

func snap() -> Image:
	K.canvas.queue_redraw()
	await K.frames(5)
	await RenderingServer.frame_post_draw
	var r: Rect2 = ab.get_global_transform_with_canvas() * Rect2(0, 0, 800, 600)
	return root.get_texture().get_image().get_region(Rect2i(r))

## [diferencia media 0..255, % de píxeles distintos]. A la cuarta parte: que una
## línea fina corrida una centésima de píxel cambie un punto suelto no se ve;
## un hueco, una punta o un color que falten, sí.
func diff(a0: Image, b0: Image) -> Vector2:
	var a := a0.duplicate() as Image
	var b := b0.duplicate() as Image
	for im in [a, b]:
		im.shrink_x2()
		im.shrink_x2()
	var da := a.get_data()
	var db := b.get_data()
	var ch := 4 if a.get_format() == Image.FORMAT_RGBA8 else 3
	var sum := 0.0
	var far := 0
	var n := 0
	for i in range(0, da.size() - ch, ch):
		var d := maxi(absi(da[i] - db[i]), maxi(absi(da[i + 1] - db[i + 1]), absi(da[i + 2] - db[i + 2])))
		sum += d
		far += int(d > 25)
		n += 1
	return Vector2(sum / n, 100.0 * far / n)

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://blend_view")
	K.check("arranque", await K.boot("smart"))
	api = K.api
	ab = await K.artboard(Vector2(800, 600), "Fusión")
	await K.look_at(ab, 0.8)
	root.get_node("PerformanceManager").set_idle_render(false)
	var red := Color("e63946")
	var blue := Color("457b9d")
	var ink := Color("1d3557")
	var A := Vector2(200, 200)
	var Z := Vector2(560, 400)
	var cases := {
		"estrella → círculo": [func() -> Array: return [paint(api.add_star(A, 90.0, 5, 0.5, "S"), red, ink, 2.0), paint(api.add_ellipse(Z, Vector2(220, 220)), blue, ink, 6.0)], {"steps": 60}],
		"cuadrado girado": [func() -> Array:
			var r: Node2D = paint(api.add_rect(A, Vector2(150, 150)), red, ink, 8.0)
			r.rotation = 0.6
			return [r, paint(api.add_rect(Z, Vector2(220, 90)), blue, ink, 3.0)], {"steps": 40}],
		"girar y escalar": [func() -> Array:
			var r: Node2D = paint(api.add_rect(A, Vector2(150, 150)), red, ink, 4.0)
			r.rotation = 1.2
			return [r, paint(api.add_star(Z, 100.0, 5, 0.4, "S"), blue, ink, 4.0)], {"steps": 40, "rot_scale": true}],
		"dibujos a mano": [func() -> Array: return [paint(blob(A, 100, 60, 5), red, ink, 2.0), paint(blob(Z, 120, 80, 3), blue, ink, 1.0)], {"steps": 200}],
		"puntas muy finas": [func() -> Array: return [paint(api.add_star(A, 120.0, 7, 0.12, "S"), red, ink, 10.0), paint(api.add_star(Z, 130.0, 7, 0.9, "S"), blue, ink, 10.0)], {"steps": 34}],
		"transparente": [func() -> Array:
			var r: Node2D = paint(api.add_star(A, 90.0, 5, 0.5, "S"), Color(red, 0.3), Color(ink, 0.5), 5.0)
			r.modulate.a = 0.6
			return [r, paint(api.add_ellipse(Z, Vector2(220, 160)), Color(blue, 0.2), Color(ink, 0.4), 5.0)], {"steps": 36}],
		"línea muy fina": [func() -> Array: return [paint(api.add_star(A, 90.0, 5, 0.5, "S"), Color(0, 0, 0, 0), ink, 0.4), paint(api.add_ellipse(Z, Vector2(220, 220)), Color(0, 0, 0, 0), red, 1.5)], {"steps": 50}],
		"líneas abiertas": [func() -> Array: return [paint(curve([Vector2(80, 120), Vector2(200, 60), Vector2(330, 160), Vector2(460, 80)], false, 0.16), red, red, 3.0),
			paint(curve([Vector2(120, 500), Vector2(300, 420), Vector2(500, 560), Vector2(720, 440)], false, 0.16), blue, blue, 5.0)], {"steps": 60}],
		"abierta → cerrada": [func() -> Array: return [paint(curve([Vector2(80, 120), Vector2(200, 60), Vector2(330, 160), Vector2(460, 80)], false, 0.16), red, red, 3.0),
			paint(api.add_ellipse(Z, Vector2(220, 160)), blue, blue, 5.0)], {"steps": 40}],
		"curvatura y escala": [func() -> Array: return [paint(api.add_star(A, 60.0, 5, 0.5, "S"), red, ink, 2.0), paint(api.add_rect(Z, Vector2(120, 90)), blue, ink, 2.0)],
			{"steps": 60, "bend": 60.0, "mid_scale": 160.0, "orient": true, "ease": "inout"}],
		"tres figuras": [func() -> Array: return [paint(api.add_star(Vector2(130, 130), 80.0, 5, 0.5, "S"), red, ink, 2.0), paint(api.add_ellipse(Vector2(420, 460), Vector2(160, 160)), Color("ffd166"), ink, 2.0),
			paint(api.add_rect(Vector2(680, 140), Vector2(120, 120)), blue, ink, 2.0)], {"steps": 40}],
		"RGB": [func() -> Array: return [paint(api.add_ellipse(A, Vector2(160, 160)), Color.RED, ink, 0.0), paint(api.add_ellipse(Z, Vector2(160, 160)), Color.GREEN, ink, 0.0)], {"steps": 60, "color_space": "rgb"}],
	}
	for type in 7:
		cases["degradado %d" % type] = [func() -> Array: return [grad(paint(api.add_star(A, 100.0, 5, 0.5, "S"), red, ink, 2.0), type, red, Color("ffd166")),
			grad(paint(api.add_ellipse(Z, Vector2(260, 150)), blue, ink, 2.0), type, blue, Color("a8dadc"), Vector2(0.3, 0.3), Vector2(0.9, 0.8))], {"steps": 12}]
	cases["degradado → color, girando"] = [func() -> Array:
		var r: Node2D = grad(paint(api.add_rect(A, Vector2(170, 110)), red, ink, 2.0), 0, red, Color("ffd166"))
		r.rotation = 0.9
		return [r, paint(api.add_ellipse(Z, Vector2(200, 150)), blue, ink, 2.0)], {"steps": 20, "bend": 40.0, "orient": true}]
	var only := OS.get_environment("CASO")
	for name in cases:
		if only != "" and not String(name).contains(only):
			continue
		var objs: Array = cases[name][0].call()
		B.one_view = false
		var g: Node2D = B.make_chain(objs, cases[name][1]) if objs.size() > 2 else B.make(objs[0], objs[1], cases[name][1])
		api.select([])
		root.get_node("HistoryManager").clear()
		var nodes := g.get_children().filter(func(c) -> bool: return c.has_meta(B.STEP_META)).size()
		var one := await snap()
		B.one_view = true
		B.rebuild(g)
		var views := g.get_children().filter(func(c) -> bool: return c.has_method("step_node"))
		var two := await snap()
		var d := diff(one, two)
		K.check("%s: se ve igual con un solo objeto" % name, views.size() == objs.size() - 1 and d.x < 0.4 and d.y < 0.1,
			"%d pasos → %d objetos · media %.3f · distintos %.3f %%" % [nodes, views.size(), d.x, d.y])
		if d.x >= 0.4 or d.y >= 0.1 or only != "":
			var side := Image.create(one.get_width() * 2, one.get_height(), false, one.get_format())
			side.blit_rect(one, Rect2i(Vector2i.ZERO, one.get_size()), Vector2i.ZERO)
			side.blit_rect(two, Rect2i(Vector2i.ZERO, two.get_size()), Vector2i(one.get_width(), 0))
			side.save_png("user://blend_view/%s.png" % String(name).replace(" ", "_").replace("→", "a").replace(",", ""))
		g.get_parent().remove_child(g)
		g.queue_free()
	if only == "" or only == "efectos":
		await _group_fx()
	if only == "" or only == "usos":
		await _uses()
	print("RESULT: ", "PASS" if K.fails == 0 else "FAIL")
	quit(0 if K.fails == 0 else 1)

## Contorno, sombra y opacidad del GRUPO, y los archivos que salen de él.
func _group_fx() -> void:
	var a: Node2D = paint(api.add_star(Vector2(200, 200), 90.0, 5, 0.5, "S"), Color("e63946"), Color("1d3557"), 2.0)
	var b: Node2D = paint(api.add_ellipse(Vector2(560, 400), Vector2(160, 160)), Color("457b9d"), Color("1d3557"), 2.0)
	B.one_view = false
	var g: Node2D = B.make(a, b, {"steps": 40})
	var fx := {
		"contorno": [{"type": "Outline", "enabled": true, "width": 10.0, "color": Color(0, 0.6, 1)}],
		"sombra": [{"type": "Drop Shadow", "enabled": true, "color": Color(0, 0, 0, 0.6), "offset": Vector2(14, 18), "blur": 8.0}],
		"nada": [],
	}
	for k in fx:
		api.set_props(g, {"effects": fx[k]})
		if k == "nada":
			g.modulate.a = 0.5
		B.one_view = false
		B.rebuild(g)
		var one := await snap()
		var f1: Dictionary = await K.export_all(ab, "suelto_%s" % k)
		B.one_view = true
		B.rebuild(g)
		var two := await snap()
		var f2: Dictionary = await K.export_all(ab, "junto_%s" % k)
		var d := diff(one, two)
		K.check("grupo con %s: se ve igual" % k, d.x < 0.4 and d.y < 0.1, str(d))
		if d.x >= 0.4 or d.y >= 0.1:
			one.save_png("user://blend_view/%s_1.png" % k)
			two.save_png("user://blend_view/%s_2.png" % k)
		for ext in f1:
			var l1 := FileAccess.get_file_as_bytes(f1[ext]).size()
			var l2 := FileAccess.get_file_as_bytes(f2[ext]).size()
			K.check("grupo con %s: %s igual de completo" % [k, ext], l1 > 0 and absf(float(l2) / l1 - 1.0) < 0.05, "%d / %d" % [l1, l2])
	g.get_parent().remove_child(g)
	g.queue_free()
	root.get_node("HistoryManager").clear()

func _uses() -> void:
	var a: Node2D = paint(api.add_star(Vector2(200, 200), 90.0, 5, 0.5, "S"), Color("e63946"), Color.BLACK, 2.0)
	var b: Node2D = paint(api.add_ellipse(Vector2(560, 400), Vector2(160, 160)), Color("457b9d"), Color.BLACK, 2.0)
	B.one_view = false
	var g: Node2D = B.make(a, b, {"steps": 60})
	var svg_nodes: String = api.svg(ab)
	B.one_view = true
	B.rebuild(g)
	var svg_view: String = api.svg(ab)
	K.check("el SVG sale igual", svg_nodes == svg_view, "%d / %d" % [svg_nodes.length(), svg_view.length()])
	await K.frames(4)
	var tool = K.canvas.current_tool
	K.check("tocar un paso cuenta como tocar la fusión", tool._node_contains_point(g.get_child(1), ab.global_transform * Vector2(380, 300)))
	K.check("y al lado, no", not tool._node_contains_point(g.get_child(1), ab.global_transform * Vector2(200, 500)))
	var before := await snap()
	B.expand(g)
	K.check("expandir da una figura por paso", g.get_child_count() == 62 and not g.has_meta("blend"), str(g.get_child_count()))
	var d := diff(before, await snap())
	K.check("y se ve igual", d.x < 0.4 and d.y < 0.1, str(d))
	root.get_node("HistoryManager").undo()
	await K.frames(4)
	K.check("deshacer vuelve a la fusión", g.has_meta("blend"))
	B.write_prop(g, "blend_steps", 50)
	K.check("y al cambiar los pasos vuelve a ser un objeto", g.get_children().filter(func(c) -> bool: return c.has_method("step_node")).size() == 1, str(g.get_child_count()))
