# ==========================================
# RUTA: res://scripts/canvas/canvas_serializer.gd
# Serialización del CONTENIDO DIBUJADO del lienzo (la fuente de verdad son los
# nodos de escena, no el modelo de datos de ProjectManager — que las
# herramientas nunca poblaban, ver test SaveLoadRoundtrip).
#
# serialize_container(container) -> Dictionary   (artboards + figuras sueltas)
# rebuild_container(container, data)             (borra y reconstruye)
#
# Cubre: VectorCircle/Rectangle/Polygon/Path, Line2D (pincel), Polygon2D,
# los contenedores de texto (meta shape_type = text_title / text_paragraph),
# grupos anidados, imágenes (res:// o PNG embebido en base64), y el estado
# visual de CanvasItem: material/shader, clip_children (clipping/máscara),
# light_mask, modulate/self_modulate, z_index y metas de efectos CPU.
#
# No usa `class_name` a propósito: se referencia con preload() desde
# ProjectManager y los tests, para no depender del cache de clases global.
# ==========================================
extends RefCounted
## Lista, letra capital y tabuladores de un texto: clave → valor de ejemplo (fija el tipo al abrir)
const LIST_KEYS := {"list_type": "", "list_start": 1, "list_indent": 0.0, "list_base": 0, "list_cont": false,
	"drop_cap": 0, "drop_cap_chars": 1, "drop_cap_gap": 0.0, "tab_stops": ""}

const _Patterns = preload("res://script_gdscript/shapes/patterns.gd")
const _BulkGeom = preload("res://script_gdscript/canvas/bulk_geom.gd")
const StrokeProfile = preload("res://script_gdscript/shapes/stroke_profile.gd")
const TextCore = preload("res://script_gdscript/text/text_core.gd")
const TextStyles = preload("res://script_gdscript/text/text_styles.gd")
const Symbols = preload("res://script_gdscript/shapes/symbols.gd")
const GlobalColors = preload("res://script_gdscript/shapes/global_colors.gd")
const _PageFields = preload("res://script_gdscript/text/page_fields.gd")
const _BlendModes = preload("res://script_gdscript/shapes/blend_modes.gd")
const _Blend = preload("res://script_gdscript/shapes/blend.gd")
const _Repeat = preload("res://script_gdscript/shapes/repeat.gd")
const _SmartFill = preload("res://script_gdscript/shapes/fill/smart_fill.gd")
const _Art = preload("res://script_gdscript/shapes/art_object.gd")
const BrushRenderS = preload("res://script_gdscript/shapes/brush_stroke_render.gd")
const _VectorLight = preload("res://script_gdscript/shapes/vector_light.gd")
const _AutoLayout = preload("res://script_gdscript/shapes/auto_layout.gd")

## Modo SEGURO (VTP Preview: un .vtp es contenido no confiable): no se
## compila código de shader del archivo ni se cargan rutas fuera de res://
## (texturas, modelos, shaders). Lo activa el visor mientras carga.
static var safe_mode := false

static func _safe_path(p: String) -> bool:
	return not safe_mode or p.begins_with("res://")


const VectorStarScript := preload("res://script_gdscript/shapes/VectorStar.gd")
const VectorModel3DScript := preload("res://script_gdscript/shapes/VectorModel3D.gd")
const VectorBooleanScript := preload("res://script_gdscript/shapes/VectorBoolean.gd")


const V := 2  # v2: + material/shader/clip/máscara/metas de efecto (lee v1)

# ─────────────────────────────── .vtc = contenedor plano direccionable (VTC2)
## Un ZIP resultó inservible a escala: ZIPReader.read_file(nombre) escanea el
## directorio central de forma lineal → releer N páginas al guardar es O(N²)
## (medido: 3,7 s con 1000 páginas) y no hay API para evitarlo.
##
## Formato VTC2:
##   "VTC2"                 4 bytes
##   uint32  manifest_len   (little-endian)
##   manifest_len bytes     manifest JSON (gzip) — cabeceras, SIN figuras
##   [región de datos]      chunks por artboard (cada uno JSON gzip), concatenados
##
## manifest.artboards[i] = {name, pos, size, off, len, rlen}
##   off  = offset del chunk DENTRO de la región de datos
##   len  = bytes comprimidos, rlen = bytes sin comprimir
## Leer una página = 1 seek + 1 get_buffer + 1 decompress → O(1).
## Guardar = copiar byte a byte (ya comprimidos) los chunks de páginas intactas.
const _MAGIC := "VTC2"
const _COMP := FileAccess.COMPRESSION_GZIP
## Límites de lectura (un .vtc es contenido NO confiable, VTP Preview §8):
## un manifest o una página no pueden descomprimirse a más de esto (una
## «bomba» de compresión no agota la memoria) y sus bloques deben caber en
## el archivo.
const MAX_MANIFEST_BYTES := 256 * 1024 * 1024
const MAX_CHUNK_BYTES := 1024 * 1024 * 1024
## El último aviso de lectura (para la interfaz: versión nueva, dañado…).
static var last_read_error := ""

## FileAccess de lectura cacheado por documento (evita reabrir el .vtc en cada
## despertar de página).
static var _rd_file: FileAccess = null
static var _rd_path: String = ""
static var _rd_data_start: int = 0

static func _reader_for(path: String) -> FileAccess:
	if _rd_file != null and _rd_file.is_open() and _rd_path == path:
		return _rd_file
	close_reader_cache()
	if path.is_empty() or not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	if f.get_buffer(4).get_string_from_ascii() != _MAGIC:
		f.close()
		return null
	_rd_data_start = 8 + f.get_32()   # magic(4) + len(4) + manifest
	_rd_file = f
	_rd_path = path
	return f

## Cierra el handle de lectura cacheado. Llamar al cambiar de documento
## (load/new/close) y ANTES de reescribir el .vtc (no truncar con un handle
## de lectura abierto en Windows).
static func close_reader_cache() -> void:
	if _rd_file != null and _rd_file.is_open():
		_rd_file.close()
	_rd_file = null
	_rd_path = ""
	_rd_data_start = 0

## Lee y descomprime el chunk de un artboard (dado su header del manifest). O(1).
static func read_vtc_chunk_raw(path: String, off: int, clen: int, rlen: int) -> PackedByteArray:
	var f := _reader_for(path)
	if f == null or clen <= 0:
		return PackedByteArray()
	# el bloque debe caer DENTRO del archivo y no descomprimirse a algo enorme
	if off < 0 or _rd_data_start + off + clen > f.get_length() or rlen > MAX_CHUNK_BYTES:
		last_read_error = "corrupt"
		return PackedByteArray()
	f.seek(_rd_data_start + off)
	var comp := f.get_buffer(clen)
	if comp.size() != clen:
		return PackedByteArray()
	return comp if rlen <= 0 else comp.decompress(rlen, _COMP)

## Bytes COMPRIMIDOS crudos de un chunk (para copiarlo tal cual al guardar).
static func read_vtc_chunk_compressed(path: String, off: int, clen: int) -> PackedByteArray:
	var f := _reader_for(path)
	if f == null or clen <= 0:
		return PackedByteArray()
	f.seek(_rd_data_start + off)
	var comp := f.get_buffer(clen)
	return comp if comp.size() == clen else PackedByteArray()

# ─────────────────────────────────────────────────────────── serializar
const _PATH_STROKE_KEYS := ["stroke_style", "stroke_cap_start", "stroke_cap_end",
	"stroke_pointer_start", "stroke_pointer_end", "stroke_pointer_scale",
	"stroke_dash_len", "stroke_dash_gap", "stroke_profile", "stroke_join", "stroke_miter_limit",
	"stroke_dash_offset", "stroke_dash_pattern", "stroke_behind_fill", "fill_rule"]
const _PATH_STROKE_DEFAULTS := {"stroke_style": 0, "stroke_cap_start": 0, "stroke_cap_end": 0,
	"stroke_pointer_start": 0, "stroke_pointer_end": 0, "stroke_pointer_scale": 1.0,
	"stroke_dash_len": 12.0, "stroke_dash_gap": 8.0, "stroke_join": 0, "stroke_miter_limit": 4.0,
	"stroke_dash_offset": 0.0, "stroke_dash_pattern": [], "stroke_behind_fill": false, "fill_rule": 0}
## Trazo de las figuras (rectángulo, elipse, estrella, polígono, booleana):
## antes no se guardaban estilo, alineación ni guiones y se perdían al reabrir.
const _SHAPE_STROKE_DEFAULTS := {"stroke_style": 0, "stroke_align": 0,
	"stroke_dash_len": 12.0, "stroke_dash_gap": 8.0, "stroke_join": 0, "stroke_miter_limit": 4.0,
	"stroke_dash_offset": 0.0, "stroke_dash_pattern": [], "stroke_behind_fill": false}

## Valor guardable (el patrón de guiones va como lista).
static func _stroke_val(v: Variant) -> Variant:
	return Array(v) if v is PackedFloat32Array else v

static func _stroke_load(k: String, v: Variant) -> Variant:
	return PackedFloat32Array(v) if k == "stroke_dash_pattern" and v is Array else v

static func serialize_container(container: Node) -> Dictionary:
	var out := {"v": V, "artboards": [], "loose": []}
	if not is_instance_valid(container):
		return out
	var _ts := TextStyles.to_data(container)   # estilos de texto con nombre (VAL-24)
	if not _ts.is_empty():
		out["text_styles"] = _ts
	var _sy := Symbols.to_data(container)      # componentes vinculados (VAL-23)
	if not _sy.is_empty():
		out["symbols"] = _sy
	var _gc := GlobalColors.to_data(container) # colores globales (encargo 25)
	if not _gc.is_empty():
		out["doc_colors"] = _gc
	var _pt := _Patterns.to_data(container)    # patrones del documento
	if not _pt.is_empty():
		out["patterns"] = _pt
	for child in container.get_children():
		if child is ArtboardEditor:
			out["artboards"].append(_serialize_artboard(child))
		elif child is Node2D:
			var e := _serialize_element(child)
			if not e.is_empty():
				out["loose"].append(e)
	return out


static func _serialize_artboard(ab: ArtboardEditor) -> Dictionary:
	var elements: Array
	if ab.is_dormant:
		elements = ab.dormant_content()               # datos puros (dormido)
	elif ab.has_pending_wake():
		elements = serialize_elements(ab)              # instanciadas + en cola
		elements.append_array(ab.pending_wake_data())
	else:
		elements = serialize_elements(ab)
	return {
		"name": String(ab.name),
		"pos": [ab.position.x, ab.position.y],
		"size": [ab.artboard_size.x, ab.artboard_size.y],
		"elements": elements,
	}.merged(_page_props(ab))


## PÚBLICO: serializa todas las figuras dibujables hijas de `node` (ignora
## título/auxiliares). Usado por _serialize_artboard y por ArtboardEditor.sleep().
## VAL-06 / VAL-07: color de la página y retícula (antes no se guardaban:
## al reabrir la página volvía a blanco y sin márgenes).
static func _page_props(ab: Node) -> Dictionary:
	var p := {}
	if "fill_color" in ab and not (ab.fill_color as Color).is_equal_approx(Color.WHITE):
		p["fill"] = _col(ab.fill_color)
	for k in ["layout_margin", "layout_columns", "layout_gutter", "bleed"]:
		if k in ab:
			var v = ab.get(k)
			if (k == "layout_columns" and int(v) != 1) or (k != "layout_columns" and float(v) != 0.0):
				p[k] = v
	# páginas maestras (informe §5)
	if bool(ab.get_meta("is_master", false)):
		p["is_master"] = true
	if String(ab.get_meta("master", "")) != "":
		p["master"] = String(ab.get_meta("master"))
	return {"page": p} if not p.is_empty() else {}

static func _read_page_props(ab: Node, d: Dictionary) -> void:
	var p = d.get("page", {})
	if not (p is Dictionary):
		return
	if p.has("fill"):
		ab.fill_color = _to_col(p["fill"])
	for k in ["layout_margin", "layout_columns", "layout_gutter", "bleed"]:
		if p.has(k) and k in ab:
			ab.set(k, p[k])
	if bool(p.get("is_master", false)):
		ab.set_meta("is_master", true)
	if String(p.get("master", "")) != "":
		ab.set_meta("master", String(p["master"]))

static func serialize_elements(node: Node) -> Array:
	var out := []
	for child in node.get_children():
		if child.name == "ArtboardTitle" or child.name == "DisplayLabel" \
				or child.name == "TitleEdit" or child.name == "Contorno_Stroke" \
				or String(child.name).begins_with("_MasterLayer"):   # capa de la maestra: se rehace
			continue
		if child is BulkTile:   # lote: sus figuras tal cual (mismo formato)
			out.append_array((child as BulkTile).serialized())
			continue
		if child is Node2D:
			var e := _serialize_element(child)
			if not e.is_empty():
				out.append(e)
	return out


## PÚBLICO: instancia y añade a `parent` las figuras del array serializado.
static func instantiate_elements(parent: Node, elements: Array) -> void:
	# Muchas figuras sencillas seguidas → LOTES (bulk_tile.gd): un nodo y una
	# malla por cada 512, en vez de un nodo por figura.
	if _BulkGeom.enabled and elements.size() >= _BulkGeom.MIN_RUN:
		_instantiate_bulk(parent, elements)
		return
	for e_d in elements:
		var n := _element_from(e_d)
		if n:
			parent.add_child(n)
			_apply_transform(n, e_d)
			if parent.is_inside_tree() and String(e_d.get("text", "")).contains("{"):
				_PageFields.refresh_under(n)   # números de página al despertar una página


