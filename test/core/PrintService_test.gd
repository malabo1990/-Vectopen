extends GdUnitTestSuite

## IMPRESIÓN (print_service.gd): impresoras de CUPS, rangos de páginas,
## hojas (ajustar, 100 %, mosaico), marcas de corte, argumentos de `lp` y un
## PDF válido. El ejecutor de órdenes se simula: no hace falta impresora.

const PS = preload("res://script_gdscript/system/print_service.gd")

var calls: Array = []

func before_test() -> void:
	calls.clear()
	PS.runner = func(cmd: String, args: PackedStringArray) -> Dictionary:
		calls.append([cmd, args])
		if cmd == "lpstat" and args.has("-e"):
			return {"code": 0, "out": "Oficina_HP\nEtiquetas\n"}
		if cmd == "lpstat" and args.has("-d"):
			return {"code": 0, "out": "destino predeterminado del sistema: Etiquetas"}
		if cmd == "lp":
			return {"code": 0, "out": "la id solicitada es Oficina_HP-12 (1 archivo(s))"}
		return {"code": 1, "out": ""}

func after_test() -> void:
	PS.runner = Callable()

func _page(size: Vector2) -> Dictionary:
	var r := PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y)])
	var VE = load("res://script_gdscript/system/vector_export.gd")
	return {"size": size, "bg": Color.WHITE, "items": [{"t": "path", "subs": VE._lines(Transform2D.IDENTITY, [r], true), "fill": Color.RED, "stroke": null, "width": 0.0, "opacity": 1.0, "cap": 0, "evenodd": false, "grad": null, "sgrad": null, "shadow": null, "join": 1, "miter": 4.0}]}

func test_impresoras_de_cups() -> void:
	if PS.platform() != "cups":
		return
	var p := PS.printers()
	assert_array(p["list"]).contains_exactly(["Oficina_HP", "Etiquetas"])
	assert_str(p["default"]).is_equal("Etiquetas")

func test_sin_impresoras() -> void:
	if PS.platform() != "cups":
		return
	PS.runner = func(_c: String, _a: PackedStringArray) -> Dictionary: return {"code": 1, "out": ""}
	var p := PS.printers()
	assert_array(p["list"]).is_empty()
	assert_str(p["error"]).is_not_empty()

func test_rango_de_paginas() -> void:
	assert_array(PS.parse_range("1-3, 5", 10)).contains_exactly([0, 1, 2, 4])
	assert_array(PS.parse_range("8-", 10)).contains_exactly([7, 8, 9])
	assert_array(PS.parse_range("0, 11, x", 10)).is_empty()
	assert_array(PS.parse_range("2,2,2", 5)).contains_exactly([1])

func test_ajustar_al_papel_centra_y_escala() -> void:
	var sh := PS.sheets_for(_page(Vector2(2000, 1000)), {"paper": "A4", "scale": "fit"})
	assert_int(sh.size()).is_equal(1)
	# horizontal automática: A4 apaisado
	assert_float((sh[0]["size"] as Vector2).x).is_greater((sh[0]["size"] as Vector2).y)
	var ops: Array = sh[0]["items"][0]["subs"][0]["ops"]
	var r := Rect2(ops[0][1], Vector2.ZERO)
	for o in ops:
		r = r.expand(o[1])
	assert_float(r.size.x).is_equal_approx(1122.5, 1.0)
	assert_bool(Rect2(Vector2.ZERO, sh[0]["size"]).grow(0.5).encloses(r)).is_true()

func test_tamano_del_documento_no_cambia_nada() -> void:
	var sh := PS.sheets_for(_page(Vector2(300, 200)), {"paper": "document"})
	assert_that(sh[0]["size"]).is_equal(Vector2(300, 200))

func test_mosaico_reparte_en_hojas() -> void:
	# cartel de 2000 × 3000 px en A4 vertical (793 × 1122) con solape 20
	var sh := PS.sheets_for(_page(Vector2(2000, 3000)), {"paper": "A4", "scale": "tile", "orientation": "portrait", "overlap": 20.0})
	assert_int(sh.size()).is_equal(3 * 3)
	assert_that(sh[0]["size"]).is_equal(PS.PAPERS["A4"])
	assert_that(sh[4]["tile"]).is_equal(Vector2i(1, 1))

func test_marcas_de_corte_fuera_de_la_pagina() -> void:
	var d := PS.with_marks(_page(Vector2(400, 300)), 0.0)
	assert_that(d["size"]).is_equal(Vector2(400, 300) + Vector2(PS.MARK_MARGIN, PS.MARK_MARGIN) * 2.0)
	var marks: Dictionary = (d["items"] as Array).back()
	assert_bool(bool(marks.get("marks", false))).is_true()
	assert_int((marks["subs"] as Array).size()).is_equal(8)
	var trim: Rect2 = d["trim"]
	for s in marks["subs"]:
		for o in s["ops"]:
			assert_bool(trim.grow(-1).has_point(o[1])).is_false()

func test_argumentos_de_lp() -> void:
	var a := PS.lp_args("Oficina_HP", "/tmp/x.pdf", {"copies": 3, "paper": "A4", "duplex": "long", "title": "Cartel"})
	var t := " ".join(a)
	assert_str(t).contains("-d Oficina_HP").contains("-n 3").contains("media=A4").contains("sides=two-sided-long-edge").contains("collate=true").contains("-t Cartel")
	assert_str(a[a.size() - 1]).is_equal("/tmp/x.pdf")

func test_enviar_a_cups() -> void:
	if PS.platform() != "cups":
		return
	var r := PS.send("/tmp/x.pdf", "Oficina_HP", {"copies": 2})
	assert_bool(r["ok"]).is_true()
	assert_str(String(calls.back()[0])).is_equal("lp")

func test_pdf_valido_con_varias_hojas() -> void:
	var VE = load("res://script_gdscript/system/vector_export.gd")
	var sh := PS.sheets_for(_page(Vector2(2000, 3000)), {"paper": "A4", "scale": "tile", "orientation": "portrait"})
	var bytes: PackedByteArray = VE.to_pdf_pages(sh)
	var txt := bytes.get_string_from_ascii()
	assert_str(txt.substr(0, 5)).is_equal("%PDF-")
	assert_int(txt.count("/Type /Page ")).is_equal(sh.size())
