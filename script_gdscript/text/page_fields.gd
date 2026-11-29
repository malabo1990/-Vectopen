# =============================================================================
# VECTOPEN — CAMPOS DE PÁGINA EN TEXTOS (VAL-01, Fase B · libro)
# RUTA: res://script_gdscript/text/page_fields.gd
#
# Como el «número de página actual» de InDesign / Affinity: en cualquier texto
#   {pág} · {pag} · {#}   → número de la página (artboard) que lo contiene
#   {total}               → número de páginas del documento
# El texto GUARDADO conserva el marcador (meta «text»); lo que se ve (la
# etiqueta) y lo que se exporta lleva el número. Al añadir, borrar o
# reordenar páginas, o al abrir un documento, los números se recalculan solos.
# =============================================================================
extends RefCounted

const TOKENS_PAGE := ["{pág}", "{pag}", "{#}"]
const TOKEN_TOTAL := "{total}"

static func has_fields(t: String) -> bool:
	if not t.contains("{"):
		return false
	for k in TOKENS_PAGE + [TOKEN_TOTAL]:
		if t.contains(k):
			return true
	return false

## Páginas del documento en su orden.
static func pages(tree: SceneTree) -> Array:
	if tree == null:
		return []
	var cv = tree.get_first_node_in_group("_vectopen_canvas")
	var cont = cv.get("artboards_container") if cv else null
	var out: Array = []
	if cont is Node:
		for c in (cont as Node).get_children():
			if c.is_in_group("artboards"):
				out.append(c)
	if out.is_empty():
		out = tree.get_nodes_in_group("artboards")
	# las páginas MAESTRAS no cuentan (como InDesign): «1 / 2» en un documento
	# de dos páginas más su maestra
	return out.filter(func(p) -> bool: return not bool(p.get_meta("is_master", false)))

## Página (artboard) que contiene a `n`.
static func page_of(n: Node) -> Node:
	var p: Node = n
	while p:
		if p.is_in_group("artboards"):
			return p
		p = p.get_parent()
	return null

## Texto con los marcadores sustituidos para el nodo `n`.
static func resolve(t: String, n: Node) -> String:
	if not has_fields(t) or n == null or not n.is_inside_tree():
		return t
	var list := pages(n.get_tree())
	var ab := page_of(n)
	if ab and bool(ab.get_meta("is_master", false)):
		return t   # en la propia maestra se ven los marcadores
	var idx := list.find(ab) + 1 if ab else 0
	var out := t
	for k in TOKENS_PAGE:
		out = out.replace(k, str(idx) if idx > 0 else "#")
	return out.replace(TOKEN_TOTAL, str(list.size()))

## Vuelve a resolver todos los textos con campos (tras cambiar las páginas).
static func refresh_all(tree: SceneTree) -> int:
	var n_done := 0
	for ab in pages(tree):
		n_done += refresh_under(ab)
	return n_done

## Resuelve los campos de los textos de `root_node` (y él mismo). Se llama
## también al DESPERTAR una página: abrir un documento recalculaba con las
## páginas aún dormidas (sin nodos) y las despertadas después se quedaban con
## «{pág} / {total}» (encargo 26).
static func refresh_under(root_node: Node) -> int:
	var n_done := 0
	if not is_instance_valid(root_node) or not root_node.is_inside_tree():
		return 0
	for t in [root_node] + root_node.find_children("*", "Node2D", true, false):
		if not t.has_meta("text"):
			continue
		var raw := String(t.get_meta("text", ""))
		if not has_fields(raw):
			continue
		var shown := resolve(raw, t)
		for nm in ["DisplayLabel", "Label"]:
			var dl = t.get_node_or_null(nm)
			if dl and "text" in dl and dl.text != shown:
				dl.text = shown
				n_done += 1
		var vrt = t.get_node_or_null("VectorRichText")
		if vrt and vrt.has_method("set_text") and String(vrt.get_text()) != shown:
			vrt.set_text(shown)
			n_done += 1
	return n_done

## Firma del orden de páginas (para saber cuándo recalcular).
static func signature(tree: SceneTree) -> String:
	var ids: Array = []
	for p in pages(tree):
		ids.append(str((p as Object).get_instance_id()))
	return ",".join(ids)

# ── índice de páginas que se actualiza solo ──────────────────────────────────
## Un texto con la meta TOC_META es un ÍNDICE: tras cada paso del historial
## (renombrar, añadir, quitar o reordenar páginas) se rehace su texto.
const TOC_META := "toc"
static var _toc_scheduled := false

static func toc_text(tree: SceneTree) -> String:
	var list := pages(tree)
	var lines := PackedStringArray()
	for i in list.size():
		lines.append("%s\t%d" % [String(list[i].name), i + 1])
	return "\n".join(lines)

## Textos-índice del documento (en el primer nivel de cada página).
static func tocs(tree: SceneTree) -> Array:
	var out: Array = []
	if tree == null:
		return out
	for ab in tree.get_nodes_in_group("artboards"):
		for c in ab.get_children():
			if c.has_meta(TOC_META):
				out.append(c)
	return out

static func refresh_tocs(tree: SceneTree) -> int:
	var n := 0
	# (al cerrar la app el árbol ya no tiene raíz: nada que refrescar)
	if tree == null or tree.root == null:
		return n
	var ic: Node = tree.root.get_node_or_null("InspectorCore")
	var txt := toc_text(tree)
	for t in tocs(tree):
		if String(t.get_meta("text", "")) != txt:
			if ic and ic.has_method("_write"):
				ic._write(t, "text", txt)
			else:
				t.set_meta("text", txt)
			n += 1
	return n

static func on_history_step(tree: SceneTree) -> void:
	if tree == null or _toc_scheduled:
		return
	_toc_scheduled = true
	(func() -> void:
		_toc_scheduled = false
		refresh_tocs(tree)).call_deferred()
