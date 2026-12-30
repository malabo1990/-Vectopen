# =============================================================================
# RUTA: res://script_gdscript/shapes/auto_layout.gd
# AUTO LAYOUT PRO (Flexbox + CSS Grid avanzado, estilo Figma / Webflow):
#   · Modos: "row" (Flex H), "column" (Flex V), "grid" (CSS Grid 2D), "wrap" (Flex-wrap)
#   · Flex avanzado: align (start/center/end/space-between/space-around/space-evenly),
#     cross (start/center/end/stretch), reverse, flex-grow proporcional por hijo,
#     align-self por hijo, posición absoluta (flota sin romper el flujo)
#   · Grid 2D avanzado: columnas (1..64), tracks proporcionales ("equal", "auto",
#     o patrón CSS fr como "1fr 2fr 1fr"), col_gap y row_gap independientes,
#     col_span y row_span por hijo con empaquetado 2D automático
#   · Margen interior uniforme o 4 lados independientes (Arr/Der/Abj/Izq)
#   · 100% retrocompatible con proyectos .vtp existentes y con Undo/Redo.
# =============================================================================
extends RefCounted

const META := "layout"
const BG_META := "layout_bg"
const GROUP := "_vectopen_layout"
const MODES := ["row", "column", "grid", "wrap"]
const ALIGNS := ["start", "center", "end", "space-between", "space-around", "space-evenly"]
const CROSSES := ["start", "center", "end", "stretch"]
const DEFAULTS := {
	"mode": "row",
	"gap": 16.0,
	"row_gap": -1.0,           # < 0 = usa el mismo valor que gap
	"padding": 16.0,
	"pad_individual": false,
	"pad_top": 16.0,
	"pad_right": 16.0,
	"pad_bottom": 16.0,
	"pad_left": 16.0,
	"align": "start",
	"cross": "start",
	"reverse": false,
	"columns": 3,
	"grid_tracks": "equal",    # "equal" | "auto" | patrón fr p.ej. "1fr 2fr 1fr"
	"wrap_width": 600.0,
	"size_w": 0.0,             # ancho / alto propios del contenedor (0 = automático)
	"size_h": 0.0,
	"auto": true,
}

## Ajustes de CADA hijo (meta en el hijo).
const ITEM_META := "layout_item"
const ITEM_DEFAULTS := {
	"margin": 0.0,
	"min": 0.0,
	"max": 0.0,
	"fill": false,
	"grow": 0.0,               # peso flex-grow (0 = fijo; >0 = proporcional; fill=true equivale a >=1)
	"align_self": "auto",      # "auto" | "start" | "center" | "end" | "stretch"
	"col_span": 1,             # Grid: cuántas columnas ocupa este elemento (1..12)
	"row_span": 1,             # Grid: cuántas filas ocupa este elemento (1..12)
	"absolute": false,         # Ignora el flujo del contenedor (como Figma Absolute Position)
}

static var recorder: Callable = Callable()
static var _busy := false
static var _scheduled := false

static func is_layout(n: Node) -> bool:
	return is_instance_valid(n) and n.has_meta(META)

static func params(g: Node) -> Dictionary:
	var p := DEFAULTS.duplicate()
	if is_instance_valid(g):
		p.merge(g.get_meta(META, {}) as Dictionary, true)
	if float(p["size_w"]) > 0.0 and String(p["mode"]) == "wrap":
		# con ancho propio, la línea salta donde acaba el contenedor
		var ep := effective_padding(p)
		p["wrap_width"] = maxf(10.0, float(p["size_w"]) - ep.w - ep.y)
	return p

## Hueco interior FIJO del contenedor; 0 en un eje = automático.
static func fixed_inner(p: Dictionary, bg: Node2D) -> Vector2:
	var ep := effective_padding(p)
	var pads := Vector2(ep.w + ep.y, ep.x + ep.z)
	if bg and not bool(p["auto"]):
		return (box(bg).size - pads).max(Vector2.ZERO)
	var f := Vector2.ZERO
	if float(p["size_w"]) > 0.0:
		f.x = maxf(1.0, float(p["size_w"]) - pads.x)
	if float(p["size_h"]) > 0.0:
		f.y = maxf(1.0, float(p["size_h"]) - pads.y)
	return f

# ── tamaño del contenedor (arrastrar sus bordes, W/H del inspector) ──────────
## Caja exterior: la del fondo o, sin él, la de los elementos con sus márgenes.
static func outer_box(g: Node2D) -> Rect2:
	var bg := background(g)
	if bg:
		return box(bg)
	var r := items_box(g)
	var ep := effective_padding(params(g))
	return Rect2(r.position - Vector2(ep.w, ep.x), r.size + Vector2(ep.w + ep.y, ep.x + ep.z))

static func items_box(g: Node2D) -> Rect2:
	var r := Rect2()
	var its := items(g)
	for i in its.size():
		r = box(its[i]) if i == 0 else r.merge(box(its[i]))
	return r

## Foto para deshacer: ajustes, fondo, y sitio y tamaño de cada elemento.
static func capture(g: Node2D) -> Dictionary:
	var kids: Array = []
	for c in g.get_children():
		if c is Node2D and not _skip(c):
			kids.append([c, (c as Node2D).position, c.get("size") if _resizable(c) else null, (c.get_meta(NAT_META) as Dictionary) if c.has_meta(NAT_META) else null])
	var bg := background(g)
	return {"meta": (g.get_meta(META) as Dictionary).duplicate(true), "bg": bg, "kids": kids,
		"outer": outer_box(g), "sel": box(bg) if bg else items_box(g)}

static func restore(g: Node2D, st: Dictionary, keep_bg := false) -> void:
	var cur := background(g)
	var want = st["bg"]
	if not keep_bg and cur != want:
		if cur:
			g.remove_child(cur)
		if is_instance_valid(want) and want.get_parent() == null:
			g.add_child(want)
			g.move_child(want, 0)
	for k in st["kids"]:
		var n = k[0]
		if not is_instance_valid(n) or n.get_parent() != g:
			continue
		if k[2] is Vector2 and n.get("size") != k[2]:
			_set_size(n, k[2])
		if k[3] == null:
			n.remove_meta(NAT_META)
		else:
			n.set_meta(NAT_META, (k[3] as Dictionary).duplicate(true))
		_move(n, (k[1] as Vector2) - n.position)
	g.set_meta(META, (st["meta"] as Dictionary).duplicate(true))
	apply(g)

