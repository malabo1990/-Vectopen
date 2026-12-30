extends GdUnitTestSuite

## RELLENO INTELIGENTE (shapes/fill/smart_fill.gd): sitio en las capas, líneas
## visibles, recolorear, deshacer, seguir a las líneas, guardar y copiar.

const S = preload("res://script_gdscript/shapes/fill/smart_fill.gd")
const Ser = preload("res://scripts/canvas/canvas_serializer.gd")

var api: VectopenAPI
var ab: Node2D
var _scene: Node2D

func before() -> void:
	_scene = load("res://scenes/canvas/canvas.tscn").instantiate()
	get_tree().root.add_child(_scene)
	get_tree().current_scene = _scene
	await get_tree().process_frame
	api = PluginManager.api

func after() -> void:
	_scene.free()

func before_test() -> void:
	ab = api.artboard()
	api.delete(ab.get_children().filter(func(c) -> bool: return api.is_shape(c)))
	HistoryManager.clear()

func _line(a: Vector2, b: Vector2, w := 4.0) -> VectorPath:
	return api.add_line(a, b, w) as VectorPath

func _p(v: Vector2) -> Vector2:
	return ab.global_transform * v

## Una caja de cuatro líneas sueltas, de (100,100) a (300,300).
func _box() -> Array:
	return [_line(Vector2(90, 100), Vector2(310, 100)), _line(Vector2(300, 90), Vector2(300, 310)),
		_line(Vector2(310, 300), Vector2(90, 300)), _line(Vector2(100, 310), Vector2(100, 90))]

func _area(g: Node2D) -> float:
	var a := 0.0
	for r in S.Src.PathCut.global_polys(g):
		a += absf(S.PolySet.area(r)) * (1.0 if a == 0.0 else -1.0)
	return a

func _settle() -> void:
	for i in 4:
		await get_tree().process_frame

func test_goes_under_the_lines_and_leaves_them_alone() -> void:
	var ls := _box()
	var was: Array = ls.map(func(n) -> int: return S.Src.shape_key(n))
	var out := api.smart_fill(_p(Vector2(200, 200)), Color.GREEN)
	assert_int(out.size()).is_equal(1)
	var g: VectorPath = out[0]
	assert_float(_area(g)).is_equal_approx(40000.0, 5.0)
	assert_int(g.curve.point_count).is_equal(4)
	assert_int(g.get_index()).is_less((ls[0] as Node).get_index())
	assert_that(g.fill_color).is_equal(Color.GREEN)
	assert_array(ls.map(func(n) -> int: return S.Src.shape_key(n))).is_equal(was)
	assert_array(api.smart_fill(_p(Vector2(500, 500)), Color.GREEN)).is_empty()   # fuera no hay zona
	HistoryManager.undo()
	assert_object(g.get_parent()).is_null()
	HistoryManager.redo()
	assert_int(g.get_index()).is_less((ls[0] as Node).get_index())

func test_second_click_recolours() -> void:
	_box()
	var a: Node2D = api.smart_fill(_p(Vector2(200, 200)), Color.GREEN)[0]
	var b: Node2D = api.smart_fill(_p(Vector2(150, 250)), Color.RED)[0]
	assert_object(b).is_same(a)
	assert_that(a.fill_color).is_equal(Color.RED)
	HistoryManager.undo()
	assert_that(a.fill_color).is_equal(Color.GREEN)
	api.smart_fill("all", Color.BLUE, {"keep": true})
	assert_that(a.fill_color).is_equal(Color.GREEN)

func test_gradient_and_pattern() -> void:
	_box()
	var grad := {"type": "linear", "angle": 0.0, "stops": [[0.0, Color.RED], [1.0, Color.BLUE]]}
	var g: VectorPath = api.smart_fill(_p(Vector2(200, 200)), grad)[0]
	assert_bool(g.has_gradient_fill()).is_true()
	api.smart_fill(_p(Vector2(200, 200)), {"type": "pattern", "id": "dots", "params": {}, "color": Color.WHITE})
	assert_bool(S.Patterns.fill_of(g).is_empty()).is_false()
	HistoryManager.undo()
	assert_bool(S.Patterns.fill_of(g).is_empty()).is_true()
	assert_bool(g.has_gradient_fill()).is_true()

