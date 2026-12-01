# =============================================================================
# MÁSCARA DE TRAZO: la máscara recorta con su LÍNEA (con su grosor), no con
# su área. make_mask(…, "stroke"), set_mask_by, el menú contextual, deshacer
# y guardar / abrir.
# =============================================================================
extends SceneTree

var K
var api

func _init() -> void:
	_run.call_deferred()
	create_timer(300.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func px(n: Node2D, local: Vector2) -> Color:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var p: Vector2 = K.canvas.get_viewport().get_canvas_transform() * n.to_global(local)
	return img.get_pixelv(Vector2i(p))

func is_red(c: Color) -> bool:
	return c.r > 0.75 and c.g < 0.35 and c.b < 0.35

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://stroke_mask")
	if not await K.boot("modern"):
		quit(1)
		return
	api = K.api
	var ab: Node2D = await K.artboard(Vector2(1000, 700), "Máscara", Color.WHITE)
	await K.look_at(ab, 0.8)
	var content = api.add_rect(Vector2(500, 350), Vector2(800, 560), 0.0, "Contenido")
	api.set_props(content, {"fill_color": Color(0.9, 0.1, 0.1), "stroke_width": 0.0})
	var mask = api.add_rect(Vector2(500, 350), Vector2(400, 300), 0.0, "Marco")
	api.set_props(mask, {"fill_color": Color(0.2, 0.6, 1.0), "stroke_width": 60.0, "stroke_color": Color.BLACK})
	await K.frames(4)
	K.check("make_mask con el trazo", api.make_mask(mask, [content], "stroke"))
	await K.frames(6)
	var center := await px(mask, Vector2(0, 0))
	var on_line := await px(mask, Vector2(-200, 0))      # borde izquierdo (línea de 60)
	var outside := await px(mask, Vector2(-320, 0))
	K.check("en la línea del marco se ve el contenido (rojo)", is_red(on_line), str(on_line))
	K.check("dentro del marco NO se ve (la máscara no recorta por el área)", not is_red(center), str(center))
	K.check("fuera del marco tampoco", not is_red(outside), str(outside))
	await K.shot("mascara_trazo")
	# a relleno desde el menú contextual
	api.select([mask])
	await K.frames(2)
	K.check("el menú ofrece «recortar con el relleno»", ContextMenuActions.can_mask_by_fill(K.canvas) and not ContextMenuActions.can_mask_by_stroke(K.canvas))
	ContextMenuActions.execute("mask_by_fill", K.canvas)
	await K.frames(6)
	center = await px(mask, Vector2(0, 0))
	K.check("con el relleno, el interior SÍ recorta (se ve el contenido o la máscara)", String(mask.get_meta("mask_by", "fill")) != "stroke", str(center))
	api.undo()
	await K.frames(6)
	center = await px(mask, Vector2(0, 0))
	K.check("Ctrl+Z vuelve a la máscara de trazo", String(mask.get_meta("mask_by", "")) == "stroke" and not is_red(center), str(center))
	# guardar / abrir
	var path := OS.get_cache_dir().path_join("vectopen_stroke_mask.vtp")
	var dr = root.get_node("DataRepository")
	var saved: String = dr.save_project(path)
	K.check("se guarda y se abre", saved != "" and dr.load_project(saved))
	await K.frames(10)
	var found := false
	for a in K.canvas.get_node("ArtboardsContainer").get_children():
		if a.has_method("wake_now"):
			a.wake_now()
			for n in a.find_children("*", "", true, false):
				if String(n.get_meta("mask_by", "")) == "stroke" and int(n.get("clip_children") if "clip_children" in n else 0) != 0:
					found = true
	K.check("al abrir sigue siendo máscara de trazo", found)
	DirAccess.remove_absolute(path)
	# sin grosor no se puede
	var thin = api.add_rect(Vector2(200, 200), Vector2(100, 100))
	api.set_props(thin, {"stroke_width": 0.0})
	var other = api.add_ellipse(Vector2(200, 200), Vector2(150, 150))
	K.check("sin grosor de trazo, make_mask(…, \"stroke\") se niega", not api.make_mask(thin, [other], "stroke"))
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
