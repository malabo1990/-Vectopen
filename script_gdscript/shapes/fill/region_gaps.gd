# =============================================================================
# RUTA: res://script_gdscript/shapes/fill/region_gaps.gd
# HUECOS DEL RELLENO INTELIGENTE: qué puntas sueltas están lo bastante cerca de
# otra punta (o del cuerpo de otra línea) para dar la zona por cerrada. El
# cierre es VIRTUAL: solo existe en el mapa de zonas, el dibujo no se toca.
#
# El hueco se mide entre los BORDES pintados (se descuenta el grosor): si a la
# vista las líneas ya se tocan, no hay hueco, tampoco en el modo «Exacto».
# =============================================================================
extends RefCounted

const X = preload("res://script_gdscript/shapes/paths/path_crossings.gd")

## Modos: tolerancia en px. "custom" usa la suya y "auto" la calcula.
const MODES := {"exact": 0.0, "small": 4.0, "medium": 10.0, "large": 24.0}
const AUTO_PART := 0.06      # automático: hasta esta parte del tamaño del dibujo…
const AUTO_OWN := 0.1        # …pero cada línea, según su largo: una rayita no salta lejos
const AUTO_MAX := 40.0
const AUTO_MIN := 3.0
const TOUCH := 0.1           # más cerca que esto ya es el mismo punto
const PREFER_END := 1.6      # una punta gana al cuerpo de una línea hasta esta proporción

## Tolerancia para `strands` según el modo.
static func tolerance(mode: String, custom: float, strands: Array) -> float:
	if mode == "custom":
		return maxf(custom, 0.0)
	if mode != "auto":
		return float(MODES.get(mode, 0.0))
	var box := Rect2()
	for i in strands.size():
		box = strands[i]["box"] if i == 0 else box.merge(strands[i]["box"])
	return clampf(box.size.length() * AUTO_PART, 2.0, AUTO_MAX)

## Uniones virtuales: [{"a": hebra, "s": sitio, "p", "b": hebra, "u": sitio, "q", "gap"}…].
## `cuts[i]` son los sitios donde la hebra i ya se cruza con otra (en orden).
static func find(strands: Array, cuts: Array, tol: float, own_limit: bool) -> Array:
	var out: Array = []
	var ends: Array = []   # [hebra, s, punto, medio grosor, límite]
	for i in strands.size():
		var st: Dictionary = strands[i]
		if st["closed"]:
			continue
		var n: float = st["n"]
		var size := X.length(st)
		for s in [0.0, n]:
			var half: float = st.get("half", 0.0)
			var lim := minf(tol, maxf(size * AUTO_OWN, AUTO_MIN)) if own_limit else tol
			# ya se pasa un poco de otra línea: esa punta está cerrada y sobra
			if _tail(st, cuts[i], s) <= lim + half:
				continue
			ends.append([i, s, X.at(st, s), half, lim])
	var seen := {}
	for e in ends:
		var best := {}
		var score := INF
		for f in ends:
			if is_same(e, f):
				continue
			var d: float = (e[2] as Vector2).distance_to(f[2])
			var gap := maxf(d - e[3] - f[3], 0.0)
			if d >= score or gap > maxf(e[4], f[4]) or (e[0] == f[0] and not _loops(strands[e[0]], d)) \
					or _turns_back(strands, cuts, e, f[0], f[1], d):
				continue
			score = d
			best = {"a": e[0], "s": e[1], "p": e[2], "b": f[0], "u": f[1], "q": f[2], "gap": gap}
		var body := _body(strands, cuts, e)
		if not body.is_empty() and body["d"] * PREFER_END < score:
			best = body
		if best.is_empty():
			continue
		var key := [best["a"], snappedf(best["s"], 0.01), best["b"], snappedf(best["u"], 0.01)]
		if seen.has(key) or seen.has([key[2], key[3], key[0], key[1]]):
			continue
		seen[key] = true
		out.append(best)
	return out

## Largo desde la punta `s` hasta el primer cruce de su propia hebra.
static func _tail(st: Dictionary, cs: PackedFloat64Array, s: float) -> float:
	if cs.is_empty():
		return INF
	return X.length(st, 0.0, cs[0]) if s == 0.0 else X.length(st, cs[cs.size() - 1], st["n"])

## Una línea que casi se cierra sola: el hueco tiene que ser mucho más corto
## que ella (si no, es solo un trazo pequeño).
static func _loops(st: Dictionary, d: float) -> bool:
	return X.length(st) > maxf(d * 3.0, 1.0)

## Una punta que cruza la línea `b` y sobresale: unirla otra vez con `b`, cerca
## de ese cruce, no cierra nada más que una astilla junto a la propia punta.
static func _turns_back(strands: Array, cuts: Array, e: Array, b: int, u: float, d: float) -> bool:
	var cs: PackedFloat64Array = cuts[e[0]]
	if cs.is_empty():
		return false
	var cross := X.at(strands[e[0]], cs[0] if e[1] == 0.0 else cs[cs.size() - 1])
	var st: Dictionary = strands[b]
	if not (st["box"] as Rect2).grow(0.3).has_point(cross):
		return false
	var c := X.closest(st, cross)
	if c["d"] > 0.25:
		return false
	var along := absf(X.length(st, minf(c["s"], u), maxf(c["s"], u)))
	if st["closed"]:
		along = minf(along, X.length(st) - along)
	return along <= d * 3.0 + 1.0

## El punto más cercano en el cuerpo de una línea (también la propia, si vuelve).
static func _body(strands: Array, cuts: Array, e: Array) -> Dictionary:
	var p: Vector2 = e[2]
	var out := {}
	var best := INF
	for i in strands.size():
		var st: Dictionary = strands[i]
		var half: float = st.get("half", 0.0)
		var reach: float = e[4] + e[3] + half
		if not (st["box"] as Rect2).grow(reach + 0.1).has_point(p):
			continue
		var c := _own(st, e[1], p, reach) if i == e[0] else X.closest(st, p)
		if c["d"] < best and c["d"] <= reach and (i == e[0] or not _turns_back(strands, cuts, e, i, c["s"], c["d"])):
			best = c["d"]
			out = {"a": e[0], "s": e[1], "p": p, "b": i, "u": c["s"], "q": c["p"], "gap": maxf(c["d"] - e[3] - half, 0.0), "d": c["d"]}
	return out

## Como `closest`, pero en la propia hebra y sin contar el trozo que sale de la punta.
static func _own(st: Dictionary, s: float, p: Vector2, reach: float) -> Dictionary:
	var pts: PackedVector2Array = st["pts"]
	var pos: PackedFloat64Array = st["pos"]
	var m := pts.size()
	var from_start := s == 0.0
	var acc := 0.0
	var out := {"s": 0.0, "p": Vector2.INF, "d": INF}
	for k in m - 1:
		var i := k if from_start else m - 1 - k
		var j := i + 1 if from_start else i - 1
		var c := Geometry2D.get_closest_point_to_segment(p, pts[i], pts[j])
		var d := c.distance_to(p)
		var along := acc + pts[i].distance_to(c)
		if d <= reach and d < out["d"] and along > maxf(d * 3.0, reach):
			var l := pts[i].distance_to(pts[j])
			out = {"s": lerpf(pos[i], pos[j], pts[i].distance_to(c) / l if l > 1e-9 else 0.0), "p": c, "d": d}
		acc += pts[i].distance_to(pts[j])
	return out
