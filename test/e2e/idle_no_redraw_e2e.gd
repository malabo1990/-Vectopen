## REPOSO SIN REDIBUJAR: con el documento quieto, el motor no debe volver a
## dibujar la ventana (antes 30 veces por segundo: ~25-50 % de un núcleo sin
## tocar nada). Causas encontradas (2026-12-21):
##  1. SmartCursor emite cursor_changed en cada fotograma (pulso del tamaño) y
##     el lienzo repintaba + tocaba los parámetros de un material.
##  2. Las reglas se repintaban en cada fotograma.
##  3. Las Camera2D reenviaban su transformación en cada paso.
##  4. El panel de página reescribía su color/tamaño cada 15 fotogramas
##     aunque no cambiaran (2 repintados por segundo).
## Además: reposo profundo a 10 fps cuando nada se dibuja (≈1 % de CPU).
## Y que, en reposo, mover / hacer zoom por código sigue aplicándose al
## instante y las reglas siguen al cambio.
##   bash test/run_e2e.sh idle_no_redraw_e2e
extends SceneTree
var K

func _init() -> void:
	_run.call_deferred()
	create_timer(240.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func rate(seconds: float = 3.0) -> float:
	var d0 := Engine.get_frames_drawn()
	var t0 := Time.get_ticks_msec()
	await create_timer(seconds).timeout
	return (Engine.get_frames_drawn() - d0) / ((Time.get_ticks_msec() - t0) / 1000.0)

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://idle_no_redraw")
	var mode := OS.get_environment("ONLY_MODE") if OS.get_environment("ONLY_MODE") != "" else "modern"
	K.check("arranque", await K.boot(mode))
	K.api.add_rect(Vector2(200, 200), Vector2(120, 80), 8)
	# Esperar a que PerformanceManager entre en reposo (3 s + gracia de arranque).
	await create_timer(7.0).timeout
	K.check("en reposo (bajo consumo)", OS.low_processor_usage_mode)
	var r := await rate()
	K.check("en reposo no se redibuja", r <= 0.7, "%.1f fotogramas/s (antes 30)" % r)
	var pm = root.get_node("/root/PerformanceManager")
	K.check("reposo profundo (bucle a 10 fps)", Engine.max_fps == pm.DEEP_IDLE_FPS, "max_fps=%d" % Engine.max_fps)
	# Algo que se dibuja por código en reposo sube otra vez a IDLE_FPS.
	var anim := [true]
	var redraw_loop := func() -> void:
		while anim[0]:
			K.canvas.queue_redraw()
			await process_frame
	redraw_loop.call()
	await create_timer(1.0).timeout
	var r_anim := await rate(1.5)
	anim[0] = false
	K.check("animación en reposo vuelve a ritmo de reposo normal", Engine.max_fps == pm.IDLE_FPS and r_anim > 15.0, "max_fps=%d, %.1f fotogramas/s" % [Engine.max_fps, r_anim])
	# En reposo, el zoom por código se aplica al instante (cámara congelada).
	var cam: Camera2D = K.canvas.camera
	var before: Transform2D = cam.get_viewport().canvas_transform
	var regla = root.find_children("*", "", true, false).filter(func(n): return n.get_script() and String(n.get_script().resource_path).ends_with("utils/regla.gd"))
	var draws := [0]
	if not regla.is_empty() and regla[0].regla_horizontal:
		regla[0].regla_horizontal.draw.connect(func(): draws[0] += 1)
	cam.zoom *= 1.5
	cam.position += Vector2(40, 0)
	await K.frames(4)
	K.check("zoom por código en reposo se aplica", not cam.get_viewport().canvas_transform.is_equal_approx(before))
	K.check("las reglas siguen al zoom", regla.is_empty() or draws[0] > 0, "%d repintados de la regla" % draws[0])
	print("RESULT: %s" % ("OK" if K.fails == 0 else "FAIL %d" % K.fails))
	quit(0 if K.fails == 0 else 1)
