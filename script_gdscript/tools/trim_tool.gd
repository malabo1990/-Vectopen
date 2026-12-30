# =============================================================================
# RUTA: res://script_gdscript/tools/trim_tool.gd
# RECORTAR (recorte inteligente): al pasar por encima se marca en rojo el tramo
# entre dos cruces; un clic lo quita y arrastrando se quitan todos los que se
# tocan. Lo demás se queda y las puntas que coinciden se unen solas.
#   Esc: cancelar / volver a Mover · un paso de deshacer por gesto.
# Trabaja con todo lo de la página (los demás trazados son los que cortan).
# Los cruces se calculan solo donde está el ratón y se guardan hasta que
# cambie el documento.
# =============================================================================
extends "res://script_gdscript/tools/path_edit_tool.gd"

const Trim = preload("res://script_gdscript/shapes/paths/path_trim.gd")
const Settings = preload("res://script_gdscript/shapes/paths/path_settings.gd")

const REACH := 10.0   # px de pantalla
const RED := Color(0.92, 0.2, 0.25, 0.95)

var _items: Array = []     # [objeto, caja]
var _strands := {}         # objeto → hebras
var _secs := {}            # [objeto, contorno] → tramos
var _stale := true
var _hover: Array = []     # [hebra, tramo]
var _marks := {}           # [objeto, contorno] → [hebra, tramos, índices]
var _lines: Array = []     # lo que se pinta en rojo (global)

func _init() -> void:
	super._init("trim")

func get_class_name() -> String:
	return "TrimTool"

func activate() -> void:
	super.activate()
	_forget()
	var hm := get_node_or_null("/root/HistoryManager") if is_inside_tree() else null
	if hm and not hm.history_changed.is_connected(_on_history):
		hm.history_changed.connect(_on_history)

func deactivate() -> void:
	var hm := get_node_or_null("/root/HistoryManager") if is_inside_tree() else null
	if hm and hm.history_changed.is_connected(_on_history):
		hm.history_changed.disconnect(_on_history)
	_forget()
	super.deactivate()

func _on_history(_u: bool, _r: bool, _un: String, _rn: String) -> void:
	_forget()

func _forget() -> void:
	_stale = true
	_items = []
	_strands = {}
	_secs = {}
	_hover = []
	_marks = {}
	_lines = []

# ── hebras y tramos, solo los que hacen falta ────────────────────────────────
func _refresh() -> void:
	if not _stale:
		return
	_stale = false
	var api = _api()
	var ab: Node = api.artboard() if api else null
	var all: Array = []
	if ab:
		_collect(ab, all)
	_items = all.map(func(n: Node2D) -> Array: return [n, Trim.rough_box(n)])

func _strands_of(n: Node2D) -> Array:
	if not _strands.has(n):
		_strands[n] = Trim.strands_of(n)
	return _strands[n]

## Hebras de los objetos cuya caja toca `box`.
func _near(box: Rect2) -> Array:
	_refresh()
	var out: Array = []
	for it in _items:
		if is_instance_valid(it[0]) and (it[1] as Rect2).grow(1.0).intersects(box.grow(1.0)):
			out.append_array(_strands_of(it[0]))
	return out

func _sections(st: Dictionary) -> Array:
	var key := [st["node"], st["ring"]]
	if not _secs.has(key):
		_secs[key] = Trim.sections(st, Trim.cuts(st, _near(st["box"])))
	return _secs[key]

## Tramo bajo `gm`: [hebra, índice], o [] si no hay ninguno cerca.
func _at(gm: Vector2) -> Array:
	var tol := REACH / _zoom()
	var best: Array = []
	var bd := tol
	var pool := _near(Rect2(gm, Vector2.ZERO).grow(tol))
	pool.reverse()   # a igual distancia, el de encima
	for st in pool:
		if (st["box"] as Rect2).grow(tol).has_point(gm):
			var c := Trim.X.closest(st, gm)
			if c["d"] < bd:
				bd = c["d"]
				best = [st, c["s"]]
	if best.is_empty():
		return []
	return [best[0], Trim.section_at(best[0], _sections(best[0]), best[1])]

