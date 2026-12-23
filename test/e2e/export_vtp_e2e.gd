extends SceneTree
# EXPORTAR A .VTP y detalles de la exportación: página, selección, objeto
# dentro de un grupo, documento entero con maestra; se reabre y se compara el
# dibujo. El documento abierto no debe cambiar. Transparencia sin oscurecer.
var K
var api
const D := "user://vtp_export/"
func _init() -> void:
	_run.call_deferred()
	create_timer(80.0).timeout.connect(func() -> void: quit(2))
func diff(a: Image, b: Image) -> float:
	if a.get_size() != b.get_size():
		return 100.0
	a.convert(Image.FORMAT_RGB8)
	b.convert(Image.FORMAT_RGB8)
	return a.compute_image_metrics(b, false).get("mean", 255.0)
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://vtp_kit")
	await K.boot("smart")
	api = K.api
	var iem = root.get_node("ImportExportManager")
	var pm = root.get_node("ProjectManager")
	DirAccess.make_dir_recursive_absolute(D)
	for f in DirAccess.get_files_at(D):
		DirAccess.remove_absolute(D + f)
	var ab: Node2D = api.add_artboard(Vector2(600, 400), "Portada")
	await K.frames(4)
	ab.fill_color = Color(0.95, 0.9, 0.8)
	var a: Node2D = api.add_rect(Vector2(120, 100), Vector2(140, 100))
	api.set_pattern(a, "lib:stripes")
	var id: String = api.add_global_color("Marca", Color(0.8, 0.1, 0.3))
	var b: Node2D = api.add_ellipse(Vector2(320, 110), Vector2(120, 120))
	api.apply_global_color(id, [b], "fill")
	api.add_effect(b, "Drop Shadow", {})
	var t: Node2D = api.add_text(Vector2(60, 220), "Texto editable", 40, Color.NAVY_BLUE)
	var c: Node2D = api.add_star(Vector2(480, 110), 50.0, 5)
	api.add_filter(c, "neon")
	var g1: Node2D = api.add_rect(Vector2(420, 300), Vector2(60, 60))
	var g2: Node2D = api.add_ellipse(Vector2(500, 300), Vector2(60, 60))
	var g: Node2D = api.group([g1, g2])
	g.position += Vector2(10, 5)
	await K.frames(10)
	var n_pages: int = api.artboards().size()
	var before: String = String(pm.project.file_path)
	var ref: Image = await ab.render_to_image(1.0)

	K.check("exportar página a .vtp", await api.export(D + "pagina.vtp", ab))
	K.check("exportar documento entero", await api.export(D + "doc.vtp", ab, {"document": true}))
	K.check("exportar selección", await iem.export_nodes(ab, [t, b], "VTP", D + "sel.vtp") == OK)
	K.check("exportar un objeto de un grupo (.vtp)", await iem.export_nodes(ab, [g2], "VTP", D + "nieto.vtp") == OK)
	K.check("el documento abierto sigue igual", api.artboards().size() == n_pages and String(pm.project.file_path) == before and is_instance_valid(a) and a.get_parent() == ab)

	# PNG de un objeto dentro de un grupo: antes salía vacío
	K.check("PNG de un objeto de un grupo", await iem.export_nodes(ab, [g2], "PNG", D + "nieto.png") == OK)
	var ni := Image.load_from_file(D + "nieto.png")
	K.check("… y no sale vacío", ni != null and ni.get_pixel(ni.get_width() / 2, ni.get_height() / 2).a > 0.9)
	# transparencia: rojo al 50 % sigue siendo rojo puro
	var r: Node2D = api.add_rect(Vector2(300, 330), Vector2(40, 40))
	r.fill_color = Color(1, 0, 0, 0.5)
	r.stroke_width = 0.0
	await K.frames(4)
	await iem.export_nodes(ab, [r], "PNG", D + "rojo.png", {"transparent": true})
	var px := Image.load_from_file(D + "rojo.png").get_pixel(20, 20)
	K.check("rojo al 50 % sin oscurecer", px.r > 0.97 and absf(px.a - 0.5) < 0.02, str(px))
	# la sombra entra en el recorte de la selección
	await iem.export_nodes(ab, [b], "PNG", D + "sombra.png")
	K.check("la selección incluye su sombra", Image.load_from_file(D + "sombra.png").get_width() > 126, str(Image.load_from_file(D + "sombra.png").get_size()))
	for f in ["svg", "pdf", "eps", "png", "jpg", "webp", "vop", "tscn", "scn"]:
		K.check("exportar ." + f, await api.export(D + "todo." + f, ab) and FileAccess.get_file_as_bytes(D + "todo." + f).size() > 500)
	var img2 := Image.create(30, 20, false, Image.FORMAT_RGB8)
	img2.fill(Color.GREEN)
	img2.save_png(D + "foto.png")
	var cv: Dictionary = await iem.convert_file(D + "foto.png", "VTP")
	K.check("convertir PNG a .vtp", cv["ok"], str(cv))

	# reabrir
	for f in [["pagina.vtp", 1], ["doc.vtp", n_pages], ["sel.vtp", 1], ["nieto.vtp", 1], ["foto.vtp", 1]]:
		var ok: bool = pm.load_project(ProjectSettings.globalize_path(D + f[0]))
		await K.frames(25)
		var pages: Array = api.artboards()
		K.check("reabrir %s: %d páginas" % f, ok and pages.size() == f[1], str(pages.size()))
		if pages.is_empty():
			continue
		var p: Node2D = pages[0]
		for q in pages:
			if String(q.name) == "Portada":
				p = q
		p.wake_now()
		await K.frames(10)
		match f[0]:
			"pagina.vtp", "doc.vtp":
				var now: Image = await p.render_to_image(1.0)
				var d := diff(ref, now)
				K.check("%s se ve igual" % f[0], d < 0.6, "%.3f" % d)
				K.check("%s lleva el color global" % f[0], api.global_colors().size() == 1)
				K.check("%s: el texto sigue siendo texto" % f[0], api.find("Texto", p) != null or p.get_children().any(func(n) -> bool: return String(n.get_meta("text", "")) == "Texto editable"))
			"sel.vtp":
				K.check("selección: 2 objetos en su página", api.shapes(p).size() == 2, str(api.shapes(p).size()))
				var im: Image = await p.render_to_image(1.0)
				K.check("selección: nada fuera de la página", im.get_size().x > 200 and api.shapes(p).all(func(n) -> bool: return Rect2(Vector2.ZERO, p.artboard_size).grow(2).has_point(n.position)), str(p.artboard_size))
			"nieto.vtp":
				K.check("nieto: centrado en su página", api.shapes(p).size() == 1 and api.shapes(p)[0].position.distance_to(p.artboard_size / 2.0) < 3.0, "%s %s" % [api.shapes(p)[0].position if api.shapes(p).size() else null, p.artboard_size])
	print("RESULT: OK" if K.fails == 0 else "RESULT: %d FAIL" % K.fails)
	quit()
