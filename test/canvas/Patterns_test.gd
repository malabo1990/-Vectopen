extends GdUnitTestSuite

## PATRONES (patterns.gd): recurso de relleno no destructivo.

const P = preload("res://script_gdscript/shapes/patterns.gd")
const CS = preload("res://scripts/canvas/canvas_serializer.gd")
const CANVAS := "res://scenes/canvas/canvas.tscn"

func _scene() -> Node2D:
	var s: Node2D = load(CANVAS).instantiate()
	add_child(s)
	auto_free(s)
	return s

func test_toda_la_biblioteca_tiene_textura() -> void:
	for id in P.library_ids():
		var tex := P.texture(id, 1.0)
		assert_object(tex).override_failure_message("sin textura: " + id).is_not_null()
		assert_bool(tex.get_width() >= 32).is_true()

func test_svg_de_los_procedurales_es_valido() -> void:
	for id in P.library_ids():
		var def := P.get_def(id)
		if P.is_raster(def):
			continue
		var img := Image.new()
		assert_int(img.load_svg_from_string(P.tile_svg(def), 1.0)).override_failure_message(id).is_equal(OK)

func test_resolucion_segun_zoom() -> void:
	var a := P.texture("lib:dots", 1.0)
	var b := P.texture("lib:dots", 20.0)
	assert_bool(b.get_width() > a.get_width()).is_true()

func test_poner_quitar_y_no_destructivo() -> void:
	var r := VectorRectangle.new()
	r.size = Vector2(100, 60)
	r.fill_color = Color(0.2, 0.4, 0.8)
	add_child(r)
	auto_free(r)
	P.apply(r, "lib:stripes", {"scale": 2.0, "rot": 45.0})
	assert_bool(P.has_fill(r)).is_true()
	assert_float(float(P.fill_of(r)["scale"])).is_equal(2.0)
	assert_int(r.texture_repeat).is_equal(CanvasItem.TEXTURE_REPEAT_ENABLED)
	P.clear(r)
	assert_bool(P.has_fill(r)).is_false()
	assert_bool(r.fill_color.is_equal_approx(Color(0.2, 0.4, 0.8))).is_true()

func test_recurso_del_documento_guardar_y_abrir() -> void:
	var s := _scene()
	await get_tree().process_frame
	var c: Node = s.get_node("ArtboardsContainer")
	var id := P.put({"kind": "procedural", "proc": "dots", "name": "Mis puntos", "fg": "#ff0000", "bg": "#ffffff", "size": 16.0, "thick": 0.5})
	assert_str(id).is_not_empty()
	var ab: Node = c.get_child(0)
	var r := VectorRectangle.new()
	r.size = Vector2(80, 80)
	ab.add_child(r)
	P.apply(r, id, {"scale": 1.5})
	var data := CS.serialize_container(c)
	assert_bool(data.has("patterns")).is_true()
	var path := "user://__patterns_test.vtc"
	assert_bool(CS.write_vtc(path, c)).is_true()
	P.remove(id)
	CS.rebuild_from_vtc(c, path)
	await get_tree().process_frame
	assert_str(String(P.get_def(id).get("name", ""))).is_equal("Mis puntos")
	var found := false
	for ab2 in c.get_children():
		if ab2 is ArtboardEditor:
			ab2.wake_now()
			for n in ab2.get_children():
				if n is VectorRectangle and P.has_fill(n):
					found = String(P.fill_of(n)["id"]) == id and is_equal_approx(float(P.fill_of(n)["scale"]), 1.5)
	assert_bool(found).is_true()
	CS.close_reader_cache()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func test_exportar_svg_con_pattern() -> void:
	var s := _scene()
	await get_tree().process_frame
	var ab: Node2D = s.get_node("ArtboardsContainer").get_child(0)
	var r := VectorRectangle.new()
	r.size = Vector2(80, 80)
	r.position = Vector2(100, 100)
	ab.add_child(r)
	P.apply(r, "lib:checker", {})
	var VE = load("res://script_gdscript/system/vector_export.gd")
	var svg: String = VE.to_svg(VE.collect(ab, true))
	assert_bool(svg.contains("<pattern")).is_true()
	assert_bool(svg.contains('fill="url(#pt')).is_true()
	var img := Image.new()
	assert_int(img.load_svg_from_string(svg, 0.5)).is_equal(OK)

func test_patron_de_serie_no_va_en_lote() -> void:
	var d := {"kind": "rect", "name": "R", "pos": [0, 0], "rot": 0.0, "scale": [1, 1], "visible": true,
		"size": [10, 10], "corner": 0.0, "fill": [1, 1, 1, 1], "stroke": [0, 0, 0, 1], "stroke_w": 1.0,
		"fill_pattern": {"id": "lib:dots", "scale": 1.0, "rot": 0.0, "off": [0, 0], "opacity": 1.0}}
	assert_bool(load("res://script_gdscript/canvas/bulk_geom.gd").eligible(d)).is_false()