## `all_ok`: ya se comprobó que TODAS pueden ir en lote (no se repite).
static func _instantiate_bulk(parent: Node, elements: Array, all_ok := false) -> void:
	var i := 0
	var n_el := elements.size()
	while i < n_el:
		var r := (n_el - i) if all_ok else _BulkGeom.run_length(elements, i)
		if r >= _BulkGeom.MIN_RUN:
			var tiles: Array = []
			var groups: Array = []
			var j := i
			while j < i + r:
				var k := mini(j + _BulkGeom.TILE, i + r)
				var t := BulkTile.new()
				parent.add_child(t, true)
				tiles.append(t)
				groups.append(elements.slice(j, k))
				j = k
			BulkTile.setup_many(tiles, groups, BulkTile.view_lod(parent))
			i += r
			continue
		var upto := i + maxi(r, 1)
		for e_d in elements.slice(i, upto):
			var n := _element_from(e_d)
			if n:
				parent.add_child(n)
				_apply_transform(n, e_d)
				if parent.is_inside_tree() and String(e_d.get("text", "")).contains("{"):
					_PageFields.refresh_under(n)
		i = upto


static func _serialize_element(node: Node2D) -> Dictionary:
	var base := {
		"name": String(node.name),
		"pos": [node.position.x, node.position.y],
		"rot": node.rotation,
		"scale": [node.scale.x, node.scale.y],
		"visible": node.visible,
	}
	_add_visual_state(base, node)   # material/shader, clip, máscara, metas de efecto

	# Hijos ANIDADOS (Node2D). Cualquier figura/texto puede contener otras
	# figuras dentro (anidado profundo, o una máscara de recorte donde la
	# figura de arriba recorta al resto). Antes solo la rama "group" guardaba
	# hijos → el anidado se perdía al guardar/recargar.
	var _kids: Array = []
	for _ch in node.get_children():
		if _ch is BulkTile:
			_kids.append_array((_ch as BulkTile).serialized())
			continue
		# VAL-48: las capas internas (efectos de texto TextFxBack/Front…) se
		# rehacen solas; guardarlas creaba un nodo fantasma al reabrir.
		if _ch is Node2D and not _ch.has_meta("_vectopen_internal"):
			var _ce := _serialize_element(_ch)
			if not _ce.is_empty():
				_kids.append(_ce)
	if not _kids.is_empty():
		base["children"] = _kids

	# Luz 2D (informe §2): sus parámetros; la luz de Godot se rehace al abrir.
	if node.has_meta("shape_type") and String(node.get_meta("shape_type")) == "light" and node.has_method("params"):
		base["kind"] = "light"
		var lp: Dictionary = node.params()
		lp["color"] = _col(lp["color"])
		# también el color de la sombra (iba como texto «(0, 0, 0, 0.85)» y al
		# abrir daba «Invalid color name» y perdía el color)
		if lp.get("shadow_color") is Color:
			lp["shadow_color"] = _col(lp["shadow_color"])
		base["light"] = lp
		return base

	# Texto (contenedor Node2D con meta)
	if node.has_meta("shape_type") and String(node.get_meta("shape_type")).begins_with("text_"):
		base["kind"] = "text"
		base["text_kind"] = String(node.get_meta("shape_type"))
		base["text"] = String(node.get_meta("text", ""))
		if node.has_meta(TextStyles.META_LINK): base["text_style"] = String(node.get_meta(TextStyles.META_LINK))
		base["font_size"] = int(node.get_meta("font_size", 24))
		if node.has_meta("line_spacing"): base["line_spacing"] = int(node.get_meta("line_spacing"))
		if node.has_meta("letter_spacing"): base["letter_spacing"] = float(node.get_meta("letter_spacing"))
		if node.has_meta("font_family"): base["font_family"] = String(node.get_meta("font_family"))
		if node.has_meta("font_weight"): base["font_weight"] = int(node.get_meta("font_weight"))
		if node.has_meta("font_italic"): base["font_italic"] = bool(node.get_meta("font_italic"))
		if node.has_meta("text_color"): base["text_color"] = _col(node.get_meta("text_color"))
		if node.has_meta("text_outline_color"): base["text_outline_color"] = _col(node.get_meta("text_outline_color"))
		if node.has_meta("text_outline"): base["text_outline"] = int(node.get_meta("text_outline"))
		if node.has_meta("text_align"): base["text_align"] = String(node.get_meta("text_align"))
		if node.has_meta("text_valign"): base["text_valign"] = String(node.get_meta("text_valign"))
		if node.has_meta("indent_left"): base["indent_left"] = float(node.get_meta("indent_left"))
		if node.has_meta("indent_right"): base["indent_right"] = float(node.get_meta("indent_right"))
		if node.has_meta("indent_first"): base["indent_first"] = float(node.get_meta("indent_first"))
		if node.has_meta("space_before"): base["space_before"] = float(node.get_meta("space_before"))
		if node.has_meta("space_after"): base["space_after"] = float(node.get_meta("space_after"))
		for lk: String in LIST_KEYS:
			if node.has_meta(lk): base[lk] = node.get_meta(lk)
		if node.has_meta("width"): base["width"] = float(node.get_meta("width"))
		if node.has_meta("height"): base["height"] = float(node.get_meta("height"))
		if node.has_meta("stroke_width"): base["stroke_width"] = float(node.get_meta("stroke_width"))
		if node.has_meta("stroke_color"): base["stroke_color"] = _col(node.get_meta("stroke_color"))
		if node.has_meta("columns"): base["columns"] = int(node.get_meta("columns"))
		for tk in ["text_direction", "text_language", "text_orientation"]:
			if node.has_meta(tk) and String(node.get_meta(tk)) != "":
				base[tk] = String(node.get_meta(tk))
		if node.has_meta("ot_features") and not (node.get_meta("ot_features") as Dictionary).is_empty():
			base["ot_features"] = (node.get_meta("ot_features") as Dictionary).duplicate()
		if node.has_meta("column_gap"): base["column_gap"] = float(node.get_meta("column_gap"))
		for _fxk in ["letter_proportions", "letter_wave", "letter_tracking_ramp"]:
			var _lp = node.get_meta(_fxk, {})
			if _lp is Dictionary and not (_lp as Dictionary).is_empty():
				base[_fxk] = (_lp as Dictionary).duplicate(true)
		# Encadenamiento de marcos: enlaces (por nombre de nodo: las rutas
		# absolutas cambian al recargar) + historia completa (el sobrante
		# que no cabe en ningún marco solo vive aquí).
		for _k in ["next_paragraph", "prev_paragraph"]:
			if node.has_meta(_k):
				base[_k] = String(node.get_meta(_k)).get_file()
		for _k in ["frame_id", "next_paragraph_id", "prev_paragraph_id", "raw_story_text"]:
			if node.has_meta(_k): base[_k] = String(node.get_meta(_k))
		# Formato enriquecido por rango. Se guarda también con UN solo run:
		# negrita/subrayado/tamaño aplicados a TODO el texto viven solo aquí
		# (no en font_weight etc.) y se perdían al recargar.
		if node.has_meta("runs") and not (node.get_meta("runs") as Array).is_empty():
			base["runs"] = _runs_to_data(node.get_meta("runs"))
		if node.has_meta("story_runs") and not (node.get_meta("story_runs") as Array).is_empty():
			base["story_runs"] = _runs_to_data(node.get_meta("story_runs"))
		# Efectos del panel (sombra, brillo…): en un texto viven en el meta
		# "effects" y no se guardaban → se perdían al recargar.
		var _tfx = node.get_meta("effects", [])
		if _tfx is Array and not (_tfx as Array).is_empty():
			base["fx"] = _enc_deep(_tfx)
		if node.has_meta(_Patterns.META_FILL) and node.get_meta(_Patterns.META_FILL) is Dictionary:   # patrón en las letras (2026-12-21)
			base["fill_pattern"] = (node.get_meta(_Patterns.META_FILL) as Dictionary).duplicate(true)
		if node.has_meta(_Patterns.META_STROKE):
			base["stroke_pattern"] = (node.get_meta(_Patterns.META_STROKE) as Dictionary).duplicate(true)
		if node.has_meta("text_fill_grad"):   # relleno con degradado (encargo 17)
			base["text_fill_grad"] = _enc_deep(node.get_meta("text_fill_grad"))
		return base

	if node is VectorCircle:
		base["kind"] = "circle"
		base["size"] = [node.size.x, node.size.y]
		base["shape_mode"] = node.shape_mode
		base["start_angle_deg"] = node.start_angle_deg
		base["end_angle_deg"] = node.end_angle_deg
		base["inner_radius_ratio"] = node.inner_radius_ratio
		_add_style(base, node)
		return base
	if node is VectorStarScript:
		base["kind"] = "star"
		base["size"] = [node.size.x, node.size.y]
		base["points_count"] = node.points_count
		base["inner_radius_ratio"] = node.inner_radius_ratio
		base["corner_radius"] = node.corner_radius
		if "inner_corner_radius" in node:
			base["inner_corner_radius"] = node.inner_corner_radius
			base["star_angle"] = node.star_angle
		_add_style(base, node)
		return base
	if node is VectorRectangle:
		base["kind"] = "rect"
		base["size"] = [node.size.x, node.size.y]
		base["corner"] = node.corner_radius
		var rr: Vector4 = node.get_corner_radii()
		if not (rr.x == rr.y and rr.y == rr.z and rr.z == rr.w):
			base["corners"] = [rr.x, rr.y, rr.z, rr.w]   # tl, tr, br, bl
		if node.corner_styles_mixed():
			base["corner_styles"] = Array(node.corner_styles)
		elif node.corner_style != 0:
			base["corner_style"] = node.corner_style
		_add_style(base, node)
		return base
	if node is VectorPolygon:
		base["kind"] = "poly"
		base["verts"] = _pv2_to_arr(node.vertices)
		base["closed"] = node.closed
		# Parámetros (antes solo los vértices: al recargar un polígono regular
		# perdía lados / radio y el panel contaba los puntos del redondeo).
		base["regular"] = node.is_regular
		base["sides"] = node.sides
		base["radius"] = node.radius
		base["corner_radius"] = node.corner_radius
		base["poly_angle"] = node.get("poly_angle")
		base["poly_aspect"] = node.get("poly_aspect")
		if not node.base_vertices.is_empty():
			base["base_verts"] = _pv2_to_arr(node.base_vertices)
		for mk in ["shape_kind", "drop_radius", "drop_rotation", "drop_curvature"]:
			if node.has_meta(mk):
				base["m_" + mk] = node.get_meta(mk)
		_add_style(base, node)
		return base
	if node is VectorBooleanScript:
		base["kind"] = "boolean"
		base["operation"] = node.get("operation")
		_add_style(base, node)
		return base
	if node is Path2D and node.curve:

		base["kind"] = "path"
		var pts := PackedVector2Array()
		var ins := PackedVector2Array()
		var outs := PackedVector2Array()
		for i in node.curve.point_count:
			pts.append(node.curve.get_point_position(i))
			ins.append(node.curve.get_point_in(i))
			outs.append(node.curve.get_point_out(i))
		base["pts"] = _pv2_to_arr(pts)
		base["in"] = _pv2_to_arr(ins)
		base["out"] = _pv2_to_arr(outs)
		base["path_closed"] = bool(node.get_meta("is_closed", false))
		# Subtrazados (agujeros / islas, regla par-impar)
		var _subs = node.get("subpaths") if "subpaths" in node else []
		if _subs is Array and not (_subs as Array).is_empty():
			var sl: Array = []
			for c in _subs:
				if c is Curve2D:
					var sp := PackedVector2Array()
					var si := PackedVector2Array()
					var so := PackedVector2Array()
					for i in c.point_count:
						sp.append(c.get_point_position(i))
						si.append(c.get_point_in(i))
						so.append(c.get_point_out(i))
					sl.append({"pts": _pv2_to_arr(sp), "in": _pv2_to_arr(si), "out": _pv2_to_arr(so)})
			base["subs"] = sl
		if node.has_meta(_Patterns.META_FILL):
			base["fill_pattern"] = (node.get_meta(_Patterns.META_FILL) as Dictionary).duplicate(true)
		if node.has_meta(_Patterns.META_STROKE):
			base["stroke_pattern"] = (node.get_meta(_Patterns.META_STROKE) as Dictionary).duplicate(true)
		_save_mesh_fill(base, node)
		if "fill_color" in node:
			base["fill"] = _col(node.get("fill_color"))
		if "stroke_color" in node:
			base["stroke"] = _col(node.get("stroke_color"))
		if "stroke_width" in node:
			base["stroke_w"] = node.get("stroke_width")
		if node.has_method("has_gradient_fill") and node.has_gradient_fill():
			base["fill_grad"] = _grad_to_dict(node.fill_gradient, int(node.fill_gradient_type), float(node.fill_gradient_angle), node.fill_gradient_p0, node.fill_gradient_p1)
		if node.has_method("has_gradient_stroke") and node.has_gradient_stroke():
			base["stroke_grad"] = _grad_to_dict(node.stroke_gradient, int(node.stroke_gradient_type), float(node.stroke_gradient_angle))
		# Estilo, extremos, puntas y perfil: antes no se guardaban y se perdían
		# al recargar.
		for k in _PATH_STROKE_KEYS:
			if k in node:
				var v = node.get(k)
				if k == "stroke_profile":
					if not StrokeProfile.is_uniform(v):
						base[k] = _pv2_to_arr(v)
					if "stroke_bias" in node and not StrokeProfile.is_symmetric(node.stroke_bias):
						base["stroke_bias"] = _pv2_to_arr(node.stroke_bias)
				elif _stroke_val(v) != _PATH_STROKE_DEFAULTS[k]:
					base[k] = _stroke_val(v)
		return base
	if node is Line2D:
		base["kind"] = "line"
		base["pts"] = _pv2_to_arr(node.points)
		base["width"] = node.width
		base["color"] = _col(node.default_color)
		if node.gradient is Gradient and node.gradient.get_point_count() >= 2:
			base["fill_grad"] = _grad_to_dict(node.gradient, 0, 0.0)
		var _lfx = node.get_meta("effects", [])
		if _lfx is Array and not (_lfx as Array).is_empty():
			base["fx"] = _enc_deep(_lfx)
		# Degradado 2D del trazo de pincel (tecla G): stops + sus dos puntos.
		if node.has_meta("brush_grad") and node.get_meta("brush_grad") is Gradient:
			base["brush_grad"] = _grad_to_dict(node.get_meta("brush_grad"), int(node.get_meta("brush_grad_type", 0)), 0.0)
			base["brush_grad_a"] = [float(node.get_meta("brush_grad_a", Vector2.ZERO).x), float(node.get_meta("brush_grad_a", Vector2.ZERO).y)]
			base["brush_grad_b"] = [float(node.get_meta("brush_grad_b", Vector2.ZERO).x), float(node.get_meta("brush_grad_b", Vector2.ZERO).y)]
		if node.has_node("StrokeRender"):
			base["hq"] = true
		# Estilo del pincel (lápiz, rotulador, aerógrafo, caligráfico) y sus
		# remates: antes no se guardaban y al reabrir todo salía como pluma.
		var bst := String(node.get_meta("brush_style", ""))
		if bst != "" and bst != "pen":
			base["brush_style"] = bst
		# relleno propio del trazo (sin convertirlo en curva)
		if node.has_meta("brush_fill") and node.get_meta("brush_fill") is Color:
			base["brush_fill"] = _col(node.get_meta("brush_fill"))
		# patrón del pincel y del texto en trazado (no se guardaba: se perdía)
		for pk in [[_Patterns.META_FILL, "fill_pattern"], [_Patterns.META_STROKE, "stroke_pattern"]]:
			if node.has_meta(pk[0]):
				base[pk[1]] = (node.get_meta(pk[0]) as Dictionary).duplicate(true)
		if node.has_meta("pencil_grade"):
			base["pencil_grade"] = String(node.get_meta("pencil_grade"))
		if node.has_meta("brush_obj"):
			# Pincel de objeto: figuras (ya en datos JSON) y parámetros.
			base["brush_obj"] = node.get_meta("brush_obj")
		if node.has_meta("brush_ref"):
			# Texto en trazado: de qué texto y trazado sale (rutas relativas).
			base["brush_ref"] = node.get_meta("brush_ref")
		if node.has_meta("brush_texture"):
			var bt: Dictionary = (node.get_meta("brush_texture") as Dictionary).duplicate()
			# Documentos antiguos: solo la ruta → se incrusta al guardar si
			# la imagen sigue en el disco.
			if String(bt.get("name", "")) == "image" and String(bt.get("png", "")) == "":
				var emb: String = load("res://script_gdscript/shapes/stroke_textures.gd").embed(String(bt.get("path", "")))
				if emb != "":
					bt["png"] = emb
					node.set_meta("brush_texture", bt)
			base["brush_texture"] = bt
		if node.has_meta("brush_geo"):
			base["brush_geo"] = node.get_meta("brush_geo")
		if node.has_meta("brush_color_jitter"):
			base["brush_color_jitter"] = float(node.get_meta("brush_color_jitter"))
		if node.has_meta("nib_angle"):   # plumilla del caligráfico (encargo 20)
			base["nib_angle"] = float(node.get_meta("nib_angle"))
		if node.begin_cap_mode != Line2D.LINE_CAP_ROUND or node.end_cap_mode != Line2D.LINE_CAP_ROUND:
			base["caps"] = [int(node.begin_cap_mode), int(node.end_cap_mode)]
		if node.has_meta("stroke_profile") and not StrokeProfile.is_uniform(node.get_meta("stroke_profile")):
			base["stroke_profile"] = _pv2_to_arr(StrokeProfile.normalize(node.get_meta("stroke_profile")))
		if node.has_meta("stroke_bias") and not StrokeProfile.is_symmetric(node.get_meta("stroke_bias")):
			base["stroke_bias"] = _pv2_to_arr(node.get_meta("stroke_bias"))
		if node.has_meta("width_edited"):
			base["width_edited"] = true
		return base
	if node is Polygon2D:
		base["kind"] = "polygon2d"
		base["verts"] = _pv2_to_arr(node.polygon)
		base["color"] = _col(node.color)
		return base
	if node is Sprite2D:
		base["kind"] = "image"
		base["centered"] = node.centered
		var tex: Texture2D = node.texture
		if tex and not tex.resource_path.is_empty() and tex.resource_path.begins_with("res://"):
			base["tex_path"] = tex.resource_path
		elif tex:
			var img := tex.get_image()
			if img:
				base["tex_png_b64"] = Marshalls.raw_to_base64(img.save_png_to_buffer())
		return base
	if node is VectorModel3DScript:
		base["kind"] = "3d"
		base["size"] = [node.size.x, node.size.y]
		base["model_path"] = node.model_path
		base["model_rotation"] = [node.model_rotation.x, node.model_rotation.y, node.model_rotation.z]
		base["camera_distance"] = node.camera_distance
		base["camera_fov"] = node.camera_fov
		base["light_energy"] = node.light_energy
		base["light_rotation"] = [node.light_rotation.x, node.light_rotation.y, node.light_rotation.z]
		base["view"] = {"yaw": node.view_yaw, "pitch": node.view_pitch,
			"target": [node.view_target.x, node.view_target.y, node.view_target.z], "ortho": node.camera_ortho}
		base["lighting"] = {"preset": node.light_preset, "shadows": node.model_shadows,
			"color": _col(node.light_color), "ambient": node.ambient_energy, "softness": node.shadow_softness}
		if node.is_primitive():
			base["primitive"] = {"kind": node.prim_kind, "color": _col(node.prim_color), "material": node.extrude_material}
		if node.has_meta(_Patterns.META_FILL):
			base["fill_pattern"] = (node.get_meta(_Patterns.META_FILL) as Dictionary).duplicate(true)
		if node.is_mannequin():
			base["mannequin"] = (node.mannequin as Dictionary).duplicate(true)
			base["mannequin_color"] = _col(node.mannequin_color)
		if node.is_extruded():
			# VECTOR → 3D: las piezas 2D y los parámetros (la malla se rehace al abrir)
			var pcs: Array = []
			for pc in node.extrude_pieces:
				var rs: Array = []
				for r in pc.get("rings", []):
					var flat: Array = []
					for q in (r as PackedVector2Array):
						flat.append(snappedf(q.x, 0.01))
						flat.append(snappedf(q.y, 0.01))
					rs.append(flat)
				pcs.append({"rings": rs, "color": _col(pc.get("color", Color.WHITE)), "z": float(pc.get("z", 0.0)), "ds": float(pc.get("depth_scale", 1.0))})
			base["extrude"] = {"pieces": pcs, "depth": node.extrude_depth, "bevel": node.extrude_bevel, "material": node.extrude_material,
				"mode": node.mode3d, "angle": node.revolve_angle, "axis": node.revolve_axis, "sides": node.revolve_sides,
				"bevel_shape": node.bevel_shape, "ground": node.ground_shadow, "ground_k": node.ground_shadow_strength,
				"source": node.source_name}
		return base
	# GRUPO: cualquier Node2D con hijos Node2D que no sea un tipo conocido.
	if base.has("children"):
		base["kind"] = "group"
		return base
	return {}   # tipo no soportado todavía


