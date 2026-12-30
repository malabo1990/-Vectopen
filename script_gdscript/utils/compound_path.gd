# =============================================================================
# RUTA: res://script_gdscript/utils/compound_path.gd
# TRAZADO COMPUESTO: las PARTES de un VectorPath (`subpaths`: agujeros, islas
# o, si es abierto, más líneas). Medir y escalar las partes junto con la curva
# principal: antes la caja, el clic, el recuadro y los tiradores solo contaban
# la primera (el punto de una «i» se quedaba atrás al agrandarla).
# Los puntos se leen y escriben de golpe (`_data` de Curve2D), no uno a uno.
# =============================================================================
extends RefCounted

static func has(p: Object) -> bool:
	return p is Path2D and "subpaths" in p and not (p.get("subpaths") as Array).is_empty()

## Puntos de cada parte: [entrada, salida, posición] × nodo, en local.
static func data(p: Object) -> Array:
	var out: Array = []
	if has(p):
		for c in p.get("subpaths"):
			out.append((c.get("_data") as Dictionary).get("points", PackedVector2Array()) if c else PackedVector2Array())
	return out

## Escribe las partes transformadas por `basis` (sin traslación: entradas y
## salidas son relativas a su nodo) y, si se pide, alrededor de `center`.
static func set_data(p: Object, list: Array, basis := Transform2D.IDENTITY, center := Vector2.ZERO) -> void:
	if not has(p):
		return
	var subs: Array = p.get("subpaths")
	var b := Transform2D(basis.x, basis.y, Vector2.ZERO)
	var off := center - b * center
	for i in mini(subs.size(), list.size()):
		if subs[i] == null:
			continue
		var pts: PackedVector2Array = b * (list[i] as PackedVector2Array)
		if off != Vector2.ZERO:
			for k in range(2, pts.size(), 3):
				pts[k] += off
		(subs[i] as Curve2D).set("_data", {"points": pts})

## Escala las partes por ejes alrededor de `center` (local).
static func scale(p: Object, f: Vector2, center: Vector2) -> void:
	set_data(p, data(p), Transform2D(Vector2(f.x, 0), Vector2(0, f.y), Vector2.ZERO), center)

## `r` (caja local de la curva principal) con todas las partes.
static func merge_rect(p: Object, r: Rect2) -> Rect2:
	if not has(p) or not p.has_method("subs_rect"):
		return r
	var s: Rect2 = p.subs_rect()
	return r.merge(s) if s != Rect2() else r