## Lleva el contenedor a la caja `want` partiendo de la foto `st`. Nunca queda
## menor que su contenido; `anchor` (0..1 por eje) es el punto que no se mueve.
static func resize_to(g: Node2D, st: Dictionary, want: Rect2, anchor: Vector2) -> void:
	var o: Rect2 = st["outer"]
	var ch := [absf(want.size.x - o.size.x) >= 0.5, absf(want.size.y - o.size.y) >= 0.5]
	if not ch[0] and not ch[1] and want.position.is_equal_approx(o.position):
		restore(g, st)
		return
	restore(g, st, true)
	var bg := ensure_background(g)
	var p: Dictionary = (st["meta"] as Dictionary).duplicate(true)
	p.erase("size_prev")
	if not bool(p.get("auto", true)):
		p["auto"] = true   # tamaño fijo antiguo: pasa a ancho y alto propios
		p["size_w"] = o.size.x
		p["size_h"] = o.size.y
	if ch[0]:
		p["size_w"] = maxf(1.0, roundf(want.size.x))
	if ch[1]:
		p["size_h"] = maxf(1.0, roundf(want.size.y))
	g.set_meta(META, p)
	_move(bg, o.position - box(bg).position)
	apply(g)
	var real := box(bg)
	var pos := want.position + (want.size - real.size) * anchor
	if not pos.is_equal_approx(real.position):
		_move(bg, pos - real.position)
		apply(g)

static func item_params(c: Node) -> Dictionary:
	var p := ITEM_DEFAULTS.duplicate()
	if is_instance_valid(c):
		p.merge(c.get_meta(ITEM_META, {}) as Dictionary, true)
	return p

## Devuelve Vector4(top, right, bottom, left) efectivos del contenedor.
static func effective_padding(p: Dictionary) -> Vector4:
	if bool(p.get("pad_individual", false)):
		return Vector4(
			maxf(0.0, float(p.get("pad_top", p.get("padding", 16.0)))),
			maxf(0.0, float(p.get("pad_right", p.get("padding", 16.0)))),
			maxf(0.0, float(p.get("pad_bottom", p.get("padding", 16.0)))),
			maxf(0.0, float(p.get("pad_left", p.get("padding", 16.0))))
		)
	var u := maxf(0.0, float(p.get("padding", 16.0)))
	return Vector4(u, u, u, u)

static func effective_row_gap(p: Dictionary) -> float:
	var rg := float(p.get("row_gap", -1.0))
	return maxf(0.0, float(p.get("gap", 16.0))) if rg < 0.0 else maxf(0.0, rg)

## Parsea patrón de pistas de rejilla (p.ej. "1fr 2fr 1fr" o "1 2 1") a pesos > 0.
## Devuelve Array vacio si el modo es "equal" o "auto".
static func parse_track_weights(spec: String, cols: int) -> Array[float]:
	var s := spec.strip_edges().to_lower()
	if s.is_empty() or s == "equal" or s == "auto":
		return []
	var tokens := s.replace(",", " ").replace(":", " ").split(" ", false)
	var out: Array[float] = []
	for tok in tokens:
		var clean := tok.trim_suffix("fr").trim_suffix("%").strip_edges()
		if clean.is_valid_float():
			out.append(maxf(0.1, clean.to_float()))
	if out.is_empty():
		return []
	while out.size() < cols:
		out.append(out[out.size() % maxi(1, tokens.size())])
	if out.size() > cols:
		out.resize(cols)
	return out

## ¿Se puede cambiar el tamaño del objeto (rectángulo, elipse, polígono…)?
static func _resizable(n: Node) -> bool:
	return "size" in n and n.get("size") is Vector2

## Cambia el tamaño de `n` en el eje `axis` a `s` (su caja), si se puede.
static func _resize_main(n: Node2D, axis: int, cur: float, s: float) -> void:
	if not _resizable(n) or absf(cur - s) < 0.01 or cur <= 0.0 or s < 1.0:
		return
	var sz: Vector2 = n.get("size")
	var own: float = sz[axis]
	sz[axis] = maxf(1.0, sz[axis] + (s - cur))
	_set_size(n, sz)
	var nat: Dictionary = (n.get_meta(NAT_META, {}) as Dictionary).duplicate()
	var k: String = "xy"[axis]
	var had = nat.get(k)
	nat[k] = [had[0] if had is Array and absf(float(had[1]) - own) < 0.02 else own, sz[axis]]
	n.set_meta(NAT_META, nat)

## Tamaño PROPIO de un elemento que el contenedor estira o limita: {eje: [propio,
## puesto]}. Así, al deshacer o quitar «estirar», «llenar», mínimo o máximo,
## recupera el suyo (2026-12-23: se quedaba con el estirado).
const NAT_META := "layout_nat"

static func _set_size(n: Node2D, sz: Vector2) -> void:
	n.set("size", sz)
	if n.has_method("set_doc_extent"):
		n.set_doc_extent(DVec2.from_v2(sz))

## Cada elemento vuelve a su tamaño propio antes de colocar. Si alguien lo
## cambió a mano entretanto, ese es ahora el propio.
static func _to_natural(its: Array) -> void:
	for n in its:
		if not n.has_meta(NAT_META) or not _resizable(n):
			continue
		var nat: Dictionary = n.get_meta(NAT_META)
		n.remove_meta(NAT_META)
		var sz: Vector2 = n.get("size")
		var to := sz
		for i in 2:
			var v = nat.get("xy"[i])
			if v is Array and v.size() == 2 and absf(float(v[1]) - sz[i]) < 0.02:
				to[i] = float(v[0])
		if to != sz:
			_set_size(n, to)

# ── relleno y trazo del contenedor (en su caja de fondo) ─────────────────────
const BG_PROPS := ["fill_color", "fill_paint", "stroke_color", "stroke_paint", "stroke_width",
	"stroke_align", "stroke_style", "corner_radius", "corner_tl", "corner_tr", "corner_br", "corner_bl"]
