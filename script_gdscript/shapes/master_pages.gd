# =============================================================================
# RUTA: res://script_gdscript/shapes/master_pages.gd
# PÁGINAS MAESTRAS (informe de propuestas §5, como InDesign): una página se
# marca «maestra» (cabecera, pie, número de página, fondo, logo…) y las
# páginas que la usan la muestran DEBAJO de su contenido. En esas páginas no
# se puede tocar (es una capa interna «_MasterLayer»): se edita en la maestra
# y todas se actualizan solas. Los campos {pág} / {total} de la maestra dan el
# número de CADA página.
#   · metas de página: "is_master" (bool) y "master" (nombre de la maestra);
#   · la capa no se guarda (se rehace) pero sí sale al exportar.
# =============================================================================
extends RefCounted

const IS_META := "is_master"
const USE_META := "master"
const LAYER := "_MasterLayer"

static var recorder: Callable = Callable()

static func _tree() -> SceneTree:
	return Engine.get_main_loop() as SceneTree

static func pages(tree: SceneTree) -> Array:
	return tree.get_nodes_in_group("artboards") if tree else []

static func is_master(page: Node) -> bool:
	return is_instance_valid(page) and bool(page.get_meta(IS_META, false))

static func masters(tree: SceneTree) -> Array:
	return pages(tree).filter(func(p) -> bool: return is_master(p))

static func master_of(page: Node) -> Node:
	var nm := String(page.get_meta(USE_META, ""))
	if nm == "" or is_master(page):
		return null
	for m in masters(page.get_tree()):
		if String(m.name) == nm:
			return m
	return null

static func _sig(master: Node) -> int:
	var CS = load("res://scripts/canvas/canvas_serializer.gd")
	return hash(var_to_str([CS.serialize_elements(master), master.get("artboard_size")]))

## Pone / rehace / quita la capa de la maestra en `page` (sin historial).
static func refresh_page(page: Node, master: Node = null) -> void:
	if not is_instance_valid(page):
		return
	if master == null:
		master = master_of(page)
	var layer: Node2D = page.get_node_or_null(LAYER)
	if master == null:
		if layer:
			page.remove_child(layer)
			layer.queue_free()
		return
	var sig := _sig(master)
	if layer and int(layer.get_meta("sig", 0)) == sig and String(layer.get_meta("from", "")) == String(master.name):
		return
	if layer == null:
		layer = Node2D.new()
		layer.name = LAYER
		page.add_child(layer)
	page.move_child(layer, 0)
	for c in layer.get_children():
		layer.remove_child(c)
		c.queue_free()
	var CS = load("res://scripts/canvas/canvas_serializer.gd")
	CS.instantiate_elements(layer, CS.serialize_elements(master))
	layer.set_meta("sig", sig)
	layer.set_meta("from", String(master.name))
	# números de página de ESTA página
	load("res://script_gdscript/text/page_fields.gd").refresh_under(layer)

## Todas las páginas del documento.
static func refresh_all(tree: SceneTree) -> void:
	for p in pages(tree):
		if not (p.get_parent() is SubViewport):
			refresh_page(p)

static var _scheduled := false

## UNA pasada por fotograma (ver nested_masks.on_history_step).
static func on_history_step(tree: SceneTree) -> void:
	if tree == null or _scheduled:
		return
	_scheduled = true
	(func() -> void:
		_scheduled = false
		refresh_all(tree)).call_deferred()

## Copia de exportación (raster): la maestra debajo del contenido de `copy`.
static func attach_to_copy(page: Node, copy: Node) -> void:
	var m := master_of(page)
	if m == null:
		return
	var CS = load("res://scripts/canvas/canvas_serializer.gd")
	var layer := Node2D.new()
	layer.name = LAYER
	copy.add_child(layer)
	copy.move_child(layer, 1 if copy.get_child_count() > 1 and copy.get_child(0) is ColorRect else 0)
	CS.instantiate_elements(layer, CS.serialize_elements(m))

# ── cambios con deshacer ─────────────────────────────────────────────────────
static func set_is_master(page: Node, on: bool) -> void:
	var before := is_master(page)
	_commit("Página · maestra", func() -> void:
		if on: page.set_meta(IS_META, true)
		elif page.has_meta(IS_META): page.remove_meta(IS_META)
		refresh_all(page.get_tree()), func() -> void:
		if before: page.set_meta(IS_META, true)
		elif page.has_meta(IS_META): page.remove_meta(IS_META)
		refresh_all(page.get_tree()))

