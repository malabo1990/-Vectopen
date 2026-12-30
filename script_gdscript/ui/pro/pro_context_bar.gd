# =============================================================================
# VECTOPEN — PROFESSIONAL CONTEXT TOOLBAR (Estilo Affinity Designer)
# RUTA: res://script_gdscript/ui/pro/pro_context_bar.gd
# Segunda franja superior (solo modo Pro) que cambia dinámicamente según la
# herramienta activa: Pluma/Nodos (convertir, borrar, dividir, unir, cerrar),
# Selección/Formas (muestras Relleno/Trazo, grosor, opacidad, convertir a
# curvas), Texto y Pincel.
# =============================================================================
class_name ProContextBar
extends PanelContainer

const BAR_HEIGHT := 30.0

static func bar_height() -> float:
	return maxf(BAR_HEIGHT, float(ProUIStyle.icon_size()) + 14.0)

var _row: HBoxContainer
var _active_tool: String = "select"
var _lbl_tool: Label
var _compact_labels: Array[Label] = []
var _swatch_fill: ColorRect
var _swatch_stroke: ColorRect
var _spin_stroke: NumericField
var _spin_opacity: NumericField
var _spin_font: NumericField
var _sync_guard: bool = false

const TOOL_LABELS := {
	"select": "Selección",
	"move": "Mover",
	"nodeselection": "Nodo",
	"node": "Nodo",
	"pen": "Pluma",
	"bezier": "Pluma / Bézier",
	"pencil": "Lápiz",
	"brush": "Pincel",
	"freehand": "Mano alzada",
	"rectangle": "Rectángulo",
	"ellipse": "Elipse",
	"polygon": "Polígono",
	"star": "Estrella",
	"text": "Texto",
	"knife": "Cuchillo",
	"scissors": "Tijeras",
	"trim": "Recortar",
	"smartfill": "Relleno inteligente",
	"eraser": "Borrador",
	"gradient": "Degradado",
	"eyedropper": "Cuentagotas",
}

func _ready() -> void:
	name = "ProContextBar"
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	_apply_bar_height()
	set_anchors_preset(Control.PRESET_TOP_WIDE)
	_build()
	resized.connect(_update_responsive)
	get_viewport().size_changed.connect(_update_responsive)

	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_signal("theme_changed"):
		tm.theme_changed.connect(func(_m): _build())
	var sc := get_tree().root.get_node_or_null("UIScaleService") if get_tree() else null
	if sc and sc.has_signal("changed"):
		sc.changed.connect(func(_s: float) -> void: _update_responsive.call_deferred())
	if sc and sc.has_signal("icon_scale_changed"):
		sc.icon_scale_changed.connect(func(_s: float) -> void:
			_apply_bar_height()
			_build())
	var ge := get_node_or_null("/root/GlobalEvents")
	if ge:
		if ge.has_signal("data_tool_changed"):
			ge.data_tool_changed.connect(_on_tool_changed)
		if ge.has_signal("tool_changed"):
			ge.tool_changed.connect(_on_tool_changed)
	var ic := get_node_or_null("/root/InspectorCore")
	if ic:
		if ic.has_signal("changed"):
			ic.changed.connect(_on_inspector_changed)
		if ic.has_signal("selection_size_changed"):
			ic.selection_size_changed.connect(func(_n: int) -> void: _sync_buttons_enabled())
	var cc := get_node_or_null("/root/ColorCore")
	if cc and cc.has_signal("changed"):
		cc.changed.connect(_on_color_core_changed)

func _on_tool_changed(tool_name: String) -> void:
	var norm := tool_name.strip_edges().to_lower()
	if norm == "" or norm == _active_tool:
		return
	_active_tool = norm
	_build()

func _apply_bar_height() -> void:
	custom_minimum_size = Vector2(0, bar_height())

func _bar_style() -> StyleBoxFlat:
	var sb := ProUIStyle.flat(ProUIStyle.col("TOOLBAR_BG"), 0, Color(0, 0, 0, 0), 8, 2)
	sb.border_color = ProUIStyle.col("BORDER")
	sb.border_width_bottom = 1
	return sb

