# =============================================================================
# RUTA: res://script_gdscript/tools/move/parametric_handles.gd
# COTAS INTELIGENTES Y BADGES DE RESTRICCIONES DIRECTOS EN EL LIENZO (CAD).
#
# Diseño técnico CAD profesional:
#   · Cotas de distancia desplazadas HACIA AFUERA del objeto con líneas de
#     extensión (witness lines) discontinuas y puntos de anclaje visibles, para
#     no tapar las figuras ni sus tiradores de edición.
#   · Interacción clara con ratón: al pasar sobre una cota cambia el cursor
#     (↔ / ↕ / arrastrar) y muestra flechas «‹ 92 px ›» indicando que se puede
#     arrastrar en vivo en cualquier dirección (horizontal, vertical o diagonal).
#   · Badges compactos para relaciones (tangencia en el punto exacto de contacto,
#     paralelo, perpendicular, igualdad, simetría) sin cajas grandes que tapen.
# =============================================================================
extends RefCounted

const Solver = preload("res://script_gdscript/cad/parametric_solver.gd")

const COL_DIM := Color(0.14, 0.78, 0.88, 0.95)
const COL_EXT := Color(0.14, 0.78, 0.88, 0.48)
const COL_BG := Color(0.10, 0.13, 0.18, 0.94)
const COL_BG_BADGE := Color(0.10, 0.13, 0.18, 0.82)
const COL_TXT := Color(0.96, 0.98, 1.0, 1.0)
const COL_HOV := Color(0.98, 0.66, 0.14, 1.0)

var root_layer: Node = null
var drag_constraint_id := ""
var hover_constraint_id := ""
var _drag_p0 := Vector2.ZERO
var _drag_val0 := 0.0
var _drag_dir := Vector2.RIGHT
var _cursor_applied := false

static func find_layer(selected: Array) -> Node:
	if selected.is_empty():
		return null
	var n = selected[0]
	if not is_instance_valid(n):
		return null
	var p: Node = (n as Node).get_parent()
	while p != null:
		if p.has_meta(Solver.DOC_META):
			return p
		p = p.get_parent()
	return null

static func _nodes_map(layer: Node) -> Dictionary:
	var m := {}
	if not is_instance_valid(layer):
		return m
	for c in layer.get_children():
		if c is Node2D and not c.has_meta(&"_vectopen_internal"):
			m[String(c.name)] = c
	return m

static func _to_global(n: Node2D, p_in_parent: Vector2) -> Vector2:
	var par := n.get_parent()
	if par is Node2D:
		return (par as Node2D).to_global(p_in_parent)
	return p_in_parent

static func _global_radius(n: Node2D) -> float:
	var r := Solver.node_radius(n)
	var par := n.get_parent()
	if par is Node2D:
		r *= (par as Node2D).get_global_transform().get_scale().x
	return maxf(12.0, r)

