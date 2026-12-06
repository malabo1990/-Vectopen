# =============================================================================
# 3D + EFECTOS / FILTROS / NITIDEZ: la sombra de un modelo 3D sigue su
# SILUETA (antes, su recuadro), contorno y desenfoque funcionan, los filtros
# se aplican, y con zoom el visor 3D se renderiza a más resolución.
# =============================================================================
extends SceneTree
var K
func _init() -> void:
	_run.call_deferred()
	create_timer(150.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _px(img: Image, m: Node2D, local: Vector2) -> Color:
	var p := m.get_global_transform_with_canvas() * local
	return img.get_pixelv(Vector2i(p))

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://model3d_fx")
	if not await K.boot("modern"):
		quit(1); return
	var api = K.api
	var bgc := Color(0.96, 0.96, 0.97)
	var ab: Node2D = await K.artboard(Vector2(1000, 600), "FX", bgc)
	var a = api.add_mannequin(Vector2(250, 300), "stand", 400.0)
	var b = api.add_mannequin(Vector2(700, 300), "stand", 400.0)
	for i in 20: await process_frame
	api.add_effect(a, "Drop Shadow", {"offset_x": 20.0, "offset_y": 10.0, "blur": 4.0, "color": Color(0, 0, 0, 0.8)})
	api.add_effect(b, "Outline", {"width": 6.0, "color": Color(1, 0, 0, 1)})
	api.add_filter(a, "duotone")
	api.select([])
	await K.look_at(ab, 0.0)
	for i in 50: await process_frame
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	await K.shot("efectos")
	# esquina superior derecha del recuadro de «a»: vacía (la sombra del
	# recuadro la habría oscurecido)
	var corner: Color = _px(img, a, Vector2(a.size.x * 0.5 - 8, -a.size.y * 0.5 + 30))
	K.check("sombra 3D: no es un rectángulo (esquina vacía sin sombra)", absf(corner.r - bgc.r) < 0.05, str(corner))
	# junto al cuerpo, desplazado a la derecha: sombra
	var dark := 0
	for x in range(0, int(a.size.x * 0.5), 2):
		var c := _px(img, a, Vector2(x, 0))
		if c.r < bgc.r - 0.25:
			dark += 1
	K.check("sombra 3D: aparece junto a la figura", dark > 3, str(dark))
	var red := 0
	for y in range(int(-b.size.y * 0.5), int(b.size.y * 0.5), 3):
		for x in range(int(-b.size.x * 0.5), int(b.size.x * 0.5), 3):
			var c := _px(img, b, Vector2(x, y))
			if c.r > 0.8 and c.g < 0.3 and c.b < 0.3:
				red += 1
	K.check("contorno 3D: sigue la figura (rojo alrededor)", red > 40, str(red))
	K.check("filtro (duotono) instalado en el modelo 3D", a.get_node_or_null("FilterFx") != null)
	# nitidez: más zoom → visor 3D más grande
	var s0: Vector2i = a._viewport.size
	await K.look_at(ab, 3.0)
	K.canvas.camera.position = a.global_position
	for i in 40: await process_frame
	var s1: Vector2i = a._viewport.size
	K.check("zoom ×3: el 3D se renderiza a más resolución (nítido)", s1.x >= s0.x * 2, "%s → %s" % [s0, s1])
	await K.shot("zoom3")
	# desenfoque
	api.add_effect(a, "Blur", {"radius": 10.0})
	await K.look_at(ab, 0.0)
	for i in 40: await process_frame
	await K.shot("desenfoque")
	for n in [a, b]:
		api.delete(n) if api.has_method("delete") else n.queue_free()
	await K.frames(4)
	K.check("desenfoque: el modelo se dibuja por su capa de efecto", a._has_blur_fx() and a._fx_cis.size() >= 2)
	# 3D, Bisel y relieve y Extrusión también se dibujan (antes: nada)
	var api2 = K.api
	var ms := []
	for i in 3:
		ms.append(api2.add_mannequin(Vector2(180 + i * 320, 300), "walk", 420.0))
	for i in 20: await process_frame
	api2.add_effect(ms[0], "Bevel Emboss", {"size": 12.0})
	api2.add_effect(ms[1], "3D", {})
	api2.add_effect(ms[2], "Extrusion", {"depth": 25.0, "angle": 30.0})
	api2.select([])
	for i in 50: await process_frame
	for i in 3:
		K.check("efecto %s dibujado en el 3D" % ["Bisel y relieve", "3D", "Extrusión"][i], ms[i]._fx_cis.size() == 1)
	await RenderingServer.frame_post_draw
	var img2: Image = root.get_texture().get_image()
	# extrusión: a la derecha-abajo de la figura hay píxeles oscurecidos
	var ext := 0
	var mm: Node2D = ms[2]
	for y in range(-150, 200, 3):
		for x in range(-150, 150, 3):
			var c := img2.get_pixelv(Vector2i(mm.get_global_transform_with_canvas() * Vector2(x, y)))
			if c.r < 0.7 and c.r > 0.05:
				ext += 1
	K.check("extrusión visible junto a la figura", ext > 200, str(ext))
	await K.shot("relieve_extrusion")
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
