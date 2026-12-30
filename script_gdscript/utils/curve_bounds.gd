# =============================================================================
# RUTA: res://script_gdscript/utils/curve_bounds.gd
# Caja de una curva (Path2D) con CACHÉ. Antes, la herramienta Mover y el
# recuadro de selección recorrían todos los puntos horneados de cada curva
# (con to_global punto a punto) en CADA fotograma: mover 9 000 objetos con
# 1 500 curvas costaba ~90 ms por paso. La caja local se guarda en la propia
# Curve2D y se borra sola cuando la curva cambia (señal `changed`).
# =============================================================================
extends RefCounted

const _Compound = preload("res://script_gdscript/utils/compound_path.gd")

const META := "_vo_bounds"
const HOOK := "_vo_bounds_hook"

static func _clear(wr: WeakRef) -> void:
	var c = wr.get_ref()
	if c and c.has_meta(META):
		c.remove_meta(META)
	if c and c.has_meta(META + "_c"):
		c.remove_meta(META + "_c")

## Caja LOCAL de los puntos horneados (sin margen).
static func local_rect(c: Curve2D) -> Rect2:
	if c == null:
		return Rect2()
	if c.has_meta(META):
		return c.get_meta(META)
	var baked := c.get_baked_points()
	if baked.is_empty():
		return Rect2()
	var mn := baked[0]
	var mx := baked[0]
	for p in baked:
		mn = mn.min(p)
		mx = mx.max(p)
	var r := Rect2(mn, mx - mn)
	c.set_meta(META, r)
	if not c.has_meta(HOOK):
		c.set_meta(HOOK, true)
		c.changed.connect(_clear.bind(weakref(c)))
	return r

## Caja local de una curva CERRADA: incluye el tramo curvo de cierre (último
## punto → primero, con sus tiradores), que la Curve2D no hornea; antes la
## caja de selección quedaba más pequeña que la figura dibujada.
static func closed_local_rect(c: Curve2D) -> Rect2:
	var r := local_rect(c)
	var n := c.point_count if c else 0
	if n < 2:
		return r
	if c.has_meta(META + "_c"):
		return c.get_meta(META + "_c")
	var a := c.get_point_position(n - 1)
	var b := c.get_point_position(0)
	var o := a + c.get_point_out(n - 1)
	var i := b + c.get_point_in(0)
	for k in 33:
		var t := k / 32.0
		r = r.expand(a.bezier_interpolate(o, i, b, t))
	c.set_meta(META + "_c", r)
	if not c.has_meta(HOOK):
		c.set_meta(HOOK, true)
		c.changed.connect(_clear.bind(weakref(c)))
	return r

## Caja LOCAL del trazado entero: curva principal y demás partes.
static func path_local_rect(path: Node2D, c: Curve2D) -> Rect2:
	return _Compound.merge_rect(path, closed_local_rect(c) if bool(path.get("closed")) else local_rect(c))

## Caja GLOBAL: las 4 esquinas de la caja local transformadas.
static func global_rect(path: Node2D, c: Curve2D) -> Rect2:
	var lr := path_local_rect(path, c)
	var xf := path.get_global_transform()
	var r := Rect2(xf * lr.position, Vector2.ZERO)
	for q in [xf * Vector2(lr.end.x, lr.position.y), xf * lr.end, xf * Vector2(lr.position.x, lr.end.y)]:
		r = r.expand(q)
	return r
