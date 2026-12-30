# =============================================================================
# RUTA: res://script_gdscript/tools/smart_fill_tool.gd
# RELLENO INTELIGENTE (cubo, tecla K): pinta cualquier zona cerrada por líneas,
# cruces y huecos pequeños, sin tocar el dibujo.
#   Clic: pinta la zona (o cambia la pintura de la que ya está pintada)
#   Arrastrar: pinta todas por las que se pasa, en un solo paso
#   Alt: quita el relleno · Esc: cancelar / volver a Mover
# Con «Ver las zonas» se tiñen las que faltan y se marcan los huecos que se
# saltan. El mapa de la página se hace una vez y vale mientras no cambien las
# líneas: rellenar cien zonas seguidas no lo rehace.
# =============================================================================
extends "res://script_gdscript/tools/path_edit_tool.gd"

const S = preload("res://script_gdscript/shapes/fill/smart_fill.gd")
const Settings = preload("res://script_gdscript/shapes/paths/path_settings.gd")
const Extrude = preload("res://script_gdscript/shapes/extrude3d.gd")

signal map_changed

const INK := Color(0.08, 0.09, 0.11, 0.95)
const PAPER := Color(1, 1, 1, 0.95)
const CRUMB := 12.0          # px² de pantalla: arrastrando no se pintan migas

var _map := {}
var _sig := 0                # líneas y ajustes con los que se hizo
var _stale := true
var _hover := -1
var _marks: Array = []       # zonas del gesto, en orden
var _wipe := false           # Alt: quitar
var _turn := 0               # siguiente color con «Varios colores»
var _tint := {}              # malla de todas las zonas, ya teñidas
var _seen := {}              # zona → malla
var _queue: Array = []       # trazos por preparar, unos pocos en cada fotograma
var _warming := false        # y después, sus cruces

func _init() -> void:
	super._init("smartfill")

func get_class_name() -> String:
	return "SmartFillTool"

func activate() -> void:
	super.activate()
	forget()
	_prepare()   # antes de abrir el panel, que ya pregunta por las zonas
	var cc := get_node_or_null("/root/ColorCore") if is_inside_tree() else null
	if cc:   # el color que se elija es el del relleno, aunque no haya nada elegido
		cc.tool_target = "fill"
		# lo último elegido podía ser una línea, sin relleno: se pintaría de nada
		var ink: Color = cc.fill_color if cc.fill_color.a > 0.02 else Settings.value("fill_ink")
		cc.show_color(ink, "fill")
		if not cc.color_picked.is_connected(_on_color):
			cc.color_picked.connect(_on_color)
	var sm := get_node_or_null("/root/SelectionManager") if is_inside_tree() else null
	if sm and sm.has_method("clear"):
		sm.clear()
	var hm := get_node_or_null("/root/HistoryManager") if is_inside_tree() else null
	if hm and not hm.history_changed.is_connected(_on_history):
		hm.history_changed.connect(_on_history)
	var ge := get_node_or_null("/root/GlobalEvents") if is_inside_tree() else null
	if ge and ge.has_signal("request_tool_panel"):
		ge.emit_safe("request_tool_panel", "smartfill")

## Un dibujo con cientos de trazos de pincel tarda en prepararse la primera
## vez: se hace por turnos, para que al coger el cubo no se pare la app.
func _prepare() -> void:
	var api = _api()
	var page: Node2D = api.artboard() if api else null
	_queue = S.Src.of_page(page)["lines"] if page else []
	_warming = _queue.size() > 40
	if not _warming:
		_queue = []
	set_process(_warming)

func _process(_d: float) -> void:
	var t := Time.get_ticks_usec()
	while not _queue.is_empty() and Time.get_ticks_usec() - t < 8000:
		var n = _queue.pop_back()
		if is_instance_valid(n) and n.is_inside_tree():
			S.Src.strands_of(n)
	if not _queue.is_empty():
		return
	var api = _api()
	var page: Node2D = api.artboard() if api else null
	if page == null or S.Map.warm(S.Src.strands(S.Src.of_page(page)["lines"]), t + 12000):
		_ready_now()
		_redraw()
		map_changed.emit()