## DEGRADADO DE MALLA (mesh_fill.gd): puntos y colores en arrays planos.
static func _save_mesh_fill(d: Dictionary, n: Node) -> void:
	var MF = load("res://script_gdscript/shapes/mesh_fill.gd")
	if not MF.has(n):
		return
	var m: Dictionary = MF.of(n)
	var pts: Array = []
	for q in (m["pts"] as PackedVector2Array):
		pts.append(snappedf(q.x, 0.01))
		pts.append(snappedf(q.y, 0.01))
	var cs: Array = []
	for c in (m["colors"] as PackedColorArray):
		cs.append(c.to_html(true))
	d["fill_mesh"] = {"cols": int(m["cols"]), "rows": int(m["rows"]), "pts": pts, "colors": cs}

static func _load_mesh_fill(n: Node, d: Dictionary) -> void:
	if not (d.get("fill_mesh") is Dictionary):
		return
	var src: Dictionary = d["fill_mesh"]
	var pts := PackedVector2Array()
	var flat: Array = src.get("pts", [])
	for i in range(0, flat.size() - 1, 2):
		pts.append(Vector2(float(flat[i]), float(flat[i + 1])))
	var cs := PackedColorArray()
	for h in src.get("colors", []):
		cs.append(Color.html(String(h)))
	var cols := int(src.get("cols", 3))
	var rows := int(src.get("rows", 3))
	if pts.size() == cols * rows and cs.size() == pts.size():
		load("res://script_gdscript/shapes/mesh_fill.gd").set_mesh(n, {"cols": cols, "rows": rows, "pts": pts, "colors": cs})

static func _add_style(d: Dictionary, s: VectorShape) -> void:
	if s.has_meta(_Patterns.META_FILL):
		d["fill_pattern"] = (s.get_meta(_Patterns.META_FILL) as Dictionary).duplicate(true)
	if s.has_meta(_Patterns.META_STROKE):
		d["stroke_pattern"] = (s.get_meta(_Patterns.META_STROKE) as Dictionary).duplicate(true)
	_save_mesh_fill(d, s)
	d["fill"] = _col(s.fill_color)
	d["stroke"] = _col(s.stroke_color)
	d["stroke_w"] = s.stroke_width
	for k in _SHAPE_STROKE_DEFAULTS:
		if k in s and _stroke_val(s.get(k)) != _SHAPE_STROKE_DEFAULTS[k]:
			d[k] = _stroke_val(s.get(k))
	# herramienta de ancho: perfil de grosor y sesgo del contorno
	if "stroke_profile" in s and not StrokeProfile.is_uniform(s.stroke_profile):
		d["stroke_profile"] = _pv2_to_arr(s.stroke_profile)
	if "stroke_bias" in s and not StrokeProfile.is_symmetric(s.stroke_bias):
		d["stroke_bias"] = _pv2_to_arr(s.stroke_bias)
	if s.has_gradient_fill():
		d["fill_grad"] = _grad_to_dict(s.fill_gradient, int(s.fill_gradient_type), float(s.fill_gradient_angle), s.fill_gradient_p0, s.fill_gradient_p1)
	if s.has_gradient_stroke():
		d["stroke_grad"] = _grad_to_dict(s.stroke_gradient, int(s.stroke_gradient_type), float(s.stroke_gradient_angle))
	# Efectos (best-effort): array de Effect (Resource) o de dicts {type,params}.
	var fx := []
	for e in s.effects:
		if e is Object and "effect_type" in e:
			fx.append({"type": int(e.effect_type), "params": e.params if "params" in e else {},
				"enabled": e.enabled if "enabled" in e else true})
		elif e is Dictionary:
			var ed: Dictionary = e.duplicate(true)
			if ed.has("color") and ed["color"] is Color:
				ed["color"] = _col(ed["color"])
			fx.append(ed)
	if not fx.is_empty():
		d["fx"] = fx


## Relleno degradado de una figura o un trazado cerrado.
static func _read_fill_grad(s: Node, d: Dictionary) -> void:
	if not (d.get("fill_grad") is Dictionary) or not ("fill_gradient" in s):
		return
	var g: Dictionary = d["fill_grad"]
	s.fill_gradient_type = int(g.get("type", 0))
	s.fill_gradient_angle = float(g.get("angle", 0.0))
	for k in ["p0", "p1"]:
		if g.get(k) is Array and (g[k] as Array).size() >= 2:
			s.set("fill_gradient_" + k, Vector2(float(g[k][0]), float(g[k][1])))
	s.fill_gradient = _grad_from_dict(g)

static func _grad_to_dict(g: Gradient, gtype: int, angle: float, p0: Vector2 = Vector2(-1, -1), p1: Vector2 = Vector2(-1, -1)) -> Dictionary:
	var stops := []
	for i in g.get_point_count():
		stops.append([g.get_offset(i), _col(g.get_color(i))])
	var res := {"type": gtype, "angle": angle, "stops": stops}
	if p0 != Vector2(-1, -1):
		res["p0"] = [p0.x, p0.y]
	if p1 != Vector2(-1, -1):
		res["p1"] = [p1.x, p1.y]
	return res

static func _grad_from_dict(gd: Dictionary) -> Gradient:
	var g := Gradient.new()
	var stops: Array = gd.get("stops", [[0.0, [0, 0, 0, 1]], [1.0, [1, 1, 1, 1]]])
	g.offsets = PackedFloat32Array(stops.map(func(s): return float(s[0])))
	g.colors = PackedColorArray(stops.map(func(s): return _to_col(s[1])))
	return g


