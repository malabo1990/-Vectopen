# =============================================================================
# RUTA: res://script_gdscript/shapes/filter_fx.gd
# FILTROS de la pestaña "Filtros" (panel Efectos): cristal esmerilado, grano,
# duotono, neón, aberración cromática, glitch, semitono y pixelado.
#
# Funcionan sobre el RENDER REAL de cualquier objeto (figura, texto, imagen,
# grupo), sin tocar su dibujo: un nodo controlador ("FilterFx") cuelga en el
# servidor de render el canvas item del objeto de un "host" propio
# (mismo padre y mismo orden de dibujo):
#
#   padre ─ host ─┬─ cristal   (detrás: copia del fondo + desenfoque, opcional)
#                 └─ grupo     (canvas group + filter_fx.gdshader, opcional)
#                      └─ objeto (su canvas item, con sus hijos y efectos)
#
# El árbol de escena no cambia (selección, capas, guardado intactos). Los
# parámetros viven en el meta "filters" (Array de Dictionary), igual que
# "effects": deshacer y guardar van por InspectorCore / el serializador.
# =============================================================================
extends Node

const NAME := "FilterFx"
const FX_SHADER := "res://shaders/filter_fx.gdshader"
const FilterStack = preload("res://script_gdscript/shapes/filter_stack.gd")
const GLASS_SHADER := "res://shaders/filter_glass.gdshader"

const ORDER := ["glass", "neon", "duotone", "grain", "chromatic", "glitch", "halftone", "pixelate"]

const LABELS := {
	"glass": "Frosted Glass",
	"grain": "Grain",
	"duotone": "Duotone",
	"neon": "Neon",
	"chromatic": "Chromatic Aberration",
	"glitch": "Glitch",
	"halftone": "Halftone",
	"pixelate": "Pixelate",
}

const DEFAULTS := {
	"glass": {"blur": 16.0, "tint": Color(1, 1, 1, 1), "tint_amount": 20.0, "frost": 12.0, "saturation": 120.0},
	"grain": {"amount": 30.0, "size": 1.0, "mono": true},
	"duotone": {"dark": Color(0.12, 0.05, 0.38, 1), "light": Color(1.0, 0.62, 0.36, 1), "mix": 100.0},
	"neon": {"color": Color(0.15, 1.0, 0.85, 1), "radius": 12.0, "intensity": 120.0, "tint": 70.0},
	"chromatic": {"amount": 3.0, "angle": 0.0},
	"glitch": {"amount": 35.0, "shift": 10.0, "band": 6.0, "seed": 1.0},
	"halftone": {"cell": 8.0, "angle": 45.0, "scale": 100.0},
	"pixelate": {"size": 8.0},
}

## Filtros que necesitan el canvas group (todos menos el cristal).
const PIXEL_TYPES := ["grain", "duotone", "neon", "chromatic", "glitch", "halftone", "pixelate"]

var shape: Node2D = null
var _host := RID()
var _group := RID()
var _glass := RID()
var _mat: ShaderMaterial = null
var _glass_mat: ShaderMaterial = null
var _fx_ref = null
var _sig := ""
var _active: Dictionary = {}       # tipo -> dict del filtro activo
## «Aún sin poner»: con la identidad, un objeto en el origen a escala 1 (el texto
## en curva al exportar) no llegaba a crear su grupo y salía sin filtro.
const NO_XF := Transform2D(Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)
var _l2s := NO_XF
var _idx := -1
var _vis := true
var _mod := Color.WHITE
var _margin := -1.0
var _mips := false
var _glass_dirty := true
var _glass_xf := Transform2D()
var _polys_ref = null
var _stack: Dictionary = {}       # FilterStack.pack() de los filtros nuevos
var _rect_dirty := true
## Modo ligero (PerformanceManager): mientras se arrastra o hace zoom, los
## filtros se quitan y el objeto se ve tal cual; al soltar vuelven.
static var suspended := false
var _susp := false

# ── SHADER DEL USUARIO (pestaña Shader) ──────────────────────────────────────
# Capa opcional por encima de los filtros: host → [shader del usuario] →
# [filtros] → objeto. Meta "custom_shader" = {name, code, params, margin,
# enabled}. El código es un canvas_item de Godot que lee el render del objeto
# con un sampler hint_screen_texture (como los filtros).
var _cgroup := RID()
var _cmat: ShaderMaterial = null
var _ccode := ""
var _cs_ref = null
var _cmargin := -1.0
static var _shader_cache: Dictionary = {}   # código -> Shader

# ── API ─────────────────────────────────────────────────────────────────────
## Crea / actualiza / quita los filtros del objeto según su meta "filters".
static func sync(s: Node) -> void:
	if not (s is CanvasItem) or not is_instance_valid(s):
		return
	_LayerFx().sync_own(s)   # sombra y contorno: los suyos o los del pase
	var node = s.get_node_or_null(NAME)
	if enabled_filters(s).is_empty() and get_custom(s).is_empty() and _Look.effects(s).is_empty():
		if node:
			node.uninstall()
			# Fuera del árbol YA (ver TextFx.sync): un sync en el mismo frame no
			# debe reutilizar un nodo moribundo.
			s.remove_child(node)
			node.queue_free()
		return
	if node == null:
		node = load("res://script_gdscript/shapes/filter_fx.gd").new()
		node.name = NAME
		node.shape = s
		s.add_child(node)
	node.refresh(true)

const _Look = preload("res://script_gdscript/shapes/group_look.gd")
static func _LayerFx() -> GDScript:
	return load("res://script_gdscript/shapes/layer_fx.gd")
