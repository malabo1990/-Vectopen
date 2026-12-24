# =============================================================================
# RUTA: res://script_gdscript/tools/move/layout_handles.gd
# TIRADORES PRO DEL CONTENEDOR (Flex + CSS Grid) DIRECTO EN LIENZO (estilo Figma):
#   · 4 lados de margen interior (Izq/Der/Arr/Abj): arrastre = uniforme; Alt+arrastre = solo ese lado
#   · Flex Fila/Columna: franjas rosa y tiradores de separación entre elementos
#   · CSS Grid 2D: guías visibles de pistas/celdas + tirador de separación de columnas (col_gap)
#     y de filas (row_gap) independientes
#   · Flex Salto (Wrap): línea guía derecha arrastrable para ajustar `wrap_width` en vivo
#   · Etiqueta HUD viva al pasar el ratón o arrastrar cualquier tirador
# =============================================================================
extends RefCounted

const AL = preload("res://script_gdscript/shapes/auto_layout.gd")
const GRAB_PX := 11.0
const EDGE_PX := 16.0        # distancia mínima del tirador de margen al borde
const MIN_SIDE_PX := 88.0    # lado mínimo para que quepan los de margen
const PINK := Color(0.95, 0.28, 0.55)
const CYAN := Color(0.14, 0.78, 0.88)
const GRID_LINE := Color(0.35, 0.52, 0.92, 0.45)
const HUD_BG := Color(0.11, 0.13, 0.18, 0.94)
const HUD_TXT := Color(0.95, 0.97, 1.0, 1.0)

var layout: Node2D = null
var hover := ""
var drag := ""
var _before := {}
var _start := Vector2.ZERO
var _orig := 0.0
var _alt_single := false

static func target(sel: Array) -> Node2D:
	if sel.size() != 1 or not is_instance_valid(sel[0]) or not AL.is_layout(sel[0]):
		return null
	var mode := String(AL.params(sel[0])["mode"])
	return sel[0] if mode in ["row", "column", "grid", "wrap"] else null

func _main() -> int:
	return 1 if String(AL.params(layout)["mode"]) == "column" else 0

func _geom() -> Dictionary:
	var p := AL.params(layout)
	var its := AL.items(layout)
	var boxes: Array = []
	var content := Rect2()
	for i in its.size():
		var b: Rect2 = AL.box(its[i])
		boxes.append(b)
		content = b if i == 0 else content.merge(b)
	var ep := AL.effective_padding(p)   # (top, right, bottom, left)
	var bg := AL.background(layout)
	var outer: Rect2
	if bg:
		outer = AL.box(bg)
	else:
		outer = content
		outer.position -= Vector2(ep.w, ep.x)
		outer.size += Vector2(ep.w + ep.y, ep.x + ep.z)
	return {"boxes": boxes, "outer": outer, "ep": ep, "pad": float(p["padding"]), "gap": float(p["gap"]), "rgap": AL.effective_row_gap(p), "p": p}

