# =============================================================================
# RUTA: res://script_gdscript/tools/FxDirectorTool.gd
# DIRECTOR DE EFECTOS (barra ▸ ✦): los efectos se ajustan EN EL LIENZO, sin
# el panel Efectos, como en Illustrator / Affinity:
#   · Sombra: tirador = desplazamiento (arrastrar la sombra); anillo = desenfoque.
#   · Sombra interior: tirador de desplazamiento (dentro).
#   · Contorno: tirador a la derecha = grosor.
#   · Desenfoque: tirador arriba = radio.
#   · Brillo interior: tirador dentro, a la izquierda = tamaño.
#   · Botones flotantes junto al objeto: + Sombra, + Brillo, + Contorno,
#     + Desenfoque (añade el efecto con sus valores por defecto).
# Cada arrastre es UN paso de deshacer. Clic en otra figura = elegirla.
# =============================================================================
extends ToolBase

const EffectsPanel = preload("res://script_gdscript/ui/panels/effects/effects.gd")
const HIT_PX := 10.0
const CHIPS := [["Drop Shadow", "+ Sombra"], ["Inner Glow", "+ Brillo"], ["Outline", "+ Contorno"], ["Blur", "+ Desenfoque"]]

var _drag := ""             # tirador que se arrastra
var _drag_fx := -1
var _before: Array = []
var _chip_rects: Array = [] # [Rect2 (pantalla), tipo]

func activate() -> void:
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	var sm = get_node_or_null("/root/SelectionManager") if is_inside_tree() else null
	if sm and sm.has_method("get_selected") and (sm.get_selected() as Array).is_empty() and is_instance_valid(canvas):
		var prev: Array = canvas.get("selection_before_tool_change") if "selection_before_tool_change" in canvas else []
		if prev.size() == 1 and is_instance_valid(prev[0]) and _usable(prev[0]):
			_select(prev[0])
	var ge = get_node_or_null("/root/GlobalEvents") if is_inside_tree() else null
	if ge and ge.has_signal("request_tool_panel"):
		ge.emit_safe("request_tool_panel", "")
	if ge and ge.has_signal("selection_changed") and not ge.selection_changed.is_connected(_on_sel):
		ge.selection_changed.connect(_on_sel)
	_redraw()

func deactivate() -> void:
	_drag = ""
	var ge = get_node_or_null("/root/GlobalEvents") if is_inside_tree() else null
	if ge and ge.has_signal("selection_changed") and ge.selection_changed.is_connected(_on_sel):
		ge.selection_changed.disconnect(_on_sel)
	_redraw()

func _on_sel(_a = null) -> void:
	_redraw()

func _redraw() -> void:
	if is_instance_valid(canvas):
		canvas.queue_redraw()
		var ov = canvas.get("_tool_overlay")
		if is_instance_valid(ov):
			ov.queue_redraw()

static func _usable(n) -> bool:
	return n is Node2D and "effects" in n and n.has_method("get_effect_points") and not n.has_method("rotate_orbit")

func _select(n: Node) -> void:
	var sm = get_node_or_null("/root/SelectionManager")
	if sm and sm.has_method("set_selection"):
		sm.set_selection([n])

func target() -> Node2D:
	var sm = get_node_or_null("/root/SelectionManager") if is_inside_tree() else null
	if sm == null or not sm.has_method("get_selected"):
		return null
	var sel: Array = sm.get_selected()
	if sel.size() == 1 and is_instance_valid(sel[0]) and _usable(sel[0]):
		return sel[0]
	return null

## Figura bajo el punto global (la de arriba).
func _pick(gm: Vector2) -> Node2D:
	var mgr := ArtboardManager.find(get_tree()) if is_inside_tree() else null
	for ab in (mgr.all_artboards() if mgr else []):
		if not is_instance_valid(ab) or not (ab as Node2D).visible:
			continue
		var cands: Array = (ab as Node).find_children("*", "", true, false)
		for i in range(cands.size() - 1, -1, -1):
			var n = cands[i]
			if _usable(n) and (n as CanvasItem).is_visible_in_tree():
				var ring: PackedVector2Array = n.get_effect_points()
				if ring.size() >= 3 and Geometry2D.is_point_in_polygon((n as Node2D).to_local(gm), ring):
					return n
	return null