var _look := {}          # efectos de apariencia del grupo o la imagen
var _look_ref = null
var _look_live := false  # con «Luz de la escena»: sigue a la luz

static func canonical(t: String) -> String:
	var n := t.to_lower().strip_edges().replace(" ", "_")
	if FilterStack.DEFS.has(n):
		return n
	match n:
		"chromatic_aberration", "aberracion_cromatica", "aberración_cromática": return "chromatic"
		"cristal", "cristal_esmerilado", "frosted_glass", "backdrop_blur": return "glass"
		"grano", "noise": return "grain"
		"duotono": return "duotone"
		"neón": return "neon"
		"semitono": return "halftone"
		"pixelado", "pixelar", "mosaic": return "pixelate"
	return n

static func make(t: String) -> Dictionary:
	var c := canonical(t)
	var src: Dictionary = FilterStack.DEFS[c]["def"] if FilterStack.DEFS.has(c) else DEFAULTS.get(c, {})
	var d: Dictionary = src.duplicate(true)
	d["type"] = c
	d["enabled"] = true
	return d

static func get_filters(s: Node) -> Array:
	var raw = s.get_meta("filters", []) if s.has_meta("filters") else []
	return raw if raw is Array else []

## Shader del usuario activo ({} si no hay o está desactivado).
static func get_custom(s: Node) -> Dictionary:
	var c = s.get_meta("custom_shader", null) if s.has_meta("custom_shader") else null
	if c is Dictionary and bool(c.get("enabled", true)) and String(c.get("code", "")).strip_edges() != "":
		return c
	return {}

static func shader_for(code: String) -> Shader:
	if _shader_cache.has(code):
		return _shader_cache[code]
	if _shader_cache.size() > 64:
		_shader_cache.clear()
	var sh := Shader.new()
	sh.code = code
	_shader_cache[code] = sh
	return sh

## FILTRO + SHADER del usuario en UNA pasada. Un grupo de render dentro de otro
## no se pinta (salía un rectángulo de color): el código del filtro pasa a ser
## una función y el shader lee de ella lo que antes leía del render del objeto.
const MERGED := "vfx_"
static var _filter_part := ""

static func _filter_code() -> String:
	if _filter_part != "":
		return _filter_part
	var c: String = (load(FX_SHADER) as Shader).code
	var inc := RegEx.create_from_string("#include\\s+\"([^\"]+)\"")
	for m in inc.search_all(c):
		c = c.replace(m.get_string(), (load(m.get_string(1)) as ShaderInclude).code)
	c = RegEx.create_from_string("//[^\\n]*").sub(c, "", true)
	c = RegEx.create_from_string("(?m)^\\s*(shader_type|render_mode)[^;]*;").sub(c, "", true)
	c = c.replace("void fragment()", "vec4 pixel(vec2 V_UV, vec2 V_PX)").replace("SCREEN_UV", "V_UV").replace("SCREEN_PIXEL_SIZE", "V_PX")
	c = RegEx.create_from_string("\\bCOLOR\\s*=").sub(c, "return ", true)
	# nombres propios, para no chocar con los del shader del usuario
	var names := {}
	for m in RegEx.create_from_string("(?m)^(?:uniform\\s+)?(?:float|int|bool|vec[234]|sampler2D)\\s+(\\w+)").search_all(c):
		names[m.get_string(1)] = true
	for n in names:
		c = RegEx.create_from_string("\\b" + String(n) + "\\b").sub(c, MERGED + String(n), true)
	c += "\nvec4 vfx_read(vec2 uv) {\n\tvec4 c = vfx_pixel(uv, 1.0 / vec2(textureSize(vfx_st, 0)));\n\treturn vec4(c.rgb * c.a, c.a);\n}\n"
	_filter_part = c
	return c

static func merged_code(code: String) -> String:
	var c := RegEx.create_from_string("//[^\\n]*").sub(code, "", true)
	c = RegEx.create_from_string("(?s)/\\*.*?\\*/").sub(c, "", true)
	for m in RegEx.create_from_string("uniform\\s+sampler2D\\s+(\\w+)\\s*:[^;]*hint_screen_texture[^;]*;").search_all(c):
		c = _read_filtered(c, m.get_string(1))
	var at := 0
	for m in RegEx.create_from_string("\\b(shader_type|render_mode)\\b[^;]*;").search_all(c):
		at = maxi(at, m.get_end())
	return c.insert(at, "\n" + _filter_code())

## texture(nombre, uv) / textureLod(nombre, uv, n) → vfx_read(uv)
static func _read_filtered(c: String, nm: String) -> String:
	var re := RegEx.create_from_string("\\btexture(?:Lod)?\\s*\\(\\s*" + nm + "\\s*,")
	var from := 0
	while true:
		var m := re.search(c, from)
		if m == null:
			return c
		var depth := 0
		var cut := -1
		var i := m.get_end()
		while i < c.length():
			var ch := c[i]
			if ch == "(" or ch == "[":
				depth += 1
			elif ch == ")" or ch == "]":
				if depth == 0:
					break
				depth -= 1
			elif ch == "," and depth == 0 and cut < 0:
				cut = i
			i += 1
		if i >= c.length():
			return c   # código a medias
		var uv := c.substr(m.get_end(), (cut if cut >= 0 else i) - m.get_end())
		c = c.substr(0, m.get_start()) + "vfx_read(" + uv + ")" + c.substr(i + 1)
		from = m.get_start() + 9
	return c

## Parámetro del filtro (también en el material unido, con su prefijo).
func _fp(k: String, v: Variant) -> void:
	if _mat:
		_mat.set_shader_parameter(k, v)
	if _merged and _cmat:
		_cmat.set_shader_parameter(MERGED + k, v)
