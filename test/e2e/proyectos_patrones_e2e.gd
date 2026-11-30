# =============================================================================
# TRES PROYECTOS completos (uno por modo de interfaz) que mezclan TODO lo de
# antes con los PATRONES nuevos, para buscar fallos:
#   1. Smart — CARTEL de festival: fondo con patrón, título con sombra,
#      estrellas con efecto de forma y patrón, filtro de grano, grupo con
#      patrón y Arco; exporta SVG / PDF / PNG.
#   2. Modern — ENVASE / tejido: motivo propio → patrón del documento en 30
#      piezas, Espejo, sombra interior, degradado, booleano, recorte;
#      guardar y abrir.
#   3. Pro — MAPA / infografía: 20 000 figuras en lotes, zonas con patrones
#      (tramado, ladrillo, rayas), etiquetas de texto, filtro, clic en una
#      figura del lote y patrón en ella; fps; guardar y abrir.
# Al final: ningún SCRIPT ERROR en el registro (lo comprueba el ejecutor).
# =============================================================================
extends SceneTree

const P = preload("res://script_gdscript/shapes/patterns.gd")
var K
var api
var Ser

func _init() -> void:
	_run.call_deferred()
	create_timer(1500.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func bench(k: String, v) -> void:
	print("BENCH %s=%s" % [k, str(v)])

func file_ok(path: String, min_bytes: int = 200) -> bool:
	return FileAccess.file_exists(path) and FileAccess.get_file_as_bytes(path).size() >= min_bytes

func pages() -> Array:
	return K.canvas.get_node("ArtboardsContainer").get_children().filter(func(a): return a.has_method("wake_now"))

func save_and_reload(tag: String) -> void:
	var path := OS.get_cache_dir().path_join("vectopen_proyecto_%s.vtp" % tag)
	var dr = root.get_node("DataRepository")
	var saved: String = dr.save_project(path)
	K.check("%s: se guarda" % tag, saved != "")
	K.check("%s: se abre" % tag, dr.load_project(saved))
	await K.frames(10)
	for a in pages():
		a.wake_now()
	await K.frames(5)
	DirAccess.remove_absolute(path)

func count_patterned() -> int:
	var c := 0
	for a in pages():
		c += a.find_children("*", "", true, false).filter(func(n): return P.has_fill(n)).size()
	return c

func exports(tag: String, ab: Node2D) -> void:
	var dir := OS.get_cache_dir().path_join("vectopen_proyectos")
	DirAccess.make_dir_recursive_absolute(dir)
	for ext in ["svg", "pdf", "png"]:
		var p := dir.path_join("%s.%s" % [tag, ext])
		var ok: bool = await api.export(p, ab)
		K.check("%s: exportar %s" % [tag, ext.to_upper()], ok and file_ok(p), str(FileAccess.get_file_as_bytes(p).size()) if FileAccess.file_exists(p) else "no existe")
	var svg := FileAccess.get_file_as_string(dir.path_join("%s.svg" % tag))
	K.check("%s: el SVG lleva <pattern>" % tag, svg.contains("<pattern"))
	var img := Image.new()
	K.check("%s: el SVG se puede abrir (es válido)" % tag, img.load_svg_from_string(svg, 0.25) == OK)

func _run() -> void:
	Ser = load("res://scripts/canvas/canvas_serializer.gd")
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://proyectos_patrones")
	# ── 1. CARTEL (Smart) ──
	if not await K.boot("smart"):
		quit(1)
		return
	api = K.api
	var ab: Node2D = await K.artboard(Vector2(800, 1100), "Cartel", Color.WHITE)
	await K.look_at(ab, 0.6)
	var fondo = api.add_rect(Vector2(400, 550), Vector2(800, 1100), 0.0, "Fondo")
	K.check("cartel: patrón confeti en el fondo", api.set_pattern(fondo, "lib:confetti", {"scale": 1.5}))
	var titulo = api.add_text(Vector2(80, 120), "FESTIVAL 2027", 72, Color(0.1, 0.1, 0.2))
	api.add_effect(titulo, "Drop Shadow", {"distance": 6.0})
	var estrellas: Array = []
	for i in 5:
		var st = api.add_star(Vector2(130 + i * 135, 420), 50, 5)
		api.set_pattern(st, "lib:stars", {"scale": 0.6})
		estrellas.append(st)
	api.add_path_effect(estrellas[2], "Radial Repeat", {"copies": 6, "radius": 40.0})
	var circulo = api.add_ellipse(Vector2(400, 720), Vector2(500, 260))
	api.set_pattern(circulo, "lib:waves", {"rot": 15.0})
	api.add_filter(circulo, "grain")
	var g = api.group([api.add_rect(Vector2(250, 950), Vector2(180, 90)), api.add_rect(Vector2(550, 950), Vector2(180, 90))], "Entradas")
	api.set_pattern(g, "lib:dots", {})
	api.add_path_effect(g, "Arc", {"bend": 30.0})
	await K.frames(10)
	K.check("cartel: figuras con patrón (fondo + 5 estrellas + elipse + 2 del grupo)", count_patterned() >= 9, str(count_patterned()))
	await K.shot("1_cartel")
	await exports("cartel", ab)
	await save_and_reload("cartel")
	K.check("cartel: al abrir sigue todo con patrón", count_patterned() >= 9, str(count_patterned()))
	# ── 2. ENVASE (Modern) ──
	if not await K.boot("modern"):
		quit(1)
		return
	api = K.api
	var ab2: Node2D = await K.artboard(Vector2(1200, 900), "Envase", Color.WHITE)
	await K.look_at(ab2, 0.55)
	var m1 = api.add_ellipse(Vector2(60, 60), Vector2(40, 40))
	m1.fill_color = Color(0.95, 0.5, 0.2)
	var m2 = api.add_star(Vector2(110, 60), 20, 6)
	m2.fill_color = Color(0.2, 0.5, 0.8)
	var vid: String = api.pattern_from_selection([m1, m2], 12.0)
	K.check("envase: patrón propio desde la selección", vid != "" and String(P.get_def(vid).get("kind", "")) == "vector")
	m1.queue_free()
	m2.queue_free()
	var piezas: Array = []
	for i in 30:
		var x := 120 + (i % 6) * 180
		var y := 200 + int(i / 6) * 130
		var n = api.add_rect(Vector2(x, y), Vector2(150, 100)) if i % 3 != 2 else api.add_path(PackedVector2Array([Vector2(x - 70, y + 45), Vector2(x, y - 50), Vector2(x + 70, y + 45)]), true, "Pico %d" % i)
		api.set_pattern(n, vid, {"scale": 0.5 + (i % 4) * 0.25, "rot": float(i * 12)})
		piezas.append(n)
	api.add_path_effect(piezas[0], "Mirror", {})
	api.add_effect(piezas[1], "Inner Shadow", {})
	api.set_fill(piezas[4], Color(0.9, 0.2, 0.4))
	var un = api.boolean("union", [piezas[6], piezas[7]])
	K.check("envase: booleano entre figuras con patrón no falla", un != null)
	K.check("envase: el resultado booleano conserva el patrón", un != null and P.has_fill(un), str(P.fill_of(un) if un else null))
	await K.frames(10)
	K.check("envase: ≥ 25 piezas con el patrón propio", count_patterned() >= 25, str(count_patterned()))
	await K.shot("2_envase")
	await exports("envase", ab2)
	await save_and_reload("envase")
	K.check("envase: al abrir, el patrón propio sigue en el documento", not P.get_def(vid).is_empty())
	K.check("envase: y en las piezas", count_patterned() >= 25, str(count_patterned()))
	# ── 3. MAPA (Pro) con 20 000 figuras en lotes ──
	if not await K.boot("professional"):
		quit(1)
		return
	api = K.api
	var ab3: Node2D = await K.artboard(Vector2(4400, 4400), "Mapa", Color.WHITE)
	var B = load("res://test/e2e/bulk_benchmark_e2e.gd")
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var data: Array = []
	for i in 20000:
		data.append(B.make_item(rng, i, 15.0 + (i % 142) * 30.0, 15.0 + int(i / 142) * 30.0))
	Ser.instantiate_elements(ab3, data)
	var tiles := ab3.get_children().filter(func(c): return c is BulkTile)
	K.check("mapa: 20 000 figuras en lotes", tiles.size() >= 39, str(tiles.size()))
	var zonas: Array = []
	for z in [["lib:crosshatch", Vector2(700, 700)], ["lib:bricks", Vector2(2200, 900)], ["lib:stripes_diag", Vector2(1400, 2600)], ["lib:stone", Vector2(3300, 3200)]]:
		var zr = api.add_ellipse(z[1], Vector2(900, 600))
		api.set_pattern(zr, z[0], {"opacity": 0.85})
		zonas.append(zr)
		var lbl = api.add_text(z[1] + Vector2(-120, -20), P.library_name(z[0]), 48, Color.BLACK)
		api.add_effect(lbl, "Outline", {})
	api.add_filter(zonas[1], "pixelate")
	await K.look_at(ab3, 0.2)
	var pm = root.get_node("PerformanceManager")
	pm.set_idle_render(false)
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await K.frames(15)
	var ms: float = await K.frame_ms("mapa", 40)
	bench("mapa_ms_por_fotograma", snappedf(ms, 0.1))
	K.check("mapa: 20 000 figuras + zonas con patrón: < 16 ms por fotograma", ms < 16.0, "%.1f ms" % ms)
	# clic en una figura del lote → sale como nodo → patrón
	var mt = K.canvas.current_tool
	var it_pos: Vector2 = ab3.to_global(Vector2(15.0 + 20 * 30.0, 15.0 + 100 * 30.0))
	var hit: Node2D = mt._shape_at(it_pos) if mt and mt.has_method("_shape_at") else null
	K.check("mapa: clic saca una figura del lote", hit != null and not (hit is BulkTile), str(hit))
	if hit:
		K.check("mapa: y se le pone un patrón", api.set_pattern(hit, "lib:checker", {}) and P.has_fill(hit))
	await K.shot("3_mapa")
	await exports("mapa", ab3)
	await save_and_reload("mapa")
	var after := 0
	for a in pages():
		for c in a.get_children():
			after += (c as BulkTile).count if c is BulkTile else 0
	K.check("mapa: al abrir siguen los lotes (≥ 19 990 figuras en bloques)", after >= 19990, str(after))
	K.check("mapa: y las zonas con patrón", count_patterned() >= 5, str(count_patterned()))
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
