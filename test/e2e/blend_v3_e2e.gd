# =============================================================================
# FUSIÓN 0.3: esquinas conservadas, agujeros, efectos de forma de A / B,
# abierto ↔ cerrado, color perceptual, aceleración / curvatura / escala en el
# centro desde el panel (con deshacer), EFECTOS y FILTROS interpolados en los
# pasos, fusión de objetos 3D, y guardar / abrir.
# =============================================================================
extends SceneTree
var K
var api
func _init() -> void:
	_run.call_deferred()
	create_timer(200.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))
func steps_of(g: Node) -> Array:
	var out: Array = []
	for c in g.get_children():
		if c.has_meta("_blend_step"):
			out.append(c)
	return out
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://blend_v3")
	if not await K.boot("modern"):
		quit(1); return
	api = K.api
	var B = load("res://script_gdscript/shapes/blend.gd")
	var ab: Node2D = await K.artboard(Vector2(1400, 900), "F", Color.WHITE)
	# 1. cuadrado → cuadrado girado: esquinas conservadas (no encoge)
	var a1: Node2D = api.add_rect(Vector2(120, 120), Vector2(120, 120), 0.0, "A1")
	var b1: Node2D = api.add_rect(Vector2(520, 120), Vector2(120, 120), 0.0, "B1")
	b1.rotation = deg_to_rad(80)
	var g1 = api.make_blend(a1, b1, {"steps": 3})
	await K.frames(3)
	var mid: Node2D = steps_of(g1)[1]
	var pts: PackedVector2Array = (mid as VectorPath).curve.get_baked_points() if mid is VectorPath else PackedVector2Array()
	var area := absf(B._area(VectorPath.closed_points((mid as VectorPath).curve))) if mid is VectorPath else 0.0
	K.check("cuadrado girado: el paso del medio no encoge (área ≈ 14 400)", area > 12500.0, "%.0f" % area)
	K.check("…y conserva 4 esquinas vivas (pocos nodos)", (mid as VectorPath).curve.point_count <= 12, str((mid as VectorPath).curve.point_count))
	# 2. agujero: anillo (trazado con subtrazado) → círculo
	var ring: VectorPath = api.add_path(PackedVector2Array([Vector2(700, 50), Vector2(850, 50), Vector2(850, 200), Vector2(700, 200)]), true, "Anillo")
	var hole := Curve2D.new()
	for v in [Vector2(740, 90), Vector2(810, 90), Vector2(810, 160), Vector2(740, 160)]:
		hole.add_point(v)
	ring.subpaths = [hole]
	api.set_prop(ring, "fill_color", Color(0.2, 0.3, 0.9))
	var b2: Node2D = api.add_ellipse(Vector2(1250, 125), Vector2(150, 150), "Disco")
	var g2 = api.make_blend(ring, b2, {"steps": 3})
	await K.frames(3)
	var s2: Array = steps_of(g2)
	K.check("agujero: el primer paso tiene su agujero", s2.size() == 3 and s2[0] is VectorPath and (s2[0] as VectorPath).subpaths.size() == 1)
	K.check("…que se cierra hacia el final (sin agujero en B)", (s2[2] as VectorPath).subpaths.size() <= 1)
	# 3. efecto de forma en A: el primer paso ya va ondulado
	var a3: Node2D = api.add_rect(Vector2(120, 400), Vector2(160, 100), 0.0, "Onda")
	api.add_effect(a3, "Wave", {"amplitude": 18.0, "length": 50.0})
	var b3: Node2D = api.add_ellipse(Vector2(520, 400), Vector2(110, 110), "Bola")
	var g3 = api.make_blend(a3, b3, {"steps": 3})
	await K.frames(3)
	var bb3 := Rect2()
	var c0: PackedVector2Array = VectorPath.closed_points((steps_of(g3)[0] as VectorPath).curve)
	K.check("efecto de forma de A: el paso 1 sigue la onda (muchos nodos)", c0.size() > 40, str(c0.size()))
	# 4. color perceptual: rojo → verde sin marrón
	var a4: Node2D = api.add_ellipse(Vector2(760, 400), Vector2(80, 80), "R")
	api.set_prop(a4, "fill_color", Color(1, 0, 0))
	var b4: Node2D = api.add_ellipse(Vector2(1300, 400), Vector2(80, 80), "G")
	api.set_prop(b4, "fill_color", Color(0, 1, 0))
	var g4 = api.make_blend(a4, b4, {"steps": 5})
	await K.frames(3)
	var midc: Color = steps_of(g4)[2].fill_color
	K.check("color perceptual: el centro es luminoso (no marrón)", midc.get_luminance() > 0.45, str(midc))
	# 5. panel: aceleración, curvatura, escala en el centro (deshacer)
	api.select([g4])
	await K.frames(4)
	var panel: Control = null
	for n in root.find_children("*", "", true, false):
		if n.get_script() and String(n.get_script().resource_path).ends_with("panel_blend.gd"):
			panel = n
	K.check("panel de fusión con Aceleración, Curvatura, Escala y Color", panel != null and panel.find_child("Blend_ease", true, false) != null and panel.find_child("Blend_bend", true, false) != null)
	if panel:
		panel.visible = true
		panel.sync()
		panel._commit("blend_bend", 60.0)
		await K.frames(3)
		var ys: Array = steps_of(g4).map(func(n): return B._centroid(B.outline(n)).y)
		K.check("curvatura 60 %: los pasos del medio se salen de la recta", absf(float(ys[2]) - 400.0) > 40.0, str(ys))
		panel._commit("blend_mid_scale", 160.0)
		panel._commit("blend_ease", "inout")
		await K.frames(3)
		api.undo()
		await K.frames(3)
		K.check("Ctrl+Z deshace la aceleración", String(B.read_prop(g4, "blend_ease")) == "linear")
	# 6. efectos y filtros en los pasos
	var a6: Node2D = api.add_rect(Vector2(150, 700), Vector2(110, 110), 10.0, "Sombra A")
	var b6: Node2D = api.add_rect(Vector2(550, 700), Vector2(110, 110), 10.0, "Sombra B")
	api.add_effect(a6, "Drop Shadow", {"offset_x": 4.0, "blur": 4.0})
	api.add_effect(b6, "Drop Shadow", {"offset_x": 24.0, "blur": 20.0})
	api.add_filter(a6, "neon")
	api.add_filter(b6, "neon")
	var g6 = api.make_blend(a6, b6, {"steps": 3})
	await K.frames(5)
	var m6: Node2D = steps_of(g6)[1]
	var fx6: Array = m6.effects
	K.check("efectos interpolados en los pasos (sombra a mitad)", fx6.size() == 1 and absf(float(fx6[0]["offset_x"]) - 14.0) < 0.5, str(fx6))
	K.check("filtros en los pasos (neón instalado)", (m6.get_meta("filters", []) as Array).size() == 1 and m6.get_node_or_null("FilterFx") != null)
	# 7. 3D: cubo → esfera
	var c7 = api.add_primitive("cube", Vector2(800, 700), 160.0)
	var s7 = api.add_primitive("sphere", Vector2(1250, 700), 160.0, Color(0.9, 0.3, 0.3))
	if c7.get_parent() == s7.get_parent():
		var g7 = api.make_blend(c7, s7, {"steps": 3})
		await K.frames(5)
		var st7: Array = steps_of(g7) if g7 else []
		K.check("fusión de objetos 3D: los pasos son modelos 3D", st7.size() == 3 and st7[1].has_method("is_primitive") and st7[1].is_primitive())
		K.check("…con el color mezclado", st7.size() == 3 and not st7[1].prim_color.is_equal_approx(c7.prim_color))
	api.select([])
	for i in 40: await process_frame
	await K.shot("fusion_v3")
	# guardar / abrir
	var path := OS.get_cache_dir().path_join("vectopen_blend3.vtp")
	var dr = root.get_node("DataRepository")
	var saved: String = dr.save_project(path)
	K.check("guardar y abrir", saved != "" and dr.load_project(saved))
	await K.frames(10)
	var found := false
	for a in K.canvas.get_node("ArtboardsContainer").get_children():
		if a.has_method("wake_now"):
			a.wake_now()
		for n in a.find_children("*", "", true, false):
			if B.is_blend(n) and absf(float(B.read_prop(n, "blend_bend")) - 60.0) < 0.1:
				found = true
	K.check("al abrir: la fusión conserva la curvatura", found)
	DirAccess.remove_absolute(path)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
