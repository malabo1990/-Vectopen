# =============================================================================
# RUTA: res://script_gdscript/shapes/vector_material.gd
# SISTEMA DE MATERIALES VECTORIALES PBR 2D (Principled estilo Blender / Godot).
#
# Biblioteca compartida en el documento (`DOC_META`) con 12+ presets listos
# para producción y edición en vivo sobre Polígonos, Rectángulos, Círculos,
# Estrellas, Bézier (VectorPath), Pincel (Line2D) y Texto.
# =============================================================================
extends RefCounted

const DOC_META := "vector_materials"
const NODE_META := "vector_material_id"
const SHADER_PATH := "res://script_gdscript/shapes/vector_material.gdshader"

const PATTERN_NAMES := [
	"Liso / Metálico",
	"Metal cepillado",
	"Madera (vetas)",
	"Mármol (piedra)",
	"Fibra de carbono",
	"Holográfico / Iridiscente",
	"Cristal esmerilado",
]

const PRESETS := {
	"gold": {
		"name": "Oro 24K", "base_tint": "#f5c542", "tint_mix": 0.78, "metallic": 0.96,
		"roughness": 0.18, "spec_intensity": 1.35, "fresnel_rim": 0.45, "glass_amount": 0.0,
		"bevel_strength": 0.48, "ao_strength": 0.20, "emission_color": "#ffd166", "emission_strength": 0.0,
		"grain_amount": 0.03, "grain_scale": 64.0, "pattern_type": 0, "pattern_scale": 1.0,
		"light_angle": -0.785, "anim_speed": 0.0,
	},
	"silver": {
		"name": "Plata", "base_tint": "#dce2ec", "tint_mix": 0.78, "metallic": 0.94,
		"roughness": 0.22, "spec_intensity": 1.20, "fresnel_rim": 0.40, "glass_amount": 0.0,
		"bevel_strength": 0.42, "ao_strength": 0.18, "emission_color": "#ffffff", "emission_strength": 0.0,
		"grain_amount": 0.02, "grain_scale": 64.0, "pattern_type": 0, "pattern_scale": 1.0,
		"light_angle": -0.785, "anim_speed": 0.0,
	},
	"chrome": {
		"name": "Cromo", "base_tint": "#eef4fa", "tint_mix": 0.84, "metallic": 1.0,
		"roughness": 0.06, "spec_intensity": 1.85, "fresnel_rim": 0.80, "glass_amount": 0.0,
		"bevel_strength": 0.58, "ao_strength": 0.22, "emission_color": "#e0f2fe", "emission_strength": 0.0,
		"grain_amount": 0.0, "grain_scale": 64.0, "pattern_type": 0, "pattern_scale": 1.0,
		"light_angle": -0.65, "anim_speed": 0.0,
	},
	"copper": {
		"name": "Cobre", "base_tint": "#d97746", "tint_mix": 0.82, "metallic": 0.92,
		"roughness": 0.24, "spec_intensity": 1.25, "fresnel_rim": 0.42, "glass_amount": 0.0,
		"bevel_strength": 0.45, "ao_strength": 0.24, "emission_color": "#fb923c", "emission_strength": 0.0,
		"grain_amount": 0.04, "grain_scale": 64.0, "pattern_type": 1, "pattern_scale": 1.0,
		"light_angle": -0.785, "anim_speed": 0.0,
	},
	"brushed_metal": {
		"name": "Acero cep.", "base_tint": "#98a4b3", "tint_mix": 0.72, "metallic": 0.88,
		"roughness": 0.36, "spec_intensity": 0.95, "fresnel_rim": 0.35, "glass_amount": 0.0,
		"bevel_strength": 0.38, "ao_strength": 0.22, "emission_color": "#ffffff", "emission_strength": 0.0,
		"grain_amount": 0.05, "grain_scale": 80.0, "pattern_type": 1, "pattern_scale": 1.1,
		"light_angle": -0.785, "anim_speed": 0.0,
	},
	"carbon": {
		"name": "Carbono", "base_tint": "#262b33", "tint_mix": 0.88, "metallic": 0.45,
		"roughness": 0.26, "spec_intensity": 1.15, "fresnel_rim": 0.50, "glass_amount": 0.0,
		"bevel_strength": 0.40, "ao_strength": 0.35, "emission_color": "#64748b", "emission_strength": 0.0,
		"grain_amount": 0.02, "grain_scale": 64.0, "pattern_type": 4, "pattern_scale": 1.2,
		"light_angle": -0.785, "anim_speed": 0.0,
	},
	"holographic": {
		"name": "Holográfico", "base_tint": "#a78bfa", "tint_mix": 0.45, "metallic": 0.88,
		"roughness": 0.12, "spec_intensity": 1.60, "fresnel_rim": 1.10, "glass_amount": 0.0,
		"bevel_strength": 0.45, "ao_strength": 0.10, "emission_color": "#38bdf8", "emission_strength": 0.22,
		"grain_amount": 0.02, "grain_scale": 64.0, "pattern_type": 5, "pattern_scale": 1.0,
		"light_angle": -0.60, "anim_speed": 1.4,
	},
	"glass": {
		"name": "Cristal", "base_tint": "#cceeff", "tint_mix": 0.42, "metallic": 0.12,
		"roughness": 0.06, "spec_intensity": 1.75, "fresnel_rim": 1.0, "glass_amount": 0.72,
		"bevel_strength": 0.55, "ao_strength": 0.08, "emission_color": "#bae6fd", "emission_strength": 0.0,
		"grain_amount": 0.01, "grain_scale": 48.0, "pattern_type": 6, "pattern_scale": 1.0,
		"light_angle": -0.9, "anim_speed": 0.0,
	},
	"marble": {
		"name": "Mármol", "base_tint": "#ebe8e1", "tint_mix": 0.85, "metallic": 0.05,
		"roughness": 0.16, "spec_intensity": 1.15, "fresnel_rim": 0.40, "glass_amount": 0.0,
		"bevel_strength": 0.32, "ao_strength": 0.15, "emission_color": "#ffffff", "emission_strength": 0.0,
		"grain_amount": 0.04, "grain_scale": 72.0, "pattern_type": 3, "pattern_scale": 1.0,
		"light_angle": -0.785, "anim_speed": 0.0,
	},
	"wood": {
		"name": "Madera", "base_tint": "#9c6638", "tint_mix": 0.82, "metallic": 0.0,
		"roughness": 0.62, "spec_intensity": 0.38, "fresnel_rim": 0.12, "glass_amount": 0.0,
		"bevel_strength": 0.28, "ao_strength": 0.25, "emission_color": "#9c6638", "emission_strength": 0.0,
		"grain_amount": 0.08, "grain_scale": 56.0, "pattern_type": 2, "pattern_scale": 1.0,
		"light_angle": -0.785, "anim_speed": 0.0,
	},
	"plastic": {
		"name": "Plástico", "base_tint": "#3b82f6", "tint_mix": 0.22, "metallic": 0.0,
		"roughness": 0.15, "spec_intensity": 1.35, "fresnel_rim": 0.65, "glass_amount": 0.0,
		"bevel_strength": 0.45, "ao_strength": 0.18, "emission_color": "#ffffff", "emission_strength": 0.0,
		"grain_amount": 0.0, "grain_scale": 48.0, "pattern_type": 0, "pattern_scale": 1.0,
		"light_angle": -0.785, "anim_speed": 0.0,
	},
	"neon_animated": {
		"name": "Neón vivo", "base_tint": "#0ea5e9", "tint_mix": 0.65, "metallic": 0.35,
		"roughness": 0.14, "spec_intensity": 1.45, "fresnel_rim": 1.15, "glass_amount": 0.0,
		"bevel_strength": 0.42, "ao_strength": 0.10, "emission_color": "#22d3ee", "emission_strength": 1.10,
		"grain_amount": 0.02, "grain_scale": 64.0, "pattern_type": 0, "pattern_scale": 1.0,
		"light_angle": -0.785, "anim_speed": 2.2,
	},
	# ── Plantillas añadidas 2026-12-11 (biblioteca de 22, estilo Blender / C4D) ──
	"rose_gold": {
		"name": "Oro rosa", "base_tint": "#e8a090", "tint_mix": 0.8, "metallic": 0.94,
		"roughness": 0.2, "spec_intensity": 1.3, "fresnel_rim": 0.48, "glass_amount": 0.0,
		"bevel_strength": 0.46, "ao_strength": 0.2, "emission_color": "#ffc4b0", "emission_strength": 0.0,
		"grain_amount": 0.03, "grain_scale": 64.0, "pattern_type": 0, "pattern_scale": 1.0,
		"light_angle": -0.785, "anim_speed": 0.0,
	},
	"bronze": {
		"name": "Bronce", "base_tint": "#a8742f", "tint_mix": 0.82, "metallic": 0.9,
		"roughness": 0.32, "spec_intensity": 1.1, "fresnel_rim": 0.38, "glass_amount": 0.0,
		"bevel_strength": 0.44, "ao_strength": 0.28, "emission_color": "#c58a3c", "emission_strength": 0.0,
		"grain_amount": 0.05, "grain_scale": 64.0, "pattern_type": 1, "pattern_scale": 0.9,
		"light_angle": -0.785, "anim_speed": 0.0,
	},
	"titanium": {
		"name": "Titanio", "base_tint": "#8e939c", "tint_mix": 0.8, "metallic": 0.92,
		"roughness": 0.28, "spec_intensity": 1.05, "fresnel_rim": 0.55, "glass_amount": 0.0,
		"bevel_strength": 0.4, "ao_strength": 0.22, "emission_color": "#a5b4fc", "emission_strength": 0.0,
		"grain_amount": 0.04, "grain_scale": 72.0, "pattern_type": 1, "pattern_scale": 1.4,
		"light_angle": -0.6, "anim_speed": 0.0,
	},
	"pearl": {
		"name": "Nácar", "base_tint": "#f3ece4", "tint_mix": 0.7, "metallic": 0.3,
		"roughness": 0.18, "spec_intensity": 1.2, "fresnel_rim": 0.95, "glass_amount": 0.0,
		"bevel_strength": 0.4, "ao_strength": 0.1, "emission_color": "#fbcfe8", "emission_strength": 0.08,
		"grain_amount": 0.01, "grain_scale": 64.0, "pattern_type": 5, "pattern_scale": 0.6,
		"light_angle": -0.7, "anim_speed": 0.0,
	},
	"ruby": {
		"name": "Rubí", "base_tint": "#c8102e", "tint_mix": 0.86, "metallic": 0.2,
		"roughness": 0.05, "spec_intensity": 1.85, "fresnel_rim": 1.05, "glass_amount": 0.55,
		"bevel_strength": 0.6, "ao_strength": 0.12, "emission_color": "#ff4d6d", "emission_strength": 0.12,
		"grain_amount": 0.0, "grain_scale": 48.0, "pattern_type": 6, "pattern_scale": 0.8,
		"light_angle": -0.9, "anim_speed": 0.0,
	},
	"emerald": {
		"name": "Esmeralda", "base_tint": "#0f9d58", "tint_mix": 0.86, "metallic": 0.2,
		"roughness": 0.05, "spec_intensity": 1.85, "fresnel_rim": 1.05, "glass_amount": 0.55,
		"bevel_strength": 0.6, "ao_strength": 0.12, "emission_color": "#34d399", "emission_strength": 0.1,
		"grain_amount": 0.0, "grain_scale": 48.0, "pattern_type": 6, "pattern_scale": 0.8,
		"light_angle": -0.9, "anim_speed": 0.0,
	},
	"ceramic": {
		"name": "Cerámica", "base_tint": "#f8f7f4", "tint_mix": 0.8, "metallic": 0.0,
		"roughness": 0.1, "spec_intensity": 1.25, "fresnel_rim": 0.55, "glass_amount": 0.0,
		"bevel_strength": 0.42, "ao_strength": 0.16, "emission_color": "#ffffff", "emission_strength": 0.0,
		"grain_amount": 0.02, "grain_scale": 64.0, "pattern_type": 0, "pattern_scale": 1.0,
		"light_angle": -0.785, "anim_speed": 0.0,
	},
	"obsidian": {
		"name": "Obsidiana", "base_tint": "#15161a", "tint_mix": 0.92, "metallic": 0.25,
		"roughness": 0.08, "spec_intensity": 1.7, "fresnel_rim": 0.85, "glass_amount": 0.0,
		"bevel_strength": 0.5, "ao_strength": 0.3, "emission_color": "#4c1d95", "emission_strength": 0.04,
		"grain_amount": 0.02, "grain_scale": 64.0, "pattern_type": 3, "pattern_scale": 0.8,
		"light_angle": -0.7, "anim_speed": 0.0,
	},
	# Compatibilidad retroactiva con presets anteriores
	"rubber": {
		"name": "Goma mate", "base_tint": "#2f333a", "tint_mix": 0.35, "metallic": 0.0,
		"roughness": 0.92, "spec_intensity": 0.18, "fresnel_rim": 0.08, "glass_amount": 0.0,
		"bevel_strength": 0.22, "ao_strength": 0.30, "emission_color": "#000000", "emission_strength": 0.0,
		"grain_amount": 0.14, "grain_scale": 96.0, "pattern_type": 0, "pattern_scale": 1.0,
		"light_angle": -0.785, "anim_speed": 0.0,
	},
	"matte_grain": {
		"name": "Grano editorial", "base_tint": "#f4efe6", "tint_mix": 0.15, "metallic": 0.0,
		"roughness": 0.85, "spec_intensity": 0.12, "fresnel_rim": 0.0, "glass_amount": 0.0,
		"bevel_strength": 0.10, "ao_strength": 0.12, "emission_color": "#ffffff", "emission_strength": 0.0,
		"grain_amount": 0.32, "grain_scale": 120.0, "pattern_type": 0, "pattern_scale": 1.0,
		"light_angle": -0.785, "anim_speed": 0.0,
	},
}

