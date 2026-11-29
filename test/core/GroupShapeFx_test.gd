extends GdUnitTestSuite

## EFECTOS DE FORMA EN GRUPOS (path_fx.gd · group_chain / apply_chain): un
## grupo los aplica a todo su contenido, en su espacio y con la caja del grupo
## ENTERO; los grupos anidados se encadenan; la caja de referencia también
## pasa por cada efecto (Cuadrícula → Arco dobla la cuadrícula entera).

const PathFx = preload("res://script_gdscript/shapes/path_fx.gd")

func _fx(t: String, extra := {}) -> Dictionary:
	var d := PathFx.defaults(t)
	d["type"] = t
	d["enabled"] = true
	d.merge(extra, true)
	return d

func _group(fx: Array = []) -> Node2D:
	var g: Node2D = auto_free(Node2D.new())
	g.set_meta("shape_type", "group")
	if not fx.is_empty():
		g.set_meta("effects", fx)
	add_child(g)
	return g

func _rect(parent: Node, pos: Vector2, size: Vector2) -> VectorRectangle:
	var r := VectorRectangle.new()
	r.set_doc_extent(DVec2.from_v2(size))
	parent.add_child(r)
	r.position = pos
	return r

func test_sin_efectos_en_el_grupo_no_hay_cadena() -> void:
	var g := _group()
	var r := _rect(g, Vector2.ZERO, Vector2(100, 50))
	assert_bool(PathFx.group_chain(r).is_empty()).is_true()
	assert_bool(r.has_shape_fx()).is_false()

func test_el_hijo_hereda_los_efectos_del_grupo() -> void:
	var g := _group([_fx("Grid Repeat", {"cols": 2, "rows": 1, "gap_x": 0.0})])
	var a := _rect(g, Vector2(0, 0), Vector2(100, 50))
	var b := _rect(g, Vector2(200, 0), Vector2(100, 50))
	assert_bool(a.has_shape_fx()).is_true()
	# caja del grupo: de -50 a 250 → 300 de ancho; cada hijo se repite a +300
	assert_float(PathFx.group_ref(g).size.x).is_equal_approx(300.0, 0.5)
	var rings: Array = PathFx.effective_geometry(a)
	assert_int(rings.size()).is_equal(2)
	assert_float(PathFx._bounds(rings).size.x).is_equal_approx(400.0, 0.5)
	assert_int(PathFx.effective_geometry(b).size()).is_equal(2)

func test_arco_de_grupo_usa_la_caja_del_grupo() -> void:
	var g := _group([_fx("Arc", {"bend": 50.0})])
	var left := _rect(g, Vector2(-200, 0), Vector2(100, 40))
	var mid := _rect(g, Vector2(0, 0), Vector2(100, 40))
	_rect(g, Vector2(200, 0), Vector2(100, 40))
	# el del centro sube más que el de la izquierda (un solo arco para todo)
	var y_left := PathFx._bounds(PathFx.effective_geometry(left)).position.y
	var y_mid := PathFx._bounds(PathFx.effective_geometry(mid)).position.y
	assert_float(y_mid).is_less(y_left - 5.0)

func test_grupos_anidados_se_encadenan() -> void:
	var outer := _group([_fx("Grid Repeat", {"cols": 2, "rows": 1, "gap_x": 0.0})])
	var inner := Node2D.new()
	inner.set_meta("shape_type", "group")
	inner.set_meta("effects", [_fx("Mirror", {"axis": 1, "gap": 0.0})])
	outer.add_child(inner)
	var r := _rect(inner, Vector2.ZERO, Vector2(100, 50))
	assert_int(PathFx.group_chain(r).size()).is_equal(2)
	# espejo (×2) y luego cuadrícula (×2) = 4 piezas
	assert_int(PathFx.effective_geometry(r).size()).is_equal(4)

func test_la_caja_de_referencia_pasa_por_cada_efecto() -> void:
	var box := Rect2(0, 0, 100, 50)
	var ring := PackedVector2Array([Vector2(0, 0), Vector2(100, 0), Vector2(100, 50), Vector2(0, 50)])
	var grid := _fx("Grid Repeat", {"cols": 3, "rows": 1, "gap_x": 0.0})
	var arc := _fx("Arc", {"bend": 50.0})
	var out := PathFx.apply_ref([ring], true, [grid, arc], box)
	# la copia del centro (x 100..200) es la que más sube: el arco abarca las 3
	var b0 := PathFx._bounds([out[0]])
	var b1 := PathFx._bounds([out[1]])
	assert_float(b1.position.y).is_less(b0.position.y)

func test_apagar_el_efecto_del_grupo() -> void:
	var fx := _fx("Radial Repeat", {"copies": 4})
	var g := _group([fx])
	var r := _rect(g, Vector2.ZERO, Vector2(60, 60))
	assert_int(PathFx.effective_geometry(r).size()).is_equal(4)
	fx["enabled"] = false
	g.set_meta("effects", [fx])
	assert_bool(r.has_shape_fx()).is_false()
	assert_int(PathFx.effective_geometry(r).size()).is_equal(1)
