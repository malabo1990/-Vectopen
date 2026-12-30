extends RefCounted
## Herramientas MCP ampliadas (2026-12-14): API completa, acciones del menú,
## ajustes, complementos y scripts.
##
## Pensadas para gastar POCOS tokens y tocar SOLO lo pedido:
##  · Ids cortos «@Página/Objeto» (también valen «@Objeto» si el nombre es
##    único en la página activa, o rutas absolutas «/root/…»).
##  · Cada herramienta actúa solo sobre `ids`/`paths` y devuelve solo lo
##    cambiado o pedido (sin volcar el documento). Leer/escribir propiedades
##    NO cambia la selección del usuario (se repone al terminar).
##  · Valores compactos: colores «#rrggbb(aa)», vectores [x, y], números
##    redondeados, listas largas resumidas.

const Runner = preload("res://script_gdscript/api/script_runner.gd")
const Library = preload("res://script_gdscript/api/script_library.gd")
const SelectPrefs = preload("res://script_gdscript/tools/move/select_prefs.gd")
const CMA = preload("res://script_gdscript/ui/context_menu_actions.gd")

## Acciones del menú Smart que se pueden lanzar por MCP (ContextMenuActions).
## Fuera: las que abren diálogos (renombrar, exportar, combinar datos…) —
## para eso hay herramientas propias (set_properties name, export_artboard).
## Un test comprueba que todas existen en ContextMenuActions._execute.
const ACTIONS := [
	"copy", "cut", "paste", "duplicate", "delete",
	"bring_to_front", "bring_forward", "send_backward", "send_to_back",
	"flip_h", "flip_v", "rotate_cw", "rotate_ccw",
	"group", "ungroup", "ungroup_all", "make_slice", "to_3d", "outline_stroke",
	"expand_shape_fx", "text_to_curves", "to_bezier", "text_on_path", "release_text_on_path",
	"insert_table", "table_add_row", "table_add_col", "table_delete_row", "table_delete_col",
	"simplify_path", "trim_ends", "make_mask", "release_mask", "make_layout", "release_layout",
	"make_blend", "make_blend_3d", "expand_blend", "make_repeat", "expand_repeat", "release_repeat", "art_random", "expand_art", "art_to_image", "text_in_shape", "release_text_in_shape",
	"universal_text_on_path", "release_universal_text_on_path",
	"envelope_flag", "envelope_arch", "envelope_perspective", "envelope_clear",
	"mat_gold", "mat_chrome", "mat_glass", "mat_wood", "mat_plastic", "mat_neon_animated", "mat_clear",
	"topology_mesh", "topology_toggle_mode", "topology_toggle_symmetry", "topology_clear",
	"cad_auto_constrain", "cad_distance", "cad_equal_size", "cad_symmetry",
	"resp_mobile", "resp_tablet", "resp_a4", "resp_widescreen", "resp_billboard",
	"make_symbol", "detach_symbol", "toggle_visibility", "toggle_lock", "invert_fill_stroke",
	"align_text_left", "align_text_center", "align_text_right",
	"align_left", "align_center_h", "align_right", "align_top", "align_middle", "align_bottom",
	"distribute_horizontal", "distribute_vertical",
	"boolean_union", "boolean_subtract", "boolean_intersect", "boolean_exclude",
	"boolean_flatten", "boolean_release",
]

## Métodos de la API que NO se exponen: piden Callables (no viajan en JSON)
## o abren diálogos de impresión.
const API_BLOCKED := ["register_operator", "unregister_operator", "transaction",
	"print_dialog", "printers", "print_pages"]

const MAX_LIST := 60        # más elementos → se resume la lista
const MAX_TEXT := 600       # textos más largos → se recortan

var srv: Node

func _init(server: Node) -> void:
	srv = server

