extends GdUnitTestSuite

## TODOS los scripts del proyecto compilan (un error de análisis en un panel
## que se carga tarde no lo ve el control del depurador: el panel Capas se
## quedaba sin estilo porque la pestaña Recursos no compilaba).

const SKIP := ["res://addons/", "res://test/", "res://.godot/", "res://build/", "res://dist/", "res://scratch/", "res://integrations/"]

func _scripts(dir: String, out: Array) -> void:
	for s in SKIP:
		if dir.begins_with(s):
			return
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		if not d.begins_with("."):
			_scripts(dir.path_join(d), out)

func test_todos_los_scripts_compilan() -> void:
	var all: Array = []
	_scripts("res://", all)
	assert_int(all.size()).is_greater(300)
	var bad: Array = []
	for p in all:
		var s = ResourceLoader.load(p, "", ResourceLoader.CACHE_MODE_REUSE)
		if s == null or (s is GDScript and not (s as GDScript).can_instantiate() and not (s as GDScript).is_abstract()):
			bad.append(p)
	assert_array(bad).override_failure_message("no compilan: %s" % [bad]).is_empty()