## Tiradores globales: pad_left (también alias "pad"), pad_right, pad_top, pad_bottom,
## gap_i (Flex), col_gap / row_gap (Grid), wrap_w (Wrap).
func points() -> Dictionary:
	var out := {}
	if not is_instance_valid(layout):
		return out
	var g := _geom()
	var xf := layout.global_transform
	var outer: Rect2 = g["outer"]
	var ep: Vector4 = g["ep"]
	var mode := String((g["p"] as Dictionary)["mode"])

	# 4 tiradores de padding (Izquierda mantiene la clave "pad" para retrocompatibilidad)
	# A un CUARTO del lado: en el centro están el tirador de tamaño, la flecha de
	# mover en un eje y el giro, y costaba acertar (2026-12-23). Con márgenes
	# finos se apartan del borde un mínimo en pantalla; en un lado demasiado
	# corto para que quepan sin estorbar no salen (el panel los tiene igual).
	var px := 1.0 / maxf(_view_scale(), 0.0001)
	var near := EDGE_PX * px
	var q := outer.position + outer.size * 0.25
	if outer.size.y >= MIN_SIDE_PX * px:
		out["pad"] = xf * Vector2(outer.position.x + maxf(ep.w * 0.5, near), q.y)
		out["pad_right"] = xf * Vector2(outer.end.x - maxf(ep.y * 0.5, near), q.y)
	if outer.size.x >= MIN_SIDE_PX * px:
		out["pad_top"] = xf * Vector2(q.x, outer.position.y + maxf(ep.x * 0.5, near))
		out["pad_bottom"] = xf * Vector2(q.x, outer.end.y - maxf(ep.z * 0.5, near))

	if mode == "row" or mode == "column":
		var main := _main()
		var boxes: Array = g["boxes"]
		var order := range(boxes.size())
		order.sort_custom(func(a, b) -> bool: return (boxes[a] as Rect2).position[main] < (boxes[b] as Rect2).position[main])
		for k in range(order.size() - 1):
			var a: Rect2 = boxes[order[k]]
			var b: Rect2 = boxes[order[k + 1]]
			var mid := Vector2.ZERO
			mid[main] = (a.end[main] + b.position[main]) * 0.5
			mid[1 - main] = outer.get_center()[1 - main]
			out["gap_%d" % k] = xf * mid
	elif mode == "grid":
		var gm := AL.compute_grid_metrics(layout)
		var st: Vector2 = gm["start"]
		var col_x: Array = gm["col_x"]
		var col_w: Array = gm["col_w"]
		var row_y: Array = gm["row_y"]
		var row_h: Array = gm["row_h"]
		var cgap: float = gm["cgap"]
		var rgap: float = gm["rgap"]
		if col_x.size() >= 2:
			var gx := st.x + float(col_x[0]) + float(col_w[0]) + cgap * 0.5
			out["col_gap"] = xf * Vector2(gx, st.y + float(row_y[0]) + float(row_h[0]) * 0.5)
		if row_y.size() >= 2:
			var gy := st.y + float(row_y[0]) + float(row_h[0]) + rgap * 0.5
			out["row_gap"] = xf * Vector2(st.x + float(col_x[0]) + float(col_w[0]) * 0.5, gy)
	elif mode == "wrap":
		# separación entre columnas y entre filas, cada una con su tirador
		var strips := _wrap_strips(g["boxes"])
		if not (strips["cols"] as Array).is_empty():
			out["col_gap"] = xf * (strips["cols"][0] as Rect2).get_center()
		if not (strips["rows"] as Array).is_empty():
			var rs: Rect2 = strips["rows"][0]
			out["row_gap"] = xf * Vector2(float(strips["first_x"]), rs.get_center().y)
	if mode == "wrap" and float((g["p"] as Dictionary)["size_w"]) <= 0.0:
		var p: Dictionary = g["p"]
		var ww := float(p.get("wrap_width", 600.0))
		var wx := outer.position.x + ep.w + ww
		out["wrap_w"] = xf * Vector2(wx, outer.position.y + outer.size.y * 0.75)   # lejos de la flecha
	return out

## Huecos de «salto»: entre vecinos de una línea (cols) y entre líneas (rows).
func _wrap_strips(boxes: Array) -> Dictionary:
	var lines: Array = []   # [cajas de la línea en orden, unión]
	var order := boxes.duplicate()
	order.sort_custom(func(a, b) -> bool: return (a as Rect2).get_center().y < (b as Rect2).get_center().y)
	for b in order:
		var last: Array = lines.back() if not lines.is_empty() else []
		if not last.is_empty() and (b as Rect2).position.y < (last[1] as Rect2).end.y - 0.01:
			last[0].append(b)
			last[1] = (last[1] as Rect2).merge(b)
		else:
			lines.append([[b], b])
	var cols: Array = []
	var rows: Array = []
	var first_x := 0.0
	for i in lines.size():
		var lb: Array = lines[i][0]
		var u: Rect2 = lines[i][1]
		lb.sort_custom(func(a, b) -> bool: return (a as Rect2).position.x < (b as Rect2).position.x)
		if i == 0:
			first_x = (lb[0] as Rect2).get_center().x
		for k in range(lb.size() - 1):
			var x0: float = (lb[k] as Rect2).end.x
			cols.append(Rect2(x0, u.position.y, maxf(0.0, (lb[k + 1] as Rect2).position.x - x0), u.size.y))
		if i > 0:
			var up: Rect2 = lines[i - 1][1]
			var both := up.merge(u)
			rows.append(Rect2(both.position.x, up.end.y, both.size.x, maxf(0.0, u.position.y - up.end.y)))
	return {"cols": cols, "rows": rows, "first_x": first_x}

