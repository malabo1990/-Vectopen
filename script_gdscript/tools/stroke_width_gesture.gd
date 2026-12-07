# =============================================================================
# RUTA: res://script_gdscript/tools/stroke_width_gesture.gd
# Mayús + arrastrar SOBRE un polígono / figura / trazado Bézier SELECCIONADO
# (con las herramientas de figura, Bézier, pluma o nodos) = cambiar su GROSOR
# DE TRAZO en tiempo real, como el pincel: proporcional, derecha / arriba =
# más grueso, izquierda / abajo = más fino. Un solo paso de deshacer al soltar.
# Mayús + arrastrar FUERA de la selección sigue dibujando proporcional.
#
# GROSOR POR NODO (0.2.6): con la herramienta de nodos y NODOS seleccionados,
# Mayús (o Ctrl+Mayús) + arrastrar cambia el grosor SOLO en esos nodos: se
# escriben puntos del perfil de grosor en su posición a lo largo del trazo;
# si algún nodo supera el grosor general, se reescala todo para que el resto
# no cambie. Un solo paso de deshacer (perfil + grosor).
# =============================================================================
extends RefCounted

const RATE := 1.03
## Grosor por nodo: más fino (≈1,2 % por píxel), se ajusta con precisión.
const NODE_RATE := 1.012
const MAX_W := 500.0
## Herramientas en las que vale el gesto (Mover usa Mayús para restringir).
const TOOLS := ["CircleTool.gd", "PentagonTool.gd", "StarTool.gd", "Star4Tool.gd", "Star5Tool.gd",
	"TriangleTool.gd", "WaterDropTool.gd", "beziertool.gd", "PenTool.gd", "NodeSelectionTool.gd"]

var canvas: Node2D
var active := false
var _start := Vector2.ZERO
var _before := {}   # nodo → grosor inicial
var _label: Label = null
# grosor por nodo
var _node_mode := false
var _np_path: Node2D = null
var _np_base_abs: PackedFloat32Array   # grosor absoluto en cada punto del perfil
var _np_ts: PackedFloat32Array         # posiciones t de los puntos del perfil
var _np_sel: PackedInt32Array          # índices (en _np_ts) que se cambian
var _np_before := {}

func _init(cv: Node2D) -> void:
	canvas = cv

static func width_for(start: float, d: float) -> float:
	return clampf(maxf(start, 0.5) * pow(RATE, d) + d * 0.05, 0.0, MAX_W)

func _ic() -> Node:
	return canvas.get_node_or_null("/root/InspectorCore")

func _tool_ok() -> bool:
	var t = canvas.current_tool
	return t != null and t.get_script() != null and String(t.get_script().resource_path).get_file() in TOOLS

## Caja global (con margen) de una figura o trazado.
static func grect(n: Node2D, pad: float) -> Rect2:
	var pts := PackedVector2Array()
	if n is Path2D and (n as Path2D).curve:
		pts = (n as Path2D).curve.get_baked_points()
	elif n.has_method("get_effect_points"):
		pts = n.get_effect_points()
	if pts.is_empty():
		return Rect2()
	var r := Rect2(n.global_transform * pts[0], Vector2.ZERO)
	for q in pts:
		r = r.expand(n.global_transform * q)
	var sw := float(n.get("stroke_width")) if "stroke_width" in n else 0.0
	return r.grow(pad + sw * 0.5 * n.global_transform.get_scale().x)

# ── GROSOR EN ESTE PUNTO (herramienta de nodos) ─────────────────────────────
# Con la herramienta de nodos, el ratón SOBRE el trazo del trazado / figura
# seleccionado muestra «Mayús + arrastrar: grosor aquí»; Mayús + arrastrar ahí
# cambia el ancho EXACTAMENTE en ese punto (width_engine.gd; Alt = un lado).
var _we = null
var _we_active := false
var _we_mouse := Vector2.INF

