extends PanelContainer

const FX_DIR := "res://scenes/ui/panels/effects/fx/"

const EFFECT_ORDER := [
	"Drop Shadow", "Inner Shadow", "Outline", "Blur",
	"Color Overlay", "Gradient Overlay", "Inner Glow",
	"3D", "Bevel Emboss", "Extrusion",
]

## Tarjetas construidas por código (sin .tscn): 3D (iluminación, Affinity),
## Bisel y relieve (Photoshop) y Extrusión.
const CODE_CARD := preload("res://script_gdscript/ui/panels/effects/fx/fx_code_card.gd")
const CODE_CARDS := ["3D", "Bevel Emboss", "Extrusion"]
const FxLight = preload("res://script_gdscript/shapes/fx_light.gd")
const PathFx = preload("res://script_gdscript/shapes/path_fx.gd")
const FxIcons = preload("res://script_gdscript/ui/panels/effects/fx_icons.gd")
## Ids del menú: los efectos de FORMA van a partir de aquí
const SHAPE_ID0 := 100
## «Fusión» (Blend) en el grupo Objetos: con 2+ objetos seleccionados.
const BLEND_ID := 900
## Deformaciones interactivas en lienzo (fusionadas en Forma) + Fusión 3D (en Objetos).
const ENVELOPE_ID := 901
const TOPO_ID := 902
const BLEND3D_ID := 903
## «Filtros…»: abre la sección de filtros (cristal, grano, duotono, neón…)
const FILTERS_ID := 904

const EFFECT_SCENES := {
	"Blur": preload(FX_DIR + "blur.tscn"),
	"Outline": preload(FX_DIR + "outline.tscn"),
	"Inner Shadow": preload(FX_DIR + "inner_shadow.tscn"),
	"Drop Shadow": preload(FX_DIR + "drop_shadow.tscn"),
	"Color Overlay": preload(FX_DIR + "color_overlay.tscn"),
	"Gradient Overlay": preload(FX_DIR + "gradient_overlay.tscn"),
	"Inner Glow": preload(FX_DIR + "inner_glow.tscn"),
}

@onready var _add_button: Button = %AddEffect
@onready var _add_popup: PopupMenu = %AddEffectPopup
@onready var _effects_list: VBoxContainer = %EffectsList

var _is_syncing: bool = false
var _empty_label: Label = null
## Edición EN VIVO de parámetros: se escribe al momento y UN paso de deshacer
## se registra al terminar el gesto (sin cambios durante 0,45 s). Antes cada
## valor de un arrastre era una acción de deshacer + un aviso completo.
var _live_before: Dictionary = {}   # figura -> efectos antes del gesto
var _commit_timer: Timer = null

func _ready() -> void:
	_commit_timer = Timer.new()
	_commit_timer.one_shot = true
	_commit_timer.timeout.connect(_commit_live)
	add_child(_commit_timer)
	_setup_empty_label()
	_add_button.pressed.connect(_on_add_pressed)
	_add_popup.id_pressed.connect(_on_popup_id_pressed)
	_setup_popup()

	var ic = _get_inspector_core()
	if ic and ic.has_signal("changed"):
		if not ic.changed.is_connected(_on_inspector_changed):
			ic.changed.connect(_on_inspector_changed)

	_sync_from_inspector()
	_fit_when_embedded.call_deferred()
	# Sin botón ✕ en la cabecera: ocultaba el panel y su botón de la barra no
	# siempre lo volvía a mostrar. Se abre y cierra con ese botón.
	var header := get_parent().get_parent().get_node_or_null("MarginContainer/HBoxContainer") if get_parent() and get_parent().get_parent() else null
	var cancel := header.get_node_or_null("cancel") if header else null
	if cancel:
		header.remove_child(cancel)
		cancel.queue_free()
	# Cada pestaña con SU ancho: Shader y Script anchas, el resto compacto.
	# Antes al volver de Shader/Script a Efectos el panel seguía ancho.
	if header:
		for b in header.get_children():
			_wire_tab_size(b)
		header.child_entered_tree.connect(_wire_tab_size)   # Filtros llega después
	# Pestaña "Filters" (grano, duotono, neón, glitch…): se crea por código.
	(func() -> void: load("res://script_gdscript/ui/panels/effects/filters_panel.gd").install(self)).call_deferred()
	# Pestaña "Material" (Materiales Vectoriales PBR 2D compartidos): se crea por código.
	(func() -> void: load("res://script_gdscript/ui/panels/effects/material_panel.gd").install(self)).call_deferred()
	# Pestañas "Shader" (código + biblioteca), "Vectorizar" (imagen → Bézier)
	# y "Script" (GDScript con la API + complementos). ARRANQUE RÁPIDO: se
	# montan la PRIMERA VEZ que se muestran (antes, ~190 ms al abrir Vectopen
	# aunque nadie las mirase). install() es idempotente.
	_install_tab_lazily("Shader", "shader_panel")
	_install_tab_lazily("Vectorizar", "vectorize_panel")
	_install_tab_lazily("Script", "script_panel")
	_restyle()
	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_signal("theme_changed"):
		tm.theme_changed.connect(func(_m: String) -> void: _restyle())

const TAB_SIZES := {"ButtonShader": Vector2(760, 560), "ButtonScript": Vector2(800, 600)}

