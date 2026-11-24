# =============================================================================
# RUTA: res://script_gdscript/tools/move/drag_cursor.gd
# CURSOR PROPIO AL ARRASTRAR: mientras se arrastra con Mover o con el editor
# de nodos, el cursor del sistema se oculta y Vectopen dibuja el suyo en el
# MISMO fotograma que la figura → van pegados (0 ms de separación).
# Medido (vectopen_bench): con el cursor del sistema la figura iba ~45 ms por
# detrás (el compositor dibuja el cursor al instante y la figura tarda lo que
# tarda un fotograma de la app + el compositor). El tiempo mano → pantalla no
# cambia; lo que desaparece es la separación cursor–figura.
# Preferencia: user://vectopen_files.cfg [ui] soft_drag_cursor (por defecto sí).
# =============================================================================
extends CanvasLayer

const PREFS_PATH := "user://vectopen_files.cfg"
const CURSOR_TEX := "res://assets/cursor/cursor_default.png"
const HOTSPOT := Vector2(1, 1)
const START_PX := 3.0          # un clic suelto no lo activa
const TOOLS := ["MoveTool.gd", "NodeSelectionTool.gd"]

static var _loaded := false
static var _on := true

static func enabled() -> bool:
	if not _loaded:
		_loaded = true
		var cfg := ConfigFile.new()
		if cfg.load(PREFS_PATH) == OK:
			_on = bool(cfg.get_value("ui", "soft_drag_cursor", true))
	return _on

static func set_enabled(on: bool) -> void:
	_loaded = true
	_on = on
	var cfg := ConfigFile.new()
	cfg.load(PREFS_PATH)
	cfg.set_value("ui", "soft_drag_cursor", on)
	cfg.save(PREFS_PATH)

var canvas: Node = null
var _sprite: Sprite2D
var _pressed := false
var _press_pos := Vector2.ZERO
var active := false

func _ready() -> void:
	layer = 127
	name = "DragCursor"
	_sprite = Sprite2D.new()
	_sprite.centered = false
	_sprite.offset = -HOTSPOT
	_sprite.texture = load(CURSOR_TEX)
	_sprite.visible = false
	add_child(_sprite)

func _tool_ok() -> bool:
	if not is_instance_valid(canvas):
		return false
	var t = canvas.get("current_tool")
	return t != null and t.get_script() != null and String(t.get_script().resource_path).get_file() in TOOLS

## Escucha el ratón ANTES que nadie (_input): la página seleccionada se
## quedaba el clic en su propio _unhandled_input y el lienzo nunca lo veía.
## Solo se activa si el clic empieza sobre el LIENZO (no sobre un panel).
func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_pressed = enabled() and _tool_ok() and get_viewport().gui_get_hovered_control() == null
			_press_pos = event.position
		else:
			_pressed = false
			_end()
	elif event is InputEventMouseMotion and _pressed:
		if not active and event.position.distance_to(_press_pos) >= START_PX:
			_begin()
		if active:
			_sprite.position = event.position

func _begin() -> void:
	active = true
	# el mismo dibujo que el cursor moderno (si está activo)
	var sc := get_node_or_null("/root/SmartCursor")
	var tex: Texture2D = sc.arrow_texture() if sc and sc.has_method("arrow_texture") else null
	if tex:
		_sprite.texture = tex
		_sprite.offset = -sc.arrow_hotspot()
	else:
		_sprite.texture = load(CURSOR_TEX)
		_sprite.offset = -HOTSPOT
	_sprite.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN

func _end() -> void:
	if not active:
		return
	active = false
	_sprite.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

## Perder el foco: siempre vuelve el cursor del sistema.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_EXIT_TREE:
		_pressed = false
		_end()