## Familias de la biblioteca (orden de la vista).
const CATEGORIES := [
	["metal", "Metal", ["gold", "rose_gold", "silver", "chrome", "copper", "bronze", "titanium", "brushed_metal"]],
	["glass", "Vidrio", ["glass", "ruby", "emerald", "holographic"]],
	["natural", "Natural", ["marble", "wood", "obsidian", "pearl"]],
	["synthetic", "Sintético", ["plastic", "ceramic", "rubber", "carbon"]],
	["special", "Especial", ["neon_animated", "matte_grain"]],
]

## Todas las plantillas en el orden de la biblioteca.
static func library_order() -> Array:
	var out: Array = []
	for c in CATEGORIES:
		out.append_array(c[2] as Array)
	return out

## Material NUEVO del documento (no toca las plantillas): copia `base` y lo
## marca como propio. Devuelve su id («mat_1», «mat_2»…).
static func create_custom(doc_root: Node, base: Dictionary, display_name: String) -> String:
	var lib := get_library(doc_root)
	var n := 1
	while lib.has("mat_%d" % n):
		n += 1
	var id := "mat_%d" % n
	var data := base.duplicate(true)
	data["id"] = id
	data["name"] = display_name
	data["custom"] = true
	lib[id] = data
	if is_instance_valid(doc_root):
		doc_root.set_meta(DOC_META, lib)
	return id