func _wire_tab_size(b: Node) -> void:
	if b is Button and not (b as Button).pressed.is_connected(_on_tab_size.bind(String(b.name))):
		(b as Button).pressed.connect(_on_tab_size.bind(String(b.name)))

func _on_tab_size(btn_name: String) -> void:
	_apply_tab_size.call_deferred(btn_name)

## Ancho (y alto mínimo) del panel según la pestaña; el borde derecho queda fijo.
func _apply_tab_size(btn_name: String) -> void:
	var n: Node = self
	while n and not (n is Control and (n as Control).name == "panel__effects"):
		n = n.get_parent()
	var win := n as Control
	if win == null:
		return
	var vp := win.get_viewport_rect().size
	var root := win.get_child(0) as Control if win.get_child_count() > 0 else null
	var compact_w := maxf(300.0, ceilf((root.get_combined_minimum_size().x if root else 0.0)))
	var want: Vector2 = TAB_SIZES.get(btn_name, Vector2(compact_w, 0.0))
	var w := minf(want.x, vp.x - 40.0)
	win.offset_left = win.offset_right - w
	var h := minf(want.y, vp.y - win.offset_top - 40.0)
	if win.size.y < h:
		win.offset_bottom = win.offset_top + h

## Monta la pestaña `host_name` con `<script_file>.gd` cuando su anfitrión
## se vuelve visible por primera vez (o ya, si se ve al arrancar).
func _install_tab_lazily(host_name: String, script_file: String) -> void:
	var install := func() -> void:
		load("res://script_gdscript/ui/panels/effects/%s.gd" % script_file).install(self)
	var content := get_parent()
	var host := content.get_node_or_null(host_name) as Control if content else null
	if host == null or host.is_visible_in_tree():
		install.call_deferred()
		return
	var done := [false]
	host.visibility_changed.connect(func() -> void:
		if not done[0] and host.is_visible_in_tree():
			done[0] = true
			install.call())

## Diseño común con la pestaña Filtros, con los colores del tema actual.
func _restyle() -> void:
	var ui = load("res://script_gdscript/ui/panels/effects/fx_ui.gd")
	ui.style_panel_bg(self)
	var title := get_node_or_null("MarginContainer/VBoxContainer/Toolbar/Label") as Label
	if title:
		ui.style_title(title)
	_add_button.text = ui.t("+ Add effect")
	ui.style_add_button(_add_button)
	ProUIStyle.style_popup(_add_popup)
	if _empty_label:
		_empty_label.text = ui.t("No selection\nSelect an object to edit effects")
		ui.style_empty(_empty_label)
	var sc := _effects_list.get_parent() as ScrollContainer
	if sc:
		ui.style_scroll(sc)
	_effects_list.add_theme_constant_override("separation", 4)
	for c in _effects_list.get_children():
		if c.has_method("dress"):
			c.dress()
	var content := get_parent()
	if content and content.owner is Control:
		ui.style_window(content.owner as Control)
		ui.restyle_tabs(content.get_parent().get_node_or_null("MarginContainer/HBoxContainer") as Container)

func _setup_empty_label() -> void:
	_empty_label = Label.new()
	_empty_label.name = "EmptyLabel"
	_empty_label.text = "No selection\nSelect an object to edit effects"
	_empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_empty_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_empty_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.65, 1.0))
	_empty_label.add_theme_font_size_override("font_size", 12)
	if _effects_list and _effects_list.get_parent():
		_effects_list.get_parent().add_child(_empty_label)

func _get_inspector_core() -> Node:
	return get_node_or_null("/root/InspectorCore")

## Menú «+ Añadir efecto» en dos grupos, cada efecto con su icono:
## FORMA (cambian el contorno: efectos de trazado en vivo) y APARIENCIA.
func _setup_popup() -> void:
	_add_popup.clear()
	var ui = load("res://script_gdscript/ui/panels/effects/fx_ui.gd")
	var ic_col: Color = ProUIStyle.col("ICON_PRIMARY")
	_add_popup.add_separator(ui.t("Shape"))
	for i in range(PathFx.ORDER.size()):
		var nm: String = PathFx.ORDER[i]
		var tex := FxIcons.icon(nm, ic_col, 16)
		if tex:
			_add_popup.add_icon_item(tex, ui.t(nm), SHAPE_ID0 + i)
		else:
			_add_popup.add_item(ui.t(nm), SHAPE_ID0 + i)
	# Deformaciones interactivas directas en lienzo (fusionadas en Efectos → Forma)
	var ic_env: Texture2D = ProUIStyle.icon("res://icon/UI/menu/envelope_flag.svg", ic_col, 16) if ResourceLoader.exists("res://icon/UI/menu/envelope_flag.svg") else null
	if ic_env:
		_add_popup.add_icon_item(ic_env, tr("Envolvente interactiva (Malla)"), ENVELOPE_ID)
	else:
		_add_popup.add_item(tr("Envolvente interactiva (Malla)"), ENVELOPE_ID)
	var ic_topo: Texture2D = ProUIStyle.icon("res://icon/UI/menu/topology_mesh.svg", ic_col, 16) if ResourceLoader.exists("res://icon/UI/menu/topology_mesh.svg") else null
	if ic_topo:
		_add_popup.add_icon_item(ic_topo, tr("Deformación por topología (Pins)"), TOPO_ID)
	else:
		_add_popup.add_item(tr("Deformación por topología (Pins)"), TOPO_ID)
	_add_popup.add_separator(ui.t("Appearance"))
	for i in range(EFFECT_ORDER.size()):
		var nm: String = EFFECT_ORDER[i]
		var label: String = ui.t(nm)
		var tex2 := FxIcons.icon(nm, ic_col, 16)
		if tex2:
			_add_popup.add_icon_item(tex2, label, i)
		else:
			_add_popup.add_item(label, i)
	# OBJETOS: la Fusión (antes herramienta suelta en la barra) + Fusión 3D (1 objeto)
	_add_popup.add_separator(ui.t("Objects"))
	var tb := FxIcons.icon("tool_blend", ic_col, 16)
	if tb:
		_add_popup.add_icon_item(tb, ui.t("Blend"), BLEND_ID)
	else:
		_add_popup.add_item(ui.t("Blend"), BLEND_ID)
	var tb3d: Texture2D = ProUIStyle.icon("res://icon/UI/menu/blend_3d.svg", ic_col, 16) if ResourceLoader.exists("res://icon/UI/menu/blend_3d.svg") else tb
	if tb3d:
		_add_popup.add_icon_item(tb3d, tr("Fusión 3D Falso (1 objeto)"), BLEND3D_ID)
	else:
		_add_popup.add_item(tr("Fusión 3D Falso (1 objeto)"), BLEND3D_ID)