func _build() -> void:
	_apply_bar_height()
	add_theme_stylebox_override("panel", _bar_style())
	if is_instance_valid(_row):
		_row.visible = false
		_row.queue_free()
	_compact_labels.clear()
	_swatch_fill = null
	_swatch_stroke = null
	_spin_stroke = null
	_spin_opacity = null
	_spin_font = null

	_row = HBoxContainer.new()
	_row.add_theme_constant_override("separation", 6)
	_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	add_child(_row)

	# Etiqueta de herramienta activa (como Affinity Context Toolbar)
	var badge := PanelContainer.new()
	badge.add_theme_stylebox_override("panel", ProUIStyle.flat(ProUIStyle.col("SURFACE_RAISED"), 4, ProUIStyle.col("BORDER"), 7, 2))
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_lbl_tool = ProUIStyle.label(tr(TOOL_LABELS.get(_active_tool, _active_tool.capitalize())), false, ProUIStyle.FONT_SIZE)
	_lbl_tool.name = "CtxToolLabel"
	badge.add_child(_lbl_tool)
	_row.add_child(badge)
	_row.add_child(ProUIStyle.vsep())

	if _is_node_or_pen():
		_build_node_pen_controls()
	elif _active_tool == "text":
		_build_text_controls()
	else:
		_build_object_controls()

	# Espaciador al final para que los campos numéricos queden compactos a la izquierda
	var tail := Control.new()
	tail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_row.add_child(tail)

	_sync_from_inspector()
	_update_responsive.call_deferred()

func _aux_label(text: String) -> Label:
	var l := ProUIStyle.label(text, true, ProUIStyle.FONT_SIZE_SMALL)
	_compact_labels.append(l)
	return l

func _update_responsive() -> void:
	if not is_instance_valid(_row) or not is_inside_tree():
		return
	var avail := get_viewport_rect().size.x - 16.0
	if avail <= 60.0:
		return
	_row.add_theme_constant_override("separation", 6)
	for l in _compact_labels:
		if is_instance_valid(l):
			l.visible = true
	if _row.get_combined_minimum_size().x > avail:
		_row.add_theme_constant_override("separation", 3)
		for l in _compact_labels:
			if is_instance_valid(l):
				l.visible = false

func _is_node_or_pen() -> bool:
	return _active_tool in ["pen", "bezier", "nodeselection", "node", "knife", "scissors", "trim"]

# ── Controles contextuales: Pluma / Nodos (estilo Affinity / Illustrator) ───
func _build_node_pen_controls() -> void:
	var ic_px := ProUIStyle.icon_size()
	var bsz := Vector2(ic_px + 10, 22)

	_row.add_child(_aux_label(tr("Convertir:")))
	for spec in [
		["Cúspide", "sharp", "Tiradores independientes en ángulo"],
		["Suave", "smooth", "Tangente continua suave"],
		["Simétrico", "symmetric", "Tiradores simétricos"],
		["Recto", "retract", "Quitar tiradores (vértice recto)"],
	]:
		var b := _chip_btn(tr(String(spec[0])), String(spec[2]))
		var mode := String(spec[1])
		b.name = "CtxNode_" + mode
		b.pressed.connect(func() -> void: _apply_node_mode(mode))
		_row.add_child(b)

	_row.add_child(ProUIStyle.vsep())
	_row.add_child(_aux_label(tr("Acción:")))
	const IC := "res://icon/UI/nodes/"
	for spec in [
		[IC + "node_delete.svg", "Eliminar nodo seleccionado (Supr)", "delete"],
		[IC + "node_split.svg", "Dividir trazado en nodo (Mayús+B)", "split"],
		[IC + "node_join.svg", "Unir extremos / nodos (Mayús+J)", "join"],
		[IC + "node_close.svg", "Cerrar / abrir trazado", "close"],
		[IC + "node_simplify.svg", "Simplificar trazado", "simplify"],
	]:
		var b := ProUIStyle.action_button("", String(spec[0]), tr(String(spec[1])))
		b.set_meta("pro_icon_size", ic_px)
		b.custom_minimum_size = bsz
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		ProUIStyle.style_toggle(b, false)
		var act := String(spec[2])
		b.name = "CtxNodeAct_" + act
		b.pressed.connect(func() -> void: _exec_node_action(act))
		_row.add_child(b)

	_row.add_child(ProUIStyle.vsep())
	_add_stroke_width_field()