## Calcula los manejadores geométricos de todas las restricciones activas con su
## posición exterior desplazada (sin tapar los objetos) y punto de contacto real.
## 2026-12-11: cotas H/V, cotas de ancho/alto/radio de UN objeto
## (`expr_prop` con `dim: true`), fijado, coincidente, punto medio y bordes.
static func dimension_handles(layer: Node, zoom: float = 1.0) -> Array:
	if not is_instance_valid(layer) or not layer.has_meta(Solver.DOC_META):
		return []
	var sys: Dictionary = Solver.get_system(layer)
	var nodes := _nodes_map(layer)
	var z := maxf(zoom, 0.0002)

	# Centroide de los objetos restringidos para proyectar las cotas HACIA AFUERA
	var involved := {}
	var sum_c := Vector2.ZERO
	var cnt_c := 0
	for raw0 in (sys.get("constraints", []) as Array):
		if not (raw0 is Dictionary) or not bool((raw0 as Dictionary).get("enabled", true)):
			continue
		for k in ["a", "b", "m"]:
			var nm := String((raw0 as Dictionary).get(k, ""))
			if not nm.is_empty() and not involved.has(nm) and nodes.has(nm):
				var nd: Node2D = nodes[nm]
				if is_instance_valid(nd):
					involved[nm] = true
					sum_c += _to_global(nd, Solver.node_center(nd))
					cnt_c += 1
	var cluster_center: Vector2 = (sum_c / float(cnt_c)) if cnt_c > 0 else Vector2.ZERO

	var out: Array = []
	var slot_by_pair := {}
	for raw in (sys.get("constraints", []) as Array):
		if not (raw is Dictionary):
			continue
		var c: Dictionary = raw
		if not bool(c.get("enabled", true)):
			continue
		var t := String(c.get("type", ""))
		var a: Node2D = nodes.get(String(c.get("a", ""))) as Node2D
		var b: Node2D = nodes.get(String(c.get("b", ""))) as Node2D
		if not is_instance_valid(a):
			continue
		# ── Restricciones de UN objeto ──
		if t == "fix":
			var pf := _to_global(a, Solver.node_center(a))
			out.append(_mk(c, t, pf, pf, pf, pf, pf + Vector2(0.0, -(_global_radius(a) + 16.0 / z)), Vector2.RIGHT, Vector2.UP, "fijo", false))
			continue
		if t == "expr_prop" and bool(c.get("dim", false)):
			var prop := String(c.get("prop", ""))
			var lb := Solver.local_bounds(a)
			var xf := a.get_global_transform()
			var gap := 22.0 / z
			if prop == "width":
				var p0 := xf * Vector2(lb.position.x, lb.position.y)
				var p1 := xf * Vector2(lb.end.x, lb.position.y)
				var up := Vector2(0.0, -1.0)
				out.append(_mk(c, t, p0, p1, p0 + up * gap, p1 + up * gap, (p0 + p1) * 0.5 + up * gap, Vector2.RIGHT, up,
					"%.0f px" % Solver.node_size(a).x, true))
			elif prop == "height":
				var q0 := xf * Vector2(lb.position.x, lb.position.y)
				var q1 := xf * Vector2(lb.position.x, lb.end.y)
				var lf := Vector2(-1.0, 0.0)
				out.append(_mk(c, t, q0, q1, q0 + lf * gap, q1 + lf * gap, (q0 + q1) * 0.5 + lf * gap, Vector2.DOWN, lf,
					"%.0f px" % Solver.node_size(a).y, true))
			elif prop == "radius":
				var cg := _to_global(a, Solver.node_center(a))
				var rg := _global_radius(a)
				var re := cg + Vector2(rg, 0.0)
				out.append(_mk(c, t, cg, re, cg, re, (cg + re) * 0.5 + Vector2(0.0, -14.0 / z), Vector2.RIGHT, Vector2.UP,
					"R %.0f" % Solver.node_radius(a), true))
			continue
		if not is_instance_valid(b):
			continue
		var pa := _to_global(a, Solver.node_center(a))
		var pb := _to_global(b, Solver.node_center(b))
		var ra := _global_radius(a)
		var rb := _global_radius(b)
		var diff := pb - pa
		var ln := diff.length()
		var dir := (diff / ln) if ln > 0.01 else Vector2.RIGHT
		var perp := Vector2(-dir.y, dir.x)
		var raw_mid := (pa + pb) * 0.5
		# Orientar `perp` hacia AFUERA del centroide del conjunto para despejar las figuras
		var out_vec := raw_mid - cluster_center
		if out_vec.length_squared() > 1.0:
			if perp.dot(out_vec) < 0.0:
				perp = -perp
		elif perp.y > 0.0:
			perp = -perp

		var pkey := "%s|%s" % [String(a.name), String(b.name)]
		var slot := int(slot_by_pair.get(pkey, 0))
		slot_by_pair[pkey] = slot + 1

		if t == "distance":
			var ext_dist := maxf(ra, rb) + (28.0 + 24.0 * float(slot)) / z
			var pae := pa + perp * ext_dist
			var pbe := pb + perp * ext_dist
			out.append(_mk(c, t, pa, pb, pae, pbe, (pae + pbe) * 0.5, dir, perp, "%.0f px" % float(c.get("value", ln)), true))
		elif t == "hdistance" or t == "vdistance":
			var horiz := t == "hdistance"
			var off := (maxf(ra, rb) + (30.0 + 24.0 * float(slot)) / z)
			var side := Vector2(0.0, -1.0) if horiz else Vector2(-1.0, 0.0)
			var base := minf(pa.y, pb.y) if horiz else minf(pa.x, pb.x)
			var pae2 := Vector2(pa.x, base) + side * off if horiz else Vector2(base, pa.y) + side * off
			var pbe2 := Vector2(pb.x, base) + side * off if horiz else Vector2(base, pb.y) + side * off
			out.append(_mk(c, t, pa, pb, pae2, pbe2, (pae2 + pbe2) * 0.5, Vector2.RIGHT if horiz else Vector2.DOWN, side,
				("↔ %.0f" if horiz else "↕ %.0f") % absf(float(c.get("value", 0.0))), true))
		elif t == "tangent":
			out.append(_mk(c, t, pa, pb, pa, pb, pa + dir * ra, dir, perp, "◎", false))
		elif t == "midpoint":
			var m_n: Node2D = nodes.get(String(c.get("m", ""))) as Node2D
			var mp := _to_global(m_n, Solver.node_center(m_n)) if is_instance_valid(m_n) else raw_mid
			out.append(_mk(c, t, pa, pb, pa, pb, mp, dir, perp, "medio", false))
		else:
			var ext_b := maxf(ra, rb) + (18.0 + 22.0 * float(slot)) / z
			var lbl := t
			match t:
				"horizontal": lbl = "―"
				"vertical": lbl = "│"
				"parallel": lbl = "∥"
				"perpendicular": lbl = "⊥"
				"equal_size", "equal_length": lbl = "="
				"symmetry": lbl = "⇄"
				"angle": lbl = "%.0f°" % float(c.get("value", 0.0))
				"coincident", "concentric": lbl = "centro"
				"align_edge":
					lbl = {"left": "borde izq.", "right": "borde der.", "top": "borde sup.", "bottom": "borde inf."}.get(String(c.get("side", "left")), "borde")
			out.append(_mk(c, t, pa, pb, pa + perp * ext_b, pb + perp * ext_b, (pa + pb) * 0.5 + perp * ext_b, dir, perp, lbl, false))
	return out