# ─────────────────────────────────────────────────────────── registro
func tools() -> Dictionary:
	var ids_prop := {"type": "array", "items": {"type": "string"}, "description": "Ids «@Página/Objeto» (por defecto: la selección)"}
	return {
		"find": {
			"description": "Busca objetos por nombre/tipo/texto. Devuelve solo ids (barato).",
			"input_schema": {"type": "object", "properties": {
				"query": {"type": "string", "description": "Parte del nombre o del texto"},
				"kind": {"type": "string", "description": "rectangle, ellipse, star, path, text, group, image…"},
				"artboard_index": {"type": "integer"}, "limit": {"type": "integer"}}},
			"handler": Callable(self, "find"),
		},
		"tree": {
			"description": "Árbol compacto de una página (id, nombre, tipo). depth=1 por defecto; parent para bajar a un grupo.",
			"input_schema": {"type": "object", "properties": {
				"artboard_index": {"type": "integer"}, "parent": {"type": "string"},
				"depth": {"type": "integer"}, "detail": {"type": "boolean", "description": "Añade posición y tamaño"}}},
			"handler": Callable(self, "tree"),
		},
		"get": {
			"description": "Lee SOLO las propiedades pedidas de `ids` (sin cambiar la selección).",
			"input_schema": {"type": "object", "properties": {
				"ids": ids_prop, "props": {"type": "array", "items": {"type": "string"}, "description": "Vacío = todas (caro)"}}},
			"handler": Callable(self, "get_props"),
		},
		"set": {
			"description": "Cambia SOLO estas propiedades de `ids`, en UN paso de deshacer. Convierte el valor al tipo de la propiedad (#hex→color, [x,y]→vector). Devuelve lo aplicado y lo rechazado.",
			"input_schema": {"type": "object", "properties": {
				"ids": ids_prop, "values": {"type": "object", "description": "{propiedad: valor}"}},
				"required": ["values"]},
			"handler": Callable(self, "set_props"),
		},
		"action": {
			"description": "Ejecuta una acción del menú (agrupar, booleana, texto en trazado, 3D, alinear…) sobre `ids`. Sin `id`: lista las acciones (filtro opcional `query`).",
			"input_schema": {"type": "object", "properties": {
				"id": {"type": "string"}, "ids": ids_prop, "query": {"type": "string"}}},
			"handler": Callable(self, "action"),
		},
		"api": {
			"description": "Llama a la API de scripts de Vectopen: api(method, args). Objetos como «@id», colores «#hex», vectores [x,y]. Sin `method`: referencia (filtro `query`).",
			"input_schema": {"type": "object", "properties": {
				"method": {"type": "string"}, "args": {"type": "array"}, "query": {"type": "string"}}},
			"handler": Callable(self, "api_call"),
		},
		"settings": {
			"description": "Ajustes de la app (modo de interfaz, tema, idioma, rejilla, imán, cursor, autoguardado…). Sin `values`: lee (keys opcional, describe=true da valores válidos). Con `values`: cambia solo esos.",
			"input_schema": {"type": "object", "properties": {
				"keys": {"type": "array", "items": {"type": "string"}},
				"values": {"type": "object"}, "describe": {"type": "boolean"}}},
			"handler": Callable(self, "settings"),
		},
		"addons": {
			"description": "Complementos: list | enable | disable | reload (id).",
			"input_schema": {"type": "object", "properties": {
				"op": {"type": "string", "enum": ["list", "enable", "disable", "reload"]},
				"id": {"type": "string"}}},
			"handler": Callable(self, "addons"),
		},
		"script": {
			"description": "Scripts (pestaña Script): list | run (code o name). run necesita «Permitir scripts» en Preferencias › Integraciones IA. Todo el script = un paso de deshacer; si falla, no cambia nada.",
			"input_schema": {"type": "object", "properties": {
				"op": {"type": "string", "enum": ["list", "run"]},
				"code": {"type": "string", "description": "GDScript con func run(): (usa api.…)"},
				"name": {"type": "string", "description": "Script guardado"}}},
			"handler": Callable(self, "script"),
		},
	}

# ─────────────────────────────────────────────────────────── ids
func _tree() -> SceneTree:
	return srv.get_tree()

func _api() -> VectopenAPI:
	var pm := srv.get_node_or_null("/root/PluginManager")
	return pm.api if pm and "api" in pm else null

func _artboards() -> Array:
	var mgr = srv._artboard_manager()
	return mgr.all_artboards() if mgr else []

