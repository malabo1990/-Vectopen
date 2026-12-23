# =============================================================================
# RUTA: res://script_gdscript/ui/shelves/brush_shelf.gd
# BARRA DE PINCELES (como la estantería de recursos de Blender): aparece abajo
# al activar el Pincel, con una tarjeta por tipo —la herramienta dibujada, su
# trazo REAL y su nombre— y detrás los pinceles guardados en «Mis pinceles». Se pliega con la
# flecha y recuerda cómo se dejó. Las tarjetas se crean la primera vez.
# =============================================================================
extends "res://script_gdscript/ui/shelves/bottom_shelf.gd"

const PanelBrush = preload("res://script_gdscript/ui/panel_brush.gd")
const BrushPresets = preload("res://script_gdscript/tools/brush_presets.gd")
const CFG := "user://bottom_shelves.cfg"
const BrushArt = preload("res://script_gdscript/ui/shelves/brush_art.gd")
const CARD := Vector2(88, 84)

var folded := false
var _cards := {}          # estilo → Button
var _preset_cards := {}   # nombre → Button
var _presets := {}        # nombre → datos
var _active_preset := ""
var _shown_key := ""
var _btn_fold: Button
var _built := false

func _build() -> void:
	name = "BrushShelf"
	add_to_group("brush_shelf")
	var cfg := ConfigFile.new()
	if cfg.load(CFG) == OK:
		folded = bool(cfg.get_value("brush", "folded", false))
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	add_child(box)
	box.add_child(scroll)
	_btn_fold = small_button("Fold", "res://icon/UI/nav-arrow-down.svg", "Plegar la barra de pinceles")
	_btn_fold.pressed.connect(func() -> void: set_folded(not folded))
	box.add_child(_btn_fold)
	var ge := get_node_or_null("/root/GlobalEvents")
	if ge:
		ge.data_tool_changed.connect(_on_tool)
	var lm := get_node_or_null("/root/LanguageManager")
	if lm and lm.has_signal("language_changed"):
		lm.language_changed.connect(func(_l: String) -> void:
			if _built:
				_fill())
	var t = _tool()
	if t:
		_on_tool("brush")

func _on_tool(tool_name: String) -> void:
	var on := tool_name == "brush"
	if on and not _built:
		_built = true
		_fill()
	visible = on
	if on:
		_shown_key = ""

func _tool() -> BrushTool:
	var canvas := get_tree().get_first_node_in_group("_vectopen_canvas") if is_inside_tree() else null
	if canvas and canvas.has_method("get_current_tool"):
		return canvas.get_current_tool() as BrushTool
	return null

func _fill() -> void:
	for c in row.get_children():
		row.remove_child(c)
		c.queue_free()
	_cards.clear()
	for info in PanelBrush.STYLES_INFO:
		var id := String(info["id"])
		var b := _card("Brush_" + id, tr(String(info["name"])), tr(String(info["desc"])), id)
		b.pressed.connect(func() -> void: pick_style(id))
		_cards[id] = b
	refresh_presets()

## Vuelve a leer «Mis pinceles» (lo llama el panel al guardar o borrar uno).
func refresh_presets() -> void:
	if not _built:
		return
	for k in _preset_cards:
		row.remove_child(_preset_cards[k])
		_preset_cards[k].queue_free()
	_preset_cards.clear()
	_presets.clear()
	for p in BrushPresets.list():
		var nm := String(p.get("name", ""))
		var b := _card("Preset_" + nm.validate_node_name(), nm, tr("Usar este pincel"), String(p.get("style", "pen")), p)
		b.pressed.connect(func() -> void: pick_preset(nm))
		_preset_cards[nm] = b
		_presets[nm] = p
	_shown_key = ""
	apply_theme()
	fit.call_deferred()

func _card(node_name: String, text: String, tip: String, style_id: String, saved := {}) -> Button:
	var b := Button.new()
	b.name = node_name
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_ACCESSIBILITY
	b.custom_minimum_size = CARD
	b.tooltip_text = tip
	b.accessibility_name = text
	var g := BrushArt.new(style_id, saved)
	g.name = "Sample"
	g.set_anchors_preset(Control.PRESET_FULL_RECT)
	g.offset_left = 5
	g.offset_right = -5
	g.offset_top = 5
	g.offset_bottom = -22
	b.add_child(g)
	var l := Label.new()
	l.name = "Title"
	l.text = text
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", 11)
	l.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	l.offset_left = 4
	l.offset_right = -4
	l.offset_top = -21
	l.offset_bottom = -4
	b.add_child(l)
	row.add_child(b)
	return b

func pick_style(id: String) -> void:
	var t := _tool()
	if t == null:
		return
	_active_preset = ""
	t.apply_brush_style(id)
	t.save_pressure_settings()
	_after_pick()

func pick_preset(nm: String) -> void:
	var t := _tool()
	if t == null or not _presets.has(nm):
		return
	BrushPresets.apply(_presets[nm], t)
	_active_preset = nm
	_after_pick()

func _after_pick() -> void:
	_shown_key = ""
	_sync()
	get_tree().call_group("brush_panel", "_sync_from_tool")

func _process(d: float) -> void:
	super(d)
	_sync()

## Marca el pincel en uso, venga de donde venga el cambio (panel, tarjeta
## rápida, atajo). Solo toca los botones cuando cambia.
func _sync() -> void:
	var t := _tool()
	if t == null:
		return
	if _active_preset != "" and (not _presets.has(_active_preset) or String(_presets[_active_preset].get("style", "pen")) != t.brush_style):
		_active_preset = ""
	var key := t.brush_style + "|" + _active_preset
	if key == _shown_key:
		return
	_shown_key = key
	for id in _cards:
		_mark(_cards[id], _active_preset == "" and id == t.brush_style)
	for nm in _preset_cards:
		_mark(_preset_cards[nm], nm == _active_preset)

func _mark(b: Button, on: bool) -> void:
	b.set_pressed_no_signal(on)
	style_card(b, on)
	(b.get_node("Title") as Label).add_theme_color_override("font_color", ProUIStyle.col("PANEL_TEXT" if on else "TEXT_SECONDARY"))
	if on:
		scroll.ensure_control_visible.call_deferred(b)

func set_folded(on: bool) -> void:
	folded = on
	var cfg := ConfigFile.new()
	cfg.load(CFG)
	cfg.set_value("brush", "folded", on)
	cfg.save(CFG)
	apply_theme()
	fit()

func apply_theme() -> void:
	super()
	scroll.visible = not folded
	if _btn_fold:
		_btn_fold.set_meta("shelf_icon", "res://icon/UI/nav-arrow-up.svg" if folded else "res://icon/UI/nav-arrow-down.svg")
		_btn_fold.set_meta("tooltip_key", "Mostrar los pinceles" if folded else "Plegar la barra de pinceles")
		retip(_btn_fold)
		style_small(_btn_fold)
	_shown_key = ""
	_sync()