var _merged := false

static func enabled_filters(s: Node) -> Array:
	var out: Array = []
	for f in get_filters(s):
		if f is Dictionary and bool(f.get("enabled", true)) and is_known(String(f.get("type", ""))):
			out.append(f)
	return out

static func is_known(t: String) -> bool:
	var c := canonical(t)
	return DEFAULTS.has(c) or FilterStack.DEFS.has(c)

## Etiqueta en inglés (el panel la traduce) de cualquier filtro.
static func label_of(t: String) -> String:
	var c := canonical(t)
	if FilterStack.DEFS.has(c):
		return String(FilterStack.DEFS[c]["label"])
	return String(LABELS.get(c, c))

## Valor por defecto de un parámetro de cualquier filtro.
static func default_of(t: String, key: String) -> Variant:
	var c := canonical(t)
	if FilterStack.DEFS.has(c):
		return (FilterStack.DEFS[c]["def"] as Dictionary).get(key)
	return (DEFAULTS.get(c, {}) as Dictionary).get(key)

static func _num(f: Dictionary, k: String, t: String) -> float:
	return float(f.get(k, DEFAULTS[t].get(k, 0.0)))

static func _col(v, def: Color) -> Color:
	if v is Color:
		return v
	if v is String:
		return Color.from_string(v, def)
	if v is Array and v.size() >= 3:
		return Color(float(v[0]), float(v[1]), float(v[2]), float(v[3]) if v.size() > 3 else 1.0)
	return def

# ── ciclo ───────────────────────────────────────────────────────────────────
func _notification(what: int) -> void:
	match what:
		NOTIFICATION_ENTER_TREE:
			shape = get_parent() as Node2D
			for c in get_children():   # restos en una copia
				if String(c.name).begins_with("FilterOffscreen"):
					c.queue_free()
			# Al re-entrar (reordenar en capas, agrupar…) Godot ya volvió a
			# colgar el canvas item del objeto de su padre: se reinstala.
			_install()
			refresh(true)
		NOTIFICATION_EXIT_TREE:
			uninstall()

## Dormido: al objeto lo sustituye su imagen (object_snapshots.gd). Suelta sus
## grupos e imágenes de la GPU hasta que se vuelve a dibujar de verdad.
var _asleep := false

func set_asleep(on: bool) -> void:
	if _asleep == on:
		return
	_asleep = on
	set_process(not on)
	if on:
		uninstall()
	else:
		_install()
		refresh(true)

func _process(_dt: float) -> void:
	_tick += 1
	if _waiting:
		_install()
		if _waiting:
			return
		refresh(true)
	if is_instance_valid(shape) and _host.is_valid():
		# recién puesto (abrir, pegar, copia para una imagen), enseguida: sus hijos
		# y su máscara llegan después que él
		if _tick % 8 == 0 or (_clip_dirty and _tick < 5):
			_outer_need = _inside_group()
			if _clip_dirty:
				_clip_dirty = false
				_clip_inside = _find_clip_inside()
				_box_dirty = true
		if (_inner != null) != (_filtering() and (_is_clip(shape) or _clip_inside)) or (_outer != null) != (_filtering() and _outer_need):
			_layout()
			_l2s = NO_XF
			_margin = -1.0
	refresh(false)

# ── imágenes aparte (filter_offscreen.gd) ───────────────────────────────────
const _Off = preload("res://script_gdscript/shapes/filter_offscreen.gd")
var _inner = null              # la máscara, ya recortada
var _outer = null              # el resultado del filtro, si vive dentro de otra máscara o filtro
var _outer_need := false
var _clip_inside := false      # grupo con filtro que contiene una máscara
var _guests := {}              # piezas hermanas de la máscara (borde, sombra): id -> nodo
var _tick := 0
var _box := Rect2()
var _box_dirty := true

static func _is_clip(n: Node) -> bool:
	return n is CanvasItem and int((n as CanvasItem).clip_children) != CanvasItem.CLIP_CHILDREN_DISABLED

func _filtering() -> bool:
	return _group.is_valid() or _cgroup.is_valid()

func _inside_group() -> bool:
	var n := shape.get_parent()
	while n is CanvasItem and not ("artboard_size" in n):
		if _is_clip(n) or n is CanvasGroup:
			return true
		var f := n.get_node_or_null(NAME)
		if f and f._filtering():
			return true
		n = n.get_parent()
	return false

func _find_clip_inside() -> bool:
	for c in shape.find_children("*", "CanvasItem", true, false):
		if _is_clip(c):
			return true
	return false

## Tras cada paso del historial: ¿ha entrado o salido una máscara del grupo?
func _on_history(_a = null, _b = null, _c = null, _d = null) -> void:
	_clip_dirty = true   # se mira en su turno: aquí, una vez por filtro y paso

func _guest_nodes() -> Array:
	var id := str(shape.get_instance_id())
	var par := shape.get_parent()
	return ["_MaskStroke_" + id, "_TextFxBackHost_" + id].map(func(k): return par.get_node_or_null(k)).filter(func(x): return x != null) if par and _is_clip(shape) else []

func _sync_guests() -> void:
	var now := {}
	for g in _guest_nodes():
		now[g.get_instance_id()] = g
		if not _guests.has(g.get_instance_id()):
			RenderingServer.canvas_item_set_parent(g.get_canvas_item(), _inner.canvas())
	_guests = now