## Ids de los materiales propios del documento (en orden).
static func custom_ids(doc_root: Node) -> Array:
	var out: Array = []
	var lib := get_library(doc_root)
	for k in lib.keys():
		if lib[k] is Dictionary and bool((lib[k] as Dictionary).get("custom", false)):
			out.append(String(k))
	out.sort_custom(func(a, b) -> bool: return a.naturalnocasecmp_to(b) < 0)
	return out

static func is_template(id: String) -> bool:
	return PRESETS.has(id)

## Objetos que usan `mat_id` (se buscan UNA vez por arrastre: antes cada
## movimiento del deslizador recorría todo el documento).
static func users(search_root: Node, mat_id: String) -> Array:
	var out: Array = []
	if is_instance_valid(search_root):
		_collect_users(search_root, mat_id, out)
	return out

static func _collect_users(n: Node, mat_id: String, out: Array) -> void:
	if n is CanvasItem and String(n.get_meta(NODE_META, "")) == mat_id:
		out.append(n)
	for c in n.get_children():
		_collect_users(c, mat_id, out)

## Cambia el material `mat_id` y lo aplica SOLO a `nodes` (rápido).
static func patch_fast(doc_root: Node, mat_id: String, patch: Dictionary, nodes: Array) -> void:
	var lib := get_library(doc_root)
	if not lib.has(mat_id):
		return
	var data: Dictionary = lib[mat_id]
	data.merge(patch, true)
	for n in nodes:
		if not is_instance_valid(n):
			continue
		var ci := _target_canvas_item(n as CanvasItem)
		var sm = ci.get("vector_material") if "vector_material" in ci else ci.material
		if sm is ShaderMaterial:
			apply_uniforms(sm as ShaderMaterial, data)
		else:
			assign(n as CanvasItem, mat_id, doc_root)