## La línea de una figura con relleno queda debajo: no se tapa su mitad de dentro.
func test_over_a_filled_shape_keeps_its_stroke_visible() -> void:
	var r := api.add_rect(Vector2(200, 200), Vector2(200, 200))
	r.fill_color = Color.WHITE
	r.stroke_color = Color.BLACK
	r.stroke_width = 10.0
	var l := _line(Vector2(200, 50), Vector2(200, 350), 10.0)
	var g: Node2D = api.smart_fill(_p(Vector2(150, 200)), Color.GREEN)[0]
	assert_int(g.get_index()).is_greater(r.get_index())
	assert_int(g.get_index()).is_less(l.get_index())
	# 100×200 menos 5 por los tres lados de la figura; por el de la línea, entero
	assert_float(_area(g)).is_equal_approx(95.0 * 190.0, 10.0)

func test_details_drawn_first_stay_on_top() -> void:
	var hatch := _line(Vector2(150, 200), Vector2(250, 200))
	_box()
	var g: Node2D = api.smart_fill(_p(Vector2(200, 150)), Color.GREEN)[0]
	assert_int(g.get_index()).is_less(hatch.get_index())

func test_inside_a_group_stays_in_the_group() -> void:
	var grp := api.group(_box())
	var g: Node2D = api.smart_fill(_p(Vector2(200, 200)), Color.GREEN)[0]
	assert_object(g.get_parent()).is_same(grp)
	assert_float(_area(g)).is_equal_approx(40000.0, 5.0)

# ── en vivo ──────────────────────────────────────────────────────────────────
func test_follows_a_moved_line() -> void:
	var ls := _box()
	var g: Node2D = api.smart_fill(_p(Vector2(200, 200)), Color.GREEN)[0]
	await _settle()
	api.set_prop(ls[1], "position", ls[1].position - Vector2(50, 0))
	await _settle()
	assert_float(_area(g)).is_equal_approx(30000.0, 5.0)
	HistoryManager.undo()
	await _settle()
	assert_float(_area(g)).is_equal_approx(40000.0, 5.0)

func test_follows_edited_nodes() -> void:
	var ls := _box()
	var g: Node2D = api.smart_fill(_p(Vector2(200, 200)), Color.GREEN)[0]
	await _settle()
	var c := (ls[0].curve as Curve2D).duplicate() as Curve2D
	c.add_point(ls[0].transform.affine_inverse() * Vector2(200, 50), Vector2.ZERO, Vector2.ZERO, 1)
	api.set_prop(ls[0], "curve", c)
	await _settle()
	assert_float(_area(g)).is_greater(44000.0)

# regression: con solo sus líneas, por un hueco el relleno tapaba la página
func test_an_opened_gap_does_not_flood_other_fills() -> void:
	# marco con una pared y un estante: tres zonas y un círculo suelto
	api.add_path(PackedVector2Array([Vector2(20, 20), Vector2(780, 20), Vector2(780, 580), Vector2(20, 580)]), true).fill_color = Color(0, 0, 0, 0)
	_line(Vector2(300, 10), Vector2(300, 590))
	var shelf := _line(Vector2(10, 300), Vector2(303, 300))
	var top: Node2D = api.smart_fill(_p(Vector2(100, 100)), Color.RED)[0]
	var low: Node2D = api.smart_fill(_p(Vector2(100, 450)), Color.BLUE)[0]
	await _settle()
	var a := _area(top)
	var b := _area(low)
	# el estante se suelta de la pared: las dos zonas se juntan
	api.set_prop(shelf, "position", shelf.position - Vector2(80, 0))
	await _settle()
	assert_float(_area(top)).is_equal_approx(a, 60.0)
	assert_float(_area(low)).is_equal_approx(b, 60.0)
	# vuelve, y sigue enganchado
	api.set_prop(shelf, "position", shelf.position + Vector2(80, 50))
	await _settle()
	assert_float(_area(top)).is_equal_approx(a + 280.0 * 50.0, 80.0)

func test_growing_far_respects_the_other_lines() -> void:
	# celda 1 de tres; al abrirse no salta por encima de la pared de la 2
	for y in [100, 300]:
		_line(Vector2(90, y), Vector2(710, y))
	var walls := [100, 300, 500, 700].map(func(x: int) -> VectorPath: return _line(Vector2(x, 90), Vector2(x, 310)))
	var g: Node2D = api.smart_fill(_p(Vector2(200, 200)), Color.GREEN)[0]
	await _settle()
	assert_float(_area(g)).is_equal_approx(40000.0, 5.0)
	api.set_prop(walls[1], "position", walls[1].position + Vector2(0, 400))
	await _settle()
	assert_float(_area(g)).is_less(80100.0)