func _node_tool() -> bool:
	var t = canvas.current_tool
	return t != null and t.get_script() != null and String(t.get_script().resource_path).get_file() == "NodeSelectionTool.gd"

func _nodes_selected() -> bool:
	var t = canvas.current_tool
	return t != null and "selected_nodes" in t and not (t.selected_nodes as Array).is_empty()

func _we_targets() -> Array:
	var out: Array = []
	var t = canvas.current_tool
	var ep = t.get("edit_path") if t else null
	if is_instance_valid(ep):
		# nodos de un PINCEL: se edita con un trazado auxiliar; el ancho es
		# del pincel
		if ep.has_meta("proxy_for"):
			var ln = load("res://script_gdscript/tools/brush_node_proxy.gd").line_of(ep)
			if is_instance_valid(ln):
				ep = ln
		out.append(ep)
	var ic := _ic()
	if ic:
		for s in ic.selection():
			if not out.has(s):
				out.append(s)
	return out

func _engine():
	if _we == null:
		_we = load("res://script_gdscript/tools/width_engine.gd").new(canvas)
	return _we

func _overlay_redraw() -> void:
	var ov = canvas.get("_tool_overlay")
	if is_instance_valid(ov):
		ov.queue_redraw()

## Dibujo del lienzo (capa de herramientas): puntos de ancho y aviso.
func draw_overlay(c: CanvasItem) -> void:
	if _we != null and (_we_active or not _we.hover.is_empty()) and _node_tool():
		_we.draw(c, _we_mouse)

func _we_handle(event: InputEvent) -> int:
	# 1 = consumido, 0 = no es nuestro
	if not _node_tool():
		if _we != null and not _we.hover.is_empty():
			_we.hover = {}
			_we.hint = ""
			_overlay_redraw()
		return 0
	var gm: Vector2 = canvas.get_canvas_transform().affine_inverse() * (event as InputEventMouse).position
	_we_mouse = gm
	if event is InputEventMouseMotion:
		if _we_active:
			_engine().update(gm)
			_overlay_redraw()
			return 1
		if (event as InputEventMouseMotion).button_mask == 0:
			var eng = _engine()
			var on: bool = eng.update_hover(gm, _we_targets(), true)
			if not on:
				eng.hint = ""
			elif _nodes_selected():
				eng.hint = TranslationServer.translate("Mayús + arrastrar: grosor de los nodos seleccionados")
			else:
				eng.hint = TranslationServer.translate("Mayús + arrastrar: grosor aquí · Mayús+Alt: un lado")
			_overlay_redraw()
		return 0
	var mb := event as InputEventMouseButton
	if mb.button_index != MOUSE_BUTTON_LEFT:
		return 0
	if mb.pressed and mb.shift_pressed and not mb.ctrl_pressed and not _we_active:
		var t = canvas.current_tool
		if t != null and t.has_method("wants_shift_press") and t.wants_shift_press(gm):
			return 0   # Mayús+clic sobre un nodo: selección múltiple
		if _nodes_selected():
			return 0   # con nodos seleccionados: grosor de ESOS nodos (modo de siempre)
		if _engine().begin(gm, mb.alt_pressed, _we_targets(), true):
			_we_active = true
			Input.set_default_cursor_shape(Input.CURSOR_HSIZE)
			_overlay_redraw()
			return 1
		return 0
	if not mb.pressed and _we_active:
		_we_active = false
		_engine().end()
		Input.set_default_cursor_shape(Input.CURSOR_ARROW)
		_overlay_redraw()
		return 1
	return 0