static func _bounds(n: Node2D) -> Rect2:
	var pts: PackedVector2Array = n.get_effect_points()
	if pts.is_empty():
		return Rect2(-20, -20, 40, 40)
	var bb := Rect2(pts[0], Vector2.ZERO)
	for q in pts:
		bb = bb.expand(q)
	return bb

static func _find(fxs: Array, t: String) -> int:
	for i in fxs.size():
		if fxs[i] is Dictionary and String(fxs[i].get("type", "")) == t and bool(fxs[i].get("enabled", true)):
			return i
	return -1

## Tiradores {nombre: [pos global, índice del efecto]} de la figura `n`.
func handles(n: Node2D) -> Dictionary:
	var out := {}
	var fxs: Array = n.effects
	var bb := _bounds(n)
	var c := bb.get_center()
	var k := _k()
	var i := _find(fxs, "Drop Shadow")
	if i >= 0:
		var off := Vector2(float(fxs[i].get("offset_x", 4.0)), float(fxs[i].get("offset_y", 4.0)))
		out["shadow"] = [n.to_global(c + off), i]
		out["shadow_blur"] = [n.to_global(c + off) + Vector2(float(fxs[i].get("blur", 6.0)) * _sx(n) + 16.0 * k, 0), i]
	i = _find(fxs, "Inner Shadow")
	if i >= 0:
		var off2 := Vector2(float(fxs[i].get("offset_x", 2.0)), float(fxs[i].get("offset_y", 2.0)))
		out["inner"] = [n.to_global(c + off2 * 3.0), i]
	i = _find(fxs, "Outline")
	if i >= 0:
		out["outline"] = [n.to_global(Vector2(bb.end.x + float(fxs[i].get("width", 2.0)), c.y)) + Vector2(10.0 * k, 0), i]
	i = _find(fxs, "Blur")
	if i >= 0:
		out["blur"] = [n.to_global(Vector2(c.x, bb.position.y)) - Vector2(0, float(fxs[i].get("radius", 5.0)) * _sx(n) + 18.0 * k), i]
	i = _find(fxs, "Inner Glow")
	if i >= 0:
		out["glow"] = [n.to_global(Vector2(bb.position.x + float(fxs[i].get("radius", 8.0)), c.y)), i]
	return out

func _k() -> float:
	return 1.0 / maxf(canvas.get_canvas_transform().get_scale().x, 0.0001) if is_instance_valid(canvas) else 1.0

static func _sx(n: Node2D) -> float:
	return maxf(n.global_transform.get_scale().x, 0.0001)

func handle_input(event: InputEvent) -> bool:
	var gui = get_node_or_null("/root/GlobalUI")
	# los botones flotantes se dibujan en el lienzo: se miran ANTES del aviso
	# «ratón sobre la interfaz» (llega un fotograma tarde al venir de la barra)
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var t0 := target()
		for cr in _chip_rects:
			if t0 and (cr[0] as Rect2).has_point((event as InputEventMouseButton).position):
				_add_effect(t0, String(cr[1]))
				return true
	if event is InputEventMouse and gui and "is_mouse_over_ui" in gui and gui.is_mouse_over_ui:
		return false
	var n := target()
	var gm: Vector2 = canvas.get_global_mouse_position()
	var sp: Vector2 = get_viewport().get_mouse_position()
	if event is InputEventMouse:
		sp = (event as InputEventMouse).position
		gm = canvas.get_canvas_transform().affine_inverse() * sp
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			# botones flotantes (+ efecto)
			for cr in _chip_rects:
				if (cr[0] as Rect2).has_point(sp) and n:
					_add_effect(n, String(cr[1]))
					return true
			if n:
				var hs := handles(n)
				var best := ""
				var bd := HIT_PX * _k()
				for h in hs:
					var d: float = (hs[h][0] as Vector2).distance_to(gm)
					if d <= bd:
						bd = d
						best = h
				if best != "":
					_drag = best
					_drag_fx = int(hs[best][1])
					_before = (n.effects as Array).duplicate(true)
					return true
			var p := _pick(gm)
			if p and p != n:
				_select(p)
				_redraw()
				return true
			return false
		elif _drag != "" and n:
			_drag = ""
			var after: Array = (n.effects as Array).duplicate(true)
			if after != _before:
				_commit(n, _before, after, "Efecto en el lienzo")
			_redraw()
			return true
	if event is InputEventMouseMotion:
		if _drag != "" and n:
			_apply_drag(n, gm)
			_redraw()
			return true
		var over := false
		if n:
			for h in handles(n).values():
				if (h[0] as Vector2).distance_to(gm) <= HIT_PX * _k():
					over = true
		Input.set_default_cursor_shape(Input.CURSOR_DRAG if over else Input.CURSOR_ARROW)
	return false

