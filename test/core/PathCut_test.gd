extends GdUnitTestSuite

## EDICIÓN DE TRAZADOS (path_cut.gd + API): Cuchillo, Borrador vectorial,
## Tijeras y Contornear trazo, con estilo conservado y un paso de deshacer.

const PathCut = preload("res://script_gdscript/shapes/path_cut.gd")

var api: VectopenAPI
var ab: Node2D

func before_test() -> void:
	var s: Node2D = load("res://scenes/canvas/canvas.tscn").instantiate()
	add_child(s)
	get_tree().current_scene = s
	auto_free(s)
	await get_tree().process_frame
	api = PluginManager.api
	ab = api.artboard()
	HistoryManager.clear()

func _area(n: Node2D) -> float:
	var a := 0.0
	for r in PathCut.global_polys(n):
		var t := 0.0
		for i in r.size():
			t += r[i].cross(r[(i + 1) % r.size()])
		a += absf(t) * 0.5
	return a

func _g(p: Vector2) -> Vector2:
	return ab.global_transform * p

func test_cuchillo_parte_un_rectangulo_en_dos() -> void:
	var r = api.add_rect(Vector2(200, 200), Vector2(200, 100), 0.0, "R")
	r.fill_color = Color.RED
	var a0 := _area(r)
	var out := api.knife([r], PackedVector2Array([_g(Vector2(200, 100)), _g(Vector2(200, 300))]))
	assert_int(out.size()).is_equal(2)
	assert_object(r.get_parent()).is_null()
	var a1 := _area(out[0]) + _area(out[1])
	assert_float(a1).is_equal_approx(a0, a0 * 0.02)
	assert_that(out[0].fill_color).is_equal(Color.RED)
	api.undo()
	assert_object(r.get_parent()).is_equal(ab)
	assert_object(out[0].get_parent()).is_null()
	api.redo()
	assert_object(out[0].get_parent()).is_equal(ab)

func test_cuchillo_que_no_cruza_no_hace_nada() -> void:
	var r = api.add_rect(Vector2(200, 200), Vector2(100, 100), 0.0, "R")
	var out := api.knife([r], PackedVector2Array([_g(Vector2(500, 0)), _g(Vector2(500, 50))]))
	assert_array(out).is_empty()
	assert_object(r.get_parent()).is_equal(ab)

func test_cuchillo_parte_un_trazado_abierto() -> void:
	var l = api.add_path(PackedVector2Array([Vector2(100, 100), Vector2(400, 100)]), false, "L")
	var out := api.knife([l], PackedVector2Array([_g(Vector2(250, 50)), _g(Vector2(250, 150))]))
	assert_int(out.size()).is_equal(2)
	assert_bool(out[0].closed).is_false()

func test_borrador_hace_un_agujero_que_parte() -> void:
	var r = api.add_rect(Vector2(200, 200), Vector2(200, 100), 0.0, "R")
	var a0 := _area(r)
	var out := api.erase_vector([r], PackedVector2Array([_g(Vector2(200, 120)), _g(Vector2(200, 280))]), 20.0)
	assert_int(out.size()).is_equal(2)
	var a1 := _area(out[0]) + _area(out[1])
	assert_float(a1).is_equal_approx(a0 - 20.0 * 100.0, a0 * 0.03)

func test_borrador_lejos_no_toca() -> void:
	var r = api.add_rect(Vector2(200, 200), Vector2(100, 100), 0.0, "R")
	assert_array(api.erase_vector([r], PackedVector2Array([_g(Vector2(600, 600))]), 10.0)).is_empty()

func test_borrador_que_lo_cubre_todo_lo_borra() -> void:
	var r = api.add_rect(Vector2(200, 200), Vector2(20, 20), 0.0, "R")
	var out := api.erase_vector([r], PackedVector2Array([_g(Vector2(180, 200)), _g(Vector2(220, 200))]), 80.0)
	assert_array(out).is_empty()
	assert_object(r.get_parent()).is_null()
	api.undo()
	assert_object(r.get_parent()).is_equal(ab)

func test_tijeras_abren_un_cerrado_y_parten_un_abierto() -> void:
	var r = api.add_rect(Vector2(200, 200), Vector2(100, 100), 0.0, "R")
	var out := api.scissors(r, _g(Vector2(200, 150)), 4.0)
	assert_int(out.size()).is_equal(1)
	assert_bool(out[0].closed).is_false()
	var l = api.add_path(PackedVector2Array([Vector2(100, 400), Vector2(300, 400)]), false, "L")
	var out2 := api.scissors(l, _g(Vector2(150, 401)), 4.0)
	assert_int(out2.size()).is_equal(2)
	assert_array(api.scissors(l, _g(Vector2(150, 480)), 4.0)).is_empty()

func test_contornear_trazo_con_relleno() -> void:
	var r = api.add_rect(Vector2(200, 200), Vector2(100, 100), 0.0, "R")
	r.fill_color = Color.YELLOW
	r.stroke_color = Color.BLUE
	r.stroke_width = 10.0
	var g = api.outline_stroke(r)
	assert_object(g).is_not_null()
	assert_int(g.get_child_count()).is_equal(2)
	var fill = g.get_child(0)
	var line = g.get_child(1)
	assert_that(fill.fill_color).is_equal(Color.YELLOW)
	assert_float(fill.stroke_width).is_equal(0.0)
	assert_that(line.fill_color).is_equal(Color.BLUE)
	assert_float(line.stroke_width).is_equal(0.0)
	assert_int(line.subpaths.size()).is_equal(1)   # el hueco interior
	api.undo()
	assert_object(r.get_parent()).is_equal(ab)

func test_contornear_trazo_de_una_linea() -> void:
	var l = api.add_path(PackedVector2Array([Vector2(100, 500), Vector2(300, 500)]), false, "L")
	l.stroke_width = 8.0
	var o = api.outline_stroke(l)
	assert_object(o).is_not_null()
	assert_bool(o is VectorPath and o.closed).is_true()
	var b := PathCut.global_bounds(o)
	assert_float(b.size.y).is_equal_approx(8.0 * ab.global_transform.get_scale().y, 0.6)
