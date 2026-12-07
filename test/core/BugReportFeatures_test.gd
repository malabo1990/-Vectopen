extends GdUnitTestSuite

## Lista de fallos de TODAS las funciones para el informe de error: qué
## función (por el archivo), avisos de error, cierres inesperados, resumen.

const BR = preload("res://script_gdscript/system/bug_report.gd")

func before_test() -> void:
	BR.clear_feature_errors()
	BR.errors.clear()

func after_test() -> void:
	BR.clear_feature_errors()
	BR.errors.clear()
	BR.session_end()

func test_funcion_segun_el_archivo() -> void:
	assert_str(BR.feature_from_where("res://script_gdscript/tools/PenTool.gd:42 (_input)")).is_equal("Herramienta Pen")
	assert_str(BR.feature_from_where("res://script_gdscript/tools/move/text_path_handles.gd:10 (f)")).is_equal("Herramienta Mover")
	assert_str(BR.feature_from_where("res://autoloads/ProjectManager.gd:300 (save_project)")).is_equal("Guardar / abrir proyecto")
	assert_str(BR.feature_from_where("res://script_gdscript/system/ImportExportManager.gd:12 (x)")).is_equal("Importar / exportar")
	assert_str(BR.feature_from_where("res://script_gdscript/ui/panels/panel_layers.gd:1 (x)")).is_equal("Panel layers")
	assert_str(BR.feature_from_where("res://script_gdscript/shapes/vector_light.gd:1 (x)")).is_equal("Luces")
	assert_str(BR.feature_from_where("core/object/object.cpp:1643 (_disconnect)")).is_equal("Motor (Godot)")
	# la función sale de la traza si el error es del motor
	assert_str(BR.feature_from_where("core/x.cpp:1\n[0] f (res://script_gdscript/text/text_core.gd:5)")).is_equal("Texto")

func test_capture_apunta_la_funcion_y_el_resumen() -> void:
	BR.capture("fallo A", "res://script_gdscript/tools/PenTool.gd:1 (f)", "")
	BR.capture("fallo B", "res://script_gdscript/tools/PenTool.gd:2 (g)", "")
	BR.capture_feature("Exportar PDF", "aviso al usuario", "sin espacio", {}, false)
	assert_str(BR.recent_errors(1)[0]["feature"]).is_equal("Herramienta Pen")
	var s := BR.feature_summary()
	assert_int(int(s["Herramienta Pen"])).is_equal(2)
	assert_int(int(s["Exportar PDF"])).is_equal(1)
	assert_int(BR.recent_errors().size()).is_equal(2)   # also_capture=false: sin duplicar
	var r := BR.build("bug", "x")
	assert_str(r).contains("**Fallos por función:**")
	assert_str(r).contains("[Herramienta Pen] fallo A")

func test_cierre_inesperado_se_detecta() -> void:
	BR.session_end()
	assert_bool(BR.session_begin().is_empty()).is_true()   # arranque limpio
	BR.session_tool = "pen"
	BR.capture("algo raro", "res://script_gdscript/text/text_core.gd:9 (f)", "")
	BR._session_write()
	# simulamos un cierre de golpe: la marca sigue ahí y la app «vuelve a abrir»
	BR._session_on = false
	var prev := BR.session_begin()
	assert_bool(prev.is_empty()).is_false()
	var e: Dictionary = BR.recent_feature_errors(1)[0]
	assert_str(e["feature"]).is_equal("Cierre inesperado")
	assert_str(e["ctx"]["herramienta"]).is_equal("pen")
	assert_str(e["ctx"]["últimos_errores"]).contains("Texto: algo raro")
	# salida limpia: sin marca
	BR.session_end()
	assert_bool(FileAccess.file_exists(BR.SESSION_FILE)).is_false()

func test_aviso_de_error_al_usuario_entra_en_la_lista() -> void:
	var un = get_tree().root.get_node_or_null("UserNotices")
	if un == null:
		un = auto_free(load("res://autoloads/UserNotices.gd").new())
	un._on_export_error("pdf", "disco lleno")
	var e: Dictionary = BR.recent_feature_errors(1)[0]
	assert_str(e["feature"]).is_equal("Exportar PDF")
	assert_str(e["error"]).contains("disco lleno")
	un.show_notice("info", "todo bien")
	assert_int(BR.recent_feature_errors().size()).is_equal(1)   # los avisos normales no