func _artboard_of(n: Node) -> Node:
	for ab in _artboards():
		if ab == n or ab.is_ancestor_of(n):
			return ab
	return null

## «@Página/ruta/al/objeto» (o ruta absoluta si no está en una página).
func id_of(n: Node) -> String:
	if not is_instance_valid(n):
		return ""
	var ab := _artboard_of(n)
	if ab == null:
		return "@" + String(n.get_path())
	if ab == n:
		return "@" + String(ab.name)
	return "@%s/%s" % [ab.name, ab.get_path_to(n)]

func resolve(id_or_path) -> Node:
	var s := String(id_or_path).strip_edges()
	if s.begins_with("@"):
		s = s.substr(1)
	if s == "":
		return null
	if s.begins_with("/"):
		return _tree().root.get_node_or_null(s)
	var head := s.get_slice("/", 0)
	var rest := s.substr(head.length() + 1) if s.contains("/") else ""
	for ab in _artboards():
		if String(ab.name) == head:
			return ab if rest == "" else ab.get_node_or_null(rest)
	# Solo un nombre: el objeto con ese nombre en la página activa.
	var api := _api()
	if api and not s.contains("/"):
		return api.find(s)
	return null

func resolve_many(ids) -> Array:
	var out: Array = []
	if ids is String:
		ids = [ids]
	if not (ids is Array):
		return out
	for i in ids:
		var n := resolve(i)
		if n and not out.has(n):
			out.append(n)
	return out

## Objetivos: `ids` si vienen; si no, la selección actual.
func _targets(args: Dictionary) -> Array:
	if args.has("ids") or args.has("paths"):
		return resolve_many(args.get("ids", args.get("paths", [])))
	var sm = srv._selection_manager()
	return (sm.get_selected() as Array).duplicate() if sm else []

## Ejecuta `fn` con `nodes` seleccionados y repone la selección del usuario.
func _with_selection(nodes: Array, fn: Callable, restore: bool = true):
	var sm = srv._selection_manager()
	var before: Array = (sm.get_selected() as Array).duplicate() if sm else []
	if sm:
		sm.set_selection(nodes)
	var r = await fn.call()
	if restore and sm:
		var keep := before.filter(func(n): return is_instance_valid(n) and n.is_inside_tree())
		if keep.is_empty():
			sm.clear()
		else:
			sm.set_selection(keep)
	return r

# ─────────────────────────────────────────────────────────── valores
## Valor → JSON compacto (colores hex, vectores [x,y], nodos @id).
func ser(v, depth: int = 0):
	if depth > 4:
		return str(v).left(80)
	match typeof(v):
		TYPE_FLOAT:
			return snappedf(v, 0.001)
		TYPE_COLOR:
			return "#" + (v as Color).to_html((v as Color).a < 1.0)
		TYPE_VECTOR2, TYPE_VECTOR2I:
			return [snappedf(v.x, 0.01), snappedf(v.y, 0.01)]
		TYPE_VECTOR3, TYPE_VECTOR3I:
			return [snappedf(v.x, 0.01), snappedf(v.y, 0.01), snappedf(v.z, 0.01)]
		TYPE_RECT2, TYPE_RECT2I:
			return [snappedf(v.position.x, 0.01), snappedf(v.position.y, 0.01), snappedf(v.size.x, 0.01), snappedf(v.size.y, 0.01)]
		TYPE_STRING, TYPE_STRING_NAME, TYPE_NODE_PATH:
			var s := String(v)
			return s if s.length() <= MAX_TEXT else s.left(MAX_TEXT) + "…(%d)" % s.length()
		TYPE_OBJECT:
			if v is Node and is_instance_valid(v):
				return id_of(v)
			if v is Resource:
				return (v as Resource).resource_path if (v as Resource).resource_path != "" else v.get_class()
			return null
		TYPE_DICTIONARY:
			var d := {}
			for k in v:
				d[String(k)] = ser(v[k], depth + 1)
			return d
		TYPE_ARRAY, TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, \
				TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY, TYPE_PACKED_STRING_ARRAY, TYPE_PACKED_COLOR_ARRAY:
			var arr: Array = Array(v)
			if arr.size() > MAX_LIST:
				return {"n": arr.size(), "first": arr.slice(0, 10).map(func(x): return ser(x, depth + 1))}
			return arr.map(func(x): return ser(x, depth + 1))
	return v

