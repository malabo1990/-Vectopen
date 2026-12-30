extends Node

## Pila única de undo/redo de la app (Ctrl+Z/Y en scripts/canvas/canvas.gd).
## Desde el 19/08/2026, ProjectManager registra aquí las acciones de
## CRUD de shapes/capas/artboards en vez de tener su propia pila
## desconectada — ver docs/*/reports/VECTOPEN_TECHNICAL_REPORT.md §1.7.

signal history_changed(can_undo: bool, can_redo: bool, undo_name: String, redo_name: String)
signal undo_performed(action_name: String)
signal redo_performed(action_name: String)
## Se acaba de confirmar una acción (el cursor moderno destella en verde).
signal action_committed(action_name: String)
## Justo ANTES de deshacer/rehacer: quien tenga un cambio en vivo sin
## guardar (p. ej. un color que se guarda al parar 0,4 s) lo guarda ya, para
## que este paso lo incluya y no llegue tarde, después.
signal before_history_step

var _undo_redo: UndoRedoManager

func _ready() -> void:
	_undo_redo = UndoRedoManager.new()
	_undo_redo.max_history = ProjectManager.settings.max_undo_steps
	_undo_redo.version_changed.connect(_on_version_changed)

func register_action(action_name: String) -> void:
	_undo_redo.create_action(action_name)

func add_do(callable: Callable) -> void:
	_undo_redo.add_do_method(callable)

func add_undo(callable: Callable) -> void:
	_undo_redo.add_undo_method(callable)

func commit() -> void:
	_undo_redo.commit_action()
	action_committed.emit(_undo_redo.get_current_action_name() if _undo_redo.has_method("get_current_action_name") else "")
	_Symbols.on_history_step()
	_Blend.on_history_step()
	_Repeat.on_history_step()
	_SmartFill.on_history_step()
	_VectorLight.on_history_step(get_tree())
	_NestedMasks.on_history_step(get_tree())
	_AutoLayout.on_history_step(get_tree())
	_MasterPages.on_history_step(get_tree())
	_PageFields.on_history_step(get_tree())

## Componentes vinculados (VAL-23): tras cada paso se propagan los cambios.
const _Symbols = preload("res://script_gdscript/shapes/symbols.gd")
## Fusiones (Blend): se rehacen si cambian sus extremos.
const _Blend = preload("res://script_gdscript/shapes/blend.gd")
## Repeticiones: sus copias siguen al original y a la guía.
const _Repeat = preload("res://script_gdscript/shapes/repeat.gd")
## Relleno inteligente: cada zona sigue a las líneas que la cierran.
const _SmartFill = preload("res://script_gdscript/shapes/fill/smart_fill.gd")
## Luces 2D con sombras: los oclusores siguen a las figuras.
const _VectorLight = preload("res://script_gdscript/shapes/vector_light.gd")
## Máscaras anidadas (VAL-43): la interior se dibuja con recorte propio.
const _NestedMasks = preload("res://script_gdscript/shapes/nested_masks.gd")
## Contenedores Auto Layout (informe §4): se recolocan tras cada paso.
const _AutoLayout = preload("res://script_gdscript/shapes/auto_layout.gd")
## Páginas maestras (informe §5): sus capas siguen a la maestra.
const _MasterPages = preload("res://script_gdscript/shapes/master_pages.gd")
## Índices de páginas: se rehacen al renombrar / añadir / quitar páginas.
const _PageFields = preload("res://script_gdscript/text/page_fields.gd")

## Ver UndoRedoManager.merge_last_two.
func merge_last_two(first_name: String, new_name: String = "") -> bool:
	return _undo_redo.merge_last_two(first_name, new_name)

func undo() -> void:
	before_history_step.emit()
	if _undo_redo.can_undo():
		_undo_redo.undo()
		_Symbols.on_history_step(true)
		_Blend.on_history_step()
		_Repeat.on_history_step()
		_SmartFill.on_history_step()
		_VectorLight.on_history_step(get_tree())
		_NestedMasks.on_history_step(get_tree())
		_AutoLayout.on_history_step(get_tree())
		_MasterPages.on_history_step(get_tree())
		_PageFields.on_history_step(get_tree())
		undo_performed.emit(_undo_redo.get_undo_name())
		if DataRepository:
			DataRepository.is_project_modified = true

func redo() -> void:
	before_history_step.emit()
	if _undo_redo.can_redo():
		_undo_redo.redo()
		_Symbols.on_history_step(true)
		_Blend.on_history_step()
		_Repeat.on_history_step()
		_SmartFill.on_history_step()
		_VectorLight.on_history_step(get_tree())
		_NestedMasks.on_history_step(get_tree())
		_AutoLayout.on_history_step(get_tree())
		_MasterPages.on_history_step(get_tree())
		_PageFields.on_history_step(get_tree())
		redo_performed.emit(_undo_redo.get_redo_name())
		if DataRepository:
			DataRepository.is_project_modified = true

func can_undo() -> bool:
	return _undo_redo.can_undo()

func can_redo() -> bool:
	return _undo_redo.can_redo()

func get_undo_name() -> String:
	return _undo_redo.get_undo_name()

func get_redo_name() -> String:
	return _undo_redo.get_redo_name()

## Registra la creación de una figura YA añadida a la escena (una herramienta
## de dibujo, un panel…): deshacer la quita, rehacer la vuelve a poner en el
## mismo padre y posición. No ejecuta nada ahora.
func record_create(node: Node, action_name: String = "") -> void:
	if not is_instance_valid(node) or node.get_parent() == null:
		return
	var parent := node.get_parent()
	var idx := node.get_index()
	var owner_node := node.owner
	register_action(action_name if not action_name.is_empty() else "Crear %s" % node.name)
	add_do(func() -> void:
		if is_instance_valid(parent) and is_instance_valid(node) and node.get_parent() == null:
			parent.add_child(node)
			parent.move_child(node, mini(idx, parent.get_child_count() - 1))
			node.owner = owner_node)
	add_undo(func() -> void:
		if is_instance_valid(node) and node.get_parent() == parent:
			var sm := get_node_or_null("/root/SelectionManager")
			if sm and sm.has_method("is_selected") and sm.is_selected(node):
				sm.deselect(node)
			parent.remove_child(node))
	commit()

func clear() -> void:
	_undo_redo.clear()

func _on_version_changed(undo_available: bool, redo_available: bool) -> void:
	history_changed.emit(undo_available, redo_available, _undo_redo.get_undo_name(), _undo_redo.get_redo_name())
