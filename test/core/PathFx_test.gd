extends GdUnitTestSuite

## EFECTOS DE FORMA (path_fx.gd): cada efecto transforma los anillos como se
## espera, sin tocar el contorno original, y la lista se aplica en orden.

const PathFx = preload("res://script_gdscript/shapes/path_fx.gd")

func _sq(s := 100.0) -> PackedVector2Array:
	return PackedVector2Array([Vector2(0, 0), Vector2(s, 0), Vector2(s, s), Vector2(0, s)])

func _fx(t: String, extra := {}) -> Dictionary:
	var d := PathFx.defaults(t)
	d["type"] = t
	d["enabled"] = true
	d.merge(extra, true)
	return d

func _area(r: PackedVector2Array) -> float:
	var a := 0.0
	for i in r.size():
		a += r[i].cross(r[(i + 1) % r.size()])
	return absf(a) * 0.5

func test_todos_los_tipos_tienen_valores_y_filas() -> void:
	for t in PathFx.ORDER:
		assert_bool(PathFx.KINDS.has(t)).is_true()
		assert_bool(PathFx.SPECS.has(t)).is_true()
		for row in PathFx.SPECS[t]:
			assert_bool(PathFx.KINDS[t].has(row[0])).override_failure_message("%s: %s sin valor" % [t, row[0]]).is_true()

func test_lista_activa_ignora_apariencia_y_apagados() -> void:
	var list := [{"type": "Drop Shadow", "enabled": true}, _fx("Offset Path"), _fx("Twist", {"enabled": false})]
	assert_int(PathFx.active(list).size()).is_equal(1)
	assert_bool(PathFx.has_any(list)).is_true()
	assert_bool(PathFx.has_any([{"type": "Blur"}])).is_false()

func test_desplazar_crece_y_encoge() -> void:
	var base := [_sq()]
	var out := PathFx.apply(base, true, [_fx("Offset Path", {"distance": 10.0, "join": 0})])
	assert_int(out.size()).is_equal(1)
	assert_float(_area(out[0])).is_equal_approx(120.0 * 120.0, 2.0)
	var inn := PathFx.apply(base, true, [_fx("Offset Path", {"distance": -10.0, "join": 0})])
	assert_float(_area(inn[0])).is_equal_approx(80.0 * 80.0, 2.0)
	# el original no cambia
	assert_that(base[0]).is_equal(_sq())

func test_desplazar_un_trazado_abierto_da_una_figura() -> void:
	var line := PackedVector2Array([Vector2(0, 0), Vector2(100, 0)])
	var out := PathFx.apply([line], false, [_fx("Offset Path", {"distance": 5.0})])
	assert_int(out.size()).is_equal(1)
	assert_bool((out[0] as PackedVector2Array).size() >= 4).is_true()

func test_redondear_esquinas_anade_puntos() -> void:
	var out := PathFx.apply([_sq()], true, [_fx("Round Corners", {"radius": 20.0})])
	assert_bool((out[0] as PackedVector2Array).size() > 4).is_true()
	assert_bool(_area(out[0]) < 100.0 * 100.0).is_true()

func test_espejo_duplica_al_otro_lado() -> void:
	var out := PathFx.apply([_sq()], true, [_fx("Mirror", {"axis": 0, "gap": 10.0, "keep": true})])
	assert_int(out.size()).is_equal(2)
	var b := PathFx._bounds([out[1]])
	assert_float(b.position.x).is_equal_approx(110.0, 0.01)
	var both := PathFx.apply([_sq()], true, [_fx("Mirror", {"axis": 2})])
	assert_int(both.size()).is_equal(4)

func test_repeticion_radial_y_cuadricula() -> void:
	var rr := PathFx.apply([_sq(20)], true, [_fx("Radial Repeat", {"copies": 8, "radius": 50.0})])
	assert_int(rr.size()).is_equal(8)
	var gr := PathFx.apply([_sq(20)], true, [_fx("Grid Repeat", {"cols": 3, "rows": 4, "gap_x": 5.0, "gap_y": 5.0})])
	assert_int(gr.size()).is_equal(12)
	var b := PathFx._bounds(gr)
	assert_float(b.size.x).is_equal_approx(3 * 20 + 2 * 5, 0.01)
	assert_float(b.size.y).is_equal_approx(4 * 20 + 3 * 5, 0.01)