## true = el evento es del gesto (el lienzo no lo pasa a la herramienta).
func handle(event: InputEvent) -> bool:
	if event is InputEventMouse and not active and _we_handle(event) == 1:
		return true
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and event.shift_pressed and not event.alt_pressed and not active:
			if _try_begin_nodes(event):
				return true
			if not event.ctrl_pressed:
				return _try_begin(event)
		if not event.pressed and active:
			_end()
			return true
	elif event is InputEventMouseMotion and active and _node_mode:
		var dn: float = (event.position.x - _start.x) + (_start.y - event.position.y)
		_apply_nodes(dn)
		return true
	elif event is InputEventMouseMotion and active:
		var d: float = (event.position.x - _start.x) + (_start.y - event.position.y)
		var ic := _ic()
		var w_show := 0.0
		for s in _before:
			if is_instance_valid(s):
				var w := width_for(float(_before[s]), d)
				ic._write(s, "stroke_width", w)
				w_show = w
		ic.post_write_live(false)
		_show(event.position, w_show)
		return true
	return false

func _try_begin(event: InputEventMouseButton) -> bool:
	if not _tool_ok():
		return false
	var ic := _ic()
	if ic == null:
		return false
	var gm: Vector2 = canvas.get_canvas_transform().affine_inverse() * event.position
	# Mayús+clic sobre un nodo / tirador: es para la herramienta (selección
	# múltiple de nodos), no para el grosor.
	var t = canvas.current_tool
	if t != null and t.has_method("wants_shift_press") and t.wants_shift_press(gm):
		return false
	var zoom: float = maxf(canvas.get_canvas_transform().get_scale().x, 0.001)
	var hit := false
	var cand := {}
	for s in ic.selection():
		if s is Node2D and "stroke_width" in s and not s.has_meta("table"):
			cand[s] = float(s.get("stroke_width"))
			if grect(s, 8.0 / zoom).has_point(gm):
				hit = true
	if not hit:
		return false
	_before = cand
	_start = event.position
	active = true
	Input.set_default_cursor_shape(Input.CURSOR_HSIZE)
	return true

## t (0..1, por longitud) de cada nodo del trazado, como lo dibuja el perfil
## (en un trazado cerrado el tramo de cierre cuenta y el nodo 0 vale 0 y 1).
static func node_ts(path: Node2D) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var curve: Curve2D = path.curve
	if curve == null or curve.point_count < 2:
		return out
	var closed: bool = bool(path.closed) if "closed" in path else false
	var open_len := curve.get_baked_length()
	var close_len := 0.0
	if closed:
		var a := curve.get_point_position(curve.point_count - 1)
		var b := curve.get_point_position(0)
		var c1 := a + curve.get_point_out(curve.point_count - 1)
		var c2 := b + curve.get_point_in(0)
		var prev := a
		for k in range(1, 17):
			var u := k / 16.0
			var q := a.bezier_interpolate(c1, c2, b, u)
			close_len += q.distance_to(prev)
			prev = q
	var total := maxf(open_len + close_len, 0.0001)
	for i in curve.point_count:
		var off := 0.0 if i == 0 else curve.get_closest_offset(curve.get_point_position(i))
		out.append(clampf(off / total, 0.0, 1.0))
	return out

