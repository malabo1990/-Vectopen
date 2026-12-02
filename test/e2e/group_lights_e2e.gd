# =============================================================================
# LUCES 2D EN GRUPOS: un grupo da UNA sombra conjunta (su silueta) en vez de
# una por pieza; «Sombra conjunta» se puede quitar; una luz «solo su grupo»
# alumbra su grupo y no lo de fuera (y no da sombra fuera).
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
	return root.get_texture().get_image().get_pixelv(Vector2i(K.canvas.get_viewport().get_canvas_transform() * n.to_global(local)))

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://group_lights")
	if not await K.boot("modern"):
		quit(1)
		return
	api = K.api
	var ab: Node2D = await K.artboard(Vector2(1000, 700), "Luces", Color(0.85, 0.85, 0.85))
	await K.look_at(ab, 0.8)
	var a = api.add_rect(Vector2(300, 350), Vector2(140, 140), 0.0, "A")
	var b = api.add_ellipse(Vector2(400, 350), Vector2(140, 140), "B")
	var c = api.add_star(Vector2(350, 260), 70, 5, 0.5, "C")
	for n in [a, b, c]:
		api.set_props(n, {"fill_color": Color("#3182ce"), "stroke_width": 0.0})
	var g = api.group([a, b, c], "Logo")
	var outside = api.add_rect(Vector2(780, 350), Vector2(160, 160), 0.0, "Fuera")
	api.set_props(outside, {"fill_color": Color("#3182ce"), "stroke_width": 0.0})
	var lamp = api.add_light(Vector2(150, 120), "point", {"radius": 1400.0, "energy": 1.2, "shadows": true, "shadow_length": 120.0})
	for i in 20:
		await process_frame
	var sh_group := g.get_node_or_null("_LightShadow") != null
	var sh_kids := 0
	for n in [a, b, c]:
		if n.get_node_or_null("_LightShadow"):
			sh_kids += 1
	K.check("el grupo da UNA sombra conjunta (no una por pieza)", sh_group and sh_kids == 0, "grupo %s · piezas %d" % [sh_group, sh_kids])
	var polys: Array = load("res://script_gdscript/shapes/vector_light.gd").shadow_polys(g)
	K.check("la silueta del grupo une las piezas que se tocan", polys.size() == 1, str(polys.size()))
	await K.shot("sombra_conjunta")
	# separadas
	api.select([g])
	await K.frames(3)
	root.get_node("InspectorCore").apply("group_shadow_joint", false)
	for i in 15:
		await process_frame
	sh_kids = 0
	for n in [a, b, c]:
		if n.get_node_or_null("_LightShadow"):
			sh_kids += 1
	K.check("sin «Sombra conjunta»: cada pieza la suya", sh_kids == 3 and g.get_node_or_null("_LightShadow") == null, str(sh_kids))
	api.undo()
	for i in 15:
		await process_frame
	K.check("Ctrl+Z vuelve a la sombra conjunta", g.get_node_or_null("_LightShadow") != null)
	# luz «solo su grupo»
	lamp.lamp_shadows = false
	lamp.lamp_energy = 0.0
	for i in 10:
		await process_frame
	var out0 := await px(outside, Vector2.ZERO)
	var in0 := await px(a, Vector2.ZERO)
	var glamp = api.add_light(Vector2(330, 340), "point", {"radius": 900.0, "energy": 2.0, "shadows": false, "color": Color(1, 0.6, 0.2)})
	glamp.get_parent().remove_child(glamp)
	g.add_child(glamp)
	glamp.global_position = ab.to_global(Vector2(330, 340))
	glamp.lamp_group_only = true
	for i in 20:
		await process_frame
	var out1 := await px(outside, Vector2.ZERO)
	var in1 := await px(a, Vector2.ZERO)
	K.check("luz «solo su grupo»: alumbra su grupo", in1.get_luminance() > in0.get_luminance() + 0.05, "%s → %s" % [in0, in1])
	K.check("… y no lo de fuera", absf(out1.get_luminance() - out0.get_luminance()) < 0.02, "%s → %s" % [out0, out1])
	await K.shot("luz_de_grupo")
	glamp.lamp_group_only = false
	for i in 20:
		await process_frame
	var out2 := await px(outside, Vector2.ZERO)
	K.check("sin «solo su grupo» vuelve a alumbrar fuera", out2.get_luminance() > out0.get_luminance() + 0.03, "%s → %s" % [out0, out2])
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
