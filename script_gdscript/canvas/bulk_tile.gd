# =============================================================================
# RUTA: res://script_gdscript/canvas/bulk_tile.gd
# BLOQUE DE UN LOTE: hasta 512 figuras sencillas seguidas como UN nodo.
#  · datos: los diccionarios del serializador, comprimidos (zstd) — se
#    descomprimen solo al guardar, exportar, sacar una figura o comprobar un
#    clic, y se sueltan en el fotograma siguiente;
#  · dibujo: UNA malla (triángulos con color por vértice) en el orden de las
#    figuras → mismo apilado que con nodos sueltos;
#  · cajas de cada figura (4 floats) para el clic y la selección.
# Al hacer clic en una figura del bloque, esa figura SALE como nodo normal
# (extract): el bloque se parte en dos y la figura queda entre las dos mitades,
# así que el orden de apilado no cambia y se edita como cualquier otra.
# Al guardar, el bloque escribe sus figuras tal cual (mismo formato .vtp).
# =============================================================================
class_name BulkTile
extends Node2D

const BG = preload("res://script_gdscript/canvas/bulk_geom.gd")
const _BulkLod = preload("res://script_gdscript/canvas/bulk_lod.gd")

# @export_storage: Ctrl+D / duplicate() copia los datos y la malla se rehace
@export_storage var count := 0
@export_storage var _blob := PackedByteArray()
@export_storage var _raw := 0
var _boxes := PackedFloat32Array()
var _rect := Rect2()
var _mesh: ArrayMesh = null
var _decoded: Array = []
var _drop_queued := false
@export_storage var _lod := 1.0
@export_storage var _lod_sensitive := false

func _init() -> void:
	name = "Lote"
	set_meta(&"bulk_tile", true)

## Carga las figuras (diccionarios del serializador) y construye la malla.
func setup(elems: Array, lod: float = -1.0) -> void:
	_store(elems)
	_lod = lod if lod > 0.0 else view_lod(self)
	_apply(build_arrays(elems, _lod, {}, null))

## Los datos se guardan como el TROZO DE JSON que irá en el archivo
## (comprimido): guardar es pegar los trozos, sin convertir figura a figura.
func _store(elems: Array) -> void:
	_set_data(pack(elems))

## [bloque comprimido, tamaño sin comprimir, nº de figuras, ¿tiene elipses?]
## Sin nodos: se puede llamar desde otro hilo.
static func pack(elems: Array) -> Array:
	var js := JSON.stringify(elems)
	var bytes := js.substr(1, js.length() - 2).to_utf8_buffer()   # sin los corchetes
	var circles := false   # ¿algo cuyo detalle depende del zoom? (elipses, curvas)
	for d in elems:
		var kd := String((d as Dictionary).get("kind", ""))
		if kd == "circle" or (kd == "path" and BG.has_curves(d)):
			circles = true
			break
	return [bytes.compress(FileAccess.COMPRESSION_ZSTD), bytes.size(), elems.size(), circles]

func _set_data(pk: Array) -> void:
	_blob = pk[0]
	_raw = pk[1]
	count = pk[2]
	_lod_sensitive = pk[3]
	_decoded = []

## Píxeles de pantalla por unidad del bloque (para el detalle de las elipses).
static func view_lod(n: Node) -> float:
	if n == null or not n.is_inside_tree():
		return 1.0
	var vp := n.get_viewport()
	var z := vp.get_canvas_transform().get_scale().x if vp else 1.0
	var s := (n as Node2D).get_global_transform().get_scale().x if n is Node2D else 1.0
	return clampf(absf(z * s), 0.02, 64.0)