func _apply_drag(n: Node2D, gm: Vector2) -> void:
	var fxs: Array = (n.effects as Array).duplicate(true)
	if _drag_fx < 0 or _drag_fx >= fxs.size():
		return
	var fx: Dictionary = fxs[_drag_fx]
	var bb := _bounds(n)
	var c := bb.get_center()
	var lp := n.to_local(gm)
	match _drag:
		"shadow":
			var off := (lp - c).round()
			fx["offset_x"] = off.x
			fx["offset_y"] = off.y
		"shadow_blur":
			var sc := n.to_global(c + Vector2(float(fx.get("offset_x", 0)), float(fx.get("offset_y", 0))))
			fx["blur"] = roundf(clampf((gm.x - sc.x - 16.0 * _k()) / _sx(n), 0.0, 200.0))
		"inner":
			var off2 := ((lp - c) / 3.0).round()
			fx["offset_x"] = off2.x
			fx["offset_y"] = off2.y
		"outline":
			fx["width"] = roundf(clampf(lp.x - bb.end.x - 10.0 * _k() / _sx(n), 0.0, 200.0) * 2.0) / 2.0
		"blur":
			fx["radius"] = roundf(clampf((n.to_global(Vector2(c.x, bb.position.y)).y - gm.y - 18.0 * _k()) / _sx(n), 0.0, 100.0))
		"glow":
			fx["radius"] = roundf(clampf(lp.x - bb.position.x, 0.0, bb.size.x * 0.5))
	fxs[_drag_fx] = fx
	n.effects = fxs
	n.queue_redraw()

func _add_effect(n: Node2D, t: String) -> void:
	var before: Array = (n.effects as Array).duplicate(true)
	var after: Array = before.duplicate(true)
	var fx: Dictionary = EffectsPanel.default_effect(t)
	if t == "Drop Shadow":
		fx["offset_x"] = 10.0
		fx["offset_y"] = 10.0
		fx["blur"] = 12.0
	after.append(fx)
	_commit(n, before, after, "Añadir efecto")

	_redraw()

func _commit(n: Node2D, before: Array, after: Array, label: String) -> void:
	n.effects = after.duplicate(true)
	n.queue_redraw()
	var hm = get_node_or_null("/root/HistoryManager")
	if hm:
		hm.register_action(label)
		hm.add_do(func() -> void:
			if is_instance_valid(n):
				n.effects = after.duplicate(true)
				n.queue_redraw())
		hm.add_undo(func() -> void:
			if is_instance_valid(n):
				n.effects = before.duplicate(true)
				n.queue_redraw())
		hm.commit()
	var ge = get_node_or_null("/root/GlobalEvents")
	if ge and ge.has_signal("object_style_changed"):
		ge.emit_safe("object_style_changed")
	var ic = get_node_or_null("/root/InspectorCore")
	if ic and ic.has_method("_sync_selection"):
		ic.call_deferred("_sync_selection")

# ── dibujo: tiradores, guías y botones ───────────────────────────────────────
const ACCENT := Color(0.18, 0.5, 1.0)

