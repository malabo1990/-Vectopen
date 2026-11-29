## Memoria por elemento DENTRO de la app (VAL-39 / MEM-06): crea N
## rectángulos y N textos por la API (camino real) y mide cuánto ocupa cada
## uno, con historial y tras limpiarlo. Salida «BENCH clave=valor».
##   E2E_ENV="MEM_N=5000" test/run_e2e.sh memory_per_item_e2e
extends SceneTree

var K
var api

func _init() -> void:
	_run.call_deferred()
	create_timer(900.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func mem() -> float:
	return OS.get_static_memory_usage()

func objs() -> float:
	return Performance.get_monitor(Performance.OBJECT_COUNT)

func measure(label: String, n: int, make: Callable, hm) -> Array:
	await K.frames(4)
	var m0 := mem()
	var o0 := objs()
	var made: Array = []
	for i in n:
		made.append(make.call(i))
	await K.frames(6)
	var m1 := mem()
	var o1 := objs()
	hm.clear()
	await K.frames(6)
	var m2 := mem()
	print("BENCH %s_bytes=%.0f %s_bytes_sin_historial=%.0f %s_objetos=%.2f" % [label, (m1 - m0) / n, label, (m2 - m0) / n, label, (o1 - o0) / n])
	return made

func _run() -> void:
	var n := int(OS.get_environment("MEM_N")) if OS.has_environment("MEM_N") else 5000
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://memory_per_item")
	if not await K.boot("modern"):
		quit(1)
		return
	api = K.api
	var hm = root.get_node("HistoryManager")
	var ab: Node2D = await K.artboard(Vector2(4000, 4000), "Memoria", Color.WHITE)
	var side := int(ceil(sqrt(n)))
	var RR = load("res://script_gdscript/shapes/VectorRectangle.gd")
	var direct: Array = await measure("rect_directo", n, func(i):
		var r = RR.new(); r.size = Vector2(9, 9); r.position = Vector2((i % side) * 12, int(i / side) * 12); ab.add_child(r); return r, hm)
	for r in direct:
		r.free()
	await K.frames(6)
	var hidden: Array = await measure("rect_directo_oculto", n, func(i):
		var r = RR.new(); r.size = Vector2(9, 9); r.visible = false; ab.add_child(r); return r, hm)
	for r in hidden:
		r.free()
	await K.frames(6)
	var rects: Array = await measure("rect", n, func(i): return api.add_rect(Vector2((i % side) * 12, int(i / side) * 12), Vector2(9, 9), 0.0, "R%d" % i), hm)
	var r0: Node = rects[0]
	var kids := ""
	for c in r0.get_children(true):
		kids += "%s(%s) " % [c.name, c.get_class()]
	print("BENCH hijos_rect=%s" % kids)
	print("BENCH metas_rect=%s" % str(r0.get_meta_list()))
	for r in rects:
		r.queue_free()
	await K.frames(6)
	var stars: Array = await measure("estrella", n / 5, func(i): return api.add_star(Vector2((i % side) * 30, int(i / side) * 30), 11, 5), hm)
	for st in stars:
		st.queue_free()
	await K.frames(6)
	var ab2: Node2D = await K.artboard(Vector2(4000, 4000), "Textos", Color.WHITE)
	api.set_active_artboard(ab2)
	var tn := n / 5
	var texts: Array = await measure("texto", tn, func(i): return api.add_text(Vector2((i % side) * 60, int(i / side) * 30), "Texto %d" % i, 12, Color.BLACK), hm)
	var t0: Node = texts[0]
	var tk := ""
	for c in t0.get_children(true):
		tk += "%s(%s) " % [c.name, c.get_class()]
	print("BENCH hijos_texto=%s" % tk)
	# reparto: cuánto se libera al quitar cada pieza
	for piece in ["VectorRichText", "DisplayLabel"]:
		await K.frames(4)
		var mb := mem()
		for t in texts:
			var c: Node = t.get_node_or_null(piece)
			if c:
				t.remove_child(c)
				c.free()
		await K.frames(6)
		print("BENCH texto_pieza_%s=%.0f" % [piece, (mb - mem()) / tn])
	await K.frames(4)
	var mc := mem()
	for t in texts:
		t.queue_free()
	await K.frames(6)
	print("BENCH texto_contenedor=%.0f" % ((mc - mem()) / tn))
	K.check("medido", true)
	print("RESULT: OK")
	quit(0)
