## Sombra y desenfoque TRANSPARENTES: sobre un fondo de color, la sombra y el
## borde desenfocado deben dejar ver lo de detrás (mezcla), nunca taparlo con
## un bloque opaco (blanco / negro / gris). Figura, grupo y texto.
extends SceneTree

var K
var api

func _init() -> void:
	_run.call_deferred()
	create_timer(300.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://fx_transparency")
	if not await K.boot("modern"):
		quit(1)
		return
	api = K.api
	var ab: Node2D = await K.artboard(Vector2(1200, 700), "FX", Color.WHITE)
	await K.look_at(ab)
	var EF = load("res://script_gdscript/ui/panels/effects/effects.gd")
	# fondo rojo y franjas verdes (para ver si se transparenta)
	var bg = api.add_rect(Vector2(600, 350), Vector2(1100, 600), 0.0, "Fondo")
	bg.fill_color = Color(0.9, 0.15, 0.15)
	bg.stroke_width = 0.0
	for i in 6:
		var s = api.add_rect(Vector2(150 + i * 180, 350), Vector2(40, 560), 0.0, "Franja%d" % i)
		s.fill_color = Color(0.1, 0.7, 0.2)
		s.stroke_width = 0.0
	# 1) sombra por defecto en un rectángulo azul
	var a = api.add_rect(Vector2(250, 200), Vector2(160, 120), 0.0, "Sombra")
	a.fill_color = Color(0.2, 0.3, 0.9)
	var sh: Dictionary = EF.default_effect("Drop Shadow")
	sh["offset_x"] = 30.0
	sh["offset_y"] = 30.0
	sh["blur"] = 20.0
	api.set_prop(a, "effects", [sh])
	# 2) desenfoque en una elipse amarilla
	var b = api.add_ellipse(Vector2(600, 200), Vector2(200, 140))
	b.fill_color = Color(1.0, 0.85, 0.1)
	var bl: Dictionary = EF.default_effect("Blur")
	bl["radius"] = 25.0
	api.set_prop(b, "effects", [bl])
	# 3) grupo con sombra
	var g1 = api.add_rect(Vector2(900, 180), Vector2(80, 80), 0.0, "G1")
	var g2 = api.add_ellipse(Vector2(980, 240), Vector2(80, 80))
	g1.fill_color = Color(0.2, 0.3, 0.9)
	g2.fill_color = Color(0.2, 0.3, 0.9)
	var g = api.group([g1, g2]) if api.has_method("group") else null
	if g:
		api.set_prop(g, "effects", [sh.duplicate()])
	# 4) texto con sombra y texto con desenfoque
	var t = api.add_text(Vector2(150, 480), "Sombra", 72, Color(0.2, 0.3, 0.9))
	api.set_prop(t, "effects", [sh.duplicate()])
	var t2 = api.add_text(Vector2(650, 480), "Blur", 72, Color(1.0, 0.85, 0.1))
	api.set_prop(t2, "effects", [bl.duplicate()])
	api.select([])
	await K.frames(30)
	await K.shot("fx_transparencia")
	print("RESULT: OK")
	quit(0)
