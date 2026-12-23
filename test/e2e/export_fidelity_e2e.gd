extends SceneTree
# FIDELIDAD AL EXPORTAR: una casilla por tipo de objeto. Escribe ref.png,
# fid.svg y fid.pdf (y la lista de casillas) en user://fidelity para que
# tools/export_fidelity.py los compare casilla a casilla.
const CELL := 120.0
const COLS := 8
var K
var api
var ab: Node2D
var names: Array = []
var fails: Array = []
func _init() -> void:
	_run.call_deferred()
	create_timer(80.0).timeout.connect(func() -> void: quit(2))
func at() -> Vector2:
	var i := names.size() - 1
	return Vector2((i % COLS + 0.5) * CELL, (i / COLS + 0.5) * CELL)
func case(name: String, f: Callable) -> void:
	names.append(name)
	var r = f.call(at())
	if r == null or (r is bool and not r):
		fails.append(name)
func rect(c: Vector2, s := Vector2(70, 60), col := Color(0.2, 0.5, 0.9)) -> Node2D:
	var r: Node2D = api.add_rect(c, s)
	api.set_prop(r, "fill_color", col)
	return r
func grad() -> Gradient:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	g.colors = PackedColorArray([Color.RED, Color.YELLOW, Color.BLUE])
	return g
