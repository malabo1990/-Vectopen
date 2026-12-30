## person.bin (bake.py) → assets/models/person/person.res, para que viaje dentro
## de la aplicación exportada.
##   godot --headless --path . -s tools/person3d/to_res.gd -- person.bin
extends SceneTree

func _init() -> void:
	var r := Resource.new()
	r.set_meta("pack", FileAccess.get_file_as_bytes(OS.get_cmdline_user_args()[0]))
	print("guardado: ", ResourceSaver.save(r, "res://assets/models/person/person.res") == OK)
	quit()