func _on_add_pressed() -> void:
	open_add_menu(_add_button)

## Menú «añadir efecto» en 3 COLUMNAS limpias (Deformación | Trazado y Repetición
## | Apariencia y Objetos) bajo `anchor`, sin listas verticales infinitas.
var _col_popup: PopupPanel = null

func open_add_menu(anchor: Control) -> void:
	_refresh_shape_items()
	_ensure_column_popup()
	_rebuild_column_popup()
	var a: Control = anchor if is_instance_valid(anchor) else _add_button
	_col_popup.reset_size()
	var vp := get_viewport().get_visible_rect().size if get_viewport() else Vector2(1920, 1080)
	var psz: Vector2 = _col_popup.get_contents_minimum_size() + Vector2(16, 16)
	var pos := a.global_position + Vector2(0, a.size.y + 4)
	pos.x = clampf(pos.x, 12.0, maxf(12.0, vp.x - psz.x - 12.0))
	pos.y = clampf(pos.y, 12.0, maxf(12.0, vp.y - psz.y - 12.0))
	_col_popup.popup(Rect2i(Vector2i(int(pos.x), int(pos.y)), Vector2i(int(psz.x), int(psz.y))))

func _ensure_column_popup() -> void:
	if is_instance_valid(_col_popup):
		return
	_col_popup = PopupPanel.new()
	_col_popup.name = "EffectsColumnPopup"
	add_child(_col_popup)

const _COL_DEFORM := ["Arc", "Wave", "Bulge", "Twist", "Bend Along", "Perspective", "Pucker Bloat", "Roughen"]
const _COL_PATH := ["Offset Path", "Round Corners", "Zig Zag", "Sketch", "Hatch", "Mirror", "Grid Repeat", "Radial Repeat", "Transform"]