func draw_preview(c: Node2D) -> void:
	_chip_rects.clear()
	var n := target()
	if n == null:
		return
	var k := 1.0 / maxf(c.get_viewport().get_canvas_transform().get_scale().x, 0.0001)
	var to_c := func(g: Vector2) -> Vector2: return c.to_local(g)
	var bb := _bounds(n)
	var center: Vector2 = to_c.call(n.to_global(bb.get_center()))
	var font := ThemeDB.fallback_font
	var hs := handles(n)
	for h in hs:
		var p: Vector2 = to_c.call(hs[h][0])
		var fx: Dictionary = n.effects[int(hs[h][1])]
		var col := ACCENT
		var label := ""
		match h:
			"shadow":
				_dashed(c, center, p, Color(0, 0, 0, 0.55), k)
				col = Color(0.1, 0.1, 0.12)
				label = "%s %d, %d" % [tr("Sombra"), int(fx.get("offset_x", 0)), int(fx.get("offset_y", 0))]
			"shadow_blur":
				var sc: Vector2 = to_c.call(hs["shadow"][0])
				c.draw_arc(sc, sc.distance_to(p), 0, TAU, 48, Color(0, 0, 0, 0.35), 1.0 * k, true)
				label = "%s %d px" % [tr("Desenfoque"), int(fx.get("blur", 0))]
			"inner":
				_dashed(c, center, p, Color(0.3, 0.3, 0.3, 0.6), k)
				col = Color(0.35, 0.35, 0.4)
				label = tr("Sombra interior")
			"outline":
				label = "%s %s px" % [tr("Contorno"), str(fx.get("width", 0))]
				col = Color(0.95, 0.55, 0.1)
			"blur":
				label = "%s %d px" % [tr("Desenfoque"), int(fx.get("radius", 0))]
				col = Color(0.5, 0.35, 0.95)
			"glow":
				label = "%s %d px" % [tr("Brillo"), int(fx.get("radius", 0))]
				col = Color(1.0, 0.8, 0.2)
		var r := (7.0 if _drag == h else 5.5) * k
		c.draw_circle(p, r + 2.0 * k, Color.WHITE)
		c.draw_circle(p, r, col)
		if _drag == h or hs.size() <= 3:
			# etiqueta a tamaño de pantalla (no crece con el zoom)
			var tw := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
			# posición / desplazamiento a la IZQUIERDA del tirador; tamaños a la
			# derecha (así la sombra y su desenfoque no se pisan)
			var left_side: bool = h in ["shadow", "inner", "glow"]
			var at := p + (Vector2(-(tw + 14.0) * k, -10.0 * k) if left_side else Vector2(12.0 * k, 4.0 * k))
			c.draw_set_transform(at, 0.0, Vector2(k, k))
			c.draw_rect(Rect2(Vector2(-4, -12), Vector2(tw + 8, 17)), Color(0.08, 0.1, 0.14, 0.85), true)
			c.draw_string(font, Vector2.ZERO, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.WHITE)
			c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# botones flotantes en columna a la IZQUIERDA de la figura (encima
	# quedaban bajo el tirador de giro de la caja de selección)
	var vp_xf: Transform2D = c.get_viewport().get_canvas_transform()
	var corners := [bb.position, Vector2(bb.end.x, bb.position.y), bb.end, Vector2(bb.position.x, bb.end.y)]
	var left := INF
	var top := INF
	for q in corners:
		var sq: Vector2 = vp_xf * n.to_global(q)
		left = minf(left, sq.x)
		top = minf(top, sq.y)
	var colw := 0.0
	for ch in CHIPS:
		colw = maxf(colw, font.get_string_size(tr(String(ch[1])), HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 16.0)
	var x := left - colw - 22.0
	var y := top
	for ch in CHIPS:
		if _find(n.effects, String(ch[0])) >= 0:
			continue
		var txt := tr(String(ch[1]))
		var w := colw
		var rs := Rect2(x, y, w, 22)
		_chip_rects.append([rs, String(ch[0])])
		var a: Vector2 = c.to_local(vp_xf.affine_inverse() * rs.position)
		var b: Vector2 = c.to_local(vp_xf.affine_inverse() * rs.end)
		var rl := Rect2(a, b - a)
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(1, 1, 1, 0.96)
		sb.border_color = Color(0.8, 0.82, 0.86)
		sb.set_border_width_all(maxi(1, int(1.0)))
		sb.set_corner_radius_all(int(11))
		c.draw_set_transform(rl.position, 0.0, Vector2(k, k))
		sb.draw(c.get_canvas_item(), Rect2(Vector2.ZERO, rs.size))
		c.draw_string(font, Vector2(8, 15), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.15, 0.17, 0.2))
		c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		y += 28.0

func _dashed(c: Node2D, a: Vector2, b: Vector2, col: Color, k: float) -> void:
	var d := b - a
	var L := d.length()
	if L < 1.0:
		return
	var u := d / L
	var s := 0.0
	while s < L:
		c.draw_line(a + u * s, a + u * minf(s + 5.0 * k, L), col, 1.2 * k, true)
		s += 9.0 * k