# ── Miniaturas: esfera horneada UNA vez en la GPU (sin redibujar luego) ─────
static var _thumb_cache := {}

static func _thumb_key(data: Dictionary, px: int) -> String:
	var keys := ["base_tint", "tint_mix", "metallic", "roughness", "spec_intensity", "fresnel_rim", "glass_amount",
		"bevel_strength", "ao_strength", "emission_color", "emission_strength", "grain_amount", "pattern_type", "pattern_scale", "light_angle"]
	var parts: Array = [str(px)]
	for k in keys:
		parts.append(str(data.get(k, "")))
	return "|".join(parts)

static func cached_thumb(data: Dictionary, px: int) -> Texture2D:
	return _thumb_cache.get(_thumb_key(data, px))

## Hornea las miniaturas que falten de `datas` en una sola pasada (un
## SubViewport, un fotograma). Devuelve cuántas se crearon. Sin GPU (modo
## sin ventana) no crea ninguna y el panel usa muestras de color.
static func bake_thumbs(tree: SceneTree, datas: Array, px: int = 48) -> int:
	var todo: Array = []
	for d in datas:
		if d is Dictionary and not _thumb_cache.has(_thumb_key(d, px)) and not todo.has(d):
			todo.append(d)
	if todo.is_empty() or tree == null or DisplayServer.get_name() == "headless":
		return 0
	var cols := 8
	var rows := int(ceil(float(todo.size()) / float(cols)))
	var vp := SubViewport.new()
	vp.size = Vector2i(cols * px, rows * px)
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	vp.disable_3d = true
	# el shader mide reflejos y relieve en píxeles del objeto: la esfera se
	# dibuja a tamaño real (radio 110) y se reduce, si no sale toda en brillo
	const R := 110.0
	for i in todo.size():
		var at := Vector2((i % cols) * px + px * 0.5, (i / cols) * px + px * 0.5)
		var ring := _ThumbCell.new()   # borde fino: los materiales claros se ven sobre blanco
		ring.radius = px * 0.42 + 1.0
		ring.fill = Color(0.45, 0.47, 0.52, 0.55)
		ring.position = at
		vp.add_child(ring)
		var cell := _ThumbCell.new()
		cell.radius = R
		cell.scale = Vector2.ONE * (px * 0.42 / R)
		cell.position = at
		cell.material = build_shader_material(todo[i])
		if cell.material:
			(cell.material as ShaderMaterial).set_shader_parameter("anim_speed", 0.0)
		vp.add_child(cell)
	tree.root.add_child(vp)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	var made := 0
	if img and not img.is_empty():
		for i in todo.size():
			var sub := img.get_region(Rect2i((i % cols) * px, (i / cols) * px, px, px))
			_thumb_cache[_thumb_key(todo[i], px)] = ImageTexture.create_from_image(sub)
			made += 1
	vp.queue_free()
	return made