func _drop_inner() -> void:
	if _inner == null:
		return
	for g in _guests.values():
		if is_instance_valid(g) and g.is_inside_tree():
			RenderingServer.canvas_item_set_parent(g.get_canvas_item(), _parent_rid())
			RenderingServer.canvas_item_set_draw_index(g.get_canvas_item(), g.get_index())
	_guests = {}
	_inner.free_all()
	_inner = null

## Caja local de lo que se ve de la máscara (letras, contorno, efectos).
func _visible_box() -> Rect2:
	var out := Rect2()
	if _clip_inside and not _is_clip(shape):
		var tb := _tree_box(shape)
		var ow := 0.0   # el contorno del grupo se pinta en la misma imagen
		if tb.has_area() and shape.has_node("LayerFx"):
			for e in _LayerFx().shadows_of(shape):
				ow = maxf(ow, float(e.get("width", 0.0)))
		return tb.grow(ow) if ow > 0.0 else tb
	var sr := shape.get_node_or_null("StrokeRender")
	if sr:
		out = sr.visual_bounds()
	else:
		var first := true
		for poly in _silhouette():
			for q in PackedVector2Array(poly):
				out = Rect2(q, Vector2.ZERO) if first else out.expand(q)
				first = false
	if not out.has_area():
		return Rect2()
	var w = shape.get("stroke_width")
	var dl := shape.get_node_or_null("DisplayLabel")
	if dl and dl.has_method("stroke_width"):
		w = dl.stroke_width()
	return out.grow((float(w) if w is float or w is int else 0.0) + load("res://script_gdscript/system/export_raster.gd")._margin(shape) + 2.0)

## Caja de un grupo: la unión de lo que hay dentro. Rect2() = no se sabe (algo
## aún sin calcular): toda la pantalla. Antes un grupo reservaba siempre la
## pantalla entera: 16 clones con filtro ocupaban 3 GB de memoria gráfica.
func _tree_box(g: Node2D, room := true) -> Rect2:
	var out := Rect2()
	for c in g.get_children():
		if not (c is Node2D) or not (c as Node2D).visible or String(c.name).begins_with("_MaskStroke") or String(c.name).begins_with("_TextFx"):
			continue
		var b := Rect2()
		var sr := c.get_node_or_null("StrokeRender")
		if sr:
			b = sr.visual_bounds()
		elif String(c.get_meta("shape_type", "")) == "group":
			b = _tree_box(c, room)
		elif c.get_node_or_null("DisplayLabel") == null and c.has_method("get_rect"):
			b = c.get_rect()
		if not b.has_area():
			return Rect2()
		var w = c.get("stroke_width")
		if room:
			b = b.grow((float(w) if w is float or w is int else 0.0) + load("res://script_gdscript/system/export_raster.gd")._margin(c) + 2.0)
		b = c.get_transform() * b
		out = b if not out.has_area() else out.merge(b)
	return out

func _place_off(v: Viewport) -> void:
	if _inner == null and _outer == null:
		return
	if _inner:
		_sync_guests()
	if _box_dirty or shape is Line2D or _text_polys_changed() or (_clip_inside and (not _box.has_area() or _tick < 8 or _tick % 8 == 0)):
		_box_dirty = false
		_box = _visible_box()
	var fin := v.get_final_transform() * shape.get_global_transform_with_canvas()
	var screen := Rect2(Vector2.ZERO, v.get_visible_rect().size)
	if v is SubViewport:
		screen.size = Vector2((v as SubViewport).size)
	else:
		screen = v.get_final_transform() * v.get_visible_rect()
	var zoom := fin.get_scale().abs().x
	var mg := ceilf((_needed_margin_local() + float(get_custom(shape).get("margin", 0.0))) * zoom) + 8.0
	var scr := screen.grow(mg)
	var box := (fin * _box).grow(4.0) if _box.has_area() else scr
	var par := fin * shape.get_transform().affine_inverse()
	if _inner:
		_inner.place(par, box, scr)
	if _outer and _outer.place(par, box.grow(mg), scr):
		_l2s = NO_XF   # el filtro mide en los píxeles de SU imagen

