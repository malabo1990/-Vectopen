# =============================================================================
# RUTA: res://script_gdscript/ui/components/path_geometry_box.gd
# «GEOMETRÍA DE TRAZADOS» (panel Bézier y nodos): SIMPLIFICAR, SUAVIZAR y
# DESPLAZAR, cada uno en su pestaña, con vista previa en el lienzo antes de
# aplicar. Cerrada la pestaña no se calcula nada. Al ponerse a dibujar la
# pestaña se cierra sola: la línea roja no estorba encima de cada trazo nuevo.
# Los cálculos: shapes/paths/path_geometry.gd.
# =============================================================================
extends VBoxContainer

const Settings = preload("res://script_gdscript/shapes/paths/path_settings.gd")
const Geometry = preload("res://script_gdscript/shapes/paths/path_geometry.gd")
const Preview = preload("res://script_gdscript/ui/components/path_preview.gd")
const TPS = preload("res://script_gdscript/ui/components/tool_panel_style.gd")
const PathFx = preload("res://script_gdscript/shapes/path_fx.gd")

const MODES := [["light", "Ligero"], ["balanced", "Equilibrado"], ["strong", "Fuerte"]]
const EDIT_TOOLS := ["MoveTool", "NodeSelectionTool"]   # con las demás, se está dibujando
const SLOW_MS := 120.0     # si calcular tarda más, se espera a que pare el cambio

var open := ""             # "", "simplify", "smooth" u "offset"
var _tabs := {}
var _pages := {}
var _mode_btns := {}
var _tol: NumericField
var _keep: CheckBox
var _corner: NumericField
var _info: Label
var _btn_apply: Button
var _soft_btns := {}
var _amount: NumericField
var _info_soft: Label
var _btn_soft: Button
var _dist: NumericField
var _dir_btns := {}        # "out", "in" / "both", "left", "right"
var _dir_row: HBoxContainer
var _join: OptionButton
var _miter_row: HBoxContainer
var _miter: NumericField
var _cap_row: HBoxContainer
var _cap: OptionButton
var _reverse: CheckBox
var _replace: CheckBox
var _btn_make: Button
var _btn_live: Button
var _info_off: Label
var _texts: Array[Label] = []
var _dirty := false
var _wait := 0.0
var _cost := 0.0
var _tol_auto := true
var _tol_loading := false

func _init() -> void:
	name = "PathGeometry"
	add_theme_constant_override("separation", 4)

func _ready() -> void:
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 4)
	add_child(tabs)
	for t in [["simplify", "Simplificar", "Menos nodos con la misma forma, viéndolo antes de aplicar"],
			["smooth", "Suavizar (trazado)", "Quita el temblor: una curva lisa con pocos nodos, viéndola antes de aplicar"],
			["offset", "Desplazar", "Contorno paralelo hacia fuera o hacia dentro, viéndolo antes de crearlo"]]:
		var id := String(t[0])
		_tabs[id] = _toggle("Tab_" + id, t[1], t[2], func() -> void: show_tab("" if open == id else id))
		tabs.add_child(_tabs[id])
	_build_simplify()
	_build_smooth()
	_build_offset()
	var sm := get_node_or_null("/root/SelectionManager")
	if sm:
		sm.changed.connect(func(_s: Array) -> void: _selection_changed())
	var hm := get_node_or_null("/root/HistoryManager")
	if hm:
		hm.history_changed.connect(func(_a, _b, _c, _d) -> void: touch())
	visibility_changed.connect(_on_visible)
	show_tab("")

# ── controles ────────────────────────────────────────────────────────────────
func _toggle(id: String, text: String, tip: String, on_press: Callable) -> Button:
	var b := Button.new()
	b.name = id
	b.text = text
	b.tooltip_text = tip
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 26)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.clip_text = true
	b.add_theme_font_size_override("font_size", 11)
	b.pressed.connect(on_press)
	return b

func _row(page: Control, text: String, field: Control, id: String) -> HBoxContainer:
	var r := HBoxContainer.new()
	page.add_child(r)
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 11)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.clip_text = true
	r.add_child(l)
	_texts.append(l)
	field.name = id
	field.custom_minimum_size = Vector2(112, 24)
	field.size_flags_horizontal = Control.SIZE_SHRINK_END
	r.add_child(field)
	return r

func _check(page: Control, id: String, text: String, key: String) -> CheckBox:
	var c := CheckBox.new()
	c.name = id
	c.text = text
	c.tooltip_text = text
	c.focus_mode = Control.FOCUS_NONE
	c.clip_text = true
	c.add_theme_font_size_override("font_size", 11)
	c.button_pressed = Settings.value(key)
	c.toggled.connect(func(v: bool) -> void: _store(key, v))
	page.add_child(c)
	return c