## Varios bloques a la vez, repartidos entre los núcleos. Los trazados se
## calculan antes en el hilo principal (comparten una curva de StrokeGeom).
static func setup_many(tiles: Array, groups: Array, lod: float) -> void:
	var pre: Array = []
	for t in tiles.size():
		var elems: Array = groups[t]
		(tiles[t] as BulkTile)._lod = lod
		var pm := {}
		for i in elems.size():
			if BG.main_thread_only(elems[i]):
				pm[i] = BG.local_geom(elems[i], lod)
		pre.append(pm)
	var io := native()
	if io:
		# JSON de cada bloque (C++) → mallas en Rust, en todos los núcleos
		var packs_n: Array = []
		var frags := PackedStringArray()
		for t in tiles.size():
			var js := JSON.stringify(groups[t])
			var bytes := js.substr(1, js.length() - 2).to_utf8_buffer()
			frags.append(bytes.get_string_from_utf8())
			var circles := false
			for d in groups[t]:
				var kd := String((d as Dictionary).get("kind", ""))
				if kd == "circle" or (kd == "path" and BG.has_curves(d)):
					circles = true
					break
			packs_n.append([bytes.compress(FileAccess.COMPRESSION_ZSTD), bytes.size(), (groups[t] as Array).size(), circles])
		var meshes: Array = io.bulk_build(frags, lod)
		for t in tiles.size():
			(tiles[t] as BulkTile)._set_data(packs_n[t])
			(tiles[t] as BulkTile)._apply(native_arrays(meshes[t]))
		return
	var out: Array = []
	var packs: Array = []
	for t in tiles.size():
		out.append([])
		packs.append([])
	var task := func(t: int) -> void:
		(out[t] as Array).append_array(build_arrays(groups[t], lod, pre[t], {}))
		(packs[t] as Array).append_array(pack(groups[t]))
	if tiles.size() > 1 and OS.get_processor_count() > 1:
		var id := WorkerThreadPool.add_group_task(task, tiles.size(), -1, true, "Lotes")
		WorkerThreadPool.wait_for_group_task_completion(id)
	else:
		for t in tiles.size():
			task.call(t)
	for t in tiles.size():
		(tiles[t] as BulkTile)._set_data(packs[t])
		(tiles[t] as BulkTile)._apply(out[t])

## [vértices, colores, cajas, caja total] de unas figuras. Sin nodos (se puede
## llamar desde otro hilo con `cache` propio). `pre`: geometrías ya hechas.
static func build_arrays(elems: Array, lod: float, pre: Dictionary, cache) -> Array:
	var verts := PackedVector2Array()
	var cols := PackedColorArray()
	var boxes := PackedFloat32Array()
	var n := elems.size()
	boxes.resize(n * 4)
	var rect := Rect2()
	var cc := PackedColorArray()
	for i in n:
		var d: Dictionary = elems[i]
		var g: Array = pre[i] if pre.has(i) else BG.local_geom(d, lod, cache)
		var xf := BG.xform(d)
		var f: PackedVector2Array = g[0]
		var st: PackedVector2Array = g[1]
		var fc := BG._col(d.get("fill", [1, 1, 1, 1]))
		var sc := BG._col(d.get("stroke", [0, 0, 0, 1]))
		if fc.a > 0.0 and not f.is_empty():
			verts.append_array(xf * f)
			cc.resize(f.size())
			cc.fill(fc)
			cols.append_array(cc)
		if sc.a > 0.0 and not st.is_empty() and float(d.get("stroke_w", 0.0)) > 0.0:
			verts.append_array(xf * st)
			cc.resize(st.size())
			cc.fill(sc)
			cols.append_array(cc)
		var b := BG.xbox(xf, g[2])
		boxes[i * 4] = b.position.x
		boxes[i * 4 + 1] = b.position.y
		boxes[i * 4 + 2] = b.end.x
		boxes[i * 4 + 3] = b.end.y
		rect = b if i == 0 else rect.merge(b)
	return [verts, cols, boxes, rect]

## [vértices, colores, cajas, caja total(, índices)]
func _apply(a: Array) -> void:
	if a.size() < 4:
		return
	var verts: PackedVector2Array = a[0]
	_boxes = a[2]
	_rect = a[3]
	_mesh = null
	if not verts.is_empty():
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = verts
		arr[Mesh.ARRAY_COLOR] = a[1]
		if a.size() > 4 and not (a[4] as PackedInt32Array).is_empty():
			arr[Mesh.ARRAY_INDEX] = a[4]
		_mesh = ArrayMesh.new()
		_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	queue_redraw()

# ── librería nativa (rust/vectopen_io: bulk.rs) ──────────────────────────────
static var _io: Object = null
static var _io_checked := false

## VectopenIO con lotes nativos, o null (entonces todo va por GDScript).
static func native() -> Object:
	if not _io_checked:
		_io_checked = true
		if OS.get_environment("VECTOPEN_IO") != "gdscript" and ClassDB.class_exists("VectopenIO"):
			var io: Object = ClassDB.instantiate("VectopenIO")
			if io and io.has_method("bulk_build"):
				_io = io
	return _io

