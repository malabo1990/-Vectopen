# =============================================================================
# RUTA: res://script_gdscript/ui/panel_cad.gd
# PANEL «CAD PARAMÉTRICO» (rehecho 2026-12-11).
#   · Cabecera: título, estado del sistema (resuelto / con conflicto) y ↻.
#   · Herramientas agrupadas como en un programa CAD: Posición, Orientación y
#     Medidas (cotas que se arrastran en el lienzo) + «Detectar».
#   · Lista de restricciones activas con nombre legible, interruptor, VALOR
#     editable (número o fórmula) y ×.
#   · Variables y fórmulas; vincular una propiedad a una fórmula.
#   · Todo con Ctrl+Z (antes ninguna acción del panel se podía deshacer).
# No repite lo que ya hacen otros paneles: alinear UNA vez está en Alinear,
# lados/esquinas en Figuras y los tipos de nodo en Bézier; aquí las reglas
# se MANTIENEN al editar.
# =============================================================================
extends PanelContainer

const TPS = preload("res://script_gdscript/ui/components/tool_panel_style.gd")
const Solver = preload("res://script_gdscript/cad/parametric_solver.gd")
const Expr = preload("res://script_gdscript/cad/parametric_expr.gd")
const BezierCAD = preload("res://script_gdscript/cad/bezier_cad.gd")
const HandleUndo = preload("res://script_gdscript/tools/move/handle_undo.gd")
const ParamHandles = preload("res://script_gdscript/tools/move/parametric_handles.gd")

const ICON_DIR := "res://icon/UI/menu/"

## Filas de herramientas: [etiqueta, [[id, nombre, ayuda, icono SVG o texto corto, mínimo de objetos]]].
## Iconos del propio proyecto (mismo trazo que el resto de la app); donde no
## hay icono, un texto corto (cotas e igualar), como en Fusion o FreeCAD.
const UI := "res://icon/UI/"
const ROWS := [
	["Geometría", [
		["horizontal", "Misma altura", "Mantiene los centros a la misma altura", UI + "menu/cad_horizontal.svg", 2],
		["vertical", "Misma columna", "Mantiene los centros en la misma vertical", UI + "menu/cad_vertical.svg", 2],
		["coincident", "Mismo centro", "Los centros coinciden (concéntricos)", UI + "align_grid_center_all.svg", 2],
		["midpoint", "Punto medio", "El tercer objeto queda en el medio de los dos primeros", UI + "distribute_center_h_pro.svg", 3],
		["symmetry", "Simetría", "Espejo respecto a un eje vertical entre los dos", UI + "menu/cad_symmetry.svg", 2],
		["fix", "Fijar", "Fija el objeto: las demás reglas mueven a los otros", UI + "lock.svg", 1],
	]],
	["Orientación", [
		["parallel", "Paralelo", "Mismo giro", UI + "menu/cad_parallel.svg", 2],
		["perpendicular", "Perpendicular", "Giro a 90°", UI + "menu/cad_perpendicular.svg", 2],
		["tangent", "Tangente", "Los bordes se tocan (círculos y curvas)", UI + "menu/cad_tangent.svg", 2],
	]],
	["Bordes", [
		["edge_left", "Borde izquierdo", "Bordes izquierdos siempre alineados", UI + "align_left_pro.svg", 2],
		["edge_right", "Borde derecho", "Bordes derechos siempre alineados", UI + "align_right_pro.svg", 2],
		["edge_top", "Borde superior", "Bordes superiores siempre alineados", UI + "align_top_pro.svg", 2],
		["edge_bottom", "Borde inferior", "Bordes inferiores siempre alineados", UI + "align_bottom_pro.svg", 2],
	]],
	["Distancia", [
		["distance", "Distancia", "Distancia entre centros (cota arrastrable en el lienzo)", UI + "menu/cad_distance.svg", 2],
		["hdistance", "Distancia horizontal", "Separación horizontal entre centros", UI + "menu/dist_h.svg", 2],
		["vdistance", "Distancia vertical", "Separación vertical entre centros", UI + "menu/dist_v.svg", 2],
	]],
	["Igualar", [
		["equal_size", "Tamaño", "Mismo ancho y alto", "Tamaño", 2],
		["equal_width", "Ancho", "Mismo ancho", "Ancho", 2],
		["equal_height", "Alto", "Mismo alto", "Alto", 2],
	]],
	["Cota", [
		["dim_width", "Ancho", "Ancho exacto (arrastrable en el lienzo)", "Ancho", 1],
		["dim_height", "Alto", "Alto exacto (arrastrable en el lienzo)", "Alto", 1],
		["dim_radius", "Radio", "Radio exacto (arrastrable en el lienzo)", "Radio", 1],
		["angle", "Ángulo", "Ángulo fijo entre dos objetos (el actual)", "Ángulo", 2],
	]],
]

## Nombres legibles de cada tipo (lista de restricciones activas).
const TYPE_NAMES := {
	"distance": "Distancia", "hdistance": "Dist. horizontal", "vdistance": "Dist. vertical",
	"horizontal": "Misma altura", "vertical": "Misma columna", "parallel": "Paralelo",
	"perpendicular": "Perpendicular", "angle": "Ángulo", "equal_size": "Igual tamaño",
	"equal_length": "Igual longitud", "symmetry": "Simetría", "tangent": "Tangente",
	"coincident": "Mismo centro", "concentric": "Mismo centro", "fix": "Fijado",
	"midpoint": "Punto medio", "align_edge": "Bordes", "expr_prop": "Fórmula",
}
## Tipos con un valor que se puede escribir en la lista.
const VALUE_TYPES := ["distance", "hdistance", "vdistance", "angle", "expr_prop"]

var _title: Label
var _status: Label
var _info: Label
var _var_name: LineEdit
var _var_expr: LineEdit
var _bind_prop: OptionButton
var _bind_expr: LineEdit
var _var_list: VBoxContainer
var _con_list: VBoxContainer
var _con_empty: Label
var _sections: Array = []
var _tool_btns: Dictionary = {}   # id -> [Button, min_objs]
var _action_btns: Array = []
var _labels: Array = []
var _syncing := false