## Un clic no espera: lo que falte se calcula de golpe.
func _ready_now() -> void:
	_queue = []
	_warming = false
	set_process(false)

func is_preparing() -> bool:
	return _warming

func deactivate() -> void:
	_ready_now()
	var hm := get_node_or_null("/root/HistoryManager") if is_inside_tree() else null
	if hm and hm.history_changed.is_connected(_on_history):
		hm.history_changed.disconnect(_on_history)
	var cc := get_node_or_null("/root/ColorCore") if is_inside_tree() else null
	if cc and cc.color_picked.is_connected(_on_color):
		cc.color_picked.disconnect(_on_color)
	if cc and cc.tool_target == "fill":
		cc.release_tool_target()
	forget()
	super.deactivate()

func _on_history(_u: bool, _r: bool, _un: String, _rn: String) -> void:
	_stale = true
	_tint = {}
	_redraw.call_deferred()

func _on_color(c: Color, target: String) -> void:
	if target == "fill" and c.a > 0.02:
		Settings.store("fill_ink", c)

func forget() -> void:
	_map = {}
	_sig = 0
	_stale = true
	_hover = -1
	_marks = []
	_tint = {}
	_seen = {}

## Los ajustes han cambiado en el panel.
func refresh() -> void:
	_stale = true
	_tint = {}
	_redraw()

func _redraw() -> void:
	if is_instance_valid(canvas):
		canvas.queue_redraw()

# ── mapa ─────────────────────────────────────────────────────────────────────
## Ajustes de detección: con «px de pantalla», según el zoom de ahora.
func options() -> Dictionary:
	var m := String(Settings.value("fill_mode"))
	var gap := float(Settings.value("fill_gap"))
	if Settings.value("fill_screen") and m != "auto" and m != "exact":
		return {"mode": "custom", "gap": snappedf((gap if m == "custom" else float(S.Map.Gaps.MODES[m])) / _zoom(), 0.01)}
	return {"mode": m, "gap": gap}

func map() -> Dictionary:
	var api = _api()
	var page: Node2D = api.artboard() if api else null
	if page == null:
		return {}
	var opts := options()
	if not _stale and not _map.is_empty() and _map["page"] == page and _map["opts"] == opts:
		return _map
	_stale = false
	var parts: Dictionary = S.Src.of_page(page)
	var h: Array = [opts, page.get_instance_id()]
	for n in parts["lines"]:
		h.append_array([n.get_instance_id(), S.Src.shape_key(n), n.global_transform])
	var sig := hash(h)
	if sig == _sig and not _map.is_empty():   # solo cambiaron colores o rellenos
		_map["covers"] = parts["covers"]
		_map.erase("cover_boxes")
		_map.erase("boxes")
		_map["opts"] = opts
		return _map
	_sig = sig
	_map = S.map_of(page, opts)
	_map["opts"] = opts
	_hover = -1
	_tint = {}
	_seen = {}
	map_changed.emit.call_deferred()
	return _map

func region_at(gm: Vector2) -> int:
	var m := map()
	return S.Map.face_at(m, gm, 3.0 / _zoom()) if not m.is_empty() else -1

# ── pintura ──────────────────────────────────────────────────────────────────
## La pintura elegida en el panel, para la zona número `turn` del gesto.
func paint(turn: int = 0) -> Dictionary:
	return paint_for(String(Settings.value("fill_kind")), turn)

static func paint_for(kind: String, turn: int = 0) -> Dictionary:
	var cc := (Engine.get_main_loop() as SceneTree).root.get_node_or_null("ColorCore")
	var base: Color = cc.fill_color if cc else Color.WHITE
	match kind:
		"gradient":
			var a: Color = Settings.value("fill_from")
			var b: Color = Settings.value("fill_to")
			var type := String(Settings.value("fill_grad"))
			var turnv := deg_to_rad(float(Settings.value("fill_angle")))
			var arm := Vector2.from_angle(turnv) * 0.5
			var mid := Vector2(0.5, 0.5)
			return {"type": type, "angle": turnv, "stops": [[0.0, a], [1.0, b]],
				"p0": mid - arm if type == "linear" else mid, "p1": mid + arm}
		"pattern":
			return {"type": "pattern", "id": String(Settings.value("fill_pattern")), "params": {"scale": float(Settings.value("fill_scale")) / 100.0}, "color": Color(base, 1.0)}
		"palette":
			var list := palette()
			return {"type": "solid", "color": list[posmod(turn, list.size())]}
	return {"type": "solid", "color": base}