func refresh(force: bool) -> void:
	if _asleep or not is_instance_valid(shape) or not shape.is_inside_tree():
		return
	if force:
		_outer_need = _inside_group()
		_clip_inside = _find_clip_inside()
		_box_dirty = true
	var raw = shape.get_meta("filters") if shape.has_meta("filters") else null
	var craw = shape.get_meta("custom_shader") if shape.has_meta("custom_shader") else null
	if suspended != _susp:
		_susp = suspended
		force = true
	var eraw = shape.get_meta("effects") if shape.has_meta("effects") else null
	if _look_live and _tick % 8 == 0:
		force = true
	if force or not is_same(raw, _fx_ref) or not is_same(craw, _cs_ref) or not is_same(eraw, _look_ref):
		_look_ref = eraw
		_fx_ref = raw
		_cs_ref = craw
		var list := [] if _susp else enabled_filters(shape)
		var looks := [] if _susp else _Look.effects(shape)
		_look_live = looks.any(func(e) -> bool: return bool(e.get("scene_light", false)))
		var sig := var_to_str(list) + "|" + var_to_str(get_custom(shape)) + "|" + var_to_str(looks)
		if force or sig != _sig:
			_sig = sig
			_active.clear()
			var stack_list: Array = []
			for f in list:
				var ct := canonical(String(f.get("type", "")))
				if FilterStack.DEFS.has(ct):
					var fs: Dictionary = (f as Dictionary).duplicate()
					fs["type"] = ct
					stack_list.append(fs)
				else:
					_active[ct] = f
			_look = _Look.pack(looks, shape) if not looks.is_empty() else {}
			_stack = FilterStack.pack(stack_list, _look.get("ops", [])) if not (stack_list.is_empty() and looks.is_empty()) else {}
			_rect_dirty = true
			_install()
			_layout()
			_apply_params()
			_l2s = NO_XF   # fuerza transformaciones / márgenes
			_margin = -1.0
			_glass_dirty = true
	if not _host.is_valid():
		return
	# Orden de dibujo, visibilidad y opacidad (el cristal no los hereda del objeto)
	var idx := shape.get_index()
	if idx != _idx:
		_idx = idx
		RenderingServer.canvas_item_set_draw_index(_host, idx)
		if _inner:
			RenderingServer.canvas_item_set_draw_index(shape.get_canvas_item(), idx)
	var vis := shape.visible
	if vis != _vis:
		_vis = vis
		RenderingServer.canvas_item_set_visible(_host, vis)
	if _glass.is_valid():
		var m := shape.modulate
		if m != _mod:
			_mod = m
			RenderingServer.canvas_item_set_modulate(_glass, m)
		var xf := shape.get_transform()
		if not xf.is_equal_approx(_glass_xf):
			_glass_xf = xf
			RenderingServer.canvas_item_set_transform(_glass, xf)
		if _text_polys_changed():
			_glass_dirty = true
		if _glass_dirty:
			_glass_dirty = false
			_draw_glass()
	# Pantalla <-> local (zoom / paneo / mover): solo uniforms
	var vp := shape.get_viewport()
	if vp == null:
		return
	_place_off(vp)
	var l2s := vp.get_final_transform() * shape.get_global_transform_with_canvas()
	if _outer:
		l2s = Transform2D(0.0, -_outer.pos) * l2s
	if not l2s.is_equal_approx(_l2s):
		_l2s = l2s
		_update_transform_uniforms()

# ── instalación en el servidor de render ────────────────────────────────────
func _parent_rid() -> RID:
	var p := shape.get_parent()
	if p is CanvasItem:
		return (p as CanvasItem).get_canvas_item()
	return shape.get_canvas()

## Muchos a la vez (pegar o clonar 500 objetos con filtro): unos pocos por
## fotograma; casi siempre su imagen compartida llega antes y no hacen falta.
static var _inst_frame := -1
static var _inst_n := 0
static var editor_view: Viewport = null   # lo pone object_snapshots.gd
var _waiting := false
var _clip_dirty := true

func _install() -> void:
	if _asleep or _host.is_valid() or not is_instance_valid(shape) or not shape.is_inside_tree():
		return
	if editor_view != null and shape.get_viewport() == editor_view:
		var fr := Engine.get_process_frames()
		if fr != _inst_frame:
			_inst_frame = fr
			_inst_n = 0
		_inst_n += 1
		if _inst_n > 12:
			_waiting = true
			return
	_waiting = false
	_host = RenderingServer.canvas_item_create()
	RenderingServer.canvas_item_set_parent(_host, _parent_rid())
	_idx = shape.get_index()
	RenderingServer.canvas_item_set_draw_index(_host, _idx)
	_vis = shape.visible
	RenderingServer.canvas_item_set_visible(_host, _vis)
	RenderingServer.canvas_item_set_parent(shape.get_canvas_item(), _host)
	if not shape.draw.is_connected(_on_shape_draw):
		shape.draw.connect(_on_shape_draw)
	var hm := get_node_or_null("/root/HistoryManager")
	if hm and not hm.history_changed.is_connected(_on_history):
		hm.history_changed.connect(_on_history)

func uninstall() -> void:
	if is_instance_valid(shape) and shape.draw.is_connected(_on_shape_draw):
		shape.draw.disconnect(_on_shape_draw)
	if not _host.is_valid():
		return
	if is_instance_valid(shape) and shape.is_inside_tree():
		RenderingServer.canvas_item_set_parent(shape.get_canvas_item(), _parent_rid())
		RenderingServer.canvas_item_set_draw_index(shape.get_canvas_item(), shape.get_index())
	_drop_inner()
	if _outer:
		for r in [_group, _cgroup]:
			if r.is_valid():
				RenderingServer.canvas_item_set_parent(r, _host)
		_outer.free_all()
		_outer = null
	for r in [_glass, _group, _cgroup, _host]:
		if r.is_valid():
			RenderingServer.free_rid(r)
	_glass = RID()
	_group = RID()
	_cgroup = RID()
	_host = RID()
	_cmargin = -1.0
	_idx = -1
	_margin = -1.0

