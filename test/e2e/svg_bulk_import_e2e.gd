# =============================================================================
# IMPORTAR SVG ENORME con lotes nativos (fast_svg.rs + bulk.rs):
#   · importa SVG_PATH con el importador de la app (import_any), mide el
#     tiempo, cuenta las figuras y guarda una captura;
#   · con SVG_CMP=1 importa también por el camino GDScript (VECTOPEN_IO
#     ignorado: _import_svg_bulk desactivado) y compara las dos imágenes.
#   E2E_ENV="SVG_PATH=/ruta.svg SVG_N=50000" test/run_e2e.sh svg_bulk_import_e2e
# =============================================================================
extends SceneTree

var K

func _init() -> void:
	_run.call_deferred()
	create_timer(1500.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func bench(k: String, v) -> void:
	print("BENCH %s=%s" % [k, str(v)])

func count(n: Node) -> int:
	var c := 0
	for ch in n.get_children():
		if ch is BulkTile:
			c += (ch as BulkTile).count
		elif ch is VectorShape or ch is Path2D:
			c += 1
		elif ch is Node2D and String(ch.get_meta("shape_type", "")) == "group":
			c += count(ch)
	return c

func mem_mb() -> int:
	return OS.get_static_memory_usage() >> 20

func import_once(path: String, ab: Node2D) -> Node2D:
	var iem = root.get_node("ImportExportManager")
	var t0 := Time.get_ticks_msec()
	var r: Dictionary = iem.import_any(path, ab)
	bench("importar_ms", Time.get_ticks_msec() - t0)
	return r.get("node") as Node2D

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://svg_bulk_import")
	if not await K.boot("smart"):
		quit(1)
		return
	var path := OS.get_environment("SVG_PATH")
	var n_exp := int(OS.get_environment("SVG_N")) if OS.has_environment("SVG_N") else -1
	var ab: Node2D = await K.artboard(Vector2(1200, 900), "SVG", Color.WHITE)
	await K.look_at(ab, 0.5)
	var m0 := mem_mb()
	var g := import_once(path, ab)
	await K.frames(10)
	bench("memoria_estatica_mb", mem_mb() - m0)
	K.check("se importa", g != null)
	if g == null:
		quit(1)
		return
	var tiles := g.get_children().filter(func(c): return c is BulkTile).size()
	bench("bloques", tiles)
	var n := count(g)
	bench("figuras", n)
	K.check("todas las figuras (%d)" % n_exp, n_exp < 0 or n == n_exp, str(n))
	K.check("en lotes (bloques nativos)", tiles > 0)
	var cam: Camera2D = K.canvas.camera
	cam.position = g.global_position + Vector2(300, 200)
	cam.zoom = Vector2.ONE * 2.0
	await K.frames(15)
	await RenderingServer.frame_post_draw
	var img_a := root.get_texture().get_image()
	img_a.save_png("user://svg_bulk_nativo.png")
	if OS.has_environment("SVG_CMP"):
		# el mismo SVG por el camino de siempre (GDScript), en el mismo sitio
		var pos := g.position
		g.get_parent().remove_child(g)
		g.free()
		var BG = load("res://script_gdscript/canvas/bulk_geom.gd")
		var io_save = BulkTile._io
		BulkTile._io = null
		BulkTile._io_checked = true
		var g2 := import_once(path, ab)
		BulkTile._io = io_save
		g2.position = pos
		await K.frames(15)
		await RenderingServer.frame_post_draw
		var img_b := root.get_texture().get_image()
		img_b.save_png("user://svg_bulk_gdscript.png")
		var diff := 0
		var tot := 0
		for y in range(150, img_a.get_height() - 150, 2):
			for x in range(200, img_a.get_width() - 700, 2):
				tot += 1
				var a := img_a.get_pixel(x, y)
				var b := img_b.get_pixel(x, y)
				if absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b) > 0.25:
					diff += 1
		var pct := 100.0 * diff / maxf(tot, 1)
		bench("diferencia_con_gdscript_pct", snappedf(pct, 0.01))
		K.check("se ve igual que por el camino GDScript (< 1 %)", pct < 1.0, "%.2f %%" % pct)
		K.check("mismas figuras por los dos caminos", count(g2) == n, "%d / %d" % [count(g2), n])
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