# ── Controles contextuales: Texto ───────────────────────────────────────────
func _build_text_controls() -> void:
	_add_swatches()
	_row.add_child(ProUIStyle.vsep())
	_row.add_child(ProUIStyle.label(tr("Tamaño:"), true, ProUIStyle.FONT_SIZE_SMALL))
	_spin_font = NumericField.new("", " pt", 4.0, 400.0, 1.0)
	_spin_font.name = "CtxFontSize"
	_spin_font.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_spin_font.custom_minimum_size = Vector2(72, 22)
	_spin_font.value = 24.0
	_spin_font.value_changed.connect(func(v: float) -> void:
		if _sync_guard:
			return
		var ic := get_node_or_null("/root/InspectorCore")
		if ic and ic.has_method("apply"):
			ic.apply("font_size", v))
	_row.add_child(_spin_font)
	_row.add_child(ProUIStyle.vsep())
	_add_opacity_field()

# ── Controles contextuales: Selección / Formas / Pincel ─────────────────────
func _build_object_controls() -> void:
	_add_swatches()
	_row.add_child(ProUIStyle.vsep())
	_add_stroke_width_field()
	_row.add_child(ProUIStyle.vsep())
	_add_opacity_field()
	_row.add_child(ProUIStyle.vsep())

	var btn_curves := _chip_btn(tr("Convertir a curvas"), tr("Convertir la selección a trazado Bézier editable"))
	btn_curves.name = "CtxConvertCurves"
	btn_curves.pressed.connect(func() -> void:
		if ContextMenuActions.can_to_bezier(self):
			ContextMenuActions.execute("to_bezier", self)
		elif ContextMenuActions.selected_kind(self) == "text":
			ContextMenuActions.execute("text_to_curves", self)
		else:
			ContextMenuActions.execute("boolean_flatten", self))
	_row.add_child(btn_curves)

	var btn_group := _chip_btn(tr("Agrupar"), tr("Agrupar selección (Ctrl+G)"))
	btn_group.name = "CtxGroup"
	btn_group.pressed.connect(func() -> void: ContextMenuActions.execute("group", self))
	_row.add_child(btn_group)

	var btn_ungroup := _chip_btn(tr("Desagrupar"), tr("Desagrupar selección (Ctrl+Shift+G)"))
	btn_ungroup.name = "CtxUngroup"
	btn_ungroup.pressed.connect(func() -> void: ContextMenuActions.execute("ungroup", self))
	_row.add_child(btn_ungroup)

func _add_swatches() -> void:
	_row.add_child(_aux_label(tr("Relleno")))
	_swatch_fill = _make_swatch_box(Color.WHITE, tr("Color de relleno (pulsa para abrir Color)"), "fill")
	_row.add_child(_swatch_fill.get_parent())

	_row.add_child(_aux_label(tr("Trazo")))
	_swatch_stroke = _make_swatch_box(Color.BLACK, tr("Color de trazo (pulsa para abrir Trazo)"), "stroke")
	_row.add_child(_swatch_stroke.get_parent())

func _make_swatch_box(col: Color, tip: String, target: String) -> ColorRect:
	var btn := Button.new()
	btn.name = "CtxSwatch_" + target
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(20, 20)
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn.tooltip_text = tip
	var norm := ProUIStyle.flat(Color(0, 0, 0, 0), 3, ProUIStyle.col("BORDER_STRONG"), 2, 2)
	var hov := ProUIStyle.flat(Color(0, 0, 0, 0), 3, ProUIStyle.col("ACCENT"), 2, 2)
	btn.add_theme_stylebox_override("normal", norm)
	btn.add_theme_stylebox_override("hover", hov)
	btn.add_theme_stylebox_override("pressed", hov)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var cr := ColorRect.new()
	cr.color = col
	cr.set_anchors_preset(Control.PRESET_FULL_RECT)
	cr.offset_left = 2.0
	cr.offset_top = 2.0
	cr.offset_right = -2.0
	cr.offset_bottom = -2.0
	cr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(cr)
	btn.pressed.connect(func() -> void: _open_color_picker(target, btn))
	return cr

