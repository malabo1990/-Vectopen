# =============================================================================
# RUTA: res://script_gdscript/shapes/shared_letters.gd
# FORMA COMPARTIDA de las letras en curva y del pincel de figuras. Los 61 pasos
# de un volumen 3D y todos los clones tienen LA MISMA forma: antes cada uno
# guardaba y calculaba la suya (52 MB por clon). Ahora hay una sola geometría
# y una malla en la GPU por color; se libera con el último que la usa.
# =============================================================================
extends RefCounted

static var _reg := {}      # firma → WeakRef

var geom: Dictionary
var _pts: PackedVector2Array
var _width := 0.0
var _obj: Dictionary
var _meshes := {}          # [base, final, t] → WeakRef de ArrayMesh
var _runs: Array = []      # tramos seguidos del mismo color: [cuántos, color]

## La geometría ya calculada para una forma idéntica (comprobada, no solo la firma).
static func find(key: int, l: Line2D):
	var w: WeakRef = _reg.get(key)
	var s = w.get_ref() if w else null
	if s == null or s._width != l.width or s._pts != l.points:
		return null
	var o: Dictionary = l.get_meta("brush_obj", {})
	if not is_same(o, s._obj):
		if o != s._obj:
			return null
		l.set_meta("brush_obj", s._obj)   # una sola copia de los datos en memoria
	return s

static func store(key: int, l: Line2D, g: Dictionary):
	if _reg.size() > 256:
		for k in _reg.keys():
			if (_reg[k] as WeakRef).get_ref() == null:
				_reg.erase(k)
	var s = load("res://script_gdscript/shapes/shared_letters.gd").new()
	s.geom = g
	s._pts = l.points
	s._width = l.width
	s._obj = l.get_meta("brush_obj", {})
	_reg[key] = weakref(s)
	return s

## Malla con los colores mezclados hacia `end` (paso `t` del volumen).
func mesh(base: Variant = null, end: Variant = null, t: float = 0.0) -> ArrayMesh:
	var B = load("res://script_gdscript/shapes/blend.gd")
	var k := [base, end, t, B._perceptual]
	var w: WeakRef = _meshes.get(k)
	var am: ArrayMesh = w.get_ref() if w else null
	if am:
		return am
	var m: Dictionary = geom["m"]
	var cols: PackedColorArray = m["colors"]
	if _runs.is_empty():
		var i := 0
		while i < cols.size():
			var j := i + 1
			while j < cols.size() and cols[j] == cols[i]:
				j += 1
			_runs.append([j - i, cols[i]])
			i = j
	if base != null or end != null:
		cols = PackedColorArray()
		var mixed := {}
		for r in _runs:
			if not mixed.has(r[1]):
				mixed[r[1]] = B.tint_col(r[1], base, end, t)
			var part := PackedColorArray()
			part.resize(r[0])
			part.fill(mixed[r[1]])
			cols.append_array(part)
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = m["points"]
	a[Mesh.ARRAY_TEX_UV] = geom["uvs"]
	a[Mesh.ARRAY_COLOR] = cols
	a[Mesh.ARRAY_INDEX] = m["indices"]
	am = ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	if _meshes.size() > 600:
		for q in _meshes.keys():
			if (_meshes[q] as WeakRef).get_ref() == null:
				_meshes.erase(q)
	_meshes[k] = weakref(am)
	return am
