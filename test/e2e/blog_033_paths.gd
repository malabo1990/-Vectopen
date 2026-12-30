# Capturas del blog 0.3.3: cada operación con trazados, con su antes y después.
# PART = simplify | join | offset | trimred | preview | card | grad
extends "res://test/e2e/promo_033_e2e.gd"

func snap(name: String, r := Rect2()) -> void:
	await K.frames(10)
	RenderingServer.force_draw(false)
	var im := root.get_texture().get_image()
	if r.size.x > 0:
		var k := im.get_width() / float(root.get_visible_rect().size.x)
		im = im.get_region(Rect2i(Rect2(r.position * k, r.size * k)).intersection(Rect2i(Vector2i.ZERO, im.get_size())))
	im.save_png("%s/%s.png" % [OUT, name])
	print("DATO ", name, " ", im.get_size())

func line(a: Vector2, b: Vector2, col: Color, w: float) -> Node2D:
	var cv := Curve2D.new()
	cv.add_point(a)
	cv.add_point(b)
	return shape(cv, col, "Line", false, w)

## Nodos y tiradores de `cv` dibujados encima, con centro en `at`.
func show_nodes(cv: Curve2D, at: Vector2, side: float, col: Color, handles: bool) -> void:
	for i in cv.point_count:
		var p := at + cv.get_point_position(i)
		if handles:
			for h in [cv.get_point_in(i), cv.get_point_out(i)]:
				if h.length() > 4.0:
					line(p, p + h, col, 3.0)
					disc(p + h, side * 0.8, col, "Handle")
	for i in cv.point_count:
		var r: Node2D = api.add_rect(at + cv.get_point_position(i), Vector2(side, side))
		r.fill_color = PAPER
		r.stroke_color = col
		api.set_props(r, {"stroke_width": 3.5})

func pear() -> Curve2D:
	return ring_curve([[-10, -330], [70, -300], [118, -190], [150, -70], [235, 60], [262, 190], [170, 320], [0, 352], [-175, 318], [-262, 185], [-232, 55], [-150, -75], [-112, -195], [-72, -300]].map(func(v): return Vector2(v[0], v[1])))

func p_simplify() -> void:
	await page("Simplify", GREEN)
	var src := pear()
	src.bake_interval = 2.0
	src.add_point(src.get_point_position(0), src.get_point_in(0), src.get_point_out(0))   # vuelta entera
	var many := Curve2D.new()
	for i in 84:
		many.add_point(src.sample_baked(src.get_baked_length() * i / 84.0, true))
	var counts := []
	for k in 2:
		var at := Vector2(500 if k == 0 else 1420, 585)
		var stem := shape(ring_curve([[0, -325], [10, -400], [60, -462]].map(func(v): return Vector2(v[0], v[1])), false), PAPER, "Stem", false, 14.0)
		put(stem, at)
		var leaf := shape(leaf_curve(110, 250), MINT, "Leaf")
		put(leaf, at + Vector2(150, -418))
		leaf.rotation_degrees = 68
		var l := shape(many.duplicate(true), YEL, "Pear", true, 8.0)
		l.stroke_color = PAPER
		put(l, at)
		if k == 1:
			api.simplify_path([l], 2.0)
		counts.append(l.curve.point_count)
		show_nodes(l.curve, at, 13.0 if k == 0 else 22.0, INK, k == 1)
	api.select([])
	print("DATO nodos ", counts)
	await snap("simplify")

func p_join() -> void:
	await page("Join", PAPER)
	# un velero: vela mayor, foque y casco; cada lado, un trazo suelto
	var groups := [
		[[[-6, -372], [2, 128]], [[22, 96], [-330, 104]], [[-306, 128], [14, -360]]],
		[[[58, -300], [60, 124]], [[42, 98], [300, 100]], [[292, 122], [46, -290]]],
		[[[-402, 172], [404, 170]], [[380, 150], [262, 330]], [[290, 316], [-268, 318]], [[-246, 336], [-384, 152]]]]
	var cols := [RED, YEL, BLUE]
	for k in 2:
		var at := Vector2(500 if k == 0 else 1420, 540)
		for g in groups.size():
			var last: Node2D = null
			var mine: Array = []
			for s in groups[g]:
				var l := line(at + Vector2(s[0][0], s[0][1]), at + Vector2(s[1][0], s[1][1]), INK, 13.0)
				if k == 1 and not mine.is_empty():
					var keep := mine.filter(func(q) -> bool: return is_instance_valid(q) and q.is_inside_tree())
					last = api.join_path(l, keep, {"reach": 40.0, "close": true, "extra": 0.4})
					mine = [last]
				else:
					mine.append(l)
			if k == 1:
				print("DATO union ", g, " cerrado=", last.closed, " nodos=", last.curve.point_count)
				if last.closed:
					last.fill_color = cols[g]
	api.select([])
	await snap("join")

func star(n0: int, r1: float, r2: float) -> Curve2D:
	var cv := Curve2D.new()
	for i in n0 * 2:
		cv.add_point(Vector2(0, -(r1 if i % 2 == 0 else r2)).rotated(PI * i / n0))
	return cv

