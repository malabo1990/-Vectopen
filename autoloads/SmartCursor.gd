# =============================================================================
# VECTOPEN CORE — SMART MOUSE SYSTEM
# RUTA: res://autoloads/SmartCursor.gd
# =============================================================================
extends Node

## Sistema de cursor inteligente para Vectopen
## Delega la máquina de estados a CursorStateMachine (RefCounted).

signal cursor_changed(shape: int, color: Color, animation: int, size: float)

var _fsm: CursorStateMachine = null
var _accessibility_mode: bool = false

# ==========================================
# CICLO DE VIDA
# ==========================================

func _ready() -> void:
	_fsm = CursorStateMachine.new()
	_modern_setup()
	_update_cursor()

	if GlobalEvents:
		if GlobalEvents.has_signal("data_tool_changed"):
			GlobalEvents.data_tool_changed.connect(_on_tool_changed)
		if GlobalEvents.has_signal("tool_changed"):
			GlobalEvents.tool_changed.connect(_on_tool_changed)
		if GlobalEvents.has_signal("data_selection_changed"):
			GlobalEvents.data_selection_changed.connect(_on_selection_changed)
		if GlobalEvents.has_signal("performance_warning"):
			GlobalEvents.performance_warning.connect(_on_error_occurred)


func _process(delta: float) -> void:
	_fsm.update(delta)
	_update_cursor()
	_modern_tick(delta)


# ==========================================
# API PÚBLICA
# ==========================================

func set_state(state: int) -> void:
	if _fsm.current_state == state:
		return
	_fsm.set_state(state)
	cursor_changed.emit(_fsm.current_shape, _fsm.current_color, _fsm.current_animation, _fsm.current_size * _fsm.pulse_factor)


func set_interactive_element(interactive: bool) -> void:
	_fsm.set_interactive_element(interactive)
	cursor_changed.emit(_fsm.current_shape, _fsm.current_color, _fsm.current_animation, _fsm.current_size * _fsm.pulse_factor)


func set_size(size: float) -> void:
	_fsm.set_size(size)


func get_current_state() -> int:
	return _fsm.current_state


func get_current_color() -> Color:
	return _fsm.current_color


func get_current_size() -> float:
	return _fsm.current_size


func get_current_shape() -> int:
	return _fsm.current_shape


func get_pulse_factor() -> float:
	return _fsm.pulse_factor


func get_halo_factor() -> float:
	return _fsm.halo_factor


func get_rotation_angle() -> float:
	return _fsm.rotation_angle


func set_accessibility_mode(enabled: bool) -> void:
	_accessibility_mode = enabled


# ==========================================
# MANEJO DE SEÑALES
# ==========================================

func _on_tool_changed(tool_name: String) -> void:
	set_tool_badge(tool_name)
	match tool_name:
		"MoveTool", "SelectTool":
			set_state(CursorStateMachine.CursorState.ACTIVE)
		"BrushTool", "PenTool", "RectangleTool", "CircleTool":
			set_state(CursorStateMachine.CursorState.CREATIVE)
		"TextTool", "ParagraphTool":
			set_state(CursorStateMachine.CursorState.TEXT_EDIT)
		"EraserTool":
			set_state(CursorStateMachine.CursorState.WARNING)
		_:
			set_state(CursorStateMachine.CursorState.NEUTRAL)


func _on_selection_changed() -> void:
	if DataRepository and DataRepository.get_selected_count() > 0:
		set_state(CursorStateMachine.CursorState.ACTIVE)
	else:
		set_state(CursorStateMachine.CursorState.NEUTRAL)


func _on_error_occurred(_error_msg: String) -> void:
	set_state(CursorStateMachine.CursorState.WARNING)
	get_tree().create_timer(2.0).timeout.connect(_restore_state)



func _restore_state() -> void:
	if DataRepository and DataRepository.get_selected_count() > 0:
		set_state(CursorStateMachine.CursorState.ACTIVE)
	elif ToolManager and ToolManager.get_current_tool_name():
		_on_tool_changed(ToolManager.get_current_tool_name())
	else:
		set_state(CursorStateMachine.CursorState.NEUTRAL)


var _last_shape := -1
var _last_emit_shape := -1
var _last_emit_anim := -1
var _last_emit_size := -1.0
var _last_emit_color := Color(-1, -1, -1, -1)

