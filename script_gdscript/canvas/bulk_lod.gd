# =============================================================================
# RUTA: res://script_gdscript/canvas/bulk_lod.gd
# DETALLE DE LOS LOTES según el zoom: un solo nodo vigila la cámara y, cuando
# te acercas, rehace con más lados las elipses de los bloques VISIBLES (con un
# tope de ~6 ms por fotograma). Lejos, los bloques se quedan ligeros.
# =============================================================================
extends Node

const BG = preload("res://script_gdscript/canvas/bulk_geom.gd")

static var _inst: Node = null
static var tiles := {}   # id de instancia → BulkTile

static func ensure(t: Node) -> void:
	tiles[t.get_instance_id()] = t
	if (_inst == null or not is_instance_valid(_inst)) and t.is_inside_tree():
		var n: Node = load("res://script_gdscript/canvas/bulk_lod.gd").new()
		n.name = "_BulkLod"
		t.get_tree().root.add_child.call_deferred(n)
		_inst = n

static func forget(t: Node) -> void:
	tiles.erase(t.get_instance_id())

var _last := 0.0
var _pending := false

func _process(_d: float) -> void:
	if tiles.is_empty():
		return
	var vp := get_tree().root
	var ct := vp.get_canvas_transform()
	var z := ct.get_scale().x
	if not _pending and absf(z - _last) <= absf(z) * 1e-4:
		return
	_last = z
	var view := BG.xbox(ct.affine_inverse(), vp.get_visible_rect())
	var t0 := Time.get_ticks_msec()
	_pending = false
	for id in tiles.keys():
		var t = tiles.get(id)
		if not is_instance_valid(t):
			tiles.erase(id)
			continue
		if t.get_viewport() != vp or not t.is_visible_in_tree():
			continue
		var lod: float = t.view_lod(t)
		if t.needs_finer(lod) and t.global_rect().intersects(view):
			t.rebuild_at(lod)
			if Time.get_ticks_msec() - t0 > 6:
				_pending = true
				return
