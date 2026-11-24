## Carga TODOS los scripts del proyecto (tras los autoloads) para que Godot
## mande al depurador los avisos de cada uno. Lo usa run_debugger_check.sh.
extends SceneTree
func _gd(dir: String, out: Array) -> void:
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"): out.append(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		if d.begins_with(".") or d in ["addons", "test", "dist", "audit", "build"]: continue
		_gd(dir.path_join(d), out)
func _init() -> void:
	_go.call_deferred()
func _go() -> void:
	await process_frame
	await process_frame
	var files: Array = []
	_gd("res://", files)
	for f in files: load(f)
	print("CARGADOS ", files.size())
	await create_timer(3.0).timeout
	quit()