# ─────────────────────────────────────────── .vtc = contenedor plano (VTC2)
## Escribe un .vtc: cabecera + manifest (gzip) + un chunk (JSON gzip) por
## artboard, concatenados. Al abrir solo se lee el manifest; cada página se
## trae con un seek directo. Guardar copia byte a byte los chunks (ya
## comprimidos) de las páginas que nunca se tocaron → O(páginas cambiadas).
## `rebase_lazy` = false para copias (recuperación): las páginas sin cargar
## siguen leyendo del documento original.
static func write_vtc(path: String, container: Node, header_extra: Dictionary = {}, rebase_lazy := true) -> bool:
	flush_async()   # un autoguardado en curso termina antes (mismo .tmp)
	var job := _vtc_prepare(path, container, header_extra)
	if job.is_empty():
		return false
	_vtc_compress_write(job)
	return _vtc_commit(job, rebase_lazy)

## Igual que write_vtc, pero COMPRIME Y ESCRIBE EN OTRO HILO (autoguardado de
## documentos enormes: 500 000 figuras = 4,7 s solo de gzip, con la app
## congelada). Reunir los datos y reemplazar el archivo siguen en el hilo
## principal (rápido); el formato del archivo no cambia. `done(ok)` se llama
## en el hilo principal. Devuelve false si no pudo empezar.
static var _async_busy := false
static var _async_job: Dictionary = {}
static func write_vtc_async(path: String, container: Node, header_extra: Dictionary, done: Callable, rebase_lazy := true) -> bool:
	if _async_busy:
		return false
	var job := _vtc_prepare(path, container, header_extra)
	if job.is_empty():
		return false
	_async_busy = true
	var th := Thread.new()
	job["thread"] = th
	job["rebase"] = rebase_lazy
	job["done_cb"] = done
	_async_job = job
	th.start(func() -> void:
		_vtc_compress_write(job)
		_vtc_async_done.call_deferred(job, rebase_lazy, done))
	return true

static func is_async_saving() -> bool:
	return _async_busy

static func _vtc_async_done(job: Dictionary, rebase_lazy: bool, done: Callable) -> void:
	if bool(job.get("finished", false)):
		return   # ya lo cerró flush_async
	job["finished"] = true
	var th: Thread = job.get("thread")
	if th:
		th.wait_to_finish()
	var ok := _vtc_commit(job, rebase_lazy)
	_async_busy = false
	_async_job = {}
	if done.is_valid():
		done.call(ok)

## Espera a que termine el guardado en segundo plano (si lo hay) y lo cierra.
static func flush_async() -> void:
	if _async_busy and not _async_job.is_empty():
		_vtc_async_done(_async_job, bool(_async_job.get("rebase", true)), _async_job.get("done_cb", Callable()))

## FASE 1 (hilo principal): reunir los datos de cada página. Las páginas sin
## tocar aportan sus bytes ya comprimidos; las demás, su JSON sin comprimir.
static func _vtc_prepare(path: String, container: Node, header_extra: Dictionary) -> Dictionary:
	if not is_instance_valid(container):
		return {}
	var arts: Array = []          # {name,pos,size} por artboard
	var chunks: Array = []        # [bytes, raw_len, ya_comprimido]
	var lazy_abs: Array = []      # artboard → seguirá perezoso tras guardar
	var loose: Array = []
	for child in container.get_children():
		if child is ArtboardEditor:
			var part := _artboard_chunk_parts(child)
			if part.is_empty():
				# No se pudo leer la página del archivo original: NO guardar
				# (guardar la escribiría vacía y se perdería para siempre).
				_notice("error", "No se pudo guardar: la página «%s» no se puede leer del archivo original. El documento no se ha modificado." % child.name)
				return {}
			arts.append({
				"name": String(child.name),
				"pos": [child.position.x, child.position.y],
				"size": [child.artboard_size.x, child.artboard_size.y],
				"page": _page_props(child).get("page", {}),
			})
			chunks.append(part)
			lazy_abs.append(child if (child.is_dormant and not child.get_lazy_source().is_empty()) else null)
		elif child is Node2D:
			var e := _serialize_element(child)
			if not e.is_empty():
				loose.append(e)
	var manifest := header_extra.duplicate(true)
	manifest["v"] = V
	manifest["loose"] = loose
	_doc_resources(container, manifest)
	return {"path": path, "arts": arts, "chunks": chunks, "lazy_abs": lazy_abs,
		"manifest": manifest, "ok": false, "err": ""}

## Recursos del documento (estilos de texto, componentes, colores y patrones).
static func _doc_resources(container: Node, manifest: Dictionary) -> void:
	var _ts := TextStyles.to_data(container)   # estilos de texto con nombre (VAL-24)
	if not _ts.is_empty():
		manifest["text_styles"] = _ts
	else:
		manifest.erase("text_styles")
	var _sy := Symbols.to_data(container)      # componentes vinculados (VAL-23)
	if not _sy.is_empty():
		manifest["symbols"] = _sy
	else:
		manifest.erase("symbols")
	var _gc := GlobalColors.to_data(container) # colores globales (encargo 25)
	if not _gc.is_empty():
		manifest["doc_colors"] = _gc
	else:
		manifest.erase("doc_colors")
	var _pt := _Patterns.to_data(container)    # patrones del documento
	if not _pt.is_empty():
		manifest["patterns"] = _pt
	else:
		manifest.erase("patterns")

## EXPORTAR a .vtp: un documento NUEVO con las páginas indicadas, sin tocar el
## abierto (ni su ruta, ni «sin guardar», ni sus páginas dormidas). Cada
## entrada: {"artboard": nodo} o {"name", "size", "page", "elements"}.
static func write_copy(path: String, container: Node, pages: Array) -> bool:
	flush_async()
	var arts: Array = []
	var chunks: Array = []
	var x := 0.0
	for p: Dictionary in pages:
		var ab = p.get("artboard")
		var part: Array = []
		var art := {}
		if ab is ArtboardEditor:
			part = _artboard_chunk_parts(ab)
			art = {"name": String(ab.name), "size": [ab.artboard_size.x, ab.artboard_size.y], "page": _page_props(ab).get("page", {})}
		else:
			var raw := JSON.stringify(p["elements"]).to_utf8_buffer()
			part = [raw, raw.size(), false]
			art = {"name": String(p["name"]), "size": [p["size"].x, p["size"].y], "page": p.get("page", {})}
		if part.is_empty():
			return false
		art["pos"] = [x, 0.0]
		x += float(art["size"][0]) + 80.0
		arts.append(art)
		chunks.append(part)
	var manifest := {"v": V, "version": 3, "loose": [], "timestamp": Time.get_unix_time_from_system(),
		"app_version": "Vectopen " + str(ProjectSettings.get_setting("application/config/version", ""))}
	_doc_resources(container, manifest)
	var job := {"path": path, "arts": arts, "chunks": chunks, "lazy_abs": [], "manifest": manifest, "ok": false, "err": ""}
	_vtc_compress_write(job)
	return _vtc_commit(job, false)

## FASE 2 (cualquier hilo: sin nodos ni señales): comprimir lo que falte y
## escribir el temporal junto al destino, comprobando su tamaño.
static func _vtc_compress_write(job: Dictionary) -> void:
	var path: String = job["path"]
	var comp_chunks: Array = []
	var headers: Array = []
	var off := 0
	var arts: Array = job["arts"]
	var chunks: Array = job["chunks"]
	for i in arts.size():
		var part: Array = chunks[i]
		_part_resolve(part)
		var bytes: PackedByteArray = part[0] if bool(part[2]) else (part[0] as PackedByteArray).compress(_COMP)
		part[0] = PackedByteArray()
		comp_chunks.append(bytes)
		var h: Dictionary = (arts[i] as Dictionary).duplicate()
		h["off"] = off
		h["len"] = bytes.size()
		h["rlen"] = int(part[1])
		headers.append(h)
		off += bytes.size()
	job["chunks"] = []   # soltar la memoria sin comprimir cuanto antes
	var manifest: Dictionary = job["manifest"]
	manifest["artboards"] = headers
	job["headers"] = headers
	# Guardado ATÓMICO: se escribe un temporal junto al destino, se comprueba
	# y solo entonces (fase 3) reemplaza al archivo. Si algo falla (disco
	# lleno, corte de luz, cuelgue) el documento anterior sigue intacto.
	var mbytes := JSON.stringify(manifest).to_utf8_buffer().compress(_COMP)
	var tmp := path + ".tmp"
	job["tmp"] = tmp
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		job["err"] = "No se pudo guardar en «%s» (%s)." % [path.get_file(), error_string(FileAccess.get_open_error())]
		return
	f.store_buffer(_MAGIC.to_ascii_buffer())
	f.store_32(mbytes.size())
	f.store_buffer(mbytes)
	for c in comp_chunks:
		f.store_buffer(c)
	f.flush()
	var write_err := f.get_error()
	f.close()
	var expected := 8 + mbytes.size() + off
	job["expected"] = expected
	var size_ok := false
	var rf := FileAccess.open(tmp, FileAccess.READ)
	if rf:
		size_ok = rf.get_length() == expected and rf.get_buffer(4).get_string_from_ascii() == _MAGIC
		rf.close()
	if write_err != OK or not size_ok:
		DirAccess.remove_absolute(tmp)
		job["err"] = "No se pudo guardar «%s»: la escritura no se completó (¿disco lleno?). El documento anterior no se ha modificado." % path.get_file()
		return
	job["ok"] = true

## FASE 3 (hilo principal): reemplazar el archivo y apuntar las páginas que
## siguen sin cargar a sus nuevas posiciones.
static func _vtc_commit(job: Dictionary, rebase_lazy: bool) -> bool:
	var path: String = job["path"]
	if not bool(job.get("ok", false)):
		if String(job.get("err", "")) != "":
			_notice("error", job["err"])
		return false
	var tmp: String = job["tmp"]
	var headers: Array = job["headers"]
	if not _vtc_file_ok(tmp, int(job.get("expected", -1)), headers.size()):
		DirAccess.remove_absolute(tmp)
		_notice("error", "No se pudo guardar «%s»: la escritura no se completó (¿disco lleno?). El documento anterior no se ha modificado." % path.get_file())
		return false
	close_reader_cache()   # soltar el handle de lectura antes de reemplazar
	if _replace_file(tmp, path) != OK:
		DirAccess.remove_absolute(tmp)
		_notice("error", "No se pudo reemplazar «%s». El documento anterior no se ha modificado." % path.get_file())
		return false
	# Las páginas que siguen sin cargar apuntan ahora al archivo NUEVO (sus
	# posiciones han cambiado). Antes se quedaban con las viejas y al
	# despertarlas o volver a guardar salían vacías.
	var lazy_abs: Array = job["lazy_abs"]
	for i in (lazy_abs.size() if rebase_lazy else 0):
		var ab = lazy_abs[i]
		if ab != null and is_instance_valid(ab):
			ab.set_lazy_source(path, headers[i])
	close_reader_cache()
	return true


## ¿El .vtc/.vtp recién escrito tiene el tamaño esperado y un manifest legible?
static func _vtc_file_ok(path: String, expected_size: int, n_pages: int) -> bool:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var size_ok := f.get_length() == expected_size
	f.close()
	if not size_ok:
		return false
	var m := read_vtc_manifest(path)
	return not m.is_empty() and (m.get("artboards", []) as Array).size() == n_pages


## Reemplaza `dst` por `src`. En Windows rename no sobrescribe: se aparta el
## destino un momento y se borra al final.
static func _replace_file(src: String, dst: String) -> Error:
	var a := ProjectSettings.globalize_path(src)
	var b := ProjectSettings.globalize_path(dst)
	var err := DirAccess.rename_absolute(a, b)
	if err == OK:
		return OK
	if not FileAccess.file_exists(b):
		return err
	var old := b + ".old"
	if DirAccess.rename_absolute(b, old) != OK:
		return err
	err = DirAccess.rename_absolute(a, b)
	if err != OK:
		DirAccess.rename_absolute(old, b)   # devolver el original
		return err
	DirAccess.remove_absolute(old)
	return OK


static func _notice(level: String, msg: String) -> void:
	if level == "error":
		push_error(msg)
	else:
		push_warning(msg)
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		var ge = (ml as SceneTree).root.get_node_or_null("GlobalEvents")
		if ge and ge.has_signal("user_notice"):
			ge.user_notice.emit(level, msg)


## [bytes comprimidos, tamaño sin comprimir] del chunk de un artboard.
## Página intacta y perezosa → se copia el chunk comprimido tal cual (O(1)).
static func _artboard_chunk_compressed(ab: ArtboardEditor) -> Array:
	var part := _artboard_chunk_parts(ab)
	if part.is_empty():
		return []
	_part_resolve(part)
	return [part[0] if bool(part[2]) else (part[0] as PackedByteArray).compress(_COMP), part[1]]

## [bytes, tamaño sin comprimir, ya_comprimido] del chunk de una página.
static func _artboard_chunk_parts(ab: ArtboardEditor) -> Array:
	# Página dañada al abrir y sin contenido nuevo: se conservan SUS bytes
	# originales tal cual (no se sustituye por una página vacía).
	if ab.is_damaged() and ab.damaged_raw().size() > 0 and serialize_elements(ab).is_empty():
		return [ab.damaged_raw(), ab.damaged_rlen(), true]
	if ab.is_dormant and ab.has_method("get_lazy_source"):
		var src: Dictionary = ab.get_lazy_source()
		if not src.is_empty() and src.get("len", 0) > 0:
			var comp := read_vtc_chunk_compressed(src.get("vtc", ""), src.get("off", 0), src.get("len", 0))
			if comp.size() == int(src.get("len", 0)):
				return [comp, int(src.get("rlen", 0)), true]   # copia cruda
			return []   # no se puede leer del original → no guardar (ver write_vtc)
	var elements: Array
	if ab.is_dormant:
		elements = ab.dormant_content()
	elif ab.has_pending_wake():
		elements = serialize_elements(ab)
		elements.append_array(ab.pending_wake_data())
	elif _has_bulk(ab):
		var rawj := serialize_elements_json(ab).to_utf8_buffer()
		return [rawj, rawj.size(), false]
	else:
		elements = serialize_elements(ab)
	return _json_part(elements)