func _rebuild_column_popup() -> void:
	for ch in _col_popup.get_children():
		ch.queue_free()
	var ui = load("res://script_gdscript/ui/panels/effects/fx_ui.gd")
	var tm := get_node_or_null("/root/ThemeManager")
	var S = tm.Slot if tm else null
	var bg: Color = tm.get_color(S.PANEL_SURFACE) if (tm and S) else Color(0.15, 0.15, 0.17)
	var bd: Color = tm.get_color(S.BORDER) if (tm and S) else Color(0.3, 0.3, 0.34)
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = bd
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(10)
	_col_popup.add_theme_stylebox_override("panel", sb)

	var ic = _get_inspector_core()
	var sel: Array = ic.selection() if ic else []
	var shape_ok := not sel.is_empty() and sel.all(func(n) -> bool: return shape_fx_supported(n))
	var any_open := sel.any(func(n) -> bool: return PathFx.is_open_stroke(n))
	var ic_col: Color = ProUIStyle.col("ICON_PRIMARY")
	# por qué está en gris (el mismo motivo que en el menú clásico)
	var no_shape: String = "" if shape_ok else ui.t("Only for shapes, paths, brush strokes, texts and groups")

	var hbox := HBoxContainer.new()
	# columnas separadas por aire, sin líneas (diseño limpio, 2026-12-14)
	hbox.add_theme_constant_override("separation", 22)
	_col_popup.add_child(hbox)

	# Columna 1: Deformación (PathFx deform + Envolvente + Topología)
	var col1 := _make_fx_col(hbox, tr("DEFORMACIÓN"))
	for nm in _COL_DEFORM:
		var idx := PathFx.ORDER.find(nm)
		if idx >= 0:
			var dis := not shape_ok
			_add_col_btn(col1, ui.t(nm), FxIcons.icon(nm, ic_col, 15), SHAPE_ID0 + idx, dis, no_shape)
	var env_on := ContextMenuActions.is_enveloped_selected(self)
	var ic_env: Texture2D = ProUIStyle.icon("res://icon/UI/menu/envelope_flag.svg", ic_col, 15) if ResourceLoader.exists("res://icon/UI/menu/envelope_flag.svg") else null
	_add_col_btn(col1, tr("Quitar envolvente") if env_on else tr("Envolvente (Malla)"), ic_env, ENVELOPE_ID, not shape_ok, tr("Deforma cualquier forma o texto con una malla interactiva en lienzo"))
	var topo_on := ContextMenuActions.is_topo_selected(self)
	var ic_topo: Texture2D = ProUIStyle.icon("res://icon/UI/menu/topology_mesh.svg", ic_col, 15) if ResourceLoader.exists("res://icon/UI/menu/topology_mesh.svg") else null
	_add_col_btn(col1, tr("Quitar topología") if topo_on else tr("Topología (Pins)"), ic_topo, TOPO_ID, not shape_ok, tr("Deformación inteligente con pins, simetría y zonas protegidas"))

	# Columna 2: Trazado y Repetición
	var col2 := _make_fx_col(hbox, tr("TRAZADO Y REPETIR"))
	for nm2 in _COL_PATH:
		var idx2 := PathFx.ORDER.find(nm2)
		if idx2 >= 0:
			var closed_only: bool = nm2 in PathFx.CLOSED_ONLY
			var dis2 := (not shape_ok) or (closed_only and any_open)
			var why2: String = ui.t("Only for closed shapes (it fills the inside)") if dis2 and shape_ok else no_shape
			_add_col_btn(col2, ui.t(nm2), FxIcons.icon(nm2, ic_col, 15), SHAPE_ID0 + idx2, dis2, why2)

	# Columna 3: Apariencia y Objetos (Sombras, 3D, Bisel, Fusiones)
	var col3 := _make_fx_col(hbox, tr("APARIENCIA Y OBJETOS"))
	for i in range(EFFECT_ORDER.size()):
		var nm3: String = EFFECT_ORDER[i]
		_add_col_btn(col3, ui.t(nm3), FxIcons.icon(nm3, ic_col, 15), i, sel.is_empty(), "")
	var gap3 := Control.new()
	gap3.custom_minimum_size = Vector2(0, 8)
	col3.add_child(gap3)
	var why_b := blend_unavailable(sel)
	_add_col_btn(col3, ui.t("Blend"), FxIcons.icon("tool_blend", ic_col, 15), BLEND_ID, why_b != "", ui.t(why_b) if why_b != "" else tr("Crea pasos intermedios entre 2+ objetos"))
	var tb3d: Texture2D = ProUIStyle.icon("res://icon/UI/menu/blend_3d.svg", ic_col, 15) if ResourceLoader.exists("res://icon/UI/menu/blend_3d.svg") else FxIcons.icon("tool_blend", ic_col, 15)
	_add_col_btn(col3, tr("Fusión 3D (1 objeto)"), tb3d, BLEND3D_ID, not ContextMenuActions.can_make_blend_3d(self), tr("Extrusión / interpolación 3D falsa sin capas intermedias"))
	var gap4 := Control.new()
	gap4.custom_minimum_size = Vector2(0, 8)
	col3.add_child(gap4)
	var tfl: Texture2D = ProUIStyle.icon("res://icon/UI/filter-list.svg", ic_col, 15)
	_add_col_btn(col3, tr("Filtros…"), tfl, FILTERS_ID, sel.is_empty(), tr("Cristal, grano, duotono, neón, pixelado… (se apilan sobre el objeto)"))

func _make_fx_col(parent: Control, title: String) -> VBoxContainer:
	var vb := VBoxContainer.new()
	vb.custom_minimum_size = Vector2(158, 0)
	vb.add_theme_constant_override("separation", 2)
	parent.add_child(vb)
	var lbl := Label.new()
	lbl.text = title
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.add_theme_color_override("font_color", ProUIStyle.col("TEXT_SECONDARY"))
	vb.add_child(lbl)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 4)
	vb.add_child(gap)
	return vb

func _add_col_btn(parent: Control, text: String, icon_tex: Texture2D, action_id: int, disabled: bool, tip: String) -> void:
	var b := Button.new()
	b.text = text
	b.icon = icon_tex
	b.disabled = disabled
	b.set_meta("fx_id", action_id)
	if tip != "":
		b.tooltip_text = tip
	b.flat = true
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(156, 24)
	b.add_theme_font_size_override("font_size", 11)
	b.add_theme_color_override("font_color", ProUIStyle.col("PANEL_TEXT"))
	b.add_theme_color_override("font_disabled_color", ProUIStyle.col("TEXT_DISABLED"))
	b.add_theme_stylebox_override("hover", ProUIStyle.flat(ProUIStyle.col("BUTTON_HOVER"), 4, Color(0, 0, 0, 0), 6, 2))
	b.add_theme_stylebox_override("normal", ProUIStyle.flat(Color(0, 0, 0, 0), 4, Color(0, 0, 0, 0), 6, 2))
	b.pressed.connect(func() -> void:
		if is_instance_valid(_col_popup):
			_col_popup.hide()
		_on_popup_id_pressed(action_id))
	parent.add_child(b)

## Acoplado con un «+» en la cabecera: sin el botón grande «+ Añadir efecto».
var header_add := false

## Etiquetas cortas de las tarjetas en el inspector Modern (como Figma).
const SHORT_LABELS := {"Offset X": "X", "Offset Y": "Y", "Blur": "Desenfoque", "Spread": "Extensión",
	"Radius": "Radio", "Width": "Ancho", "Opacity": "Opacidad", "Angle": "Ángulo", "Depth": "Prof."}

