# =============================================================================
# 3D PARA DISEÑO: figuras 3D básicas (8 tipos, desde el panel), PATRONES como
# textura (en la figura y en la extrusión), EFECTOS DE FORMA (onda, zigzag)
# que deforman la extrusión — puestos en el 3D o en el dibujo de origen —,
# deshacer y guardar / abrir.
# =============================================================================
extends SceneTree
var K
var api
func _init() -> void:
	_run.call_deferred()
	create_timer(200.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _verts(m) -> int:
	var mi: MeshInstance3D = m._current_imported_scene.get_child(0)
	var n := 0
	for s in mi.mesh.get_surface_count():
		n += (mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	return n

func _has_tex(m) -> bool:
	var mi: MeshInstance3D = m._current_imported_scene.get_child(0)
	if mi.material_override is StandardMaterial3D and (mi.material_override as StandardMaterial3D).albedo_texture != null:
		return true
	if mi.mesh:
		for s in mi.mesh.get_surface_count():
			var mt := mi.mesh.surface_get_material(s) as StandardMaterial3D
			if mt and mt.albedo_texture:
				return true
	return false

func _visible_px(m: Node2D, bg: Color) -> int:
	var img: Image = root.get_texture().get_image()
	var n := 0
	var xf := m.get_global_transform_with_canvas()
	for y in range(int(-m.size.y * 0.5), int(m.size.y * 0.5), 4):
		for x in range(int(-m.size.x * 0.5), int(m.size.x * 0.5), 4):
			var p := Vector2i(xf * Vector2(x, y))
			if p.x < 0 or p.y < 0 or p.x >= img.get_width() or p.y >= img.get_height():
				continue
			var c := img.get_pixelv(p)
			if absf(c.r - bg.r) + absf(c.g - bg.g) + absf(c.b - bg.b) > 0.1:
				n += 1
	return n

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://model3d_shapes_fx")
	if not await K.boot("modern"):
		quit(1); return
	api = K.api
	var bg := Color(0.96, 0.96, 0.97)
	var ab: Node2D = await K.artboard(Vector2(1300, 700), "Figuras", bg)
	await K.look_at(ab, 0.0)
	# 1. figuras básicas: la primera desde el botón del panel 3D
	api.select([])
	var tb: Node = root.find_child("ModernBottomToolbar", true, false)
	(tb.find_child("Tool_model3d", true, false) as Button).pressed.emit()
	await K.frames(6)
	var panel: Control = root.find_child("model3d", true, false)
	var addb: Button = panel.find_child("Add_cube", true, false)
	K.check("el panel 3D tiene los botones de figuras 3D", addb != null)
	if addb:
		addb.pressed.emit()
	await K.frames(4)
	var cube = null
	for n in ab.find_children("*", "", true, false):
		if n.has_method("is_primitive") and n.is_primitive():
			cube = n
	K.check("«Cubo» del panel añade un cubo 3D", cube != null and cube.prim_kind == "cube")
	cube.position = Vector2(110, 160)
	var prims := [cube]
	var kinds := ["sphere", "cylinder", "cone", "pyramid", "torus", "capsule", "prism"]
	for i in kinds.size():
		prims.append(api.add_primitive(kinds[i], Vector2(270 + (i % 4) * 300, 160 + int((i + 1) / 4) * 330 if i >= 3 else 160), 220.0))
	# colocar en rejilla 4×2
	for i in prims.size():
		prims[i].position = Vector2(160 + (i % 4) * 300, 170 + int(i / 4) * 340)
		prims[i].size = Vector2(220, 220)
	for i in 40: await process_frame
	await K.shot("figuras")
	var all_ok := true
	for p in prims:
		if _visible_px(p, bg) < 150:
			all_ok = false
			print("  invisible: ", p.prim_kind, " ", _visible_px(p, bg))
	K.check("las 8 figuras 3D se ven", all_ok)
	# cambiar tipo con deshacer
	api.select([prims[1]])
	await K.frames(4)
	panel.sync()
	(panel.find_child("Prim_torus", true, false) as Button).pressed.emit()
	await K.frames(3)
	K.check("cambiar el tipo desde el panel (esfera → toro)", prims[1].prim_kind == "torus")
	api.undo()
	await K.frames(3)
	K.check("Ctrl+Z vuelve a esfera", prims[1].prim_kind == "sphere")
	# 2. patrón como textura
	var pids: Array = api.pattern_ids()
	K.check("hay patrones", not pids.is_empty())
	api.set_pattern(prims[0], String(pids[0]))
	api.set_pattern(prims[1], String(pids[min(3, pids.size() - 1)]))
	for i in 20: await process_frame
	K.check("patrón en el cubo → textura 3D", _has_tex(prims[0]))
	K.check("patrón en la esfera → textura 3D", _has_tex(prims[1]))
	await K.shot("patrones")
	# guardar / abrir
	var path := OS.get_cache_dir().path_join("vectopen_prims.vtp")
	var dr = root.get_node("DataRepository")
	var saved: String = dr.save_project(path)
	K.check("guardar y abrir", saved != "" and dr.load_project(saved))
	await K.frames(10)
	var found := 0
	var tex_ok := false
	for a in K.canvas.get_node("ArtboardsContainer").get_children():
		if a.has_method("wake_now"):
			a.wake_now()
		for n in a.find_children("*", "", true, false):
			if n.has_method("is_primitive") and n.is_primitive():
				found += 1
				if n.prim_kind == "cube":
					for i in 5: await process_frame
					tex_ok = _has_tex(n)
	K.check("al abrir: las 8 figuras", found == 8, str(found))
	K.check("al abrir: el cubo conserva su patrón", tex_ok)
	DirAccess.remove_absolute(path)
	# 3. efectos de forma en la extrusión
	ab = api.artboard()
	for c in ab.get_children():
		if c.has_method("is_primitive"):
			c.queue_free()
	await K.frames(4)
	var star: Node2D = api.add_star(Vector2(300, 350), 150.0, 5, 0.5)
	api.set_prop(star, "fill_color", Color(0.95, 0.5, 0.2))
	var m = api.to_3d(star)
	for i in 10: await process_frame
	var v0 := _verts(m)
	api.add_effect(m, "Wave", {"amplitude": 25.0, "length": 80.0})
	for i in 10: await process_frame
	var v1 := _verts(m)
	K.check("Onda en el 3D: la extrusión se deforma", v1 != v0, "%d → %d vértices" % [v0, v1])
	# en el dibujo de origen (zigzag + patrón) antes de convertir
	var star2: Node2D = api.add_star(Vector2(800, 350), 150.0, 5, 0.5)
	api.set_prop(star2, "fill_color", Color(0.3, 0.6, 0.95))
	api.add_effect(star2, "Zig Zag", {"size": 12.0, "ridges": 6})
	api.set_pattern(star2, String(pids[0]))
	await K.frames(4)
	var m2 = api.to_3d(star2)
	for i in 10: await process_frame
	var rings_n := 0
	for pc in m2.extrude_pieces:
		for r in pc["rings"]:
			rings_n += (r as PackedVector2Array).size()
	K.check("Zigzag del dibujo de origen pasa al 3D", rings_n > 60, str(rings_n))
	K.check("patrón del dibujo de origen → textura de la extrusión", _has_tex(m2))
	api.select([])
	for i in 40: await process_frame
	await K.shot("efectos_forma")
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