class _ThumbCell extends Node2D:
	var radius := 20.0
	var fill := Color(0.62, 0.63, 0.66)
	func _draw() -> void:
		draw_circle(Vector2.ZERO, radius, fill)

static var _shader_cache: Shader = null

static func shader() -> Shader:
	return _shader()

static func _shader() -> Shader:
	if _shader_cache == null and ResourceLoader.exists(SHADER_PATH):
		_shader_cache = load(SHADER_PATH) as Shader
	return _shader_cache

static func preset_names() -> Array[String]:
	var out: Array[String] = []
	for k in PRESETS.keys():
		out.append(String(k))
	return out

static func get_library(doc_root: Node) -> Dictionary:
	if not is_instance_valid(doc_root):
		return {}
	if not doc_root.has_meta(DOC_META) or not (doc_root.get_meta(DOC_META) is Dictionary):
		doc_root.set_meta(DOC_META, {})
	return doc_root.get_meta(DOC_META) as Dictionary

static func register_material(doc_root: Node, id: String, preset_name: String = "gold", overrides: Dictionary = {}) -> Dictionary:
	var base: Dictionary = (PRESETS.get(preset_name, PRESETS["gold"]) as Dictionary).duplicate(true)
	base["id"] = id
	base["preset"] = preset_name
	base.merge(overrides, true)
	var lib := get_library(doc_root)
	lib[id] = base
	if is_instance_valid(doc_root):
		doc_root.set_meta(DOC_META, lib)
	return base

static func build_shader_material(data: Dictionary) -> ShaderMaterial:
	var sh := _shader()
	if sh == null:
		return null
	var sm := ShaderMaterial.new()
	sm.shader = sh
	apply_uniforms(sm, data)
	return sm