func _try_begin_nodes(event: InputEventMouseButton) -> bool:
	var t = canvas.current_tool
	if t == null or t.get_script() == null or String(t.get_script().resource_path).get_file() != "NodeSelectionTool.gd":
		return false
	if not ("selected_nodes" in t) or (t.selected_nodes as Array).is_empty():
		return false
	var path = t.get("edit_path")
	if not is_instance_valid(path) or not ("stroke_profile" in path) or not ("stroke_width" in path):
		return false
	var gm: Vector2 = canvas.get_canvas_transform().affine_inverse() * event.position
	if t.has_method("wants_shift_press") and t.wants_shift_press(gm):
		return false   # Mayús+clic sobre un nodo: selección múltiple
	var ts := node_ts(path)
	if ts.is_empty():
		return false
	var SP = load("res://script_gdscript/shapes/stroke_profile.gd")
	var prof: PackedVector2Array = SP.normalize(path.stroke_profile)
	var sw := maxf(float(path.stroke_width), 0.01)
	# puntos del perfil = los existentes + uno en cada nodo (con su valor actual)
	var pts := {}
	for q in prof:
		pts[snappedf(q.x, 0.0001)] = q.y
	var closed: bool = bool(path.closed) if "closed" in path else false
	var all_t := Array(ts)
	if closed:
		all_t.append(1.0)
	else:
		all_t.append(0.0)
		all_t.append(1.0)
	for tt in all_t:
		var key := snappedf(float(tt), 0.0001)
		if not pts.has(key):
			pts[key] = SP.sample(prof, float(tt)) if prof.size() >= 2 else 1.0
	var keys := pts.keys()
	keys.sort()
	_np_ts = PackedFloat32Array()
	_np_base_abs = PackedFloat32Array()
	for k in keys:
		_np_ts.append(float(k))
		_np_base_abs.append(float(pts[k]) * sw)
	_np_sel = PackedInt32Array()
	for ni in t.selected_nodes:
		var want := snappedf(ts[int(ni)], 0.0001)
		for j in _np_ts.size():
			if is_equal_approx(_np_ts[j], want):
				_np_sel.append(j)
		if closed and int(ni) == 0:
			_np_sel.append(_np_ts.size() - 1)   # el nodo 0 también es t = 1
	if _np_sel.is_empty():
		return false
	_np_path = path
	_np_before = {"stroke_profile": {path: PackedVector2Array(prof)}, "stroke_width": {path: float(path.stroke_width)}}
	_node_mode = true
	_start = event.position
	active = true
	Input.set_default_cursor_shape(Input.CURSOR_HSIZE)
	return true

func _apply_nodes(d: float) -> void:
	if not is_instance_valid(_np_path):
		return
	var absw := _np_base_abs.duplicate()
	var shown := 0.0
	for j in _np_sel:
		absw[j] = clampf(maxf(_np_base_abs[j], 0.2) * pow(NODE_RATE, d), 0.0, MAX_W)
		shown = absw[j]
	var mx := 0.01
	for w in absw:
		mx = maxf(mx, w)
	var prof := PackedVector2Array()
	for j in _np_ts.size():
		prof.append(Vector2(_np_ts[j], clampf(absw[j] / mx, 0.0, 1.0)))
	var ic := _ic()
	ic._write(_np_path, "stroke_width", mx)
	ic._write(_np_path, "stroke_profile", prof)
	ic.post_write_live(false)
	_show(canvas.get_viewport().get_mouse_position() if canvas.get_viewport() else _start, shown, true)

func _end() -> void:
	if _node_mode:
		_node_mode = false
		active = false
		Input.set_default_cursor_shape(Input.CURSOR_ARROW)
		var ic0 := _ic()
		if ic0 and is_instance_valid(_np_path):
			ic0.commit_live_multi(_np_before, "Grosor en los nodos")
			ic0.post_write_live(true)
		_np_path = null
		_np_before = {}
		if is_instance_valid(_label):
			_label.get_parent().queue_free()
		_label = null
		return
	active = false
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	var ic := _ic()
	if ic and not _before.is_empty():
		ic.commit_live("stroke_width", _before)
		ic.post_write_live(true)
	_before = {}
	if is_instance_valid(_label):
		_label.get_parent().queue_free()
	_label = null

func _show(at: Vector2, w: float, at_nodes: bool = false) -> void:
	if not is_instance_valid(_label):
		var layer := CanvasLayer.new()
		layer.layer = 120
		_label = Label.new()
		_label.add_theme_color_override("font_color", Color.WHITE)
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.1, 0.45, 0.95, 0.92)
		sb.set_corner_radius_all(4)
		sb.content_margin_left = 6
		sb.content_margin_right = 6
		sb.content_margin_top = 2
		sb.content_margin_bottom = 2
		_label.add_theme_stylebox_override("normal", sb)
		layer.add_child(_label)
		canvas.add_child(layer)
	var num := (String.num(w, 2) if w < 10.0 else String.num(w, 1))
	_label.text = (tr("Grosor en los nodos: %s px") if at_nodes else tr("Grosor %s px")) % num
	_label.position = at + Vector2(16, -30)
