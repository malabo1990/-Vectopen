extends GdUnitTestSuite

## GEOMETRÍA DE TRAZADOS por la API: desplazar y simplificar objetos del
## documento, con su estilo, girados o escalados, y deshacer / rehacer.

const X = preload("res://script_gdscript/shapes/paths/path_crossings.gd")
const Geo = preload("res://script_gdscript/shapes/paths/path_geometry.gd")

var api: VectopenAPI
var ab: Node2D
var _scene: Node2D

func before() -> void:
	_scene = load("res://scenes/canvas/canvas.tscn").instantiate()
	get_tree().root.add_child(_scene)
	get_tree().current_scene = _scene
	await get_tree().process_frame
	api = PluginManager.api
	ab = api.artboard()

func before_test() -> void:
	SelectionManager.clear()
	for n in api.page_paths(ab):
		n.free()
	HistoryManager.clear()

func after() -> void:
	_scene.free()

func _box(n: Node2D) -> Rect2:
	var b := Rect2()
	var first := true
	for r in Geo.rings_of(n):
		for p in ab.global_transform.affine_inverse() * (r as PackedVector2Array):
			b = Rect2(p, Vector2.ZERO) if first else b.expand(p)
			first = false
	return b

func test_contorno_nuevo_detras_y_deshacer() -> void:
	var r: Node2D = api.add_rect(Vector2(100, 100), Vector2(200, 100))
	r.fill_color = Color.RED
	r.modulate.a = 0.5
	var b0 := _box(r)
	var out := api.offset_path([r], 10.0, {"join": 0})
	assert_int(out.size()).is_equal(1)
	var o: VectorPath = out[0]
	assert_that(o.fill_color).is_equal(Color.RED)
	assert_float(o.modulate.a).is_equal_approx(0.5, 0.001)
	assert_int(o.curve.point_count).is_equal(4)
	assert_vector(_box(o).position).is_equal_approx(b0.grow(10.0).position, Vector2.ONE * 0.01)
	assert_vector(_box(o).size).is_equal_approx(b0.grow(10.0).size, Vector2.ONE * 0.01)
	assert_int(o.get_index()).is_less(r.get_index())     # el grande, detrás
	assert_bool(SelectionManager.is_selected(o)).is_true()
	api.undo()
	assert_int(api.page_paths(ab).size()).is_equal(1)
	api.redo()
	assert_int(api.page_paths(ab).size()).is_equal(2)
	var inner: VectorPath = api.offset_path([r], -10.0)[0]
	assert_int(inner.get_index()).is_greater(r.get_index())   # el pequeño, delante
	assert_array(api.offset_path([r], -60.0)).is_empty()

func test_girado_y_escalado_la_distancia_es_la_del_documento() -> void:
	var r: Node2D = api.add_rect(Vector2(100, 100), Vector2(100, 100))
	r.scale = Vector2(2, 1)
	r.rotation = PI / 2
	var b0 := _box(r)
	var o: Node2D = api.offset_path([r], 10.0, {"join": 0})[0]
	assert_vector(_box(o).size).is_equal_approx(b0.size + Vector2(20, 20), Vector2.ONE * 0.05)

func test_marco_con_hueco_sale_en_un_solo_trazado() -> void:
	var p: VectorPath = api.add_path(PackedVector2Array([Vector2(100, 100), Vector2(300, 100), Vector2(300, 300), Vector2(100, 300)]), true, "M")
	var c := Curve2D.new()
	for q in [Vector2(150, 150), Vector2(250, 150), Vector2(250, 250), Vector2(150, 250)]:
		c.add_point(q - p.position)
	var subs: Array[Curve2D] = [c]
	p.subpaths = subs
	var o: VectorPath = api.offset_path([p], -10.0, {"join": 0, "replace": true})[0]
	assert_int(o.subpaths.size()).is_equal(1)
	assert_int(o.curve.point_count + o.subpaths[0].point_count).is_equal(8)
	assert_bool(p.is_inside_tree()).is_false()
	api.undo()
	assert_bool(p.is_inside_tree()).is_true()

func test_linea_abierta_a_un_lado_y_sentido_contrario() -> void:
	var l: VectorPath = api.add_path(PackedVector2Array([Vector2(100, 100), Vector2(300, 100)]), false, "L")
	var o: VectorPath = api.offset_path([l], 10.0, {"side": 2})[0]
	assert_bool(o.closed).is_false()
	assert_int(o.curve.point_count).is_equal(2)
	assert_float(_box(o).position.y).is_equal_approx(_box(l).position.y - 10.0, 0.01)
	var inv: VectorPath = api.offset_path([l], 10.0, {"side": 2, "reverse": true})[0]
	assert_float(inv.curve.get_point_position(0).x).is_greater(inv.curve.get_point_position(1).x)
	var both: VectorPath = api.offset_path([l], 10.0, {"side": 0, "cap": 1})[0]
	assert_bool(both.closed).is_true()
	assert_int(both.curve.point_count).is_equal(4)

func test_un_circulo_da_pocos_nodos() -> void:
	var c: Node2D = api.add_ellipse(Vector2(200, 200), Vector2(160, 160))
	var o: VectorPath = api.offset_path([c], 15.0)[0]
	assert_int(o.curve.point_count).is_less_equal(8)
	var mid := _box(o).get_center()
	var st := X.strand(X.nodes_of(o.curve, ab.global_transform.affine_inverse() * o.global_transform), true)
	for p in st["pts"]:
		assert_float((p as Vector2).distance_to(mid)).is_equal_approx(_box(c).size.x * 0.5 + 15.0, 0.2)

func test_pincel_sigue_siendo_pincel() -> void:
	var l: Line2D = auto_free(Line2D.new())
	l.points = PackedVector2Array([Vector2(100, 100), Vector2(200, 100), Vector2(300, 200)])
	l.width = 8.0
	ab.add_child(l)
	var out := api.offset_path([l], 20.0, {"side": 1})
	assert_int(out.size()).is_equal(1)
	assert_bool(out[0] is Line2D).is_true()
	assert_float(out[0].width).is_equal(8.0)

func test_expandir_el_efecto_da_un_trazado_compuesto_con_pocos_nodos() -> void:
	var c: Node2D = api.add_ellipse(Vector2(200, 200), Vector2(160, 160))
	api.add_effect(c, "Offset Path", {"distance": 12.0})
	var o: Node2D = api.expand_shape_fx(c)
	assert_bool(o is VectorPath).is_true()
	assert_int(o.curve.point_count).is_less_equal(10)