const _BG_DEFAULTS := {"fill_color": Color(1, 1, 1, 0), "stroke_color": Color(0, 0, 0, 1),
	"stroke_width": 0.0, "corner_radius": 0.0}

static func bg_prop(prop: String) -> bool:
	# TODO el trazo va al fondo: tipo, guiones, unión, extremos, perfil…
	# (2026-12-22: antes solo color, grosor, posición y estilo; el resto se
	# guardaba en el grupo y no hacía nada).
	return prop in BG_PROPS or prop.begins_with("stroke_") or prop.begins_with("corner_style")

static func bg_default(prop: String) -> Variant:
	match prop:
		"fill_paint": return {"type": "solid", "color": Color(1, 1, 1, 0)}
		"stroke_paint": return {"type": "solid", "color": Color(0, 0, 0, 1)}
	return _BG_DEFAULTS.get(prop, null)

static func ensure_background(g: Node2D) -> Node2D:
	var bg := background(g)
	if bg:
		return bg
	var its := items(g)
	var r := Rect2()
	for i in its.size():
		var b: Rect2 = box(its[i])
		r = b if i == 0 else r.merge(b)
	var ep := effective_padding(params(g))
	r.position -= Vector2(ep.w, ep.x)
	r.size += Vector2(ep.w + ep.y, ep.x + ep.z)
	var rect := VectorRectangle.new()
	rect.name = "Fondo"
	rect.size = r.size.max(Vector2(1, 1))
	rect.position = r.get_center()
	rect.fill_color = Color(1, 1, 1, 0)
	rect.stroke_width = 0.0
	rect.set_meta(BG_META, true)
	g.add_child(rect)
	g.move_child(rect, 0)
	if rect.has_method("set_doc_position"):
		rect.set_doc_position(DVec2.from_v2(rect.position))
	apply(g)
	return rect

static func _tree() -> SceneTree:
	return Engine.get_main_loop() as SceneTree

# ── cajas ────────────────────────────────────────────────────────────────────
static func box(n: Node2D) -> Rect2:
	var pts := PackedVector2Array()
	if n.has_method("get_effect_points"):
		pts = n.get_effect_points()
	elif n is Line2D:
		pts = (n as Line2D).points
	elif n is Sprite2D and (n as Sprite2D).texture:
		var s := (n as Sprite2D).texture.get_size()
		pts = PackedVector2Array([-s / 2.0, s / 2.0]) if (n as Sprite2D).centered else PackedVector2Array([Vector2.ZERO, s])
	elif n.has_meta("shape_type") and String(n.get_meta("shape_type")).begins_with("text"):
		var w := float(n.get_meta("width", 100.0))
		var h := float(n.get_meta("height", 30.0))
		pts = PackedVector2Array([Vector2.ZERO, Vector2(w, h)])
	if pts.is_empty():
		var r := Rect2()
		var first := true
		for c in n.get_children():
			if c is Node2D and not _skip(c):
				var b := box(c)
				if b.size == Vector2.ZERO and b.position == Vector2.ZERO:
					continue
				b = Rect2(n.transform * b.position, Vector2.ZERO).expand(n.transform * b.end)
				r = b if first else r.merge(b)
				first = false
		return r
	var out := Rect2(n.transform * pts[0], Vector2.ZERO)
	for p in pts:
		out = out.expand(n.transform * p)
	return out

static func _skip(c: Node) -> bool:
	return String(c.name).begins_with("_") or c.has_meta(&"_vectopen_internal")

static func _move(n: Node2D, delta: Vector2) -> void:
	if delta.length_squared() < 0.000001:
		return
	if n is VectorShape:
		(n as VectorShape).set_doc_position(DVec2.from_v2(n.position + delta))
	else:
		n.position += delta

## Hijos visibles que participan en el flujo del contenedor (excluye fondo y absolutos).
static func items(g: Node) -> Array:
	return g.get_children().filter(func(c) -> bool:
		return c is Node2D and not _skip(c) and not c.has_meta(BG_META) and (c as Node2D).visible \
			and not bool(item_params(c).get("absolute", false)))

## Todos los hijos visibles del contenedor (incluidos los de posición absoluta).
static func all_items(g: Node) -> Array:
	return g.get_children().filter(func(c) -> bool:
		return c is Node2D and not _skip(c) and not c.has_meta(BG_META) and (c as Node2D).visible)

static func background(g: Node) -> Node2D:
	for c in g.get_children():
		if c is Node2D and c.has_meta(BG_META):
			return c
	return null

# ── colocar ──────────────────────────────────────────────────────────────────
## Mínimo / máximo y flex-grow proporcional en el eje principal (fila / columna).
static func _constrain_main(its: Array, main: int, fixed: Vector2, gap: float, margins: Array, sized := false) -> void:
	var grows: Array = []
	var grow_sum := 0.0
	var fixed_total := 0.0
	for i in its.size():
		var it: Node2D = its[i]
		var ip := item_params(it)
		var cur: float = (box(it) as Rect2).size[main]
		var s := cur
		if float(ip["min"]) > 0.0:
			s = maxf(s, float(ip["min"]))
		if float(ip["max"]) > 0.0:
			s = minf(s, float(ip["max"]))
		_resize_main(it, main, cur, s)
		var w := float(ip.get("grow", 0.0))
		if bool(ip.get("fill", false)) and w <= 0.0:
			w = 1.0
		if w > 0.0 and _resizable(it):
			grows.append([it, w, float(margins[i])])
			grow_sum += w
		else:
			fixed_total += (box(it) as Rect2).size[main] + float(margins[i]) * 2.0
	if grows.is_empty() or fixed[main] <= 0.0 or grow_sum <= 0.0:
		return
	var gaps_total := gap * maxf(its.size() - 1, 0)
	var avail_for_grows := fixed[main] - fixed_total - gaps_total
	if avail_for_grows <= 0.0:
		if not sized:
			return
		avail_for_grows = 1.0
	for triple in grows:
		var it: Node2D = triple[0]
		var w: float = triple[1]
		var m_side: float = triple[2]
		var ip := item_params(it)
		var cur: float = (box(it) as Rect2).size[main]
		var target := maxf(1.0, avail_for_grows * (w / grow_sum) - m_side * 2.0)
		if float(ip["min"]) > 0.0:
			target = maxf(target, float(ip["min"]))
		if float(ip["max"]) > 0.0:
			target = minf(target, float(ip["max"]))
		_resize_main(it, main, cur, target)