static func apply_uniforms(sm: ShaderMaterial, data: Dictionary) -> void:
	if sm == null:
		return
	var tc = data.get("base_tint", "#ffffff")
	var col: Color = tc if tc is Color else Color.from_string(String(tc), Color.WHITE)
	sm.set_shader_parameter("base_tint", col)
	var ec = data.get("emission_color", "#22d3ee")
	var ecol: Color = ec if ec is Color else Color.from_string(String(ec), Color(0.2, 0.85, 1.0))
	sm.set_shader_parameter("emission_color", ecol)
	for k in [
		"tint_mix", "metallic", "roughness", "spec_intensity", "fresnel_rim",
		"glass_amount", "bevel_strength", "ao_strength", "emission_strength",
		"grain_amount", "grain_scale", "pattern_scale", "light_angle", "anim_speed"
	]:
		if data.has(k):
			sm.set_shader_parameter(k, float(data[k]))
	sm.set_shader_parameter("pattern_type", int(data.get("pattern_type", 0)))

static func _target_canvas_item(node: CanvasItem) -> CanvasItem:
	# En trazos de pincel (Line2D), el render real ocurre en el hijo StrokeRender
	if node is Line2D:
		var sr := node.get_node_or_null("StrokeRender") as CanvasItem
		if is_instance_valid(sr):
			return sr
	# Texto: lo dibuja su hijo (editor nativo o etiqueta), no el nodo padre
	if String(node.get_meta("shape_type", "")).begins_with("text"):
		for nm in ["VectorRichText", "DisplayLabel"]:
			var ch := node.get_node_or_null(nm) as CanvasItem
			if is_instance_valid(ch) and ch.visible and ch.self_modulate.a > 0.01:
				return ch
	return node

## Asigna un material compartido `mat_id` al nodo 2D `node` (formas, Bézier, pincel, texto).
static func assign(node: CanvasItem, mat_id: String, doc_root: Node) -> bool:
	if not is_instance_valid(node):
		return false
	var lib := get_library(doc_root)
	if not lib.has(mat_id):
		if PRESETS.has(mat_id):
			register_material(doc_root, mat_id, mat_id)
		else:
			return false
	# GRUPO: el material llega a cada pieza (cada una queda enlazada al mismo
	# material del documento; editarlo cambia todas).
	if _is_group(node):
		var any := false
		for c in _pieces(node):
			any = assign(c, mat_id, doc_root) or any
		node.set_meta(NODE_META, mat_id)
		return any
	var sm := build_shader_material(lib[mat_id] as Dictionary)
	if sm == null:
		return false
	var target := _target_canvas_item(node)
	if target.has_method("set_vector_material"):
		target.call("set_vector_material", sm)
	else:
		target.material = sm
	node.set_meta(NODE_META, mat_id)
	return true

static func _is_group(n: Node) -> bool:
	return n is Node2D and String(n.get_meta("shape_type", "")) == "group"

static func _pieces(g: Node) -> Array:
	var out: Array = []
	for c in g.get_children():
		if c is CanvasItem and not String(c.name).begins_with("_") and not c.has_meta(&"_vectopen_internal"):
			out.append(c)
	return out

static func clear(node: CanvasItem) -> void:
	if not is_instance_valid(node):
		return
	if _is_group(node):
		for c in _pieces(node):
			clear(c)
		if node.has_meta(NODE_META):
			node.remove_meta(NODE_META)
		return
	var target := _target_canvas_item(node)
	if target.has_method("set_vector_material"):
		target.call("set_vector_material", null)
	else:
		target.material = null
	if node != target:
		node.material = null
	if node.has_meta(NODE_META):
		node.remove_meta(NODE_META)

static func update_material(doc_root: Node, mat_id: String, patch: Dictionary, search_root: Node) -> int:
	var lib := get_library(doc_root)
	if not lib.has(mat_id):
		return 0
	var data: Dictionary = (lib[mat_id] as Dictionary).duplicate(true)
	data.merge(patch, true)
	lib[mat_id] = data
	doc_root.set_meta(DOC_META, lib)
	var updated := 0
	if is_instance_valid(search_root):
		updated = _propagate(search_root, mat_id, data)
	return updated

static func _propagate(n: Node, mat_id: String, data: Dictionary) -> int:
	var count := 0
	if n is CanvasItem and String(n.get_meta(NODE_META, "")) == mat_id:
		var ci := _target_canvas_item(n as CanvasItem)
		if ci.has_method("set_vector_material"):
			var existing_vm = ci.get("vector_material")
			if existing_vm is ShaderMaterial:
				apply_uniforms(existing_vm as ShaderMaterial, data)
			else:
				ci.call("set_vector_material", build_shader_material(data))
		elif ci.material is ShaderMaterial:
			apply_uniforms(ci.material as ShaderMaterial, data)
		else:
			ci.material = build_shader_material(data)
		count += 1
	for c in n.get_children():
		count += _propagate(c, mat_id, data)
	return count