static func _mk(c: Dictionary, t: String, a: Vector2, b: Vector2, ae: Vector2, be: Vector2, mid: Vector2,
		dir: Vector2, perp: Vector2, lbl: String, draggable: bool) -> Dictionary:
	return {"id": String(c.get("id", "")), "type": t, "a": a, "b": b, "a_ext": ae, "b_ext": be, "mid": mid,
		"dir": dir, "perp": perp, "label": lbl, "draggable": draggable, "ref": c}

static func _pill_rect(mid: Vector2, lbl: String, zoom: float, hovered: bool = false) -> Rect2:
	var z := maxf(zoom, 0.0002)
	var extra := 16.0 if hovered else 0.0
	var pw := maxf(46.0, float(lbl.length() * 7 + 16) + extra) / z
	var ph := 21.0 / z
	return Rect2(mid - Vector2(pw * 0.5, ph * 0.5), Vector2(pw, ph))

func hit(gp: Vector2, zoom: float) -> String:
	if not is_instance_valid(root_layer):
		return ""
	var pad := 6.0 / maxf(zoom, 0.0002)
	for h in dimension_handles(root_layer, zoom):
		if bool(h["draggable"]):
			var pr := _pill_rect(h["mid"] as Vector2, String(h["label"]), zoom, true).grow(pad)
			if pr.has_point(gp):
				return String(h["id"])
	return ""

func update_cursor(zoom: float) -> void:
	var active_id := drag_constraint_id if drag_constraint_id != "" else hover_constraint_id
	if active_id == "":
		if _cursor_applied:
			_cursor_applied = false
			Input.set_default_cursor_shape(Input.CURSOR_ARROW)
		return
	var dir := _drag_dir
	if drag_constraint_id == "" and is_instance_valid(root_layer):
		for h in dimension_handles(root_layer, zoom):
			if String(h["id"]) == active_id:
				dir = h["dir"] as Vector2
				break
	_cursor_applied = true
	if absf(dir.x) >= absf(dir.y) * 1.4:
		Input.set_default_cursor_shape(Input.CURSOR_HSIZE)
	elif absf(dir.y) >= absf(dir.x) * 1.4:
		Input.set_default_cursor_shape(Input.CURSOR_VSIZE)
	else:
		Input.set_default_cursor_shape(Input.CURSOR_DRAG)