func _view_scale() -> float:
	var vp := layout.get_viewport() if layout.is_inside_tree() else null
	return absf(vp.get_canvas_transform().get_scale().x) if vp else 1.0

func hit(gm: Vector2, zoom: float) -> String:
	var tol := GRAB_PX / maxf(zoom, 0.0001)
	var pts := points()
	for key in pts:
		if gm.distance_to(pts[key]) <= tol:
			return key
	return ""

## ¿El tirador se arrastra en horizontal? (cursor)
func is_horizontal(key: String) -> bool:
	if key in ["pad", "pad_right", "col_gap", "wrap_w"]:
		return true
	if key in ["pad_top", "pad_bottom", "row_gap"]:
		return false
	return _main() == 0

func begin(key: String, gm: Vector2) -> void:
	drag = key
	_start = gm
	_before = (layout.get_meta(AL.META) as Dictionary).duplicate(true)
	var p := AL.params(layout)
	var ep := AL.effective_padding(p)
	_alt_single = Input.is_key_pressed(KEY_ALT) or bool(p.get("pad_individual", false))
	match key:
		"pad": _orig = ep.w
		"pad_right": _orig = ep.y
		"pad_top": _orig = ep.x
		"pad_bottom": _orig = ep.z
		"row_gap": _orig = AL.effective_row_gap(p)
		"wrap_w": _orig = float(p.get("wrap_width", 600.0))
		_: _orig = float(p["gap"])

func update(gm: Vector2) -> void:
	if drag == "" or not is_instance_valid(layout):
		return
	var d_local: Vector2 = layout.global_transform.basis_xform_inv(gm - _start)
	var equal := Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_META)
	var alt_now := (_alt_single or Input.is_key_pressed(KEY_ALT)) and not equal
	match drag:
		"pad", "pad_right", "pad_top", "pad_bottom":
			# El tirador sigue al ratón. Con tamaño automático los bordes derecho
			# e inferior CRECEN hacia fuera al subir el margen: arrastrar hacia
			# fuera = más margen (2026-12-22, antes iba al revés). Con tamaño
			# fijo el borde no se mueve y el margen crece hacia dentro.
			var pg := AL.params(layout)
			var own: bool = float(pg["size_h" if drag in ["pad_top", "pad_bottom"] else "size_w"]) > 0.0
			var grows: bool = (bool(pg.get("auto", true)) and not own) or AL.background(layout) == null
			# avance del tirador por cada px de margen: medio px un solo lado,
			# uno y medio si el lado contrario crece a la vez
			var far := (2.0 if alt_now else 1.0 / 1.5) if grows else -2.0
			var delta := 0.0
			var side_prop := "layout_pad_left"
			match drag:
				"pad": delta = d_local.x * 2.0; side_prop = "layout_pad_left"
				"pad_right": delta = d_local.x * far; side_prop = "layout_pad_right"
				"pad_top": delta = d_local.y * 2.0; side_prop = "layout_pad_top"
				"pad_bottom": delta = d_local.y * far; side_prop = "layout_pad_bottom"
			var val := snappedf(maxf(0.0, _orig + delta), 1.0)
			if equal and bool(_before.get("pad_individual", false)):
				# Ctrl con márgenes por lado: los cuatro iguales
				_write_sides(val, "")
			elif bool(_before.get("pad_individual", false)):
				_write_sides(val, side_prop.trim_prefix("layout_"))
			elif alt_now:
				if not bool(AL.params(layout).get("pad_individual", false)):
					AL.write_prop(layout, "layout_pad_individual", true)
				AL.write_prop(layout, side_prop, val)
			else:
				AL.write_prop(layout, "layout_padding", val)
		"col_gap":
			AL.write_prop(layout, "layout_gap", snappedf(maxf(0.0, _orig + d_local.x), 1.0))
		"row_gap":
			AL.write_prop(layout, "layout_row_gap", snappedf(maxf(0.0, _orig + d_local.y), 1.0))
		"wrap_w":
			AL.write_prop(layout, "layout_wrap_width", snappedf(maxf(40.0, _orig + d_local.x), 2.0))
		_:
			AL.write_prop(layout, "layout_gap", snappedf(maxf(0.0, _orig + d_local[_main()]), 1.0))