func _number(key: String, suffix: String, lo: float, hi: float, step: float) -> NumericField:
	var f := NumericField.new("", suffix, lo, hi, step)
	f.value = float(Settings.value(key)) if Settings.DEFAULTS.has(key) else lo
	f.value_changed.connect(func(v: float) -> void:
		if Settings.DEFAULTS.has(key):
			_store(key, v))
	return f

func _option(items: Array, key: String) -> OptionButton:
	var o := OptionButton.new()
	for it in items:
		o.add_item(it)
	o.selected = Settings.value(key)
	o.focus_mode = Control.FOCUS_NONE
	o.fit_to_longest_item = false
	o.add_theme_font_size_override("font_size", 11)
	o.item_selected.connect(func(i: int) -> void:
		_store(key, i)
		_refresh_rows())
	return o

func _action(id: String, text: String, tip: String, on_press: Callable) -> Button:
	var b := Button.new()
	b.name = id
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 26)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.clip_text = true
	b.add_theme_font_size_override("font_size", 11)
	b.pressed.connect(on_press)
	return b

func _info_label(page: Control, id: String) -> Label:
	var l := Label.new()
	l.name = id
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(0, 28)
	l.add_theme_font_size_override("font_size", 11)
	page.add_child(l)
	return l

func _page(id: String) -> VBoxContainer:
	var p := VBoxContainer.new()
	p.name = "Page_" + id
	p.add_theme_constant_override("separation", 4)
	add_child(p)
	_pages[id] = p
	return p

func _build_simplify() -> void:
	var p := _page("simplify")
	var modes := HBoxContainer.new()
	modes.add_theme_constant_override("separation", 4)
	p.add_child(modes)
	for m in MODES:
		var id := String(m[0])
		_mode_btns[id] = _toggle("Mode_" + id, m[1], "", func() -> void:
			_store("simplify_mode", id)
			_corner.value = float(Geometry.Simplify.MODES[id]["corner"])
			_store("simplify_corner", _corner.value)
			_tol_auto = true
			_auto_tolerance()
			_refresh_rows())
		modes.add_child(_mode_btns[id])
	_tol = NumericField.new("", " px", 0.02, 200.0, 0.1)
	_tol.adaptive_step = true
	_tol.value_changed.connect(func(_v: float) -> void:
		if not _tol_loading:
			_tol_auto = false
			touch())
	_row(p, "Separación máxima", _tol, "Tolerance")
	_keep = _check(p, "KeepCorners", "Proteger las esquinas", "simplify_keep")
	_keep.toggled.connect(func(_v: bool) -> void: _refresh_rows())
	_corner = _number("simplify_corner", "°", 5.0, 120.0, 1.0)
	_row(p, "Esquina a partir de", _corner, "CornerAngle")
	_info = _info_label(p, "SimplifyInfo")
	_btn_apply = _action("SimplifyApply", "Aplicar", "Simplifica los trazados seleccionados (Ctrl+Z lo deshace)", _apply_simplify)
	p.add_child(_btn_apply)

func _build_smooth() -> void:
	var p := _page("smooth")
	var modes := HBoxContainer.new()
	modes.add_theme_constant_override("separation", 4)
	p.add_child(modes)
	for m in [["little", "Ligero"], ["medium", "Equilibrado"], ["much", "Fuerte"]]:
		var id := String(m[0])
		_soft_btns[id] = _toggle("Soft_" + id, m[1], "", func() -> void:
			_amount.value = float(Geometry.Smooth.MODES[id])
			_store("smooth_amount", _amount.value)
			_refresh_rows())
		modes.add_child(_soft_btns[id])
	_amount = _number("smooth_amount", " %", 1.0, 100.0, 1.0)
	_amount.value_changed.connect(func(_v: float) -> void: _refresh_rows())
	_row(p, "Suavizado", _amount, "SmoothAmount")
	_check(p, "SmoothKeep", "Proteger las esquinas", "smooth_keep")
	_info_soft = _info_label(p, "SmoothInfo")
	_btn_soft = _action("SmoothApply", "Aplicar", "Suaviza los trazados y trazos de pincel seleccionados (Ctrl+Z lo deshace)", _apply_smooth)
	p.add_child(_btn_soft)