## Empaquetado 2D de CSS Grid con soporte para col_span y row_span.
## Devuelve [{col, row, cspan, rspan}, ...] + total_rows.
## Cada elemento va al primer hueco donde cabe, de izquierda a derecha y de arriba
## abajo. `first` guarda la primera columna libre de cada fila y `top` la primera
## fila con sitio: antes cada elemento volvía a mirar desde la primera celda
## (1000 elementos: 90 ms) y a partir de 256 filas daba error y no se colocaba.
static func _pack_grid(its: Array, cols: int) -> Dictionary:
	var occ := {} # Vector2i(c, r) -> true
	var first: Dictionary[int, int] = {}
	var top := 0
	var cells: Array = []
	var max_row := 0
	for it in its:
		var ip := item_params(it)
		var cspan := clampi(int(ip.get("col_span", 1)), 1, cols)
		var rspan := clampi(int(ip.get("row_span", 1)), 1, 12)
		var placed := false
		var r := top
		while not placed:   # siempre acaba: por debajo de max_row todo está libre
			for c in range(int(first.get(r, 0)), cols - cspan + 1):
				var ok := true
				for dr in rspan:
					for dc in cspan:
						if occ.has(Vector2i(c + dc, r + dr)):
							ok = false
							break
					if not ok:
						break
				if ok:
					for dr in rspan:
						for dc in cspan:
							occ[Vector2i(c + dc, r + dr)] = true
						var free := int(first.get(r + dr, 0))
						while free < cols and occ.has(Vector2i(free, r + dr)):
							free += 1
						first[r + dr] = free
					while int(first.get(top, 0)) >= cols:
						top += 1
					cells.append({"col": c, "row": r, "cspan": cspan, "rspan": rspan})
					max_row = maxi(max_row, r + rspan)
					placed = true
					break
			r += 1
	return {"cells": cells, "rows": max_row}

## Calcula las pistas reales de la rejilla (col_x, col_w, row_y, row_h, cells)
## para `apply()` y para los tiradores visuales de `layout_handles.gd`.
static func compute_grid_metrics(g: Node2D) -> Dictionary:
	var p := params(g)
	var its := items(g)
	if bool(p.get("reverse", false)):
		its.reverse()
	var cols := maxi(1, int(p["columns"]))
	var cgap := maxf(0.0, float(p["gap"]))
	var rgap := effective_row_gap(p)
	var ep := effective_padding(p)
	var bg := background(g)
	var origin: Vector2 = p.get("origin", Vector2.ZERO) if p.get("origin") is Vector2 else Vector2.ZERO
	var fixed := fixed_inner(p, bg)
	var sized := bool(p["auto"]) and fixed != Vector2.ZERO
	if bg:
		origin = box(bg).position
	var boxes: Array = []
	for it in its:
		boxes.append((box(it) as Rect2).grow(float(item_params(it)["margin"])))
	var packed := _pack_grid(its, cols)
	var cells: Array = packed["cells"]
	var rows: int = maxi(1, int(packed["rows"]))

	var tracks_spec := String(p.get("grid_tracks", "equal"))
	var weights := parse_track_weights(tracks_spec, cols)
	var col_w: Array[float] = []
	col_w.resize(cols)
	col_w.fill(0.0)
	var row_h: Array[float] = []
	row_h.resize(rows)
	row_h.fill(0.0)

	# 1. Calcular anchos y altos base por pista según contenido
	for i in boxes.size():
		var r: Rect2 = boxes[i]
		if sized:
			# lo que se estira a la celda no impide encoger la rejilla
			var ipz := item_params(its[i])
			var al := String(ipz.get("align_self", "auto"))
			var st_all: bool = (al if al != "auto" else String(p["cross"])) == "stretch"
			if _resizable(its[i]):
				if fixed.x > 0.0 and (st_all or bool(ipz.get("fill", false))):
					r.size.x = 8.0
				if fixed.y > 0.0 and st_all:
					r.size.y = 8.0
		var cl: Dictionary = cells[i]
		var c0 := int(cl["col"])
		var r0 := int(cl["row"])
		var cs := int(cl["cspan"])
		var rs := int(cl["rspan"])
		var each_w := (r.size.x - cgap * float(cs - 1)) / float(cs)
		var each_h := (r.size.y - rgap * float(rs - 1)) / float(rs)
		for dc in cs:
			col_w[c0 + dc] = maxf(col_w[c0 + dc], each_w)
		for dr in rs:
			row_h[r0 + dr] = maxf(row_h[r0 + dr], each_h)

	if not weights.is_empty():
		# Pistas proporcionales fr (p.ej. "1fr 2fr 1fr")
		var wsum := 0.0
		for w in weights:
			wsum += w
		var base_total := fixed.x - cgap * float(cols - 1) if fixed.x > 0.0 else 0.0
		if base_total <= 0.0:
			var unit := 0.0
			for ci in cols:
				unit = maxf(unit, col_w[ci] / maxf(weights[ci], 0.1))
			unit = maxf(unit, 40.0)
			for ci in cols:
				col_w[ci] = unit * weights[ci]
		else:
			for ci in cols:
				col_w[ci] = maxf(col_w[ci] if sized else 10.0, base_total * (weights[ci] / maxf(wsum, 0.001)))
	elif tracks_spec.strip_edges().to_lower() == "equal":
		var max_cw := 0.0
		for w in col_w:
			max_cw = maxf(max_cw, w)
		if fixed.x > 0.0:
			max_cw = maxf(max_cw if sized else 10.0, (fixed.x - cgap * float(cols - 1)) / float(cols))
		col_w.fill(max_cw)
	elif fixed.x > 0.0:
		# "auto" con tamaño fijo: reparte el sobrante equitativamente
		var sum_w := cgap * float(cols - 1)
		for w in col_w:
			sum_w += w
		if fixed.x > sum_w:
			var add := (fixed.x - sum_w) / float(cols)
			for ci in cols:
				col_w[ci] += add

	if fixed.y > 0.0 and rows > 0:
		var avail_h := maxf(10.0, (fixed.y - rgap * float(rows - 1)) / float(rows))
		if String(p.get("cross", "start")) == "stretch":
			for ri in rows:
				row_h[ri] = maxf(row_h[ri], avail_h) if sized else avail_h
		else:
			var sum_h := rgap * float(rows - 1)
			for h in row_h:
				sum_h += h
			if fixed.y > sum_h:
				var add_h := (fixed.y - sum_h) / float(rows)
				for ri in rows:
					row_h[ri] += add_h

	var col_x: Array[float] = []
	col_x.resize(cols)
	var cx := 0.0
	for ci in cols:
		col_x[ci] = cx
		cx += col_w[ci] + cgap
	var row_y: Array[float] = []
	row_y.resize(rows)
	var ry := 0.0
	for ri in rows:
		row_y[ri] = ry
		ry += row_h[ri] + rgap

	return {
		"origin": origin,
		"start": origin + Vector2(ep.w, ep.x),
		"cols": cols,
		"rows": rows,
		"col_x": col_x,
		"col_w": col_w,
		"row_y": row_y,
		"row_h": row_h,
		"cgap": cgap,
		"rgap": rgap,
		"cells": cells,
		"its": its,
		"boxes": boxes,
		"content": Vector2(maxf(0.0, cx - cgap), maxf(0.0, ry - rgap)),
	}

