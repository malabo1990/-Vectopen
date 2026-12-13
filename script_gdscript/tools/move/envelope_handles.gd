# =============================================================================
# RUTA: res://script_gdscript/tools/move/envelope_handles.gd
# TIRADORES DIRECTOS EN EL LIENZO PARA LA MALLA ENVOLVENTE (Envelope Warp).
# Dibuja la rejilla de control (2×2 o 3×3) sobre el objeto seleccionado y
# permite arrastrar cualquier nodo de control en vivo directamente en el lienzo.
# =============================================================================
extends RefCounted

const EnvelopeWarp = preload("res://script_gdscript/shapes/envelope_warp.gd")
const TextShapeFx = preload("res://script_gdscript/text/text_shape_fx.gd")

const HIT_PX := 12.0
const COL_GRID := Color(0.20, 0.72, 0.96, 0.75)
const COL_NODE := Color(1.0, 1.0, 1.0, 1.0)
const COL_NODE_HOV := Color(0.96, 0.65, 0.14, 1.0)
const COL_EDGE := Color(0.14, 0.18, 0.25, 0.95)

var host: Node2D = null
var drag_idx := -1
var hover_idx := -1

static func target(selected: Array) -> Node2D:
	if selected.size() != 1:
		return null
	var n = selected[0]
	if is_instance_valid(n) and n is Node2D and EnvelopeWarp.is_enveloped(n) and n.is_visible_in_tree():
		return n as Node2D
	return null

static func _local_bounds(n: Node2D) -> Rect2:
	if n.has_node("DisplayLabel"):
		var dl := n.get_node("DisplayLabel") as Control
		if dl != null and dl.size.x > 1.0 and dl.size.y > 1.0:
			return Rect2(dl.position, dl.size)
	if n.has_method("get_evaluated_geometry"):
		var rings: Array = n.get_evaluated_geometry()
		var mn := Vector2(INF, INF)
		var mx := Vector2(-INF, -INF)
		for r in rings:
			for p in (r as PackedVector2Array):
				mn = mn.min(p)
				mx = mx.max(p)
		if mn.x <= mx.x and mn.y <= mx.y:
			return Rect2(mn, mx - mn)
	if "size" in n and n.get("size") is Vector2:
		var sz: Vector2 = n.get("size")
		return Rect2(-sz * 0.5, sz)
	if n.has_method("get_effect_points"):
		var pts: PackedVector2Array = n.get_effect_points()
		if not pts.is_empty():
			var r := Rect2(pts[0], Vector2.ZERO)
			for p in pts:
				r = r.expand(p)
			return r
	return Rect2(-60, -30, 120, 60)

static func world_points(n: Node2D) -> Array:
	if not is_instance_valid(n) or not EnvelopeWarp.is_enveloped(n):
		return []
	var g: Dictionary = n.get_meta(EnvelopeWarp.META)
	var pts: Array = g.get("points", [])
	var b := _local_bounds(n)
	var xf := n.get_global_transform()
	var out: Array = []
	for uv in pts:
		var v: Vector2 = uv
		out.append(xf * (b.position + Vector2(v.x * b.size.x, v.y * b.size.y)))
	return out

func hit(gp: Vector2, zoom: float) -> int:
	if not is_instance_valid(host):
		return -1
	var wpts := world_points(host)
	var r := HIT_PX / maxf(zoom, 0.0002)
	for i in wpts.size():
		if gp.distance_to(wpts[i]) <= r:
			return i
	return -1

func begin(idx: int) -> void:
	drag_idx = idx

func update(gp: Vector2) -> void:
	if drag_idx < 0 or not is_instance_valid(host):
		return
	var b := _local_bounds(host)
	if b.size.x < 0.001 or b.size.y < 0.001:
		return
	var lp := host.get_global_transform().affine_inverse() * gp
	var uv := Vector2((lp.x - b.position.x) / b.size.x, (lp.y - b.position.y) / b.size.y)
	EnvelopeWarp.set_control_point(host, drag_idx, uv)
	if TextShapeFx.has_shape(host):
		TextShapeFx.sync(host)
	host.queue_redraw()

func finish() -> void:
	drag_idx = -1

func draw(c: Node2D, zoom: float) -> void:
	if not is_instance_valid(host) or not is_instance_valid(c):
		return
	var g: Dictionary = host.get_meta(EnvelopeWarp.META, {})
	var cols := maxi(2, int(g.get("cols", 2)))
	var rows := maxi(2, int(g.get("rows", 2)))
	var wpts := world_points(host)
	if wpts.size() != cols * rows:
		return
	var z := maxf(zoom, 0.0002)
	var lw := 1.25 / z
	var lpts: Array[Vector2] = []
	for wp in wpts:
		lpts.append(c.to_local(wp))
	for j in rows:
		for i in cols:
			var idx := j * cols + i
			if i + 1 < cols:
				c.draw_line(lpts[idx], lpts[idx + 1], COL_GRID, lw, true)
			if j + 1 < rows:
				c.draw_line(lpts[idx], lpts[idx + cols], COL_GRID, lw, true)
	for k in lpts.size():
		var active := (k == drag_idx or k == hover_idx)
		var rad := (6.0 if active else 4.5) / z
		c.draw_circle(lpts[k], rad, COL_NODE_HOV if active else COL_NODE)
		c.draw_arc(lpts[k], rad, 0.0, TAU, 16, COL_EDGE, lw, true)