func _ready() -> void:
	name = "cad"
	custom_minimum_size = Vector2(280, 0)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_build()
	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_method("connect_lazy"):
		tm.connect_lazy(self, _apply_theme)   # oculto: se re-estila al mostrarse
	elif tm and tm.has_signal("theme_changed"):
		tm.theme_changed.connect(func(_m) -> void: _apply_theme())
	var ic := get_node_or_null("/root/InspectorCore")
	if ic and ic.has_signal("changed"):
		ic.changed.connect(func(_p) -> void:
			if is_visible_in_tree():
				sync())
	var hm := get_node_or_null("/root/HistoryManager")
	if hm and hm.has_signal("history_changed"):
		hm.history_changed.connect(func(_a, _b, _c, _d) -> void:
			if is_visible_in_tree():
				sync())
	visibility_changed.connect(func() -> void:
		if visible:
			_apply_theme()
			sync())
	if is_visible_in_tree():   # oculto: se pinta y se pone al día al abrirse
		_apply_theme()
		sync()

# ── construcción (compacta: cabe en pantallas pequeñas) ────────────────────
const BTN_PX := 26

var _title_row: HBoxContainer
var _tools_grid: GridContainer
var _seg_btns: Array = []
var _group_frames: Array = []
var _row_labels: Array = []
var _rules_head: Button
var _rules_box: Control
var _rules_scroll: VBoxContainer
var _body_scroll: ScrollContainer
var _grip: Control
## Altura elegida arrastrando el tirador de abajo (0 = automática).
var _user_h := 0.0
var _vars_head: Button
var _vars_box: VBoxContainer