func begin(cid: String, gp: Vector2, zoom: float = 1.0) -> void:
	drag_constraint_id = cid
	_drag_p0 = gp
	_drag_dir = Vector2.RIGHT
	for h in dimension_handles(root_layer, zoom):
		if String(h["id"]) == cid:
			_drag_dir = h["dir"] as Vector2
			break
	var sys := Solver.get_system(root_layer)
	for c in (sys.get("constraints", []) as Array):
		if c is Dictionary and String(c.get("id", "")) == cid:
			_drag_val0 = float(c.get("value", 100.0))
			break
	update_cursor(zoom)

func update(gp: Vector2) -> void:
	if drag_constraint_id == "" or not is_instance_valid(root_layer):
		return
	var sys := Solver.get_system(root_layer)
	var delta := (gp - _drag_p0).dot(_drag_dir)
	for c in (sys.get("constraints", []) as Array):
		if c is Dictionary and String(c.get("id", "")) == drag_constraint_id:
			var signed_t := String(c.get("type", "")) in ["hdistance", "vdistance"]
			var nv := snappedf(_drag_val0 + delta, 1.0)
			c["value"] = nv if signed_t else maxf(1.0, nv)
			c.erase("value_expr")
			Solver.solve(sys, _nodes_map(root_layer), String(c.get("a", "")))
			break

func finish() -> void:
	drag_constraint_id = ""
	update_cursor(1.0)
	refresh_panel(root_layer)

## Foto de una capa CAD para Ctrl+Z: su sistema de restricciones + todas sus
## figuras (posición, tamaño, giro, curvas, puntos de pincel y restricciones
## de nodos Bézier). Lo usan el panel CAD, el menú contextual y las cotas.
static func snapshot_layer(layer: Node) -> Array:
	const HU = preload("res://script_gdscript/tools/move/handle_undo.gd")
	if not is_instance_valid(layer):
		return []
	var nodes: Array = []
	for c in layer.get_children():
		if c is Node2D and not c.has_meta(&"_vectopen_internal"):
			nodes.append(c)
	return HU.snapshot([layer], [Solver.DOC_META]) \
		+ HU.snapshot(nodes, ["effects", Solver.BezierCAD.PATH_META], true, ["curve", "subpaths", "points"])

## Vuelve a leer las cotas en el panel CAD (tras soltar, deshacer o rehacer).
static func refresh_panel(layer: Node) -> void:
	if is_instance_valid(layer) and layer.get_tree():
		var cp := layer.get_tree().root.find_child("cad", true, false)
		if is_instance_valid(cp) and cp.has_method("sync"):
			cp.sync()