## Los colores de «Varios»: armonía del color de relleno.
static func palette() -> Array:
	var cc := (Engine.get_main_loop() as SceneTree).root.get_node_or_null("ColorCore")
	if cc == null:
		return [Color.WHITE]
	var c: Color = cc.fill_color
	if c.s < 0.08:   # de un gris no sale ninguna armonía
		c = Color.from_hsv(0.36, 0.5, 0.75)
	var out: Array = []
	for k in cc.harmony(c, String(Settings.value("fill_harmony"))):
		out.append(k)
	if out.size() < 5:   # y sus tonos claros, para que haya cinco
		for k in out.duplicate():
			if out.size() < 6:
				out.append(Color.from_hsv(k.h, k.s * 0.5, minf(k.v * 1.15, 1.0), k.a))
	return out

func _sample(turn: int) -> Color:
	var p := paint(turn)
	if p.has("stops"):
		return (p["stops"][0][1] as Color).lerp(p["stops"][1][1], 0.5)
	return p.get("color", Color.GRAY)

# ── ratón ────────────────────────────────────────────────────────────────────
func handle_input(event: InputEvent) -> bool:
	if event is InputEventMouse and "is_mouse_over_ui" in GlobalUI and GlobalUI.is_mouse_over_ui and not _drag:
		if _hover >= 0:
			_hover = -1
			_redraw()
		return false
	if event is InputEventKey:
		if event.keycode == KEY_ALT:
			_redraw()
			return false
		if event.pressed and event.keycode == KEY_ESCAPE and _drag:
			_marks = []
		return super.handle_input(event)
	if not (event is InputEventMouse):
		return false
	var gm: Vector2 = canvas.get_canvas_transform().affine_inverse() * (event as InputEventMouse).position
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_ready_now()
			_drag = true
			_wipe = event.alt_pressed
			_pts = PackedVector2Array([gm])
			_marks = []
			_mark(region_at(gm))
			_hover = -1
		elif _drag:
			_drag = false
			_finish()
			_hover = region_at(gm)
		_redraw()
		return true
	if event is InputEventMouseMotion:
		if _drag:
			var last := _pts[_pts.size() - 1]
			var far := last.distance_to(gm) * _zoom()
			if far >= 2.0:
				var steps := clampi(ceili(far / 4.0), 1, 200)
				for k in range(1, steps + 1):
					_mark(region_at(last.lerp(gm, float(k) / steps)), true)
				_pts.append(gm)
			return true
		var at := region_at(gm) if not is_preparing() else -1
		if at != _hover:
			_hover = at
			Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if at >= 0 else Input.CURSOR_CROSS)
			_redraw()
	return false

func _mark(i: int, sweeping: bool = false) -> void:
	if i < 0 or i in _marks:
		return
	if sweeping and float(_map["faces"][i]["area"]) * _zoom() * _zoom() < CRUMB:
		return
	_marks.append(i)
	_redraw()

func _finish() -> void:
	var picks := _marks
	_marks = []
	_pts = PackedVector2Array()
	var api = _api()
	if api == null:
		return
	if picks.is_empty():
		_say(tr("Aquí no hay ninguna zona cerrada. Si la línea tiene un hueco, sube la tolerancia en el panel."))
		return
	if _wipe:
		wipe(picks)
		return
	var m := map()
	var paints: Array = range(picks.size()).map(func(k: int) -> Dictionary: return paint(_turn + k))
	_turn += picks.size()
	api.smart_fill(picks, paints, {"map": m})

## Quita los rellenos de esas zonas.
func wipe(picks: Array) -> int:
	var m := map()
	var gone: Array = []
	for i in picks:
		var g := S.fill_on(m, i)
		if g and not g in gone:
			gone.append(g)
	if not gone.is_empty():
		_api().delete(gone)
	return gone.size()