## JSON de una página con las letras de pincel (`brush_obj`, decenas de KB)
## convertidas UNA vez aunque las usen 500 clones (antes 3 s de parón en cada
## autoguardado). El texto se completa en _part_resolve, en otro hilo si lo hay;
## el resultado es el mismo que JSON.stringify(elements).
static func _json_part(elements: Array) -> Array:
	var mark := "@@bo%d_%d:" % [randi(), Time.get_ticks_usec()]
	var seen := {}    # tamaño del diccionario y su hash → [[dic, índice]…]
	var texts: Array = []
	var js := JSON.stringify(_strip_brush(elements, mark, seen, texts))
	return [PackedByteArray(), 0, false, js, texts, mark]

static func _strip_brush(elements: Array, mark: String, seen: Dictionary, texts: Array) -> Array:
	var out: Array = []
	for e in elements:
		if not (e is Dictionary) or not (e.has("brush_obj") or e.has("children")):
			out.append(e)
			continue
		var d: Dictionary = (e as Dictionary).duplicate()   # la original no se toca
		if d.get("children") is Array:
			d["children"] = _strip_brush(d["children"], mark, seen, texts)
		var bo = d.get("brush_obj")
		if bo is Dictionary and not (bo as Dictionary).is_empty():
			var k: int = BrushRenderS._obj_hash(bo)
			var at := -1
			for p in seen.get(k, []):
				if is_same(p[0], bo) or p[0] == bo:
					at = p[1]
					break
			if at < 0:
				at = texts.size()
				texts.append(JSON.stringify(bo))
				if not seen.has(k):
					seen[k] = []
				seen[k].append([bo, at])
			d["brush_obj"] = mark + str(at)
		out.append(d)
	return out

## Completa el texto de _json_part (sin nodos: vale en cualquier hilo).
static func _part_resolve(part: Array) -> void:
	if part.size() < 6:
		return
	var bits: PackedStringArray = (part[3] as String).split("\"" + String(part[5]))
	var out := PackedStringArray([bits[0]])
	for i in range(1, bits.size()):
		var q := bits[i].find("\"")
		out.append(part[4][int(bits[i].left(q))])
		out.append(bits[i].substr(q + 1))
	part[0] = "".join(out).to_utf8_buffer()
	part[1] = (part[0] as PackedByteArray).size()
	part.resize(3)

## Como serialize_elements pero ya en texto JSON: los LOTES aportan su trozo
## de JSON guardado tal cual (500 000 figuras: sin convertir una a una).
static func serialize_elements_json(node: Node) -> String:
	var parts := PackedStringArray()
	for child in node.get_children():
		if child.name == "ArtboardTitle" or child.name == "DisplayLabel" \
				or child.name == "TitleEdit" or child.name == "Contorno_Stroke" \
				or String(child.name).begins_with("_MasterLayer"):
			continue
		if child is BulkTile:
			var frag := (child as BulkTile).serialized_json()
			if frag != "":
				parts.append(frag)
			continue
		if child is Node2D:
			var e := _serialize_element(child)
			if not e.is_empty():
				parts.append(JSON.stringify(e))
	return "[" + ",".join(parts) + "]"

static func _has_bulk(node: Node) -> bool:
	for c in node.get_children():
		if c is BulkTile:
			return true
	return false