func _build_offset() -> void:
	var p := _page("offset")
	_dist = _number("offset_distance", " px", 0.0, 2000.0, 0.5)
	_row(p, "Distancia", _dist, "Distance")
	_dir_row = HBoxContainer.new()
	_dir_row.add_theme_constant_override("separation", 4)
	p.add_child(_dir_row)
	for d in [["out", "Fuera"], ["in", "Dentro"], ["both", "Los dos lados"], ["left", "Izquierda"], ["right", "Derecha"]]:
		var id := String(d[0])
		_dir_btns[id] = _toggle("Dir_" + id, d[1], d[1], func() -> void:
			if id in ["out", "in"]:
				_store("offset_inside", id == "in")
			else:
				_store("offset_side", ["both", "left", "right"].find(id))
			_refresh_rows())
		_dir_row.add_child(_dir_btns[id])
	_join = _option(["En ángulo", "Redonda", "Bisel"], "offset_join")
	_row(p, "Unión", _join, "Join")
	_miter = _number("offset_miter", "", 1.0, 20.0, 0.5)
	_miter_row = _row(p, "Límite de ángulo", _miter, "MiterLimit")
	_cap = _option(["Redondos", "Rectos", "Cuadrados"], "offset_cap")
	_cap_row = _row(p, "Extremos", _cap, "Cap")
	_reverse = _check(p, "Reverse", "Invertir el sentido", "offset_reverse")
	_replace = _check(p, "Replace", "Sustituir el original", "offset_replace")
	_info_off = _info_label(p, "OffsetInfo")
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", 4)
	p.add_child(r)
	_btn_make = _action("OffsetMake", "Crear contorno", "Un trazado nuevo e independiente, con pocos nodos", _make_offset)
	r.add_child(_btn_make)
	_btn_live = _action("OffsetLive", "En vivo", "Efecto que sigue al trazado: se cambia o se quita cuando quieras en Efectos", _live_offset)
	r.add_child(_btn_live)

func _store(key: String, v: Variant) -> void:
	Settings.store(key, v)
	touch()

# ── estado ───────────────────────────────────────────────────────────────────
func show_tab(id: String) -> void:
	open = id
	set_process_input(id != "")
	for t in _tabs:
		(_pages[t] as Control).visible = t == id
	_tol_auto = true
	_refresh_rows()
	if id == "":
		_clear()
	else:
		_selection_changed()

func _refresh_rows() -> void:
	for t in _tabs:   # con marco, como Cuchillo / Tijeras: son botones
		(_tabs[t] as Button).set_pressed_no_signal(t == open)
	for m in _mode_btns:
		_mark(_mode_btns[m], m == Settings.value("simplify_mode"))
	for m in _soft_btns:
		_mark(_soft_btns[m], is_equal_approx(float(Settings.value("smooth_amount")), Geometry.Smooth.MODES[m]))
	(_corner.get_parent() as Control).visible = _keep.button_pressed
	var line := _open_targets()
	var side := int(Settings.value("offset_side"))
	for d in _dir_btns:
		(_dir_btns[d] as Control).visible = line == (d in ["both", "left", "right"])
	_mark(_dir_btns["in"], Settings.value("offset_inside"))
	_mark(_dir_btns["out"], not Settings.value("offset_inside"))
	for i in 3:
		_mark(_dir_btns[["both", "left", "right"][i]], side == i)
	_miter_row.visible = _join.selected == 0
	_cap_row.visible = line and side == 0
	touch()

func _mark(b: Button, on: bool) -> void:
	b.set_pressed_no_signal(on)
	TPS.style_toggle(b, on)

func _selected() -> Array:
	var sm := get_node_or_null("/root/SelectionManager") if is_inside_tree() else null
	var out: Array = []
	if sm:
		_gather(sm.get_selected(), out)
	return out

func _gather(nodes: Array, out: Array) -> void:
	for n in nodes:
		if not is_instance_valid(n):
			continue
		if Geometry.PathCut.editable(n):
			out.append(n)
		elif String(n.get_meta("shape_type", "")) == "group":
			_gather(n.get_children(), out)

func _paths() -> Array:
	return _selected().filter(func(n: Node) -> bool: return n is VectorPath)

## ¿Son líneas abiertas? (cambia las direcciones que se ofrecen)
func _open_targets() -> bool:
	var sel := _selected()
	return not sel.is_empty() and sel.all(func(n: Node) -> bool: return not Geometry.PathCut.is_closed(n))

func _selection_changed() -> void:
	if open == "" or not is_visible_in_tree():
		return
	_tol_auto = true
	_auto_tolerance()
	_refresh_rows()