## Malla hecha por la librería nativa (diccionario de bulk.rs) → a[] de _apply.
static func native_arrays(d: Dictionary) -> Array:
	return [d.get("verts", PackedVector2Array()), d.get("cols", PackedColorArray()),
		d.get("boxes", PackedFloat32Array()), d.get("rect", Rect2()), d.get("idx", PackedInt32Array())]

## Bloque desde un resultado nativo de import_svg_bulk (JSON + malla).
func setup_native(d: Dictionary, lod: float) -> void:
	var z: Array = d.get("json_z", [])   # ya comprimido en paralelo (ImportExportManager)
	if z.size() < 2:
		var bytes: PackedByteArray = d.get("json", PackedByteArray())
		z = [bytes.compress(FileAccess.COMPRESSION_ZSTD), bytes.size()]
	_set_data([z[0], z[1], int(d.get("count", 0)), bool(d.get("curves", false))])
	_lod = lod
	_apply(native_arrays(d))

## Detalle: si se ve mucho más cerca que cuando se construyó, se rehace.
func needs_finer(lod_now: float) -> bool:
	return _lod_sensitive and lod_now > _lod * 1.6

func rebuild_at(lod_now: float) -> void:
	_lod = lod_now * 1.5
	var io := native()
	if io:
		var r: Array = io.bulk_build(PackedStringArray([json_fragment()]), _lod)
		if not r.is_empty():
			_apply(native_arrays(r[0]))
			return
	_apply(build_arrays(items(), _lod, {}, null))

## Las figuras (diccionarios). Compartidas: NO modificarlas (duplicar antes).
func items() -> Array:
	if _decoded.is_empty() and count > 0:
		var parsed = JSON.parse_string("[" + json_fragment() + "]")
		_decoded = parsed if parsed is Array else []
		if not _drop_queued:
			_drop_queued = true
			_drop.call_deferred()
	return _decoded

## Las figuras en JSON, separadas por comas y sin corchetes (para el archivo).
func json_fragment() -> String:
	return _blob.decompress(_raw, FileAccess.COMPRESSION_ZSTD).get_string_from_utf8() if count > 0 else ""

## Lo que se guarda, ya en JSON (ver serialized()).
func serialized_json() -> String:
	if transform == Transform2D.IDENTITY and visible:
		return json_fragment()
	return JSON.stringify(serialized()[0])

func _drop() -> void:
	_drop_queued = false
	_decoded = []

## Memoria aproximada del bloque en la CPU (bytes).
func cpu_bytes() -> int:
	return _blob.size() + _boxes.size() * 4

func _draw() -> void:
	if _mesh:
		draw_mesh(_mesh, null)

func _enter_tree() -> void:
	_BulkLod.ensure(self)
	if _mesh == null and count > 0 and _boxes.is_empty():   # copia (duplicate)
		_apply(build_arrays(items(), _lod, {}, null))

func _exit_tree() -> void:
	_BulkLod.forget(self)

## Caja de todas las figuras (espacio del bloque).
func local_rect() -> Rect2:
	return _rect

## Caja en el lienzo.
func global_rect() -> Rect2:
	return BG.xbox(get_global_transform(), _rect)

func item_rect(i: int) -> Rect2:
	return Rect2(_boxes[i * 4], _boxes[i * 4 + 1], _boxes[i * 4 + 2] - _boxes[i * 4], _boxes[i * 4 + 3] - _boxes[i * 4 + 1])

## Índice de la figura de más arriba bajo `gpos` (o -1). `tol` en el lienzo.
func hit(gpos: Vector2, tol: float = 0.0) -> int:
	if count == 0 or not is_visible_in_tree():
		return -1
	var gx := get_global_transform()
	var lp := gx.affine_inverse() * gpos
	var lt := tol / maxf(absf(gx.get_scale().x), 1e-9)
	if not _rect.grow(lt).has_point(lp):
		return -1
	var its: Array = []
	for i in range(count - 1, -1, -1):
		var k := i * 4
		if lp.x < _boxes[k] - lt or lp.y < _boxes[k + 1] - lt or lp.x > _boxes[k + 2] + lt or lp.y > _boxes[k + 3] + lt:
			continue
		if its.is_empty():
			its = items()
		if _precise(its[i], lp, lt):
			return i
	return -1