func _mark(st: Dictionary, i: int) -> void:
	var key := [st["node"], st["ring"]]
	if not _marks.has(key):
		_marks[key] = [st, _sections(st), []]
	if not i in _marks[key][2]:
		_marks[key][2].append(i)
		_lines.append(_line_of(st, i))

func _line_of(st: Dictionary, i: int) -> PackedVector2Array:
	var sec: Array = _sections(st)[i]
	return Trim.X.strand(Trim.X.piece(st, sec[0], sec[1]), false, 0.25 / _zoom())["pts"]

# ── ratón ────────────────────────────────────────────────────────────────────
func handle_input(event: InputEvent) -> bool:
	if event is InputEventMouse and "is_mouse_over_ui" in GlobalUI and GlobalUI.is_mouse_over_ui and not _drag:
		if not _hover.is_empty():
			_hover = []
			canvas.queue_redraw()
		return false
	if event is InputEventKey:
		if event.pressed and event.keycode == KEY_ESCAPE and _drag:
			_marks = {}
			_lines = []
		return super.handle_input(event)
	if not (event is InputEventMouse):
		return false
	var gm: Vector2 = canvas.get_canvas_transform().affine_inverse() * (event as InputEventMouse).position
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_drag = true
			_pts = PackedVector2Array([gm])
			_marks = {}
			_lines = []
			var hit := _at(gm)
			if not hit.is_empty():
				_mark(hit[0], hit[1])
		elif _drag:
			_drag = false
			_cut()
		canvas.queue_redraw()
		return true
	if event is InputEventMouseMotion:
		if _drag:
			if _pts[_pts.size() - 1].distance_to(gm) * _zoom() >= 2.0:
				_sweep(PackedVector2Array([_pts[_pts.size() - 1], gm]))
				_pts.append(gm)
				canvas.queue_redraw()
			return true
		var was := _hover
		_hover = _at(gm)
		if was.size() != _hover.size() or not _hover.is_empty() and (not is_same(was[0], _hover[0]) or was[1] != _hover[1]):
			_lines = [_line_of(_hover[0], _hover[1])] if not _hover.is_empty() else []
			Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if not _hover.is_empty() else Input.CURSOR_CROSS)
			canvas.queue_redraw()
	return false

## Marca los tramos que cruza un trocito del gesto.
func _sweep(bit: PackedVector2Array) -> void:
	var ls := Trim.X.strand_of_points(bit, false)
	for st in _near(ls["box"]):
		if (st["box"] as Rect2).grow(1.0).intersects((ls["box"] as Rect2).grow(1.0)):
			for h in Trim.X.find(st, ls):
				_mark(st, Trim.section_at(st, _sections(st), h["s"]))

func _cut() -> void:
	var picks: Array = _marks.values()
	_marks = {}
	_lines = []
	_pts = PackedVector2Array()
	var api = _api()
	if picks.is_empty() or api == null:
		return
	var box: Rect2 = picks[0][0]["box"]
	for p in picks:
		box = box.merge(p[0]["box"])
	var pool := _near(box)
	api.apply_trim(Trim.without(picks, pool, Settings.value("trim_join")))
	_forget()

func draw_preview(c: Node2D) -> void:
	if not is_instance_valid(c):
		return
	var inv := c.get_global_transform().affine_inverse()
	var z := _zoom()
	for l in _lines:
		if l.size() >= 2:
			var p: PackedVector2Array = inv * (l as PackedVector2Array)
			c.draw_polyline(p, Color(1, 1, 1, 0.9), 6.0 / z, true)   # que se vea sobre cualquier color
			c.draw_polyline(p, RED, 3.2 / z, true)
	if _drag and _pts.size() >= 2:
		c.draw_polyline(inv * _pts, Color(RED, 0.55), 1.4 / z, true)