## Todas las zonas de la página (las ya pintadas se quedan como están).
func fill_all() -> int:
	var api = _api()
	var m := map()
	if api == null or m.is_empty():
		return 0
	var kind := String(Settings.value("fill_kind"))
	var n: int = palette().size() if kind == "palette" else 1
	var list: Array = range(n).map(func(k: int) -> Dictionary: return paint(k))
	return (api.smart_fill("all", list, {"map": m, "keep": true}) as Array).size()

func _say(msg: String) -> void:
	var un := get_node_or_null("/root/UserNotices") if is_inside_tree() else null
	if un and un.has_method("show_notice"):
		un.show_notice("info", msg)

# ── dibujo ───────────────────────────────────────────────────────────────────
func _mesh(i: int) -> Dictionary:
	if not _seen.has(i):
		var f: Dictionary = _map["faces"][i]
		_seen[i] = Extrude._triangulate([f["outer"]] + f["holes"])
	return _seen[i]

func _area_of(c: Node2D, i: int, col: Color, inv: Transform2D) -> void:
	var m := _mesh(i)
	if (m["indices"] as PackedInt32Array).size() >= 3:
		RenderingServer.canvas_item_add_triangle_array(c.get_canvas_item(), m["indices"], inv * (m["points"] as PackedVector2Array), PackedColorArray([col]))

## Tono suave y distinto para cada zona sin pintar.
func _tint_all() -> void:
	var pts := PackedVector2Array()
	var idx := PackedInt32Array()
	var cols := PackedColorArray()
	for i in S.Map.visible_faces(_map):
		if S.fill_on(_map, i):
			continue
		var m := _mesh(i)
		var base := pts.size()
		pts.append_array(m["points"])
		for k in m["indices"]:
			idx.append(base + k)
		var col := Color.from_hsv(fposmod(0.33 + i * 0.381966, 1.0), 0.55, 0.85, 0.3)
		for k in (m["points"] as PackedVector2Array).size():
			cols.append(col)
	_tint = {"pts": pts, "idx": idx, "cols": cols}

func draw_preview(c: Node2D) -> void:
	if not is_instance_valid(c) or (is_preparing() and not _drag) or map().is_empty():
		return
	var inv := c.get_global_transform().affine_inverse()
	var z := _zoom()
	if Settings.value("fill_show"):
		if _tint.is_empty():
			_tint_all()
		if (_tint["idx"] as PackedInt32Array).size() >= 3:
			RenderingServer.canvas_item_add_triangle_array(c.get_canvas_item(), _tint["idx"], inv * (_tint["pts"] as PackedVector2Array), _tint["cols"])
		for l in _map["links"]:
			_draw_gap(c, inv * (l["p"] as Vector2), inv * (l["q"] as Vector2), z)
	var wipe_now := _wipe if _drag else Input.is_key_pressed(KEY_ALT)
	var list: Array = _marks if _drag else ([_hover] if _hover >= 0 else [])
	for k in list.size():
		var i: int = list[k]
		if i >= _map["faces"].size():
			continue
		if not wipe_now:
			var col := _sample(_turn + k)
			_area_of(c, i, Color(col, maxf(col.a * 0.75, 0.25)), inv)
		var f: Dictionary = _map["faces"][i]
		for ring in [f["outer"]] + f["holes"]:
			var p: PackedVector2Array = inv * (ring as PackedVector2Array)
			p.append(p[0])
			c.draw_polyline(p, PAPER, 4.0 / z, true)
			c.draw_polyline(p, INK, 1.6 / z, true)
		if wipe_now:
			var mid := inv * S.Map.inner_point(f)
			for w in [[PAPER, 5.0], [INK, 2.0]]:
				c.draw_line(mid - Vector2(6, 6) / z, mid + Vector2(6, 6) / z, w[0], w[1] / z, true)
				c.draw_line(mid + Vector2(6, -6) / z, mid + Vector2(-6, 6) / z, w[0], w[1] / z, true)

func _draw_gap(c: Node2D, p: Vector2, q: Vector2, z: float) -> void:
	c.draw_line(p, q, PAPER, 4.0 / z, true)
	c.draw_line(p, q, INK, 1.8 / z, true)
	for e in [p, q]:
		c.draw_circle(e, 4.0 / z, INK)
		c.draw_circle(e, 2.6 / z, PAPER)
