extends SceneTree
## Texto MÁSCARA con sombra paralela: la sombra se ve fuera de las letras.
## regression: la capa trasera de efectos (TextFxBack) era hija del texto y el
## texto recorta a todos sus hijos a sus letras: la sombra no se veía nunca
## mientras el texto era máscara (2026-12-22).
var K
const OFF := Vector2(34, 34)

func _init() -> void:
	_run.call_deferred()
	create_timer(120.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT"); quit(2))

## [rojo dentro de las letras, oscuro en la zona solo-sombra, rojo en la sombra]
func measure(t: Node2D) -> Array:
	await RenderingServer.frame_post_draw
	var im := root.get_texture().get_image()
	var dl = t.get_node("DisplayLabel")
	var k := float(maxi(1, dl.get_theme_font_size("font_size"))) / float(dl._outline_fs)
	var lab: Transform2D = dl.get_transform() * Transform2D(0.0, Vector2(k, k), 0.0, Vector2.ZERO)   # contorno → texto
	var scr: Transform2D = K.canvas.get_viewport().get_canvas_transform() * t.get_global_transform()
	var polys: Array = dl._get_triangle_polys()
	var inside := func(q: Vector2) -> bool:
		for e in polys:
			if Geometry2D.is_point_in_polygon(q, e["poly"]): return true
		return false
	var red := [0, 0]
	var dark := [0, 0]
	var red_sh := 0
	for e in polys:
		var poly: PackedVector2Array = e["poly"]
		var r := Rect2(poly[0], Vector2.ZERO)
		for v in poly: r = r.expand(v)
		for i in 64:
			var q := r.position + r.size * Vector2((i % 8 + 0.5) / 8.0, (i / 8 + 0.5) / 8.0)
			if not Geometry2D.is_point_in_polygon(q, poly): continue
			var w: Vector2 = lab * q
			var c := im.get_pixelv(Vector2i(scr * w))
			red[1] += 1
			if c.r > 0.75 and c.g < 0.3 and c.b < 0.3: red[0] += 1
			var ws := w + OFF
			if inside.call(lab.affine_inverse() * ws): continue   # tapado por otra letra
			var cs := im.get_pixelv(Vector2i(scr * ws))
			dark[1] += 1
			if cs.r < 0.3 and cs.g < 0.3 and cs.b < 0.3: dark[0] += 1
			if cs.r > 0.75 and cs.g < 0.3: red_sh += 1
	return [float(red[0]) / maxf(1, red[1]), float(dark[0]) / maxf(1, dark[1]), float(red_sh) / maxf(1, dark[1])]

func host_of(t: Node2D) -> Node:
	return t.get_parent().get_node_or_null("_TextFxBackHost_" + str(t.get_instance_id()))

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://text_mask_shadow")
	await K.boot("modern")
	var ab: Node2D = await K.artboard(Vector2(1000, 500), "S", Color.WHITE)
	var o := ab.global_position
	await K.look_at(ab)
	var sh := {"offset_x": OFF.x, "offset_y": OFF.y, "blur": 0.0, "color": Color.BLACK}
	for after in [false, true]:
		var t: Node2D = K.api.add_text(o + Vector2(60, 100), "Sombra", 170, Color.WHITE)
		await K.frames(4)
		K.api.set_prop(t, "font_weight", 900)
		var r: Node2D = K.api.add_rect(o + Vector2(500, 250), Vector2(980, 480), 0.0, "R")
		K.api.set_prop(r, "fill_color", Color(0.91, 0, 0))
		K.api.set_prop(r, "stroke_width", 0.0)
		await K.frames(4)
		var when := "después" if after else "antes"
		if after: K.api.make_mask(t, [r])
		K.api.add_effect(t, "Drop Shadow", sh)
		await K.frames(6)
		if not after: K.api.make_mask(t, [r])
		await K.frames(45)   # incluye el horneado
		var m: Array = await measure(t)
		K.check("sombra %s de la máscara: se ve" % when, m[1] > 0.7, "%.0f %% oscuro" % (m[1] * 100.0))
		K.check("sombra %s: el contenido rojo sigue dentro de las letras" % when, m[0] > 0.7, "%.0f %% rojo" % (m[0] * 100.0))
		K.check("sombra %s: el rojo no se sale a la sombra" % when, m[2] < 0.05, "%.0f %%" % (m[2] * 100.0))
		K.check("sombra %s: la capa está fuera del texto y antes de él" % when, host_of(t) != null and host_of(t).get_index() < t.get_index())
		await K.shot("sombra_" + when)
		if after:
			# mover el texto: la sombra lo sigue
			K.api.set_prop(t, "position", t.position + Vector2(30, 10))
			await K.frames(45)
			m = await measure(t)
			K.check("mover el texto: la sombra lo sigue", m[1] > 0.7, "%.0f %%" % (m[1] * 100.0))
			# quitar la máscara: la capa vuelve al texto y la sombra se sigue viendo
			K.api.release_mask(t)
			await K.frames(10)
			K.check("quitar la máscara: la capa vuelve al texto", t.get_node_or_null("TextFxBack") != null and host_of(t) == null)
			K.api.undo()
			await K.frames(45)
			m = await measure(t)
			K.check("deshacer: vuelve a ser máscara y la sombra se ve", host_of(t) != null and m[1] > 0.7 and m[0] > 0.7, "%.0f %% / %.0f %%" % [m[1] * 100.0, m[0] * 100.0])
			# quitar la sombra: no queda nada fuera
			K.api.set_prop(t, "effects", [])
			await K.frames(10)
			K.check("sin sombra: no queda capa fuera del texto", host_of(t) == null)
			K.api.add_effect(t, "Drop Shadow", sh)
			await K.frames(10)
			var abs: Array = await K.save_reload("mask_shadow")
			var t2 = abs[0].get_children().filter(func(c): return String(c.get_meta("shape_type", "")).begins_with("text")).front() if not abs.is_empty() else null
			K.check("reabrir: existe el texto", t2 != null)
			if t2:
				K.check("reabrir: la capa interna no se guardó como figura", abs[0].get_children().all(func(c): return not String(c.name).begins_with("_TextFxBackHost_") or c.has_meta(&"_vectopen_internal")))
				await K.look_at(abs[0])
				await K.frames(45)
				m = await measure(t2)
				K.check("reabrir: la sombra se ve y el rojo también", m[1] > 0.7 and m[0] > 0.7, "%.0f %% / %.0f %%" % [m[1] * 100.0, m[0] * 100.0])
				K.api.delete([t2])
				await K.frames(10)
				K.check("borrar el texto: no queda la capa suelta", abs[0].get_children().all(func(c): return not String(c.name).begins_with("_TextFxBackHost_") or c.is_queued_for_deletion()))
				break
		K.api.delete([t])
		await K.frames(4)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "FAIL %d" % K.fails))
	quit(0 if K.fails == 0 else 1)