## La tolerancia va con el tamaño de lo seleccionado, hasta que se toque a mano.
func _auto_tolerance() -> void:
	if not _tol_auto or open != "simplify":
		return
	var big := 0.0
	for p in _paths():
		var b := Geometry.Trim.rough_box(p)
		big = maxf(big, maxf(b.size.x, b.size.y))
	_tol_loading = true
	_tol.value = Geometry.Simplify.tolerance_for(Settings.value("simplify_mode"), big if big > 0.0 else 500.0)
	_tol_loading = false
	touch()

func _on_visible() -> void:
	if not is_visible_in_tree():
		_clear()
	elif open != "":
		_selection_changed()

## Clic en el lienzo: con una herramienta de dibujo, fuera la vista previa y la
## pestaña; moviendo o editando nodos, se quita hasta soltar.
func _input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton) or event.button_index != MOUSE_BUTTON_LEFT:
		return
	if not event.pressed:
		touch()
		return
	var ui := get_node_or_null("/root/GlobalUI")
	var c := _canvas()
	if c == null or c.current_tool == null or (ui and ui.is_mouse_over_ui):
		return
	if c.current_tool.get_class_name() in EDIT_TOOLS:
		_clear()
	else:
		show_tab("")

func touch() -> void:
	_dirty = true
	_wait = 0.35 if _cost > SLOW_MS else 0.03

func _process(delta: float) -> void:
	if not _dirty or open == "" or not is_visible_in_tree():
		return
	_wait -= delta
	if _wait > 0.0:
		return
	_dirty = false
	var t0 := Time.get_ticks_usec()
	if open == "simplify":
		_preview_simplify()
	elif open == "smooth":
		_preview_smooth()
	else:
		_preview_offset()
	_cost = (Time.get_ticks_usec() - t0) / 1000.0

func _canvas() -> Node:
	return get_tree().get_first_node_in_group("_vectopen_canvas") if is_inside_tree() else null

func _clear() -> void:
	_dirty = false
	var c := _canvas()
	var p = c.get_node_or_null("PathPreview") if c else null
	if p:
		p.clear()

func _exit_tree() -> void:
	_clear()

func _simplify_opts() -> Dictionary:
	return {"keep_corners": Settings.value("simplify_keep"), "corner": Settings.value("simplify_corner")}

func _offset_opts() -> Dictionary:
	return {"join": Settings.value("offset_join"), "miter": Settings.value("offset_miter"), "cap": Settings.value("offset_cap"),
		"side": Settings.value("offset_side") if _open_targets() else 0,
		"reverse": Settings.value("offset_reverse"), "replace": Settings.value("offset_replace")}

func _offset_distance() -> float:
	var d := float(Settings.value("offset_distance"))
	return -d if Settings.value("offset_inside") and not _open_targets() else d

# ── vista previa ─────────────────────────────────────────────────────────────
func _preview_simplify() -> void:
	var paths := _paths()
	_btn_apply.disabled = paths.is_empty()
	if paths.is_empty():
		_info.text = tr("Selecciona uno o más trazados.")
		_clear()
		return
	var shapes: Array = []
	var old := PackedVector2Array()
	var before := 0
	var after := 0
	var err := 0.0
	for p in paths:
		var xf: Transform2D = p.global_transform
		var r := Geometry.simplified(p, _tol.value, _simplify_opts())
		for c in r["curves"]:
			shapes.append([Geometry.X.curve_of(Geometry.X.nodes_of(c), xf), p.closed])
		for c in [p.curve] + p.subpaths:
			for i in c.point_count:
				old.append(xf * c.get_point_position(i))
		before += r["before"]
		after += r["after"]
		err = maxf(err, float(r["error"]) * xf.get_scale().abs().x)
	_btn_apply.disabled = after >= before
	if after >= before:
		_info.text = tr("%d nodos: no sobra ninguno con este ajuste.") % before
	else:
		_info.text = tr("De %d a %d nodos (%d %% menos). Se separa %s px como mucho.") % [before, after,
			roundi(100.0 * (before - after) / before), String.num(err, 2)]
	Preview.on(_canvas()).show_shapes(shapes, old)

func _smoothables() -> Array:
	return _selected().filter(func(n: Node) -> bool: return Geometry.can_smooth(n))

func _smooth_opts() -> Dictionary:
	return {"keep_corners": Settings.value("smooth_keep")}

