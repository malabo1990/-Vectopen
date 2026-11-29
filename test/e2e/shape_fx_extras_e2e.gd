## EFECTOS DE FORMA — remates, con la interfaz real (Smart y Modern):
##  · la SOMBRA paralela se pinta en TODAS las copias (antes solo en la 1.ª) y
##    sigue la forma deformada (no el rectángulo original);
##  · la SOMBRA de un GRUPO sigue los efectos de forma del grupo;
##  · una IMAGEN dentro de un grupo con efectos se deforma / copia con él; al
##    quitar el efecto vuelve a ser normal; guardar y abrir no la deja
##    invisible.
extends SceneTree

const PathFx = preload("res://script_gdscript/shapes/path_fx.gd")

var K
var api

func _init() -> void:
	_run.call_deferred()
	create_timer(600.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func sp_of(world: Vector2) -> Vector2:
	return K.canvas.get_viewport().get_canvas_transform() * world

func px(img: Image, world: Vector2) -> Color:
	var p := Vector2i(sp_of(world))
	p = p.clamp(Vector2i.ZERO, img.get_size() - Vector2i.ONE)
	return img.get_pixelv(p)

func grab() -> Image:
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()

func gray(c: Color) -> bool:
	# sombra negra al 40 % sobre blanco → gris medio
	return c.r < 0.85 and c.r > 0.3 and absf(c.r - c.b) < 0.08

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://shape_fx_extras")
	var modes := ["smart", "modern"]
	if OS.get_environment("ONLY_MODE") != "":
		modes = [OS.get_environment("ONLY_MODE")]
	for mode in modes:
		if not await K.boot(mode):
			quit(1)
			return
		api = K.api
		var ab: Node2D = await K.artboard(Vector2(1200, 800), "Remates " + mode, Color.WHITE)
		await K.look_at(ab)
		api.select([])
		# ── 1. sombra en todas las copias ──
		var r = api.add_rect(Vector2(150, 150), Vector2(80, 60), 0.0, "Copias")
		r.fill_color = Color(0.2, 0.4, 0.9)
		r.stroke_width = 0.0
		api.add_path_effect(r, "Grid Repeat", {"cols": 3, "rows": 1, "gap_x": 60.0})
		api.add_effect(r, "Drop Shadow", {"offset_x": 14.0, "offset_y": 14.0, "blur": 0.0, "color": Color(0, 0, 0, 0.5)})
		await K.frames(10)
		var img := await grab()
		# la tercera copia está en x = 150 + 2 × 140 = 430; su sombra asoma abajo a la derecha
		var c3 := px(img, ab.to_global(Vector2(430 + 40 + 7, 150 + 30 + 7)))
		var c1 := px(img, ab.to_global(Vector2(150 + 40 + 7, 150 + 30 + 7)))
		K.check("%s: sombra en la primera copia" % mode, gray(c1), str(c1))
		K.check("%s: sombra también en la TERCERA copia" % mode, gray(c3), str(c3))
		await K.shot("%s_sombra_copias" % mode)
		r.visible = false
		# ── 2. la sombra sigue la forma deformada (Arco) ──
		var a = api.add_rect(Vector2(700, 200), Vector2(300, 60), 0.0, "Arco")
		a.fill_color = Color(0.9, 0.5, 0.1)
		a.stroke_width = 0.0
		api.add_path_effect(a, "Arc", {"bend": 80.0})
		api.add_effect(a, "Drop Shadow", {"offset_x": 0.0, "offset_y": 12.0, "blur": 0.0, "color": Color(0, 0, 0, 0.5)})
		await K.frames(10)
		img = await grab()
		# en el centro el arco sube mucho: justo debajo de la base ORIGINAL ya no
		# hay sombra; justo debajo de la base arqueada, sí
		var under_orig := px(img, ab.to_global(Vector2(700, 200 + 30 + 6)))
		var lb: Rect2 = PathFx.local_bounds(a)
		K.check("%s: sombra del arco NO es la del rectángulo original" % mode, not gray(under_orig), str(under_orig))
		await K.shot("%s_sombra_arco" % mode)
		a.visible = false
		# ── 3. imagen dentro de un grupo con efectos ──
		var im_src := Image.create(60, 40, false, Image.FORMAT_RGBA8)
		im_src.fill(Color(0.95, 0.1, 0.1))
		var im = api.add_image(im_src, Vector2(200, 450), "Foto")
		var g1 = api.add_rect(Vector2(300, 450), Vector2(60, 40), 0.0, "Junto")
		g1.fill_color = Color(0.1, 0.7, 0.3)
		var grp: Node2D = api.group([im, g1], "Grupo foto")
		await K.frames(4)
		api.add_path_effect(grp, "Grid Repeat", {"cols": 2, "rows": 1, "gap_x": 40.0})
		await K.frames(10)
		K.check("%s: la imagen del grupo se dibuja como malla deformada" % mode, im.get_node_or_null("ImageShapeFx") != null)
		await K.frames(6)
		img = await grab()
		# grupo de x 170..330 (160 de ancho) → copia a +200: la foto en x = 400
		var im_c: Vector2 = im.transform * im.get_rect().get_center()   # centro real (en el grupo)
		var copy_px := px(img, im.get_parent().to_global(im_c + Vector2(200, 0)))
		K.check("%s: la imagen también aparece en la copia del grupo" % mode, copy_px.r > 0.8 and copy_px.g < 0.3, str(copy_px))
		var gb: Rect2 = K.canvas.current_tool._global_rect(im) if K.canvas.current_tool.has_method("_global_rect") else Rect2()
		K.check("%s: la caja de la imagen incluye su copia" % mode, gb.size.x > 200.0, str(gb))
		await K.shot("%s_imagen_grupo" % mode)
		# guardar y abrir: la imagen no queda invisible
		var CS = load("res://scripts/canvas/canvas_serializer.gd")
		var d: Dictionary = CS._serialize_element(im)
		var sm = d.get("self_modulate", [1, 1, 1, 1])
		K.check("%s: se guarda la opacidad real de la imagen" % mode, float(sm[3]) > 0.99, str(sm))
		# quitar el efecto: la imagen vuelve a ser normal
		api.set_prop(grp, "effects", [])
		await K.frames(8)
		K.check("%s: sin efecto, la imagen vuelve a su dibujo normal" % mode, im.get_node_or_null("ImageShapeFx") == null and is_equal_approx(im.self_modulate.a, 1.0), str(im.self_modulate))
		grp.visible = false
		# ── 4. sombra del grupo sigue sus efectos de forma ──
		var s1 = api.add_rect(Vector2(700, 500), Vector2(80, 60), 0.0, "S1")
		s1.fill_color = Color(0.5, 0.2, 0.8)
		s1.stroke_width = 0.0
		var s2 = api.add_rect(Vector2(800, 500), Vector2(40, 60), 0.0, "S2")
		s2.fill_color = Color(0.5, 0.2, 0.8)
		s2.stroke_width = 0.0
		var g2: Node2D = api.group([s1, s2], "Grupo sombra")
		await K.frames(4)
		api.set_prop(g2, "effects", [{"type": "Grid Repeat", "enabled": true, "cols": 2, "rows": 1, "gap_x": 40.0, "gap_y": 10.0},
			{"type": "Drop Shadow", "enabled": true, "offset_x": 14.0, "offset_y": 14.0, "blur": 0.0, "spread": 0.0, "color": Color(0, 0, 0, 0.5)}])
		await K.frames(15)
		img = await grab()
		# grupo de x 660..820 (160) → copia a +200: S2 copia en x = 1000
		var gs := px(img, g2.to_global(Vector2(1000 + 20 + 7, 500 + 30 + 7)))
		K.check("%s: la sombra del grupo también bajo la copia" % mode, gray(gs), str(gs))
		await K.shot("%s_sombra_grupo" % mode)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