## Recoloca los hijos de `g` (sin historial).
static func apply(g: Node2D) -> void:
	if not is_layout(g):
		return
	var p := params(g)
	var its := items(g)
	if bool(p.get("reverse", false)):
		its.reverse()
	var bg := background(g)
	var ep := effective_padding(p)   # Vector4(top, right, bottom, left)
	var gap := maxf(0.0, float(p["gap"]))
	var rgap := effective_row_gap(p)
	var mode := String(p["mode"])
	var origin: Vector2 = p.get("origin", Vector2.ZERO) if p.get("origin") is Vector2 else Vector2.ZERO
	var fixed := fixed_inner(p, bg)
	var sized := bool(p["auto"]) and fixed != Vector2.ZERO
	if bg:
		origin = box(bg).position
	var margins: Array = []
	for it in its:
		margins.append(float(item_params(it)["margin"]))
	_to_natural(its)
	if mode == "row" or mode == "column":
		_constrain_main(its, 0 if mode == "row" else 1, fixed, gap, margins, sized)
	var boxes: Array = []
	for i in its.size():
		boxes.append((box(its[i]) as Rect2).grow(float(margins[i])))
	var placed: Array = []
	var content := Vector2.ZERO
	match mode:
		"row", "column":
			var main := 0 if mode == "row" else 1
			var cross := 1 - main
			var total := 0.0
			var cross_max := 0.0
			for b in boxes:
				total += (b as Rect2).size[main]
				cross_max = maxf(cross_max, (b as Rect2).size[cross])
			total += gap * maxf(boxes.size() - 1, 0)
			var avail_main: float = fixed[main] if fixed[main] > 0.0 else total
			var avail_cross: float = fixed[cross] if fixed[cross] > 0.0 else cross_max
			if sized and fixed[cross] > 0.0:
				# lo que no se estira no se sale del contenedor
				for i in boxes.size():
					var al0 := String(item_params(its[i]).get("align_self", "auto"))
					if (al0 if al0 != "auto" else String(p["cross"])) != "stretch" or not _resizable(its[i]):
						avail_cross = maxf(avail_cross, (boxes[i] as Rect2).size[cross])
			var cursor := 0.0
			var extra := maxf(avail_main - total, 0.0)
			var step_gap := gap
			match String(p["align"]):
				"center":
					cursor = extra * 0.5
				"end":
					cursor = extra
				"space-between":
					if boxes.size() > 1:
						step_gap = gap + extra / float(boxes.size() - 1)
				"space-around":
					if boxes.size() >= 1:
						var slot := extra / float(boxes.size())
						cursor = slot * 0.5
						step_gap = gap + slot
				"space-evenly":
					if boxes.size() >= 1:
						var slot2 := extra / float(boxes.size() + 1)
						cursor = slot2
						step_gap = gap + slot2
			for i in boxes.size():
				var r: Rect2 = boxes[i]
				var it_n: Node2D = its[i]
				var ip := item_params(it_n)
				var c_align := String(ip.get("align_self", "auto"))
				if c_align == "auto":
					c_align = String(p["cross"])
				if c_align == "stretch" and avail_cross > 1.0 and _resizable(it_n):
					var m2 := float(margins[i]) * 2.0
					var target_c := maxf(1.0, avail_cross - m2)
					_resize_main(it_n, cross, (box(it_n) as Rect2).size[cross], target_c)
					r = (box(it_n) as Rect2).grow(float(margins[i]))
					boxes[i] = r
				var pos := Vector2.ZERO
				pos[main] = cursor
				var off := 0.0
				match c_align:
					"center": off = (avail_cross - r.size[cross]) * 0.5
					"end": off = avail_cross - r.size[cross]
				pos[cross] = off
				placed.append(pos)
				cursor += r.size[main] + step_gap
			content[main] = avail_main
			content[cross] = avail_cross
		"grid":
			var gm := compute_grid_metrics(g)
			var cells: Array = gm["cells"]
			var col_x: Array = gm["col_x"]
			var col_w: Array = gm["col_w"]
			var row_y: Array = gm["row_y"]
			var row_h: Array = gm["row_h"]
			var cgap: float = gm["cgap"]
			var grgap: float = gm["rgap"]
			boxes = gm["boxes"]
			for i in boxes.size():
				var r: Rect2 = boxes[i]
				var it_n: Node2D = its[i]
				var ip := item_params(it_n)
				var cl: Dictionary = cells[i]
				var c0 := int(cl["col"])
				var r0 := int(cl["row"])
				var cs := int(cl["cspan"])
				var rs := int(cl["rspan"])
				var cell_w := 0.0
				for dc in cs:
					cell_w += float(col_w[c0 + dc])
				cell_w += cgap * float(cs - 1)
				var cell_h := 0.0
				for dr in rs:
					cell_h += float(row_h[r0 + dr])
				cell_h += grgap * float(rs - 1)
				var h_align := String(p["align"])
				var v_align := String(ip.get("align_self", "auto"))
				if v_align == "auto":
					v_align = String(p["cross"])
				if (v_align == "stretch" or bool(ip.get("fill", false))) and _resizable(it_n):
					var m2 := float(margins[i]) * 2.0
					if cell_w - m2 >= 4.0:
						_resize_main(it_n, 0, (box(it_n) as Rect2).size.x, cell_w - m2)
					if v_align == "stretch" and cell_h - m2 >= 4.0:
						_resize_main(it_n, 1, (box(it_n) as Rect2).size.y, cell_h - m2)
					r = (box(it_n) as Rect2).grow(float(margins[i]))
					boxes[i] = r
				var off := Vector2.ZERO
				match h_align:
					"center": off.x = (cell_w - r.size.x) * 0.5
					"end": off.x = cell_w - r.size.x
				match v_align:
					"center": off.y = (cell_h - r.size.y) * 0.5
					"end": off.y = cell_h - r.size.y
				placed.append(Vector2(float(col_x[c0]), float(row_y[r0])) + off)
			content = gm["content"]
		"wrap":
			var limit: float = fixed.x if fixed.x > 0.0 else float(p["wrap_width"])
			# Agrupar en líneas primero para poder alinear cada línea (center/end/space-between/cross)
			var lines: Array = []
			var cur_line: Array = []
			var cur_w := 0.0
			var cur_h := 0.0
			for i in boxes.size():
				var r: Rect2 = boxes[i]
				if not cur_line.is_empty() and cur_w + gap + r.size.x > limit:
					lines.append({"idx": cur_line, "w": cur_w, "h": cur_h})
					cur_line = []
					cur_w = 0.0
					cur_h = 0.0
				cur_w = (cur_w + gap + r.size.x) if not cur_line.is_empty() else r.size.x
				cur_h = maxf(cur_h, r.size.y)
				cur_line.append(i)
			if not cur_line.is_empty():
				lines.append({"idx": cur_line, "w": cur_w, "h": cur_h})
			placed.resize(boxes.size())
			var y := 0.0
			var widest := 0.0
			for ln in lines:
				widest = maxf(widest, float(ln["w"]))
			var line_avail := maxf(limit if fixed.x > 0.0 else widest, widest)
			for ln in lines:
				var idxs: Array = ln["idx"]
				var lw_val: float = ln["w"]
				var lh_val: float = ln["h"]
				var extra := maxf(line_avail - lw_val, 0.0)
				var x := 0.0
				var step_g := gap
				match String(p["align"]):
					"center": x = extra * 0.5
					"end": x = extra
					"space-between":
						if idxs.size() > 1:
							step_g = gap + extra / float(idxs.size() - 1)
					"space-around":
						var sl := extra / float(idxs.size())
						x = sl * 0.5
						step_g = gap + sl
					"space-evenly":
						var sl2 := extra / float(idxs.size() + 1)
						x = sl2
						step_g = gap + sl2
				for idx_i in idxs:
					var r: Rect2 = boxes[idx_i]
					var oy := 0.0
					match String(p["cross"]):
						"center": oy = (lh_val - r.size.y) * 0.5
						"end": oy = lh_val - r.size.y
					placed[idx_i] = Vector2(x, y + oy)
					x += r.size.x + step_g
				y += lh_val + rgap
			content = Vector2(widest, maxf(0.0, y - rgap))
			if sized and fixed.y > content.y:
				# alto de sobra: las filas se alinean juntas arriba, centro o abajo
				var oy2: float = {"center": 0.5, "end": 1.0}.get(String(p["cross"]), 0.0) * (fixed.y - content.y)
				for i in placed.size():
					placed[i] += Vector2(0.0, oy2)
	if sized:
		# ancho / alto propios, pero nunca menos que lo que hay dentro
		var ext := Vector2.ZERO
		for i in placed.size():
			ext = ext.max((placed[i] as Vector2) + (boxes[i] as Rect2).size)
		if fixed.x > 0.0:
			content.x = maxf(fixed.x, ext.x)
		if fixed.y > 0.0:
			content.y = maxf(fixed.y, ext.y)
	var start := origin + Vector2(ep.w, ep.x)
	for i in its.size():
		_move(its[i], start + placed[i] - (boxes[i] as Rect2).position)
	# fondo a la medida (tamaño automático)
	if bg and bool(p["auto"]) and bg is VectorRectangle:
		var size := content + Vector2(ep.w + ep.y, ep.x + ep.z)
		var r := bg as VectorRectangle
		r.size = size.max(Vector2(1, 1))
		if r.has_method("set_doc_extent"):
			r.set_doc_extent(DVec2.from_v2(r.size))
		_move(r, origin + size / 2.0 - r.position)
	g.set_meta("_layout_sig", _sig(g))