func _preview_smooth() -> void:
	var list := _smoothables()
	_btn_soft.disabled = true
	if list.is_empty():
		_info_soft.text = tr("Selecciona un trazado o un trazo de pincel.")
		_clear()
		return
	var shapes: Array = []
	var old := PackedVector2Array()
	var before := 0
	var after := 0
	var err := 0.0
	for n in list:
		var xf: Transform2D = n.global_transform
		var r := Geometry.smoothed(n, _amount.value, _smooth_opts())
		before += r["before"]
		after += r["after"]
		if not r["changed"]:
			continue
		_btn_soft.disabled = false
		err = maxf(err, float(r["error"]) * xf.get_scale().abs().x)
		for c in r["curves"]:
			shapes.append([Geometry.X.curve_of(Geometry.X.nodes_of(c), xf), n.closed])
		if n is Line2D:
			old.append_array(xf * (n as Line2D).points)
		else:
			for c in [n.curve] + n.subpaths:
				for i in c.point_count:
					old.append(xf * c.get_point_position(i))
	if _btn_soft.disabled:
		_info_soft.text = tr("La línea ya es lisa con este ajuste.")
	elif after < before:
		_info_soft.text = tr("De %d a %d nodos (%d %% menos). Se separa %s px como mucho.") % [before, after,
			roundi(100.0 * (before - after) / before), String.num(err, 2)]
	else:
		_info_soft.text = tr("%d nodos. Se separa %s px como mucho.") % [after, String.num(err, 2)]
	Preview.on(_canvas()).show_shapes(shapes, old)

func _preview_offset() -> void:
	var sel := _selected()
	_btn_make.disabled = sel.is_empty() or is_zero_approx(_dist.value)
	_btn_live.disabled = _btn_make.disabled
	if sel.is_empty():
		_info_off.text = tr("Selecciona una figura o un trazado.")
		_clear()
		return
	var shapes: Array = []
	var nodes := 0
	for n in sel:
		var got := Geometry.offset_of(n, _offset_distance(), _offset_opts())
		for c in got["curves"]:
			shapes.append([c, got["closed"]])
			nodes += c.point_count
	_btn_make.disabled = _btn_make.disabled or shapes.is_empty()
	_info_off.text = tr("A esta distancia no queda nada: baja la distancia.") if shapes.is_empty() else tr("Contorno nuevo: %d nodos.") % nodes
	Preview.on(_canvas()).show_shapes(shapes)

# ── aplicar ──────────────────────────────────────────────────────────────────
func _api():
	var pm := get_node_or_null("/root/PluginManager")
	return pm.api if pm else null

func _apply_simplify() -> void:
	var api = _api()
	var paths := _paths()
	if api == null or paths.is_empty():
		return
	var c := _canvas()
	if c and c.current_tool is NodeSelectionTool:
		c.current_tool.selected_nodes.clear()   # los números de nodo cambian
	var removed: int = api.simplify_path(paths, _tol.value, _simplify_opts())
	_notice(tr("Simplificado: %d nodos menos.") % removed if removed > 0 else tr("Este trazado ya no tiene nodos de sobra."))
	show_tab("")

func _apply_smooth() -> void:
	var api = _api()
	var list := _smoothables()
	if api == null or list.is_empty():
		return
	var c := _canvas()
	if c and c.current_tool is NodeSelectionTool:
		c.current_tool.selected_nodes.clear()   # los números de nodo cambian
	var changed: int = api.smooth_path(list, _amount.value, _smooth_opts())
	_notice(tr("Trazado suavizado.") if changed > 0 else tr("La línea ya es lisa con este ajuste."))
	show_tab("")

func _make_offset() -> void:
	var api = _api()
	if api == null:
		return
	var made: Array = api.offset_path(_selected(), _offset_distance(), _offset_opts())
	if not made.is_empty():
		_notice(tr("Contorno creado."))
	show_tab("")

func _live_offset() -> void:
	var api = _api()
	if api == null:
		return
	var o := _offset_opts()
	api.begin("Desplazar en vivo")
	for n in _selected():
		api.add_path_effect(n, "Offset Path", {"distance": _offset_distance(), "join": o["join"], "miter": o["miter"], "side": o["side"], "cap": o["cap"]})
	api.end()
	var ic := get_node_or_null("/root/InspectorCore")
	if ic:
		ic.refresh()   # el panel Efectos, si está abierto, enseña ya la tarjeta
	_notice(tr("Desplazado en vivo: cámbialo en el panel Efectos."))
	show_tab("")

func _notice(text: String) -> void:
	var un := get_node_or_null("/root/UserNotices")
	if un and un.has_method("show_notice"):
		un.show_notice("info", text)

func style() -> void:
	for l in _texts:
		TPS.style_text(l)
	for l in [_info, _info_soft, _info_off]:
		TPS.style_muted(l)
	for b in [_btn_apply, _btn_soft, _btn_make, _btn_live]:
		TPS.style_action(b)
	for id in _tabs:
		TPS.style_tool(_tabs[id])
	_refresh_rows()
