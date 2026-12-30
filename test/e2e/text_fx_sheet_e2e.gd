# =============================================================================
# HOJA DE REVISIÓN: cada efecto, efecto de forma y filtro sobre un TÍTULO y un
# PÁRRAFO (texto rojo con i, j, ñ, puntos y acentos). Guarda una captura por
# caso (user://e2e_text_fx/<texto>_<efecto>.png) y comprueba lo básico:
#   · el efecto cambia la imagen          · el texto sigue visible
#   · los puntos de la i/j no quedan recortados (el centro del punto lleno)
#   flatpak run --command=godot org.godotengine.Godot --path . --screen 1 \
#       -s res://test/e2e/text_fx_sheet_e2e.gd   (TFX_ONLY=nombre)
# =============================================================================
extends SceneTree

var K
var api
var ab: Node2D
var fails := 0
var out_dir := "user://e2e_text_fx"
const NEUTRAL_AT_ADD := ["brightness_contrast", "exposure", "hue_saturation", "split_toning", "temperature", "vibrance", "glass", "bloom"]
const MOVES_DOTS := ["Arc", "Bend Along", "Bulge", "Perspective", "Twist", "Wave", "Roughen", "Hatch",
	"kaleidoscope", "ripple", "twirl", "glitch", "zoom_blur", "pixelate", "dither", "halftone", "crosshatch", "edges", "sketch"]

func _init() -> void:
	_run.call_deferred()
	create_timer(1500.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func check(name: String, ok: bool, extra := "") -> void:
	print(("E2E OK   " if ok else "E2E FAIL ") + name + ("  " + extra if extra != "" else ""))
	if not ok:
		fails += 1

func _screen_rect(n: Node2D) -> Rect2i:
	var TB = load("res://script_gdscript/text/text_box.gd")
	var g: Rect2 = TB.global_rect(n).grow(60.0)
	var xf := n.get_viewport().get_canvas_transform()
	var r := Rect2(xf * g.position, Vector2.ZERO).expand(xf * g.end)
	return Rect2i(r).intersection(Rect2i(Vector2i.ZERO, root.get_texture().get_size()))

func _shot(n: Node2D) -> Image:
	await K.frames(6)
	await create_timer(0.7).timeout   # horneado de sombras/desenfoques
	root.get_node("PerformanceManager").set_idle_render(false)   # en reposo no llega ningún dibujo
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image().get_region(_screen_rect(n))

func _diff(a: Image, b: Image) -> int:
	var c := 0
	for y in range(0, mini(a.get_height(), b.get_height()), 2):
		for x in range(0, mini(a.get_width(), b.get_width()), 2):
			var p := a.get_pixel(x, y)
			var q := b.get_pixel(x, y)
			if absf(p.r - q.r) + absf(p.g - q.g) + absf(p.b - q.b) > 0.15:
				c += 1
	return c

## Centros (en la imagen recortada) de los puntos de i/j: piezas de glifo
## pequeñas y casi redondas por encima de otra pieza.
func _dots(n: Node2D) -> Array:
	var lb = n.get_node_or_null("DisplayLabel")
	if lb == null or not lb.has_method("glyph_shapes"):
		return []
	var xf: Transform2D = n.get_viewport().get_canvas_transform() * n.get_global_transform() * (lb as Control).get_transform()
	var origin := Vector2(_screen_rect(n).position)
	var out: Array = []
	for g in lb.glyph_shapes():
		if (g as Array).size() < 2:
			continue
		for c in g:
			var bb := Rect2((c as PackedVector2Array)[0], Vector2.ZERO)
			for q in c:
				bb = bb.expand(q)
			var others_below := false
			for c2 in g:
				if c2 != c and (c2 as PackedVector2Array)[0].y > bb.end.y:
					others_below = true
			if others_below and bb.size.x < 40 and absf(bb.size.x - bb.size.y) < bb.size.x * 0.6:
				out.append(xf * bb.get_center() - origin)
	return out

func _case(n: Node2D, label: String, kind: String, type: String) -> void:
	var base := await _shot(n)
	match kind:
		"fx":
			api.add_effect(n, type)
		"forma":
			api.add_effect(n, type)
		"filtro":
			api.add_filter(n, type)
	var img := await _shot(n)
	var tag := "%s_%s" % [label, type.replace(" ", "_")]
	img.save_png(ProjectSettings.globalize_path("%s/%s.png" % [out_dir, tag]))
	var d := _diff(base, img)
	var problems: Array = []
	# Neutros al añadirlos (ajustes con valor 0, como en Photoshop), vidrio
	# esmerilado (desenfoca lo de DETRÁS: sobre blanco no se ve) y bloom
	# (solo brillan las zonas claras): no cambiar nada es lo correcto.
	if d < 20 and not (type in NEUTRAL_AT_ADD):
		problems.append("no cambia nada (%d)" % d)
	# puntos de la i: su centro no debe quedar vacío (blanco). Los efectos
	# que DEFORMAN o ESTILIZAN mueven o tramean el punto: no se mira ahí.
	for p in ([] if type in MOVES_DOTS else _dots(n)):
		var pi := Vector2i(p)
		if pi.x >= 0 and pi.y >= 0 and pi.x < img.get_width() and pi.y < img.get_height():
			if img.get_pixel(pi.x, pi.y).get_luminance() > 0.93 and base.get_pixel(pi.x, pi.y).get_luminance() < 0.93:
				problems.append("punto de i/j vacío en %s" % pi)
	check("%s · %s" % [label, type], problems.is_empty(), " ".join(problems))
	match kind:
		"fx", "forma":
			api.clear_effects(n)
		"filtro":
			api.clear_filters(n)
	await K.frames(4)

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, out_dir)
	if not await K.boot("modern"):
		quit(1)
		return
	api = K.api
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))
	ab = await K.artboard(Vector2(1600, 1000), "T", Color.WHITE)
	await create_timer(1.5).timeout
	var only := OS.get_environment("TFX_ONLY")
	var title: Node2D = api.add_text(ab.to_global(Vector2(200, 200)), "Título vivo, ij ñ", 72, Color(0.85, 0.1, 0.1))
	var para: Node2D = api.add_text_box(Rect2(ab.to_global(Vector2(200, 500)), Vector2(520, 220)), "Párrafo de prueba: imagina iglesias y jirafas; ¿sí? ¡Qué día!", 30, Color(0.85, 0.1, 0.1))
	await K.frames(10)
	var cases: Array = []
	for t in load("res://script_gdscript/ui/panels/effects/effects.gd").EFFECT_ORDER:
		cases.append(["fx", t])
	for t in load("res://script_gdscript/shapes/path_fx.gd").ORDER:
		cases.append(["forma", t])
	for t in api.filter_types():
		cases.append(["filtro", t])
	for pair in [["titulo", title], ["parrafo", para]]:
		var n: Node2D = pair[1]
		for o in [title, para]:
			o.visible = o == n
		K.canvas.camera.zoom = Vector2.ONE
		K.canvas.camera.global_position = load("res://script_gdscript/text/text_box.gd").global_rect(n).get_center()
		root.get_node("SelectionManager").clear()
		await K.frames(6)
		for c in cases:
			if only != "" and only != c[1]:
				continue
			await _case(n, pair[0], c[0], c[1])
	print("RESULT: %s" % ("OK" if fails == 0 else "FAIL (%d)" % fails))
	quit(0 if fails == 0 else 1)
