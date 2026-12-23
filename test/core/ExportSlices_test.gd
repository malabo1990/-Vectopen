extends GdUnitTestSuite

## SECTORES DE EXPORTACIÓN: no salen al exportar la página, se guardan en el
## documento y se exportan a PNG (1×, 2×), SVG y PDF con su tamaño.

const Slices = preload("res://script_gdscript/system/export_slices.gd")
const VE = preload("res://script_gdscript/system/vector_export.gd")

var api: VectopenAPI
var dir := ""

func before_test() -> void:
	var s: Node2D = load("res://scenes/canvas/canvas.tscn").instantiate()
	add_child(s)
	get_tree().current_scene = s
	auto_free(s)
	await get_tree().process_frame
	api = PluginManager.api
	HistoryManager.clear()
	dir = ProjectSettings.globalize_path("user://__slices_test")

func after_test() -> void:
	if DirAccess.dir_exists_absolute(dir):
		for f in DirAccess.get_files_at(dir):
			DirAccess.remove_absolute(dir.path_join(f))
		DirAccess.remove_absolute(dir)

func test_sector_no_se_exporta_con_la_pagina() -> void:
	var r = api.add_rect(Vector2(100, 100), Vector2(80, 60), 0.0, "Fig")
	var n0: int = (VE.collect(api.artboard())["items"] as Array).size()
	var sl = api.add_slice(Rect2(50, 50, 120, 100), "Icono")
	assert_bool(Slices.is_slice(sl)).is_true()
	assert_int((VE.collect(api.artboard())["items"] as Array).size()).is_equal(n0)
	assert_int(sl.visibility_layer).is_equal(2)

func test_exportar_png_svg_pdf() -> void:
	var r = api.add_rect(Vector2(100, 100), Vector2(80, 60), 0.0, "Fig")
	r.fill_color = Color.RED
	api.add_slice(Rect2(50, 50, 120, 100), "Icono")
	api.add_slice(Rect2(300, 300, 40, 40), "Vacío")
	var paths: Array = await api.export_slices(dir, ["png", "svg", "pdf"], [1.0, 2.0])
	assert_int(paths.size()).is_equal(2 * 4)
	var img := Image.load_from_file(dir.path_join("Icono.png"))
	assert_int(img.get_width()).is_equal(120)
	var img2 := Image.load_from_file(dir.path_join("Icono@2x.png"))
	assert_int(img2.get_width()).is_equal(240)
	# el centro del sector cae dentro del rectángulo rojo
	var c := img.get_pixel(60, 50)
	assert_bool(c.r > 0.8 and c.g < 0.3).is_true()
	assert_str(FileAccess.get_file_as_string(dir.path_join("Icono.svg"))).contains("<svg")
	assert_str(FileAccess.get_file_as_bytes(dir.path_join("Icono.pdf")).get_string_from_ascii().substr(0, 5)).is_equal("%PDF-")

func test_se_guarda_en_el_documento() -> void:
	var sl = api.add_slice(Rect2(10, 10, 50, 50), "S")
	var CS = load("res://scripts/canvas/canvas_serializer.gd")
	var data: Array = CS.serialize_elements(api.artboard())
	var found := data.filter(func(d): return bool(d.get("export_slice", false)))
	assert_int(found.size()).is_equal(1)
