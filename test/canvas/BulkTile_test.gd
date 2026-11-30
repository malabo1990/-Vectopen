extends GdUnitTestSuite

## LOTES (bulk_geom.gd + bulk_tile.gd): muchas figuras sencillas seguidas se
## dibujan como bloques (un nodo y una malla por cada 512) y se guardan igual
## que siempre. Se sacan como nodos al tocarlas, sin cambiar el apilado.

const CS = preload("res://scripts/canvas/canvas_serializer.gd")
const BG = preload("res://script_gdscript/canvas/bulk_geom.gd")

static func _rect(i: int, x: float, y: float) -> Dictionary:
	return {"kind": "rect", "name": "R%d" % i, "pos": [x, y], "rot": 0.0, "scale": [1.0, 1.0],
		"visible": true, "size": [10.0 + i % 7, 8.0], "corner": 0.0,
		"fill": [0.2, 0.4, 0.8, 1.0], "stroke": [0.0, 0.0, 0.0, 1.0], "stroke_w": 1.0}

static func _items(n: int) -> Array:
	var out: Array = []
	for i in n:
		var d := _rect(i, (i % 40) * 20.0, int(i / 40) * 20.0)
		if i % 3 == 1:
			d = {"kind": "circle", "name": "C%d" % i, "pos": d["pos"], "rot": 0.0, "scale": [1.0, 1.0],
				"visible": true, "size": [12.0, 12.0], "shape_mode": "whole", "start_angle_deg": 0.0,
				"end_angle_deg": 360.0, "inner_radius_ratio": 0.5, "fill": [1, 0, 0, 1], "stroke": [0, 0, 0, 1], "stroke_w": 2.0}
		elif i % 3 == 2:
			d = {"kind": "path", "name": "P%d" % i, "pos": d["pos"], "rot": 0.3, "scale": [1.0, 1.0],
				"visible": true, "pts": [[0, 0], [10, 2], [4, 9]], "in": [[0, 0], [0, -3], [2, 0]],
				"out": [[2, 0], [0, 3], [0, 0]], "path_closed": true, "fill": [0, 1, 0, 1], "stroke": [0, 0, 0, 1], "stroke_w": 1.5}
		out.append(d)
	return out

static func _norm(v) -> String:
	return JSON.stringify(JSON.parse_string(JSON.stringify(v)))

func _page() -> Node2D:
	var p := Node2D.new()
	add_child(p)
	auto_free(p)
	return p

func _tiles(p: Node) -> Array:
	return p.get_children().filter(func(c): return c is BulkTile)

func _count(p: Node) -> int:
	var c := 0
	for ch in p.get_children():
		c += (ch as BulkTile).count if ch is BulkTile else (1 if ch is Node2D else 0)
	return c

func test_que_figuras_van_en_lote() -> void:
	assert_bool(BG.eligible(_rect(0, 0, 0))).is_true()
	var con_fx := _rect(1, 0, 0)
	con_fx["fx"] = [{"type": 1}]
	assert_bool(BG.eligible(con_fx)).is_false()
	var redondeado := _rect(2, 0, 0)
	redondeado["corner"] = 4.0
	assert_bool(BG.eligible(redondeado)).is_false()
	var oculto := _rect(3, 0, 0)
	oculto["visible"] = false
	assert_bool(BG.eligible(oculto)).is_false()
	assert_bool(BG.eligible({"kind": "text", "name": "T", "text": "hola"})).is_false()

func test_pocas_figuras_siguen_como_nodos() -> void:
	var p := _page()
	CS.instantiate_elements(p, _items(BG.MIN_RUN - 1))
	assert_int(_tiles(p).size()).is_equal(0)
	assert_int(p.get_child_count()).is_equal(BG.MIN_RUN - 1)

func test_muchas_figuras_van_en_bloques_y_se_guardan_igual() -> void:
	var data := _items(1300)
	var p := _page()
	CS.instantiate_elements(p, data)
	assert_int(_tiles(p).size()).is_equal(3)   # 512 + 512 + 276
	assert_int(_count(p)).is_equal(1300)
	var back: Array = CS.serialize_elements(p)
	assert_int(back.size()).is_equal(1300)
	for k in [0, 1, 2, 511, 512, 1299]:
		assert_str(_norm(back[k])).is_equal(_norm(data[k]))
	# el texto JSON del guardado rápido dice lo mismo
	var parsed = JSON.parse_string(CS.serialize_elements_json(p))
	assert_int((parsed as Array).size()).is_equal(1300)
	assert_str(_norm(parsed[700])).is_equal(_norm(data[700]))

