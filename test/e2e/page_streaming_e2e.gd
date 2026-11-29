## «Dormir» páginas lejanas (CullManager.stream_artboards): con 24 páginas de
## 200 figuras, las lejanas se duermen (sus figuras se liberan) y al volver se
## despiertan iguales; nunca la activa, la de lo seleccionado ni una editada
## con deshacer pendiente; guardar con páginas dormidas no pierde nada.
extends SceneTree

var K
var api

func _init() -> void:
	_run.call_deferred()
	create_timer(400.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func shapes_of(ab: Node) -> int:
	return ab.get_children().filter(func(c): return c is VectorShape).size()

func total(pages: Array) -> int:
	var n := 0
	for p in pages:
		n += shapes_of(p)
	return n

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://streaming")
	if not await K.boot("modern"):
		quit(1)
		return
	api = K.api
	var hm = root.get_node("HistoryManager")
	var cull0 = K.canvas.get_node("CullManager")
	cull0.auto_stream = false   # durante la preparación
	var pages: Array = []
	for i in 24:
		var ab: Node2D = await K.artboard(Vector2(1000, 700), "P%02d" % i, Color.WHITE)
		ab.position = Vector2((i % 6) * 3500, int(i / 6) * 3000)
		api.set_active_artboard(ab)
		for k in 200:
			api.add_rect(Vector2(60 + (k % 20) * 45, 60 + int(k / 20) * 60), Vector2(30, 30), 0.0, "R%d" % k)
		pages.append(ab)
	hm.clear()
	await K.frames(10)
	K.check("documento de 24 × 200 figuras", total(pages) == 4800, str(total(pages)))
	var cull = K.canvas.get_node("CullManager")
	var cam: Camera2D = K.canvas.camera
	api.set_active_artboard(pages[0])
	cam.zoom = Vector2.ONE
	cam.position = pages[0].global_position + Vector2(500, 350)
	await K.frames(4)
	var mem0: float = K.memory_mb()
	# automático con 8 páginas o más (no hace falta encenderlo)
	cull.auto_stream = true
	K.check("documento normal (4800 elementos): no se duerme nada", not cull._big_document())
	cull.auto_stream_min_items = 4000   # como si fuera muy grande
	cull._items_tick = -1000
	K.check("automático en documentos muy grandes", cull.auto_stream and cull._big_document())
	var t0 := Time.get_ticks_msec()
	for f in 150:
		await process_frame
	var dormant: Array = pages.filter(func(p): return p.is_dormant)
	print("BENCH dormidas=%d memoria %.0f→%.0f MB tiempo=%d ms" % [dormant.size(), mem0, K.memory_mb(), Time.get_ticks_msec() - t0])
	K.check("las páginas lejanas se duermen", dormant.size() >= 15, str(dormant.size()))
	K.check("la activa (y la vista) no", not pages[0].is_dormant)
	K.check("dormidas: sus figuras se liberan", total(pages) <= 4800 - dormant.size() * 200 + 1, str(total(pages)))
	# volver a una página lejana: se despierta igual
	var far: Node2D = pages[23]
	cam.position = far.global_position + Vector2(500, 350)
	for f in 60:
		await process_frame
	K.check("al acercarse, la página despierta con sus 200 figuras", not far.is_dormant and shapes_of(far) == 200, "%s %d" % [far.is_dormant, shapes_of(far)])
	# selección: la página de lo seleccionado no se duerme
	var p5: Node2D = pages[5]
	cam.position = p5.global_position + Vector2(500, 350)
	for f in 40:
		await process_frame
	var r5: Node = p5.get_children().filter(func(c): return c is VectorShape)[0]
	K.canvas.switch_tool("move")
	api.select([r5])
	await K.frames(4)
	cam.position = pages[0].global_position + Vector2(500, 350)
	for f in 120:
		await process_frame
	K.check("la página con algo seleccionado no se duerme", not p5.is_dormant and is_instance_valid(r5))
	api.select([])
	# editar con deshacer pendiente: no se duerme (el deshacer seguiría vivo)
	var p7: Node2D = pages[7]
	cam.position = p7.global_position + Vector2(500, 350)
	for f in 40:
		await process_frame
	var r7: Node2D = p7.get_children().filter(func(c): return c is VectorShape)[0]
	var pos7 := r7.position
	api.set_prop(r7, "position", pos7 + Vector2(100, 0))
	cam.position = pages[0].global_position + Vector2(500, 350)
	for f in 120:
		await process_frame
	K.check("una página editada con deshacer pendiente no se duerme", not p7.is_dormant)
	api.undo()
	await K.frames(3)
	K.check("…y deshacer funciona", is_instance_valid(r7) and r7.position.is_equal_approx(pos7))
	# guardar con páginas dormidas
	hm.clear()
	for f in 120:
		await process_frame
	var n_dormant := pages.filter(func(p): return p.is_dormant).size()
	# exportar una página dormida: se despierta para exportarla entera
	var sleeping: Array = pages.filter(func(p): return p.is_dormant)
	if not sleeping.is_empty():
		var VE = load("res://script_gdscript/system/vector_export.gd")
		var d: Dictionary = VE.collect(sleeping[0])
		K.check("exportar una página dormida la exporta entera", (d["items"] as Array).size() >= 200, str((d["items"] as Array).size()))
	cull.auto_stream = false
	var CS = load("res://scripts/canvas/canvas_serializer.gd")
	var path := ProjectSettings.globalize_path("user://streaming/doc.vtc")
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	K.check("guardar el documento", CS.write_vtc(path, K.cont))
	for p in K.cont.get_children():
		if p.is_in_group("artboards"):
			K.cont.remove_child(p)
			p.free()
	CS.rebuild_from_vtc(K.cont, path)
	await K.frames(10)
	var n_after := 0
	for p in K.cont.get_children():
		if p.is_in_group("artboards"):
			if p.has_method("wake_now"):
				p.wake_now()
			n_after += shapes_of(p)
	K.check("guardar con %d páginas dormidas no pierde figuras" % n_dormant, n_after == 4800, str(n_after))
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
