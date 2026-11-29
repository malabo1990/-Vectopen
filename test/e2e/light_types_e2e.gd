## Tipos de luz nuevos: LÍNEA / ÁREA (tubo a lo largo de un segmento) y
## GOBO (patrón). Se colocan desde el panel (botones de tipo), alumbran lo
## que deben (píxeles), la sombra de la línea sale desde su punto más cercano,
## se guardan y se exportan a SVG.
extends SceneTree

var K
var api

func _init() -> void:
	_run.call_deferred()
	create_timer(240.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func px(ab: Node2D, local: Vector2) -> Color:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var sp: Vector2 = K.canvas.get_viewport().get_canvas_transform() * ab.to_global(local)
	return img.get_pixelv(Vector2i(sp))

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://light_types")
	var LS = load("res://script_gdscript/shapes/vector_light.gd")
	for mode in ["modern", "professional"]:
		if not await K.boot(mode):
			quit(1)
			return
		api = K.api
		var ab: Node2D = await K.artboard(Vector2(900, 600), "Tipos " + mode, Color(0.35, 0.35, 0.38))
		await K.look_at(ab)
		await K.frames(3)
		# LÍNEA horizontal en y=150, de x=150 a x=750
		var l = api.add_light(Vector2(450, 150), "line", {"length": 600.0, "radius": 160.0, "angle": 0.0, "color": Color(1, 0.9, 0.5), "energy": 1.5, "shadows": true})
		await K.frames(8)
		var under_end: Color = await px(ab, Vector2(700, 160))     # bajo el extremo del tubo
		var far_below: Color = await px(ab, Vector2(450, 520))     # fuera del alcance
		var base := Color(0.35, 0.35, 0.38)
		K.check("%s: la línea alumbra a lo largo de todo el tubo (también junto al extremo)" % mode, under_end.r - base.r > 0.15, str(under_end))
		K.check("%s: fuera del alcance no alumbra" % mode, absf(far_below.r - base.r) < 0.05, str(far_below))
		# la sombra sale desde el punto MÁS CERCANO del segmento: una figura
		# bajo el extremo derecho proyecta hacia abajo, no en diagonal
		var sh: Dictionary = LS.shadow_for(l, ab.to_global(Vector2(700, 250)))
		K.check("%s: sombra de la línea desde su punto más cercano (hacia abajo)" % mode, not sh.is_empty() and absf((sh["src"] as Vector2).x - ab.to_global(Vector2(700, 0)).x) < 1.0, str(sh.get("src")))
		# panel: botones de tipo nuevos y filas
		var bt_line: Button = root.find_child("Type_line", true, false)
		var bt_gobo: Button = root.find_child("Type_gobo", true, false)
		K.check("%s: el panel tiene los tipos Línea y Gobo" % mode, bt_line != null and bt_gobo != null)
		# GOBO de ventana: deja la cruz del marco a oscuras
		api.delete(l)
		var g = api.add_light(Vector2(450, 300), "gobo", {"pattern": "window", "angle": 0.0, "radius": 280.0, "energy": 1.6, "color": Color(1, 1, 1), "shadows": false})
		await K.frames(8)
		var pane: Color = await px(ab, Vector2(450 + 90, 300 + 90))   # cristal
		var bar: Color = await px(ab, Vector2(450, 300 + 90))         # marco vertical
		K.check("%s: el gobo de ventana: cristal claro y marco oscuro" % mode, pane.r - bar.r > 0.12, "%s / %s" % [pane, bar])
		await K.shot("gobo_" + mode)
		g.lamp_pattern = "blinds"
		await K.frames(4)
		K.check("%s: cambiar el patrón" % mode, String(g.lamp_pattern) == "blinds")
		# guardar y abrir: conserva tipo y patrón
		# RELIEVE: un bisel con «Luz de la escena» toma la dirección de la luz
		var FX = load("res://script_gdscript/shapes/fx_light.gd")
		var rr = api.add_rect(Vector2(650, 300), Vector2(120, 120), 10.0, "Relieve")
		api.delete(g)
		var pl = api.add_light(Vector2(350, 300), "point", {"radius": 600.0, "energy": 1.4, "shadows": false})
		await K.frames(4)
		var ang: Array = FX.scene_angles(rr)
		K.check("%s: relieve: luz a la izquierda → acimut ≈ 180°" % mode, not ang.is_empty() and absf(float(ang[0]) - 180.0) < 3.0, str(ang))
		pl.position = Vector2(650, 60)
		await K.frames(4)
		ang = FX.scene_angles(rr)
		K.check("%s: relieve: luz arriba → acimut ≈ 90°" % mode, not ang.is_empty() and absf(float(ang[0]) - 90.0) < 3.0, str(ang))
		var fxd: Dictionary = FX.defaults("bevel_emboss")
		fxd["type"] = "bevel_emboss"
		fxd["azimuth"] = 300.0
		fxd["scene_light"] = true
		K.check("%s: con «Luz de la escena» manda la luz (no su acimut fijo)" % mode, absf(float(FX.angles(rr, fxd, FX.BEVEL)[0]) - 90.0) < 3.0)
		fxd["scene_light"] = false
		K.check("%s: sin ella, su acimut propio" % mode, absf(float(FX.angles(rr, fxd, FX.BEVEL)[0]) - 300.0) < 0.01)
		# gobo con IMAGEN propia: su brillo es la máscara
		var mimg := Image.create(64, 64, false, Image.FORMAT_RGBA8)
		mimg.fill(Color.BLACK)
		mimg.fill_rect(Rect2i(32, 0, 32, 64), Color.WHITE)   # mitad derecha blanca
		var mpath := ProjectSettings.globalize_path("user://light_types/mask.png")
		DirAccess.make_dir_recursive_absolute(mpath.get_base_dir())
		mimg.save_png(mpath)
		api.delete(pl)
		var gi = api.add_light(Vector2(450, 300), "gobo", {"pattern": "image", "gobo_path": mpath, "angle": 0.0, "radius": 250.0, "energy": 1.6, "color": Color(1, 1, 1), "shadows": false})
		await K.frames(8)
		var right: Color = await px(ab, Vector2(450 + 100, 300))
		var left: Color = await px(ab, Vector2(450 - 100, 300))
		K.check("%s: gobo con imagen: alumbra donde la imagen es blanca" % mode, right.r - left.r > 0.15, "%s / %s" % [right, left])
		var CS0 = load("res://scripts/canvas/canvas_serializer.gd")
		CS0.safe_mode = true
		var tex_safe: Texture2D = LS._gobo_tex(0.0, "image", mpath)
		CS0.safe_mode = false
		K.check("%s: en modo seguro (visor) no carga imágenes externas" % mode, tex_safe == LS._gobo_tex(0.0, "window"))
		api.delete(gi)
		g = api.add_light(Vector2(450, 300), "gobo", {"pattern": "blinds", "radius": 200.0})
		var CS = load("res://scripts/canvas/canvas_serializer.gd")
		var d: Dictionary = CS._serialize_element(g)
		K.check("%s: se guarda con su patrón" % mode, (d.get("light", {}) as Dictionary).get("pattern", "") == "blinds", str(d.get("light", {})))
		var svg_path := ProjectSettings.globalize_path("user://light_types/%s.svg" % mode)
		DirAccess.make_dir_recursive_absolute(svg_path.get_base_dir())
		var ok: bool = await api.export(svg_path, ab, {"format": "svg"})
		var svg_txt := FileAccess.get_file_as_string(svg_path)
		K.check("%s: se exporta a SVG" % mode, ok and svg_txt.contains("mix-blend-mode:screen"))
		K.check("%s: el patrón del gobo va en el SVG (imagen con la fusión de la luz)" % mode, svg_txt.contains("<image") and svg_txt.contains("data:image/png"))
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