func _update_cursor() -> void:
	var final_size: float = _fsm.current_size * _fsm.pulse_factor
	var shp := _fsm.animation_to_cursor_shape()
	if shp != _last_shape:
		_last_shape = shp
		Input.set_default_cursor_shape(shp)
	if _fsm.current_shape != _last_emit_shape or _fsm.current_animation != _last_emit_anim \
			or absf(final_size - _last_emit_size) > 0.01 or _fsm.current_color != _last_emit_color:
		_last_emit_shape = _fsm.current_shape
		_last_emit_anim = _fsm.current_animation
		_last_emit_size = final_size
		_last_emit_color = _fsm.current_color
		cursor_changed.emit(_fsm.current_shape, _fsm.current_color, _fsm.current_animation, final_size)


# =============================================================================
# CURSOR MODERNO (cursor_kit.gd): triángulo con borde y sombra, como cursor del
# SISTEMA (sin retraso). Estados automáticos:
#   normal · rojo = no permitido (CURSOR_FORBIDDEN) o Esc · gris = sobre un
#   control desactivado · verde = destello al confirmar una acción (historial)
#   · espera = exportando / importando (degradado que gira).
# Gota de color: etiqueta pegada al cursor con el modo y la muestra.
# Preferencias en user://vectopen_files.cfg [ui] modern_cursor, cursor_scale.
# =============================================================================
const _Kit = preload("res://script_gdscript/ui/cursor/cursor_kit.gd")
const PREFS_PATH := "user://vectopen_files.cfg"
const FLASH_S := 0.35
const WAIT_STEP_S := 0.08
const BUSY_TIMEOUT_S := 60.0
const VECTOPEN_SHAPES := [
	Input.CURSOR_ARROW,
	Input.CURSOR_CROSS,
	Input.CURSOR_POINTING_HAND,
	Input.CURSOR_DRAG,
	Input.CURSOR_CAN_DROP,
	Input.CURSOR_MOVE,
]

const CURSOR_SCALE_MIN := 0.75
const CURSOR_SCALE_MAX := 3.0
const CURSOR_SCALE_STEPS := [0.75, 1.0, 1.35, 1.85, 2.5, 3.0]
const CURSOR_SCALE_LABELS := ["Pequeño", "Normal", "Grande", "Muy grande", "Extra grande", "Máximo (baja visión)"]

signal modern_cursor_changed

var modern_enabled := true
var cursor_scale := 1.0          # 0.75 pequeño · 1.0 normal · 1.35 grande · 1.85–3.0 baja visión
var active_tool_badge := ""      # insignia contextual abajo a la derecha (polygon, pen, brush…)
var _arrow_state := ""           # estado aplicado ahora a CURSOR_ARROW
var _arrow_badge := ""           # insignia aplicada ahora a CURSOR_ARROW
var _flash_state := ""
var _flash_left := 0.0
var _busy := 0
var _busy_left := 0.0
var _wait_t := 0.0
var _wait_frame := 0
var _hover_check_t := 0.0
var _hover_disabled := false
var _eyedrop: Callable = Callable()
var _eyedrop_label: String = "RGB"
var _overlay: CanvasLayer
var _pill: PanelContainer
var _pill_text: Label
var _pill_swatch: Panel

func _modern_setup() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PREFS_PATH) == OK:
		modern_enabled = bool(cfg.get_value("ui", "modern_cursor", true))
		cursor_scale = clampf(float(cfg.get_value("ui", "cursor_scale", 1.0)), CURSOR_SCALE_MIN, CURSOR_SCALE_MAX)
	if not OS.has_feature("headless") and DisplayServer.get_name() != "headless":
		_build_overlay()
	_connect_modern_signals.call_deferred()
	apply_modern()

## Diferido: HistoryManager se carga después que este autoload.
func _connect_modern_signals() -> void:
	var hm := get_node_or_null("/root/HistoryManager")
	if hm and hm.has_signal("action_committed"):
		hm.action_committed.connect(func(_n: String) -> void: flash("confirm"))
	var ge := get_node_or_null("/root/GlobalEvents")
	if ge:
		for sg in ["export_started", "import_started"]:
			if ge.has_signal(sg):
				ge.connect(sg, func(_a = null, _b = null) -> void: set_busy(true))
		for sg in ["export_finished", "export_error", "import_finished", "import_error"]:
			if ge.has_signal(sg):
				ge.connect(sg, func(_a = null, _b = null) -> void: set_busy(false))

## Escala total: preferencia × escala de la pantalla (tope 240 px para X11/Wayland/Windows).
func _total_scale() -> float:
	var ds := 1.0
	if DisplayServer.get_name() != "headless":
		ds = maxf(1.0, DisplayServer.screen_get_scale())
	return clampf(cursor_scale * ds, 0.75, 7.5)

func set_modern_enabled(on: bool) -> void:
	modern_enabled = on
	_save_pref("modern_cursor", on)
	apply_modern()

