## Maquetación editorial (informe §5) — lo que faltaba:
##   · índice de páginas que se actualiza solo (renombrar / añadir) y sigue
##     haciéndolo tras guardar y abrir;
##   · combinación de datos con IMÁGENES (marcador «{foto}» → la foto de la
##     fila, encajada en su marco);
##   · maestras distintas para pares (izquierda) e impares (derecha);
##   · pliegos enfrentados (1 sola a la derecha, luego 2-3…) con deshacer;
##   · controles en el panel Páginas.
extends SceneTree

var K
var api
const MP = preload("res://script_gdscript/shapes/master_pages.gd")
const PF = preload("res://script_gdscript/text/page_fields.gd")

func _init() -> void:
	_run.call_deferred()
	create_timer(300.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://editorial")
	if not await K.boot("modern"):
		quit(1)
		return
	api = K.api
	var p1: Node2D = await K.artboard(Vector2(600, 800), "Portada", Color.WHITE)
	var p2: Node2D = await K.artboard(Vector2(600, 800), "Capítulo", Color.WHITE)
	var p3: Node2D = await K.artboard(Vector2(600, 800), "Final", Color.WHITE)
	await K.frames(3)
	# ── índice que se actualiza solo ──
	api.set_active_artboard(p1)
	var toc = api.make_toc(Vector2(40, 40))
	await K.frames(3)
	K.check("índice creado con las 3 páginas", String(toc.get_meta("text")).contains("Capítulo\t2"), String(toc.get_meta("text")))
	api.set_prop(p2, "name", "Capítulo uno")
	await K.frames(4)
	K.check("renombrar una página actualiza el índice", String(toc.get_meta("text")).contains("Capítulo uno\t2"), String(toc.get_meta("text")))
	var p4 = api.add_artboard(Vector2(600, 800), "Anexo")
	await K.frames(4)
	K.check("añadir una página actualiza el índice", String(toc.get_meta("text")).contains("Anexo\t4"), String(toc.get_meta("text")))
	api.undo()
	await K.frames(4)
	K.check("deshacer: el índice vuelve", not String(toc.get_meta("text")).contains("Anexo"), String(toc.get_meta("text")))
	# ── combinación de datos con fotos ──
	var dir := ProjectSettings.globalize_path("user://editorial")
	DirAccess.make_dir_recursive_absolute(dir)
	for spec in [["roja.png", Color.RED, Vector2i(200, 100)], ["azul.png", Color.BLUE, Vector2i(80, 160)]]:
		var im := Image.create(spec[2].x, spec[2].y, false, Image.FORMAT_RGBA8)
		im.fill(spec[1])
		im.save_png(dir.path_join(spec[0]))
	var csv := dir.path_join("fichas.csv")
	var f := FileAccess.open(csv, FileAccess.WRITE)
	f.store_string("nombre,foto\nManzana,roja.png\nCielo,azul.png\n")
	f.close()
	api.set_active_artboard(p3)
	var frame = api.add_rect(Vector2(100, 100), Vector2(120, 120), 0.0, "{foto}")
	var label = api.add_text(Vector2(40, 180), "{nombre}", 18, Color.BLACK)
	var tpl = api.group([frame, label])
	await K.frames(3)
	var pages: Array = api.data_merge(tpl, csv)
	await K.frames(6)
	var sprites: Array = []
	for pg in pages:
		for n in (pg as Node).find_children("*", "Sprite2D", true, false):
			sprites.append(n)
	K.check("combinar datos: una foto por ficha", sprites.size() == 2, str(sprites.size()))
	if sprites.size() == 2:
		var s0: Sprite2D = sprites[0]
		var shown := Vector2(s0.texture.get_size()) * s0.scale
		K.check("la foto cabe en su marco (120×120)", shown.x <= 120.5 and shown.y <= 120.5 and maxf(shown.x, shown.y) > 119.0, str(shown))
		var cols := sprites.map(func(s): return (s as Sprite2D).texture.get_image().get_pixel(1, 1))
		K.check("cada ficha con SU foto (roja y azul)", cols.has(Color.RED) and cols.has(Color.BLUE), str(cols))
	# ── maestras pares / impares ──
	var mi: Node2D = await K.artboard(Vector2(600, 800), "Maestra izquierda", Color.WHITE)
	var md: Node2D = await K.artboard(Vector2(600, 800), "Maestra derecha", Color.WHITE)
	api.set_master_page(mi, true)
	api.set_master_page(md, true)
	await K.frames(3)
	api.use_master_parity(mi, md)
	await K.frames(4)
	var plist: Array = PF.pages(K.canvas.get_tree())
	K.check("página 1 (impar) usa la derecha; la 2 la izquierda; la 3 la derecha",
		String(plist[0].get_meta(MP.USE_META, "")) == "Maestra derecha" and String(plist[1].get_meta(MP.USE_META, "")) == "Maestra izquierda" and String(plist[2].get_meta(MP.USE_META, "")) == "Maestra derecha",
		str(plist.map(func(p): return p.get_meta(MP.USE_META, ""))))
	# ── pliegos enfrentados ──
	var pos0: Array = plist.map(func(p): return (p as Node2D).position)
	api.arrange_spreads()
	await K.frames(3)
	var w: float = plist[0].artboard_size.x
	K.check("pliegos: la 1 a la derecha, la 2 a su izquierda en la fila siguiente y la 3 pegada a la 2",
		absf(plist[0].position.x - plist[2].position.x) < 0.5 and absf(plist[2].position.x - plist[1].position.x - w) < 0.5 and absf(plist[1].position.y - plist[2].position.y) < 0.5 and plist[1].position.y > plist[0].position.y,
		str(plist.map(func(p): return p.position)))
	api.undo()
	await K.frames(3)
	K.check("deshacer los pliegos", plist.map(func(p): return (p as Node2D).position) == pos0)
	# ── panel Páginas ──
	var cb: CheckBox = root.find_child("MasterParity", true, false)
	var bs: Button = root.find_child("ArrangeSpreads", true, false)
	K.check("panel: «Distinta para pares e impares» y «Organizar en pliegos»", cb != null and bs != null)
	# ── el índice sigue vivo tras guardar y abrir ──
	await K.save_reload("editorial")
	var tocs: Array = PF.tocs(K.canvas.get_tree())
	K.check("tras abrir, el índice sigue marcado como índice", tocs.size() == 1, str(tocs.size()))
	if tocs.size() == 1:
		var pg1: Node = PF.pages(K.canvas.get_tree())[0]
		api.set_prop(pg1, "name", "Cubierta")
		await K.frames(4)
		K.check("…y se actualiza", String(tocs[0].get_meta("text")).contains("Cubierta\t1"), String(tocs[0].get_meta("text")))
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