func test_moving_only_the_fill_lets_it_go() -> void:
	var ls := _box()
	var g: Node2D = api.smart_fill(_p(Vector2(200, 200)), Color.GREEN)[0]
	await _settle()
	assert_bool(S.is_live(g)).is_true()
	api.set_prop(g, "position", g.position + Vector2(400, 0))
	await _settle()
	assert_bool(S.is_live(g)).is_false()
	api.set_prop(ls[1], "position", ls[1].position - Vector2(50, 0))
	await _settle()
	assert_float(_area(g)).is_equal_approx(40000.0, 5.0)
	HistoryManager.undo()
	HistoryManager.undo()
	await _settle()
	assert_bool(S.is_live(g)).is_true()

func test_moving_everything_keeps_the_link() -> void:
	var ls := _box()
	var g: Node2D = api.smart_fill(_p(Vector2(200, 200)), Color.GREEN)[0]
	await _settle()
	api.begin("todo")
	for n in ls + [g]:
		api.set_prop(n, "position", n.position + Vector2(60, 40))
	api.end()
	await _settle()
	assert_bool(S.is_live(g)).is_true()
	api.set_prop(ls[1], "position", ls[1].position - Vector2(50, 0))
	await _settle()
	assert_float(_area(g)).is_equal_approx(30000.0, 5.0)

func test_deleted_line_keeps_the_shape() -> void:
	var ls := _box()
	var g: Node2D = api.smart_fill(_p(Vector2(200, 200)), Color.GREEN)[0]
	await _settle()
	api.delete(ls[2])
	await _settle()
	assert_float(_area(g)).is_equal_approx(40000.0, 5.0)
	HistoryManager.undo()
	await _settle()
	assert_bool(S.is_live(g)).is_true()

## Al recortar las puntas que sobran las líneas son otras: se vuelve a enganchar.
func test_trimmed_lines_are_found_again() -> void:
	var ls := _box()
	var g: Node2D = api.smart_fill(_p(Vector2(200, 200)), Color.GREEN)[0]
	await _settle()
	var fresh: Array = api.trim_section(ls[0], _p(Vector2(92, 100)))
	assert_array(fresh).is_not_empty()
	await _settle()
	assert_bool(S.is_live(g)).is_true()
	assert_float(_area(g)).is_equal_approx(40000.0, 5.0)

func test_gap_mode_is_kept_when_following() -> void:
	var a := _line(Vector2(100, 100), Vector2(300, 100))
	api.add_path(PackedVector2Array([Vector2(300, 107), Vector2(300, 300), Vector2(100, 300), Vector2(100, 107)]))
	assert_array(api.fill_regions({"mode": "exact"})).is_empty()
	var g: Node2D = api.smart_fill(_p(Vector2(200, 200)), Color.GREEN, {"mode": "medium"})[0]
	await _settle()
	api.set_prop(a, "position", a.position - Vector2(0, 2))
	await _settle()
	assert_float(_area(g)).is_equal_approx(40400.0, 5.0)

func test_close_gaps_for_real() -> void:
	_line(Vector2(100, 100), Vector2(300, 100))
	var u := api.add_path(PackedVector2Array([Vector2(300, 107), Vector2(300, 300), Vector2(100, 300), Vector2(100, 107)])) as VectorPath
	assert_int(api.close_gaps({"mode": "medium"})).is_equal(2)
	assert_int(api.fill_regions({"mode": "exact"}).size()).is_equal(1)
	HistoryManager.undo()
	assert_int(u.curve.point_count).is_equal(4)
	assert_array(api.fill_regions({"mode": "exact"})).is_empty()

func test_saved_loaded_and_copied() -> void:
	var ls := _box()
	var g: Node2D = api.smart_fill(_p(Vector2(200, 200)), Color.GREEN)[0]
	await _settle()
	var copies: Array = []
	for n in [g] + ls:   # como en las capas: el relleno, debajo
		var d: Dictionary = JSON.parse_string(JSON.stringify(Ser._serialize_element(n)))
		var q := Ser._element_from(d)
		ab.add_child(q)
		Ser._apply_transform(q, d)
		q.position += Vector2(500, 0)
		copies.append(q)
	await _settle()
	var h: Node2D = copies[0]
	assert_bool(S.is_live(h)).is_true()
	api.set_prop(copies[2], "position", copies[2].position - Vector2(50, 0))
	await _settle()
	assert_float(_area(h)).is_equal_approx(30000.0, 5.0)
	assert_float(_area(g)).is_equal_approx(40000.0, 5.0)