static func _sig(g: Node) -> int:
	var parts: Array = [var_to_str(params(g))]
	for it in items(g):
		parts.append(box(it))
		parts.append(it.name)
		if it.has_meta(ITEM_META):
			parts.append(it.get_meta(ITEM_META))
	var bg := background(g)
	if bg:
		parts.append(box(bg))
	return hash(var_to_str(parts))

## Reordena un hijo dentro de su contenedor (±1) con Undo/Redo.
static func reorder_item(child: Node2D, delta: int) -> bool:
	if not is_instance_valid(child) or not is_layout(child.get_parent()):
		return false
	var g := child.get_parent() as Node2D
	var its := items(g)
	var pos := its.find(child)
	if pos < 0:
		return false
	var next_pos := clampi(pos + delta, 0, its.size() - 1)
	if next_pos == pos:
		return false
	var target_idx: int = (its[next_pos] as Node).get_index()
	var old_idx: int = child.get_index()
	_commit("Contenedor · reordenar", func() -> void:
		if is_instance_valid(g) and is_instance_valid(child):
			g.move_child(child, target_idx)
			apply(g),
		func() -> void:
			if is_instance_valid(g) and is_instance_valid(child):
				g.move_child(child, old_idx)
				apply(g))
	return true

## Soltar `moved` (elementos del mismo contenedor) en `at` (coordenadas del
## contenedor): cambian de orden según dónde caen, en un paso de deshacer.
## Fuera del contenedor, o en el mismo sitio, vuelven a su lugar sin paso.
static func drop_items(g: Node2D, moved: Array, at: Vector2) -> void:
	var p := params(g)
	var order := items(g)
	var area := outer_box(g) if background(g) else Rect2()
	var vis := order.duplicate()
	if bool(p.get("reverse", false)):
		vis.reverse()
	var rest: Array = vis.filter(func(n) -> bool: return not moved.has(n))
	var after := order
	if area.size == Vector2.ZERO:
		for i in rest.size():
			area = box(rest[i]) if i == 0 else area.merge(box(rest[i]))
		var ep := effective_padding(p)
		area = area.grow(maxf(40.0, maxf(maxf(ep.x, ep.y), maxf(ep.z, ep.w))))
	if area.has_point(at) and not rest.is_empty():
		var idx := rest.size()
		var mode := String(p["mode"])
		for i in rest.size():
			var b: Rect2 = box(rest[i])
			var here: bool
			if mode == "row":
				here = at.x < b.get_center().x
			elif mode == "column":
				here = at.y < b.get_center().y
			else:
				here = at.y < b.position.y or (at.y <= b.end.y and at.x < b.get_center().x)
			if here:
				idx = i
				break
		var nv: Array = rest.slice(0, idx) + vis.filter(func(n) -> bool: return moved.has(n)) + rest.slice(idx)
		if bool(p.get("reverse", false)):
			nv.reverse()
		after = nv
	if after == order:
		apply(g)
		return
	var slots: Array = order.map(func(n) -> int: return n.get_index())
	var put := func(l: Array) -> void:
		if not is_instance_valid(g):
			return
		for i in l.size():
			if is_instance_valid(l[i]) and l[i].get_parent() == g:
				g.move_child(l[i], mini(slots[i], g.get_child_count() - 1))
		apply(g)
	_commit("Contenedor · reordenar", put.bind(after), put.bind(order))