## Crea / quita el cristal y el grupo según los filtros activos.
func _layout() -> void:
	if not _host.is_valid():
		return
	var need_group := not _stack.is_empty()
	for t in PIXEL_TYPES:
		if _active.has(t):
			need_group = true
			break
	var need_glass := _active.has("glass")
	if need_glass and not _glass.is_valid():
		_glass = RenderingServer.canvas_item_create()
		RenderingServer.canvas_item_set_parent(_glass, _host)
		RenderingServer.canvas_item_set_draw_behind_parent(_glass, true)
		if _glass_mat == null:
			_glass_mat = ShaderMaterial.new()
			_glass_mat.shader = load(GLASS_SHADER)
		RenderingServer.canvas_item_set_material(_glass, _glass_mat.get_rid())
		_glass_xf = Transform2D()
		_mod = Color(-1, -1, -1, -1)
		_glass_dirty = true
	elif not need_glass and _glass.is_valid():
		RenderingServer.free_rid(_glass)
		_glass = RID()
	if need_group and not _group.is_valid():
		_group = RenderingServer.canvas_item_create()
		RenderingServer.canvas_item_set_parent(_group, _host)
		if _mat == null:
			_mat = ShaderMaterial.new()
			_mat.shader = load(FX_SHADER)
		RenderingServer.canvas_item_set_material(_group, _mat.get_rid())
		_margin = -1.0
	# Shader del usuario: grupo propio entre el host y los filtros.
	var need_custom := not _susp and not get_custom(shape).is_empty()
	_merged = need_custom and need_group
	if _merged and _cmat == null:
		_cmat = ShaderMaterial.new()
	if _group.is_valid():
		RenderingServer.canvas_item_set_material(_group, (_cmat if _merged else _mat).get_rid())
	need_custom = need_custom and not _merged   # unidos: basta con un grupo
	if need_custom and not _cgroup.is_valid():
		_cgroup = RenderingServer.canvas_item_create()
		RenderingServer.canvas_item_set_parent(_cgroup, _host)
		if _cmat == null:
			_cmat = ShaderMaterial.new()
		RenderingServer.canvas_item_set_material(_cgroup, _cmat.get_rid())
		_cmargin = -1.0
	# Dentro de otra máscara o filtro: el grupo se pinta en su propia imagen
	var filt := need_group or need_custom
	var root_item := _host
	if filt and _outer_need:
		if _outer == null:
			_outer = _Off.new(self, shape.get_viewport())
			RenderingServer.canvas_item_set_parent(_outer.pic, _host)
		root_item = _outer.canvas()
	if need_custom:
		RenderingServer.canvas_item_set_parent(_cgroup, root_item)
	var outer := _cgroup if need_custom else root_item
	if _group.is_valid():
		RenderingServer.canvas_item_set_parent(_group, outer)
	var target := _group if need_group else outer
	if filt and (_is_clip(shape) or _clip_inside):
		# MÁSCARA: recortada primero en su imagen; el filtro lee esa imagen
		if _inner == null:
			_inner = _Off.new(_outer.vp if _outer else self, shape.get_viewport())
		RenderingServer.canvas_item_set_parent(_inner.pic, target)
		RenderingServer.canvas_item_set_parent(shape.get_canvas_item(), _inner.canvas())
		RenderingServer.canvas_item_set_draw_index(shape.get_canvas_item(), shape.get_index())
	else:
		RenderingServer.canvas_item_set_parent(shape.get_canvas_item(), target)
		_drop_inner()
	if _outer and not (filt and _outer_need):
		_outer.free_all()
		_outer = null
	if not need_group and _group.is_valid():
		RenderingServer.free_rid(_group)
		_group = RID()
	if not need_custom and _cgroup.is_valid():
		RenderingServer.free_rid(_cgroup)
		_cgroup = RID()

# ── parámetros ──────────────────────────────────────────────────────────────
func _apply_params() -> void:
	var cs := get_custom(shape) if is_instance_valid(shape) else {}
	if _cmat and not cs.is_empty():
		var code := String(cs.get("code", ""))
		var key := ("+" if _merged else "") + code
		if key != _ccode:
			_ccode = key
			_cmat.shader = shader_for(merged_code(code) if _merged else code)
		var params = cs.get("params", {})
		if not (params is Dictionary):
			params = {}
		# Cada uniform: su valor o, si no lo tiene (p. ej. tras deshacer), el
		# valor por defecto del código (null quita la sustitución). Antes el
		# material conservaba el último valor puesto (encargo 27).
		if _cmat.shader:
			for u in _cmat.shader.get_shader_uniform_list():
				var un := String(u.get("name", ""))
				if un != "" and not params.has(un) and not un.begins_with(MERGED):
					_cmat.set_shader_parameter(un, null)
		for k in params:
			_cmat.set_shader_parameter(String(k), params[k])
	if _mat:
		var sn := int(_stack.get("n", 0))
		_fp("u_sn", sn)
		if sn > 0:
			_fp("u_op", _stack["op"])
			_fp("u_pa", _stack["pa"])
			_fp("u_pb", _stack["pb"])
			_fp("u_pc", _stack["pc"])
			if not _look.is_empty():
				_fp("u_lt", _look["lights"])
				_fp("u_fx_grad", _look["grad"])
			_update_rect()
			_pattern_params()
		var on := func(t: String) -> bool: return _active.has(t)
		_fp("u_gl_on", on.call("glitch"))
		if _active.has("glitch"):
			var f: Dictionary = _active["glitch"]
			_fp("u_gl_amount", clampf(_num(f, "amount", "glitch") / 100.0, 0.0, 1.0))
			_fp("u_gl_shift", _num(f, "shift", "glitch"))
			_fp("u_gl_band", maxf(0.5, _num(f, "band", "glitch")))
			_fp("u_gl_seed", _num(f, "seed", "glitch"))
		_fp("u_px_on", on.call("pixelate"))
		if _active.has("pixelate"):
			_fp("u_px_size", maxf(0.5, _num(_active["pixelate"], "size", "pixelate")))
		_fp("u_ca_on", on.call("chromatic"))
		if _active.has("chromatic"):
			var f: Dictionary = _active["chromatic"]
			_fp("u_ca_amount", maxf(0.0, _num(f, "amount", "chromatic")))
			_fp("u_ca_angle", deg_to_rad(_num(f, "angle", "chromatic")))
		_fp("u_ht_on", on.call("halftone"))
		if _active.has("halftone"):
			var f: Dictionary = _active["halftone"]
			_fp("u_ht_cell", maxf(1.0, _num(f, "cell", "halftone")))
			_fp("u_ht_angle", deg_to_rad(_num(f, "angle", "halftone")))
			_fp("u_ht_scale", maxf(0.0, _num(f, "scale", "halftone")) / 100.0)
		_fp("u_duo_on", on.call("duotone"))
		if _active.has("duotone"):
			var f: Dictionary = _active["duotone"]
			_fp("u_duo_dark", _col(f.get("dark"), DEFAULTS["duotone"]["dark"]))
			_fp("u_duo_light", _col(f.get("light"), DEFAULTS["duotone"]["light"]))
			_fp("u_duo_mix", clampf(_num(f, "mix", "duotone") / 100.0, 0.0, 1.0))
		_fp("u_gr_on", on.call("grain"))
		if _active.has("grain"):
			var f: Dictionary = _active["grain"]
			_fp("u_gr_amount", clampf(_num(f, "amount", "grain") / 100.0, 0.0, 1.0) * 0.5)
			_fp("u_gr_size", maxf(0.25, _num(f, "size", "grain")))
			_fp("u_gr_mono", bool(f.get("mono", true)))
		_fp("u_neon_on", on.call("neon"))
		if _active.has("neon"):
			var f: Dictionary = _active["neon"]
			_fp("u_neon_color", _col(f.get("color"), DEFAULTS["neon"]["color"]))
			_fp("u_neon_radius", maxf(0.0, _num(f, "radius", "neon")))
			_fp("u_neon_intensity", maxf(0.0, _num(f, "intensity", "neon")) / 100.0)
			_fp("u_neon_tint", clampf(_num(f, "tint", "neon") / 100.0, 0.0, 1.0))
	if _glass_mat and _active.has("glass"):
		var f: Dictionary = _active["glass"]
		var tint := _col(f.get("tint"), Color.WHITE)
		tint.a = clampf(_num(f, "tint_amount", "glass") / 100.0, 0.0, 1.0)
		_glass_mat.set_shader_parameter("u_tint", tint)
		_glass_mat.set_shader_parameter("u_frost", clampf(_num(f, "frost", "glass") / 100.0, 0.0, 1.0) * 0.4)
		_glass_mat.set_shader_parameter("u_saturation", maxf(0.0, _num(f, "saturation", "glass")) / 100.0)