## Lee SOLO el manifest de un .vtc. {} si no es un VTC2 válido.
static func read_vtc_manifest(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	if f.get_buffer(4).get_string_from_ascii() != _MAGIC:
		f.close()
		return {}
	last_read_error = ""
	var mlen := f.get_32()
	if mlen <= 0 or 8 + mlen > f.get_length():
		f.close()
		last_read_error = "corrupt"
		return {}
	var mbytes := f.get_buffer(mlen)
	f.close()
	var raw := mbytes.decompress_dynamic(MAX_MANIFEST_BYTES, _COMP)
	if raw.is_empty():
		last_read_error = "corrupt"
		return {}
	var m = JSON.parse_string(raw.get_string_from_utf8())
	if not (m is Dictionary):
		last_read_error = "corrupt"
		return {}
	# versión de un Vectopen más NUEVO: no se adivina su contenido
	if int(m.get("v", V)) > V:
		last_read_error = "future"
		_notice("error", "Este documento es de una versión más nueva de Vectopen (formato %d). Actualiza Vectopen para abrirlo." % int(m.get("v", V)))
		return {}
	return m


## Contenido (Array de figuras) del chunk de un artboard, dado su header del
## manifest. Para tests / herramientas.
static func read_vtc_chunk(path: String, header: Dictionary) -> Array:
	var raw := read_vtc_chunk_raw(path, header.get("off", 0), header.get("len", 0), header.get("rlen", 0))
	if raw.is_empty():
		return []
	var arr = JSON.parse_string(raw.get_string_from_utf8())
	return arr if arr is Array else []


## Reconstruye el contenedor desde un .vtc: artboards DORMIDOS con fuente
## perezosa (su chunk no se lee hasta despertar). Devuelve el manifest.
## (= document_model.gd: decode_vtc + build)
static func rebuild_from_vtc(container: Node, path: String) -> Dictionary:
	var model := _DocModel.decode_vtc(path) as _DocModel
	if model == null:
		return {}
	build(container, model, BUILD_LAZY)
	return model.manifest


# ─────────────────────────────────────────────────────────── reconstruir
## `materialize_all = false` → los artboards se crean DORMIDOS (sus figuras
## quedan como datos, sin instanciar). El ArtboardStreamer despierta luego los
## visibles. Carga O(páginas) en vez de O(figuras).
## (= document_model.gd: from_data + build)
static func rebuild_container(container: Node, data: Dictionary, materialize_all: bool = true) -> void:
	if not is_instance_valid(container) or data.is_empty():
		return
	build(container, _DocModel.from_data(data) as _DocModel, BUILD_ALL if materialize_all else BUILD_LAZY)

const _DocModel = preload("res://scripts/canvas/document_model.gd")
const BUILD_ALL := 0     # todas las figuras instanciadas ya
const BUILD_LAZY := 1    # páginas dormidas (la primera, despierta)

## INSTANCIAR: crea los nodos de Godot de un DocumentModel dentro de
## `container` (vacía lo que hubiera). Es la única parte que toca nodos; el
## modelo se decodifica aparte (DocumentModel), sin nodos.
static func build(container: Node, model: _DocModel, mode: int = BUILD_LAZY) -> void:
	if not is_instance_valid(container) or model == null:
		return
	# Detach inmediato (no solo queue_free) para que no choquen los nombres.
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()
	TextStyles.from_data(container, model.text_styles)
	Symbols.from_data(container, model.symbols)
	GlobalColors.from_data(container, model.doc_colors)
	_Patterns.from_data(container, model.patterns)
	for i in model.page_count():
		build_page(container, model, i, mode)
	# En carga diferida, materializa YA el primer artboard (que suele estar a la
	# vista) para que no aparezca vacío mientras el streamer arranca.
	if mode == BUILD_LAZY:
		for ch in container.get_children():
			if ch is ArtboardEditor and ch.is_dormant:
				ch.wake()
				break
	for e_d in model.loose:
		var n := _element_from(e_d)
		if n:
			container.add_child(n)
			_apply_transform(n, e_d)

## Crea UNA página del modelo en `container` (miniaturas, visor página a
## página). Las páginas que siguen en el archivo quedan con su fuente perezosa
## (y si el bloque está dañado lo marca la propia página al leerlo).
static func build_page(container: Node, model: _DocModel, i: int, mode: int = BUILD_LAZY) -> ArtboardEditor:
	var pg: Dictionary = model.pages[i]
	var ab := ArtboardEditor.new()
	ab.name = String(pg["name"])
	ab.artboard_size = pg["size"]
	_read_page_props(ab, {"page": pg["page"]})
	container.add_child(ab)
	ab.position = pg["pos"]
	if not model.is_page_loaded(i) and model.path != "":
		ab.set_lazy_source(model.path, pg["src"])
		if mode == BUILD_ALL:
			ab.wake_now()
	elif mode == BUILD_ALL:
		instantiate_elements(ab, model.page_elements(i))
	else:
		ab.set_dormant_content(model.page_elements(i))   # dormido
	return ab


static func _apply_transform(n: Node2D, d: Dictionary) -> void:
	n.position = _arr_to_v2(d.get("pos", [0, 0]))
	n.rotation = d.get("rot", 0.0)
	n.scale = _arr_to_v2(d.get("scale", [1, 1]))
	n.visible = d.get("visible", true)
	_read_visual_state(n, d)
	# Hijos ANIDADOS (figura dentro de figura / texto, máscara de recorte).
	# Los añade DESPUÉS de crear el nodo, recursivamente.
	var _cds: Array = d.get("children", [])
	if _BulkGeom.enabled and _cds.size() >= _BulkGeom.MIN_RUN:
		_instantiate_bulk(n, _cds)
	else:
		for cd in _cds:
			var cn := _element_from(cd)
			if cn:
				n.add_child(cn)
				_apply_transform(cn, cd)
	# Máscara de TEXTO: recorta el propio texto (clip normal, rama de arriba) y
	# el contenido son sus hijos. Compatibilidad con el formato de un día en
	# que el contenido iba dentro de la etiqueta («label_children»).
	if d.has("label_clip"):
		for cd in d.get("label_children", []):
			var cn := _element_from(cd)
			if cn:
				n.add_child(cn)
				_apply_transform(cn, cd)
		if "clip_children" in n:
			n.clip_children = int(d["label_clip"]) as CanvasItem.ClipChildrenMode
	# Máscara stencil de grupo/texto: el contenido ya se reconstruyó anidado bajo
	# el nodo-máscara (rama "children" recursiva). Aquí solo restauramos las
	# metas para que el panel de capas sepa que la máscara está activa.
	if d.get("clip_mask", false):
		n.set_meta("clip_mask", true)
		n.set_meta("clip_mask_target", String(d.get("clip_mask_target", "")))


# ─────────────────────────────────── estado visual (shaders / clipping / máscaras)
## Serializa lo que NO es geometría ni estilo de relleno: material/shader,
## clip_children (clipping y máscara de recorte), light_mask, modulate y las
## metas que el sistema de efectos CPU (Effect.gd) escribe sobre el nodo.
static func _add_visual_state(d: Dictionary, node: CanvasItem) -> void:
	# Tabla (encargo 23): sus datos; el contenido se regenera al abrir.
	if node.has_meta("table"):
		d["table"] = node.get_meta("table")
	if node.has_meta("table_cell"):
		d["table_cell"] = node.get_meta("table_cell")
	# Contenedor Auto Layout (informe §4) y su fondo.
	if node.has_meta(_AutoLayout.META):
		d["layout"] = node.get_meta(_AutoLayout.META)
	if node.has_meta(_AutoLayout.BG_META):
		d["layout_bg"] = true
	if node.has_meta(_AutoLayout.ITEM_META):
		d["layout_item"] = node.get_meta(_AutoLayout.ITEM_META)   # ajustes del hijo
	if node.has_meta(_AutoLayout.NAT_META):
		d["layout_nat"] = node.get_meta(_AutoLayout.NAT_META)   # tamaño propio si está estirado
	# Texto dentro de una forma / sobre su contorno (antes NO se guardaba)
	for tk in ["text_in_shape", "text_on_path"]:
		if node.get_meta(tk, {}) is Dictionary and node.has_meta(tk):
			var td: Dictionary = (node.get_meta(tk) as Dictionary).duplicate()
			if td.get("color") is Color:
				td["color"] = "#" + (td["color"] as Color).to_html()
			d[tk] = td
	if node.has_meta("toc"):
		d["toc"] = true   # índice de páginas que se actualiza solo
	if node.has_meta("export_slice"):
		d["export_slice"] = true   # sector de exportación
	# Fusión (Blend): parámetros del grupo y papel de cada hijo.
	if node.has_meta(_Blend.META):
		d["blend"] = node.get_meta(_Blend.META)
	if node.has_meta(_Repeat.META):   # Repetir: parámetros y guía (las copias se rehacen)
		d["repeat"] = node.get_meta(_Repeat.META)
	if node.has_meta(_Repeat.GUIDE_META):
		d["repeat_guide"] = true
	if node.has_meta(_SmartFill.META):   # Relleno inteligente: de qué líneas sale
		d["smart_fill"] = node.get_meta(_SmartFill.META)
	if node.has_meta(_SmartFill.UID):
		d["fill_uid"] = String(node.get_meta(_SmartFill.UID))
	if node.has_meta(_Art.META):   # arte procedural: generador, semilla y ajustes
		d["art"] = node.get_meta(_Art.META)
	if node.has_meta(_Art.LAYER):
		d["art_layer"] = [node.get_meta(_Art.LAYER), node.get_meta(_Art.WAS, [])]
	for bm in [_Blend.STEP_META, _Blend.END_META, _Blend.SPINE_META]:
		if node.has_meta(bm):
			d[bm] = node.get_meta(bm)
	for _gk in ["fill_global", "stroke_global"]:   # colores globales (encargo 25)
		if node.has_meta(_gk):
			d[_gk] = String(node.get_meta(_gk))
	# Capa bloqueada (VAL-45: el bloqueo se perdía al guardar y reabrir).
	if bool(node.get_meta("locked", false)):
		d["locked"] = true
	if node.get_meta("casts_shadow", true) == false:
		d["casts_shadow"] = false
	if node.has_meta("light_uid"):   # objetos que alumbra una luz «solo elegidos»
		d["light_uid"] = String(node.get_meta("light_uid"))
	# Copia de un componente vinculado (VAL-23) y sus retoques locales.
	if node.has_meta(Symbols.META_ID):
		d["symbol_id"] = String(node.get_meta(Symbols.META_ID))
		var _ov = node.get_meta(Symbols.META_OVR, {})
		if not (_ov as Dictionary).is_empty():
			d["symbol_overrides"] = _enc_deep(_ov)
	if node.modulate != Color.WHITE:
		d["modulate"] = _col(node.modulate)
	var _sm: Color = node.self_modulate
	if node.has_meta("_isfx_prev_alpha"):
		# imagen deformada por su grupo: se oculta mientras dure; se guarda
		# la opacidad REAL (si no, al abrir salía invisible)
		_sm.a = float(node.get_meta("_isfx_prev_alpha"))
	if _sm != Color.WHITE:
		d["self_modulate"] = _col(_sm)
	if node.z_index != 0:
		d["z"] = node.z_index
	if not node.z_as_relative:
		d["z_abs"] = true
	# CLIPPING / MÁSCARA de recorte (un grupo con clip_children recorta a sus hijos)
	if "clip_children" in node and int(node.clip_children) != 0:
		d["clip"] = int(node.clip_children)
		if String(node.get_meta("mask_by", "")) in ["fill", "stroke", "both"]:
			d["mask_by"] = String(node.get_meta("mask_by"))   # modo de máscara (0.2.6, mask_mode.gd)
	# MÁSCARA STENCIL de grupo/texto: el contenido se movió bajo un nodo-máscara.
	if node.has_meta("clip_mask") and bool(node.get_meta("clip_mask")):
		d["clip_mask"] = true
		d["clip_mask_target"] = String(node.get_meta("clip_mask_target", ""))
	# MÁSCARAS de luz / capa de visibilidad
	if node.light_mask != 1:
		d["light_mask"] = node.light_mask
	# (el bit 10 es la caché de dibujo al alejar, page_snapshots.gd: temporal)
	if "visibility_layer" in node and node.visibility_layer != 1 and not (node.visibility_layer & (1 << 9)):
		d["vis_layer"] = node.visibility_layer
	# SHADER / material
	var mat := node.material
	# Modo de fusión (panel Capas): se guarda la meta y se rehace al abrir.
	if node.has_meta(_BlendModes.META):
		d["blend_mode"] = String(node.get_meta(_BlendModes.META))
	if _BlendModes.is_blend_material(node):
		mat = null
	if mat is ShaderMaterial:
		var sm := mat as ShaderMaterial
		var md := {"mat": "shader", "params": {}}
		if sm.shader:
			var sp := sm.shader.resource_path
			if not sp.is_empty() and sp.begins_with("res://"):
				md["shader_path"] = sp
			else:
				md["shader_code"] = sm.shader.code
			for u in sm.shader.get_shader_uniform_list():
				var enc = _enc_param(sm.get_shader_parameter(u["name"]))
				if enc != null:
					md["params"][u["name"]] = enc
		d["material"] = md
	elif mat is CanvasItemMaterial:
		var cm := mat as CanvasItemMaterial
		d["material"] = {"mat": "canvas", "blend": int(cm.blend_mode), "light": int(cm.light_mode)}
	# METAS de efectos CPU (Effect.gd las escribe al aplicar sombra / glow)
	var fx_meta := {}
	for mk in ["shadow_enabled", "shadow_color", "shadow_offset", "glow_enabled", "glow_color"]:
		if node.has_meta(mk):
			var enc = _enc_param(node.get_meta(mk))
			if enc != null:
				fx_meta[mk] = enc
	if not fx_meta.is_empty():
		d["fx_meta"] = fx_meta
	# EFECTOS de imágenes y grupos (sombra, LayerFx): las figuras, textos y
	# trazos los guardan en su propia rama ("fx").
	if not (node is VectorShape) and not (node is Line2D) and node.has_meta("effects") \
			and not String(node.get_meta("shape_type", "")).begins_with("text_"):
		var _efx = node.get_meta("effects", [])
		if _efx is Array and not (_efx as Array).is_empty():
			d["layer_fx"] = _enc_deep(_efx)
	# FILTROS (pestaña Filtros): cualquier objeto, meta "filters".
	var _flt = node.get_meta("filters", []) if node.has_meta("filters") else []
	if _flt is Array and not (_flt as Array).is_empty():
		d["filters"] = _enc_deep(_flt)
	# SHADER del usuario (pestaña Shader): código + parámetros.
	var _cs = node.get_meta("custom_shader", null) if node.has_meta("custom_shader") else null
	if _cs is Dictionary and not (_cs as Dictionary).is_empty():
		d["custom_shader"] = _enc_deep(_cs)


static func _read_visual_state(node: CanvasItem, d: Dictionary) -> void:
	if bool(d.get("locked", false)):
		node.set_meta("locked", true)
	if d.get("casts_shadow", true) == false:
		node.set_meta("casts_shadow", false)
	if d.has("light_uid"):
		node.set_meta("light_uid", String(d["light_uid"]))
	if d.has("blend_mode"):
		_BlendModes.apply(node, String(d["blend_mode"]))
	if d.get("table") is Dictionary:
		node.set_meta("table", d["table"])
	for _gk in ["fill_global", "stroke_global"]:
		if d.has(_gk):
			node.set_meta(_gk, String(d[_gk]))
	if d.get("layout") is Dictionary:
		node.set_meta(_AutoLayout.META, d["layout"])
		_AutoLayout.adopt(node)
	if bool(d.get("layout_bg", false)):
		node.set_meta(_AutoLayout.BG_META, true)
	if d.get("layout_item") is Dictionary:
		node.set_meta(_AutoLayout.ITEM_META, d["layout_item"])
	if d.get("layout_nat") is Dictionary:
		node.set_meta(_AutoLayout.NAT_META, d["layout_nat"])
	for tk in ["text_in_shape", "text_on_path"]:
		if d.get(tk) is Dictionary and node is Node2D:
			node.set_meta(tk, (d[tk] as Dictionary).duplicate())
			load("res://script_gdscript/text/%s.gd" % tk).sync(node)
	if bool(d.get("export_slice", false)):
		node.set_meta("export_slice", true)
	if bool(d.get("toc", false)):
		node.set_meta("toc", true)
	if d.get("blend") is Dictionary:
		node.set_meta(_Blend.META, d["blend"])
		_Blend.adopt(node)
	if bool(d.get("repeat_guide", false)):
		node.set_meta(_Repeat.GUIDE_META, true)
	if d.get("repeat") is Dictionary:
		node.set_meta(_Repeat.META, d["repeat"])
		_Repeat.adopt(node)
	if d.has("fill_uid"):
		node.set_meta(_SmartFill.UID, String(d["fill_uid"]))
	if d.get("smart_fill") is Dictionary:
		node.set_meta(_SmartFill.META, d["smart_fill"])
		_SmartFill.adopt(node)
	if d.get("art") is Dictionary:
		node.set_meta(_Art.META, d["art"])
		_Art.adopt(node)
	if d.get("art_layer") is Array:
		node.set_meta(_Art.LAYER, int(d["art_layer"][0]))
		node.set_meta(_Art.WAS, d["art_layer"][1])
	for bm in [_Blend.STEP_META, _Blend.END_META, _Blend.SPINE_META]:
		if d.has(bm):
			node.set_meta(bm, d[bm])
	if d.get("table_cell") is Array:
		node.set_meta("table_cell", [int(d["table_cell"][0]), int(d["table_cell"][1])])
	if d.has("symbol_id"):
		node.set_meta(Symbols.META_ID, String(d["symbol_id"]))
		if d.has("symbol_overrides"):
			node.set_meta(Symbols.META_OVR, _dec_deep(d["symbol_overrides"]))
		Symbols.adopt(node)
	if d.has("modulate"):
		node.modulate = _to_col(d["modulate"])
	if d.has("self_modulate"):
		node.self_modulate = _to_col(d["self_modulate"])
	if d.has("z"):
		node.z_index = int(d["z"])
	if d.get("z_abs", false):
		node.z_as_relative = false
	if d.has("clip") and "clip_children" in node:
		node.clip_children = int(d["clip"]) as CanvasItem.ClipChildrenMode
	if String(d.get("mask_by", "")) in ["fill", "stroke", "both"]:
		node.set_meta("mask_by", String(d["mask_by"]))
	if d.has("light_mask"):
		node.light_mask = int(d["light_mask"])
	if d.has("vis_layer") and "visibility_layer" in node:
		node.visibility_layer = int(d["vis_layer"])
	if d.has("material") and d["material"] is Dictionary:
		_apply_material(node, d["material"])
	if d.has("fx_meta") and d["fx_meta"] is Dictionary:
		for mk in d["fx_meta"]:
			node.set_meta(mk, _dec_param(d["fx_meta"][mk]))
	if d.get("filters") is Array and not (d["filters"] as Array).is_empty():
		node.set_meta("filters", _dec_deep(d["filters"]))
	if d.get("custom_shader") is Dictionary and not safe_mode:
		node.set_meta("custom_shader", _dec_deep(d["custom_shader"]))
	if node.has_meta("filters") or node.has_meta("custom_shader"):
		load("res://script_gdscript/shapes/filter_fx.gd").sync(node)
	if d.get("layer_fx") is Array and not (d["layer_fx"] as Array).is_empty():
		node.set_meta("effects", _dec_deep(d["layer_fx"]))
		var layer_fx = load("res://script_gdscript/shapes/layer_fx.gd")
		if layer_fx.handles(node):
			layer_fx.sync(node)
		load("res://script_gdscript/shapes/group_shape_fx.gd").sync(node)


static func _apply_material(node: CanvasItem, md: Dictionary) -> void:
	match String(md.get("mat", "")):
		"shader":
			var sm := ShaderMaterial.new()
			var sh: Shader = null
			if md.has("shader_path") and _safe_path(String(md["shader_path"])):
				var r = load(md["shader_path"])
				if r is Shader:
					sh = r
			if sh == null and md.has("shader_code") and not safe_mode:
				sh = Shader.new()
				sh.code = String(md["shader_code"])
			if sh:
				sm.shader = sh
				for pn in md.get("params", {}):
					sm.set_shader_parameter(pn, _dec_param(md["params"][pn]))
				node.material = sm
		"canvas":
			var cm := CanvasItemMaterial.new()
			cm.blend_mode = int(md.get("blend", 0)) as CanvasItemMaterial.BlendMode
			cm.light_mode = int(md.get("light", 0)) as CanvasItemMaterial.LightMode
			node.material = cm


## Codifica un Variant a algo JSON-seguro y etiquetado por tipo (o null si el
## tipo no se puede serializar: Texture2D, RID, etc. → se omite).
static func _enc_param(v):
	if v is Color:
		return {"__t": "col", "v": [v.r, v.g, v.b, v.a]}
	if v is Vector2:
		return {"__t": "v2", "v": [v.x, v.y]}
	if v is Vector3:
		return {"__t": "v3", "v": [v.x, v.y, v.z]}
	if v is bool or v is int or v is float or v is String or v is StringName:
		return v
	if v is Array:
		var o := []
		for e in v:
			o.append(_enc_param(e))
		return o
	return null


## Como _enc_param pero entrando en diccionarios/arrays anidados (efectos con
## "params" que llevan colores/vectores dentro).
static func _enc_deep(v):
	if v is Dictionary:
		var o := {}
		for k in v:
			o[k] = _enc_deep(v[k])
		return o
	if v is Array:
		var a := []
		for e in v:
			a.append(_enc_deep(e))
		return a
	var e = _enc_param(v)
	return e if e != null else v

static func _dec_deep(v):
	if v is Dictionary and not v.has("__t"):
		var o := {}
		for k in v:
			o[k] = _dec_deep(v[k])
		return o
	if v is Array:
		var a := []
		for e in v:
			a.append(_dec_deep(e))
		return a
	return _dec_param(v)

static func _dec_param(v):
	if v is Dictionary and v.has("__t"):
		var a = v.get("v", [])
		match String(v["__t"]):
			"col":
				return Color(a[0], a[1], a[2], a[3]) if a.size() >= 4 else Color.WHITE
			"v2":
				return Vector2(a[0], a[1]) if a.size() >= 2 else Vector2.ZERO
			"v3":
				return Vector3(a[0], a[1], a[2]) if a.size() >= 3 else Vector3.ZERO
	if v is Array:
		var o := []
		for e in v:
			o.append(_dec_param(e))
		return o
	return v


static func _element_from(d: Dictionary) -> Node2D:
	var kind := String(d.get("kind", ""))
	match kind:
		"light":
			var L: Node2D = _VectorLight.new()
			L.name = d.get("name", "Luz")
			var lp: Dictionary = (d.get("light", {}) as Dictionary).duplicate()
			for ck in ["color", "shadow_color"]:
				if lp.has(ck):
					lp[ck] = _to_col(lp[ck])
			L.set_params(lp)
			return L
		"circle":
			var c := VectorCircle.new()
			c.size = _arr_to_v2(d.get("size", [40, 40]))
			c.shape_mode = String(d.get("shape_mode", "whole"))
			c.start_angle_deg = float(d.get("start_angle_deg", 0.0))
			c.end_angle_deg = float(d.get("end_angle_deg", 360.0))
			c.inner_radius_ratio = float(d.get("inner_radius_ratio", 0.5))
			_read_style(c, d)
			c.name = d.get("name", "Circulo")
			return c
		"star":
			var s: VectorShape = VectorStarScript.new() as VectorShape
			s.size = _arr_to_v2(d.get("size", [50, 50]))
			s.set("points_count", int(d.get("points_count", 5)))
			s.set("inner_radius_ratio", float(d.get("inner_radius_ratio", 0.382)))
			s.set("corner_radius", float(d.get("corner_radius", 0.0)))
			s.set("inner_corner_radius", float(d.get("inner_corner_radius", -1.0)))
			s.set("star_angle", float(d.get("star_angle", 0.0)))
			_read_style(s, d)
			s.name = d.get("name", "Estrella")
			return s
		"rect":
			var r := VectorRectangle.new()
			r.size = _arr_to_v2(d.get("size", [40, 40]))
			r.corner_radius = d.get("corner", 0.0)
			if d.has("corners") and d["corners"] is Array and d["corners"].size() == 4:
				var cc: Array = d["corners"]
				r.set_corner_radii(Vector4(cc[0], cc[1], cc[2], cc[3]))
			r.corner_style = int(d.get("corner_style", 0))
			if d.get("corner_styles") is Array and (d["corner_styles"] as Array).size() == 4:
				r.corner_styles = PackedInt32Array(d["corner_styles"])
			_read_style(r, d)
			r.name = d.get("name", "Rectangulo")
			return r
		"poly":
			var p := VectorPolygon.new()
			p.vertices = _arr_to_pv2(d.get("verts", []))
			p.closed = d.get("closed", true)
			for mk in ["shape_kind", "drop_radius", "drop_rotation", "drop_curvature"]:
				if d.has("m_" + mk):
					p.set_meta(mk, d["m_" + mk])
			if bool(d.get("regular", false)):
				p.set("poly_angle", float(d.get("poly_angle", 0.0)))
				p.set("poly_aspect", float(d.get("poly_aspect", 1.0)))
				p.radius = float(d.get("radius", 70.0))
				p.corner_radius = float(d.get("corner_radius", 0.0))
				p.sides = int(d.get("sides", 5))
				p.is_regular = true
			elif d.has("base_verts"):
				p.base_vertices = _arr_to_pv2(d["base_verts"])
				p.corner_radius = float(d.get("corner_radius", 0.0))
			_read_style(p, d)
			p.name = d.get("name", "Poligono")
			return p
		"boolean":
			var vb: VectorShape = VectorBooleanScript.new() as VectorShape
			vb.set("operation", String(d.get("operation", "union")))
			_read_style(vb, d)
			vb.name = d.get("name", "Boolean")
			return vb
		"path":

			var vp := Path2D.new()
			vp.set_script(load("res://script_gdscript/shapes/VectorPath.gd"))
			var curve := Curve2D.new()
			var pts := _arr_to_pv2(d.get("pts", []))
			var ins := _arr_to_pv2(d.get("in", []))
			var outs := _arr_to_pv2(d.get("out", []))
			for i in pts.size():
				curve.add_point(pts[i],
					ins[i] if i < ins.size() else Vector2.ZERO,
					outs[i] if i < outs.size() else Vector2.ZERO)
			vp.curve = curve
			vp.set_meta("is_closed", d.get("path_closed", false))
			if d.has("fill"): vp.set("fill_color", _to_col(d["fill"]))
			if d.has("stroke"): vp.set("stroke_color", _to_col(d["stroke"]))
			if d.has("stroke_w"): vp.set("stroke_width", float(d["stroke_w"]))
			_read_stroke_grad(vp, d)
			_read_fill_grad(vp, d)
			vp.set("closed", bool(d.get("path_closed", false)))
			if d.get("subs") is Array:
				var subs: Array[Curve2D] = []
				for sd in d["subs"]:
					var sc := Curve2D.new()
					var sp := _arr_to_pv2(sd.get("pts", []))
					var si := _arr_to_pv2(sd.get("in", []))
					var so := _arr_to_pv2(sd.get("out", []))
					for i in sp.size():
						sc.add_point(sp[i], si[i] if i < si.size() else Vector2.ZERO, so[i] if i < so.size() else Vector2.ZERO)
					subs.append(sc)
				vp.set("subpaths", subs)
			for k in _PATH_STROKE_KEYS:
				if d.has(k):
					var v = _arr_to_pv2(d[k]) if k == "stroke_profile" else _stroke_load(k, d[k])
					vp.set(k, v)
					vp.set_meta(k, v)
			if d.has("stroke_bias"):
				vp.set("stroke_bias", _arr_to_pv2(d["stroke_bias"]))
			if d.get("fill_pattern") is Dictionary:
				var fpp: Dictionary = d["fill_pattern"]
				_Patterns.apply(vp, String(fpp.get("id", "")), fpp)
			if d.get("stroke_pattern") is Dictionary:
				var spp: Dictionary = d["stroke_pattern"]
				_Patterns.apply(vp, String(spp.get("id", "")), spp, "stroke")
			_load_mesh_fill(vp, d)
			vp.name = d.get("name", "Trazo")
			return vp
		"line":
			var l := Line2D.new()
			l.points = _arr_to_pv2(d.get("pts", []))
			l.width = d.get("width", 3.0)
			l.default_color = _to_col(d.get("color", [0, 0, 0, 1]))
			l.joint_mode = Line2D.LINE_JOINT_ROUND
			l.begin_cap_mode = Line2D.LINE_CAP_ROUND
			l.end_cap_mode = Line2D.LINE_CAP_ROUND
			l.antialiased = false
			if d.has("fill_grad") and d["fill_grad"] is Dictionary:
				l.gradient = _grad_from_dict(d["fill_grad"])
			l.name = d.get("name", "Trazo")
			if d.get("brush_grad") is Dictionary:
				l.set_meta("brush_grad", _grad_from_dict(d["brush_grad"]))
				l.set_meta("brush_grad_type", int((d["brush_grad"] as Dictionary).get("type", 0)))
				var ga: Array = d.get("brush_grad_a", [0, 0])
				var gb: Array = d.get("brush_grad_b", [0, 0])
				l.set_meta("brush_grad_a", Vector2(float(ga[0]), float(ga[1])))
				l.set_meta("brush_grad_b", Vector2(float(gb[0]), float(gb[1])))
			if d.has("brush_style"):
				l.set_meta("brush_style", String(d["brush_style"]))
			if d.has("brush_fill"):
				l.set_meta("brush_fill", _to_col(d["brush_fill"]))
				(func() -> void:
					if is_instance_valid(l):
						load("res://script_gdscript/shapes/brush_fill.gd").apply(l)).call_deferred()
			if d.has("pencil_grade"):
				l.set_meta("pencil_grade", String(d["pencil_grade"]))
			if d.has("brush_obj") and d["brush_obj"] is Dictionary:
				l.set_meta("brush_obj", d["brush_obj"])
			if d.has("brush_ref") and d["brush_ref"] is Dictionary:
				l.set_meta("brush_ref", d["brush_ref"])
			if d.has("brush_texture") and d["brush_texture"] is Dictionary:
				l.set_meta("brush_texture", d["brush_texture"])
			if d.has("brush_geo") and d["brush_geo"] is Dictionary:
				l.set_meta("brush_geo", d["brush_geo"])
			if d.has("brush_color_jitter"):
				l.set_meta("brush_color_jitter", float(d["brush_color_jitter"]))
			if d.has("nib_angle"):
				l.set_meta("nib_angle", float(d["nib_angle"]))
			if d.get("caps") is Array and (d["caps"] as Array).size() == 2:
				l.begin_cap_mode = int(d["caps"][0]) as Line2D.LineCapMode
				l.end_cap_mode = int(d["caps"][1]) as Line2D.LineCapMode
			if bool(d.get("hq", false)) or l.has_meta("brush_grad") or d.has("brush_style"):
				load("res://script_gdscript/shapes/brush_stroke_render.gd").attach(l)
			for ps in ["fill", "stroke"]:
				if d.get(ps + "_pattern") is Dictionary:
					var lp: Dictionary = d[ps + "_pattern"]
					_Patterns.apply(l, String(lp.get("id", "")), lp, ps)
			if d.has("stroke_profile"):
				var lp := StrokeProfile.normalize(_arr_to_pv2(d["stroke_profile"]))
				l.set_meta("stroke_profile", lp)
				l.width_curve = StrokeProfile.to_curve(lp)
			if d.has("stroke_bias"):
				l.set_meta("stroke_bias", StrokeProfile.normalize_bias(_arr_to_pv2(d["stroke_bias"])))
			if d.get("width_edited", false):
				l.set_meta("width_edited", true)
			if d.get("fx") is Array:
				l.set_meta("effects", _dec_deep(d["fx"]))
				load("res://script_gdscript/text/text_fx.gd").sync(l)
			return l
		"polygon2d":
			var pg := Polygon2D.new()
			pg.polygon = _arr_to_pv2(d.get("verts", []))
			pg.color = _to_col(d.get("color", [1, 1, 1, 1]))
			pg.name = d.get("name", "Poligono")
			return pg
		"text":
			return _text_from(d)
		"image":
			return _image_from(d)
		"3d", "model3d":
			var m3d: VectorShape = VectorModel3DScript.new() as VectorShape
			m3d.name = d.get("name", "Modelo3D")
			m3d.size = _arr_to_v2(d.get("size", [160, 160]))
			if d.has("model_rotation") and d["model_rotation"] is Array and d["model_rotation"].size() >= 3:
				m3d.model_rotation = Vector3(float(d["model_rotation"][0]), float(d["model_rotation"][1]), float(d["model_rotation"][2]))
			if d.has("camera_distance"):
				m3d.camera_distance = float(d["camera_distance"])
			if d.has("camera_fov"):
				m3d.camera_fov = float(d["camera_fov"])
			if d.has("light_energy"):
				m3d.light_energy = float(d["light_energy"])
			if d.has("light_rotation") and d["light_rotation"] is Array and d["light_rotation"].size() >= 3:
				m3d.light_rotation = Vector3(float(d["light_rotation"][0]), float(d["light_rotation"][1]), float(d["light_rotation"][2]))
			if d.get("view") is Dictionary:
				var v: Dictionary = d["view"]
				m3d.view_yaw = float(v.get("yaw", 0.0))
				m3d.view_pitch = float(v.get("pitch", 0.0))
				var t: Array = v.get("target", [0, 0, 0])
				m3d.view_target = Vector3(float(t[0]), float(t[1]), float(t[2]))
				m3d.camera_ortho = bool(v.get("ortho", false))
			if d.get("lighting") is Dictionary:
				var l: Dictionary = d["lighting"]
				m3d.light_preset = String(l.get("preset", "Estudio"))
				m3d.model_shadows = bool(l.get("shadows", true))
				m3d.light_color = _to_col(l.get("color", [1, 1, 1, 1]))
				m3d.ambient_energy = float(l.get("ambient", 1.0))
				m3d.shadow_softness = float(l.get("softness", 30.0))
			var mp: String = String(d.get("model_path", ""))
			if d.get("fill_pattern") is Dictionary:
				var fp3: Dictionary = d["fill_pattern"]
				_Patterns.apply(m3d, String(fp3.get("id", "")), fp3)
			if d.get("primitive") is Dictionary:
				var pd: Dictionary = d["primitive"]
				m3d.extrude_material = String(pd.get("material", "glossy"))
				m3d.prim_color = _to_col(pd.get("color", [0.27, 0.55, 0.95, 1]))
				# al abrir se respeta la cámara guardada (sin volver a encuadrar)
				m3d._prim_fit_kind = String(pd.get("kind", "cube"))
				m3d.prim_kind = String(pd.get("kind", "cube"))
			elif d.get("mannequin") is Dictionary:
				if d.has("mannequin_color"):
					m3d.mannequin_color = _to_col(d["mannequin_color"])
				m3d.set_mannequin(d["mannequin"])
			elif d.get("extrude") is Dictionary:
				var ex: Dictionary = d["extrude"]
				var pcs: Array = []
				for pc in ex.get("pieces", []):
					var rs: Array = []
					for flat in pc.get("rings", []):
						var r := PackedVector2Array()
						for i in range(0, (flat as Array).size() - 1, 2):
							r.append(Vector2(float(flat[i]), float(flat[i + 1])))
						rs.append(r)
					pcs.append({"rings": rs, "color": _to_col(pc.get("color", [1, 1, 1, 1])), "z": float(pc.get("z", 0.0)), "depth_scale": float(pc.get("ds", 1.0))})
				m3d.mode3d = String(ex.get("mode", "extrude"))
				m3d.revolve_angle = float(ex.get("angle", 360.0))
				m3d.revolve_axis = float(ex.get("axis", 0.0))
				m3d.revolve_sides = int(ex.get("sides", 48))
				m3d.bevel_shape = String(ex.get("bevel_shape", "round"))
				m3d.ground_shadow = bool(ex.get("ground", false))
				m3d.ground_shadow_strength = float(ex.get("ground_k", 0.45))
				m3d.source_name = String(ex.get("source", ""))
				m3d.set_extrude(pcs, float(ex.get("depth", 40.0)), float(ex.get("bevel", 4.0)), String(ex.get("material", "glossy")))
			elif not mp.is_empty() and _safe_path(mp):
				m3d.model_path = mp
			return m3d
		"group":
			var g := Node2D.new()
			g.name = d.get("name", "Grupo")
			g.set_meta("shape_type", "group")   # se re-detecta como grupo aunque quede sin hijos-capa
			# los hijos los añade _apply_transform (rama "children")
			return g
	return null


static func _image_from(d: Dictionary) -> Node2D:
	var sp := Sprite2D.new()
	sp.name = d.get("name", "Imagen")
	sp.centered = d.get("centered", true)
	if d.has("tex_path") and _safe_path(String(d["tex_path"])):
		var t = load(d["tex_path"])
		if t is Texture2D:
			sp.texture = t
	elif d.has("tex_png_b64"):
		var img := Image.new()
		if img.load_png_from_buffer(Marshalls.base64_to_raw(d["tex_png_b64"])) == OK:
			sp.texture = ImageTexture.create_from_image(img)
	return sp


## Runs de formato ↔ JSON (colores como arrays).
static func _runs_to_data(runs: Array) -> Array:
	var out: Array = []
	for r in runs:
		var o := {
			"length": int(r.get("length", 0)),
			"color": _col(r.get("color", Color.BLACK)),
			"bold": bool(r.get("bold", false)),
			"italic": bool(r.get("italic", false)),
			"underline": bool(r.get("underline", false)),
			"size": float(r.get("size", 0.0)),
		}
		if r.has("stroke_color"): o["stroke_color"] = _col(r["stroke_color"])
		if r.has("stroke_width"): o["stroke_width"] = float(r["stroke_width"])
		if int(r.get("weight", 400)) != 400: o["weight"] = int(r["weight"])
		# Formato por letra completo (antes se perdía al guardar).
		if bool(r.get("strikethrough", false)): o["strikethrough"] = true
		if absf(float(r.get("letter_spacing", 0.0))) > 0.001: o["letter_spacing"] = float(r["letter_spacing"])
		if absf(float(r.get("baseline_shift", 0.0))) > 0.001: o["baseline_shift"] = float(r["baseline_shift"])
		if float(r.get("opacity", 1.0)) < 0.999: o["opacity"] = float(r["opacity"])
		if String(r.get("family", "")) != "": o["family"] = String(r["family"])
		out.append(o)
	return out

static func _runs_from_data(data: Array) -> Array:
	var out: Array = []
	for r in data:
		var o := {
			"length": int(r.get("length", 0)),
			"color": _to_col(r.get("color", [0, 0, 0, 1])),
			"bold": bool(r.get("bold", false)),
			"italic": bool(r.get("italic", false)),
			"underline": bool(r.get("underline", false)),
			"size": float(r.get("size", 0.0)),
		}
		if r.has("stroke_color"): o["stroke_color"] = _to_col(r["stroke_color"])
		if r.has("stroke_width"): o["stroke_width"] = float(r["stroke_width"])
		if r.has("weight"): o["weight"] = int(r["weight"])
		for k in ["strikethrough", "letter_spacing", "baseline_shift", "opacity", "family"]:
			if r.has(k): o[k] = r[k]
		out.append(o)
	return out

static func _text_from(d: Dictionary) -> Node2D:
	var cont := Node2D.new()
	cont.name = d.get("name", "Texto")
	cont.set_meta("shape_type", d.get("text_kind", "text_title"))
	cont.set_meta("text", d.get("text", ""))
	cont.set_meta("font_size", int(d.get("font_size", 24)))
	if d.has("text_style"): cont.set_meta(TextStyles.META_LINK, String(d["text_style"]))
	if d.has("text_fill_grad"): cont.set_meta("text_fill_grad", _dec_deep(d["text_fill_grad"]))
	if d.has("line_spacing"): cont.set_meta("line_spacing", int(d["line_spacing"]))
	if d.has("letter_spacing"): cont.set_meta("letter_spacing", float(d["letter_spacing"]))
	if d.has("font_family"): cont.set_meta("font_family", String(d["font_family"]))
	if d.has("font_weight"): cont.set_meta("font_weight", int(d["font_weight"]))
	if d.has("font_italic"): cont.set_meta("font_italic", bool(d["font_italic"]))
	if d.has("text_color"): cont.set_meta("text_color", _to_col(d["text_color"]))
	if d.has("text_outline_color"): cont.set_meta("text_outline_color", _to_col(d["text_outline_color"]))
	if d.has("text_outline"): cont.set_meta("text_outline", int(d["text_outline"]))
	if d.has("text_align"): cont.set_meta("text_align", String(d["text_align"]))
	if d.has("text_valign"): cont.set_meta("text_valign", String(d["text_valign"]))
	if d.has("indent_left"): cont.set_meta("indent_left", float(d["indent_left"]))
	if d.has("indent_right"): cont.set_meta("indent_right", float(d["indent_right"]))
	if d.has("indent_first"): cont.set_meta("indent_first", float(d["indent_first"]))
	if d.has("space_before"): cont.set_meta("space_before", float(d["space_before"]))
	if d.has("space_after"): cont.set_meta("space_after", float(d["space_after"]))
	for lk: String in LIST_KEYS:
		if d.has(lk): cont.set_meta(lk, type_convert(d[lk], typeof(LIST_KEYS[lk])))
	if d.has("width"): cont.set_meta("width", d["width"])
	if d.has("height"): cont.set_meta("height", d["height"])
	if d.has("stroke_width"): cont.set_meta("stroke_width", float(d["stroke_width"]))
	if d.has("stroke_color"): cont.set_meta("stroke_color", _to_col(d["stroke_color"]))
	if d.has("columns"): cont.set_meta("columns", int(d["columns"]))
	for tk in ["text_direction", "text_language", "text_orientation"]:
		if d.has(tk): cont.set_meta(tk, String(d[tk]))
	if d.get("ot_features") is Dictionary: cont.set_meta("ot_features", (d["ot_features"] as Dictionary).duplicate())
	if d.has("column_gap"): cont.set_meta("column_gap", float(d["column_gap"]))
	for _fxk in ["letter_proportions", "letter_wave", "letter_tracking_ramp"]:
		if d.get(_fxk) is Dictionary:
			cont.set_meta(_fxk, (d[_fxk] as Dictionary).duplicate(true))
	for _k in ["next_paragraph", "prev_paragraph", "raw_story_text", "frame_id", "next_paragraph_id", "prev_paragraph_id"]:
		if d.has(_k): cont.set_meta(_k, String(d[_k]))
	if d.get("story_runs") is Array:
		cont.set_meta("story_runs", _runs_from_data(d["story_runs"]))
	if d.get("fx") is Array:
		cont.set_meta("effects", _dec_deep(d["fx"]))
	var label := WorldTextLabel.new()
	label.name = "DisplayLabel"
	label.base_font_size = int(d.get("font_size", 24))
	label.text = d.get("text", "")
	label.add_theme_color_override("font_color", _to_col(d.get("text_color", [0, 0, 0, 1])))
	label.add_theme_font_size_override("font_size", int(d.get("font_size", 24)))
	if d.has("line_spacing"):
		label.add_theme_constant_override("line_spacing", int(d["line_spacing"]))
	if d.has("text_outline_color"):
		label.add_theme_color_override("font_outline_color", _to_col(d["text_outline_color"]))
	if d.has("text_outline"):
		label.add_theme_constant_override("outline_size", int(d["text_outline"]))
	if d.has("text_align") and "horizontal_alignment" in label:
		label.horizontal_alignment = {
			"left": HORIZONTAL_ALIGNMENT_LEFT, "center": HORIZONTAL_ALIGNMENT_CENTER,
			"right": HORIZONTAL_ALIGNMENT_RIGHT, "fill": HORIZONTAL_ALIGNMENT_FILL,
		}.get(String(d["text_align"]), HORIZONTAL_ALIGNMENT_LEFT)
	if d.has("text_valign") and "vertical_alignment" in label:
		label.vertical_alignment = {
			"top": VERTICAL_ALIGNMENT_TOP, "middle": VERTICAL_ALIGNMENT_CENTER,
			"bottom": VERTICAL_ALIGNMENT_BOTTOM,
		}.get(String(d["text_valign"]), VERTICAL_ALIGNMENT_TOP)
	cont.add_child(label)
	# Autowrap del párrafo (sin esto, tras recargar, los párrafos salían en
	# una sola línea). El EDITOR en línea (un TextEdit con barras y 3
	# temporizadores, ~60 KB por texto) ya NO se crea al cargar: lo crean las
	# herramientas de texto al empezar a editar (TextCore.ensure_inline_editor).
	if String(cont.get_meta("shape_type", "")) == "text_paragraph" and label is Label \
			and (label as Label).autowrap_mode == TextServer.AUTOWRAP_OFF:
		(label as Label).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if d.has("width") and d.has("height") and label.has_method("set_world_size"):
		label.set_world_size(Vector2(float(d["width"]), float(d["height"])))
	if label.has_method("apply_indent_meta"):
		label.apply_indent_meta()
	# Resuelve la familia guardada (SO o bundled) + tracking vía FontCore.
	if (d.has("font_family") or d.has("font_weight") or d.has("font_italic") or d.has("letter_spacing")) \
			and label.has_method("apply_font_from_meta"):
		label.apply_font_from_meta()
	if d.has("runs") and d["runs"] is Array:
		var _runs := _runs_from_data(d["runs"])
		cont.set_meta("runs", _runs)
		if label.has_method("set_rich_runs"):
			label.set_rich_runs(_runs)
	# Mismo motor de render que al crear el texto (nativo si existe).
	TextCore.ensure_vrt(cont)
	# Efectos del panel Efectos (sombra, contorno…): su nodo de dibujo.
	if cont.has_meta("effects"):
		load("res://script_gdscript/text/text_fx.gd").sync(cont)
	if d.get("fill_pattern") is Dictionary:
		var tfp: Dictionary = d["fill_pattern"]
		_Patterns.apply(cont, String(tfp.get("id", "")), tfp)
	if d.get("stroke_pattern") is Dictionary:
		var tsp: Dictionary = d["stroke_pattern"]
		_Patterns.apply(cont, String(tsp.get("id", "")), tsp, "stroke")
	return cont


## Degradado del trazo (VectorShape y VectorPath).
static func _read_stroke_grad(n: Node, d: Dictionary) -> void:
	if not (d.get("stroke_grad") is Dictionary) or not n.has_method("has_gradient_stroke"):
		return
	n.set("stroke_gradient_type", int(d["stroke_grad"].get("type", 0)))
	n.set("stroke_gradient_angle", float(d["stroke_grad"].get("angle", 0.0)))
	n.set("stroke_gradient", _grad_from_dict(d["stroke_grad"]))

static func _read_style(s: VectorShape, d: Dictionary) -> void:
	if d.get("fill_pattern") is Dictionary:
		var fp: Dictionary = d["fill_pattern"]
		_Patterns.apply(s, String(fp.get("id", "")), fp)
	if d.get("stroke_pattern") is Dictionary:
		var sp2: Dictionary = d["stroke_pattern"]
		_Patterns.apply(s, String(sp2.get("id", "")), sp2, "stroke")
	_load_mesh_fill(s, d)
	s.fill_color = _to_col(d.get("fill", [1, 1, 1, 1]))
	s.stroke_color = _to_col(d.get("stroke", [0, 0, 0, 1]))
	s.stroke_width = d.get("stroke_w", 2.0)
	for k in _SHAPE_STROKE_DEFAULTS:
		if d.has(k) and k in s:
			s.set(k, _stroke_load(k, d[k]))
	for k in ["stroke_profile", "stroke_bias"]:
		if d.has(k) and k in s:
			s.set(k, _arr_to_pv2(d[k]))
	_read_stroke_grad(s, d)
	_read_fill_grad(s, d)
	# Efectos (best-effort): reconstruye efectos desde los datos.
	if d.has("fx") and d["fx"] is Array:
		s.effects = []
		for fd in d["fx"]:
			if fd is Dictionary:
				var ed: Dictionary = fd.duplicate(true)
				if ed.has("color"):
					ed["color"] = _to_col(ed["color"])
				s.effects.append(ed)


# ─────────────────────────────────────────────────────────── helpers
static func _col(c: Color) -> Array: return [c.r, c.g, c.b, c.a]
static func _to_col(a) -> Color:
	if a is Color: return a
	if a is Array and a.size() >= 4: return Color(a[0], a[1], a[2], a[3])
	if a is String and String(a).begins_with("("):
		# «(r, g, b, a)»: colores guardados como texto en documentos antiguos
		var parts := String(a).trim_prefix("(").trim_suffix(")").split(",")
		if parts.size() >= 3:
			return Color(float(parts[0]), float(parts[1]), float(parts[2]), float(parts[3]) if parts.size() > 3 else 1.0)
	if a is String and Color.html_is_valid(String(a)):
		return Color.html(String(a))
	return Color.WHITE
static func _arr_to_v2(a) -> Vector2:
	if a is Vector2: return a
	if a is Array and a.size() >= 2: return Vector2(a[0], a[1])
	return Vector2.ZERO
static func _pv2_to_arr(pv: PackedVector2Array) -> Array:
	var out := []
	for p in pv: out.append([p.x, p.y])
	return out
static func _arr_to_pv2(a) -> PackedVector2Array:
	var out := PackedVector2Array()
	if a is PackedVector2Array: return a
	if a is Array:
		for p in a:
			if p is Array and p.size() >= 2:
				out.append(Vector2(p[0], p[1]))
			elif p is Vector2:
				out.append(p)
	return out
