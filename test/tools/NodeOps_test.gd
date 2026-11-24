## Operaciones de nodos (puras): borrar conservando la forma, unir, combinar,
## juntar vecinos y dividir.
extends GdUnitTestSuite

const NO = preload("res://script_gdscript/tools/node_ops.gd")
const CF = preload("res://script_gdscript/shapes/curve_fit.gd")

func circle_nodes(r: float, n: int) -> Array:
	# círculo exacto con n nodos (n ≥ 4)
	var out: Array = []
	var d := TAU / n
	var k := 4.0 / 3.0 * tan(d / 4.0) * r
	for i in n:
		var a := d * i
		var p := Vector2(cos(a), sin(a)) * r
		var t := Vector2(-sin(a), cos(a)) * k
		out.append([p, -t, t])
	return out

func max_radial(nodes: Array, closed: bool, r: float) -> float:
	var c := NO.curve_of(nodes)
	if closed:
		c.add_point(nodes[0][0], nodes[0][1], Vector2.ZERO)
	c.bake_interval = 0.5
	var m := 0.0
	for q in c.get_baked_points():
		m = maxf(m, absf(q.length() - r))
	return m

func test_borrar_conserva_la_forma() -> void:
	var nodes := circle_nodes(100.0, 8)
	var out := NO.delete_keep_shape(nodes, true, [1, 3, 5, 7])
	assert_int(out.size()).is_equal(4)
	assert_float(max_radial(out, true, 100.0)).is_less(0.5)
	# sin conservar (quitar el nodo a secas) se deformaría mucho
	var plain: Array = [nodes[0], nodes[2], nodes[4], nodes[6]]
	assert_float(max_radial(plain, true, 100.0)).is_greater(5.0)

func test_borrar_extremo_de_abierto() -> void:
	var nodes: Array = [[Vector2(0, 0), Vector2.ZERO, Vector2(10, 0)], [Vector2(50, 0), Vector2(-10, 0), Vector2(10, 0)], [Vector2(100, 0), Vector2(-10, 0), Vector2.ZERO]]
	var out := NO.delete_keep_shape(nodes, false, [0])
	assert_int(out.size()).is_equal(2)
	assert_vector(out[0][1]).is_equal(Vector2.ZERO)

func test_cerrar_fusionando_y_con_linea() -> void:
	var nodes: Array = [[Vector2(0, 0), Vector2.ZERO, Vector2(10, 0)], [Vector2(50, 50), Vector2.ZERO, Vector2.ZERO], [Vector2(2, 2), Vector2(5, 5), Vector2.ZERO]]
	var m := NO.close_ends(nodes, "merge")
	assert_int(m.size()).is_equal(2)
	assert_vector(m[0][0]).is_equal(Vector2(1, 1))
	var l := NO.close_ends(nodes, "line")
	assert_int(l.size()).is_equal(3)
	assert_vector(l[0][1]).is_equal(Vector2.ZERO)
	assert_vector(l[2][2]).is_equal(Vector2.ZERO)

func test_combinar_dos_trazados() -> void:
	var a: Array = [[Vector2(0, 0), Vector2.ZERO, Vector2.ZERO], [Vector2(100, 0), Vector2.ZERO, Vector2.ZERO]]
	var b: Array = [[Vector2(200, 0), Vector2.ZERO, Vector2.ZERO], [Vector2(102, 0), Vector2.ZERO, Vector2.ZERO]]
	var m := NO.combine(a, "end", b, "end", "merge")
	assert_int(m.size()).is_equal(3)
	assert_vector(m[1][0]).is_equal(Vector2(101, 0))
	assert_vector(m[2][0]).is_equal(Vector2(200, 0))
	var l := NO.combine(a, "start", b, "start", "line")
	assert_int(l.size()).is_equal(4)
	assert_vector(l[0][0]).is_equal(Vector2(100, 0))
	assert_vector(l[3][0]).is_equal(Vector2(102, 0))

func test_juntar_vecinos() -> void:
	var nodes := circle_nodes(100.0, 6)
	var out := NO.merge_neighbors(nodes, true, 0, 5)
	assert_int(out.size()).is_equal(5)
	assert_bool(NO.are_neighbors(6, true, 0, 5)).is_true()
	assert_bool(NO.are_neighbors(6, false, 0, 5)).is_false()

func test_dividir() -> void:
	var line: Array = []
	for i in 6:
		line.append([Vector2(i * 10, 0), Vector2.ZERO, Vector2.ZERO])
	var p := NO.split(line, false, [2, 4])
	assert_int(p.size()).is_equal(3)
	assert_int((p[0] as Array).size()).is_equal(3)
	assert_int((p[2] as Array).size()).is_equal(2)
	var c := NO.split(circle_nodes(50.0, 6), true, [1])
	assert_int(c.size()).is_equal(1)
	assert_int((c[0] as Array).size()).is_equal(7)        # abierto: el inicio se repite al final
	var c2 := NO.split(circle_nodes(50.0, 6), true, [1, 4])
	assert_int(c2.size()).is_equal(2)