## JSON → valor del TIPO de `like` (el valor actual) o del tipo declarado.
func coerce(value, like = null, type_hint: int = TYPE_NIL, name_hint: String = ""):
	var t := typeof(like) if like != null else type_hint
	if value is String and String(value).begins_with("@"):
		var n := resolve(value)
		if n:
			return n
	if value is Array and (value as Array).size() > 0 and (value as Array).all(func(x): return x is String and String(x).begins_with("@")):
		return resolve_many(value)
	match t:
		TYPE_COLOR:
			if value is String:
				return Color.html(String(value)) if Color.html_is_valid(String(value)) else Color.from_string(String(value), Color.BLACK)
			if value is Array and (value as Array).size() >= 3:
				return Color(float(value[0]), float(value[1]), float(value[2]), float(value[3]) if value.size() > 3 else 1.0)
		TYPE_FLOAT:
			if value is int or value is float or value is String:
				return float(value)
		TYPE_INT:
			if value is int or value is float or value is String:
				return int(value)
		TYPE_BOOL:
			if value is String:
				return String(value).to_lower() in ["1", "true", "sí", "si", "yes", "on"]
			return bool(value)
		TYPE_VECTOR2:
			if value is Array and (value as Array).size() >= 2:
				return Vector2(float(value[0]), float(value[1]))
		TYPE_VECTOR3:
			if value is Array and (value as Array).size() >= 3:
				return Vector3(float(value[0]), float(value[1]), float(value[2]))
		TYPE_RECT2:
			if value is Array and (value as Array).size() >= 4:
				return Rect2(float(value[0]), float(value[1]), float(value[2]), float(value[3]))
		TYPE_STRING:
			return String(value)
	# Sin tipo: «#hex» en un parámetro de color → Color.
	if value is String and name_hint.to_lower().contains("color") and Color.html_is_valid(String(value)):
		return Color.html(String(value))
	return value

# ─────────────────────────────────────────────────────────── find / tree
func find(args: Dictionary) -> Dictionary:
	var api := _api()
	if api == null:
		return srv._err("Vectopen no está listo.")
	var ab: Node = srv._active_artboard(int(args.get("artboard_index", -1)))
	var q := String(args.get("query", "")).to_lower()
	var kind := String(args.get("kind", ""))
	var limit := int(args.get("limit", 50))
	var out := []
	for n in api.shapes(ab, true):
		if kind != "" and api.kind_of(n) != kind:
			continue
		if q != "":
			var hay := String(n.name).to_lower().contains(q) or String(n.get_meta("text", "")).to_lower().contains(q)
			if not hay:
				continue
		out.append(id_of(n))
		if out.size() >= limit:
			break
	return {"ids": out}

func tree(args: Dictionary) -> Dictionary:
	var api := _api()
	if api == null:
		return srv._err("Vectopen no está listo.")
	var parent: Node = resolve(args["parent"]) if args.has("parent") else srv._active_artboard(int(args.get("artboard_index", -1)))
	if parent == null:
		return srv._err("Página u objeto no encontrado.")
	return {"id": id_of(parent), "children": _tree_level(api, parent, maxi(1, int(args.get("depth", 1))), bool(args.get("detail", false)))}

func _tree_level(api: VectopenAPI, parent: Node, depth: int, detail: bool) -> Array:
	var out := []
	for n in api.shapes(parent, false):
		var e := {"id": id_of(n), "t": api.kind_of(n)}
		if detail:
			var p = api.get_position(n) if api.has_method("get_position") else null
			if p != null:
				e["pos"] = ser(p)
			var w = api.get_prop(n, "width")
			var h = api.get_prop(n, "height")
			if w != null and h != null:
				e["size"] = [snappedf(float(w), 0.01), snappedf(float(h), 0.01)]
			if "visible" in n and not n.visible:
				e["hidden"] = true
		var kids: Array = api.shapes(n, false)
		if not kids.is_empty():
			if depth > 1:
				e["children"] = _tree_level(api, n, depth - 1, detail)
			else:
				e["n_children"] = kids.size()
		out.append(e)
	return out

