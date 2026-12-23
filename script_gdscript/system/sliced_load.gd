# =============================================================================
# VECTOPEN — CARGA EN TROZOS (sin hilos)
# RUTA: res://script_gdscript/system/sliced_load.gd
#
# Godot puede quedarse BLOQUEADO PARA SIEMPRE si dos hilos compilan scripts a
# la vez (2026-12-22: hilo principal + dos cargas con load_threaded_request,
# cada uno esperando el cerrojo de otro). Regla: NUNCA usar
# load_threaded_request con escenas o scripts. Aquí se cargan en el hilo
# principal, dependencia a dependencia, cediendo el fotograma entre trozos.
# =============================================================================
extends RefCounted

## Trabajo por fotograma antes de ceder (ms). Un solo script grande puede
## pasarse: no se puede partir.
const SLICE_MS := 8

## Carga `path` y lo que necesita, repartido entre fotogramas.
static func fetch(tree: SceneTree, path: String) -> Resource:
	var keep: Array = []   # que lo ya cargado no se descargue a mitad
	var t0 := Time.get_ticks_msec()
	for dep: String in _plan(path):
		if ResourceLoader.has_cached(dep):
			continue
		keep.append(load(dep))
		if Time.get_ticks_msec() - t0 >= SLICE_MS:
			await tree.process_frame
			t0 = Time.get_ticks_msec()
	return load(path)

## Dependencias de `path`, de las más profundas a la más cercana.
static func _plan(path: String) -> Array:
	var out: Array = []
	_visit(path, {}, out)
	out.pop_back()   # el propio path
	return out

static func _visit(path: String, seen: Dictionary, out: Array) -> void:
	if seen.has(path) or not ResourceLoader.exists(path):
		return
	seen[path] = true
	if ResourceLoader.has_cached(path):
		return
	for d: String in ResourceLoader.get_dependencies(path):
		# «uid://…::Tipo::res://ruta» o solo la ruta
		var parts := d.split("::")
		var dep := parts[parts.size() - 1] if parts[parts.size() - 1].begins_with("res://") else parts[0]
		_visit(dep, seen, out)
	out.append(path)