func fx(c: Vector2, type: String, p := {}) -> Node2D:
	var r := rect(c)
	api.add_effect(r, type, p)
	return r
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://fid_kit")
	await K.boot("smart")
	api = K.api
	var img := Image.create(60, 40, false, Image.FORMAT_RGBA8)
	for y in 40:
		for x in 60:
			img.set_pixel(x, y, Color(x / 60.0, y / 40.0, 0.4))
	ab = api.add_artboard(Vector2(CELL * COLS, CELL * 6), "Fidelidad")
	await K.frames(4)
	case("rect", func(c): return rect(c))
	case("rect borde interior", func(c):
		var r := rect(c); r.stroke_width = 10.0; r.stroke_color = Color.BLACK; r.set("stroke_align", 1); return r)
	case("rect borde exterior", func(c):
		var r := rect(c); r.stroke_width = 10.0; r.stroke_color = Color.BLACK; r.set("stroke_align", 2); return r)
	case("borde discontinuo", func(c):
		var r := rect(c); r.stroke_width = 5.0; r.stroke_color = Color.BLACK; api.set_prop(r, "stroke_style", 1); return r)
	case("elipse girada", func(c):
		var e: Node2D = api.add_ellipse(c, Vector2(90, 40)); e.fill_color = Color.ORANGE; e.rotation = 0.6; return e)
	case("estrella redondeada", func(c):
		var e: Node2D = api.add_star(c, 45.0, 5); e.fill_color = Color.GOLD; return e)
	for t in 4:
		case("degradado tipo %d" % t, func(c):
			var r := rect(c, Vector2(90, 50)); r.fill_gradient = grad(); r.fill_gradient_type = t; r.fill_gradient_angle = 30.0 if t == 0 else 0.0; r.queue_redraw(); return r)
	case("degradado con tiradores", func(c):
		var r := rect(c, Vector2(90, 50)); r.fill_gradient = grad(); r.fill_gradient_type = 0
		r.fill_gradient_p0 = Vector2(0.3, 0.5); r.fill_gradient_p1 = Vector2(0.7, 0.5); r.queue_redraw(); return r)
	case("degradado semitransparente", func(c):
		var g := Gradient.new(); g.colors = PackedColorArray([Color(1, 0, 0, 1), Color(0, 0, 1, 0)])
		var r := rect(c, Vector2(90, 50)); r.fill_gradient = g; r.queue_redraw(); return r)
	case("trazado con degradado", func(c):
		var p: Node2D = api.add_path(PackedVector2Array([c + Vector2(-40, 30), c + Vector2(0, -35), c + Vector2(40, 30)]), true)
		p.fill_color = Color.RED; p.set("stroke_gradient", grad()); p.stroke_width = 8.0; p.queue_redraw(); return p)
	case("trazado grosor variable", func(c):
		var p: Node2D = api.add_path(PackedVector2Array([c + Vector2(-45, 20), c + Vector2(0, -20), c + Vector2(45, 20)]), false)
		p.stroke_width = 16.0; p.stroke_color = Color.DARK_GREEN
		p.set("stroke_profile", PackedVector2Array([Vector2(0, 0.1), Vector2(0.5, 1.0), Vector2(1, 0.1)])); return p)
	case("borde con degradado", func(c):
		var r := rect(c, Vector2(70, 60), Color(0, 0, 0, 0)); r.stroke_width = 12.0; r.stroke_color = Color.BLACK; r.set("stroke_gradient", grad()); r.queue_redraw(); return r)
	case("malla de degradado", func(c):
		var r := rect(c, Vector2(90, 60)); var MF = load("res://script_gdscript/shapes/mesh_fill.gd")
		var pts := PackedVector2Array(); var cs := PackedColorArray()
		for j in 3:
			for i in 3:
				pts.append(Vector2(i * 45.0 - 45.0, j * 30.0 - 30.0)); cs.append(Color.from_hsv((i + j * 3) / 9.0, 0.8, 0.95))
		MF.set_mesh(r, {"cols": 3, "rows": 3, "pts": pts, "colors": cs}); return r)
	case("patrón", func(c):
		var r := rect(c, Vector2(90, 60)); return r if api.set_pattern(r, "lib:stripes") else null)
	case("patrón en borde", func(c):
		var r := rect(c, Vector2(80, 60), Color.WHITE); r.stroke_width = 14.0; r.stroke_color = Color.BLACK; return r if api.set_stroke_pattern(r, "lib:stripes") else null)
	case("imagen", func(c): return api.add_image(img, c))
	case("texto con trazo", func(c):
		var t: Node2D = api.add_text(c - Vector2(45, 25), "Ágil", 40, Color.CRIMSON); api.set_prop(t, "stroke_color", Color.BLACK); api.set_prop(t, "stroke_width", 2.0); return t)
	case("sombra", func(c): return fx(c, "Drop Shadow"))
	for t in ["Inner Shadow", "Outline", "Blur", "Color Overlay", "Gradient Overlay", "Inner Glow", "Bevel Emboss", "Extrusion"]:
		case(t, func(c): return fx(c, t))
	case("texto con sombra", func(c):
		var t: Node2D = api.add_text(c - Vector2(45, 25), "Luz", 40, Color.CRIMSON); api.add_effect(t, "Drop Shadow", {}); return t)
	case("grupo con desenfoque", func(c):
		var g: Node2D = api.group([rect(c - Vector2(15, 0), Vector2(40, 40)), rect(c + Vector2(15, 10), Vector2(40, 40), Color.RED)]); api.add_effect(g, "Blur", {}); return g)
	for t in ["grain", "duotone", "neon", "halftone", "pixelate"]:
		case("filtro " + t, func(c):
			var r := rect(c); api.add_filter(r, t); return r)
	case("shader", func(c):
		var r := rect(c); return r if not api.shader_templates().is_empty() and api.apply_shader(r, String(api.shader_templates()[0])) else null)
	case("efecto forma zigzag", func(c):
		var r := rect(c); api.add_path_effect(r, "Zig Zag"); return r)
	case("máscara", func(c):
		var m: Node2D = api.add_ellipse(c, Vector2(70, 70)); return m if api.make_mask(m, [rect(c + Vector2(15, 15), Vector2(80, 60), Color.RED)]) else null)
	case("fusión multiplicar", func(c):
		rect(c - Vector2(12, 0), Vector2(50, 60), Color.YELLOW); var b := rect(c + Vector2(12, 0), Vector2(50, 60), Color.CYAN); api.set_prop(b, "blend_mode", "multiply"); return b)
	case("tabla", func(c): return api.add_table(Rect2(c - Vector2(50, 40), Vector2(100, 80)), 3, 2, [["A", "B"], ["1", "2"], ["3", "4"]], {"font_size": 12}))
	case("texto en trazado", func(c):
		var cv := Curve2D.new(); cv.add_point(c + Vector2(-50, 20), Vector2.ZERO, Vector2(20, -50)); cv.add_point(c + Vector2(50, 20), Vector2(-20, -50))
		var p: Node2D = api.add_curve(cv); var t: Node2D = api.add_text(c, "Curva bonita", 16); return api.text_on_path(t, p, {}))
	case("grupo semitransparente", func(c):
		var g: Node2D = api.group([rect(c - Vector2(15, 0), Vector2(40, 40)), rect(c + Vector2(15, 10), Vector2(40, 40), Color.RED)]); g.modulate.a = 0.5; return g)
	case("fusión (blend)", func(c): return api.make_blend(rect(c - Vector2(35, 0), Vector2(20, 20), Color.RED), rect(c + Vector2(35, 0), Vector2(20, 40), Color.BLUE), {"steps": 4}))
	case("3D", func(c): return api.add_primitive("cube", c, 90.0))
	case("trazo doble", func(c):
		var r := rect(c); r.stroke_width = 12.0; r.stroke_color = Color.BLACK; api.set_prop(r, "stroke_style", 4); return r)
	case("degradado girado + sombra girada", func(c):
		var r := rect(c, Vector2(80, 40)); r.fill_gradient = grad(); r.rotation = 0.7; api.add_effect(r, "Drop Shadow", {"offset_x": 10.0}); r.queue_redraw(); return r)
	case("maniquí", func(c): return api.add_mannequin(c, "stand", 100.0))
	await K.frames(20)
	DirAccess.make_dir_recursive_absolute("user://fidelity")
	for f in DirAccess.get_files_at("user://fidelity"):
		DirAccess.remove_absolute("user://fidelity/" + f)
	var iem = root.get_node("ImportExportManager")
	print("SIN CREAR: ", fails)
	print("AVISOS: ", iem.vector_warnings(ab))
	K.check("PNG", await iem.export_nodes(ab, [], "PNG", "user://fidelity/ref.png", {"scale": 2.0}) == OK)
	for f in ["svg", "pdf", "eps"]:
		var t := Time.get_ticks_msec()
		K.check(f.to_upper(), await iem.export_nodes(ab, [], f.to_upper(), "user://fidelity/fid.%s" % f, {}) == OK)
		print("TIEMPO %s %d ms" % [f, Time.get_ticks_msec() - t])
	FileAccess.open("user://fidelity/cells.json", FileAccess.WRITE).store_string(JSON.stringify({"cell": CELL, "cols": COLS, "names": names}))
	print("RESULT: OK" if K.fails == 0 else "RESULT: %d FAIL" % K.fails)
	quit()
