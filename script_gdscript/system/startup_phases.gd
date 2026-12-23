# =============================================================================
# VECTOPEN — ARRANQUE EN 3 FASES
# RUTA: res://script_gdscript/system/startup_phases.gd
#
# Fase 1 (lo que trae main.tscn): lienzo, mesa de trabajo, barra de
#   herramientas, capas y reglas → la ventana se ve y se trabaja ~1 s antes.
# Fase 2 (justo después del primer fotograma): contenido de propiedades —
#   inspector acoplado, menú del botón derecho, selector de color, efectos.
# Fase 3: el resto — archivos/exportar, ajustes, barras del modo Modern y la
#   paleta de comandos.
#
# Godot compila todos los scripts de una escena ANTES de mostrarla, así que
# estos paneles ya no están en main.tscn: se cargan a trozos (sliced_load.gd,
# sin hilos: podían bloquear la app) y se añaden UNO por fotograma, en su
# sitio y con los mismos ajustes que tenían en main.tscn.
# Sin pantalla (pruebas headless) y para lo que el modo de UI muestra al
# arrancar (Modern), se añaden antes del primer fotograma, como antes.
# =============================================================================
class_name StartupPhases
extends Node

signal panel_added(panel: Control)
signal phase_done(phase: int)
signal all_done

const GROUP := &"vectopen_startup_phases"
## Engine.has_meta(DONE_META) → todas las fases terminaron (lo usan las e2e).
const DONE_META := &"vectopen_startup_done"

## Orden original de los hijos en main.tscn: respeta el orden de dibujo.
const _ORDER := {
	".": ["windows_ recla", "Logo", "tools", "Layout", "tool_in_Mouse", "Cursor_moue",
		"pickr_color_windows", "Panel_PREVIEW", "PanelContainer", "panel__effects",
		"Control2", "PanelContainer2", "keyboard", "Panel_export", "DockedInspector",
		"ModernTopBar", "ModernNavRail", "ModernBottomToolbar", "CommandPalette",
		"AdaptiveUIManager"],
	"windows_ recla": ["regla horizontal", "regla vertical", "Button", "MANAGER WINDWS_REGLA"],
}

## Paneles por fases, con los ajustes que tenían en main.tscn (mismo orden).
## early_modes: modos de UI que los muestran al arrancar → antes del 1er frame.
const PANELS := [
	# only_modes: con ventana, solo se crea en esos modos (MEMORIA: el
	# inspector de Modern son ~1250 nodos, ~16 MB); al pasar a Modern lo crea
	# AdaptiveUIManager con ensure().
	{"name": "DockedInspector", "phase": 2, "parent": ".", "early_modes": ["modern"], "only_modes": ["modern"],
		"scene": "res://scenes/ui/docked_inspector.tscn",
		"props": [["visible", false], ["layout_mode", 1]]},
	{"name": "tool_in_Mouse", "phase": 2, "parent": ".",
		"scene": "res://scenes/ui/tool_in_mouse.tscn",
		"props": [["layout_mode", 0], ["offset_left", 1045.0], ["offset_top", 128.0],
			["offset_right", 1267.0], ["offset_bottom", 488.0]]},
	{"name": "pickr_color_windows", "phase": 2, "parent": ".",
		"scene": "res://scenes/ui/pickr_color_tool.tscn",
		"props": [["visible", false], ["layout_mode", 1], ["anchors_preset", 1],
			["anchor_left", 1.0], ["anchor_right", 1.0], ["offset_left", -218.0],
			["offset_top", 66.0], ["offset_right", -16.0], ["offset_bottom", 440.0],
			["grow_horizontal", 0]]},
	{"name": "panel__effects", "phase": 2, "parent": ".",
		"scene": "res://scenes/ui/panel__effects.tscn",
		"props": [["visible", false], ["layout_mode", 1]]},
	{"name": "Panel_export", "phase": 3, "parent": ".",
		"scene": "res://scenes/ui/panel_export.tscn",
		"props": [["visible", false], ["z_index", 20], ["z_as_relative", false],
			["layout_mode", 1], ["offset_top", -370.0], ["offset_bottom", 0.0]]},
	{"name": "MANAGER WINDWS_REGLA", "phase": 3, "parent": "windows_ recla",
		"scene": "res://scenes/ui/panels/manager_windws_regla.tscn",
		"props": [["layout_mode", 1], ["offset_left", 24.0], ["offset_top", 24.0],
			["offset_right", 652.0], ["offset_bottom", 489.0]]},
	{"name": "ModernTopBar", "phase": 3, "parent": ".", "early_modes": ["modern"],
		"scene": "res://scenes/ui/modern/modern_top_bar.tscn",
		"props": [["visible", false], ["layout_mode", 1]]},
	{"name": "ModernNavRail", "phase": 3, "parent": ".", "early_modes": ["modern"],
		"scene": "res://scenes/ui/modern/modern_nav_rail.tscn",
		"props": [["visible", false], ["layout_mode", 1]]},
	{"name": "ModernBottomToolbar", "phase": 3, "parent": ".", "early_modes": ["modern"],
		"scene": "res://scenes/ui/modern/modern_bottom_toolbar.tscn",
		"props": [["visible", false], ["layout_mode", 1]]},
	{"name": "CommandPalette", "phase": 3, "parent": ".",
		"scene": "res://scenes/ui/modern/command_palette.tscn",
		"props": [["visible", false], ["layout_mode", 1]]},
]