func draw(c: Node2D, zoom: float) -> void:
	if not is_instance_valid(root_layer) or not is_instance_valid(c):
		return
	var z := maxf(zoom, 0.0002)
	var lw := 1.25 / z
	var ext_lw := 1.0 / z
	var tick := 5.0 / z
	var arr := 5.5 / z
	var dot_r := 3.2 / z
	var font := ThemeDB.fallback_font
	var fs := 11

	for h in dimension_handles(root_layer, z):
		var pa := c.to_local(h["a"])
		var pb := c.to_local(h["b"])
		var pae := c.to_local(h["a_ext"])
		var pbe := c.to_local(h["b_ext"])
		var mid := c.to_local(h["mid"])
		var t := String(h["type"])
		var active := String(h["id"]) == hover_constraint_id or String(h["id"]) == drag_constraint_id
		var col := COL_HOV if active else COL_DIM

		if bool(h["draggable"]):
			# 1. Puntos de anclaje en los centros reales para ver con claridad qué se une
			c.draw_circle(pa, dot_r, col)
			c.draw_circle(pb, dot_r, col)
			# 2. Líneas de extensión (witness lines) discontinuas proyectadas HACIA AFUERA
			c.draw_dashed_line(pa, pae, COL_HOV if active else COL_EXT, ext_lw, 4.0 / z, true)
			c.draw_dashed_line(pb, pbe, COL_HOV if active else COL_EXT, ext_lw, 4.0 / z, true)
			# 3. Línea de cota principal fuera de los objetos con flechas técnicas
			var diff := pbe - pae
			var ln := diff.length()
			c.draw_line(pae, pbe, col, lw * (1.35 if active else 1.0), true)
			if ln > 6.0 / z:
				var d := diff / ln
				var perp := Vector2(-d.y, d.x)
				c.draw_line(pae - perp * tick, pae + perp * tick, col, lw, true)
				c.draw_line(pbe - perp * tick, pbe + perp * tick, col, lw, true)
				if ln > 24.0 / z:
					c.draw_line(pae, pae + d * arr + perp * (arr * 0.45), col, lw, true)
					c.draw_line(pae, pae + d * arr - perp * (arr * 0.45), col, lw, true)
					c.draw_line(pbe, pbe - d * arr + perp * (arr * 0.45), col, lw, true)
					c.draw_line(pbe, pbe - d * arr - perp * (arr * 0.45), col, lw, true)
			# 4. Píldora interactiva despejada (con indicadores ‹ › al pasar el ratón)
			var raw_lbl := String(h["label"])
			var lbl := ("‹ " + raw_lbl + " ›") if active else raw_lbl
			var r := _pill_rect(mid, raw_lbl, z, active)
			c.draw_rect(r, COL_BG, true)
			c.draw_rect(r, col, false, lw * (1.4 if active else 1.0))
			if font:
				_text(c, font, mid + Vector2(-r.size.x * 0.46, 4.0 / z), lbl, fs, COL_TXT, z, HORIZONTAL_ALIGNMENT_CENTER, r.size.x * 0.92 * z)
		elif t == "tangent":
			# Indicador limpio y compacto justo en el punto de tangencia (sin caja oscura grande)
			c.draw_dashed_line(pa, pb, COL_EXT, ext_lw * 0.85, 4.0 / z, true)
			var br := 8.5 / z
			c.draw_circle(mid, br, COL_BG_BADGE)
			c.draw_arc(mid, br, 0.0, TAU, 20, col, lw, true)
			c.draw_circle(mid, 2.4 / z, col)
		else:
			# Relaciones secundarias (―, │, ∥, ⊥, =, ⇄): chip circular pequeño fuera de las figuras
			c.draw_dashed_line(pa, pae, COL_EXT, ext_lw * 0.75, 4.0 / z, true)
			c.draw_dashed_line(pb, pbe, COL_EXT, ext_lw * 0.75, 4.0 / z, true)
			c.draw_dashed_line(pae, pbe, COL_EXT, ext_lw, 4.0 / z, true)
			var br2 := 9.0 / z
			var lbl2 := String(h["label"])
			if lbl2.length() > 2 and font:
				# Etiquetas de palabra («fijo», «centro», «borde izq.»): píldora
				var tw := font.get_string_size(lbl2, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x / z
				var pr2 := Rect2(mid - Vector2(tw * 0.5 + 6.0 / z, 9.0 / z), Vector2(tw + 12.0 / z, 18.0 / z))
				c.draw_rect(pr2, COL_BG_BADGE, true)
				c.draw_rect(pr2, col, false, lw)
				_text(c, font, Vector2(pr2.position.x + 6.0 / z, mid.y + 4.0 / z), lbl2, fs, COL_TXT, z)
				continue
			c.draw_circle(mid, br2, COL_BG_BADGE)
			c.draw_arc(mid, br2, 0.0, TAU, 20, col, lw, true)
			if font:
				_text(c, font, mid + Vector2(-br2 * 0.7, 3.5 / z), String(h["label"]), fs, COL_TXT, z, HORIZONTAL_ALIGNMENT_CENTER, br2 * 1.4 * z)

## Texto a tamaño FIJO en pantalla (antes crecía con el zoom).
static func _text(c: Node2D, font: Font, pos: Vector2, txt: String, fs: int, col: Color, z: float, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	c.draw_set_transform(pos, 0.0, Vector2(1.0 / z, 1.0 / z))
	c.draw_string(font, Vector2.ZERO, txt, align, width, fs, col)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