func _build() -> void:
	var margin := MarginContainer.new()
	for k in ["margin_left", "margin_right"]:
		margin.add_theme_constant_override(k, 6)
	for k2 in ["margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(k2, 5)
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Cuerpo con desplazamiento SOLO si el panel no cabe; abajo, tirador para
	# cambiar la altura (doble clic = automática).
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 0)
	add_child(outer)
	_body_scroll = ScrollContainer.new()
	_body_scroll.name = "Body"
	_body_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_body_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(_body_scroll)
	_body_scroll.add_child(margin)
	_grip = Control.new()
	_grip.name = "HeightGrip"
	_grip.custom_minimum_size = Vector2(0, 10)
	_grip.mouse_default_cursor_shape = Control.CURSOR_VSIZE
	_grip.tooltip_text = tr("Arrastra para cambiar la altura del panel · doble clic: automática")
	_grip.draw.connect(func() -> void:
		var c := _grip.size * 0.5
		var col := ProUIStyle.col("TEXT_SECONDARY")
		col.a = 0.6
		_grip.draw_line(c + Vector2(-14, -1.5), c + Vector2(14, -1.5), col, 1.0, true)
		_grip.draw_line(c + Vector2(-14, 1.5), c + Vector2(14, 1.5), col, 1.0, true))
	_grip.gui_input.connect(_on_grip_input)
	outer.add_child(_grip)
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 4)
	margin.add_child(vb)

	# Cabecera de una línea: CAD · estado · detectar · recalcular
	_title_row = HBoxContainer.new()
	_title_row.add_theme_constant_override("separation", 4)
	_title = Label.new()
	_title.text = tr("CAD")
	_title.tooltip_text = tr("CAD paramétrico: reglas que se mantienen al editar")
	_title.mouse_filter = Control.MOUSE_FILTER_PASS
	_title_row.add_child(_title)
	_status = Label.new()
	_status.name = "Status"
	_status.add_theme_font_size_override("font_size", 10)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.mouse_filter = Control.MOUSE_FILTER_PASS
	_title_row.add_child(_status)
	var b_auto := _icon_button("auto", tr("Detectar reglas: lo que ya casi coincide (alineado, igual, tangente…) pasa a ser regla"), "res://icon/UI/magic-wand.svg")
	b_auto.name = "Tool_auto"
	_title_row.add_child(b_auto)
	_tool_btns["auto"] = [b_auto, 2]
	var b_solve := Button.new()
	b_solve.name = "Solve"
	b_solve.text = "↻"
	b_solve.tooltip_text = tr("Recalcular todas las reglas y fórmulas")
	b_solve.custom_minimum_size = Vector2(BTN_PX, BTN_PX)
	b_solve.focus_mode = Control.FOCUS_NONE
	b_solve.pressed.connect(func() -> void: _apply_constraint("solve"))
	_title_row.add_child(b_solve)
	_action_btns.append(b_solve)
	vb.add_child(_title_row)

	# Herramientas: una fila por familia, con su nombre a la izquierda y un
	# grupo de botones unidos (barra segmentada, como en apps CAD).
	_tools_grid = GridContainer.new()
	_tools_grid.name = "Tools"
	_tools_grid.columns = 2
	_tools_grid.add_theme_constant_override("h_separation", 8)
	_tools_grid.add_theme_constant_override("v_separation", 4)
	vb.add_child(_tools_grid)
	for row in ROWS:
		var rl := Label.new()
		rl.text = tr(String(row[0]))
		rl.custom_minimum_size = Vector2(60, 0)
		rl.add_theme_font_size_override("font_size", 10)
		rl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		rl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		rl.tooltip_text = rl.text   # en idiomas de palabras largas se recorta
		rl.mouse_filter = Control.MOUSE_FILTER_STOP
		_tools_grid.add_child(rl)
		_row_labels.append(rl)
		var frame := PanelContainer.new()
		frame.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		_group_frames.append(frame)
		var seg := HBoxContainer.new()
		seg.add_theme_constant_override("separation", 0)
		frame.add_child(seg)
		_tools_grid.add_child(frame)
		for spec in (row[1] as Array):
			var kind := String(spec[0])
			var tip := "%s\n%s" % [tr(String(spec[1])), tr(String(spec[2]))]
			if int(spec[4]) > 1:
				tip += "\n" + tr("Necesita %d objetos seleccionados") % int(spec[4])
			var vis := String(spec[3])
			var b := _seg_button(kind, tip, vis)
			b.name = "Tool_" + kind
			b.set_meta("label", String(spec[1]))
			seg.add_child(b)
			_tool_btns[kind] = [b, int(spec[4])]

	_info = Label.new()
	_info.name = "Info"
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info.add_theme_font_size_override("font_size", 10)
	vb.add_child(_info)

	# Reglas activas (plegable; con desplazamiento si hay muchas)
	_rules_head = _fold_button(tr("Reglas activas"), true)
	vb.add_child(_rules_head)
	_rules_box = VBoxContainer.new()
	vb.add_child(_rules_box)
	_con_empty = Label.new()
	_con_empty.text = tr("Sin reglas: elige objetos y pulsa una herramienta.")
	_con_empty.add_theme_font_size_override("font_size", 10)
	_con_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rules_box.add_child(_con_empty)
	_rules_scroll = VBoxContainer.new()   # todas las reglas a la vista
	_rules_box.add_child(_rules_scroll)
	_con_list = VBoxContainer.new()
	_con_list.name = "Constraints"
	_con_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_con_list.add_theme_constant_override("separation", 1)
	_rules_scroll.add_child(_con_list)
	_rules_head.toggled.connect(func(on: bool) -> void:
		_rules_box.visible = on
		_rules_head.text = ("▾ " if on else "▸ ") + String(_rules_head.get_meta("base")))

	# Variables y fórmulas (plegado por defecto)
	_vars_head = _fold_button(tr("Fórmulas"), false)
	vb.add_child(_vars_head)
	_vars_box = VBoxContainer.new()
	_vars_box.add_theme_constant_override("separation", 3)
	_vars_box.visible = false
	vb.add_child(_vars_box)
	_vars_head.toggled.connect(func(on: bool) -> void:
		_vars_box.visible = on
		_vars_head.text = ("▾ " if on else "▸ ") + String(_vars_head.get_meta("base")))
	var vrow := HBoxContainer.new()
	vrow.add_theme_constant_override("separation", 3)
	_var_name = LineEdit.new()
	_var_name.placeholder_text = tr("nombre")
	_var_name.custom_minimum_size = Vector2(50, 22)
	_var_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_var_name.size_flags_stretch_ratio = 0.7
	_var_name.add_theme_font_size_override("font_size", 11)
	_var_expr = LineEdit.new()
	_var_expr.placeholder_text = "alto * 1.5"
	_var_expr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_var_expr.custom_minimum_size = Vector2(60, 22)
	_var_expr.add_theme_font_size_override("font_size", 11)
	_var_expr.text_submitted.connect(func(_t: String) -> void: _on_add_variable())
	var b_add := Button.new()
	b_add.text = "+"
	b_add.tooltip_text = tr("Añadir variable o fórmula")
	b_add.custom_minimum_size = Vector2(22, 22)
	b_add.focus_mode = Control.FOCUS_NONE
	b_add.pressed.connect(_on_add_variable)
	_action_btns.append(b_add)
	vrow.add_child(_var_name)
	vrow.add_child(_var_expr)
	vrow.add_child(b_add)
	_vars_box.add_child(vrow)
	_var_list = VBoxContainer.new()
	_var_list.add_theme_constant_override("separation", 1)
	_vars_box.add_child(_var_list)
	var brow := HBoxContainer.new()
	brow.add_theme_constant_override("separation", 3)
	_bind_prop = OptionButton.new()
	_bind_prop.custom_minimum_size = Vector2(80, 22)
	_bind_prop.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bind_prop.focus_mode = Control.FOCUS_NONE
	_bind_prop.tooltip_text = tr("Propiedad del objeto seleccionado que sigue a la fórmula")
	_bind_prop.add_theme_font_size_override("font_size", 10)
	for bp in [["width", "Ancho"], ["height", "Alto"], ["radius", "Radio"], ["x", "Posición X"], ["y", "Posición Y"],
			["rotation", "Rotación °"], ["corner_radius", "Esquinas"], ["sides", "Lados"], ["stroke_width", "Trazo"],
			["fx:Offset Path:distance", "Efecto · desplazar"], ["fx:Round Corners:radius", "Efecto · esquinas"],
			["fx:Arc:bend", "Efecto · arco"], ["mat:metallic", "Material · metal"], ["mat:bevel_strength", "Material · bisel"],
			["blend:steps", "Fusión · pasos"], ["repeat:count", "Repetir · copias"], ["repeat:cols", "Repetir · columnas"],
			["repeat:rows", "Repetir · filas"], ["repeat:gap_x", "Repetir · separación X"], ["repeat:gap_y", "Repetir · separación Y"],
			["repeat:radius", "Repetir · radio"], ["repeat:spacing", "Repetir · distancia"]]:
		_bind_prop.add_item(tr(String(bp[1])))
		_bind_prop.set_item_metadata(_bind_prop.item_count - 1, String(bp[0]))
	_bind_expr = LineEdit.new()
	_bind_expr.placeholder_text = "= ancho"
	_bind_expr.custom_minimum_size = Vector2(56, 22)
	_bind_expr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bind_expr.add_theme_font_size_override("font_size", 11)
	_bind_expr.text_submitted.connect(func(_t: String) -> void: _on_bind_property())
	var b_bind := Button.new()
	b_bind.text = "="
	b_bind.tooltip_text = tr("Vincular la fórmula a la propiedad del objeto seleccionado")
	b_bind.custom_minimum_size = Vector2(22, 22)
	b_bind.focus_mode = Control.FOCUS_NONE
	b_bind.pressed.connect(_on_bind_property)
	_action_btns.append(b_bind)
	brow.add_child(_bind_prop)
	brow.add_child(_bind_expr)
	brow.add_child(b_bind)
	_vars_box.add_child(brow)