func set_cursor_scale(sc: float) -> void:
	cursor_scale = clampf(sc, CURSOR_SCALE_MIN, CURSOR_SCALE_MAX)
	_save_pref("cursor_scale", cursor_scale)
	apply_modern()

func step_cursor_scale(dir: int) -> void:
	var best := 1
	var best_d := 999.0
	for i in CURSOR_SCALE_STEPS.size():
		var d := absf(float(CURSOR_SCALE_STEPS[i]) - cursor_scale)
		if d < best_d:
			best_d = d
			best = i
	var next_i := clampi(best + dir, 0, CURSOR_SCALE_STEPS.size() - 1)
	set_cursor_scale(float(CURSOR_SCALE_STEPS[next_i]))

func _save_pref(key: String, v) -> void:
	var cfg := ConfigFile.new()
	cfg.load(PREFS_PATH)
	cfg.set_value("ui", key, v)
	cfg.save(PREFS_PATH)

## Instala (o quita) los cursores modernos en las formas del sistema.
func apply_modern() -> void:
	_arrow_state = ""
	if not modern_enabled:
		for shp in VECTOPEN_SHAPES + [Input.CURSOR_FORBIDDEN, Input.CURSOR_WAIT, Input.CURSOR_BUSY]:
			Input.set_custom_mouse_cursor(null, shp)
		modern_cursor_changed.emit()
		return
	var sc := _total_scale()
	var hs := _Kit.hotspot(sc)
	Input.set_custom_mouse_cursor(_Kit.texture("cancel", sc), Input.CURSOR_FORBIDDEN, hs)
	_apply_wait_frame()
	_refresh_arrow(true)
	modern_cursor_changed.emit()

## Vuelve a poner el cursor moderno en esas formas (para quien las cambió un
## momento, p. ej. el cuentagotas, y quiere dejarlas como estaban).
func restore_shapes(shapes: Array) -> void:
	for shp in shapes:
		Input.set_custom_mouse_cursor(null, shp)
	if modern_enabled:
		apply_modern()

func arrow_texture() -> Texture2D:
	return _Kit.texture("normal", _total_scale(), 0, active_tool_badge) if modern_enabled else null

## Fija la insignia contextual (abajo a la derecha del cursor) para la herramienta activa.
func set_tool_badge(tool_name: String) -> void:
	var b := _Kit.normalize_badge(tool_name)
	if b == active_tool_badge:
		return
	active_tool_badge = b
	_refresh_arrow(true)

func arrow_hotspot() -> Vector2:
	return _Kit.hotspot(_total_scale())

## Estado que debe llevar la flecha ahora mismo.
func current_arrow_state() -> String:
	if _flash_left > 0.0 and _flash_state != "":
		return _flash_state
	if _busy > 0:
		return "wait"
	if _hover_disabled:
		return "disabled"
	return "normal"

func _refresh_arrow(force := false) -> void:
	if not modern_enabled:
		return
	var st := current_arrow_state()
	if st == _arrow_state and active_tool_badge == _arrow_badge and not force and st != "wait":
		return
	var sc := _total_scale()
	var hs := _Kit.hotspot(sc)
	var tex: Texture2D = _Kit.texture(st, sc, _wait_frame if st == "wait" else 0, active_tool_badge)
	_arrow_state = st
	_arrow_badge = active_tool_badge
	if tex:
		# En modo pincel no pisar nunca CURSOR_ARROW con el triángulo (ni tras
		# confirmar un trazo en el historial); solo vuelve al cambiar de herramienta.
		var is_brush := active_tool_badge == "brush"
		for shp in VECTOPEN_SHAPES:
			if is_brush and shp == Input.CURSOR_ARROW:
				continue
			Input.set_custom_mouse_cursor(tex, shp, hs)

func _apply_wait_frame() -> void:
	var sc := _total_scale()
	var tex := _Kit.texture("wait", sc, _wait_frame)
	if tex:
		Input.set_custom_mouse_cursor(tex, Input.CURSOR_WAIT, _Kit.hotspot(sc))
		Input.set_custom_mouse_cursor(tex, Input.CURSOR_BUSY, _Kit.hotspot(sc))

## Destello breve: "confirm" (verde) o "cancel" (rojo).
func flash(state: String) -> void:
	if not modern_enabled:
		return
	_flash_state = state
	_flash_left = FLASH_S
	_refresh_arrow()

func set_busy(on: bool) -> void:
	_busy = maxi(0, _busy + (1 if on else -1))
	_busy_left = BUSY_TIMEOUT_S if _busy > 0 else 0.0
	_refresh_arrow()

func is_busy() -> bool:
	return _busy > 0