# ─────────────────────────────────────────────────────────── get / set
func get_props(args: Dictionary) -> Dictionary:
	var nodes := _targets(args)
	if nodes.is_empty():
		return srv._err("Sin objetos: pasa `ids` o selecciona algo.")
	var want: Array = args.get("props", [])
	var ic: Node = srv.get_node("/root/InspectorCore")
	var out := {}
	for n in nodes:
		var d := {}
		var names: Array = want if not want.is_empty() else ic._props_for(n).keys()
		for p in names:
			if not (String(p) in ic.PROPS):
				continue
			var v = ic._read(n, String(p))
			if v != null:
				d[String(p)] = ser(v)
		out[id_of(n)] = d
	return out

func set_props(args: Dictionary):
	var nodes := _targets(args)
	if nodes.is_empty():
		return srv._err("Sin objetos: pasa `ids` o selecciona algo.")
	var values: Dictionary = args.get("values", {})
	if values.is_empty():
		return srv._err("`values` vacío.")
	var ic: Node = srv.get_node("/root/InspectorCore")
	var typed := {}
	var skipped := {}
	for p in values:
		var prop := String(p)
		if not (prop in ic.PROPS):
			skipped[prop] = "desconocida"
			continue
		var cur = ic._read(nodes[0], prop)
		if cur == null:
			skipped[prop] = "no aplica a este objeto"
			continue
		typed[prop] = coerce(values[p], cur, TYPE_NIL, prop)
	if not typed.is_empty():
		await _with_selection(nodes, func():
			if typed.size() == 1:
				ic.apply(typed.keys()[0], typed.values()[0])
			else:
				ic.apply_multi(typed, "MCP · " + ", ".join(typed.keys())))
	var out := {"set": typed.keys(), "n": nodes.size()}
	if not skipped.is_empty():
		out["skipped"] = skipped
	return out

# ─────────────────────────────────────────────────────────── acciones
func action(args: Dictionary):
	var id := String(args.get("id", ""))
	if id == "":
		var q := String(args.get("query", "")).to_lower()
		return {"actions": ACTIONS.filter(func(a): return q == "" or String(a).contains(q))}
	if not (id in ACTIONS):
		return srv._err("Acción desconocida: %s (usa action sin id para listarlas)." % id)
	var nodes := _targets(args)
	if (args.has("ids") or args.has("paths")) and nodes.is_empty():
		return srv._err("Ningún id resolvió a un objeto.")
	var sm = srv._selection_manager()
	if sm:
		if nodes.is_empty():
			sm.clear()
		else:
			sm.set_selection(nodes)
	await _tree().process_frame
	CMA.execute(id, srv)
	for i in 3:
		await _tree().process_frame
	# Resultado: la selección que deja la acción (p. ej. el grupo nuevo).
	var after: Array = sm.get_selected() if sm else []
	return {"done": id, "selection": after.map(func(n): return id_of(n))}

# ─────────────────────────────────────────────────────────── API
func api_call(args: Dictionary):
	var api := _api()
	if api == null:
		return srv._err("Vectopen no está listo.")
	var m := String(args.get("method", ""))
	if m == "":
		var q := String(args.get("query", "")).to_lower()
		var lines := []
		for e in VectopenAPI.REFERENCE:
			var meth := VectopenAPI.reference_method(e)
			if meth in API_BLOCKED:
				continue
			var line := "%s — %s" % [e[1], e[2]]
			if q == "" or line.to_lower().contains(q) or String(e[0]).to_lower().contains(q):
				lines.append(line)
		return {"methods": lines}
	if m in API_BLOCKED or m.begins_with("_") or not api.has_method(m):
		return srv._err("Método no disponible: %s" % m)
	var info := {}
	for mi in api.get_method_list():
		if String(mi["name"]) == m:
			info = mi
			break
	var raw: Array = args.get("args", [])
	var decl: Array = info.get("args", [])
	if raw.size() > decl.size():
		return srv._err("%s acepta %d argumentos." % [m, decl.size()])
	var call_args := []
	for i in raw.size():
		var d: Dictionary = decl[i]
		var v = coerce(raw[i], null, int(d.get("type", TYPE_NIL)), String(d.get("name", "")))
		if int(d.get("type", TYPE_NIL)) == TYPE_OBJECT and v is String:
			return srv._err("Argumento %d («%s»): objeto «%s» no encontrado." % [i + 1, d.get("name", ""), raw[i]])
		call_args.append(v)
	var result = await Callable(api, m).callv(call_args)
	return {"result": ser(result)}