func _open_color_picker(target: String, anchor: Control) -> void:
	var cc := get_node_or_null("/root/ColorCore")
	if cc and cc.has_method("set_target"):
		cc.set_target(target)
	var r := get_tree().root if get_tree() else null
	if r == null:
		return
	for n in r.find_children("*", "", true, false):
		if n.get_script() and String(n.get_script().resource_path).ends_with("pro_studio.gd"):
			if n.has_method("_open_color_popover"):
				n._open_color_popover(target, anchor)
			return

func _add_stroke_width_field() -> void:
	_row.add_child(_aux_label(tr("Trazo:")))
	_spin_stroke = NumericField.new("", " px", 0.0, 200.0, 0.5)
	_spin_stroke.name = "CtxStrokeWidth"
	_spin_stroke.adaptive_step = true
	_spin_stroke.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_spin_stroke.custom_minimum_size = Vector2(74, 22)
	_spin_stroke.value = 1.0
	_spin_stroke.value_changed.connect(func(v: float) -> void:
		if _sync_guard:
			return
		var ic := get_node_or_null("/root/InspectorCore")
		if ic and ic.has_method("apply"):
			ic.apply("stroke_width", v))
	_row.add_child(_spin_stroke)

func _add_opacity_field() -> void:
	_row.add_child(_aux_label(tr("Opacidad:")))
	_spin_opacity = NumericField.new("", " %", 0.0, 100.0, 1.0)
	_spin_opacity.name = "CtxOpacity"
	_spin_opacity.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_spin_opacity.custom_minimum_size = Vector2(68, 22)
	_spin_opacity.value = 100.0
	_spin_opacity.value_changed.connect(func(v: float) -> void:
		if _sync_guard:
			return
		var ic := get_node_or_null("/root/InspectorCore")
		if ic and ic.has_method("apply"):
			ic.apply("opacity", v / 100.0))
	_row.add_child(_spin_opacity)

func _chip_btn(text: String, tip: String) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 22)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE_SMALL)
	ProUIStyle.style_toggle(b, false)
	return b

# ── Sincronización con InspectorCore, ColorCore y acciones de nodo ──────────
func _ic_apply(_props: Dictionary) -> void:
	_sync_from_inspector()

func _on_color_core_changed(fill_c: Color, stroke_c: Color, _target: String) -> void:
	if is_instance_valid(_swatch_fill):
		_swatch_fill.color = fill_c
	if is_instance_valid(_swatch_stroke):
		_swatch_stroke.color = stroke_c

func _prop_val(props: Dictionary, key: String, fallback: Variant) -> Variant:
	if not props.has(key):
		return fallback
	var entry = props[key]
	if entry is Dictionary and entry.has("value"):
		return entry["value"]
	return entry

func _sync_from_inspector() -> void:
	var ic := get_node_or_null("/root/InspectorCore")
	var cc := get_node_or_null("/root/ColorCore")
	_sync_guard = true
	if cc:
		if is_instance_valid(_swatch_fill):
			_swatch_fill.color = cc.fill_color
		if is_instance_valid(_swatch_stroke):
			_swatch_stroke.color = cc.stroke_color
	if ic and ic.has_method("current_props"):
		var props: Dictionary = ic.current_props()
		var fc = _prop_val(props, "fill_color", null)
		if is_instance_valid(_swatch_fill) and fc is Color:
			_swatch_fill.color = fc
		var sc = _prop_val(props, "stroke_color", null)
		if is_instance_valid(_swatch_stroke) and sc is Color:
			_swatch_stroke.color = sc
		var sw = _prop_val(props, "stroke_width", null)
		if is_instance_valid(_spin_stroke) and sw != null:
			_spin_stroke.value = float(sw)
		var op = _prop_val(props, "opacity", null)
		if is_instance_valid(_spin_opacity) and op != null:
			_spin_opacity.value = roundf(float(op) * 100.0)
		var fs = _prop_val(props, "font_size", null)
		if is_instance_valid(_spin_font) and fs != null:
			_spin_font.value = float(fs)
	_sync_guard = false
	_sync_buttons_enabled()

