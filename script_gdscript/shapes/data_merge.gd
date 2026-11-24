# =============================================================================
# RUTA: res://script_gdscript/shapes/data_merge.gd
# COMBINACIÓN DE DATOS (catálogos, informe §5, como el «Data Merge» de
# InDesign): una PLANTILLA (grupo o texto) con marcadores {campo} y una tabla
# CSV → una ficha por fila. Aquí: leer el CSV y sustituir los marcadores. La
# colocación (rejilla en páginas nuevas, un paso de deshacer) la hace la API
# (`data_merge`). Los {pág} / {total} de los números de página no se tocan.
# =============================================================================
extends RefCounted

## CSV → filas como diccionarios (primera fila = nombres de campo). Separador
## automático (coma, punto y coma o tabulador); comillas "…" con "" dentro.
static func parse_csv(text: String) -> Array:
	var lines := text.replace("\r\n", "\n").replace("\r", "\n")
	var first := lines.get_slice("\n", 0)
	var sep := ","
	if first.count(";") > first.count(","):
		sep = ";"
	if first.count("\t") > maxi(first.count(","), first.count(";")):
		sep = "\t"
	var rows: Array = []
	var row: Array = []
	var cell := ""
	var quoted := false
	var i := 0
	while i < lines.length():
		var ch := lines[i]
		if quoted:
			if ch == "\"":
				if i + 1 < lines.length() and lines[i + 1] == "\"":
					cell += "\""
					i += 1
				else:
					quoted = false
			else:
				cell += ch
		elif ch == "\"":
			quoted = true
		elif ch == sep:
			row.append(cell)
			cell = ""
		elif ch == "\n":
			row.append(cell)
			cell = ""
			if not (row.size() == 1 and String(row[0]).strip_edges() == ""):
				rows.append(row)
			row = []
		else:
			cell += ch
		i += 1
	if cell != "" or not row.is_empty():
		row.append(cell)
		rows.append(row)
	if rows.is_empty():
		return []
	var head: Array = rows[0].map(func(h) -> String: return String(h).strip_edges())
	var out: Array = []
	for r in rows.slice(1):
		var d := {}
		for c in head.size():
			d[head[c]] = String(r[c]).strip_edges() if c < r.size() else ""
		out.append(d)
	return out

## Sustituye {campo} por su valor (sin tocar {pág}, {total} ni campos que no
## existan en la fila).
static func fill(t: String, row: Dictionary) -> String:
	if not t.contains("{"):
		return t
	var out := t
	for k in row:
		out = out.replace("{%s}" % k, String(row[k]))
	return out

## Campos que usa la plantilla (para avisar de los que faltan en el CSV).
static func fields_in(t: String) -> PackedStringArray:
	var out := PackedStringArray()
	var re := RegEx.new()
	re.compile("\\{([^{}]+)\\}")
	for m in re.search_all(t):
		var f := m.get_string(1)
		if not (f in ["pág", "pag", "#", "total"]) and not out.has(f):
			out.append(f)
	return out

# ── imágenes ─────────────────────────────────────────────────────────────────
## Campo de IMAGEN de un objeto de la plantilla: su nombre es «{campo}» (una
## imagen o una figura que hace de marco) o tiene la meta "merge_field".
static func image_field(n: Node) -> String:
	if n.has_meta("merge_field"):
		return String(n.get_meta("merge_field"))
	var nm := String(n.name).strip_edges()
	if nm.begins_with("{") and nm.ends_with("}") and nm.length() > 2:
		return nm.substr(1, nm.length() - 2).strip_edges()
	return ""

## Ruta de la foto (relativa a la carpeta del CSV si no es absoluta).
static func resolve_path(value: String, base_dir: String) -> String:
	var v := value.strip_edges()
	if v == "" or v.is_absolute_path() or base_dir == "":
		return v
	return base_dir.path_join(v)

static func load_image(path: String) -> Image:
	if path == "" or not FileAccess.file_exists(path):
		return null
	var img := Image.new()
	if img.load(path) != OK:
		img = load("res://script_gdscript/system/native_io.gd").load_image(path)
	return img

## Pone la foto en el marcador `n` (dentro de `box`, coordenadas del padre):
## una imagen cambia de textura; una figura se sustituye por la imagen. La
## foto CABE entera en el marco, centrada. Devuelve el nodo con la imagen.
static func place_image(n: Node2D, img: Image, box: Rect2) -> Node2D:
	if img == null or img.is_empty():
		return n
	var tex := ImageTexture.create_from_image(img)
	var sp: Sprite2D = n as Sprite2D
	if sp == null:
		sp = Sprite2D.new()
		sp.name = String(n.name).trim_prefix("{").trim_suffix("}")
		var par := n.get_parent()
		par.add_child(sp)
		par.move_child(sp, n.get_index())
		par.remove_child(n)
		n.queue_free()
	sp.texture = tex
	sp.centered = true
	var k: float = minf(box.size.x / maxf(tex.get_width(), 1), box.size.y / maxf(tex.get_height(), 1))
	sp.rotation = 0.0
	sp.scale = Vector2(k, k)
	sp.position = box.get_center()
	return sp
