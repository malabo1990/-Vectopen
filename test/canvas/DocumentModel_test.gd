extends GdUnitTestSuite

## MODELO DEL DOCUMENTO (VTP Preview / núcleo común): decodificar un .vtc da
## datos puros SIN crear nodos; las páginas se leen perezosas; instanciar el
## modelo (CanvasSerializer.build) da el mismo documento que antes.

const CANVAS := "res://scenes/canvas/canvas.tscn"
const CS = preload("res://scripts/canvas/canvas_serializer.gd")
const DocumentModel = preload("res://scripts/canvas/document_model.gd")

var _paths: Array[String] = []

func _scene() -> Node2D:
	var s: Node2D = load(CANVAS).instantiate()
	add_child(s)
	auto_free(s)
	return s

func _path(name: String) -> String:
	var p := "user://__docmodel_%s.vtc" % name
	_paths.append(p)
	return p

func after_test() -> void:
	CS.close_reader_cache()
	for p in _paths:
		for f in [p, p + ".tmp"]:
			var g := ProjectSettings.globalize_path(f)
			if FileAccess.file_exists(g):
				DirAccess.remove_absolute(g)
	_paths.clear()

## Libro de `pages` páginas × `per` figuras (la última con un grupo).
func _book(container: Node2D, pages: int, per: int) -> void:
	CS.rebuild_container(container, {"v": 1, "loose": [], "artboards": []})
	for p in pages:
		var ab := ArtboardEditor.new()
		ab.name = "Pag%d" % p
		ab.artboard_size = Vector2(400 + p, 500)
		container.add_child(ab)
		ab.position = Vector2(p * 700, 0)
		for i in per:
			var c := VectorCircle.new()
			c.name = "P%d_C%d" % [p, i]
			c.size = Vector2(15, 15)
			ab.add_child(c)
			c.position = Vector2(20 + i * 3, 30)

func test_decodificar_no_crea_nodos_y_lee_perezoso() -> void:
	var s := _scene()
	var cont: Node2D = s.get_node("ArtboardsContainer")
	_book(cont, 3, 4)
	var p := _path("lazy")
	assert_bool(CS.write_vtc(p, cont)).is_true()
	var nodes0: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var dm := DocumentModel.decode_vtc(p) as DocumentModel
	assert_object(dm).is_not_null()
	assert_int(int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))).is_equal(nodes0)
	assert_int(dm.page_count()).is_equal(3)
	assert_str(dm.page_name(1)).is_equal("Pag1")
	assert_that(dm.page_rect(2)).is_equal(Rect2(Vector2(1400, 0), Vector2(402, 500)))
	# nada leído hasta pedirlo
	for i in 3:
		assert_bool(dm.is_page_loaded(i)).is_false()
	assert_int(dm.element_count(1)).is_equal(4)
	assert_bool(dm.is_page_loaded(1)).is_true()
	assert_bool(dm.is_page_loaded(0)).is_false()
	assert_str(String(dm.page_elements(1)[0].get("name", ""))).is_equal("P1_C0")
	# sigue sin nodos
	assert_int(int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))).is_equal(nodes0)

func test_archivo_no_valido_da_null() -> void:
	var p := _path("bad")
	var f := FileAccess.open(p, FileAccess.WRITE)
	f.store_string("esto no es un vtc")
	f.close()
	assert_object(DocumentModel.decode_vtc(p)).is_null()

func test_ida_y_vuelta_igual_que_antes() -> void:
	var s := _scene()
	var cont: Node2D = s.get_node("ArtboardsContainer")
	_book(cont, 2, 5)
	var before: Dictionary = CS.serialize_container(cont)
	var p := _path("rt")
	assert_bool(CS.write_vtc(p, cont)).is_true()
	var dm := DocumentModel.decode_vtc(p) as DocumentModel
	# el modelo completo = lo que guarda el editor
	var data: Dictionary = dm.to_data()
	assert_int((data["artboards"] as Array).size()).is_equal(2)
	assert_str(JSON.stringify((data["artboards"] as Array)[1]["elements"])).is_equal(JSON.stringify((before["artboards"] as Array)[1]["elements"]))
	# instanciar todo y volver a serializar: igual
	CS.build(cont, dm, CS.BUILD_ALL)
	var after: Dictionary = CS.serialize_container(cont)
	assert_str(JSON.stringify(after["artboards"])).is_equal(JSON.stringify(before["artboards"]))

func test_desde_datos_en_memoria() -> void:
	var dm: DocumentModel = DocumentModel.from_data({"v": 3, "loose": [], "extra": 7, "artboards": [
		{"name": "A", "pos": [10, 20], "size": [100, 200], "elements": [{"type": "circle"}, {"type": "group", "children": [{"type": "circle"}]}]}]})
	assert_int(dm.version).is_equal(3)
	assert_int(int(dm.header.get("extra", 0))).is_equal(7)
	assert_bool(dm.is_page_loaded(0)).is_true()
	assert_int(dm.element_count(0)).is_equal(2)
	assert_int(dm.element_count(0, true)).is_equal(3)
	assert_that(dm.bounds()).is_equal(Rect2(10, 20, 100, 200))

func test_una_sola_pagina_para_miniaturas() -> void:
	var s := _scene()
	var cont: Node2D = s.get_node("ArtboardsContainer")
	_book(cont, 3, 4)
	var p := _path("one")
	assert_bool(CS.write_vtc(p, cont)).is_true()
	var dm := DocumentModel.decode_vtc(p) as DocumentModel
	var holder := Node2D.new()
	add_child(holder)
	auto_free(holder)
	var ab := CS.build_page(holder, dm, 2, CS.BUILD_ALL)
	assert_int(holder.get_child_count()).is_equal(1)
	assert_bool(ab.is_dormant).is_false()
	assert_int(ab.get_children().filter(func(c): return c is VectorCircle).size()).is_equal(4)