func test_una_figura_rara_en_medio_parte_el_lote_sin_cambiar_el_orden() -> void:
	var data := _items(800)
	var rara := _rect(9999, 5, 5)
	rara["stroke_style"] = 1   # discontinuo: va como nodo normal
	data.insert(400, rara)
	var p := _page()
	CS.instantiate_elements(p, data)
	var back: Array = CS.serialize_elements(p)
	assert_int(back.size()).is_equal(801)
	assert_str(String(back[400]["name"])).is_equal("R9999")
	assert_str(String(back[401]["name"])).is_equal(String(data[401]["name"]))

func test_sacar_figuras_mantiene_el_apilado() -> void:
	var data := _items(600)
	var p := _page()
	CS.instantiate_elements(p, data)
	var t: BulkTile = _tiles(p)[0]
	var n := t.extract(100)
	assert_object(n).is_not_null()
	assert_str(String(n.name)).is_equal(String(data[100]["name"]))
	assert_bool(n is BulkTile).is_false()
	assert_int(_count(p)).is_equal(600)
	var got := (_tiles(p)[0] as BulkTile).extract_many(PackedInt32Array([3, 50, 51]))
	assert_int(got.size()).is_equal(3)
	assert_int(_count(p)).is_equal(600)
	var back: Array = CS.serialize_elements(p)
	for k in 600:
		if String(back[k]["name"]) != String(data[k]["name"]):
			fail("orden cambiado en %d: %s ≠ %s" % [k, back[k]["name"], data[k]["name"]])
			return
	# la figura sacada conserva su posición
	assert_vector(n.position).is_equal_approx(Vector2(data[100]["pos"][0], data[100]["pos"][1]), Vector2(0.001, 0.001))

func test_bloque_movido_se_guarda_como_grupo() -> void:
	var p := _page()
	CS.instantiate_elements(p, _items(300))
	var t: BulkTile = _tiles(p)[0]
	t.position = Vector2(50, 20)
	var back: Array = CS.serialize_elements(p)
	assert_int(back.size()).is_equal(1)
	assert_str(String(back[0]["kind"])).is_equal("group")
	assert_int((back[0]["children"] as Array).size()).is_equal(300)
	# y al abrirlo vuelve a ser lote dentro del grupo
	var p2 := _page()
	CS.instantiate_elements(p2, back)
	var g: Node = p2.get_child(0)
	assert_int(_count(g)).is_equal(300)
	assert_int(_tiles(g).size()).is_equal(1)

func test_varios_hilos_dan_la_misma_malla() -> void:
	var data := _items(1024)
	var a: Array = BulkTile.build_arrays(data.slice(0, 512), 2.0, {}, {})
	var t1 := BulkTile.new()
	var t2 := BulkTile.new()
	var p := _page()
	p.add_child(t1)
	p.add_child(t2)
	BulkTile.setup_many([t1, t2], [data.slice(0, 512), data.slice(512)], 2.0)
	if BulkTile.native() == null:
		# GDScript en varios hilos = GDScript en uno: la misma malla
		assert_int(t1._mesh.surface_get_array_len(0)).is_equal((a[0] as PackedVector2Array).size())
		assert_bool(t1.local_rect().is_equal_approx(a[3])).is_true()
	else:
		# malla nativa (lyon, con índices): mismas figuras, mismas cajas (± 3 px de
		# uniones del trazo)
		var r: Rect2 = a[3]
		var rn := t1.local_rect()
		assert_bool(rn.position.distance_to(r.position) < 3.0 and rn.end.distance_to(r.end) < 3.0).override_failure_message("%s ≠ %s" % [rn, r]).is_true()
		assert_int(t1._boxes.size()).is_equal(512 * 4)
		assert_bool(t1._mesh != null and t1._mesh.get_surface_count() == 1).is_true()

func test_clic_encuentra_la_figura_de_arriba() -> void:
	var data: Array = []
	for i in 300:
		data.append(_rect(i, 0.0, 0.0))   # todas apiladas en el mismo sitio
	var p := _page()
	CS.instantiate_elements(p, data)
	var t: BulkTile = _tiles(p)[0]
	assert_int(t.hit(p.to_global(Vector2(1, 1)))).is_equal(299)
	assert_int(t.hit(p.to_global(Vector2(500, 500)))).is_equal(-1)
	# el CENTRO exacto (cae en la diagonal entre los dos triángulos del rectángulo)
	assert_int(t.hit(p.to_global(Vector2(0, 0)))).is_equal(299)

func test_contorno_con_uniones() -> void:
	var tri := PackedVector2Array([Vector2(0, 0), Vector2(20, 0), Vector2(10, 15)])
	for join in [0, 1, 2]:
		var out := PackedVector2Array()
		BG.stroke_soup(tri, true, 2.0, join, 4.0, out)
		assert_int(out.size() % 3).is_equal(0)
		assert_int(out.size()).is_greater(17)
	var open := PackedVector2Array()
	BG.stroke_soup(PackedVector2Array([Vector2(0, 0), Vector2(10, 0)]), false, 2.0, 0, 4.0, open)
	assert_int(open.size()).is_equal(6)