## Márgenes por lado: `side` toma `val` y los demás vuelven a como estaban al
## empezar a arrastrar; con "" los cuatro toman `val`.
func _write_sides(val: float, side: String) -> void:
	var p: Dictionary = (layout.get_meta(AL.META) as Dictionary).duplicate(true)
	for k in ["pad_left", "pad_right", "pad_top", "pad_bottom"]:
		p[k] = val if side == "" or k == side else float(_before.get(k, AL.DEFAULTS[k]))
	layout.set_meta(AL.META, p)
	AL.apply(layout)

func finish() -> void:
	if drag == "" or not is_instance_valid(layout):
		drag = ""
		return
	var g := layout
	var before := _before.duplicate(true)
	var after := (g.get_meta(AL.META) as Dictionary).duplicate(true)
	var what := "margen" if drag.begins_with("pad") else ("ancho salto" if drag == "wrap_w" else "separación")
	drag = ""
	if var_to_str(after) == var_to_str(before):
		return
	var hm: Node = (Engine.get_main_loop() as SceneTree).root.get_node_or_null("HistoryManager")
	if hm:
		hm.register_action("Contenedor · " + what)
		hm.add_do(func() -> void:
			if is_instance_valid(g):
				g.set_meta(AL.META, after.duplicate(true))
				AL.apply(g))
		hm.add_undo(func() -> void:
			if is_instance_valid(g):
				g.set_meta(AL.META, before.duplicate(true))
				AL.apply(g))
		hm.commit()

func cancel() -> void:
	if drag != "" and is_instance_valid(layout):
		layout.set_meta(AL.META, _before.duplicate(true))
		AL.apply(layout)
	drag = ""

func _hud_label(key: String) -> String:
	var p := AL.params(layout)
	var ep := AL.effective_padding(p)
	match key:
		"pad": return tr("Margen Izq: %d px · Alt: un lado · Ctrl: iguales") % roundi(ep.w)
		"pad_right": return tr("Margen Der: %d px · Alt: un lado · Ctrl: iguales") % roundi(ep.y)
		"pad_top": return tr("Margen Arr: %d px · Alt: un lado · Ctrl: iguales") % roundi(ep.x)
		"pad_bottom": return tr("Margen Abj: %d px · Alt: un lado · Ctrl: iguales") % roundi(ep.z)
		"col_gap": return tr("Sep. columnas: %d px") % roundi(float(p["gap"]))
		"row_gap": return tr("Sep. filas: %d px") % roundi(AL.effective_row_gap(p))
		"wrap_w": return tr("Ancho salto: %d px") % roundi(float(p.get("wrap_width", 600.0)))
	if key.begins_with("gap"):
		return tr("Separación: %d px") % roundi(float(p["gap"]))
	return ""

