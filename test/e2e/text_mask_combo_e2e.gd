extends SceneTree
## Texto como MÁSCARA combinado con patrón, degradado, trazo y efectos, en
## cualquier orden: el contenido rojo se ve siempre dentro de las letras.
## regression: la capa del patrón / degradado / efectos se ponía al final de
## los hijos del texto y tapaba el contenido si se aplicaba DESPUÉS de activar
## la máscara (documento del usuario, 2026-12-21).
var K
func _init() -> void:
	_run.call_deferred()
	create_timer(280.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT"); quit(2))

## Proporción de rojo en puntos interiores de las letras.
func share(t: Node2D) -> float:
	await RenderingServer.frame_post_draw
	var im := root.get_texture().get_image()
	var dl = t.get_node("DisplayLabel")
	var k := float(maxi(1, dl.get_theme_font_size("font_size"))) / float(dl._outline_fs)
	var xf: Transform2D = K.canvas.get_viewport().get_canvas_transform() * dl.get_global_transform() * Transform2D(0.0, Vector2(k, k), 0.0, Vector2.ZERO)
	var hit := 0
	var all := 0
	for e in dl._get_triangle_polys():
		var poly: PackedVector2Array = e["poly"]
		var r := Rect2(poly[0], Vector2.ZERO)
		for v in poly: r = r.expand(v)
		for i in 36:
			var q := r.position + r.size * Vector2((i % 6 + 0.5) / 6.0, (i / 6 + 0.5) / 6.0)
			if not Geometry2D.is_point_in_polygon(q, poly): continue
			var sp := Vector2i(xf * q)
			if sp.x < 0 or sp.y < 0 or sp.x >= im.get_width() or sp.y >= im.get_height(): continue
			all += 1
			var c := im.get_pixelv(sp)
			if c.r > 0.75 and c.g < 0.3 and c.b < 0.3: hit += 1
	return float(hit) / maxf(1.0, all)

func apply(t: Node2D, what: String) -> void:
	match what:
		"patron": K.api.set_pattern(t, "lib:stripes", {"scale": 2.0})
		"degradado": root.get_node("InspectorCore").apply_to([t], "fill_paint", GRAD) if root.get_node("InspectorCore").has_method("apply_to") else root.get_node("InspectorCore")._write_fill_paint(t, GRAD)
		"trazo":
			K.api.set_prop(t, "stroke_color", Color.BLACK)
			K.api.set_prop(t, "stroke_width", 9.0)
		"sombra": K.api.add_effect(t, "Drop Shadow", {})
		"interior": K.api.add_effect(t, "Inner Shadow", {})
	await K.frames(8)

const GRAD := {"type": "linear", "angle": 0.0, "stops": [[0.0, Color(0, 0, 1)], [1.0, Color(0, 1, 0)]]}

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://text_mask_combo")
	await K.boot("modern")
	var ab: Node2D = await K.artboard(Vector2(1000, 500), "P", Color.WHITE)
	var o := ab.global_position
	await K.look_at(ab)
	for combo in [["patron"], ["degradado"], ["trazo"], ["sombra"], ["interior"], ["patron", "trazo"], ["trazo", "patron", "sombra"]]:
		for after in [false, true]:
			var t: Node2D = K.api.add_text(o + Vector2(80, 120), "Titulo", 170, Color.WHITE)
			await K.frames(4)
			K.api.set_prop(t, "font_weight", 900)
			var r: Node2D = K.api.add_rect(o + Vector2(500, 250), Vector2(980, 480), 0.0, "R")
			K.api.set_prop(r, "fill_color", Color(0.91, 0, 0))
			K.api.set_prop(r, "stroke_width", 0.0)
			await K.frames(4)
			if after: K.api.make_mask(t, [r])
			for w in combo: await apply(t, w)
			if not after: K.api.make_mask(t, [r])
			await K.frames(45)   # incluye el horneado de efectos
			var s: float = await share(t)
			var label := "%s, %s" % [" + ".join(combo), "después de la máscara" if after else "antes de la máscara"]
			K.check("contenido visible: " + label, s > 0.7, "%.0f %% rojo" % (s * 100.0))
			await K.shot("%s_%s" % ["_".join(combo), "despues" if after else "antes"])
			if combo == ["patron"] and after:
				# el hijo al fondo desde Capas / menú: sigue encima del patrón
				var host := t
				host.move_child(r, host.get_node("TextFxFront").get_index())
				await K.frames(10)
				s = await share(t)
				K.check("contenido visible tras reordenarlo bajo el patrón", s > 0.7, "%.0f %% rojo" % (s * 100.0))
				var abs: Array = await K.save_reload("combo_patron")
				var t2 = abs[0].get_children().filter(func(c): return String(c.get_meta("shape_type", "")).begins_with("text")).front() if not abs.is_empty() else null
				K.check("reabrir: el texto con patrón y máscara existe", t2 != null)
				if t2:
					ab = abs[0]
					o = ab.global_position
					await K.look_at(ab)
					await K.frames(45)
					s = await share(t2)
					K.check("contenido visible al reabrir el archivo", s > 0.7, "%.0f %% rojo" % (s * 100.0))
					t = t2
			K.api.delete([t])
			await K.frames(4)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "FAIL %d" % K.fails))
	quit(0 if K.fails == 0 else 1)
