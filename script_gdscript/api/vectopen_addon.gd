# =============================================================================
# RUTA: res://script_gdscript/api/vectopen_addon.gd
# Base de los COMPLEMENTOS (como los add-ons de Blender). Un complemento es
# una carpeta con:
#     addon.cfg   [addon] name, version, author, description, category,
#                 api ("1.0"), main ("main.gd")
#     main.gd     extends VectopenAddon
#
#   func _enable() -> void:       # al activarlo
#       add_operator("Repetir", _repetir, "Copia la selección en cuadrícula")
#       add_panel(mi_control)     # opcional: ajustes en su ficha
#   func _disable() -> void:      # al desactivarlo (lo registrado se quita solo)
#
# Se instala desde la pestaña Script → Complementos (.zip, carpeta o .gd).
# =============================================================================
class_name VectopenAddon
extends Node

var api: VectopenAPI = null
## Id (nombre de la carpeta) y datos de addon.cfg.
var addon_id: String = ""
var info: Dictionary = {}

var _op_ids: Array[String] = []
var _panels: Array[Control] = []
var _panels_3d: Array[Control] = []
var _creators_3d: Array = []

## Al cerrar la app: los paneles que nunca se llegaron a mostrar están fuera
## del árbol y nadie más los libera (fuga «leaked at exit» con el ejemplo
## Repetir: un GridContainer con 6 SpinBox).
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for c in _panels + _panels_3d:
			if is_instance_valid(c) and c.get_parent() == null:
				c.free()
		_panels.clear()
		_panels_3d.clear()

## Para sobrescribir.
func _enable() -> void:
	pass

## Para sobrescribir.
func _disable() -> void:
	pass

## Registra una acción: aparece como botón en la ficha del complemento.
## `fn` corre como UN paso de deshacer.
func add_operator(label: String, fn: Callable, tooltip: String = "", id: String = "") -> String:
	var op_id := "%s.%s" % [addon_id, id if id != "" else label.to_snake_case()]
	api.register_operator(op_id, label, fn, tooltip, addon_id)
	_op_ids.append(op_id)
	return op_id

## Añade un control (ajustes, botones propios…) a la ficha del complemento.
func add_panel(control: Control) -> void:
	_panels.append(control)

func get_panels() -> Array[Control]:
	return _panels

## Añade un control al panel 3D (con un modelo elegido). Si tiene el método
## `sync_model(model) -> bool`, se llama al cambiar la selección; false lo oculta.
func add_3d_panel(control: Control) -> void:
	_panels_3d.append(control)
	add_to_group(&"vectopen_3d_addons")
	_refresh_3d()

## Añade un botón a «Crear» del panel 3D.
func add_3d_creator(label: String, tooltip: String, icon: String, fn: Callable) -> void:
	_creators_3d.append([label, tooltip, icon, fn])
	add_to_group(&"vectopen_3d_addons")
	_refresh_3d()

func get_3d_panels() -> Array[Control]:
	return _panels_3d

func get_3d_creators() -> Array:
	return _creators_3d

func _refresh_3d() -> void:
	if is_inside_tree():
		get_tree().call_group_flags(SceneTree.GROUP_CALL_DEFERRED, &"vectopen_panel_3d", &"addons_changed")

## Ajustes persistentes del complemento (user://vectopen_addons.cfg).
func get_setting(key: String, default: Variant = null) -> Variant:
	var cfg := ConfigFile.new()
	cfg.load(VectopenAddon.SETTINGS_PATH)
	return cfg.get_value("settings:" + addon_id, key, default)

func set_setting(key: String, value: Variant) -> void:
	var cfg := ConfigFile.new()
	cfg.load(VectopenAddon.SETTINGS_PATH)
	cfg.set_value("settings:" + addon_id, key, value)
	cfg.save(VectopenAddon.SETTINGS_PATH)

const SETTINGS_PATH := "user://vectopen_addons.cfg"

## Llamado por PluginManager.
func _vp_enable(p_api: VectopenAPI) -> void:
	api = p_api
	_enable()

func _vp_disable() -> void:
	_disable()
	for id in _op_ids:
		if api:
			api.unregister_operator(id)
	_op_ids.clear()
	for c in _panels + _panels_3d:
		if is_instance_valid(c):
			if c.get_parent():
				c.get_parent().remove_child(c)
			c.queue_free()
	_panels.clear()
	_panels_3d.clear()
	_creators_3d.clear()
	_refresh_3d()