func _sync_buttons_enabled() -> void:
	if not is_instance_valid(_row):
		return
	var ic := get_node_or_null("/root/InspectorCore")
	var count: int = ic.selection().size() if ic and ic.has_method("selection") else 0
	var b_curves := _row.find_child("CtxConvertCurves", true, false) as Button
	if b_curves:
		var ok := count >= 1 and (ContextMenuActions.can_to_bezier(self) or ContextMenuActions.selected_kind(self) in ["text", "path_text"])
		b_curves.disabled = not ok
		b_curves.modulate.a = 1.0 if ok else 0.4
	var b_grp := _row.find_child("CtxGroup", true, false) as Button
	if b_grp:
		b_grp.disabled = count < 2
		b_grp.modulate.a = 1.0 if count >= 2 else 0.4
	var b_ungrp := _row.find_child("CtxUngroup", true, false) as Button
	if b_ungrp:
		b_ungrp.disabled = count < 1
		b_ungrp.modulate.a = 1.0 if count >= 1 else 0.4

func _get_node_tool() -> NodeSelectionTool:
	var canvas = get_tree().get_first_node_in_group("_vectopen_canvas") if get_tree() else null
	if is_instance_valid(canvas) and "current_tool" in canvas:
		if canvas.current_tool is NodeSelectionTool:
			return canvas.current_tool
	return null

func _get_active_path() -> Path2D:
	var nt := _get_node_tool()
	if is_instance_valid(nt) and "selected_path" in nt and is_instance_valid(nt.selected_path):
		return nt.selected_path
	var ic := get_node_or_null("/root/InspectorCore")
	if ic and ic.has_method("selection"):
		for n in ic.selection():
			if n is Path2D:
				return n
	return null

func _apply_node_mode(mode: String) -> void:
	var nt := _get_node_tool()
	if is_instance_valid(nt) and nt.has_method("set_selected_nodes_mode"):
		nt.set_selected_nodes_mode(mode)

func _exec_node_action(act: String) -> void:
	var nt := _get_node_tool()
	var path := _get_active_path()
	match act:
		"delete":
			if is_instance_valid(nt) and nt.has_method("delete_selected_nodes"):
				nt.delete_selected_nodes()
			elif is_instance_valid(path) and is_instance_valid(path.curve) and path.curve.point_count > 0:
				path.curve.remove_point(path.curve.point_count - 1)
				path.queue_redraw()
		"split":
			if is_instance_valid(nt) and nt.has_method("split_curve_at_selected"):
				nt.split_curve_at_selected()
		"join":
			if is_instance_valid(nt) and nt.has_method("join_selected"):
				nt.join_selected("merge")
		"close":
			if is_instance_valid(nt) and nt.has_method("join_or_close_path"):
				nt.join_or_close_path()
			elif is_instance_valid(path) and "closed" in path:
				path.closed = not path.closed
				path.queue_redraw()
		"simplify":
			var pm := get_node_or_null("/root/PluginManager")
			if pm and pm.api and is_instance_valid(path):
				if is_instance_valid(nt):
					nt.selected_nodes.clear()
				pm.api.simplify_path([path], 1.0)

# ── Actualización perezosa (rendimiento al arrastrar) ───────────────────────
# Oculto: no se actualiza (queda pendiente y se pone al día al mostrarse).
# Visible: como mucho una vez por fotograma (un ratón rápido manda varios
# movimientos por fotograma; antes cada uno recalculaba todo el panel).
var _ic_pending := false
var _ic_dirty := false
var _ic_props: Dictionary = {}

func _on_inspector_changed(props: Dictionary = {}) -> void:
	_ic_props = props
	if not is_visible_in_tree():
		_ic_dirty = true
		if not visibility_changed.is_connected(_ic_on_visible):
			visibility_changed.connect(_ic_on_visible)
		return
	if _ic_pending:
		return
	_ic_pending = true
	_ic_flush.call_deferred()

func _ic_flush() -> void:
	_ic_pending = false
	if is_instance_valid(self) and is_inside_tree():
		_ic_dirty = false
		_ic_apply(_ic_props)

func _ic_on_visible() -> void:
	if _ic_dirty and is_visible_in_tree():
		var ic := get_node_or_null("/root/InspectorCore")
		if ic and ic.has_method("current_props"):
			_ic_props = ic.current_props()
		_on_inspector_changed(_ic_props)
