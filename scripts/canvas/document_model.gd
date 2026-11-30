# =============================================================================
# RUTA: res://scripts/canvas/document_model.gd
# MODELO DEL DOCUMENTO: el contenido de un .vtc / .vtp como DATOS PUROS, sin
# crear ningún nodo. Es el núcleo común de editor, visor (VTP Preview) y un
# futuro runtime web:
#
#   decodificar  →  DocumentModel (páginas, figuras como diccionarios, estilos)
#   instanciar   →  CanvasSerializer.build(container, model)  (nodos de Godot)
#
# Las páginas se leen PEREZOSAS: el modelo guarda dónde está cada bloque en el
# archivo y lo descomprime solo al pedir sus figuras (page_elements). Contar
# páginas, leer tamaños o el índice no lee ningún bloque.
# =============================================================================
extends RefCounted

## (sin class_name: se usa con preload, así no depende de la caché de clases
## del editor; el serializador se carga al usarlo para evitar un ciclo)
static func _cs() -> GDScript:
	return load("res://scripts/canvas/canvas_serializer.gd")

static func _v2(a) -> Vector2:
	return Vector2(float(a[0]), float(a[1])) if a is Array and a.size() >= 2 else Vector2.ZERO

var path := ""                 # archivo de origen ("" si viene de memoria)
var version := 0               # versión del formato ("v")
var header := {}               # el resto de la cabecera (extras del editor)
var manifest := {}             # la cabecera tal cual se leyó del archivo
var text_styles: Array = []
var symbols: Dictionary = {}
var doc_colors: Array = []
var patterns: Dictionary = {}   # patrones del documento (patterns.gd)
var loose: Array = []          # figuras fuera de las páginas
## Cada página: {name, size: Vector2, pos: Vector2, page: {}, src: {off,len,rlen}
## (perezosa) o {}, elements: Array (o null hasta leerla)}.
var pages: Array = []

const _MODEL_KEYS := ["v", "loose", "artboards", "text_styles", "symbols", "doc_colors", "patterns"]

## Lee la cabecera de un .vtc (sin descomprimir las páginas). null si no es un
## documento válido; el motivo queda en CanvasSerializer.last_read_error.
static func decode_vtc(p: String):
	var m: Dictionary = _cs().read_vtc_manifest(p)
	if m.is_empty():
		return null
	var dm = load("res://scripts/canvas/document_model.gd").new()
	dm.path = p
	dm.manifest = m
	dm._read_common(m)
	for h in m.get("artboards", []):
		if not (h is Dictionary):
			continue
		dm.pages.append({
			"name": String(h.get("name", "Artboard")),
			"size": _v2(h.get("size", [794, 1123])),
			"pos": _v2(h.get("pos", [0, 0])),
			"page": h.get("page", {}) if h.get("page", {}) is Dictionary else {},
			"src": {"off": int(h.get("off", 0)), "len": int(h.get("len", 0)), "rlen": int(h.get("rlen", 0))},
			"elements": null,
		})
	return dm

## Modelo desde el diccionario completo en memoria (serialize_container, o un
## documento recibido por otra vía): todas las páginas ya leídas.
static func from_data(data: Dictionary):
	var dm = load("res://scripts/canvas/document_model.gd").new()
	dm._read_common(data)
	for a in data.get("artboards", []):
		if not (a is Dictionary):
			continue
		dm.pages.append({
			"name": String(a.get("name", "Artboard")),
			"size": _v2(a.get("size", [794, 1123])),
			"pos": _v2(a.get("pos", [0, 0])),
			"page": a.get("page", {}) if a.get("page", {}) is Dictionary else {},
			"src": {},
			"elements": a.get("elements", []) if a.get("elements", []) is Array else [],
		})
	return dm

func _read_common(m: Dictionary) -> void:
	version = int(m.get("v", 0))
	text_styles = m.get("text_styles", []) if m.get("text_styles", []) is Array else []
	symbols = m.get("symbols", {}) if m.get("symbols", {}) is Dictionary else {}
	doc_colors = m.get("doc_colors", []) if m.get("doc_colors", []) is Array else []
	patterns = m.get("patterns", {}) if m.get("patterns", {}) is Dictionary else {}
	loose = m.get("loose", []) if m.get("loose", []) is Array else []
	for k in m:
		if not (String(k) in _MODEL_KEYS):
			header[k] = m[k]

# ── consultas (no crean nodos) ───────────────────────────────────────────────
func page_count() -> int:
	return pages.size()

func page_name(i: int) -> String:
	return String(pages[i]["name"]) if _ok(i) else ""

## Rectángulo de la página en el mundo.
func page_rect(i: int) -> Rect2:
	return Rect2(pages[i]["pos"], pages[i]["size"]) if _ok(i) else Rect2()

## ¿Sus figuras ya están en memoria? (false = aún en el archivo)
func is_page_loaded(i: int) -> bool:
	return _ok(i) and pages[i]["elements"] is Array

## Figuras (diccionarios) de la página; lee y descomprime su bloque la
## primera vez. [] si está dañada (CanvasSerializer.last_read_error).
func page_elements(i: int) -> Array:
	if not _ok(i):
		return []
	var pg: Dictionary = pages[i]
	if not (pg["elements"] is Array):
		var src: Dictionary = pg["src"]
		pg["elements"] = _cs().read_vtc_chunk(path, src) if path != "" and not src.is_empty() else []
	return pg["elements"]

## Elementos de la página: de primer nivel o contando los de dentro de grupos.
func element_count(i: int, deep := false) -> int:
	var els := page_elements(i)
	return _count(els) if deep else els.size()

static func _count(els: Array) -> int:
	var n := 0
	for e in els:
		n += 1
		if e is Dictionary and e.get("children") is Array:
			n += _count(e["children"])
	return n

## Caja que contiene todas las páginas.
func bounds() -> Rect2:
	var r := Rect2()
	for i in pages.size():
		r = page_rect(i) if i == 0 else r.merge(page_rect(i))
	return r

## Diccionario completo (lee todas las páginas): el mismo formato que
## CanvasSerializer.serialize_container / rebuild_container.
func to_data() -> Dictionary:
	var d := header.duplicate(true)
	d["v"] = version
	d["loose"] = loose
	if not text_styles.is_empty():
		d["text_styles"] = text_styles
	if not symbols.is_empty():
		d["symbols"] = symbols
	if not doc_colors.is_empty():
		d["doc_colors"] = doc_colors
	if not patterns.is_empty():
		d["patterns"] = patterns
	var abd: Array = []
	for i in pages.size():
		var pg: Dictionary = pages[i]
		var a := {"name": pg["name"], "pos": [pg["pos"].x, pg["pos"].y],
			"size": [pg["size"].x, pg["size"].y], "elements": page_elements(i)}
		if not (pg["page"] as Dictionary).is_empty():
			a["page"] = pg["page"]
		abd.append(a)
	d["artboards"] = abd
	return d

func _ok(i: int) -> bool:
	return i >= 0 and i < pages.size()