func _icon_button(kind: String, tip: String, icon_path: String) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(BTN_PX, BTN_PX)
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = tip
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.set_meta("tps_icon", icon_path)
	b.pressed.connect(func() -> void: _apply_constraint(kind))
	_action_btns.append(b)
	return b

## Botón de una barra segmentada: icono (ruta .svg) o texto corto.
func _seg_button(kind: String, tip: String, vis: String) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = tip
	b.flat = true
	if vis.ends_with(".svg"):
		b.set_meta("seg_icon", vis)
		b.custom_minimum_size = Vector2(BTN_PX, 24)
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.expand_icon = false
	else:
		b.text = tr(vis)
		b.custom_minimum_size = Vector2(0, 24)
		b.add_theme_font_size_override("font_size", 10)
	b.pressed.connect(func() -> void: _apply_constraint(kind))
	_seg_btns.append(b)
	return b

func _fold_button(text: String, open: bool) -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.button_pressed = open
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.set_meta("base", text)
	b.text = ("▾ " if open else "▸ ") + text
	b.add_theme_font_size_override("font_size", 10)
	b.custom_minimum_size = Vector2(0, 18)
	_sections.append(b)
	return b

# ── utilidades ───────────────────────────────────────────────────────────────
func _doc_root() -> Node:
	return ContextMenuActions._doc_root_for(self)

func _nodes_map(root_n: Node) -> Dictionary:
	var m := {}
	if not is_instance_valid(root_n):
		return m
	for c in root_n.get_children():
		if c is Node2D and not c.has_meta(&"_vectopen_internal"):
			m[String(c.name)] = c
	return m

func _selection2d() -> Array:
	return ContextMenuActions.selection(self).filter(func(n) -> bool: return n is Node2D)

## Ejecuta `fn` y deja UN paso de Ctrl+Z con todo lo que cambió en la capa.
func _undoable(action_name: String, root_n: Node, fn: Callable) -> void:
	var before := ParamHandles.snapshot_layer(root_n)
	fn.call()
	var panel_ref: WeakRef = weakref(self)
	HandleUndo.commit(action_name, before, ParamHandles.snapshot_layer(root_n), func() -> void:
		var pnl = panel_ref.get_ref()
		if pnl:
			pnl._redraw_canvas()
			pnl.sync())

func _on_add_variable() -> void:
	var nm := _var_name.text.strip_edges()
	var ex := _var_expr.text.strip_edges()
	if nm.is_empty() or ex.is_empty():
		return
	if not nm.is_valid_identifier():
		_info.text = tr("El nombre solo puede tener letras, números y _ (sin espacios).")
		return
	var root_n := _doc_root()
	if root_n == null:
		return
	var val: Variant = float(ex) if ex.is_valid_float() else ex
	if not (val is float):
		var test := Expr.eval(ex, Expr.resolve_variables(Solver.get_system(root_n).get("variables", {}) as Dictionary))
		if not bool(test.get("ok", false)):
			_info.text = tr("Fórmula no válida: %s") % String(test.get("error", ex))
			return
	_undoable(tr("CAD · variable %s") % nm, root_n, func() -> void:
		var sys := Solver.get_system(root_n)
		Solver.set_variable(sys, nm, val)
		Solver.solve(sys, _nodes_map(root_n)))
	_var_name.text = ""
	_var_expr.text = ""
	_redraw_canvas()
	sync()

func _on_bind_property() -> void:
	var ex := _bind_expr.text.strip_edges()
	if ex.is_empty():
		return
	var sel := _selection2d()
	if sel.is_empty():
		_info.text = tr("Selecciona un objeto (figura, Bézier, pincel o con efecto).")
		return
	var root_n := _doc_root()
	if root_n == null:
		return
	var prop := String(_bind_prop.get_item_metadata(_bind_prop.selected))
	var target := sel[0] as Node2D
	_undoable(tr("CAD · vincular %s") % prop, root_n, func() -> void:
		var sys := Solver.get_system(root_n)
		var c := {"type": "expr_prop", "a": String(target.name), "prop": prop}
		if ex.is_valid_float():
			c["value"] = float(ex)
		else:
			c["value_expr"] = ex
		Solver.add_constraint(sys, c)
		Solver.solve(sys, _nodes_map(root_n)))
	_bind_expr.text = ""
	_info.text = tr("Vinculado %s.%s = %s") % [String(target.name), prop, ex]
	_redraw_canvas()
	sync()

func _active_bezier_context() -> Array:
	# Devuelve [Path2D, Array[int] selected_nodes] si el usuario edita/selecciona un Bézier
	var cv := get_tree().get_first_node_in_group("_vectopen_canvas") if get_tree() else null
	if is_instance_valid(cv) and "current_tool" in cv and is_instance_valid(cv.current_tool):
		var ct = cv.current_tool
		if "edit_path" in ct and is_instance_valid(ct.edit_path) and ct.edit_path is Path2D:
			var sn: Array = ct.selected_nodes if "selected_nodes" in ct else []
			return [ct.edit_path as Path2D, sn]
	var sel := ContextMenuActions.selection(self)
	if sel.size() == 1 and sel[0] is Path2D and is_instance_valid((sel[0] as Path2D).curve):
		return [sel[0] as Path2D, []]
	return [null, []]