# ── crear / ajustes / quitar ─────────────────────────────────────────────────
static func make(g: Node2D, opts: Dictionary = {}, bg_rect: Node2D = null) -> void:
	var before = g.get_meta(META) if g.has_meta(META) else null
	var p := DEFAULTS.duplicate()
	p.merge(opts, true)
	var snap := _snapshot(g)
	if bg_rect == null and not p.has("origin"):
		var its0 := items(g)
		if not its0.is_empty():
			var u: Rect2 = box(its0[0])
			for it in its0:
				u = u.merge(box(it))
			var ep0 := effective_padding(p)
			p["origin"] = u.position - Vector2(ep0.w, ep0.x)
	var visual: Array = items(g)
	var m := String(p["mode"])
	visual.sort_custom(func(a, b) -> bool:
		var ra: Rect2 = box(a)
		var rb: Rect2 = box(b)
		if m == "column":
			return ra.position.y < rb.position.y
		if m == "row":
			return ra.position.x < rb.position.x
		if absf(ra.position.y - rb.position.y) > minf(ra.size.y, rb.size.y) * 0.5:
			return ra.position.y < rb.position.y
		return ra.position.x < rb.position.x)
	var do_fn := func() -> void:
		var first_free := 1 if bg_rect else 0
		for i in visual.size():
			if is_instance_valid(visual[i]) and visual[i].get_parent() == g:
				g.move_child(visual[i], mini(first_free + i, g.get_child_count() - 1))
		g.set_meta(META, p.duplicate())
		if bg_rect:
			bg_rect.set_meta(BG_META, true)
			if bg_rect.get_index() != 0:
				g.move_child(bg_rect, 0)
		g.add_to_group(GROUP)
		apply(g)
	var undo_fn := func() -> void:
		if before == null:
			g.remove_meta(META)
			g.remove_from_group(GROUP)
		else:
			g.set_meta(META, before)
		if bg_rect and bg_rect.has_meta(BG_META):
			bg_rect.remove_meta(BG_META)
		_restore(snap)
	_commit("Contenedor · crear", do_fn, undo_fn)

static func _snapshot(g: Node) -> Array:
	var out: Array = []
	for c in g.get_children():
		if c is Node2D:
			out.append([c, (c as Node2D).position, c.get("size") if _resizable(c) else Vector2.ZERO, c.get_index()])
	return out

static func _restore(snap: Array) -> void:
	for s in snap:
		var n: Node2D = s[0]
		if not is_instance_valid(n):
			continue
		if s[2] != Vector2.ZERO:
			_set_size(n, s[2])
			n.remove_meta(NAT_META)
		_move(n, (s[1] as Vector2) - n.position)
		if n.get_parent():
			n.get_parent().move_child(n, mini(int(s[3]), n.get_parent().get_child_count() - 1))

static func release(g: Node2D) -> void:
	var p: Dictionary = (g.get_meta(META) as Dictionary).duplicate()
	var nats: Array = []
	for c in g.get_children():
		if c.has_meta(NAT_META):
			nats.append([c, (c.get_meta(NAT_META) as Dictionary).duplicate(true)])
	_commit("Contenedor · quitar", func() -> void:
		g.remove_meta(META)
		for k in nats:
			if is_instance_valid(k[0]):
				k[0].remove_meta(NAT_META)
		g.remove_from_group(GROUP), func() -> void:
		g.set_meta(META, p.duplicate())
		for k in nats:
			if is_instance_valid(k[0]):
				k[0].set_meta(NAT_META, (k[1] as Dictionary).duplicate(true))
		g.add_to_group(GROUP)
		apply(g))

static func _commit(action: String, do_fn: Callable, undo_fn: Callable) -> void:
	if recorder.is_valid():
		recorder.call(action, do_fn, undo_fn)
		do_fn.call()
		return
	var hm: Node = _tree().root.get_node_or_null("HistoryManager") if _tree() else null
	if hm:
		hm.register_action(action)
		hm.add_do(do_fn)
		hm.add_undo(undo_fn)
		hm.commit()
	do_fn.call()