func draw(c: Node2D, zoom: float) -> void:
	if not is_instance_valid(layout):
		return
	var k := 1.0 / maxf(zoom, 0.0002)
	var g := _geom()
	var outer: Rect2 = g["outer"]
	var ep: Vector4 = g["ep"]
	var p: Dictionary = g["p"]
	var mode := String(p["mode"])
	var to_c := c.get_global_transform().affine_inverse() * layout.global_transform
	var show_pad := hover.begins_with("pad") or drag.begins_with("pad")
	var show_gap := hover.begins_with("gap") or drag.begins_with("gap") or hover in ["col_gap", "row_gap"] or drag in ["col_gap", "row_gap"]

	# 1. Las cuatro franjas de padding (soporta 4 lados independientes)
	var pad_rects := [
		[Rect2(outer.position, Vector2(ep.w, outer.size.y)), hover == "pad" or drag == "pad"],
		[Rect2(Vector2(outer.end.x - ep.y, outer.position.y), Vector2(ep.y, outer.size.y)), hover == "pad_right" or drag == "pad_right"],
		[Rect2(outer.position, Vector2(outer.size.x, ep.x)), hover == "pad_top" or drag == "pad_top"],
		[Rect2(Vector2(outer.position.x, outer.end.y - ep.z), Vector2(outer.size.x, ep.z)), hover == "pad_bottom" or drag == "pad_bottom"],
	]
	for pr_item in pad_rects:
		var r: Rect2 = pr_item[0]
		if r.size.x > 0.2 and r.size.y > 0.2:
			var hi: bool = pr_item[1]
			var alpha := 0.28 if hi else (0.16 if show_pad else 0.09)
			var pts := PackedVector2Array([to_c * r.position, to_c * Vector2(r.end.x, r.position.y), to_c * r.end, to_c * Vector2(r.position.x, r.end.y)])
			c.draw_colored_polygon(pts, Color(PINK, alpha))

	# 2. Huecos y guías según el modo
	if mode == "row" or mode == "column":
		var main := _main()
		var boxes: Array = g["boxes"]
		var sorted := boxes.duplicate()
		sorted.sort_custom(func(a, b) -> bool: return (a as Rect2).position[main] < (b as Rect2).position[main])
		for i in range(sorted.size() - 1):
			var a: Rect2 = sorted[i]
			var b: Rect2 = sorted[i + 1]
			var r := Rect2()
			if main == 0:
				r = Rect2(Vector2(a.end.x, outer.position.y + ep.x), Vector2(b.position.x - a.end.x, outer.size.y - ep.x - ep.z))
			else:
				r = Rect2(Vector2(outer.position.x + ep.w, a.end.y), Vector2(outer.size.x - ep.w - ep.y, b.position.y - a.end.y))
			if r.size.x > 0.0 and r.size.y > 0.0:
				var pts2 := PackedVector2Array([to_c * r.position, to_c * Vector2(r.end.x, r.position.y), to_c * r.end, to_c * Vector2(r.position.x, r.end.y)])
				c.draw_colored_polygon(pts2, Color(PINK, 0.25 if show_gap else 0.11))
	elif mode == "grid":
		var gm := AL.compute_grid_metrics(layout)
		var st: Vector2 = gm["start"]
		var col_x: Array = gm["col_x"]
		var col_w: Array = gm["col_w"]
		var row_y: Array = gm["row_y"]
		var row_h: Array = gm["row_h"]
		var cgap: float = gm["cgap"]
		var rgap: float = gm["rgap"]
		var content: Vector2 = gm["content"]
		# Guías visuales de las pistas de rejilla (celdas)
		for ci in col_x.size():
			for ri in row_y.size():
				var cr := Rect2(st + Vector2(float(col_x[ci]), float(row_y[ri])), Vector2(float(col_w[ci]), float(row_h[ri])))
				var p0 := to_c * cr.position
				var p1 := to_c * Vector2(cr.end.x, cr.position.y)
				var p2 := to_c * cr.end
				var p3 := to_c * Vector2(cr.position.x, cr.end.y)
				c.draw_polyline(PackedVector2Array([p0, p1, p2, p3, p0]), GRID_LINE, 1.0 * k, true)
		# Franjas rosa de col_gap y row_gap
		if cgap > 0.2:
			for ci in range(col_x.size() - 1):
				var gr := Rect2(st + Vector2(float(col_x[ci]) + float(col_w[ci]), 0.0), Vector2(cgap, content.y))
				var gpts := PackedVector2Array([to_c * gr.position, to_c * Vector2(gr.end.x, gr.position.y), to_c * gr.end, to_c * Vector2(gr.position.x, gr.end.y)])
				c.draw_colored_polygon(gpts, Color(PINK, 0.26 if (hover == "col_gap" or drag == "col_gap") else 0.10))
		if rgap > 0.2:
			for ri in range(row_y.size() - 1):
				var rr := Rect2(st + Vector2(0.0, float(row_y[ri]) + float(row_h[ri])), Vector2(content.x, rgap))
				var rpts := PackedVector2Array([to_c * rr.position, to_c * Vector2(rr.end.x, rr.position.y), to_c * rr.end, to_c * Vector2(rr.position.x, rr.end.y)])
				c.draw_colored_polygon(rpts, Color(PINK, 0.26 if (hover == "row_gap" or drag == "row_gap") else 0.10))
	elif mode == "wrap":
		var strips := _wrap_strips(g["boxes"])
		for kind in [["cols", "col_gap"], ["rows", "row_gap"]]:
			var strong: bool = hover == kind[1] or drag == kind[1]
			for s in strips[kind[0]]:
				var r: Rect2 = s
				if r.has_area():
					c.draw_colored_polygon(PackedVector2Array([to_c * r.position, to_c * Vector2(r.end.x, r.position.y), to_c * r.end, to_c * Vector2(r.position.x, r.end.y)]), Color(PINK, 0.26 if strong else 0.10))
	if mode == "wrap" and float(p["size_w"]) <= 0.0:
		var ww := float(p.get("wrap_width", 600.0))
		var wx := outer.position.x + ep.w + ww
		var a := to_c * Vector2(wx, outer.position.y)
		var b := to_c * Vector2(wx, outer.end.y)
		c.draw_dashed_line(a, b, CYAN, 1.4 * k, 5.0 * k)

	# 3. Tiradores interactivos
	var inv := c.get_global_transform().affine_inverse()
	var main2 := _main()
	var pts_map := points()
	for key in pts_map:
		var pt: Vector2 = inv * pts_map[key]
		var on: bool = hover == key or drag == key
		var vertical: bool = key in ["pad", "pad_right", "col_gap", "wrap_w"] or (key.begins_with("gap") and main2 == 0)
		var col := CYAN if key == "wrap_w" else PINK
		var sz := Vector2(4.5, 14.5) if vertical else Vector2(14.5, 4.5)
		sz *= (1.3 if on else 1.0) * k
		var rr := Rect2(pt - sz * 0.5, sz)
		c.draw_rect(rr, Color.WHITE, true)
		c.draw_rect(rr, col, false, 1.5 * k)

	# 4. Etiqueta HUD viva al pasar el ratón o arrastrar
	var active := drag if drag != "" else hover
	if active != "":
		var txt := _hud_label(active)
		var font := ThemeDB.fallback_font
		if txt != "" and font:
			var fs := maxi(9, int(round(11.0 * k)))
			var at: Vector2 = inv * pts_map.get(active, layout.global_position)
			var tsz := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
			var hpad := Vector2(12.0, 8.0) * k
			var hr := Rect2(at + Vector2(-(tsz.x + hpad.x) * 0.5, -(tsz.y + hpad.y + 12.0 * k)), tsz + hpad)
			c.draw_rect(hr, HUD_BG, true)
			c.draw_rect(hr, CYAN if active == "wrap_w" else PINK, false, 1.1 * k)
			c.draw_string(font, hr.position + Vector2(6.0 * k, tsz.y + 1.0 * k), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, HUD_TXT)
