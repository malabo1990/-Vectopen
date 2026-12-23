# =============================================================================
# MODO DE VENTANA (2026-12-15): Vectopen nunca ARRANCA en pantalla completa,
# aunque una versión anterior la dejara guardada («Sin bordes» = pantalla
# completa exclusiva): sin barra de título no había forma fácil de cerrarlo.
# Arranca maximizado y F11 entra y sale de pantalla completa.
# =============================================================================
extends SceneTree

const CFG := "user://vectopen_window.cfg"
var K
var fails := 0

func _init() -> void:
	_run.call_deferred()
	create_timer(200.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func check(ok: bool, what: String) -> void:
	print(("OK   " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

func f11() -> void:
	for down in [true, false]:
		var k := InputEventKey.new()
		k.keycode = KEY_F11
		k.physical_keycode = KEY_F11
		k.pressed = down
		Input.parse_input_event(k)
		await K.frames(2)

func is_full() -> bool:
	return DisplayServer.window_get_mode() in [DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]

func _run() -> void:
	# Lo que dejaba guardado la 0.3.1 al elegir «Sin bordes».
	var old := ConfigFile.new()
	old.set_value("window", "maximize", false)
	old.set_value("window", "windowed", false)
	old.set_value("window", "fullscreen", false)
	old.set_value("window", "borderless", true)
	old.set_value("window", "size_preset", -1)
	old.save(CFG)
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://window_mode")
	if not await K.boot("modern"):
		quit(1)
		return
	await K.frames(30)
	check(not is_full(), "arranca en ventana (modo %d)" % DisplayServer.window_get_mode())
	var cfg := ConfigFile.new()
	cfg.load(CFG)
	check(not bool(cfg.get_value("window", "borderless", true)), "el ajuste antiguo de pantalla completa queda borrado")
	check(bool(cfg.get_value("window", "windowed", false)), "queda guardado «Ventana»")
	await f11()
	await K.frames(20)
	check(is_full(), "F11 pone pantalla completa")
	cfg.load(CFG)
	check(not bool(cfg.get_value("window", "fullscreen", true)), "la pantalla completa de F11 no se guarda")
	await f11()
	await K.frames(20)
	check(not is_full(), "F11 otra vez vuelve a la ventana (modo %d)" % DisplayServer.window_get_mode())
	var ws: Node = root.find_child("MANAGER WINDWS_REGLA", true, false)
	var panel: Node = null
	if ws:
		for n in ws.find_children("*", "BoxContainer", true, false):
			if n.has_method("_pick_window_mode"):
				panel = n
				break
	check(panel != null, "panel Configuración ▸ Ventana encontrado")
	if panel:
		panel._pick_window_mode("fullscreen")
		await K.frames(20)
		check(is_full(), "elegir Pantalla completa en el panel funciona")
		cfg.load(CFG)
		check(not bool(cfg.get_value("window", "fullscreen", true)), "y no se guarda para el próximo arranque")
		panel._pick_window_mode("windowed")
		await K.frames(20)
		check(not is_full(), "elegir Ventana sale de pantalla completa")
	print("RESULT: " + ("OK" if fails == 0 else "FAIL %d" % fails))
	quit(0 if fails == 0 else 1)