## Gota de color: `sampler(viewport_pos) -> Color`; vacío = apagar.
func set_eyedropper(sampler: Callable, mode_label: String = "RGB") -> void:
	_eyedrop = sampler
	_eyedrop_label = mode_label
	if is_instance_valid(_pill) and not sampler.is_valid():
		_pill.visible = false

func _input(event: InputEvent) -> void:
	if modern_enabled and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		flash("cancel")

func _modern_tick(delta: float) -> void:
	if not modern_enabled:
		return
	var need := false
	if _flash_left > 0.0:
		_flash_left -= delta
		if _flash_left <= 0.0:
			_flash_state = ""
			need = true
	if _busy > 0:
		_busy_left -= delta
		if _busy_left <= 0.0:     # nadie avisó del final: no dejarlo atascado
			_busy = 0
			need = true
		_wait_t += delta
		if _wait_t >= WAIT_STEP_S:
			_wait_t = 0.0
			_wait_frame = (_wait_frame + 1) % _Kit.WAIT_FRAMES
			_apply_wait_frame()
			need = true
	_hover_check_t -= delta
	if _hover_check_t <= 0.0:
		_hover_check_t = 0.05
		var dis := _hovered_is_disabled()
		if dis != _hover_disabled:
			_hover_disabled = dis
			need = true
	if need:
		_refresh_arrow(true)
	_tick_eyedropper()

func _hovered_is_disabled() -> bool:
	var vp := get_viewport()
	if vp == null:
		return false
	var c := vp.gui_get_hovered_control()
	if c == null:
		return false
	if c is BaseButton:
		return (c as BaseButton).disabled
	if c is LineEdit:
		return not (c as LineEdit).editable
	if c is Range and c.get("editable") == false:
		return true
	return false

# ── etiqueta de la gota de color ─────────────────────────────────────────────
func _build_overlay() -> void:
	_overlay = CanvasLayer.new()
	_overlay.name = "ModernCursorOverlay"
	_overlay.layer = 128
	add_child(_overlay)
	_pill = PanelContainer.new()
	_pill.name = "EyedropperPill"
	_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pill.visible = false
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.03, 0.04, 0.96)
	sb.set_corner_radius_all(12)
	sb.border_color = Color(1, 1, 1, 0.95)
	sb.set_border_width_all(2)
	sb.content_margin_left = 14
	sb.content_margin_right = 6
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 6
	sb.shadow_offset = Vector2(1, 2)
	_pill.add_theme_stylebox_override("panel", sb)
	_overlay.add_child(_pill)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pill.add_child(row)
	_pill_text = Label.new()
	_pill_text.add_theme_color_override("font_color", Color.WHITE)
	var bold := load("res://assets/fonts/Inter-Bold.ttf")
	if bold:
		_pill_text.add_theme_font_override("font", bold)
	_pill_text.add_theme_font_size_override("font_size", 13)
	_pill_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_pill_text)
	_pill_swatch = Panel.new()
	_pill_swatch.custom_minimum_size = Vector2(26, 26)
	_pill_swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_pill_swatch)

var _eyedrop_last_pos := Vector2(-1, -1)

func _tick_eyedropper() -> void:
	if not is_instance_valid(_pill):
		return
	if not _eyedrop.is_valid():
		if _pill.visible:
			_pill.visible = false
		return
	var vp := get_viewport()
	var mp := vp.get_mouse_position()
	var inside := vp.get_visible_rect().has_point(mp)
	_pill.visible = inside
	if not inside or mp == _eyedrop_last_pos:
		return
	_eyedrop_last_pos = mp
	var sc := cursor_scale
	_pill.scale = Vector2(sc, sc)
	var c: Color = _eyedrop.call(mp)
	_pill_text.text = "%s  #%s" % [_eyedrop_label, c.to_html(false).to_upper()]
	var ssb := StyleBoxFlat.new()
	ssb.bg_color = c
	ssb.set_corner_radius_all(7)
	ssb.border_color = Color(1, 1, 1, 0.9)
	ssb.set_border_width_all(1)
	_pill_swatch.add_theme_stylebox_override("panel", ssb)
	# a la derecha de la punta, centrada con el triángulo; dentro de la ventana
	var pos := mp + Vector2(26, 2) * _total_scale()
	var sz := _pill.get_combined_minimum_size() * sc
	var vis := vp.get_visible_rect().size
	if pos.x + sz.x > vis.x - 4:
		pos.x = mp.x - sz.x - 8
	pos.y = clampf(pos.y, 4, vis.y - sz.y - 4)
	_pill.position = pos

func is_eyedropper_active() -> bool:
	return _eyedrop.is_valid()
