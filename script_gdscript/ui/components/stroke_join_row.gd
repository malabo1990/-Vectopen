# =============================================================================
# VECTOPEN — FILA «UNIÓN» DEL TRAZO (inglete / redonda / bisel + límite)
# RUTA: res://script_gdscript/ui/components/stroke_join_row.gd
#
# UX-08: las uniones faltaban en los tres modos. Un ÚNICO componente que se
# coloca en el panel de Trazos de Smart, en el Inspector de Modern y en la
# página Trazo de Pro: misma propiedad, mismo deshacer, mismo aspecto.
# Escribe vía InspectorCore (stroke_join / stroke_miter_limit) y se oculta si
# ningún objeto seleccionado tiene uniones (pincel, texto, imagen…).
# El límite de inglete solo se activa con la unión en inglete.
# =============================================================================
class_name StrokeJoinRow
extends HBoxContainer

const StrokeGeom = preload("res://script_gdscript/shapes/stroke_geom.gd")

var label_width := 64.0
var buttons: Array[Button] = []
var limit_field: NumericField
var _current := 0
var _guard := false
var _label: Label

func _init(p_label_width: float = 64.0) -> void:
	label_width = p_label_width
	name = "StrokeJoinRow"

func _ready() -> void:
	add_theme_constant_override("separation", 4)
	_label = Label.new()
	_label.text = tr("Unión")
	_label.custom_minimum_size = Vector2(label_width, 0)
	_label.add_theme_font_size_override("font_size", 11)
	add_child(_label)
	for j in [StrokeGeom.JOIN_MITER, StrokeGeom.JOIN_ROUND, StrokeGeom.JOIN_BEVEL]:
		var b := Button.new()
		b.name = "BtnJoin%d" % j
		b.toggle_mode = false
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(28, 24)
		b.tooltip_text = tr("Unión en %s") % tr(StrokeGeom.JOIN_LABELS[j]).to_lower()
		b.set_meta("join", j)
		var glyph := _JoinGlyph.new(j)
		glyph.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(glyph)
		b.pressed.connect(_on_join.bind(j))
		add_child(b)
		buttons.append(b)
	limit_field = NumericField.new("", "×", StrokeGeom.MITER_LIMIT_MIN, StrokeGeom.MITER_LIMIT_MAX, 0.5)
	limit_field.name = "MiterLimit"
	limit_field.decimals = 1
	limit_field.value = StrokeGeom.MITER_LIMIT
	limit_field.tooltip_text = tr("Límite de inglete: por encima, la esquina se bisela")
	limit_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	limit_field.custom_minimum_size = Vector2(36, 0)
	limit_field.value_changed.connect(_on_limit_changed)
	limit_field.drag_ended.connect(func() -> void: _apply("stroke_miter_limit", limit_field.value))
	add_child(limit_field)
	var ic := get_node_or_null("/root/InspectorCore")
	if ic and not ic.changed.is_connected(_on_props):
		ic.changed.connect(_on_props)
	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_signal("theme_changed") and not tm.theme_changed.is_connected(_on_theme):
		tm.theme_changed.connect(_on_theme)
	_restyle()
	if ic and ic.has_method("current_props"):
		_on_props(ic.current_props())

func _on_theme(_m = null) -> void:
	_restyle()

func _restyle() -> void:
	if is_instance_valid(_label):
		_label.add_theme_color_override("font_color", ProUIStyle.col("TEXT_SECONDARY"))
	var tm := get_node_or_null("/root/ThemeManager")
	var acc: Color = tm.get_interactive_color() if tm and tm.has_method("get_interactive_color") else ProUIStyle.col("ACCENT")
	for b in buttons:
		var on: bool = int(b.get_meta("join")) == _current
		var bg_n: Color = ProUIStyle.col("SURFACE_RAISED") if on else ProUIStyle.col("INPUT_BG")
		var bd_n: Color = acc if on else ProUIStyle.col("INPUT_BORDER")
		b.add_theme_stylebox_override("normal", ProUIStyle.flat(bg_n, 5, bd_n, 0, 1))
		b.add_theme_stylebox_override("hover", ProUIStyle.flat(ProUIStyle.col("BUTTON_HOVER"), 5, acc if on else ProUIStyle.col("BORDER_STRONG"), 0, 1))
		b.add_theme_stylebox_override("pressed", ProUIStyle.flat(ProUIStyle.col("BUTTON_PRESSED"), 5, acc, 0, 1))
		b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		for c in b.get_children():
			if c is _JoinGlyph:
				(c as _JoinGlyph).active = on
				(c as _JoinGlyph).accent = acc
				(c as Control).queue_redraw()
	if is_instance_valid(limit_field):
		limit_field.enabled = _current == StrokeGeom.JOIN_MITER

func _on_join(j: int) -> void:
	_current = j
	_restyle()
	_apply("stroke_join", j)