func _apply_bezier_constraint(path: Path2D, sn: Array, kind: String, doc_vars: Dictionary) -> void:
	var curve: Curve2D = path.curve
	if curve == null or curve.point_count < 2:
		_info.text = tr("El trazado Bézier necesita al menos 2 nodos.")
		return
	if kind == "auto":
		var sugs := BezierCAD.detect_suggestions(path, 5.0)
		for sg in sugs:
			BezierCAD.add_constraint(path, sg)
		BezierCAD.solve_path(path, -1, doc_vars)
		_info.text = tr("Bézier CAD: %d restricción(es) detectada(s).") % sugs.size()
		sync()
		return
	var a := int(sn[0]) if sn.size() >= 1 else 0
	var b := int(sn[1]) if sn.size() >= 2 else (1 if curve.point_count > 1 else 0)
	if kind == "distance":
		var d0 := curve.get_point_position(a).distance_to(curve.get_point_position(b))
		BezierCAD.add_constraint(path, {"type": "seg_length", "a": a, "b": b, "value": snappedf(d0, 1.0)})
		_info.text = tr("Bézier CAD: longitud %.0f px en nodos %d↔%d.") % [d0, a, b]
	elif kind == "horizontal":
		BezierCAD.add_constraint(path, {"type": "seg_horizontal", "a": a, "b": b})
		_info.text = tr("Bézier CAD: segmento %d↔%d horizontal.") % [a, b]
	elif kind == "vertical":
		BezierCAD.add_constraint(path, {"type": "seg_vertical", "a": a, "b": b})
		_info.text = tr("Bézier CAD: segmento %d↔%d vertical.") % [a, b]
	elif kind == "tangent":
		BezierCAD.add_constraint(path, {"type": "pt_tangent", "idx": a})
		_info.text = tr("Bézier CAD: tangente suave en nodo %d.") % a
	elif kind == "symmetry":
		var ax := (curve.get_point_position(a).x + curve.get_point_position(b).x) * 0.5
		BezierCAD.add_constraint(path, {"type": "pt_symmetry", "a": a, "b": b, "axis": "vertical", "axis_pos": ax})
		_info.text = tr("Bézier CAD: simetría espejo en nodos %d↔%d.") % [a, b]
	elif kind in ["parallel", "perpendicular", "equal_size"]:
		var n := curve.point_count
		var a2 := int(sn[2]) if sn.size() >= 3 else (b % n)
		var b2 := int(sn[3]) if sn.size() >= 4 else ((a2 + 1) % n)
		var bt := "seg_equal_length" if kind == "equal_size" else ("seg_" + kind)
		BezierCAD.add_constraint(path, {"type": bt, "a1": a, "b1": b, "a2": a2, "b2": b2})
		_info.text = tr("Bézier CAD: %s entre segmentos.") % kind
	BezierCAD.solve_path(path, a, doc_vars)
	_redraw_canvas()
	sync()

## Aplica una herramienta. Todo queda en UN paso de Ctrl+Z.
func _apply_constraint(kind: String) -> void:
	var root_n := _doc_root()
	if root_n == null:
		return
	var sys := Solver.get_system(root_n)
	var nmap := _nodes_map(root_n)
	var doc_vars := Expr.resolve_variables(sys.get("variables", {}) as Dictionary)
	if kind == "solve":
		_undoable(tr("CAD · recalcular"), root_n, func() -> void: Solver.solve(sys, nmap))
		_info.text = tr("Reglas recalculadas (figuras, Bézier y efectos).")
		_redraw_canvas()
		sync()
		return
	var sel := _selection2d()
	# Editando nodos de un Bézier (o un Bézier solo): las reglas van a sus nodos.
	var bctx := _active_bezier_context()
	if bctx[0] != null and kind in ["auto", "distance", "horizontal", "vertical", "tangent", "symmetry", "parallel", "perpendicular", "equal_size"] \
			and (sel.size() < 2 or not (bctx[1] as Array).is_empty()):
		var path := bctx[0] as Path2D
		_undoable(tr("CAD · Bézier"), root_n, func() -> void: _apply_bezier_constraint(path, bctx[1] as Array, kind, doc_vars))
		return
	var need := int((_tool_btns.get(kind, [null, 2]) as Array)[1])
	if sel.size() < need:
		_info.text = tr("«%s» necesita %d objeto(s) seleccionado(s).") % [tr(_tool_label(kind)), need]
		return
	var msg: Array = [""]   # las funciones anónimas no reasignan variables de fuera
	_undoable(tr("CAD · %s") % tr(_tool_label(kind)), root_n, func() -> void:
		msg[0] = _add_rule(sys, nmap, sel, kind))
	_info.text = String(msg[0])
	_redraw_canvas()
	sync()

func _tool_label(kind: String) -> String:
	var tb = _tool_btns.get(kind)
	if tb is Array and is_instance_valid(tb[0]):
		return String((tb[0] as Button).get_meta("label", kind))
	return kind

