# =============================================================================
# RUTA: res://script_gdscript/shapes/poly_set.gd
# CONJUNTOS DE POLÍGONOS CON AGUJEROS para el Constructor de formas.
# Geometry2D solo opera con dos polígonos simples y trata un agujero como
# relleno; aquí un área es una lista de PIEZAS {o: contorno, h: [agujeros]}
# y las operaciones los respetan:
#   A ∩ B = (Ao ∩ Bo) − Ah − Bh
#   A − B = ((Ao − Bo) − Ah) ∪ (A ∩ Bh)
#   unión de piezas = sólido(contornos) − huecos que no cubre ninguna pieza
# Todas las coordenadas son globales; se descartan astillas (< MIN_AREA px²).
# =============================================================================
extends RefCounted

const MIN_AREA := 0.5

static func area(poly: PackedVector2Array) -> float:
	var a := 0.0
	var n := poly.size()
	for i in n:
		a += poly[i].cross(poly[(i + 1) % n])
	return a * 0.5

## Anillos sueltos (salida de Geometry2D) → piezas: los agujeros van en el
## contorno más pequeño que los contiene.
static func from_rings(rings: Array) -> Array:
	var outers: Array = []
	var holes: Array = []
	for r in rings:
		var p: PackedVector2Array = r
		if p.size() < 3 or absf(area(p)) < MIN_AREA:
			continue
		if Geometry2D.is_polygon_clockwise(p):
			holes.append(p)
		else:
			outers.append({"o": p, "h": []})
	for hl in holes:
		var best = null
		var best_a := INF
		var probe: Vector2 = (hl[0] + hl[1] + hl[2]) / 3.0
		for pc in outers:
			if Geometry2D.is_point_in_polygon(hl[0], pc["o"]) or Geometry2D.is_point_in_polygon(probe, pc["o"]):
				var a := absf(area(pc["o"]))
				if a < best_a:
					best_a = a
					best = pc
		if best != null:
			best["h"].append(hl)
	return outers

## Polígono simple → piezas.
static func of(poly: PackedVector2Array) -> Array:
	if poly.size() < 3:
		return []
	var p := poly
	if Geometry2D.is_polygon_clockwise(p):
		p = p.duplicate()
		p.reverse()
	return [{"o": p, "h": []}]

## Anillos de una figura (contorno + subtrazados, regla par-impar) → piezas.
static func of_rings_evenodd(rings: Array) -> Array:
	var out: Array = []
	for r in rings:
		var p: PackedVector2Array = r
		if p.size() >= 3 and absf(area(p)) >= MIN_AREA:
			out = xor_poly(out, p)
	return out

static func _clean(pieces: Array) -> Array:
	return pieces.filter(func(pc) -> bool: return absf(area(pc["o"])) >= MIN_AREA)

## Piezas − polígono simple.
static func subtract_poly(pieces: Array, poly: PackedVector2Array) -> Array:
	var out: Array = []
	for pc in pieces:
		var res := from_rings(Geometry2D.clip_polygons(pc["o"], poly))
		for h in pc["h"]:
			res = subtract_poly(res, h)
		out.append_array(res)
	return _clean(out)

## Piezas ∩ polígono simple.
static func intersect_poly(pieces: Array, poly: PackedVector2Array) -> Array:
	var out: Array = []
	for pc in pieces:
		var res := from_rings(Geometry2D.intersect_polygons(pc["o"], poly))
		for h in pc["h"]:
			res = subtract_poly(res, h)
		out.append_array(res)
	return _clean(out)

## A − B (las dos con agujeros).
static func subtract(a: Array, b: Array) -> Array:
	var res := a
	for pb in b:
		var outside := subtract_poly(res, pb["o"])
		var in_holes: Array = []
		for h in pb["h"]:
			in_holes.append_array(intersect_poly(res, h))
		res = outside + in_holes
	return _clean(res)

## A ∩ B.
static func intersect(a: Array, b: Array) -> Array:
	var out: Array = []
	for pb in b:
		var part := intersect_poly(a, pb["o"])
		for h in pb["h"]:
			part = subtract_poly(part, h)
		out.append_array(part)
	return _clean(out)

## Diferencia simétrica con un polígono simple (para la regla par-impar).
static func xor_poly(pieces: Array, poly: PackedVector2Array) -> Array:
	var p := of(poly)
	return subtract(pieces, p) + subtract(p, pieces)

## Unión: los contornos se funden en sólido y se le quitan los huecos que no
## cubre ninguna pieza (los agujeros que siguen siendo agujeros).
static func union(pieces: Array) -> Array:
	if pieces.is_empty():
		return []
	var solid: Array = []      # contornos fundidos (sin agujeros)
	for pc in pieces:
		solid = _merge_solid(solid, pc["o"])
	var gaps := solid
	for pc in pieces:
		gaps = subtract(gaps, [pc])
	return _clean(subtract(solid, gaps))

static func _merge_solid(solid: Array, poly: PackedVector2Array) -> Array:
	var cur: PackedVector2Array = of(poly)[0]["o"]
	var rest: Array = []
	var changed := true
	var pool := solid.duplicate()
	while changed:
		changed = false
		var next_pool: Array = []
		for pc in pool:
			var m := Geometry2D.merge_polygons(pc["o"], cur)
			var outs := m.filter(func(r) -> bool: return not Geometry2D.is_polygon_clockwise(r))
			if outs.size() == 1:
				cur = outs[0]       # se tocaban: un solo contorno (los huecos del
				changed = true      # sólido se recuperan luego como «gaps»)
			else:
				next_pool.append(pc)
		pool = next_pool
	rest = pool
	rest.append({"o": cur, "h": []})
	return rest

## ¿El punto está dentro (y no en un agujero)?
static func contains(pc: Dictionary, p: Vector2) -> bool:
	if not Geometry2D.is_point_in_polygon(p, pc["o"]):
		return false
	for h in pc["h"]:
		if Geometry2D.is_point_in_polygon(p, h):
			return false
	return true

static func total_area(pieces: Array) -> float:
	var a := 0.0
	for pc in pieces:
		a += absf(area(pc["o"]))
		for h in pc["h"]:
			a -= absf(area(h))
	return a

## Todos los anillos (contornos y agujeros) para un trazado par-impar.
static func rings(pieces: Array) -> Array:
	var out: Array = []
	for pc in pieces:
		out.append(pc["o"])
		out.append_array(pc["h"])
	return out