var _main: Node = null
var _pending: Array = []      # paneles aún por añadir (fases 2 y 3)
const SlicedLoad = preload("res://script_gdscript/system/sliced_load.gd")
var _loaded := {}             # escena → recurso ya cargado, a la espera de añadirse
var _done := false

func _ready() -> void:
	add_to_group(GROUP)
	Engine.remove_meta(DONE_META)
	_main = get_parent()
	# main está montando a sus hijos: no se le puede añadir nada hasta su ready.
	_main.ready.connect(_on_main_ready, CONNECT_ONE_SHOT)

## Marca de tiempo del arranque (VECTOPEN_PERF=1 → consola;
## VECTOPEN_PERF_FILE=ruta → se añade a ese archivo, también en la exportada).
static func perf(what: String) -> void:
	preload("res://script_gdscript/system/perf_mark.gd").mark(what)

func _on_main_ready() -> void:
	perf("escena principal lista (_ready)")
	var mode := _ui_mode()
	var all_now := DisplayServer.get_name() == "headless"
	var early: Array = []
	for p in PANELS:
		if _existing(p) != null:
			continue
		if all_now or mode in p.get("early_modes", []):
			early.append(p)
		elif p.has("only_modes") and not (mode in p["only_modes"]):
			continue
		else:
			_pending.append(p)
	for p in early:
		_add(p)
	if not early.is_empty():
		# El modo de UI se aplicó (AdaptiveUIManager._ready) sin estos paneles.
		var aui := _main.get_node_or_null("AdaptiveUIManager")
		if aui and aui.has_method("apply_ui_mode"):
			aui.apply_ui_mode(mode)

	if _pending.is_empty():
		_finish()
	else:
		_run_phases()

## Fases 2 y 3: carga a trozos y añade un panel por fotograma.
func _run_phases() -> void:
	await RenderingServer.frame_post_draw   # la ventana ya se ve
	perf("primer fotograma dibujado")
	# El archivo con el que se abrió Vectopen, YA (no hace falta esperar a
	# los paneles de las fases 2 y 3 para verlo).
	_open_launch_files()
	await get_tree().process_frame
	for phase in [2, 3]:
		var list := _pending.filter(func(p: Dictionary) -> bool: return p["phase"] == phase)
		for p in list:
			if _existing(p) == null:
				_loaded[p["scene"]] = await SlicedLoad.fetch(get_tree(), p["scene"])
				if not is_inside_tree():
					return
			if _existing(p) == null:
				_add(p)
				await get_tree().process_frame
				if not is_inside_tree():
					return
		phase_done.emit(phase)
		perf("fase %d terminada" % phase)
	_finish()

func _finish() -> void:
	if _done:
		return
	_done = true
	_pending.clear()
	Engine.set_meta(DONE_META, true)
	_fit_window_to_screen.call_deferred()
	_add_shelves()
	all_done.emit()
	# Doble clic / «Abrir con»: abrir el archivo que pasó el sistema (si no se
	# abrió ya tras el primer fotograma).
	_open_launch_files.call_deferred()
	_warm_up()

## Lo que no hace falta para mostrar la ventana, pero sí pronto (importar; la
## API de scripts la precarga PluginManager): se compila a trozos, ya con la ventana
## lista. Así el primer uso no se para.
const WARM_UP := [
	"res://script_gdscript/system/ps_import.gd",
]
var _warm: Array = []   # referencias: que no se descarguen

func _warm_up() -> void:
	if DisplayServer.get_name() == "headless":
		return
	for path: String in WARM_UP:
		_warm.append(await SlicedLoad.fetch(get_tree(), path))
		if not is_inside_tree():
			return
	perf("precarga terminada")