func p_offset() -> void:
	await page("Offset", INK)
	var cols := [BLUE, Color("#6d86ff"), MINT]
	for k in 3:
		var at := Vector2(330 + 630 * k, 545)
		var s := shape(star(5, 158, 96), RED, "Star")
		put(s, at)
		var parent := s.get_parent()
		for j in 3:
			var o: Node2D = api._Geometry.offset_node(s, 33.0 * (3 - j), {"join": [1, 0, 2][k], "miter": 6.0})
			o.fill_color = cols[j]
			o.stroke_width = 0.0
			parent.add_child(o)
			parent.move_child(o, s.get_index())
		var inn: Node2D = api._Geometry.offset_node(s, -30.0, {"join": [1, 0, 2][k]})
		if inn:
			inn.fill_color = YEL
			inn.stroke_width = 0.0
			parent.add_child(inn)
	api.select([])
	await snap("offset")

## Recortar en plena faena: el tramo marcado en rojo bajo el ratón.
func p_trimred() -> void:
	await page("Trim", INK)
	for k in 8:
		disc(C + Vector2(0, -205).rotated(TAU * k / 8.0), 410, Color(0, 0, 0, 0), "Circle", PAPER, 9.0)
	api.select([])
	K.canvas.switch_tool("trim")
	await K.frames(10)
	await move(scr(gl(C + Vector2(0, -408))))
	await K.frames(10)
	await snap("trimred")

func ctl(n0: String) -> Control:
	for c in root.find_children(n0, "", true, false):
		if c is Control and c.is_visible_in_tree():
			return c
	return null

## La vista previa roja, con el panel de verdad al lado.
func p_preview() -> void:
	_rng.seed = 11
	await page("Whale", PAPER, false)
	var parts := whale()
	var ls: Array = []
	for k in 5:
		var cl := k < 2
		var c := ring_curve(parts[k].map(func(v): return v * 0.62), cl)
		if cl:
			c.add_point(c.get_point_position(0), c.get_point_in(0), c.get_point_out(0))
		var l := shape(shaky(c, 6.0, 15.0, cl), Color(0, 0, 0, 0), "Line", cl, 15.0 if k < 3 else 8.0)
		l.stroke_color = Color("#a9b8ff")
		put(l, Vector2(590, 560))
		ls.append(l)
	disc(Vector2(590 - 236, 522), 20, BLUE, "Eye")
	root.get_node("GlobalEvents").emit_safe("request_tool_panel", "bezier")
	await K.frames(10)
	api.select([ls[0]])
	await K.frames(10)
	var b := ctl("Tab_smooth")
	await tap(b.get_global_rect().get_center())
	await K.frames(30)
	await move(Vector2(960, 900))
	await K.frames(10)
	print("DATO panel ", ctl("Tab_smooth").get_global_rect())
	await snap("preview")

## Tarjeta de clic derecho sobre un trazado, con la fila «Path».
func p_card() -> void:
	await page("Leaf", MINT, false)
	var l := shape(leaf_curve(300, 620), GREEN, "Leaf", true, 0.0)
	put(l, Vector2(560, 540))
	l.rotation_degrees = 24
	var v := shape(ring_curve([[0, 300], [-14, 60], [6, -210]].map(func(q): return Vector2(q[0], q[1])), false), MINT, "Vein", false, 9.0)
	put(v, Vector2(560, 540))
	v.rotation_degrees = 24
	api.select([l])
	await K.frames(8)
	await move(scr(gl(Vector2(640, 420))))
	await btn(true, MOUSE_BUTTON_RIGHT)
	await btn(false, MOUSE_BUTTON_RIGHT)
	await K.frames(30)
	var card := root.find_child("QuickAccessCard", true, false) as Control
	print("DATO tarjeta ", card.get_global_rect() if card else null)
	await snap("card")

func p_grad() -> void:
	await page("Heart", PINK, true)
	var c := Curve2D.new()
	c.add_point(Vector2(0, 330), Vector2(130, -130), Vector2(-130, -130))
	c.add_point(Vector2(-340, -110), Vector2(0, 190), Vector2(0, -230))
	c.add_point(Vector2(0, -170), Vector2(-60, -190), Vector2(60, -190))
	c.add_point(Vector2(340, -110), Vector2(0, -230), Vector2(0, 190))
	var p := shape(c, RED, "Heart")
	put(p, C + Vector2(0, 10))
	api.select([p])
	await K.frames(6)
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = KEY_G
		e.physical_keycode = KEY_G
		e.pressed = down
		Input.parse_input_event(e)
		await K.frames(4)
	var g: Gradient = p.fill_gradient
	print("DATO degradado ", p.has_gradient_fill(), " ", g)
	if g:
		g.set_color(0, YEL)
		g.set_color(g.get_point_count() - 1, Color("#d81b60"))
		p.queue_redraw()
	await K.frames(20)
	await snap("grad")
