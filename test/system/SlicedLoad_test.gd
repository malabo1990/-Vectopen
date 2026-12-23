extends GdUnitTestSuite
## Compilar scripts en dos hilos a la vez bloquea Godot para siempre: los
## scripts y escenas se cargan con sliced_load.gd, nunca en otro hilo.

const SL := preload("res://script_gdscript/system/sliced_load.gd")
## Usos permitidos: solo archivos sin scripts (fuentes).
const ALLOWED := ["res://script_gdscript/ui/shelves/recent_previews.gd", "res://script_gdscript/system/sliced_load.gd"]

func _scan(dir: String, out: Array) -> void:
	for d in DirAccess.get_directories_at(dir):
		_scan(dir.path_join(d), out)
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd") and "load_threaded_request" in FileAccess.get_file_as_string(dir.path_join(f)):
			out.append(dir.path_join(f))

func test_nadie_compila_scripts_en_otro_hilo() -> void:
	var found: Array = []
	for d in ["res://autoloads", "res://scripts", "res://script_gdscript", "res://scenes"]:
		_scan(d, found)
	assert_array(found.filter(func(p: String) -> bool: return not p in ALLOWED)).is_empty()

func test_carga_a_trozos_devuelve_el_recurso() -> void:
	var r: Resource = await SL.fetch(get_tree(), "res://script_gdscript/system/ps_import.gd")
	assert_object(r).is_not_null()
	assert_bool((r as Script).can_instantiate()).is_true()