func test_brush_strokes() -> void:
	var pts := PackedVector2Array()
	for i in 60:
		pts.append(Vector2(300, 300) + Vector2.from_angle(TAU * i / 61.0) * 80.0)
	var b: Line2D = api.add_brush(pts, 8.0) if api.has_method("add_brush") else null
	if b == null:
		b = Line2D.new()
		b.points = pts
		b.width = 8.0
		b.set_meta("shape_type", "brush")
		api.add(b)
	var g: VectorPath = api.smart_fill(_p(Vector2(300, 300)), Color.GREEN)[0]
	assert_int(g.curve.point_count).is_less(16)
	assert_float(_area(g)).is_equal_approx(PI * 6400.0, 80.0)

func test_all_with_several_colours() -> void:
	_box()
	_line(Vector2(200, 80), Vector2(200, 320))
	_line(Vector2(80, 200), Vector2(320, 200))
	var out := api.smart_fill("all", [Color.RED, Color.GREEN])
	assert_int(out.size()).is_equal(4)
	assert_that(out[0].fill_color).is_not_equal(out[1].fill_color)
	HistoryManager.undo()   # un solo paso
	assert_int(ab.get_children().filter(func(c) -> bool: return S.is_fill(c)).size()).is_equal(0)

## El duplicado sigue a las líneas duplicadas; uno suelto no sigue a nadie.
func test_duplicates_follow_their_own_lines() -> void:
	var ls := _box()
	var g: Node2D = api.smart_fill(_p(Vector2(200, 200)), Color.GREEN)[0]
	await _settle()
	var twins: Array = ([g] + ls).map(func(n: Node2D) -> Node2D: return api.duplicate(n, Vector2(400, 0)))
	var alone := api.duplicate(g, Vector2(0, 400))
	await _settle()
	assert_bool(S.is_live(alone)).is_false()
	assert_bool(S.is_live(twins[0])).is_true()
	api.set_prop(twins[2], "position", twins[2].position - Vector2(50, 0))
	await _settle()
	assert_float(_area(twins[0])).is_equal_approx(30000.0, 5.0)
	assert_float(_area(g)).is_equal_approx(40000.0, 5.0)
	assert_float(_area(alone)).is_equal_approx(40000.0, 5.0)

## Muchas zonas: rellenarlas todas y mover una línea no para la app.
## Los cruces recordados dan el mismo mapa que calcularlos todos otra vez.
func test_remembered_crossings_give_the_same_map() -> void:
	seed(11)
	var page: Node2D = ab
	var lines: Array = []
	for i in 14:
		lines.append(_line(_p(Vector2(randf() * 400, randf() * 400)), _p(Vector2(randf() * 400, randf() * 400))))
	for round in 6:
		var map := S.map_of(page, {})
		var fresh: Array = S.Src.strands(map["lines"]).map(func(st: Dictionary) -> Dictionary:
			var c := st.duplicate()
			c.erase("uid")
			return c)
		var plain := S.Map.build(fresh, {})
		assert_int(map["edges"].size()).is_equal(plain["edges"].size())
		var areas := func(m: Dictionary) -> Array:
			var out: Array = S.Map.visible_faces(m).map(func(k: int) -> float: return snappedf(m["faces"][k]["area"], 0.1))
			out.sort()
			return out
		assert_array(areas.call(map)).is_equal(areas.call(plain))
		(lines[round] as Node2D).position += Vector2(17, 9)

func test_speed_many_regions() -> void:
	for i in 21:
		_line(Vector2(50, 50 + i * 30), Vector2(650, 50 + i * 30), 2.0)
		_line(Vector2(50 + i * 30, 50), Vector2(50 + i * 30, 650), 2.0)
	var t := Time.get_ticks_msec()
	var map := api.fill_map()
	var t1 := Time.get_ticks_msec()
	var out := api.smart_fill("all", [Color.RED, Color.GREEN, Color.BLUE], {"map": map})
	var t2 := Time.get_ticks_msec()
	assert_int(out.size()).is_equal(400)
	await _settle()
	var l: Node2D = ab.get_children().filter(func(c) -> bool: return c is VectorPath and not S.is_fill(c))[10]
	var t3 := Time.get_ticks_usec()
	l.position.y += 4.0
	S.follow([l])
	print("BENCH mapa %d ms · 400 rellenos %d ms · seguir una línea (20-40 zonas) %.1f ms" % [t1 - t, t2 - t1, (Time.get_ticks_usec() - t3) / 1000.0])