func test_transformar_hace_copias_acumuladas() -> void:
	var out := PathFx.apply([_sq(10)], true, [_fx("Transform", {"copies": 3, "move_x": 20.0, "move_y": 0.0, "rotate": 0.0, "scale": 100.0})])
	assert_int(out.size()).is_equal(4)
	assert_float(PathFx._bounds([out[3]]).position.x).is_equal_approx(60.0, 0.01)

func test_aspereza_es_estable_con_la_misma_semilla() -> void:
	var a := PathFx.apply([_sq()], true, [_fx("Roughen", {"size": 5.0, "seed": 3})])
	var b := PathFx.apply([_sq()], true, [_fx("Roughen", {"size": 5.0, "seed": 3})])
	var c := PathFx.apply([_sq()], true, [_fx("Roughen", {"size": 5.0, "seed": 4})])
	assert_that(a[0]).is_equal(b[0])
	assert_that(a[0]).is_not_equal(c[0])
	assert_bool((a[0] as PackedVector2Array).size() > 4).is_true()

func test_zigzag_fruncir_torcer_arco_onda_deforman() -> void:
	for t in ["Zig Zag", "Pucker Bloat", "Twist", "Arc", "Wave"]:
		var out := PathFx.apply([_sq()], true, [_fx(t)])
		assert_int(out.size()).override_failure_message(t).is_equal(1)
		assert_that(out[0]).override_failure_message(t + " no cambia la forma").is_not_equal(_sq())

func test_el_orden_importa() -> void:
	var a := PathFx.apply([_sq(20)], true, [_fx("Offset Path", {"distance": 5.0, "join": 0}), _fx("Grid Repeat", {"cols": 2, "rows": 1, "gap_x": 0.0})])
	var b := PathFx.apply([_sq(20)], true, [_fx("Grid Repeat", {"cols": 2, "rows": 1, "gap_x": 0.0}), _fx("Offset Path", {"distance": 5.0, "join": 0})])
	assert_int(a.size()).is_equal(2)
	# desplazar después de repetir une las dos copias pegadas en una
	assert_int(b.size()).is_equal(1)

func test_figura_real_caja_clic_y_cache() -> void:
	var r := VectorRectangle.new()
	r.size = Vector2(100, 50)
	auto_free(r)
	r.effects = [_fx("Grid Repeat", {"cols": 3, "rows": 1, "gap_x": 10.0})]
	assert_bool(r.has_shape_fx()).is_true()
	var b := PathFx.local_bounds(r)
	assert_float(b.size.x).is_equal_approx(320.0, 0.5)
	assert_bool(PathFx.hit(r, Vector2(260, 0), 1.0)).is_true()   # tercera copia
	assert_bool(PathFx.hit(r, Vector2(55, 0), 1.0)).is_false()    # hueco entre copias
	var g1 := PathFx.effective_geometry(r)
	var g2 := PathFx.effective_geometry(r)
	assert_bool(is_same(g1, g2)).is_true()   # caché

func _api_scene() -> VectopenAPI:
	var s: Node2D = load("res://scenes/canvas/canvas.tscn").instantiate()
	add_child(s)
	get_tree().current_scene = s
	auto_free(s)
	await get_tree().process_frame
	HistoryManager.clear()
	return PluginManager.api

func test_expandir_y_deshacer() -> void:
	var api: VectopenAPI = await _api_scene()
	var r = api.add_rect(Vector2(200, 200), Vector2(100, 60), 0.0, "Base")
	assert_bool(api.add_path_effect(r, "Grid Repeat", {"cols": 3, "rows": 1, "gap_x": 10.0})).is_true()
	api.add_effect(r, "Drop Shadow")
	var parent: Node = r.get_parent()
	var g: Node2D = api.expand_shape_fx(r)
	assert_object(g).is_not_null()
	assert_int(g.get_child_count()).is_equal(3)
	assert_bool(g.get_parent() == parent and r.get_parent() == null).is_true()
	assert_bool(PathFx.has_any(g.get_child(0).effects)).is_false()
	assert_int((g.get_child(0).effects as Array).size()).is_equal(1)
	# misma caja que antes de expandir
	api.undo()
	assert_bool(r.get_parent() == parent and g.get_parent() == null).is_true()
	api.redo()
	assert_bool(g.get_parent() == parent).is_true()
	assert_int(g.get_child_count()).is_equal(3)
