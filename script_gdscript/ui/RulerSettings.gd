# =============================================================================
# RUTA: res://script_gdscript/ui/RulerSettings.gd
# Configuración › Reglas y guías. Todo lo guarda y lo aplica la propia regla
# (utils/regla.gd): el panel solo lo enseña, así el menú de la regla (clic
# derecho), los atajos y esta página dicen siempre lo mismo.
# (2026-12-22: los interruptores de la escena no estaban conectados a nada.)
# El imán a las guías está en «Ajuste (imán)»; aquí no se repite.
# =============================================================================
extends BoxContainer

## Colores por defecto de guías y destellos (los mismos que regla.gd).
const DEFAULT_COLORS := {
	"color_guia_normal": Color(0, 0.7, 0.9, 0.4),
	"color_guia_seleccionada": Color(0, 0.9, 1, 0.8),
	"color_guia_previsualizacion": Color(1, 0.6, 0, 0.8),
	"color_flash_crear": Color(0, 1, 0, 0.3),
	"color_flash_eliminar": Color(1, 0, 0, 0.3),
}
const COLOR_NAMES := {
	"color_guia_normal": "Guía normal", "color_guia_seleccionada": "Guía seleccionada",
	"color_guia_previsualizacion": "Previsualización", "color_flash_crear": "Flash crear",
	"color_flash_eliminar": "Flash eliminar",
}
const STYLES := [["moderna", "Moderna (sin barra)"], ["clasica", "Clásica (con barra)"],
	["minimalista", "Minimalista (solo indicadores)"]]

var _regla_node: Node
var _checks := {}
var _style_opt: OptionButton
var _width_opt: OptionButton
var _color_pickers: Dictionary = {}
var _syncing := false

func _ready() -> void:
	for c in get_children():   # filas antiguas de la escena
		remove_child(c)
		c.queue_free()
	_check("h", "Regla horizontal", func(r, on: bool) -> void: r.set_ruler_h_visible(on))
	_check("v", "Regla vertical", func(r, on: bool) -> void: r.set_ruler_v_visible(on))
	_check("guides", "Mostrar guías", func(r, on: bool) -> void: r.toggle_guides_visible(on))
	_style_opt = _option("RulerStyle", "Estilo de regla")
	for s in STYLES:
		_style_opt.add_item(tr(String(s[1])))
	_style_opt.item_selected.connect(func(i: int) -> void:
		_change(func(r) -> void: r.set_ruler_style(String(STYLES[i][0]))))
	_width_opt = _option("RulerWidth", "Grosor de las líneas")
	for g in [1, 2, 3, 4, 6]:   # regla.GROSORES
		_width_opt.add_item("%d px" % g)
	_width_opt.item_selected.connect(func(i: int) -> void:
		_change(func(r) -> void: r.set_grosor(r.GROSORES[i])))
	_check("contrast", "Contraste automático", func(r, on: bool) -> void: r.set_contraste_auto(on),
		"Aclara u oscurece las líneas según el color que tengan detrás.")
	var header := Label.new()
	header.text = tr("Colores de guía")
	header.custom_minimum_size = Vector2(0, 28)
	add_child(header)
	for prop in COLOR_NAMES:
		_color_row(prop, String(COLOR_NAMES[prop]))
	var row := _row("Limpiar guías")
	var btn := Button.new()
	btn.name = "ClearGuides"
	btn.text = "×"
	btn.tooltip_text = tr("Limpiar guías")
	btn.custom_minimum_size = Vector2(32, 24)
	btn.pressed.connect(func() -> void:
		var r = _find_regla()
		if r:
			r.quitar_guias())
	row.add_child(btn)
	visibility_changed.connect(_sync)
	await get_tree().process_frame
	var regla = _find_regla()
	if regla and not regla.ajustes_cambiados.is_connected(_sync):
		regla.ajustes_cambiados.connect(_sync)
	_sync()

func _row(text: String, tip := "") -> HBoxContainer:
	var row := HBoxContainer.new()
	row.custom_minimum_size = Vector2(0, 28)
	add_child(row)
	var lbl := Label.new()
	lbl.text = tr(text)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if tip != "":
		lbl.tooltip_text = tr(tip)
		lbl.mouse_filter = Control.MOUSE_FILTER_STOP
	row.add_child(lbl)
	return row

func _check(key: String, text: String, apply: Callable, tip := "") -> void:
	var cb := CheckButton.new()
	cb.name = "Ruler_" + key
	cb.accessibility_name = tr(text)
	_row(text, tip).add_child(cb)
	cb.toggled.connect(func(on: bool) -> void: _change(func(r) -> void: apply.call(r, on)))
	_checks[key] = cb

func _option(nm: String, text: String) -> OptionButton:
	var o := OptionButton.new()
	o.name = nm
	o.accessibility_name = tr(text)
	_row(text).add_child(o)
	return o

func _color_row(prop: String, text: String) -> void:
	var row := _row(text)
	var picker := ColorPickerButton.new()
	picker.custom_minimum_size = Vector2(24, 24)
	picker.color = DEFAULT_COLORS[prop]
	picker.accessibility_name = tr(text)
	picker.color_changed.connect(func(c: Color) -> void: _change(func(r) -> void: _set_color(r, prop, c)))
	row.add_child(picker)
	var reset := Button.new()
	reset.text = "↺"
	reset.tooltip_text = tr("Restablecer")
	reset.custom_minimum_size = Vector2(24, 24)
	reset.pressed.connect(func() -> void:
		picker.color = DEFAULT_COLORS[prop]
		_change(func(r) -> void: _set_color(r, prop, DEFAULT_COLORS[prop])))
	row.add_child(reset)
	_color_pickers[prop] = picker

func _set_color(r, prop: String, c: Color) -> void:
	r.set(prop, c)
	r._actualizar_vistas(true)

## Aplica un cambio en la regla y lo guarda.
func _change(f: Callable) -> void:
	var regla = _find_regla()
	if _syncing or regla == null:
		return
	f.call(regla)
	regla.guardar_ajustes()

func _find_regla() -> Node:
	if not is_instance_valid(_regla_node):
		_regla_node = get_tree().get_first_node_in_group(&"regla_lienzo") if is_inside_tree() else null
	return _regla_node

## Pone los controles como está la regla ahora.
func _sync() -> void:
	var r = _find_regla()
	if r == null:
		return
	_syncing = true
	_checks["h"].button_pressed = r.is_ruler_h_visible()
	_checks["v"].button_pressed = r.is_ruler_v_visible()
	_checks["guides"].button_pressed = r.guias_visibles
	_checks["contrast"].button_pressed = r.contraste_auto
	for i in STYLES.size():
		if STYLES[i][0] == r.estilo:
			_style_opt.select(i)
	for i in r.GROSORES.size():
		if is_equal_approx(r.GROSORES[i], r.grosor):
			_width_opt.select(i)
	for p in _color_pickers:
		_color_pickers[p].color = r.get(p)
	_syncing = false