## Crea la regla `kind` con la selección y resuelve. Devuelve el aviso.
func _add_rule(sys: Dictionary, nmap: Dictionary, sel: Array, kind: String) -> String:
	var a := sel[0] as Node2D
	var b: Node2D = sel[1] as Node2D if sel.size() > 1 else null
	var an := String(a.name)
	var bn := String(b.name) if b else ""
	match kind:
		"auto":
			var sugs := Solver.detect_suggestions(sel, 8.0)
			for sg in sugs:
				Solver.add_constraint(sys, sg)
			Solver.solve(sys, nmap, an)
			return tr("Detectadas %d regla(s).") % sugs.size()
		"distance":
			var d0 := Solver.node_center(a).distance_to(Solver.node_center(b))
			Solver.add_constraint(sys, {"type": "distance", "a": an, "b": bn, "value": snappedf(d0, 1.0)})
		"hdistance", "vdistance":
			var ax := 0 if kind == "hdistance" else 1
			var dv := Solver.node_center(b)[ax] - Solver.node_center(a)[ax]
			Solver.add_constraint(sys, {"type": kind, "a": an, "b": bn, "value": snappedf(dv, 1.0)})
		"angle":
			Solver.add_constraint(sys, {"type": "angle", "a": an, "b": bn, "value": snappedf(rad_to_deg(angle_difference(a.rotation, b.rotation)), 1.0)})
		"symmetry":
			var axp := (Solver.node_center(a).x + Solver.node_center(b).x) * 0.5
			Solver.add_constraint(sys, {"type": "symmetry", "a": an, "b": bn, "axis": "vertical", "axis_pos": axp})
		"equal_width", "equal_height":
			Solver.add_constraint(sys, {"type": "equal_size", "a": an, "b": bn, "ratio": 1.0, "axis": "x" if kind == "equal_width" else "y"})
		"edge_left", "edge_right", "edge_top", "edge_bottom":
			Solver.add_constraint(sys, {"type": "align_edge", "a": an, "b": bn, "side": kind.trim_prefix("edge_")})
		"midpoint":
			Solver.add_constraint(sys, {"type": "midpoint", "a": an, "b": bn, "m": String((sel[2] as Node2D).name)})
		"fix":
			for n in sel:
				var cc := Solver.node_center(n as Node2D)
				Solver.add_constraint(sys, {"type": "fix", "a": String((n as Node2D).name), "x": cc.x, "y": cc.y})
		"dim_width", "dim_height", "dim_radius":
			var prop := kind.trim_prefix("dim_")
			var sz := Solver.node_size(a)
			var v := sz.x if prop == "width" else (sz.y if prop == "height" else Solver.node_radius(a))
			Solver.add_constraint(sys, {"type": "expr_prop", "a": an, "prop": prop, "value": snappedf(v, 1.0), "dim": true})
		_:
			Solver.add_constraint(sys, {"type": kind, "a": an, "b": bn})
	Solver.solve(sys, nmap, an)
	return tr("Regla «%s» aplicada.") % tr(_tool_label(kind))

func _redraw_canvas() -> void:
	if not is_inside_tree():
		return
	var cv := get_tree().get_first_node_in_group("_vectopen_canvas")
	if is_instance_valid(cv):
		cv.queue_redraw()
		if "current_tool" in cv and is_instance_valid(cv.current_tool) and cv.current_tool.has_method("_update_bounding_box"):
			cv.current_tool._update_bounding_box()

func _delete_variable(var_key: String) -> void:
	var root_n := _doc_root()
	if root_n == null:
		return
	_undoable(tr("CAD · quitar variable"), root_n, func() -> void:
		var sys := Solver.get_system(root_n)
		var defs: Dictionary = sys.get("variables", {})
		defs.erase(var_key)
		sys["variables"] = defs
		Solver.solve(sys, _nodes_map(root_n)))
	_redraw_canvas()
	sync()

func _find_constraint(sys: Dictionary, cid: String) -> Dictionary:
	for c in (sys.get("constraints", []) as Array):
		if c is Dictionary and String((c as Dictionary).get("id", "")) == cid:
			return c
	return {}

func _delete_constraint(cid: String) -> void:
	var root_n := _doc_root()
	if root_n == null:
		return
	_undoable(tr("CAD · quitar regla"), root_n, func() -> void:
		var sys := Solver.get_system(root_n)
		var list: Array = sys.get("constraints", [])
		for i in range(list.size() - 1, -1, -1):
			if list[i] is Dictionary and String((list[i] as Dictionary).get("id", "")) == cid:
				list.remove_at(i)
		sys["constraints"] = list)
	_redraw_canvas()
	sync()

func _toggle_constraint(cid: String, on: bool) -> void:
	var root_n := _doc_root()
	if root_n == null:
		return
	_undoable(tr("CAD · activar regla") if on else tr("CAD · pausar regla"), root_n, func() -> void:
		var sys := Solver.get_system(root_n)
		var c := _find_constraint(sys, cid)
		if not c.is_empty():
			c["enabled"] = on
			Solver.solve(sys, _nodes_map(root_n)))
	_redraw_canvas()
	sync()

## Escribir en la lista: un número fija el valor; otra cosa es una fórmula.
func _set_constraint_value(cid: String, text: String) -> void:
	var root_n := _doc_root()
	var t := text.strip_edges()
	if root_n == null or t.is_empty():
		return
	var sys0 := Solver.get_system(root_n)
	if not t.is_valid_float():
		var test := Expr.eval(t, Expr.resolve_variables(sys0.get("variables", {}) as Dictionary))
		if not bool(test.get("ok", false)):
			_info.text = tr("Fórmula no válida: %s") % String(test.get("error", t))
			sync()
			return
	_undoable(tr("CAD · cambiar valor"), root_n, func() -> void:
		var sys := Solver.get_system(root_n)
		var c := _find_constraint(sys, cid)
		if c.is_empty():
			return
		if t.is_valid_float():
			c["value"] = float(t)
			c.erase("value_expr")
		else:
			c["value_expr"] = t
		Solver.solve(sys, _nodes_map(root_n), String(c.get("a", ""))))
	_redraw_canvas()
	sync()

func _delete_bezier_constraint(path: Path2D, cid: String) -> void:
	if not is_instance_valid(path):
		return
	var list := BezierCAD.get_constraints(path)
	for i in range(list.size() - 1, -1, -1):
		if list[i] is Dictionary and String((list[i] as Dictionary).get("id", "")) == cid:
			list.remove_at(i)
	path.set_meta(BezierCAD.PATH_META, list)
	_redraw_canvas()
	sync()

func _rule_text(c: Dictionary) -> String:
	var t := String(c.get("type", ""))
	var nm := tr(String(TYPE_NAMES.get(t, t)))
	if t == "expr_prop":
		return "%s · %s.%s" % [nm, String(c.get("a", "")), String(c.get("prop", ""))]
	if t == "fix":
		return "%s · %s" % [nm, String(c.get("a", ""))]
	if t == "align_edge":
		nm += " " + tr(String({"left": "izq.", "right": "der.", "top": "sup.", "bottom": "inf."}.get(String(c.get("side", "left")), "")))
	if t == "midpoint":
		return "%s · %s entre %s y %s" % [nm, String(c.get("m", "")), String(c.get("a", "")), String(c.get("b", ""))]
	return "%s · %s ↔ %s" % [nm, String(c.get("a", "")), String(c.get("b", ""))]