# ─────────────────────────────────────────────────────────── ajustes
func _setting_defs() -> Dictionary:
	var gui := srv.get_node_or_null("/root/GlobalUI")
	var tm := srv.get_node_or_null("/root/ThemeManager")
	var lm := srv.get_node_or_null("/root/LanguageManager")
	var snap := srv.get_node_or_null("/root/SnapManager")
	var cur := srv.get_node_or_null("/root/SmartCursor")
	var save := srv.get_node_or_null("/root/SaveManager")
	var draw := srv.get_node_or_null("/root/DrawPreferences")
	var d := {}
	if gui:
		d["ui_mode"] = [func(): return gui.get_ui_mode(), func(v): gui.set_ui_mode(String(v)), ["smart", "modern", "professional"]]
		d["layout_mirrored"] = [func(): return gui.is_layout_mirrored(), func(v): gui.set_layout_mirrored(bool(v)), "bool"]
		d["smart_panel_side"] = [func(): return gui.get_smart_panel_side(), func(v): gui.set_smart_panel_side(String(v)), Array(gui.VALID_PANEL_SIDES)]
		d["smart_bar_position"] = [func(): return gui.get_smart_bar_position(), func(v): gui.set_smart_bar_position(String(v)), Array(gui.VALID_SMART_POSITIONS)]
	if tm:
		var themes: Dictionary = tm.get_script().get_script_constant_map().get("THEMES", {})
		d["theme"] = [func(): return tm.current_mode, func(v): tm.set_mode(String(v)), themes.keys() if not themes.is_empty() else "string"]
	if lm:
		d["language"] = [func(): return lm.current_locale, func(v): lm.set_locale(String(v)), lm.get_locale_list() if lm.has_method("get_locale_list") else "string"]
	if snap:
		d["grid"] = [func(): return snap.grid_enabled, func(v): snap.set_grid_enabled(bool(v)), "bool"]
		d["grid_size"] = [func(): return snap.grid_size, func(v): snap.set_grid_size(float(v)), "number"]
		d["snap_objects"] = [func(): return snap.snap_to_objects, func(v): snap.set_snap_to_objects(bool(v)), "bool"]
		d["snap_center"] = [func(): return snap.snap_to_center, func(v): snap.set_snap_to_center(bool(v)), "bool"]
		d["snap_guides"] = [func(): return snap.snap_to_guides, func(v): snap.set_snap_to_guides(bool(v)), "bool"]
	if cur:
		d["modern_cursor"] = [func(): return cur.modern_enabled, func(v): cur.set_modern_enabled(bool(v)), "bool"]
		d["cursor_scale"] = [func(): return cur.cursor_scale, func(v): cur.set_cursor_scale(float(v)), "0.75–3.0"]
	if save:
		d["autosave"] = [func(): return save.autosave_enabled, func(v): save.set_autosave(bool(v)), "bool"]
		d["undo_steps"] = [func(): return save.undo_steps, func(v): save.set_undo_steps(int(v)), "10–5000"]
	d["deep_select"] = [func(): return SelectPrefs.deep_select(), func(v): SelectPrefs.set_deep_select(bool(v)), "bool"]
	if draw:
		d["default_fill"] = [func(): return draw.fill_color, func(v): draw.fill_color = coerce(v, Color()), "#hex"]
		d["default_stroke"] = [func(): return draw.stroke_color, func(v): draw.stroke_color = coerce(v, Color()), "#hex"]
		d["default_text_color"] = [func(): return draw.text_color, func(v): draw.text_color = coerce(v, Color()), "#hex"]
		d["default_text_size"] = [func(): return draw.text_size, func(v): draw.text_size = int(v), "number"]
	return d