# ── patrón fundido con la foto (filter_stack.gd ▸ "pattern") ─────────────────
const _Pat = preload("res://script_gdscript/shapes/patterns.gd")
var _pt_band := 0        # 0 = sin patrón

static func _band(zoom: float) -> int:
	return 100 + ceili(log(maxf(zoom, 1e-4)) / log(2.0))

## Textura del mosaico (compartida con las figuras que usan el mismo patrón) y
## su sitio en el objeto. También al editar el patrón del documento.
func _pattern_params() -> void:
	_pt_band = 0
	if _mat == null or not is_instance_valid(shape) or not (33 in (_stack.get("op", PackedInt32Array()) as PackedInt32Array)):
		return
	var f := _Pat.filter_fill(shape)
	var def := _Pat.get_def(String(f.get("id", "")))
	var zoom := maxf(_l2s.get_scale().abs().x if _l2s != NO_XF else _Pat.view_scale(shape), 1e-4)
	_pt_band = _band(zoom)
	_Pat._watch(shape)
	var k := maxf(float(f.get("scale", 1.0)), 0.001) * zoom
	var tex: Texture2D = null if def.is_empty() else _Pat.texture(String(f["id"]), k)
	_fp("u_pt_on", 0.0 if tex == null else 1.0)
	if tex == null:
		return
	var tile := _Pat.tile_size(def)
	var m := Transform2D().scaled(Vector2.ONE / tile) * _Pat.tile_xform(f).affine_inverse()
	_fp("u_pt", tex)
	_fp("u_pt_x", m.x)
	_fp("u_pt_y", m.y)
	_fp("u_pt_o", m.origin)
	_fp("u_pt_lod", maxf(0.0, log(tex.get_width() / maxf(tile.x * k, 0.01)) / log(2.0)))

## Margen (px de pantalla) que el grupo necesita alrededor del objeto: el
## halo del neón y los desplazamientos de glitch / aberración salen fuera.
func _needed_margin_local() -> float:
	var m := float(_stack.get("margin", 0.0))
	if _active.has("neon"):
		m += _num(_active["neon"], "radius", "neon") * 1.6
	if _active.has("glitch"):
		m += absf(_num(_active["glitch"], "shift", "glitch"))
	if _active.has("chromatic"):
		m += absf(_num(_active["chromatic"], "amount", "chromatic"))
	return m