## Barras de abajo: pinceles (al activar el Pincel) y trabajos recientes (al
## iniciar sin un archivo). Detrás de los paneles: nunca tapan un menú.
func _add_shelves() -> void:
	if _main == null or _main.has_node("BrushShelf"):
		return
	var previews: Node = load("res://script_gdscript/ui/shelves/recent_previews.gd").new()
	add_child(previews)
	var recent: Control = load("res://script_gdscript/ui/shelves/recent_shelf.gd").new()
	recent.previews = previews
	for shelf: Control in [load("res://script_gdscript/ui/shelves/brush_shelf.gd").new(), recent]:
		_main.add_child(shelf)
		var ly := _main.get_node_or_null("Layout")
		if ly:
			_main.move_child(shelf, ly.get_index())
	var sm := get_node_or_null("/root/SaveManager")
	if LaunchFiles.from_args(OS.get_cmdline_args() + OS.get_cmdline_user_args()).is_empty() \
			and sm and sm.current_path == "" and not sm.is_modified:
		recent.open_shelf()

var _launch_opened := false

func _open_launch_files() -> void:
	if _launch_opened or not is_inside_tree():
		return
	_launch_opened = true
	LaunchFiles.open_startup_files(get_tree())

## VAL-03: la ventana debe caber en la pantalla. El proyecto pide «maximizada»,
## pero el gestor de ventanas no siempre lo aplica al arrancar: quedaba una
## ventana de 1920 px desplazada y el lateral derecho (Inspector) fuera de la
## pantalla. Si no cabe en el área útil de su pantalla, se maximiza.
func _fit_window_to_screen() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var mode := DisplayServer.window_get_mode()
	if mode in [DisplayServer.WINDOW_MODE_MAXIMIZED, DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]:
		return
	var scr := DisplayServer.window_get_current_screen()
	var usable := DisplayServer.screen_get_usable_rect(scr)
	var win := Rect2i(DisplayServer.window_get_position(), DisplayServer.window_get_size())
	if not usable.grow(2).encloses(win):
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MAXIMIZED)

func is_done() -> bool:
	return _done

## Añade YA el panel `panel_name` si aún no está (p. ej. clic derecho en el
## primer segundo). Devuelve el panel o null.
func ensure(panel_name: String) -> Control:
	for p in PANELS:
		if p["name"] == panel_name:
			var e := _existing(p)
			return e if e != null else _add(p)
	return null

## Termina YA todas las fases (bloquea hasta compilar lo que falte).
func ensure_all() -> void:
	for p in _pending.duplicate():
		if _existing(p) == null:
			_add(p)
	_finish()

## F11: entra y sale de pantalla completa (al salir, ventana maximizada).
func _shortcut_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo or k.keycode != KEY_F11:
		return
	if DisplayServer.get_name() == "headless":
		return
	var full := DisplayServer.window_get_mode() in [DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MAXIMIZED if full else DisplayServer.WINDOW_MODE_FULLSCREEN)
	get_viewport().set_input_as_handled()

# El menú del botón derecho escucha en su propio _input: si llega un clic
# derecho antes de la fase 2, se crea ya y se le pasa el evento.
func _input(event: InputEvent) -> void:
	if _done or not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT):
		return
	for p in PANELS:
		if p["name"] == "tool_in_Mouse" and _existing(p) == null:
			var menu := _add(p)
			if menu and menu.has_method("_input"):
				menu._input(event)
			return

func _existing(p: Dictionary) -> Control:
	var parent := _main.get_node_or_null(NodePath(p["parent"])) if _main else null
	return parent.get_node_or_null(NodePath(p["name"])) as Control if parent else null

func _add(p: Dictionary) -> Control:
	var parent := _main.get_node_or_null(NodePath(p["parent"])) if _main else null
	if parent == null:
		return null
	var scene_path: String = p["scene"]
	var ps: PackedScene = null
	if _loaded.has(scene_path):
		ps = _loaded[scene_path] as PackedScene
		_loaded.erase(scene_path)
	if ps == null:
		ps = load(scene_path) as PackedScene
	if ps == null:
		push_error("StartupPhases: no se pudo cargar " + scene_path)
		return null
	var node := ps.instantiate() as Control
	node.name = p["name"]
	for kv in p["props"]:
		node.set(kv[0], kv[1])
	parent.add_child(node)
	_place(parent, node, _ORDER.get(p["parent"], []))
	_pending.erase(p)
	panel_added.emit(node)
	perf("  añadido %s" % p["name"])
	return node

## Coloca `node` justo detrás del hermano anterior que ya exista en `order`.
func _place(parent: Node, node: Node, order: Array) -> void:
	var i := order.find(String(node.name))
	if i < 0:
		return
	for j in range(i - 1, -1, -1):
		var prev := parent.get_node_or_null(NodePath(order[j]))
		if prev:
			parent.move_child(node, prev.get_index() + 1)
			return
	parent.move_child(node, 0)

func _ui_mode() -> String:
	var gui := get_node_or_null("/root/GlobalUI")
	return gui.get_ui_mode() if gui and gui.has_method("get_ui_mode") else "smart"