func settings(args: Dictionary) -> Dictionary:
	var defs := _setting_defs()
	var values: Dictionary = args.get("values", {})
	if not values.is_empty():
		var changed := {}
		var bad := {}
		for k in values:
			if not defs.has(String(k)):
				bad[String(k)] = "desconocido"
				continue
			var allowed = defs[k][2]
			if allowed is Array and not (allowed as Array).has(values[k]):
				bad[String(k)] = "válidos: %s" % ", ".join(PackedStringArray((allowed as Array).map(func(x): return str(x))))
				continue
			(defs[k][1] as Callable).call(values[k])
			changed[String(k)] = ser((defs[k][0] as Callable).call())
		var out := {"changed": changed}
		if not bad.is_empty():
			out["rejected"] = bad
		return out
	var keys: Array = args.get("keys", [])
	var out := {}
	for k in defs:
		if keys.is_empty() or keys.has(k):
			out[k] = ser((defs[k][0] as Callable).call())
	if bool(args.get("describe", false)):
		var hints := {}
		for k in out:
			hints[k] = ser(defs[k][2])
		return {"values": out, "allowed": hints}
	return out

# ─────────────────────────────────────────────────────────── complementos
func addons(args: Dictionary) -> Dictionary:
	var pm := srv.get_node_or_null("/root/PluginManager")
	if pm == null:
		return srv._err("PluginManager no disponible.")
	var op := String(args.get("op", "list"))
	var id := String(args.get("id", ""))
	match op:
		"list":
			var out := []
			for a in pm.list_addons():
				var e := {"id": a["id"], "name": a["name"], "on": bool(a["enabled"])}
				if String(a.get("error", "")) != "":
					e["error"] = String(a["error"])
				out.append(e)
			return {"addons": out}
		"enable", "disable", "reload":
			if pm.get_info(id).is_empty():
				return srv._err("Complemento desconocido: %s" % id)
			var err := ""
			if op == "enable":
				err = String(pm.enable(id))
			elif op == "disable":
				pm.disable(id)
			else:
				err = String(pm.reload(id))
			if err != "":
				return srv._err(err)
			return {"id": id, "on": pm.is_enabled(id)}
	return srv._err("op debe ser list, enable, disable o reload.")

# ─────────────────────────────────────────────────────────── scripts
func script(args: Dictionary):
	var op := String(args.get("op", "list"))
	if op == "list":
		return {"scripts": Library.list().map(func(e): return e["name"])}
	if op != "run":
		return srv._err("op debe ser list o run.")
	if not srv.scripts_allowed():
		return srv._err("Ejecutar scripts por MCP está desactivado. Actívalo en Preferencias › Integraciones IA › «Permitir scripts».")
	var api := _api()
	if api == null:
		return srv._err("Vectopen no está listo.")
	var code := String(args.get("code", ""))
	var nm := String(args.get("name", ""))
	if code == "" and nm != "":
		for e in Library.list():
			if String(e["name"]) == nm:
				code = Library.load_code(String(e["path"]))
				break
		if code == "":
			return srv._err("Script no encontrado: %s" % nm)
	if code.strip_edges() == "":
		return srv._err("Falta `code` o `name`.")
	var res: Dictionary = await Runner.run(code, api, "MCP · Script%s" % ((": " + nm) if nm != "" else ""))
	var out := {"ok": bool(res.get("ok", false)), "ms": snappedf(float(res.get("ms", 0.0)), 0.1)}
	var lines: PackedStringArray = res.get("output", PackedStringArray())
	if not lines.is_empty():
		out["output"] = ser(Array(lines).slice(-40))
	if not (res.get("errors", []) as Array).is_empty():
		out["errors"] = (res["errors"] as Array).map(func(e): return "L%d: %s" % [int(e["line"]), String(e["msg"])])
	if res.get("result") != null:
		out["result"] = ser(res["result"])
	return out