# ── inspector (InspectorCore pone el deshacer) ──────────────────────────────
const PROPS := [
	"layout_mode", "layout_gap", "layout_row_gap",
	"layout_padding", "layout_pad_individual", "layout_pad_top", "layout_pad_right", "layout_pad_bottom", "layout_pad_left",
	"layout_align", "layout_cross", "layout_reverse",
	"layout_columns", "layout_grid_tracks", "layout_wrap_width", "layout_auto",
	"layout_item_margin", "layout_item_min", "layout_item_max", "layout_item_fill",
	"layout_item_grow", "layout_item_align_self", "layout_item_col_span", "layout_item_row_span", "layout_item_absolute",
]

static func handles(prop: String) -> bool:
	return PROPS.has(prop)

static func read_prop(n: Node, prop: String) -> Variant:
	if prop.begins_with("layout_item_"):
		if n == null or not is_layout(n.get_parent()) or n.has_meta(BG_META):
			return null
		var ip := item_params(n)
		var ik := prop.trim_prefix("layout_item_")
		match ik:
			"fill", "absolute": return bool(ip[ik])
			"align_self": return String(ip[ik])
			"col_span", "row_span": return float(int(ip[ik]))
		return float(ip[ik])
	if not is_layout(n):
		return null
	var p := params(n)
	var k := prop.trim_prefix("layout_")
	match k:
		"gap", "padding", "pad_top", "pad_right", "pad_bottom", "pad_left", "wrap_width":
			return float(p[k])
		"row_gap":
			return effective_row_gap(p)
		"columns":
			return float(p[k])
		"auto":
			return bool(p[k]) and float(p["size_w"]) <= 0.0 and float(p["size_h"]) <= 0.0
		"pad_individual", "reverse":
			return bool(p[k])
	return String(p[k])

static func write_prop(n: Node, prop: String, value: Variant) -> void:
	if prop.begins_with("layout_item_"):
		if n == null or not is_layout(n.get_parent()):
			return
		var ip: Dictionary = (n.get_meta(ITEM_META, {}) as Dictionary).duplicate()
		var ik := prop.trim_prefix("layout_item_")
		match ik:
			"fill", "absolute":
				ip[ik] = bool(value)
			"align_self":
				ip[ik] = String(value)
			"col_span", "row_span":
				ip[ik] = clampi(int(round(float(value))), 1, 12)
			_:
				ip[ik] = maxf(0.0, float(value))
		n.set_meta(ITEM_META, ip)
		apply(n.get_parent())
		return
	if not is_layout(n):
		return
	var p: Dictionary = (n.get_meta(META) as Dictionary).duplicate()
	var k := prop.trim_prefix("layout_")
	match k:
		"mode":
			p[k] = String(value) if String(value) in MODES else "row"
		"gap":
			# Rejilla y salto: columnas y filas van por separado (mientras la de
			# filas no se había tocado, cambiaba con la de columnas).
			if String(p.get("mode", "row")) in ["grid", "wrap"] and float(p.get("row_gap", -1.0)) < 0.0:
				p["row_gap"] = effective_row_gap(params(n))
			p[k] = maxf(0.0, float(value))
		"row_gap":
			p[k] = maxf(0.0, float(value))
		"padding":
			var pv := maxf(0.0, float(value))
			p["padding"] = pv
			if not bool(p.get("pad_individual", false)):
				p["pad_top"] = pv
				p["pad_right"] = pv
				p["pad_bottom"] = pv
				p["pad_left"] = pv
		"pad_top", "pad_right", "pad_bottom", "pad_left":
			p[k] = maxf(0.0, float(value))
		"pad_individual":
			var on := bool(value)
			p["pad_individual"] = on
			if on and not p.has("pad_top"):
				var base := float(p.get("padding", 16.0))
				p["pad_top"] = base; p["pad_right"] = base; p["pad_bottom"] = base; p["pad_left"] = base
		"wrap_width":
			p[k] = maxf(10.0, float(value))
			if float(p.get("size_w", 0.0)) > 0.0:
				var epw := effective_padding(params(n))
				p["size_w"] = float(p[k]) + epw.w + epw.y
		"columns":
			p[k] = clampi(int(round(float(value))), 1, 64)
		"auto":
			# Automático olvida el ancho y alto propios (se guardan para que
			# deshacer, o volver a pulsar, los recupere).
			if bool(value):
				var prev := [float(p.get("size_w", 0.0)), float(p.get("size_h", 0.0))]
				if not bool(p.get("auto", true)) and background(n):
					var bs := box(background(n)).size
					prev = [bs.x, bs.y]
				if prev[0] > 0.0 or prev[1] > 0.0:
					p["size_prev"] = prev
				p.erase("size_w")
				p.erase("size_h")
				p["auto"] = true
			elif p.get("size_prev") is Array:
				p["size_w"] = p["size_prev"][0]
				p["size_h"] = p["size_prev"][1]
				p.erase("size_prev")
				p["auto"] = true
			elif float(p.get("size_w", 0.0)) <= 0.0 and float(p.get("size_h", 0.0)) <= 0.0:
				p["auto"] = false
		"reverse":
			p[k] = bool(value)
		_:
			p[k] = String(value)
	n.set_meta(META, p)
	apply(n)

# ── sincronización ───────────────────────────────────────────────────────────
static func on_history_step(tree: SceneTree) -> void:
	if _busy or tree == null or tree.get_nodes_in_group(GROUP).is_empty() or _scheduled:
		return
	_scheduled = true
	(func() -> void:
		_scheduled = false
		sync_now(tree)).call_deferred()

static func sync_now(tree: SceneTree) -> int:
	_busy = true
	var n := 0
	for g in tree.get_nodes_in_group(GROUP):
		if is_layout(g) and int(g.get_meta("_layout_sig", 0)) != _sig(g):
			apply(g)
			n += 1
	_busy = false
	return n

static func adopt(g: Node) -> void:
	if is_layout(g):
		g.add_to_group(GROUP)
