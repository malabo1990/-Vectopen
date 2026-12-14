# =============================================================================
# VECTOPEN — SECCIONES «FILTROS» Y «VECTORIZAR» DEL INSPECTOR (Modern y Pro)
# RUTA: res://script_gdscript/ui/components/inspector_fx_sections.gd
#
# Pedido del usuario: los filtros y el vectorizado tienen que estar en el
# inspector (como el texto, los efectos y el trazo), no en botones de la
# barra. Reutiliza los MISMOS paneles que la ventana de Efectos de Smart
# (filters_panel.gd y vectorize_panel.gd): una sola implementación.
#
# - Plegables (el inspector no se hace eterno); el estado se recuerda.
# - FILTROS se ve con algo seleccionado; VECTORIZAR solo con una imagen.
# =============================================================================
extends VBoxContainer

const FILTERS := "filters"
const VECTORIZE := "vectorize"
const SHADER := "shader"
const SCRIPT := "script"
const MATERIAL := "material"
## Panel que muestra cada sección (los mismos de la ventana Efectos de Smart).
const CONTENT := {
	FILTERS: ["filters_panel", "FiltersContent"],
	VECTORIZE: ["vectorize_panel", "VectorizeContent"],
	SHADER: ["shader_panel", "ShaderContent"],
	SCRIPT: ["script_panel", "ScriptContent"],
	MATERIAL: ["material_panel", "MaterialContent"],
}

## Plegado / desplegado por sección (compartido entre Modern y Pro).
static var _open := {FILTERS: false, VECTORIZE: true, SHADER: false, SCRIPT: false, MATERIAL: false}
## Abiertas desde su icono junto a «Exportar» (UX-13): se ven aunque no haya
## selección (o no sea una imagen), hasta que se cierran.
static var _pinned := {}

static func set_pinned(section_kind: String, on: bool) -> void:
	if on:
		_pinned[section_kind] = true
	else:
		_pinned.erase(section_kind)

var kind := FILTERS
var _btn: Button
var _body: Control
var _content: Control = null

static func create(section_kind: String, node_name: String) -> Control:
	var s = load("res://script_gdscript/ui/components/inspector_fx_sections.gd").new()
	s.kind = section_kind
	s.name = node_name
	return s

func _ready() -> void:
	add_theme_constant_override("separation", 4)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn = Button.new()
	_btn.name = "Header"
	_btn.flat = true
	_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_btn.focus_mode = Control.FOCUS_NONE
	_btn.add_theme_font_size_override("font_size", 11)
	_btn.pressed.connect(_toggle)
	add_child(_btn)
	_body = VBoxContainer.new()
	_body.name = "Body"
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_body)
	if kind == SHADER:
		# Parámetros (uniforms) del shader del objeto seleccionado (encargo 27).
		_body.add_child(preload("res://script_gdscript/ui/components/shader_params_box.gd").new())
	_apply_theme()
	_refresh_header()
	var ic := get_node_or_null("/root/InspectorCore")
	if ic and ic.has_signal("changed"):
		ic.changed.connect(func(_p) -> void: _sync_visibility())
	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_signal("theme_changed"):
		tm.theme_changed.connect(func(_m) -> void: _apply_theme())
	var lm := get_node_or_null("/root/LanguageManager")
	if lm and lm.has_signal("language_changed"):
		lm.language_changed.connect(func(_l) -> void: _refresh_header())
	# El plegado es compartido entre Modern y Pro: al volver a verse, mostrar
	# el estado actual (antes la cabecera decía «abierta» y el cuerpo seguía oculto).
	visibility_changed.connect(func() -> void:
		if is_visible_in_tree():
			_refresh_header())
	_sync_visibility()

func title() -> String:
	var t: String
	match kind:
		FILTERS: t = tr("FILTERS_SECTION")
		VECTORIZE: t = tr("VECTORIZE_SECTION")
		SHADER: t = "SHADER"
		MATERIAL: t = tr("Material")
		_: t = "SCRIPT"
	# tipo frase, como los demás títulos del inspector (Figma)
	if t == t.to_upper() and t.length() > 1:
		t = t.substr(0, 1) + t.substr(1).to_lower()
	return t

func is_open() -> bool:
	return bool(_open.get(kind, false))

func _toggle() -> void:
	_open[kind] = not is_open()
	if not is_open():
		_pinned.erase(kind)
	_refresh_header()
	_sync_visibility()

func _refresh_header() -> void:
	if not is_instance_valid(_btn):
		return
	_btn.text = ("▾  " if is_open() else "▸  ") + title()
	_btn.tooltip_text = tr("Mostrar / ocultar")
	if is_open():
		_ensure_content()
	_body.visible = is_open()

## El panel se crea al abrir la sección la primera vez (arranque ligero).
func _ensure_content() -> void:
	if is_instance_valid(_content):
		return
	var spec: Array = CONTENT[kind]
	_content = load("res://script_gdscript/ui/panels/effects/%s.gd" % spec[0]).new()
	_content.name = spec[1]
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_child(_content)
	if _content.has_method("set_compact"):
		_content.set_compact(true)   # código arriba, biblioteca debajo
	# Su título («Filtros») sobra: la cabecera plegable ya lo dice.
	var t = _content.get("_title")
	if t is CanvasItem:
		(t as CanvasItem).visible = false

## FILTROS: hay selección. VECTORIZAR: la selección tiene una imagen.
func _sync_visibility() -> void:
	var ic := get_node_or_null("/root/InspectorCore")
	var sel: Array = ic.selection() if ic and ic.has_method("selection") else []
	if _pinned.get(kind, false):
		visible = true
	elif kind == SCRIPT:
		# UX-19: sin nada asignado no se muestra; se abre con su icono de la
		# barra superior (los scripts trabajan con todo el documento).
		visible = false
	elif kind == SHADER:
		# UX-19: solo si algún objeto seleccionado tiene un shader asignado.
		visible = false
		for n in sel:
			if is_instance_valid(n) and n.has_meta("custom_shader") and not (n.get_meta("custom_shader", {}) as Dictionary).is_empty():
				visible = true
				break
	elif kind == MATERIAL:
		# Solo visible en el inspector si el objeto tiene material PBR 2D (o se
		# abre desde el botón Material de la barra de efectos).
		visible = false
		for n in sel:
			if is_instance_valid(n) and n.has_meta("vector_material_id") and not String(n.get_meta("vector_material_id", "")).is_empty():
				visible = true
				break
	elif kind == FILTERS:
		# 2026-12-14 (petición del usuario): oculto como Shader y Material;
		# solo si el objeto YA tiene filtros (o se abre a mano). Se añaden
		# desde el botón Efectos / Filtros de la barra.
		visible = false
		for n in sel:
			if is_instance_valid(n):
				var fl = ic._read(n, "filters") if ic.has_method("_read") else null
				if fl is Array and not (fl as Array).is_empty():
					visible = true
					break
	else:
		var has_img := false
		for n in sel:
			if is_instance_valid(n) and (n is Sprite2D or (n is Node and n.has_meta("image_path"))):
				has_img = true
				break
		visible = has_img

func _apply_theme() -> void:
	if not is_instance_valid(_btn):
		return
	var tm := get_node_or_null("/root/ThemeManager")
	var S = tm.Slot if tm else null
	var text: Color = tm.get_color(S.PANEL_TEXT) if (tm and S) else Color(0.9, 0.9, 0.9)
	_btn.add_theme_color_override("font_color", text)
	_btn.add_theme_color_override("font_hover_color", text)
	_btn.add_theme_color_override("font_pressed_color", text)