func _value_text(c: Dictionary) -> String:
	if not String(c.get("value_expr", "")).strip_edges().is_empty():
		return String(c["value_expr"])
	return str(snappedf(float(c.get("value", 0.0)), 0.1))

func _row_button(txt: String, tip: String) -> Button:
	var b := Button.new()
	b.text = txt
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(22, 20)
	b.tooltip_text = tip
	return b

func sync() -> void:
	if not is_inside_tree():
		return
	_syncing = true
	for c in _var_list.get_children():
		c.queue_free()
	for c2 in _con_list.get_children():
		c2.queue_free()
	var root_n := _doc_root()
	var n_rules := 0
	var max_err := 0.0
	if root_n != null and root_n.has_meta(Solver.DOC_META):
		var sys := Solver.get_system(root_n)
		var defs: Dictionary = sys.get("variables", {})
		var resolved := Expr.resolve_variables(defs)
		for k in defs.keys():
			var row_v := HBoxContainer.new()
			row_v.add_theme_constant_override("separation", 4)
			var l := Label.new()
			l.text = "%s = %s" % [String(k), str(defs[k])]
			l.tooltip_text = l.text
			l.add_theme_font_size_override("font_size", 10)
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			l.clip_text = true
			TPS.style_text(l)
			var lv := Label.new()
			lv.text = str(snappedf(float(resolved.get(k, 0.0)), 0.1))
			lv.add_theme_font_size_override("font_size", 10)
			TPS.style_muted(lv)
			var vk := String(k)
			var bd := _row_button("×", tr("Eliminar variable"))
			bd.pressed.connect(func() -> void: _delete_variable(vk))
			row_v.add_child(l)
			row_v.add_child(lv)
			row_v.add_child(bd)
			_var_list.add_child(row_v)
		var nmap := _nodes_map(root_n)
		for raw in (sys.get("constraints", []) as Array):
			if not (raw is Dictionary):
				continue
			var c: Dictionary = raw
			n_rules += 1
			var cid := String(c.get("id", ""))
			var row_c := HBoxContainer.new()
			row_c.name = "Rule_" + cid
			row_c.add_theme_constant_override("separation", 4)
			var on := CheckBox.new()
			on.button_pressed = bool(c.get("enabled", true))
			on.focus_mode = Control.FOCUS_NONE
			on.tooltip_text = tr("Activar / pausar esta regla")
			for st in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled", "hover_mirrored", "normal_mirrored", "pressed_mirrored", "hover_pressed_mirrored"]:
				on.add_theme_stylebox_override(st, StyleBoxEmpty.new())   # sin fondo gris
			on.toggled.connect(func(v: bool) -> void:
				if not _syncing:
					_toggle_constraint(cid, v))
			row_c.add_child(on)
			var l2 := Label.new()
			l2.text = _rule_text(c)
			l2.tooltip_text = l2.text
			l2.add_theme_font_size_override("font_size", 10)
			l2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			l2.clip_text = true
			var missing := not nmap.has(String(c.get("a", ""))) or (c.has("b") and not String(c.get("b", "")).is_empty() and not nmap.has(String(c["b"])))
			if missing:
				l2.text = "⚠ " + l2.text
				l2.tooltip_text = tr("Falta un objeto de esta regla (¿borrado o renombrado?)")
			if bool(c.get("enabled", true)):
				TPS.style_text(l2)
			else:
				TPS.style_muted(l2)
			row_c.add_child(l2)
			if String(c.get("type", "")) in VALUE_TYPES:
				var ve := LineEdit.new()
				ve.text = _value_text(c)
				ve.custom_minimum_size = Vector2(56, 20)
				ve.add_theme_font_size_override("font_size", 10)
				ve.tooltip_text = tr("Valor: un número o una fórmula (p. ej. ancho * 2). Intro para aplicar")
				ve.text_submitted.connect(func(t2: String) -> void: _set_constraint_value(cid, t2))
				row_c.add_child(ve)
			var bdc := _row_button("×", tr("Eliminar regla"))
			bdc.pressed.connect(func() -> void: _delete_constraint(cid))
			row_c.add_child(bdc)
			_con_list.add_child(row_c)
		if n_rules > 0:
			max_err = float(sys.get("_last_error", 0.0))   # lo guarda solve()
	var sel := _selection2d()
	var bctx2 := _active_bezier_context()
	if bctx2[0] != null and BezierCAD.has_constraints(bctx2[0] as Path2D):
		var bp2 := bctx2[0] as Path2D
		for raw_b in BezierCAD.get_constraints(bp2):
			if raw_b is Dictionary:
				n_rules += 1
				var row_b := HBoxContainer.new()
				row_b.add_theme_constant_override("separation", 4)
				var lb := Label.new()
				lb.text = tr("Nodos · %s (%s)") % [String(raw_b.get("type", "")), String(bp2.name)]
				lb.add_theme_font_size_override("font_size", 10)
				lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				lb.clip_text = true
				TPS.style_muted(lb)
				var bcid := String(raw_b.get("id", ""))
				var bdb := _row_button("×", tr("Eliminar regla de nodos"))
				bdb.pressed.connect(func() -> void: _delete_bezier_constraint(bp2, bcid))
				row_b.add_child(lb)
				row_b.add_child(bdb)
				_con_list.add_child(row_b)
	_con_empty.visible = n_rules == 0
	_rules_scroll.visible = n_rules > 0
	_rules_head.set_meta("base", tr("Reglas activas") + (" (%d)" % n_rules if n_rules > 0 else ""))
	_rules_head.text = ("▾ " if _rules_head.button_pressed else "▸ ") + String(_rules_head.get_meta("base"))
	var n_vars := _var_list.get_child_count()
	_vars_head.set_meta("base", tr("Fórmulas") + (" (%d)" % n_vars if n_vars > 0 else ""))
	_vars_head.text = ("▾ " if _vars_head.button_pressed else "▸ ") + String(_vars_head.get_meta("base"))
	# Estado
	_status.tooltip_text = ""
	if n_rules == 0:
		_status.text = ""
	elif max_err < 0.5:
		_status.text = tr("✓ resuelto")
		_status.add_theme_color_override("font_color", ProUIStyle.col("TEXT_SECONDARY"))
	else:
		_status.text = tr("⚠ conflicto")
		_status.add_theme_color_override("font_color", Color(0.95, 0.55, 0.15))
		_status.tooltip_text = tr("Algunas reglas se contradicen; pausa o quita alguna")

	# Botones según la selección
	var count := sel.size()
	for k in _tool_btns:
		var pair: Array = _tool_btns[k]
		var editing_bezier: bool = bctx2[0] != null
		(pair[0] as Button).disabled = count < int(pair[1]) and not (editing_bezier and k in ["auto", "distance", "horizontal", "vertical", "tangent", "symmetry", "parallel", "perpendicular", "equal_size"])
	if count >= 2:
		_info.text = tr("%d objetos seleccionados: elige una regla.") % count
	elif bctx2[0] != null:
		var bsn: Array = bctx2[1]
		_info.text = (tr("Bézier «%s»: %d nodo(s) elegidos.") % [String((bctx2[0] as Path2D).name), bsn.size()]) if not bsn.is_empty() \
			else tr("Bézier «%s»: las reglas se aplican a sus nodos.") % String((bctx2[0] as Path2D).name)
	elif count == 1:
		_info.text = tr("«%s»: fija, acota o vincula una fórmula; o elige 2+ objetos.") % String(sel[0].name)
	else:
		_info.text = tr("Selecciona objetos para crear reglas que se mantienen al editar.")
	_syncing = false
	_fit_height.call_deferred()