func _update_transform_uniforms() -> void:
	var zoom := _l2s.get_scale().abs().x
	if _cmat and (_cgroup.is_valid() or _merged):
		# Uniformes de ayuda (si el shader los declara): pantalla <-> local
		# del objeto y zoom, como los filtros.
		var inv0 := _l2s.affine_inverse()
		_cmat.set_shader_parameter("u_l2s_x", _l2s.x)
		_cmat.set_shader_parameter("u_l2s_y", _l2s.y)
		_cmat.set_shader_parameter("u_l2s_o", _l2s.origin)
		_cmat.set_shader_parameter("u_s2l_x", inv0.x)
		_cmat.set_shader_parameter("u_s2l_y", inv0.y)
		_cmat.set_shader_parameter("u_s2l_o", inv0.origin)
		_cmat.set_shader_parameter("u_zoom", zoom)
		var cm := ceilf(float(get_custom(shape).get("margin", 0.0)) * zoom) + 2.0
		if _cgroup.is_valid() and not is_equal_approx(cm, _cmargin):
			_cmargin = cm
			RenderingServer.canvas_item_set_canvas_group_mode(_cgroup,
				RenderingServer.CANVAS_GROUP_MODE_TRANSPARENT, cm, true, cm, false)
	if _mat:
		var inv := _l2s.affine_inverse()
		_fp("u_l2s_x", _l2s.x)
		_fp("u_l2s_y", _l2s.y)
		_fp("u_l2s_o", _l2s.origin)
		_fp("u_s2l_x", inv.x)
		_fp("u_s2l_y", inv.y)
		_fp("u_s2l_o", inv.origin)
		_fp("u_zoom", zoom)
		if _pt_band != 0 and _band(zoom) != _pt_band:
			_pattern_params()   # otra banda de zoom: su textura a esa resolución
	if _group.is_valid():
		var margin := ceilf((_needed_margin_local() + (float(get_custom(shape).get("margin", 0.0)) if _merged else 0.0)) * zoom) + 2.0
		var mips := _active.has("neon") or bool(_stack.get("mips", false))
		if not is_equal_approx(margin, _margin) or mips != _mips:
			_margin = margin
			_mips = mips
			RenderingServer.canvas_item_set_canvas_group_mode(_group,
				RenderingServer.CANVAS_GROUP_MODE_TRANSPARENT, margin, true, margin, mips)
	if _glass_mat and _active.has("glass"):
		var blur := maxf(0.0, _num(_active["glass"], "blur", "glass"))
		_glass_mat.set_shader_parameter("u_blur_px", minf(blur * zoom, 160.0))
		_glass_mat.set_shader_parameter("u_grain_cell", 1.0 / maxf(zoom, 0.05))

# ── cristal ─────────────────────────────────────────────────────────────────
func _on_shape_draw() -> void:
	_box_dirty = true
	_glass_dirty = true
	if not _stack.is_empty():
		_rect_dirty = true
		_update_rect.call_deferred()

## Rectángulo local del objeto (centro de remolino, caleidoscopio, viñeta…).
func _update_rect() -> void:
	if not _rect_dirty or _mat == null or not is_instance_valid(shape):
		return
	_rect_dirty = false
	var r := Rect2()
	var first := true
	for poly in _silhouette():
		for q in PackedVector2Array(poly):
			if first:
				r = Rect2(q, Vector2.ZERO)
				first = false
			else:
				r = r.expand(q)
	if first:
		# grupos y textos en curva no tienen silueta propia: su caja. Sin ella, el
		# caleidoscopio o el remolino de un grupo giraban en torno a otro sitio
		# (el grupo desaparecía o no cambiaba)
		var sr := shape.get_node_or_null("StrokeRender")
		r = sr.visual_bounds() if sr else _tree_box(shape, false)
		if not r.has_area():
			r = load("res://script_gdscript/shapes/path_fx.gd").group_ref(shape)
	if r.size.x < 1.0 or r.size.y < 1.0:
		r = Rect2(-50, -50, 100, 100)
	_fp("u_rect", Vector4(r.position.x, r.position.y, r.size.x, r.size.y))

func _text_polys_changed() -> bool:
	var dl = shape.get_node_or_null("DisplayLabel")
	if dl == null or not dl.has_method("_get_triangle_polys"):
		return false
	var p = dl._get_triangle_polys()
	if is_same(p, _polys_ref):
		return false
	_polys_ref = p
	return true

## Silueta del objeto en su espacio local (polígonos simples).
func _silhouette() -> Array:
	var out: Array = []
	var dl = shape.get_node_or_null("DisplayLabel")
	if dl != null and dl.has_method("_get_triangle_polys"):
		var k := float(maxi(1, dl.get_theme_font_size("font_size"))) / float(maxi(1, int(dl.get("_outline_fs"))))
		var xf: Transform2D = dl.get_transform() * Transform2D(0.0, Vector2(k, k), 0.0, Vector2.ZERO)
		# Cada entrada es {"poly": PackedVector2Array, …} (no un array de
		# puntos): construir con ella fallaba miles de veces por fotograma con
		# un filtro (cristal…) sobre un texto.
		for p in dl._get_triangle_polys():
			var pts = p.get("poly", PackedVector2Array()) if p is Dictionary else p
			out.append(xf * PackedVector2Array(pts))
		return out
	if shape.has_method("get_evaluated_geometry"):
		for p in shape.get_evaluated_geometry():
			out.append(PackedVector2Array(p))
		if not out.is_empty():
			return out
	if shape.has_method("get_rect"):
		var r: Rect2 = shape.get_rect()
		out.append(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]))
	return out

func _draw_glass() -> void:
	if not _glass.is_valid():
		return
	RenderingServer.canvas_item_clear(_glass)
	var polys := _silhouette()
	var bounds := Rect2()
	var first := true
	var white := PackedColorArray([Color.WHITE])
	for poly in polys:
		var pts := PackedVector2Array(poly)
		if pts.size() < 3:
			continue
		var idx := Geometry2D.triangulate_polygon(pts)
		if idx.is_empty():
			continue
		RenderingServer.canvas_item_add_triangle_array(_glass, idx, pts, white)
		var r := Rect2(pts[0], Vector2.ZERO)
		for p in pts:
			r = r.expand(p)
		bounds = r if first else bounds.merge(r)
		first = false
	if first:
		return
	# Copia del fondo SOLO alrededor del objeto (+ radio del desenfoque)
	var grow := maxf(0.0, _num(_active.get("glass", {}), "blur", "glass")) * 1.6 + 4.0
	RenderingServer.canvas_item_set_copy_to_backbuffer(_glass, true, bounds.grow(grow))
