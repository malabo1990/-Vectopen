# =============================================================================
# RUTA: res://script_gdscript/system/launch_prefetch.gd
# ABRIR MIENTRAS ARRANCA: si Vectopen se abre con un SVG (doble clic,
# `vectopen dibujo.svg`), la librería nativa empieza a leerlo y a preparar sus
# lotes en un hilo propio desde el PRIMER autoload, mientras Godot compila el
# resto de la interfaz (~3 s). Al terminar el arranque, el importador recoge el
# trabajo ya hecho (ImportExportManager._import_svg_bulk).
# Sin dependencias a propósito: se compila y ejecuta al instante.
# =============================================================================
extends RefCounted

const META := &"vectopen_prefetch"

## Lanza en segundo plano la lectura de los SVG de los argumentos.
static func start() -> void:
	if OS.get_environment("VECTOPEN_BULK") == "0" or OS.get_environment("VECTOPEN_IO") == "gdscript":
		return
	if not ClassDB.class_exists("VectopenIO"):
		return
	var io: Object = ClassDB.instantiate("VectopenIO")
	if io == null or not io.has_method("import_svg_bulk_start"):
		return
	var jobs := {}
	for a in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		var p := String(a)
		if p.begins_with("file://"):
			p = p.trim_prefix("file://").uri_decode()
		if p.begins_with("-") or p.get_extension().to_lower() != "svg" or not FileAccess.file_exists(p):
			continue
		var g := ProjectSettings.globalize_path(p)
		# 512 figuras por bloque y ≥256 seguidas (bulk_geom.gd); detalle de un
		# zoom normal (los bloques visibles se afinan solos al acercarse)
		jobs[g] = io.import_svg_bulk_start(g, 0.7, 256, 512)
	if not jobs.is_empty():
		Engine.set_meta(META, {"io": io, "jobs": jobs})

## Trabajo en marcha para `path` (ruta del sistema) o -1. Se usa una vez.
static func take_job(path: String) -> Array:
	if not Engine.has_meta(META):
		return []
	var m: Dictionary = Engine.get_meta(META)
	var g := ProjectSettings.globalize_path(path)
	if not (m["jobs"] as Dictionary).has(g):
		return []
	var id: int = m["jobs"][g]
	(m["jobs"] as Dictionary).erase(g)
	return [m["io"], id]