func _on_limit_changed(v: float) -> void:
	if limit_field._is_dragging:
		return
	_apply("stroke_miter_limit", v)

func _apply(prop: String, v: Variant) -> void:
	if _guard:
		return
	var ic := get_node_or_null("/root/InspectorCore")
	if ic and ic.has_method("apply"):
		ic.apply(prop, v)

var _pending := false

func _on_props(props: Dictionary) -> void:
	if not is_instance_valid(self):
		return
	# Rendimiento: con su panel oculto no se toca (1,3 ms por clic); al
	# mostrarse el panel se pone al día.
	var par := get_parent() as CanvasItem
	if par and not par.is_visible_in_tree():
		if not _pending:
			_pending = true
			if not par.visibility_changed.is_connected(_flush):
				par.visibility_changed.connect(_flush)
		return
	_pending = false
	visible = props.has("stroke_join") and not has_meta("_folded")   # (plegado en «Más opciones» de Modern)
	if not visible:
		return
	_guard = true
	var pj: Dictionary = props["stroke_join"]
	_current = -1 if pj.get("mixed", false) else int(pj.get("value", 0))
	if props.has("stroke_miter_limit") and not props["stroke_miter_limit"].get("mixed", false):
		limit_field.set_value_silent(float(props["stroke_miter_limit"]["value"]))
	_restyle()
	_guard = false

## Dibujo moderno de la unión (estilo Figma / Affinity): esquina a 90° centrada,
## nítida, contenida dentro del botón y con línea guía de ruta interior.
class _JoinGlyph extends Control:
	var join := 0
	var active := false
	var accent := Color(0.18, 0.50, 0.92, 1.0)
	func _init(j: int) -> void:
		join = j
	func _draw() -> void:
		var s := size
		var side := minf(s.x, s.y)
		var ox := (s.x - side) * 0.5
		var oy := (s.y - side) * 0.5
		var col: Color = accent if active else ProUIStyle.col("ICON_PRIMARY")
		var band_col := Color(col.r, col.g, col.b, 0.36)
		# Esquina en L (abajo-izq -> arriba-izq -> arriba-der) con margen limpio
		var x0 := ox + side * 0.25
		var y0 := oy + side * 0.25
		var x1 := ox + side * 0.78
		var y1 := oy + side * 0.78
		var thick := maxf(4.5, side * 0.28)
		var half_t := thick * 0.5
		var cx := x0 + half_t
		var cy := y0 + half_t

		# 1) Banda exterior del trazo con la unión exacta (Inglete / Redonda / Bisel)
		var outer := PackedVector2Array()
		if join == StrokeGeom.JOIN_MITER:
			outer = PackedVector2Array([
				Vector2(x0, y1), Vector2(x0, y0), Vector2(x1, y0),
				Vector2(x1, y0 + thick), Vector2(x0 + thick, y0 + thick), Vector2(x0 + thick, y1)
			])
		elif join == StrokeGeom.JOIN_BEVEL:
			var cut := thick * 0.85
			outer = PackedVector2Array([
				Vector2(x0, y1), Vector2(x0, y0 + cut), Vector2(x0 + cut, y0), Vector2(x1, y0),
				Vector2(x1, y0 + thick), Vector2(x0 + thick, y0 + thick), Vector2(x0 + thick, y1)
			])
		else:
			# JOIN_ROUND: esquina exterior redondeada con arco suave de 8 pasos
			var r := thick * 0.95
			var arc_c := Vector2(x0 + r, y0 + r)
			outer.append(Vector2(x0, y1))
			for i in range(9):
				var a := PI + float(i) * (PI * 0.5 / 8.0)
				outer.append(arc_c + Vector2(cos(a) * r, sin(a) * r))
			outer.append(Vector2(x1, y0))
			outer.append(Vector2(x1, y0 + thick))
			outer.append(Vector2(x0 + thick, y0 + thick))
			outer.append(Vector2(x0 + thick, y1))
		draw_colored_polygon(outer, band_col)
		# Contorno fino nítido de la banda
		var ring := PackedVector2Array(outer)
		ring.append(outer[0])
		draw_polyline(ring, col, 1.15, true)

		# 2) Ruta central del trazo + nodo de vértice
		var guide := PackedVector2Array([Vector2(cx, y1), Vector2(cx, cy), Vector2(x1, cy)])
		draw_polyline(guide, col, 1.35, true)
		draw_rect(Rect2(cx - 1.4, cy - 1.4, 2.8, 2.8), col, true)

func _flush() -> void:
	var par := get_parent() as CanvasItem
	if _pending and par and par.is_visible_in_tree():
		_pending = false
		var ic := get_node_or_null("/root/InspectorCore")
		if ic and ic.has_method("current_props"):
			_on_props(ic.current_props())
