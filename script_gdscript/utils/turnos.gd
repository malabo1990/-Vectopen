# =============================================================================
# RUTA: res://script_gdscript/utils/turnos.gd
# REPASOS POR TURNOS. Tras cada paso del historial hay que comprobar todos los
# objetos (fusiones, máscaras…). Con 500 eso paraba la app ~40 ms por cambio.
# Aquí: primero lo ELEGIDO y lo que quepa en unos milisegundos, en el mismo
# fotograma; el resto, en los siguientes. Un documento normal termina siempre a
# la primera, como antes.
# =============================================================================
extends RefCounted

const BUDGET_US := 4000   # por tarea y fotograma

static var _jobs := {}    # tarea → {ids, at, fn}
static var _waiting := false

## `fn(nodo)` para cada uno. Si la tarea aún tenía pendientes, van antes que los
## ya repasados: cambiar algo sin parar no deja a nadie sin su turno.
static func run(task: StringName, nodes: Array, fn: Callable) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var order := {}
	var live := {}
	for n in nodes:
		live[n.get_instance_id()] = true
	for id in _selected(tree):
		if live.has(id):
			order[id] = true
	var old: Dictionary = _jobs.get(task, {})
	if not old.is_empty():
		for i in range(old["at"], old["ids"].size()):
			if live.has(old["ids"][i]):
				order[old["ids"][i]] = true
	for id in live:
		order[id] = true
	_jobs[task] = {"ids": order.keys(), "at": 0, "fn": fn}
	_step(task)
	_wait(tree)

static func pending(task: StringName) -> bool:
	return _jobs.has(task)

static func _step(task: StringName) -> void:
	var j: Dictionary = _jobs[task]
	var ids: Array = j["ids"]
	var t0 := Time.get_ticks_usec()
	while j["at"] < ids.size():
		var n = instance_from_id(ids[j["at"]])
		j["at"] += 1
		if is_instance_valid(n) and n is Node and (n as Node).is_inside_tree():
			j["fn"].call(n)
		if Time.get_ticks_usec() - t0 > BUDGET_US:
			break
	if j["at"] >= ids.size() and is_same(_jobs.get(task), j):
		_jobs.erase(task)

static func _wait(tree: SceneTree) -> void:
	if _waiting or _jobs.is_empty():
		return
	_waiting = true
	tree.process_frame.connect(func() -> void:
		_waiting = false
		for t in _jobs.keys():
			if _jobs.has(t):
				_step(t)
		_wait(tree), CONNECT_ONE_SHOT)

## Lo elegido y todo lo que lo contiene.
static func _selected(tree: SceneTree) -> Dictionary:
	var out := {}
	if tree.root == null:   # cerrando la app
		return out
	var sm := tree.root.get_node_or_null("SelectionManager")
	if sm:
		for n in sm.get_selected():
			var p: Node = n
			while p is Node2D and not ("artboard_size" in p):
				out[p.get_instance_id()] = true
				p = p.get_parent()
	return out
