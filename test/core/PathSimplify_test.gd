extends GdUnitTestSuite

## SIMPLIFICAR (shapes/paths/path_simplify.gd): menos nodos, misma forma,
## esquinas y rectas intactas, y siempre dentro de la tolerancia.

const X = preload("res://script_gdscript/shapes/paths/path_crossings.gd")
const S = preload("res://script_gdscript/shapes/paths/path_simplify.gd")

func _poly(pts: Array) -> Curve2D:
	var c := Curve2D.new()
	for p in pts:
		c.add_point(p)
	return c

func _circle(n: int, r: float, noise: float = 0.0) -> Curve2D:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var c := Curve2D.new()
	for i in n:
		c.add_point(Vector2.from_angle(TAU * i / n) * (r + rng.randf_range(-noise, noise)))
	return c

func test_curva_con_muchos_nodos() -> void:
	var r := S.simplify(_circle(200, 150), true, 0.5)
	assert_int(r["after"]).is_less_equal(8)
	assert_float(r["error"]).is_less(0.6)

func test_temblor_de_mano() -> void:
	var r := S.simplify(_circle(300, 150, 0.4), true, 1.0)
	assert_int(r["after"]).is_less_equal(14)
	assert_float(r["error"]).is_less(1.3)

func test_triangulo_y_recta_con_nodos_de_mas() -> void:
	var v := [Vector2(0, 0), Vector2(200, 0), Vector2(100, 170)]
	var pts: Array = []
	for k in 3:
		for j in 12:
			pts.append((v[k] as Vector2).lerp(v[(k + 1) % 3], j / 12.0))
	var r := S.simplify(_poly(pts), true, 1.0)
	assert_int(r["after"]).is_equal(3)
	var c: Curve2D = r["curve"]
	for i in 3:
		assert_bool(c.get_point_in(i) == Vector2.ZERO and c.get_point_out(i) == Vector2.ZERO).is_true()
		assert_float(v.map(func(q): return (q as Vector2).distance_to(c.get_point_position(i))).min()).is_less(0.01)
	var line: Array = []
	for j in 30:
		line.append(Vector2(j * 10, j * 5))
	var l := S.simplify(_poly(line), false, 0.5)
	assert_int(l["after"]).is_equal(2)
	assert_vector((l["curve"] as Curve2D).get_point_position(1)).is_equal_approx(Vector2(290, 145), Vector2.ONE * 0.01)

func test_pocos_nodos_no_se_tocan() -> void:
	var c := Curve2D.new()   # un círculo de cuatro nodos ya es lo mínimo
	for i in 4:
		var d := Vector2.from_angle(PI * 0.5 * i) * 100.0
		var t := d.rotated(PI * 0.5) * 0.5522847
		c.add_point(d, -t, t)
	assert_object(S.simplify(c, true, 0.5)["curve"]).is_same(c)
	var t3 := _poly([Vector2(0, 0), Vector2(100, 0), Vector2(50, 80)])
	assert_object(S.simplify(t3, true, 1.0)["curve"]).is_same(t3)

func test_partir_y_simplificar_devuelve_los_nodos_de_antes() -> void:
	# una curva de 3 nodos partida en 40 trozos exactos
	var st := X.strand([[Vector2(0, 0), Vector2.ZERO, Vector2(80, -120)], [Vector2(200, 50), Vector2(-60, -90), Vector2(60, 90)], [Vector2(400, 0), Vector2(-40, 160), Vector2.ZERO]], false)
	var nodes: Array = []
	for i in 40:
		var pc := X.piece(st, i * 2.0 / 40.0, (i + 1) * 2.0 / 40.0)
		if nodes.is_empty():
			nodes = pc
		else:
			nodes[nodes.size() - 1][2] = pc[0][2]
			nodes.append_array(pc.slice(1))
	var r := S.simplify(X.curve_of(nodes), false, 0.2)
	assert_int(r["before"]).is_equal(41)
	assert_int(r["after"]).is_less_equal(4)
	assert_float(r["error"]).is_less(0.25)

func test_los_modos_van_de_menos_a_mas() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var c := Curve2D.new()
	for i in 240:
		var x := i * 3.0
		c.add_point(Vector2(x, sin(x * 0.02) * 90.0 + sin(x * 0.11) * 6.0 + rng.randf_range(-0.5, 0.5)))
	var last := 240
	for m in ["light", "balanced", "strong"]:
		var tol := S.tolerance_for(m, 700.0)
		var r := S.simplify(c, false, tol, {"corner": S.MODES[m]["corner"]})
		print("BENCH %s: %d nodos, error %.2f de %.2f" % [m, r["after"], r["error"], tol])
		assert_int(r["after"]).is_less(last)
		assert_float(r["error"]).is_less(tol * 1.35)
		last = r["after"]

func test_un_garabato_largo_no_se_eterniza() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var c := Curve2D.new()
	var p := Vector2.ZERO
	var a := 0.0
	for i in 4000:
		a += rng.randf_range(-0.35, 0.35)
		p += Vector2.from_angle(a) * 4.0
		c.add_point(p)
	var t0 := Time.get_ticks_msec()
	var r := S.simplify(c, false, 1.0)
	var ms := Time.get_ticks_msec() - t0
	print("BENCH 4000 nodos → %d en %d ms, error %.2f" % [r["after"], ms, r["error"]])
	assert_int(ms).is_less(4000)
	assert_int(r["after"]).is_less(1500)

# ── de puntos a curva ────────────────────────────────────────────────────────
func test_puntos_finos_vuelven_a_ser_curva_y_recta() -> void:
	# un rectángulo redondeado muestreado
	var pts := PackedVector2Array()
	for k in 4:
		var c: Vector2 = [Vector2(180, 80), Vector2(20, 80), Vector2(20, 20), Vector2(180, 20)][k]
		for j in 31:
			pts.append(c + Vector2.from_angle(PI * 0.5 * (k + j / 30.0)) * 20.0)
	var c2 := S.points_to_curve(pts, true)
	assert_int(c2.point_count).is_less_equal(8)
	var st := X.strand(X.nodes_of(c2), true)
	assert_float(S._far(pts, st["pts"])).is_less(0.1)
	# polígono de 24 lados: rectas de verdad, 24 nodos sin tiradores
	var pol := PackedVector2Array()
	for i in 24:
		pol.append(Vector2.from_angle(TAU * i / 24.0) * 200.0)
	assert_int(S.points_to_curve(pol, true).point_count).is_equal(24)
