# =============================================================================
# CONFIGURACIÓN ▸ TAMAÑO DE ICONOS / DE LA INTERFAZ en los PANELES DE
# HERRAMIENTA (3D, luz, malla, texto): los iconos siguen el tamaño elegido al
# momento, y el visor 3D se renderiza a la escala de la interfaz (nítido a
# 150 %). Deja la configuración del usuario como estaba.
# =============================================================================
extends SceneTree
var K
func _init() -> void:
	_run.call_deferred()
	create_timer(150.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://ui_scale_panels")
	var had_cfg := FileAccess.file_exists("user://ui_scale.cfg")
	var cfg_bytes := FileAccess.get_file_as_bytes("user://ui_scale.cfg") if had_cfg else PackedByteArray()
	if not await K.boot("modern"):
		quit(1); return
	var api = K.api
	var ab: Node2D = await K.artboard(Vector2(900, 600), "T", Color.WHITE)
	var svc = root.get_node("UIScaleService")
	svc.set_scale(1.0, false)
	svc.set_icon_scale(1.0, false)
	await K.frames(6)
	api.select([])
	var tb: Node = root.find_child("ModernBottomToolbar", true, false)
	(tb.find_child("Tool_model3d", true, false) as Button).pressed.emit()
	for i in 8: await process_frame
	var panel: Control = root.find_child("model3d", true, false)
	var tile: Button = panel.find_child("Add_cube", true, false)
	var w0: int = tile.icon.get_width()
	svc.set_icon_scale(1.4, false)
	for i in 6: await process_frame
	var w1: int = tile.icon.get_width()
	K.check("iconos 140 %: los mosaicos del panel 3D crecen", w1 >= int(w0 * 1.3), "%d → %d px" % [w0, w1])
	K.check("…y el mosaico crece con su icono (sin cortarse)", tile.size.y >= w1 + 20, "alto %.0f" % tile.size.y)
	await K.shot("iconos_140")
	var m = api.add_primitive("cube", Vector2(450, 300), 300.0)
	await K.frames(10)
	panel.sync()
	await K.frames(4)
	var tg: Button = panel.find_child("Prim_cube", true, false)
	K.check("iconos 140 %: los conmutadores (tipo de figura) también", tg.icon and tg.icon.get_width() >= 18, str(tg.icon.get_width() if tg.icon else -1))
	var exp: Button = panel.find_child("Export3D", true, false)
	K.check("iconos 140 %: los botones de acción (Exportar…) también", exp.icon and exp.icon.get_width() >= 18, str(exp.icon.get_width() if exp.icon else -1))
	svc.set_icon_scale(1.0, false)
	for i in 6: await process_frame
	K.check("volver a 100 %: los iconos vuelven", tile.icon.get_width() == w0)
	# interfaz al 150 %: el 3D más píxeles
	await K.look_at(ab, 1.0)
	for i in 20: await process_frame
	var v0: Vector2i = m._viewport.size
	svc.set_scale(1.5, false)
	for i in 30: await process_frame
	var v1: Vector2i = m._viewport.size
	K.check("interfaz 150 %: el visor 3D se renderiza más grande (nítido)", v1.x >= int(v0.x * 1.35), "%s → %s" % [v0, v1])
	await K.shot("interfaz_150")
	svc.set_scale(1.0, false)
	await K.frames(4)
	# dejar la configuración del usuario como estaba
	if had_cfg:
		var f := FileAccess.open("user://ui_scale.cfg", FileAccess.WRITE)
		f.store_buffer(cfg_bytes)
		f.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://ui_scale.cfg"))
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
