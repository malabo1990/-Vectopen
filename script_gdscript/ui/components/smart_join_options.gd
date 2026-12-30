# =============================================================================
# RUTA: res://script_gdscript/ui/components/smart_join_options.gd
# «Unión inteligente» (interruptor y ajustes) para los paneles de Bézier y de
# Pincel: es el mismo ajuste en los dos.
# =============================================================================
extends VBoxContainer

const Settings = preload("res://script_gdscript/shapes/paths/path_settings.gd")
const TPS = preload("res://script_gdscript/ui/components/tool_panel_style.gd")

var _on: CheckBox
var _more: VBoxContainer
var _reach: NumericField
var _close: CheckBox
var _smooth: CheckBox
var _label: Label

func _init() -> void:
	name = "SmartJoin"
	add_theme_constant_override("separation", 4)

func _ready() -> void:
	_on = CheckBox.new()
	_on.name = "JoinOn"
	_on.text = "Unión inteligente"
	_on.tooltip_text = "Al terminar un trazo, lo engancha a los que cruza: quita lo que sobra y une los extremos"
	_on.focus_mode = Control.FOCUS_NONE
	_on.clip_text = true
	_on.add_theme_font_size_override("font_size", 11)
	_on.toggled.connect(func(v: bool) -> void:
		Settings.store("join_on", v)
		_more.visible = v)
	add_child(_on)
	_more = VBoxContainer.new()
	_more.add_theme_constant_override("separation", 4)
	add_child(_more)
	var row := HBoxContainer.new()
	_more.add_child(row)
	_label = Label.new()
	_label.text = "Alcance"
	_label.tooltip_text = "Hueco que se salva si el trazo se queda corto"
	_label.mouse_filter = Control.MOUSE_FILTER_PASS
	_label.add_theme_font_size_override("font_size", 11)
	_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_label)
	_reach = NumericField.new("", " px", 0.0, 60.0, 1.0)
	_reach.name = "JoinReach"
	_reach.custom_minimum_size = Vector2(90, 24)
	_reach.value_changed.connect(func(v: float) -> void: Settings.store("join_reach", v))
	row.add_child(_reach)
	_close = _check("JoinClose", "Cerrar si los extremos se encuentran", "join_close")
	_smooth = _check("JoinSmooth", "Unión suave, sin esquina", "join_smooth")
	visibility_changed.connect(_load)
	_load()
	style()

func _check(id: String, text: String, key: String) -> CheckBox:
	var c := CheckBox.new()
	c.name = id
	c.text = text
	c.tooltip_text = text
	c.focus_mode = Control.FOCUS_NONE
	c.clip_text = true
	c.add_theme_font_size_override("font_size", 11)
	c.toggled.connect(func(v: bool) -> void: Settings.store(key, v))
	_more.add_child(c)
	return c

## Lo guardado puede haber cambiado en el otro panel.
func _load() -> void:
	if not is_visible_in_tree() and is_inside_tree() and _on.has_meta("ready"):
		return
	_on.set_meta("ready", true)
	_on.set_pressed_no_signal(Settings.value("join_on"))
	_more.visible = Settings.value("join_on")
	_reach.value = Settings.value("join_reach")
	_close.set_pressed_no_signal(Settings.value("join_close"))
	_smooth.set_pressed_no_signal(Settings.value("join_smooth"))

func style() -> void:
	TPS.style_text(_label)