## ¿`p` dentro de algún triángulo? Los BORDES cuentan (el centro de un
## rectángulo cae justo en la diagonal entre sus dos triángulos, y
## Geometry2D.point_is_inside_triangle no cuenta los bordes).
static func _in_tris(tri: PackedVector2Array, p: Vector2) -> bool:
	var i := 0
	while i + 2 < tri.size():
		var a := tri[i]
		var b := tri[i + 1]
		var c := tri[i + 2]
		var d1 := (b - a).cross(p - a)
		var d2 := (c - b).cross(p - b)
		var d3 := (a - c).cross(p - c)
		var eps := 1e-6 * maxf((b - a).length_squared(), 1.0)
		if not ((d1 < -eps or d2 < -eps or d3 < -eps) and (d1 > eps or d2 > eps or d3 > eps)):
			if absf((b - a).cross(c - a)) > 1e-12:   # triángulo no degenerado
				return true
		i += 3
	return false

func _precise(d: Dictionary, lp: Vector2, lt: float) -> bool:
	var g: Array = BG.local_geom(d, _lod)
	var xf := BG.xform(d)
	var l := xf.affine_inverse() * lp
	var t := lt / maxf(absf(xf.get_scale().x), 1e-9)
	if BG._col(d.get("fill", [1, 1, 1, 1])).a > 0.0 and _in_tris(g[0], l):
		return true
	var s: PackedVector2Array = g[1]
	if s.is_empty():
		return false
	for o in [Vector2.ZERO, Vector2(t, 0), Vector2(-t, 0), Vector2(0, t), Vector2(0, -t)]:
		if _in_tris(s, l + o):
			return true
	return false

## Índices de las figuras cuya caja toca `grect` (rectángulo en el lienzo).
func items_in_rect(grect: Rect2) -> PackedInt32Array:
	var out := PackedInt32Array()
	var gx := get_global_transform()
	for i in count:
		if BG.xbox(gx, item_rect(i)).intersects(grect):
			out.append(i)
	return out

## Saca la figura `i` como NODO normal en su sitio de apilado: el bloque se
## queda con las de debajo y un bloque nuevo con las de encima.
func extract(i: int) -> Node2D:
	var got := extract_many(PackedInt32Array([i]))
	return got[0] if not got.is_empty() else null

## Saca VARIAS figuras de una vez (selección con rectángulo): cada tramo de
## figuras que se quedan pasa a un bloque propio, en el mismo orden.
func extract_many(idx: PackedInt32Array) -> Array:
	var par := get_parent()
	var out: Array = []
	if par == null or idx.is_empty():
		return out
	var its: Array = items()
	var sel := {}
	for i in idx:
		if i >= 0 and i < count:
			sel[i] = true
	if sel.is_empty():
		return out
	var Ser = BG.ser()
	var seq: Array = []      # nodos en orden: bloques nuevos y figuras sacadas
	var tiles: Array = []
	var groups: Array = []
	var dicts := {}
	var run: Array = []
	for i in count:
		if sel.has(i):
			if not run.is_empty():
				var t := BulkTile.new()
				t.transform = transform
				seq.append(t)
				tiles.append(t)
				groups.append(run)
				run = []
			var d: Dictionary = (its[i] as Dictionary).duplicate(true)
			var n: Node2D = Ser._element_from(d)
			if n:
				seq.append(n)
				dicts[n] = d
				out.append(n)
		else:
			run.append(its[i])
	if not run.is_empty():
		var t2 := BulkTile.new()
		t2.transform = transform
		seq.append(t2)
		tiles.append(t2)
		groups.append(run)
	var at := get_index()
	par.remove_child(self)
	for k in seq.size():
		par.add_child(seq[k], true)
		par.move_child(seq[k], at + k)
	for n in dicts:
		Ser._apply_transform(n, dicts[n])
		if transform != Transform2D.IDENTITY:
			n.transform = transform * n.transform
	if not tiles.is_empty():
		BulkTile.setup_many(tiles, groups, _lod)
	queue_free()
	return out

## Saca la figura bajo `gpos` (o null).
func extract_at(gpos: Vector2, tol: float = 0.0) -> Node2D:
	var i := hit(gpos, tol)
	return extract(i) if i >= 0 else null

## Lo que se guarda: las figuras tal cual o, si el bloque se movió, un grupo
## con su transformación (mismo formato que siempre).
func serialized() -> Array:
	var its := items()
	if transform == Transform2D.IDENTITY and visible:
		return its
	return [{"kind": "group", "name": "Lote", "pos": [position.x, position.y], "rot": rotation,
		"scale": [scale.x, scale.y], "visible": visible, "children": its}]