static func set_master(pages_list: Array, master_name: String) -> void:
	var befores: Array = pages_list.map(func(p) -> String: return String(p.get_meta(USE_META, "")))
	var apply_names := func(names: Array) -> void:
		for i in pages_list.size():
			var p: Node = pages_list[i]
			if not is_instance_valid(p):
				continue
			if String(names[i]) == "":
				if p.has_meta(USE_META): p.remove_meta(USE_META)
			else:
				p.set_meta(USE_META, String(names[i]))
			refresh_page(p)
	var after: Array = []
	for p in pages_list:
		after.append(master_name)
	_commit("Página · usar maestra", func() -> void: apply_names.call(after),
		func() -> void: apply_names.call(befores))

## Maestras distintas para PARES (izquierda) e IMPARES (derecha), como los
## libros: la página 1 es impar (a la derecha). "" = ninguna.
static func set_master_parity(pages_list: Array, even_master: String, odd_master: String) -> void:
	var befores: Array = pages_list.map(func(p) -> String: return String(p.get_meta(USE_META, "")))
	var after: Array = []
	for i in pages_list.size():
		after.append(odd_master if i % 2 == 0 else even_master)   # i = 0 → página 1 (impar)
	var apply_names := func(names: Array) -> void:
		for i in pages_list.size():
			var p: Node = pages_list[i]
			if not is_instance_valid(p):
				continue
			if String(names[i]) == "":
				if p.has_meta(USE_META): p.remove_meta(USE_META)
			else:
				p.set_meta(USE_META, String(names[i]))
			refresh_page(p)
	_commit("Página · maestras pares / impares", func() -> void: apply_names.call(after),
		func() -> void: apply_names.call(befores))

## PLIEGOS ENFRENTADOS: coloca las páginas como un libro abierto: la 1 sola a
## la derecha y después parejas (2-3, 4-5…) juntas, una fila por pliego. Las
## maestras van aparte, debajo. Con deshacer.
const SPREAD_GAP := 80.0

static func arrange_spreads(tree: SceneTree) -> void:
	# orden del DOCUMENTO (el del grupo puede ser otro)
	var list: Array = load("res://script_gdscript/text/page_fields.gd").pages(tree)
	if list.is_empty():
		return
	var w: float = float((list[0] as Node).artboard_size.x)
	var befores: Array = list.map(func(p) -> Vector2: return (p as Node2D).position)
	var afters: Array = []
	var y := 0.0
	var row_h := 0.0
	var origin: Vector2 = (list[0] as Node2D).position
	for i in list.size():
		var sz: Vector2 = (list[i] as Node).artboard_size
		var slot := 0   # 0 = izquierda, 1 = derecha
		var row := 0
		if i == 0:
			slot = 1
			row = 0
		else:
			@warning_ignore("integer_division")
			row = (i + 1) / 2
			slot = 1 if i % 2 == 0 else 0
		afters.append(Vector2(origin.x + slot * w, origin.y + row * 0.0))
		row_h = maxf(row_h, sz.y)
	# filas a la altura de la página más alta + separación
	for i in afters.size():
		var row := 0 if i == 0 else int(floor((i + 1) / 2.0))
		afters[i] = Vector2(afters[i].x, origin.y + row * (row_h + SPREAD_GAP))
	var masters_list: Array = masters(tree)
	var m_before: Array = masters_list.map(func(p) -> Vector2: return (p as Node2D).position)
	var m_after: Array = []
	var last_row := int(floor(list.size() / 2.0)) + 1
	for k in masters_list.size():
		m_after.append(Vector2(origin.x + k * (w + SPREAD_GAP), origin.y + last_row * (row_h + SPREAD_GAP)))
	var put := func(nodes: Array, pos: Array) -> void:
		for i in nodes.size():
			if is_instance_valid(nodes[i]):
				(nodes[i] as Node2D).position = pos[i]
	_commit("Páginas · pliegos enfrentados", func() -> void:
		put.call(list, afters)
		put.call(masters_list, m_after), func() -> void:
		put.call(list, befores)
		put.call(masters_list, m_before))

static func _commit(action: String, do_fn: Callable, undo_fn: Callable) -> void:
	if recorder.is_valid():
		recorder.call(action, do_fn, undo_fn)
		do_fn.call()
		return
	var hm: Node = _tree().root.get_node_or_null("HistoryManager") if _tree() else null
	if hm:
		hm.register_action(action)
		hm.add_do(do_fn)
		hm.add_undo(undo_fn)
		hm.commit()
	do_fn.call()
