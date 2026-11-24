# =============================================================================
# RUTA: res://script_gdscript/tools/move/layout_handles.gd
# TIRADORES DEL CONTENEDOR (Auto Layout) seleccionado, como en Figma:
#   · franja ROSA del margen interior con su tirador ▮ (arrastrar = margen);
#   · huecos ROSA entre elementos con su tirador ▮ (arrastrar = separación).
# En vivo y UN paso de deshacer al soltar. Misma forma que light_handles.gd.
# =============================================================================
extends RefCounted

const AL = preload("res://script_gdscript/shapes/auto_layout.gd")
const GRAB_PX := 8.0
const PINK := Color(0.95, 0.28, 0.55)

var layout: Node2D = null
var hover := ""
var drag := ""
var _before := {}
var _start := Vector2.ZERO
var _orig := 0.0

static func target(sel: Array) -> Node2D:
	if sel.size() != 1 or not is_instance_valid(sel[0]) or not AL.is_layout(sel[0]):
		return null
	var mode := String(AL.params(sel[0])["mode"])
	return sel[0] if mode in ["row", "column", "grid", "wrap"] else null

func _main() -> int:
	return 1 if String(AL.params(layout)["mode"]) == "column" else 0

## Cajas de los elementos y del contenido (coordenadas del contenedor).
func _geom() -> Dictionary:
	var p := AL.params(layout)
	var its := AL.items(layout)
	var boxes: Array = []
	var content := Rect2()
	for i in its.size():
		var b: Rect2 = AL.box(its[i])
		boxes.append(b)
		content = b if i == 0 else content.merge(b)
	var bg := AL.background(layout)
	var outer: Rect2 = AL.box(bg) if bg else content.grow(float(p["padding"]))
	return {"boxes": boxes, "outer": outer, "pad": float(p["padding"]), "gap": float(p["gap"])}

## Tiradores (globales): "pad" y "gap_i".
func points() -> Dictionary:
	var out := {}
	if not is_instance_valid(layout):
		return out
	var g := _geom()
	var xf := layout.global_transform
	var outer: Rect2 = g["outer"]
	var pad: float = g["pad"]
	out["pad"] = xf * Vector2(outer.position.x + pad * 0.5, outer.get_center().y)
	var mode := String(AL.params(layout)["mode"])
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
	return out

func hit(gm: Vector2, zoom: float) -> String:
	var tol := GRAB_PX / maxf(zoom, 0.0001)
	var pts := points()
	for key in pts:
		if gm.distance_to(pts[key]) <= tol:
			return key
	return ""

func begin(key: String, gm: Vector2) -> void:
	drag = key
	_start = gm
	_before = (layout.get_meta(AL.META) as Dictionary).duplicate()
	_orig = float(AL.params(layout)["padding" if key == "pad" else "gap"])

func update(gm: Vector2) -> void:
	if drag == "" or not is_instance_valid(layout):
		return
	var d_local: Vector2 = layout.global_transform.basis_xform_inv(gm - _start)
	if drag == "pad":
		# el tirador está en el centro de la franja: margen = 2 × desplazamiento
		AL.write_prop(layout, "layout_padding", maxf(0.0, _orig + d_local.x * 2.0))
	else:
		AL.write_prop(layout, "layout_gap", maxf(0.0, _orig + d_local[_main()]))

func finish() -> void:
	if drag == "" or not is_instance_valid(layout):
		drag = ""
		return
	var g := layout
	var before := _before.duplicate()
	var after := (g.get_meta(AL.META) as Dictionary).duplicate()
	var what := "margen" if drag == "pad" else "separación"
	drag = ""
	if var_to_str(after) == var_to_str(before):
		return
	var hm: Node = (Engine.get_main_loop() as SceneTree).root.get_node_or_null("HistoryManager")
	if hm:
		hm.register_action("Contenedor · " + what)
		hm.add_do(func() -> void:
			if is_instance_valid(g):
				g.set_meta(AL.META, after.duplicate())
				AL.apply(g))
		hm.add_undo(func() -> void:
			if is_instance_valid(g):
				g.set_meta(AL.META, before.duplicate())
				AL.apply(g))
		hm.commit()

func cancel() -> void:
	if drag != "" and is_instance_valid(layout):
		layout.set_meta(AL.META, _before.duplicate())
		AL.apply(layout)
	drag = ""

## Franjas rosa (margen y huecos) y tiradores.
func draw(c: Node2D, zoom: float) -> void:
	if not is_instance_valid(layout):
		return
	var k := 1.0 / maxf(zoom, 0.0002)
	var g := _geom()
	var outer: Rect2 = g["outer"]
	var pad: float = g["pad"]
	var to_c := c.get_global_transform().affine_inverse() * layout.global_transform
	var show_pad := hover == "pad" or drag == "pad"
	var show_gap := hover.begins_with("gap") or drag.begins_with("gap")
	# margen interior: las cuatro franjas
	if pad > 0.0:
		var inner := outer.grow(-pad)
		for r in [Rect2(outer.position, Vector2(pad, outer.size.y)), Rect2(Vector2(inner.end.x, outer.position.y), Vector2(pad, outer.size.y)),
				Rect2(outer.position, Vector2(outer.size.x, pad)), Rect2(Vector2(outer.position.x, inner.end.y), Vector2(outer.size.x, pad))]:
			var pts := PackedVector2Array([to_c * r.position, to_c * Vector2(r.end.x, r.position.y), to_c * r.end, to_c * Vector2(r.position.x, r.end.y)])
			c.draw_colored_polygon(pts, Color(PINK, 0.22 if show_pad else 0.10))
	# huecos
	var mode := String(AL.params(layout)["mode"])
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
				r = Rect2(Vector2(a.end.x, outer.position.y + pad), Vector2(b.position.x - a.end.x, outer.size.y - pad * 2.0))
			else:
				r = Rect2(Vector2(outer.position.x + pad, a.end.y), Vector2(outer.size.x - pad * 2.0, b.position.y - a.end.y))
			if r.size.x > 0.0 and r.size.y > 0.0:
				var pts2 := PackedVector2Array([to_c * r.position, to_c * Vector2(r.end.x, r.position.y), to_c * r.end, to_c * Vector2(r.position.x, r.end.y)])
				c.draw_colored_polygon(pts2, Color(PINK, 0.25 if show_gap else 0.12))
	# tiradores
	var inv := c.get_global_transform().affine_inverse()
	var main2 := _main()
	for key in points():
		var p: Vector2 = inv * points()[key]
		var on: bool = hover == key or drag == key
		var vertical: bool = key == "pad" or main2 == 0
		var sz := Vector2(4, 14) if vertical else Vector2(14, 4)
		sz *= (1.3 if on else 1.0) * k
		var rr := Rect2(p - sz * 0.5, sz)
		c.draw_rect(rr, Color.WHITE, true)
		c.draw_rect(rr, PINK, false, 1.4 * k)
	# valor mientras se arrastra
	if drag != "":
		var val := float(AL.params(layout)["padding" if drag == "pad" else "gap"])
		var at: Vector2 = inv * points().get(drag, layout.global_position)
		c.draw_string(ThemeDB.fallback_font, at + Vector2(10, -10) * k, "%d px" % roundi(val), HORIZONTAL_ALIGNMENT_LEFT, -1, int(12.0 * k), PINK)