## Tarjeta COMPACTA (inspector Modern, estilo Figma): etiquetas cortas y los
## valores numéricos emparejados de dos en dos en la misma fila (X · Y,
## Desenfoque · Extensión). En Smart / Pro las tarjetas no cambian.
func _compact_card(card: Node) -> void:
	if not is_instance_valid(card) or card.has_meta("_compact"):
		return
	var vb := card.get_node_or_null("MarginContainer/VBoxContainer") as VBoxContainer
	if vb == null:
		return
	card.set_meta("_compact", true)
	var nums: Array = []
	for row in vb.get_children():
		if not (row is HBoxContainer) or String(row.name) == "Header" or row.get_child_count() < 2:
			continue
		var lab := row.get_child(0) as Label
		if lab == null:
			continue
		var key := String(lab.text)
		for k in SHORT_LABELS:
			if key == k or key == tr(k):
				lab.tooltip_text = tr(k)
				key = k
				lab.text = tr(String(SHORT_LABELS[k]))
				break
		if lab.tooltip_text == "":
			lab.tooltip_text = key
		lab.mouse_filter = Control.MOUSE_FILTER_PASS
		lab.custom_minimum_size.x = 0
		lab.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		lab.clip_text = false
		var last := row.get_child(row.get_child_count() - 1)
		if last is ColorPickerButton or last is CheckBox or last is CheckButton or last is OptionButton:
			continue
		nums.append(row)
	# emparejar filas numéricas consecutivas en una fila de dos
	var i := 0
	while i + 1 < nums.size():
		var a: HBoxContainer = nums[i]
		var b: HBoxContainer = nums[i + 1]
		var pair := HBoxContainer.new()
		pair.name = "Pair_%s_%s" % [a.name, b.name]
		pair.add_theme_constant_override("separation", 10)
		vb.add_child(pair)
		vb.move_child(pair, a.get_index())
		for r in [a, b]:
			vb.remove_child(r)
			# celda: etiqueta pequeña ENCIMA del campo (como Figma)
			var cell := VBoxContainer.new()
			cell.name = String(r.name)
			cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			cell.add_theme_constant_override("separation", 2)
			pair.add_child(cell)
			var kids: Array = r.get_children()
			for c in kids:
				r.remove_child(c)
				if c is Label:
					(c as Label).add_theme_font_size_override("font_size", 10)
				elif c is Control:
					(c as Control).custom_minimum_size.x = minf((c as Control).custom_minimum_size.x, 64.0)
					(c as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL
				cell.add_child(c)
			r.queue_free()
		i += 2
	var mc := card.get_node_or_null("MarginContainer") as MarginContainer
	if mc:
		for side in ["margin_left", "margin_right"]:
			mc.add_theme_constant_override(side, 6)

## En un TEXTO, Zigzag, Aspereza, Desplazar y Redondear empiezan a escala de
## la letra (los valores de las figuras —8–20 px— destrozan trazos de letra de
## ese mismo grosor y salen contornos de miles de puntos).
static func fit_to_text(fx: Dictionary, n: Node) -> void:
	if not (is_instance_valid(n) and n.has_meta("shape_type") and String(n.get_meta("shape_type")).begins_with("text")):
		return
	var t := String(fx.get("type", ""))
	var fs := float(n.get_meta("font_size", 24))
	match t:
		"Zig Zag", "Roughen":
			fx["size"] = snappedf(maxf(fs * 0.035, 0.5), 0.5)
			if t == "Zig Zag":
				fx["ridges"] = 1
			else:
				fx["detail"] = snappedf(100.0 / maxf(fs * 0.08, 1.0), 1.0)
		"Offset Path":
			fx["distance"] = snappedf(maxf(fs * 0.04, 0.5), 0.5)
		"Round Corners":
			fx["radius"] = snappedf(maxf(fs * 0.06, 0.5), 0.5)
		"Sketch":
			fx["jitter"] = snappedf(maxf(fs * 0.025, 0.5), 0.5)
			fx["detail"] = snappedf(100.0 / maxf(fs * 0.1, 1.0), 1.0)
		"Hatch":
			fx["spacing"] = snappedf(maxf(fs * 0.07, 1.0), 0.5)
			fx["thickness"] = snappedf(maxf(fs * 0.025, 0.2), 0.1)

## Motivo por el que no se puede crear una Fusión ("" si se puede).
static func blend_unavailable(sel: Array) -> String:
	var objs := sel.filter(func(n) -> bool: return n is Node2D and is_instance_valid(n))
	if objs.size() < 2:
		return "Select 2 or more objects to blend them"
	var parent: Node = (objs[0] as Node).get_parent()
	if objs.any(func(n) -> bool: return (n as Node).get_parent() != parent):
		return "The objects must be on the same layer"
	return ""

## Fusión de la selección (en el orden en que se seleccionó), y se selecciona
## el resultado: su panel (pasos, invertir, expandir, soltar) se abre solo.
func _make_blend() -> void:
	var ic = _get_inspector_core()
	var sel: Array = ic.selection() if ic else []
	if blend_unavailable(sel) != "":
		return
	var pm := get_node_or_null("/root/PluginManager")
	if pm == null or pm.api == null:
		return
	var objs := sel.filter(func(n) -> bool: return n is Node2D and is_instance_valid(n))
	var g = pm.api.make_blend_chain(objs)
	if g:
		pm.api.select([g])

## ¿Admite efectos de FORMA? Figuras, trazados, trazos de pincel, textos y
## grupos (el grupo los aplica a todo su contenido); no imágenes sueltas.
static func shape_fx_supported(n: Node) -> bool:
	if not is_instance_valid(n):
		return false
	if n is Line2D or PathFx.is_group(n):
		return true
	if n.has_meta("shape_type") and String(n.get_meta("shape_type")).begins_with("text"):
		return true
	return n.has_method("has_shape_fx")

## Los efectos de Forma, en gris (con el motivo) si la selección no los admite.
func _refresh_shape_items() -> void:
	var ic = _get_inspector_core()
	var sel: Array = ic.selection() if ic else []
	var ok := not sel.is_empty() and sel.all(func(n) -> bool: return shape_fx_supported(n))
	var ui = load("res://script_gdscript/ui/panels/effects/fx_ui.gd")
	var bi := _add_popup.get_item_index(BLEND_ID)
	if bi >= 0:
		var why_b := blend_unavailable(sel)
		_add_popup.set_item_disabled(bi, why_b != "")
		_add_popup.set_item_tooltip(bi, ui.t(why_b) if why_b != "" else ui.t("Creates the intermediate steps between the selected objects"))
	var ei := _add_popup.get_item_index(ENVELOPE_ID)
	if ei >= 0:
		_add_popup.set_item_disabled(ei, not ok)
		var env_on := ContextMenuActions.is_enveloped_selected(self)
		_add_popup.set_item_text(ei, tr("Quitar envolvente interactiva") if env_on else tr("Envolvente interactiva (Malla)"))
	var ti := _add_popup.get_item_index(TOPO_ID)
	if ti >= 0:
		_add_popup.set_item_disabled(ti, not ok)
		var topo_on := ContextMenuActions.is_topo_selected(self)
		_add_popup.set_item_text(ti, tr("Quitar deformación por topología") if topo_on else tr("Deformación por topología (Pins)"))
	var b3i := _add_popup.get_item_index(BLEND3D_ID)
	if b3i >= 0:
		_add_popup.set_item_disabled(b3i, not ContextMenuActions.can_make_blend_3d(self))
	var any_open := sel.any(func(n) -> bool: return PathFx.is_open_stroke(n))
	for i in range(PathFx.ORDER.size()):
		var idx := _add_popup.get_item_index(SHAPE_ID0 + i)
		if idx < 0:
			continue
		var closed_only: bool = PathFx.ORDER[i] in PathFx.CLOSED_ONLY
		var en := ok and not (closed_only and any_open)
		_add_popup.set_item_disabled(idx, not en)
		var why := ""
		if not ok:
			why = ui.t("Only for shapes, paths, brush strokes, texts and groups")
		elif not en:
			why = ui.t("Only for closed shapes (it fills the inside)")
		_add_popup.set_item_tooltip(idx, why)

func _on_popup_id_pressed(id: int) -> void:
	if id == BLEND_ID:
		_make_blend()
		return
	if id == ENVELOPE_ID:
		ContextMenuActions.execute("envelope_clear" if ContextMenuActions.is_enveloped_selected(self) else "envelope_flag", self)
		return
	if id == TOPO_ID:
		ContextMenuActions.execute("topology_clear" if ContextMenuActions.is_topo_selected(self) else "topology_mesh", self)
		return
	if id == BLEND3D_ID:
		ContextMenuActions.execute("make_blend_3d", self)
		return
	if id == FILTERS_ID:
		var icons := get_tree().get_first_node_in_group(&"vectopen_fx_action_icons")
		if icons and icons.has_method("open"):
			icons.open("filters")
		return
	if id >= SHAPE_ID0 and id - SHAPE_ID0 < PathFx.ORDER.size():
		_add_new_effect(PathFx.ORDER[id - SHAPE_ID0])
		return
	if id < 0 or id >= EFFECT_ORDER.size():
		return
	var effect_name: String = EFFECT_ORDER[id]
	_add_new_effect(effect_name)

## Efecto nuevo con sus valores por defecto (también lo usa VectopenAPI).
static func default_effect(effect_name: String) -> Dictionary:
	var new_fx := {
		"type": effect_name,
		"enabled": true,
	}
	match effect_name:
		"Drop Shadow":
			new_fx["offset_x"] = 4.0
			new_fx["offset_y"] = 4.0
			new_fx["blur"] = 6.0
			new_fx["spread"] = 0.0
			new_fx["color"] = Color(0.0, 0.0, 0.0, 0.4)
		"Inner Shadow":
			new_fx["offset_x"] = 2.0
			new_fx["offset_y"] = 2.0
			new_fx["blur"] = 4.0
			new_fx["spread"] = 0.0
			new_fx["color"] = Color(0.0, 0.0, 0.0, 0.5)
		"Outline":
			new_fx["width"] = 2.0
			new_fx["color"] = Color(0.0, 0.0, 0.0, 1.0)
		"Blur":
			new_fx["radius"] = 5.0
			new_fx["preserve_alpha"] = false
		"Color Overlay":
			new_fx["color"] = Color(1.0, 0.0, 0.0, 1.0)
			new_fx["opacity"] = 1.0
		"Gradient Overlay":
			new_fx["opacity"] = 1.0
			new_fx["angle"] = 0.0
			new_fx["colors"] = [Color(0.95, 0.3, 0.2), Color(0.25, 0.3, 0.95)]
			new_fx["offsets"] = [0.0, 1.0]
		"Inner Glow":
			# Lo que el panel edita y el dibujo lee (antes "intensity", que
			# ningún control tenía).
			# Valores como Photoshop (amarillo pálido, 5 px, 75 %): ilumina los
			# bordes por dentro sin tapar el relleno. Con blanco, 8 px y 100 %
			# las letras finas quedaban blancas y huecas (2026-12-14).
			new_fx["color"] = Color(1.0, 1.0, 0.75)
			new_fx["radius"] = 5.0
			new_fx["opacity"] = 0.75
		"3D", "Bevel Emboss", "Extrusion":
			new_fx.merge(FxLight.defaults(FxLight.canonical(effect_name)), true)
		_:
			if PathFx.is_shape_fx(effect_name):
				new_fx.merge(PathFx.defaults(effect_name), true)
	return new_fx

func _add_new_effect(effect_name: String) -> void:
	var new_fx := default_effect(effect_name)
	var ic0 = _get_inspector_core()
	var sel0: Array = ic0.selection() if ic0 else []
	if not sel0.is_empty():
		fit_to_text(new_fx, sel0[0])
	var list := _collect_effects_from_ui()
	if PathFx.is_shape_fx(effect_name):
		# los de forma, juntos arriba (se aplican antes que la apariencia)
		var at := 0
		for i in list.size():
			if list[i] is Dictionary and PathFx.is_shape_fx(String(list[i].get("type", ""))):
				at = i + 1
		list.insert(at, new_fx)
	else:
		list.append(new_fx)
	_apply_effects_to_selection(list)

func _on_inspector_changed(_props: Dictionary = {}) -> void:
	if _is_syncing or not _live_before.is_empty():
		return   # durante un gesto el panel ya muestra lo que se edita
	_sync_from_inspector()

func _sync_from_inspector() -> void:
	if not is_inside_tree():
		return
	var ic = _get_inspector_core()
	var sel: Array = ic.selection() if ic else []
	if sel.is_empty():
		_add_button.disabled = true
		_add_button.visible = false
		if _empty_label:
			_empty_label.visible = true
		_clear_effects_list()
		return

	_add_button.disabled = false
	_add_button.visible = not header_add
	if _empty_label:
		_empty_label.visible = false

	var first_shape = sel[0]
	var current_fx: Array = []
	if "effects" in first_shape and first_shape.effects is Array:
		current_fx = first_shape.effects
	elif first_shape.has_meta("effects") and first_shape.get_meta("effects") is Array:
		current_fx = first_shape.get_meta("effects")

	# "3D" antiguo → Extrusión + Bisel y relieve (se guarda así al editar)
	_rebuild_or_update_ui(FxLight.migrate_list(current_fx))

func _clear_effects_list() -> void:
	for c in _effects_list.get_children():
		c.queue_free()

func _canonical_type(fx_name: String) -> String:
	var norm := fx_name.to_lower().replace(" ", "_")
	match norm:
		"drop_shadow": return "Drop Shadow"
		"inner_shadow": return "Inner Shadow"
		"outline": return "Outline"
		"blur": return "Blur"
		"color_overlay": return "Color Overlay"
		"gradient_overlay": return "Gradient Overlay"
		"inner_glow": return "Inner Glow"
		"3d", "threed": return "3D"
		"bevel_emboss", "bevel", "bevel_and_emboss": return "Bevel Emboss"
		"extrusion", "extrude": return "Extrusion"
		_: return fx_name   # (antes devolvía `name`: el nombre del NODO del panel)

func _rebuild_or_update_ui(fx_list: Array) -> void:
	_is_syncing = true
	var children := _effects_list.get_children()

	var needs_rebuild := false
	if children.size() != fx_list.size():
		needs_rebuild = true
	else:
		for i in range(fx_list.size()):
			var fx = fx_list[i]
			var child = children[i]
			var type_name: String = _canonical_type(fx.get("type", "")) if (fx is Dictionary) else ""
			if not (child is EffectFxBase) or child.effect_name != type_name:
				needs_rebuild = true
				break

	var core = _get_inspector_core()
	var open_target: bool = core != null and (core.selection() as Array).any(func(n) -> bool: return PathFx.has_open_strokes(n))
	if needs_rebuild:
		_clear_effects_list()
		for fx in fx_list:
			if not (fx is Dictionary):
				continue
			var type_name: String = _canonical_type(fx.get("type", ""))
			var instance: EffectFxBase = null
			if type_name in CODE_CARDS or PathFx.is_shape_fx(type_name):
				instance = CODE_CARD.new(type_name)
			elif EFFECT_SCENES.has(type_name):
				instance = EFFECT_SCENES[type_name].instantiate()
			else:
				continue
			instance.remove_requested.connect(_on_effect_removed)
			if instance.has_signal("move_up_requested"):
				instance.move_up_requested.connect(_on_effect_move_up)
			if instance.has_signal("move_down_requested"):
				instance.move_down_requested.connect(_on_effect_move_down)
			if instance.has_signal("param_changed"):
				instance.param_changed.connect(_on_fx_param_changed)
			if instance.has_signal("expand_requested"):
				instance.expand_requested.connect(_on_expand_requested)
			_effects_list.add_child(instance)
			instance.set_params(fx)
			if instance.has_method("set_open_target"):
				instance.set_open_target(open_target)
			_dress_icon(instance, type_name)
			if header_add:
				_compact_card.call_deferred(instance)
	else:
		for i in range(fx_list.size()):
			var child = children[i]
			if child is EffectFxBase:
				child.set_params(fx_list[i])
				if child.has_method("set_open_target"):
					child.set_open_target(open_target)

	_is_syncing = false

func _on_effect_move_up(fx_node: EffectFxBase) -> void:
	var idx = fx_node.get_index()
	if idx > 0:
		_effects_list.move_child(fx_node, idx - 1)
		var updated := _collect_effects_from_ui()
		_apply_effects_to_selection(updated)

func _on_effect_move_down(fx_node: EffectFxBase) -> void:
	var idx = fx_node.get_index()
	if idx < _effects_list.get_child_count() - 1:
		_effects_list.move_child(fx_node, idx + 1)
		var updated := _collect_effects_from_ui()
		_apply_effects_to_selection(updated)

func _on_fx_param_changed(_fx_node: Node, _prop: String, _val: Variant) -> void:
	if _is_syncing:
		return
	_apply_live(_collect_effects_from_ui())

func _apply_live(effects_array: Array) -> void:
	var ic = _get_inspector_core()
	if ic == null or not ic.has_method("_write"):
		_apply_effects_to_selection(effects_array)
		return
	if _live_before.is_empty():
		for s in ic.selection():
			var b = ic._read(s, "effects")
			if b != null:
				_live_before[s] = b
	for s in _live_before:
		if is_instance_valid(s):
			ic._write(s, "effects", effects_array.duplicate(true))
	if ic.has_method("post_write_live"):
		# Un efecto no cambia ninguna otra propiedad: sin re-sincronizar todo el
		# inspector en cada fotograma (Modern / Pro: +8 ms por paso) y sin
		# borrador del texto (no toca su contorno).
		ic.post_write_live(false, false)
	_commit_timer.start(0.45)

func _commit_live() -> void:
	if _live_before.is_empty():
		return
	var before := _live_before
	_live_before = {}
	var ic = _get_inspector_core()
	if ic and ic.has_method("commit_live"):
		ic.commit_live("effects", before)

func _on_effect_removed(fx_node: EffectFxBase) -> void:
	fx_node.queue_free()
	call_deferred("_after_effect_removed")

func _after_effect_removed() -> void:
	var updated := _collect_effects_from_ui()
	_apply_effects_to_selection(updated)

func _collect_effects_from_ui() -> Array:
	var result: Array = []
	for c in _effects_list.get_children():
		if c.is_queued_for_deletion():
			continue
		if c is EffectFxBase and c.has_method("get_params"):
			result.append(c.get_params())
	return result

func _apply_effects_to_selection(effects_array: Array) -> void:
	# Añadir / quitar / reordenar: primero cerrar el gesto en vivo pendiente.
	if not _live_before.is_empty():
		_commit_timer.stop()
		_commit_live()
	var ic = _get_inspector_core()
	if ic and ic.has_method("apply"):
		ic.apply("effects", effects_array)
	else:
		var sel = ic.selection() if ic else []
		for s in sel:
			if "effects" in s:
				s.effects = effects_array.duplicate(true)
			if s.has_method("queue_redraw"):
				s.queue_redraw()

## Icono propio del efecto junto a su nombre, en la cabecera de la tarjeta.
func _dress_icon(card: Node, type_name: String) -> void:
	var en := card.get_node_or_null("%Enabled") as Button
	if en == null:
		en = card.find_child("Enabled", true, false) as Button
	if en == null:
		return
	var tex := FxIcons.icon(type_name, ProUIStyle.col("ICON_PRIMARY"), 16)
	if tex:
		en.icon = tex
		en.expand_icon = false
	if PathFx.is_shape_fx(type_name):
		var ui = load("res://script_gdscript/ui/panels/effects/fx_ui.gd")
		en.text = ui.t(type_name)
	en.tooltip_text = en.text

## «Expandir»: los efectos de FORMA de la selección pasan a ser su trazado
## normal (como «Expandir apariencia» de Illustrator). Un paso de deshacer.
func _on_expand_requested(_card: Node) -> void:
	if not _live_before.is_empty():
		_commit_timer.stop()
		_commit_live()
	var pm := get_node_or_null("/root/PluginManager")
	var api = pm.api if pm else null
	var ic = _get_inspector_core()
	if api == null or ic == null:
		return
	var out: Array = []
	for s in ic.selection():
		var n = api.expand_shape_fx(s)
		if n:
			out.append(n)
	if not out.is_empty():
		api.select(out)

## EMBEBIDO en el inspector lateral (Modern / Pro): la lista no puede tener su
## propio desplazamiento (dentro del inspector, que ya se desplaza, quedaba con
## alto 0 y las tarjetas de efectos NO se veían). Así toma el alto de su
## contenido; en la ventana flotante (Smart) sigue con desplazamiento.
func _fit_when_embedded() -> void:
	var n: Node = self
	while n:
		if n is Control and String(n.name) == "panel__effects":
			return
		n = n.get_parent()
	var sc := _effects_list.get_parent() as ScrollContainer
	if sc:
		sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