## Alto del panel: el del contenido (o el elegido con el tirador), sin pasar
## del borde inferior de la ventana; si no cabe, se desplaza TODO el cuerpo.
func _fit_height() -> void:
	if not is_instance_valid(_body_scroll) or not is_inside_tree():
		return
	var content := (_body_scroll.get_child(0) as Control).get_combined_minimum_size().y
	var vp_h := get_viewport().get_visible_rect().size.y
	var avail := maxf(160.0, vp_h - get_global_rect().position.y - 40.0)
	var want := _user_h if _user_h > 0.0 else content
	_body_scroll.custom_minimum_size.y = clampf(want, 120.0, avail)
	_body_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if content > _body_scroll.custom_minimum_size.y + 1.0 else ScrollContainer.SCROLL_MODE_DISABLED
	reset_size()

var _grip_drag := false
func _on_grip_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		if ev.pressed and ev.double_click:
			_user_h = 0.0
			_fit_height()
		else:
			_grip_drag = ev.pressed
			if _grip_drag and _user_h <= 0.0:
				_user_h = _body_scroll.size.y
		_grip.accept_event()
	elif ev is InputEventMouseMotion and _grip_drag:
		_user_h = maxf(120.0, _user_h + ev.relative.y)
		_fit_height()
		_grip.accept_event()

func _apply_theme() -> void:
	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_method("adopt"):
		tm.adopt(self)
	TPS.apply_frame(self)
	if is_instance_valid(_grip):
		_grip.queue_redraw()
	TPS.style_title(_title)
	TPS.style_muted(_info)
	TPS.style_muted(_con_empty)
	for l in _labels:
		TPS.style_muted(l)
	for s2 in _sections:
		var fb := s2 as Button
		for k in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
			fb.add_theme_color_override(k, ProUIStyle.col("TEXT_SECONDARY"))
	for b in _action_btns:
		TPS.style_action(b)
		# botones de icono: cuadrados, sin relleno lateral
		if (b as Button).text == "" or (b as Button).custom_minimum_size.x <= BTN_PX:
			for st in ["normal", "hover", "pressed", "disabled"]:
				var sb := (b as Button).get_theme_stylebox(st)
				if sb is StyleBoxFlat:
					(sb as StyleBoxFlat).content_margin_left = 3
					(sb as StyleBoxFlat).content_margin_right = 3
					(sb as StyleBoxFlat).content_margin_top = 3
					(sb as StyleBoxFlat).content_margin_bottom = 3
	for rl in _row_labels:
		TPS.style_muted(rl)
	# barras segmentadas: marco fino común, botones planos con realce suave
	for fr in _group_frames:
		var fsb := ProUIStyle.flat(ProUIStyle.col("BUTTON_BG"), 6, ProUIStyle.col("BORDER"), 1, 1)
		fsb.set_border_width_all(1)
		(fr as PanelContainer).add_theme_stylebox_override("panel", fsb)
	var icol := ProUIStyle.col("ICON_PRIMARY")
	var txt := ProUIStyle.col("BUTTON_TEXT")
	var dis := ProUIStyle.col("TEXT_DISABLED")
	for sb2 in _seg_btns:
		var bb := sb2 as Button
		var empty := StyleBoxEmpty.new()
		empty.content_margin_left = 5
		empty.content_margin_right = 5
		for st in ["normal", "disabled", "focus"]:
			bb.add_theme_stylebox_override(st, empty)
		for st2 in ["hover", "pressed", "hover_pressed"]:
			var hsb := ProUIStyle.flat(ProUIStyle.col("BUTTON_HOVER" if st2 == "hover" else "BUTTON_PRESSED"), 5, Color.TRANSPARENT, 5, 0)
			bb.add_theme_stylebox_override(st2, hsb)
		for k in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
			bb.add_theme_color_override(k, txt)
		bb.add_theme_color_override("font_disabled_color", dis)
		bb.add_theme_color_override("icon_disabled_color", Color(icol, 0.32))
		var ip := String(bb.get_meta("seg_icon", ""))
		if ip != "":
			bb.icon = ProUIStyle.icon(ip, icol, TPS.icon_px(16))
