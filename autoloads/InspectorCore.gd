# ==========================================
# RUTA: res://autoloads/InspectorCore.gd
# AUTOLOAD (Singleton)
# ==========================================
extends Node
const StrokeProfile = preload("res://script_gdscript/shapes/stroke_profile.gd")
const BrushFill = preload("res://script_gdscript/shapes/brush_fill.gd")
const _Compound = preload("res://script_gdscript/utils/compound_path.gd")
const TextRuns = preload("res://script_gdscript/text/text_runs.gd")
const TextCore = preload("res://script_gdscript/text/text_core.gd")

## SISTEMA CORE del Inspector — capa central entre la SELECCIÓN del canvas y
## CUALQUIER UI de propiedades (el panel contextual tool_in_Mouse, un panel
## lateral, los campos X/Y del bounding box, etc.).
##
## Responsabilidades:
##  · Sigue la selección viva (MoveTool.selected_shapes) vía GlobalEvents.
##  · Abstrae los distintos tipos de figura (VectorRectangle/Circle/Polygon/
##    Path/Line2D/Polygon2D/texto/Sprite2D/grupo) tras UN modelo de propiedades.
##  · Toda escritura pasa por HistoryManager → una acción = un undo.
##  · Multiselección: valor común, o `mixed = true`.
##  · Alineación / distribución de la selección.
##  · Emite `changed(props)` cuando cambia la selección o una propiedad, para
##    que la UI se re-sincronice sin acoplarse a la lógica.
##
## Invariante: el Inspector, el bounding box y el modelo muestran SIEMPRE los
## mismos valores para la selección actual.

signal changed(props: Dictionary)
## Una propiedad se escribió desde la interfaz con su paso de deshacer
## (apply, apply_multi, commit_live…). Lo usan las pruebas de cobertura.
signal prop_written(prop: String)
## Antes de leer el «antes» de un cambio: quien tenga una vista previa en
## vivo de esa propiedad (sin guardar) la retira, para que deshacer vuelva al
## valor real y no a la vista previa.
signal before_write(prop: String)
signal selection_size_changed(count: int)

## Propiedades expuestas. Cada una: {value, mixed, editable}.
const StrokeGeomRef = preload("res://script_gdscript/shapes/stroke_geom.gd")
const PageFields = preload("res://script_gdscript/text/page_fields.gd")
const _Symbols = preload("res://script_gdscript/shapes/symbols.gd")
const _GlobalColors = preload("res://script_gdscript/shapes/global_colors.gd")
const _TableProps = preload("res://script_gdscript/shapes/table_props.gd")
const _BlendRef = preload("res://script_gdscript/shapes/blend.gd")
const _RepeatRef = preload("res://script_gdscript/shapes/repeat.gd")
const _ArtRef = preload("res://script_gdscript/shapes/art_object.gd")
const _AutoLayoutRef = preload("res://script_gdscript/shapes/auto_layout.gd")
const _BlendModes = preload("res://script_gdscript/shapes/blend_modes.gd")

const PROPS := [
	"name", "pos_x", "pos_y", "width", "height", "rotation",
	"fill_color", "stroke_color", "stroke_width", "opacity", "corner_radius", "visible",
	"font_size", "line_spacing", "letter_spacing",
	"indent_left", "indent_right", "indent_first", "space_before", "space_after",
	"list_type", "list_start", "list_indent", "drop_cap", "drop_cap_chars", "drop_cap_gap", "tab_stops",
	"columns", "column_gap",
	"font_family", "font_weight", "font_italic",
	"fill_paint", "stroke_paint", "text_align", "text_valign", "text",
	"text_orientation", "text_direction", "text_language", "ot_liga", "ot_dlig", "ot_smcp", "ot_onum", "ot_tnum", "ot_frac", "ot_zero", "ot_ss01", "ot_swsh",
	"corner_tl", "corner_tr", "corner_br", "corner_bl", "corner_style",
	"corner_style_tl", "corner_style_tr", "corner_style_br", "corner_style_bl",
	"stroke_cap_start", "stroke_cap_end", "stroke_style",
	"stroke_pointer_start", "stroke_pointer_end", "stroke_align",
	"stroke_profile", "stroke_bias", "stroke_pointer_scale",
	"stroke_dash_len", "stroke_dash_gap", "stroke_join", "stroke_miter_limit",
	"stroke_dash_offset", "stroke_dash_pattern", "stroke_behind_fill",
	"letter_proportions", "letter_wave", "letter_tracking_ramp",
	"effects", "filters", "custom_shader",
	"shape_mode", "start_angle_deg", "end_angle_deg", "inner_radius_ratio", "points_count",
	"sides", "is_regular", "poly_angle", "poly_aspect", "inner_corner_radius", "star_angle", "drop_curvature",
	"bulge", "bulge_skew", "twist", "radial_twist", "alt_radius", "alt_angle",
	"lame_exp", "wave_freq", "wave_amp", "wave_phase", "taper_x", "taper_y", "corner_round",
	"model_path", "model_rotation_x", "model_rotation_y", "model_rotation_z", "camera_distance", "camera_fov", "light_energy", "light_rotation_x", "light_rotation_y",
	"light_preset", "model_shadows", "light_color", "ambient_energy", "camera_ortho", "shadow_softness",
	"extrude_depth", "extrude_bevel", "extrude_material",
	"mode3d", "revolve_angle", "revolve_axis", "revolve_sides", "bevel_shape", "ground_shadow", "ground_shadow_strength",
	"path_text_align", "path_text_offset", "path_text_flip",
	"path_text_content", "path_text_size", "path_text_spacing", "path_text_start", "path_text_end",
	"path_text_range", "path_text_valign", "path_text_reverse", "path_text_shift", "path_text_overflow",
	"pattern_start_piece", "pattern_corner_piece", "pattern_end_piece",
	"brush_texture", "brush_texture_mode", "brush_texture_scale", "brush_texture_strength",
	"brush_geo", "brush_geo_amount", "brush_geo_size", "brush_color_jitter", "brush_texture_image",
	"brush_nib_angle", "blend_mode",
	"table_header", "table_zebra", "table_font_size", "table_row_h", "table_border",
	"table_align", "table_header_bg", "table_header_fg", "table_cell_bg", "table_zebra_bg",
	"table_text_color", "table_border_color",
	"repeat_mode", "repeat_cols", "repeat_rows", "repeat_gap_x", "repeat_gap_y", "repeat_shift", "repeat_flip_cols", "repeat_flip_rows", "repeat_count", "repeat_radius", "repeat_sweep", "repeat_rings", "repeat_ring_gap", "repeat_orient", "repeat_axes", "repeat_axis_angle", "repeat_axis_gap", "repeat_path_mode", "repeat_spacing", "repeat_offset", "repeat_corners", "repeat_area_w", "repeat_area_h", "repeat_min_gap", "repeat_seed", "repeat_end_scale", "repeat_end_rotation", "repeat_end_opacity", "repeat_jitter_pos", "repeat_jitter_rot", "repeat_jitter_scale",
	"blend_steps", "blend_step_mode", "blend_spacing", "blend_orient", "blend_rot_scale", "blend_ease", "blend_bend", "blend_mid_scale", "blend_color_space",
	# 3D falso (fusión de 1 objeto): sin estar aquí, el panel Fusión no
	# aplicaba desplazamiento, escala/giro final, colores ni sombra (2026-12-13)
	"blend_offset_x", "blend_offset_y", "blend_end_scale", "blend_end_rotation", "blend_end_opacity", "blend_front_on_top", "blend_use_end_color", "blend_end_color", "blend_use_side_color", "blend_side_color", "blend_shadow", "blend_shadow_color", "blend_shadow_opacity", "blend_shadow_x", "blend_shadow_y", "blend_shadow_blur",
	"lamp_type", "lamp_color", "lamp_energy", "lamp_radius", "lamp_angle", "lamp_falloff", "lamp_mode", "lamp_shadows",
	"lamp_cone", "lamp_shadow_color", "lamp_shadow_soft", "lamp_shadow_length", "lamp_shadow_fade", "lamp_height", "lamp_page_only", "lamp_group_only", "lamp_length", "lamp_pattern", "lamp_gobo_path", "lamp_targets_only", "lamp_targets", "casts_shadow", "group_shadow_joint",
	"layout_mode", "layout_gap", "layout_row_gap", "layout_padding",
	"layout_pad_individual", "layout_pad_top", "layout_pad_right", "layout_pad_bottom", "layout_pad_left",
	"layout_align", "layout_cross", "layout_reverse",
	"layout_columns", "layout_grid_tracks", "layout_wrap_width", "layout_auto",
	"layout_item_margin", "layout_item_min", "layout_item_max", "layout_item_fill",
	"layout_item_grow", "layout_item_align_self", "layout_item_col_span", "layout_item_row_span", "layout_item_absolute",
]

## Propiedades de texto: se leen/escriben como meta del contenedor + se aplican
## a la etiqueta de display (DisplayLabel). Defaults del proyecto.
## `line_spacing` 4: el valor real del motor de texto (model.rs) si nadie lo ha
## tocado. Con 0 el inspector enseñaba otro y deshacer juntaba las líneas.
const _TEXT_META_DEFAULT := {"font_size": 24, "line_spacing": 4}

var _selection: Array = []
var _canvas: Node = null
var _mt = null

func _ready() -> void:
	# Trazos de pincel grandes: su caja se calcula al entrar en el documento
	# (en diferido), no al seleccionarlos todos a la vez (UX-07).
	get_tree().node_added.connect(func(n: Node) -> void:
		if n is Line2D and (n as Line2D).points.size() > 256:
			(func() -> void:
				if is_instance_valid(n):
					_LineBounds.local_rect(n)
					_read(n, "stroke_profile")).call_deferred())
	var ge := get_node_or_null("/root/GlobalEvents")
	if ge:
		# Selección: aviso inmediato (el inspector responde al clic).
		for sig in ["selection_changed", "data_selection_cleared", "object_deleted"]:
			if ge.has_signal(sig) and not ge.is_connected(sig, _on_event):
				ge.connect(sig, _on_event)
		# Transformar / estilo: llegan en RÁFAGAS (editar texto, mover,
		# efectos…): UN aviso por fotograma (antes cada uno reconstruía
		# las propiedades y sincronizaba ~35 paneles: ~12 ms por evento).
		for sig in ["object_transformed", "object_style_changed"]:
			if ge.has_signal(sig) and not ge.is_connected(sig, _on_event_burst):
				ge.connect(sig, _on_event_burst)

var _event_pending := false
## A partir de este número de objetos, los avisos se agrupan en uno por
## fotograma: con cientos de trazos, calcular las propiedades dos veces
## seguidas (selección + estilo) bloqueaba la interfaz (UX-07).
const COALESCE_FROM := 50
var _last_emit_frame := -1
var _last_emit_props: Dictionary = {}

func refresh() -> void:
	if not is_inside_tree():
		return
	_sync_selection()
	var props := current_props()
	_last_emit_frame = Engine.get_process_frames()
	_last_emit_props = props
	changed.emit(props)

func _on_event(_a = null, _b = null) -> void:
	if not is_inside_tree():
		return   # app shutting down: listeners and autoloads are leaving the tree
	if _in_post_write:
		return   # _post_write ya avisa una vez
	_sync_selection()
	if _selection.size() >= COALESCE_FROM:
		if not _event_pending:
			_event_pending = true
			_emit_coalesced.call_deferred()
		return
	# Al soltar una figura llegan selección + transformación + estilo seguidos:
	# si en el MISMO fotograma las propiedades son idénticas a las ya
	# enviadas, no se reconstruyen otra vez todos los paneles.
	var props := current_props()
	var f := Engine.get_process_frames()
	if f == _last_emit_frame and props == _last_emit_props:
		return
	_last_emit_frame = f
	_last_emit_props = props
	changed.emit(props)

func _on_event_burst(_a = null, _b = null) -> void:
	if not is_inside_tree() or _in_post_write:
		return
	if _burst_pending:
		return
	_burst_pending = true
	# En el PRÓXIMO fotograma (no call_deferred): si un oyente vuelve a
	# emitir estilo al recibir el aviso, call_deferred se encolaba en la
	# misma tanda y no terminaba nunca.
	get_tree().process_frame.connect(_emit_burst, CONNECT_ONE_SHOT)

var _burst_pending := false

func _emit_burst() -> void:
	_burst_pending = false
	if not is_inside_tree() or _in_post_write:
		return
	_sync_selection()
	var props := current_props()
	if props == _last_emit_props:
		return   # nada cambió para el inspector: no reconstruir paneles
	_last_emit_frame = Engine.get_process_frames()
	_last_emit_props = props
	changed.emit(props)

func _emit_coalesced() -> void:
	_event_pending = false
	if not is_inside_tree():
		return
	_sync_selection()
	changed.emit(current_props())

# ── selección ────────────────────────────────────────────────────────────────
func _get_move_tool():
	if not is_instance_valid(_canvas):
		_canvas = get_tree().get_first_node_in_group("_vectopen_canvas") if get_tree() else null
	if is_instance_valid(_canvas) and _canvas.has_method("get_current_tool"):
		var t = _canvas.get_current_tool()
		if t and t.has_method("get_class_name") and t.get_class_name() == "MoveTool":
			return t
	return null

func _sync_selection() -> void:
	_mt = _get_move_tool()   # solo para helpers de geometría (_global_rect, …)
	var prev := _selection.size()
	var prev_sel := _selection.duplicate()
	# FUENTE DE VERDAD: SelectionManager. `MoveTool.selected_shapes` es únicamente
	# un espejo que la herramienta mantiene; leerlo antes acoplaba el Inspector a
	# la herramienta activa y podía mostrar una selección desincronizada. Se lee
	# el manager directamente; el espejo de MoveTool queda solo como red de
	# seguridad para el caso (no real) de que el autoload no esté disponible.
	var sm := get_node_or_null("/root/SelectionManager")
	var sm_sel: Array = sm.get_selected() if (sm and sm.has_method("get_selected")) else []
	var mt_sel: Array = _mt.selected_shapes if (_mt and "selected_shapes" in _mt) else []
	if not sm_sel.is_empty() or mt_sel.is_empty():
		_selection = sm_sel.filter(func(s): return is_instance_valid(s))
	else:
		_selection = mt_sel.filter(func(s): return is_instance_valid(s))
	# También si cambia QUÉ hay seleccionado con el mismo número (texto →
	# rectángulo): antes el inspector seguía mostrando «Texto» y su tipografía.
	if _selection.size() != prev or _selection != prev_sel:
		selection_size_changed.emit(_selection.size())

func selection() -> Array:
	_sync_selection()
	return _selection

# ── lectura ──────────────────────────────────────────────────────────────────
func _bounds(shape) -> Vector2:
	if _mt and _mt.has_method("_global_rect"):
		return _mt._global_rect(shape).size
	# Sin la herramienta Mover activa (p. ej. justo tras «Crear en el centro»
	# con la de polígonos) polígonos, gotas y formas salían con W 0 · H 0.
	if shape is Node2D and shape.has_method("get_evaluated_geometry"):
		var geo: Array = shape.get_evaluated_geometry()
		var have := false
		var bb := Rect2()
		for ring in geo:
			for pt in (ring as PackedVector2Array):
				var g: Vector2 = (shape as Node2D).to_global(pt)
				if not have:
					bb = Rect2(g, Vector2.ZERO)
					have = true
				else:
					bb = bb.expand(g)
		if have:
			return bb.size
	return Vector2.ZERO

func _is_text(shape) -> bool:
	return shape.has_meta("shape_type") and String(shape.get_meta("shape_type")).begins_with("text_")

func _text_label(shape) -> Node:
	return shape.get_node_or_null("DisplayLabel")

## Color de una figura de texto: primero la meta (persistida), si no el override
## de tema del DisplayLabel, si no el default.
func _text_label_color(shape, theme_key: String, def: Color) -> Color:
	var meta_key := "text_color" if theme_key == "font_color" else "text_outline_color"
	if shape.has_meta(meta_key):
		return shape.get_meta(meta_key)
	var dl := _text_label(shape)
	if dl and dl.has_theme_color_override(theme_key):
		return dl.get_theme_color(theme_key)
	var vrt = shape.get_node_or_null("VectorRichText")
	if vrt:
		if theme_key == "font_color":
			return vrt.get_text_color()
		else:
			return vrt.get_stroke_color()
	return def

const ObjectBrushRef = preload("res://script_gdscript/shapes/object_brush.gd")

## Texto de origen (oculto) de un texto en trazado; null si no lo es.
func path_text_source(shape) -> Node:
	if not (shape is Line2D) or not shape.has_meta("brush_ref") or shape.get_parent() == null:
		return null
	var ref: Dictionary = shape.get_meta("brush_ref", {})
	var n: Node = shape.get_parent().get_node_or_null(NodePath(String(ref.get("source", ""))))
	return n if n != null and _is_text(n) else null

## Ajustes de letra que, en un texto en trazado, son de su texto de origen
## (oculto): los paneles de tipografía editan ese texto y el trazo se rehace.
const _PATH_TEXT_REDIRECT := ["text", "font_size", "font_family", "font_weight", "font_italic",
	"letter_spacing", "line_spacing", "text_align", "fill_color", "stroke_width", "stroke_color", "fill_paint", "stroke_paint",
	"text_language", "ot_liga", "ot_dlig", "ot_smcp", "ot_onum", "ot_tnum", "ot_frac", "ot_zero", "ot_ss01", "ot_swsh",
	"letter_proportions", "letter_wave", "letter_tracking_ramp"]

func _apply_script_to_text(shape) -> void:
	var vrt = shape.get_node_or_null("VectorRichText")
	if vrt:
		load("res://script_gdscript/text/text_core.gd").apply_script_settings(shape, vrt)
	var dl = shape.get_node_or_null("DisplayLabel")
	if dl is Control:
		# la etiqueta de medidas (y el respaldo sin nativo) con la misma dirección
		(dl as Control).text_direction = [Control.TEXT_DIRECTION_AUTO, Control.TEXT_DIRECTION_LTR, Control.TEXT_DIRECTION_RTL][int(load("res://script_gdscript/text/text_core.gd").DIRECTIONS.get(String(shape.get_meta("text_direction", "auto")), 0))]
		(dl as Control).language = String(shape.get_meta("text_language", ""))

func _path_text_redirect(shape, prop) -> Node:
	if prop in _PATH_TEXT_REDIRECT and shape is Line2D and shape.has_meta("brush_ref"):
		return path_text_source(shape)
	return null

## Valores de un fondo de contenedor que todavía no existe: los de un
## rectángulo recién creado (lo que tendrá en cuanto se le ponga algo).
var _layout_bg_defaults := {}

func _layout_bg_default(prop: String) -> Variant:
	if not _layout_bg_defaults.has(prop):
		var r := VectorRectangle.new()
		_layout_bg_defaults[prop] = _read(r, prop)
		r.free()
	return _layout_bg_defaults[prop]

func _read(shape, prop):
	if not is_instance_valid(shape):
		return null
	if prop == "fill_color":
		var mt := _mesh_point_target(shape)
		if not mt.is_empty():   # la muestra de relleno enseña el color del punto elegido
			return (load("res://script_gdscript/shapes/mesh_fill.gd").of(shape)["colors"] as PackedColorArray)[mt[1]]
	var ptxt := _path_text_redirect(shape, prop)
	if ptxt != null:
		return _read(ptxt, prop)
	# Contenedor (Auto Layout): relleno / trazo / redondeo son los de su fondo
	if _AutoLayoutRef.is_layout(shape) and _AutoLayoutRef.bg_prop(String(prop)):
		var lbg = _AutoLayoutRef.background(shape)
		if lbg:
			return _read(lbg, prop)
		var ldef = _AutoLayoutRef.bg_default(String(prop))
		return ldef if ldef != null else _layout_bg_default(String(prop))
	if _TableProps.handles(String(prop)):
		return _TableProps.read(shape, String(prop))
	if _BlendRef.handles(String(prop)):
		return _BlendRef.read_prop(shape, String(prop))
	if _RepeatRef.handles(String(prop)):
		return _RepeatRef.read_prop(shape, String(prop))
	if _ArtRef.handles(String(prop)):
		return _ArtRef.read_prop(shape, String(prop))
	if _AutoLayoutRef.handles(String(prop)):
		return _AutoLayoutRef.read_prop(shape, String(prop))
	if prop in ["pattern_start_piece", "pattern_corner_piece", "pattern_end_piece"]:
		# Piezas del pincel de PATRÓN de un trazo ya dibujado (1.. = nº de
		# figura de la fuente; 0 = ninguna).
		if not _is_pattern_stroke(shape):
			return null
		var bp: Dictionary = (shape.get_meta("brush_obj", {}) as Dictionary).get("params", {})
		return float(int(bp.get(String(prop).trim_prefix("pattern_"), -1)) + 1)
	if prop == "group_shadow_joint":
		# grupo en un documento con luces: una sombra conjunta o una por pieza
		if String(shape.get_meta("shape_type", "")) == "group" and not get_tree().get_nodes_in_group("_vectopen_lights").is_empty():
			return String(shape.get_meta("group_shadow", "joint")) != "separate"
		return null
	if prop == "casts_shadow":
		# «Proyecta sombra»: figuras de un documento que tiene luces
		if shape.has_method("get_effect_points") and String(shape.get_meta("shape_type", "")) != "light" \
				and not get_tree().get_nodes_in_group("_vectopen_lights").is_empty():
			return bool(shape.get_meta("casts_shadow", true))
		return null
	if String(prop).begins_with("lamp_"):
		# Luz 2D: solo existe en los objetos «Luz»
		return shape.get(prop) if String(shape.get_meta("shape_type", "")) == "light" and prop in shape else null
	# Un modelo 3D hereda relleno y trazo de VectorShape pero no los dibuja:
	# no se ofrecen (eran controles sin efecto en el inspector).
	if String(prop).begins_with("stroke_") or prop in ["fill_color", "fill_paint"]:
		if shape.has_method("rotate_orbit"):
			return null
	match prop:
		"name":       return String(shape.name).replace(" (en trazado)", "") if ObjectBrushRef.is_linked(shape) else String(shape.name)
		"pos_x":
			# doc-space para VectorShape (misma fuente que los campos X/Y del
			# bounding box) → invariante: inspector y caja muestran lo mismo.
			return shape.get_doc_position().x if shape is VectorShape else shape.global_position.x
		"pos_y":
			return shape.get_doc_position().y if shape is VectorShape else shape.global_position.y
		"rotation":
			return snappedf(rad_to_deg(shape.get_doc_rotation() if shape is VectorShape else shape.global_rotation), 0.01)
		"opacity":    return shape.modulate.a
		"visible":    return shape.visible
		"width":
			if _is_text(shape): return float(shape.get_meta("width", 350.0))
			if "artboard_size" in shape: return (shape.artboard_size as Vector2).x
			if "size" in shape: return (shape.get("size") as Vector2).x
			# en un trazo `width` es el GROSOR: su ancho es el de su caja
			if "width" in shape and not (shape is Line2D): return float(shape.get("width"))
			return _bounds(shape).x
		"height":
			if _is_text(shape): return float(shape.get_meta("height", 65.0))
			if "artboard_size" in shape: return (shape.artboard_size as Vector2).y
			if "size" in shape: return (shape.get("size") as Vector2).y
			if "height" in shape: return float(shape.get("height"))
			return _bounds(shape).y
		"fill_color":
			if _is_text(shape): return _text_label_color(shape, "font_color", Color.BLACK)
			if "fill_color" in shape: return shape.fill_color
			if shape is Polygon2D: return shape.color
			# pincel: su relleno PROPIO (el color del cuerpo es el del trazo)
			if shape is Line2D: return BrushFill.color_of(shape)
			return null
		"stroke_color":
			if _is_text(shape):
				if shape.has_meta("stroke_color"): return shape.get_meta("stroke_color")
				return _text_label_color(shape, "font_outline_color", Color.BLACK)
			if "stroke_color" in shape: return shape.stroke_color
			if shape is Line2D: return shape.default_color
			return null
		"stroke_width":
			# Texto en trazado: su anchura es el alto del texto, no un grosor
			# (el panel de trazo la reescribía y dejaba un deshacer fantasma).
			if shape is Line2D and shape.has_meta("brush_ref"):
				return null
			if _is_text(shape):
				if shape.has_meta("stroke_width"): return float(shape.get_meta("stroke_width"))
				return float(shape.get_meta("text_outline", 0))
			if "stroke_width" in shape: return shape.stroke_width
			if shape is Line2D: return shape.width
			return null
		"text_orientation":
			if _is_text(shape): return String(shape.get_meta("text_orientation", "horizontal"))
			return null
		"text_direction":
			if _is_text(shape): return String(shape.get_meta("text_direction", "auto"))
			return null
		"text_language":
			if _is_text(shape): return String(shape.get_meta("text_language", ""))
			return null
		"ot_liga", "ot_dlig", "ot_smcp", "ot_onum", "ot_tnum", "ot_frac", "ot_zero", "ot_ss01", "ot_swsh":
			if _is_text(shape):
				return bool((shape.get_meta("ot_features", {}) as Dictionary).get(prop, prop == "ot_liga"))
			return null
		"text_align":
			if _is_text(shape): return String(shape.get_meta("text_align", "left"))
			return null
		"text_valign":
			if _is_text(shape): return String(shape.get_meta("text_valign", "top"))
			return null
		"text":
			if _is_text(shape): return String(shape.get_meta("text", ""))
			return null
		"corner_radius":
			if "corner_radius" in shape: return shape.corner_radius
			return null
		"corner_tl":
			if "corner_tl" in shape: return shape.corner_tl
			return null
		"corner_style":
			if "corner_style" in shape and shape is VectorRectangle:
				return VectorRectangle.CORNER_STYLES[int(shape.corner_style)]
			return null
		"corner_style_tl", "corner_style_tr", "corner_style_br", "corner_style_bl":
			if shape is VectorRectangle:
				var ki := ["corner_style_tl", "corner_style_tr", "corner_style_br", "corner_style_bl"].find(prop)
				return VectorRectangle.CORNER_STYLES[int(shape.corner_styles[ki])]
			return null
		"corner_tr":
			if "corner_tr" in shape: return shape.corner_tr
			return null
		"corner_br":
			if "corner_br" in shape: return shape.corner_br
			return null
		"corner_bl":
			if "corner_bl" in shape: return shape.corner_bl
			return null
		"font_size":
			if _is_text(shape): return float(shape.get_meta("font_size", 24))
			return null
		"line_spacing":
			if _is_text(shape): return float(shape.get_meta("line_spacing", _TEXT_META_DEFAULT["line_spacing"]))
			return null
		"letter_spacing":
			if _is_text(shape): return float(shape.get_meta("letter_spacing", 0))
			return null
		"indent_left":
			if _is_text(shape): return float(shape.get_meta("indent_left", 0))
			return null
		"indent_right":
			if _is_text(shape): return float(shape.get_meta("indent_right", 0))
			return null
		"indent_first":
			if _is_text(shape): return float(shape.get_meta("indent_first", 0))
			return null
		"space_before", "space_after", "list_indent":
			if _is_text(shape): return float(shape.get_meta(prop, 0))
			return null
		"tab_stops":
			if _is_text(shape): return String(shape.get_meta("tab_stops", ""))
			return null
		"drop_cap":
			# solo en marcos: en un texto suelto no hay líneas que la rodeen
			if _is_text_frame(shape): return float(shape.get_meta(prop, 0))
			return null
		"drop_cap_chars", "drop_cap_gap":
			if _is_text_frame(shape) and int(shape.get_meta("drop_cap", 0)) >= 2:
				return float(shape.get_meta(prop, 1 if prop == "drop_cap_chars" else 0))
			return null
		"list_type":
			if _is_text(shape): return String(shape.get_meta("list_type", "none"))
			return null
		"list_start":
			# solo tiene sentido en las listas numeradas
			if _is_text(shape) and TextCore.list_is_numbered(shape): return float(shape.get_meta("list_start", 1))
			return null
		"columns":
			# VAL-08: solo los MARCOS de texto se reparten en columnas (en un
			# texto de punto la opción salía y no hacía nada).
			if _is_text_frame(shape): return int(shape.get_meta("columns", 1))
			return null
		"column_gap":
			if _is_text_frame(shape): return float(shape.get_meta("column_gap", 20.0))
			return null
		"font_family":
			if _is_text(shape): return String(shape.get_meta("font_family", "Inter"))
			return null
		"font_weight":
			if _is_text(shape): return int(shape.get_meta("font_weight", 400))
			return null
		"font_italic":
			if _is_text(shape): return bool(shape.get_meta("font_italic", false))
			return null
		"letter_proportions", "letter_wave", "letter_tracking_ramp":
			if _is_text(shape):
				var lv = shape.get_meta(prop, {})
				return (lv as Dictionary).duplicate() if lv is Dictionary else {}
			return null
		"fill_paint":
			return _read_fill_paint(shape)
		"stroke_paint":
			return _read_stroke_paint(shape)
		"stroke_cap_start":
			if "stroke_cap_start" in shape: return int(shape.stroke_cap_start)
			if shape is Line2D: return int(shape.begin_cap_mode)
			if shape.has_meta("stroke_cap_start"): return int(shape.get_meta("stroke_cap_start"))
			return 0
		"stroke_cap_end":
			if "stroke_cap_end" in shape: return int(shape.stroke_cap_end)
			if shape is Line2D: return int(shape.end_cap_mode)
			if shape.has_meta("stroke_cap_end"): return int(shape.get_meta("stroke_cap_end"))
			return 0
		"stroke_style":
			if "stroke_style" in shape: return int(shape.stroke_style)
			if shape.has_meta("stroke_style"): return int(shape.get_meta("stroke_style"))
			return 0
		"stroke_pointer_start":
			if "stroke_pointer_start" in shape: return int(shape.stroke_pointer_start)
			if shape.has_meta("stroke_pointer_start"): return int(shape.get_meta("stroke_pointer_start"))
			return 0
		"stroke_pointer_end":
			if "stroke_pointer_end" in shape: return int(shape.stroke_pointer_end)
			if shape.has_meta("stroke_pointer_end"): return int(shape.get_meta("stroke_pointer_end"))
			return 0
		"stroke_bias":
			if "stroke_bias" in shape: return PackedVector2Array(shape.stroke_bias)
			if shape is Line2D: return PackedVector2Array(shape.get_meta("stroke_bias", PackedVector2Array()))
			return null
		"stroke_profile":
			if "stroke_profile" in shape: return PackedVector2Array(shape.stroke_profile)
			if shape is Line2D and not shape.has_meta("stroke_profile"):
				# Sin perfil propio: el normalizado por defecto, calculado una vez
				# (con 1000 trazos, normalizarlo en cada lectura costaba ~45 ms).
				if _default_profile.is_empty():
					_default_profile = StrokeProfile.normalize(PackedVector2Array())
				return _default_profile
			if shape is Line2D or shape.has_meta("stroke_profile"):
				# Normalizado cacheado por trazo (se recalcula si cambia el perfil).
				var src: PackedVector2Array = shape.get_meta("stroke_profile", PackedVector2Array())
				var cache = shape.get_meta("_vo_profile_norm") if shape.has_meta("_vo_profile_norm") else null
				if cache is Array and (cache as Array).size() == 2 and cache[0] == src:
					return cache[1]
				var norm: PackedVector2Array = StrokeProfile.normalize(src)
				shape.set_meta("_vo_profile_norm", [src, norm])
				return norm
			return null
		"stroke_pointer_scale":
			if "stroke_pointer_scale" in shape: return float(shape.stroke_pointer_scale)
			return null
		"stroke_align":
			if "stroke_align" in shape: return int(shape.stroke_align)
			if shape.has_meta("stroke_align"): return int(shape.get_meta("stroke_align"))
			return 0
		"stroke_dash_len":
			if "stroke_dash_len" in shape: return float(shape.stroke_dash_len)
			if shape.has_meta("stroke_dash_len"): return float(shape.get_meta("stroke_dash_len"))
			return 12.0
		"stroke_dash_gap":
			if "stroke_dash_gap" in shape: return float(shape.stroke_dash_gap)
			if shape.has_meta("stroke_dash_gap"): return float(shape.get_meta("stroke_dash_gap"))
			return 8.0
		"stroke_join":
			if "stroke_join" in shape: return int(shape.stroke_join)
			return null
		"stroke_dash_offset":
			if "stroke_dash_offset" in shape: return float(shape.stroke_dash_offset)
			return null
		"stroke_dash_pattern":
			# Como texto «12 4 2 4» (vacío = guion / hueco).
			if "stroke_dash_pattern" in shape: return StrokeGeomRef.pattern_text(shape.stroke_dash_pattern)
			return null
		"stroke_behind_fill":
			if "stroke_behind_fill" in shape: return bool(shape.stroke_behind_fill)
			return null
		"stroke_miter_limit":
			# Solo tiene efecto con unión en inglete (la interfaz lo atenúa).
			if "stroke_miter_limit" in shape:
				return float(shape.stroke_miter_limit)
			return null
		"effects":
			if "effects" in shape and shape.effects is Array:
				return shape.effects.duplicate(true)
			if shape.has_meta("effects") and shape.get_meta("effects") is Array:
				return shape.get_meta("effects").duplicate(true)
			return []
		"filters":
			return FilterFx.get_filters(shape).duplicate(true)
		"custom_shader":
			var cs = shape.get_meta("custom_shader", {}) if shape.has_meta("custom_shader") else {}
			return (cs as Dictionary).duplicate(true) if cs is Dictionary else {}
		"shape_mode":
			if "shape_mode" in shape: return String(shape.shape_mode)
			return null
		"start_angle_deg":
			if "start_angle_deg" in shape: return float(shape.start_angle_deg)
			return null
		"end_angle_deg":
			if "end_angle_deg" in shape: return float(shape.end_angle_deg)
			return null
		"inner_radius_ratio":
			if "inner_radius_ratio" in shape: return float(shape.inner_radius_ratio)
			return null
		"points_count":
			if "points_count" in shape: return int(shape.points_count)
			return null
		"sides":
			# Solo un polígono REGULAR tiene «lados» que editar; una gota o
			# una forma libre no (el Inspector tampoco lo muestra).
			if "sides" in shape and not shape.has_meta("drop_radius") and bool(shape.get("is_regular")):
				return int(shape.sides)
			return null
		"is_regular":
			# La gota es paramétrica: hacerla «regular» la convertía en un
			# polígono y deshacer no la devolvía.
			if shape.has_meta("drop_radius"):
				return null
			if "is_regular" in shape: return bool(shape.is_regular)
		"poly_angle", "poly_aspect", "inner_corner_radius", "star_angle", "bulge", "bulge_skew", "twist", "radial_twist", "alt_radius", "alt_angle", "lame_exp", "wave_amp", "wave_phase", "taper_x", "taper_y", "corner_round":
			if prop in shape: return float(shape.get(prop))
			return null
		"wave_freq":
			if prop in shape: return int(shape.get(prop))
			return null
		"drop_curvature":
			if shape.has_meta("drop_curvature"): return float(shape.get_meta("drop_curvature"))
			return null
		"brush_texture", "brush_texture_mode", "brush_texture_scale", "brush_texture_strength":
			# Textura dentro de un trazo de pincel (VGSE fase 4). Sin textura,
			# solo se ofrece el selector (el resto de filas se ocultan).
			if not (shape is Line2D and shape.get_node_or_null("StrokeRender") != null):
				return null
			var tx: Dictionary = shape.get_meta("brush_texture", {}) if shape.has_meta("brush_texture") else {}
			match prop:
				"brush_texture": return String(tx.get("name", "none"))
				"brush_texture_mode": return _opt(tx.is_empty(), String(tx.get("mode", "along")))
				"brush_texture_scale": return _opt(tx.is_empty(), float(tx.get("scale", 1.0)))
				_: return _opt(tx.is_empty(), float(tx.get("strength", 1.0)))
		"brush_texture_image":
			# Ruta de la imagen de la textura ("" = ninguna): en cualquier trazo
			# de pincel (con null, apply() la descartaba si aún no había imagen).
			if not (shape is Line2D and shape.get_node_or_null("StrokeRender") != null):
				return null
			var ti: Dictionary = shape.get_meta("brush_texture", {}) if shape.has_meta("brush_texture") else {}
			return String(ti.get("path", "")) if String(ti.get("name", "")) == "image" else ""
		"blend_mode":
			# Modo de fusión de la capa (panel Capas): etiqueta del desplegable.
			if not (shape is CanvasItem) or "artboard_size" in shape:
				return null
			return _BlendModes.label_of(shape)
		"brush_nib_angle":
			# Ángulo de la plumilla plana de un trazo CALIGRÁFICO (encargo 20).
			if not (shape is Line2D and String(shape.get_meta("brush_style", "")) == "calligraphy"):
				return null
			return float(shape.get_meta("nib_angle", 45.0))
		"brush_color_jitter":
			if not (shape is Line2D and shape.get_node_or_null("StrokeRender") != null):
				return null
			return float(shape.get_meta("brush_color_jitter", 0.0)) if shape.has_meta("brush_color_jitter") else 0.0
		"brush_geo", "brush_geo_amount", "brush_geo_size":
			# Efecto geométrico del trazo de pincel (VGSE fase 5).
			if not (shape is Line2D and shape.get_node_or_null("StrokeRender") != null):
				return null
			var gx: Dictionary = shape.get_meta("brush_geo", {}) if shape.has_meta("brush_geo") else {}
			match prop:
				"brush_geo": return String(gx.get("type", "none"))
				"brush_geo_amount": return _opt(gx.is_empty(), float(gx.get("amount", 0.5)))
				_: return _opt(gx.is_empty(), float(gx.get("size", 1.5)))
		"path_text_align", "path_text_offset", "path_text_flip":
			# Texto en trazado (VGSE fase 3): parámetros del trazo enlazado.
			if not (shape is Line2D and shape.has_meta("brush_ref")):
				return null
			var prm: Dictionary = (shape.get_meta("brush_obj", {}) as Dictionary).get("params", {})
			match prop:
				"path_text_align":
					var a := float(prm.get("align", 0.0))
					return "end" if a > 0.75 else ("center" if a > 0.25 else "start")
				"path_text_offset": return float(prm.get("offset", 0.0))
				_: return bool(prm.get("flip", false))
		"path_text_spacing", "path_text_start", "path_text_end":
			if not (shape is Line2D and shape.has_meta("brush_ref")):
				return null
			var prm2: Dictionary = (shape.get_meta("brush_obj", {}) as Dictionary).get("params", {})
			match prop:
				"path_text_spacing": return float(prm2.get("tracking", 0.0))
				"path_text_start": return float(prm2.get("start_at", 0.0))
				_: return float(prm2.get("end_at", 1.0))
		"path_text_valign", "path_text_reverse":
			if not (shape is Line2D and shape.has_meta("brush_ref")):
				return null
			var prm4: Dictionary = (shape.get_meta("brush_obj", {}) as Dictionary).get("params", {})
			if prop == "path_text_valign":
				return String(prm4.get("valign", "baseline"))
			return bool(prm4.get("reverse", false))
		"path_text_overflow":
			if not (shape is Line2D and shape.has_meta("brush_ref")):
				return null
			return String(((shape.get_meta("brush_obj", {}) as Dictionary).get("params", {}) as Dictionary).get("overflow", "fit"))
		"path_text_shift":
			if not (shape is Line2D and shape.has_meta("brush_ref")):
				return null
			return float(((shape.get_meta("brush_obj", {}) as Dictionary).get("params", {}) as Dictionary).get("shift", 0.0))
		"path_text_range":
			# inicio y final juntos (tiradores del lienzo: un solo deshacer)
			if not (shape is Line2D and shape.has_meta("brush_ref")):
				return null
			var prm3: Dictionary = (shape.get_meta("brush_obj", {}) as Dictionary).get("params", {})
			return Vector2(float(prm3.get("start_at", 0.0)), float(prm3.get("end_at", 1.0)))
		"path_text_content", "path_text_size":
			# El texto de origen (oculto) de un texto en trazado.
			var tsrc := path_text_source(shape)
			if tsrc == null:
				return null
			return _read(tsrc, "text" if prop == "path_text_content" else "font_size")
		"model_path":
			if "model_path" in shape: return String(shape.model_path)
			return null
		"light_preset", "model_shadows", "light_color", "ambient_energy", "camera_ortho", "shadow_softness":
			return shape.get(prop) if prop in shape else null
		"extrude_material":
			# también las figuras 3D básicas (cubo, esfera…) tienen material
			if (shape.has_method("is_extruded") and shape.is_extruded()) or (shape.has_method("is_primitive") and shape.is_primitive()):
				return shape.get(prop)
			return null
		"ground_shadow", "ground_shadow_strength":
			return shape.get(prop) if prop in shape else null
		"extrude_depth", "extrude_bevel", "extrude_material", "mode3d", "revolve_angle", "revolve_axis", "revolve_sides", "bevel_shape":
			# solo los modelos que salen de un vector (no un .glb importado)
			if shape.has_method("is_extruded") and shape.is_extruded():
				return shape.get(prop)
			return null
		"model_rotation_x":
			if "model_rotation" in shape: return float(shape.model_rotation.x)
			return null
		"model_rotation_y":
			if "model_rotation" in shape: return float(shape.model_rotation.y)
			return null
		"model_rotation_z":
			if "model_rotation" in shape: return float(shape.model_rotation.z)
			return null
		"camera_distance":
			if "camera_distance" in shape: return float(shape.camera_distance)
			return null
		"camera_fov":
			if "camera_fov" in shape: return float(shape.camera_fov)
			return null
		"light_energy":
			if "light_energy" in shape: return float(shape.light_energy)
			return null
		"light_rotation_x":
			if "light_rotation" in shape: return float(shape.light_rotation.x)
			return null
		"light_rotation_y":
			if "light_rotation" in shape: return float(shape.light_rotation.y)
			return null
	return null

## Devuelve el relleno como {type:"solid"|"linear"|"radial", ...}. null si la
## figura no tiene concepto de relleno.
func _read_fill_paint(shape, line_body: bool = false) -> Variant:
	# pincel: «relleno» = su relleno propio; el cuerpo es el TRAZO
	if shape is Line2D and not line_body:
		return {"type": "solid", "color": BrushFill.color_of(shape)}
	if _has_shape_gradient(shape):
		var g: Gradient = shape.fill_gradient
		var stops: Array = []
		for i in g.get_point_count():
			stops.append([g.get_offset(i), g.get_color(i)])
		var g_kind := "linear"
		if int(shape.fill_gradient_type) == 1:
			g_kind = "radial"
		elif int(shape.fill_gradient_type) == 2:
			g_kind = "conic"
		elif int(shape.fill_gradient_type) == 3:
			g_kind = "diamond"
		elif int(shape.fill_gradient_type) == 4:
			g_kind = "box"
		elif int(shape.fill_gradient_type) == 5:
			g_kind = "spiral"
		elif int(shape.fill_gradient_type) == 6:
			g_kind = "reflected"
		return {
			"type": g_kind,
			"angle": float(shape.fill_gradient_angle),
			"p0": shape.get_gradient_p0_norm(),
			"p1": shape.get_gradient_p1_norm(),
			"stops": stops,
		}
	# Trazo de pincel con degradado 2D (tecla G): su render lo expone igual
	# que una figura. Antes se leía "sólido" y ColorCore apagaba el modo
	# degradado en el acto (los dos puntos no llegaban a verse).
	var brr: Node = shape.get_node_or_null("StrokeRender") if shape is Line2D else null
	if brr and brr.has_gradient_fill():
		var bg: Gradient = brr.fill_gradient
		var bstops: Array = []
		for i in bg.get_point_count():
			bstops.append([bg.get_offset(i), bg.get_color(i)])
		return {
			"type": "radial" if int(brr.fill_gradient_type) == 1 else "linear",
			"angle": float(brr.fill_gradient_angle),
			"p0": brr.get_gradient_p0_norm(),
			"p1": brr.get_gradient_p1_norm(),
			"stops": bstops,
		}
	if shape is Line2D and shape.gradient is Gradient and shape.gradient.get_point_count() >= 2:
		var lg: Gradient = shape.gradient
		var ls: Array = []
		for i in lg.get_point_count():
			ls.append([lg.get_offset(i), lg.get_color(i)])
		return {"type": "linear", "angle": 0.0, "stops": ls}
	if _is_text(shape):
		if shape.has_meta(TEXT_GRAD_META):
			return (shape.get_meta(TEXT_GRAD_META) as Dictionary).duplicate(true)
		return {"type": "solid", "color": _text_label_color(shape, "font_color", Color.BLACK)}
	if "fill_color" in shape:
		return {"type": "solid", "color": shape.fill_color}
	if shape is Polygon2D:
		return {"type": "solid", "color": shape.color}
	if shape is Line2D:
		return {"type": "solid", "color": shape.default_color}
	return null

## {prop: {value, mixed}} para la selección actual. {} si no hay selección.
## Propiedades que se pueden leer en cada TIPO de objeto (clase + script +
## shape_type), calculadas una vez. Con selecciones grandes solo se leen esas:
## un trazo de pincel no tiene ~45 de las ~60 propiedades.
var _kind_props := {}
var _default_profile := PackedVector2Array()
const _LineBounds = preload("res://script_gdscript/utils/line_bounds.gd")

func _kind_of(s) -> String:
	var sc = s.get_script()
	# shape_kind y «regular» cambian qué propiedades tiene (una gota es un
	# polígono irregular con curvatura; un polígono irregular no tiene lados).
	return "%s|%s|%s|%s|%s" % [s.get_class(), sc.resource_path if sc else "", String(s.get_meta("shape_type", "")),
		String(s.get_meta("shape_kind", "")), str(s.get("is_regular"))]

func _props_for(s) -> Dictionary:
	var k := _kind_of(s)
	if not _kind_props.has(k):
		var d := {}
		for p in PROPS:
			if _read(s, p) != null:
				d[p] = true
		_kind_props[k] = d
	return _kind_props[k]

## Selecciones ENORMES (miles): el inspector decide qué mostrar con una
## MUESTRA repartida por toda la selección (primero, último y ~600 entre
## medias). Leer las ~60 propiedades de 10 000 objetos costaba 600 ms en cada
## cambio de selección. Aplicar un valor sigue llegando a TODOS.
const SAMPLE_FROM := 1500
const SAMPLE_SIZE := 600

func _sampled(sel: Array) -> Array:
	if sel.size() < SAMPLE_FROM:
		return sel
	var out: Array = []
	var step := float(sel.size() - 1) / float(SAMPLE_SIZE - 1)
	for i in SAMPLE_SIZE:
		out.append(sel[int(round(i * step))])
	return out

func current_props() -> Dictionary:
	var out := {}
	if _selection.is_empty():
		return out
	var large := _selection.size() >= COALESCE_FROM
	var relevant := {}
	var per_shape: Array = []   # propiedades de cada objeto (compartidas por tipo)
	var valid_sel: Array = []
	if large:
		for s in _sampled(_selection):
			if is_instance_valid(s):
				var d: Dictionary = _props_for(s)
				valid_sel.append(s)
				per_shape.append(d)
				relevant.merge(d)
	for prop in PROPS:
		if large and not relevant.has(prop):
			continue
		var vals := []
		var mixed := false
		var shapes: Array = valid_sel if large else _selection
		for si in shapes.size():
			var s = shapes[si]
			if large and not (per_shape[si] as Dictionary).has(prop):
				continue
			var v = _read(s, prop)
			if v != null:
				if vals.is_empty():
					vals.append(v)
				elif not _approx_eq(v, vals[0]):
					mixed = true
					# Ya es «mixto»: con muchos objetos no hace falta leer el resto.
					if large:
						break
		if vals.is_empty():
			continue
		# nombre solo tiene sentido con selección única
		if prop == "name" and _selection.size() > 1:
			continue
		out[prop] = {"value": vals[0], "mixed": mixed}
	_overlay_editing_style(out)
	return out

## Editando un texto: los paneles muestran el formato de las LETRAS
## seleccionadas (o junto al cursor), no el del objeto entero. Así el panel
## Texto y el panel Tipografía coinciden también a mitad de edición.
func _overlay_editing_style(out: Dictionary) -> void:
	var st := TextCore.selection_style(get_tree())
	if st.is_empty() or not (st["shape"] in _selection):
		return
	out["font_size"] = {"value": float(st["size"]), "mixed": false}
	out["font_weight"] = {"value": int(st["weight"]), "mixed": false}
	out["font_italic"] = {"value": bool(st["italic"]), "mixed": false}
	if st.has("color"):
		out["fill_color"] = {"value": st["color"], "mixed": false}
	if st.has("stroke_width"):
		out["stroke_width"] = {"value": float(st["stroke_width"]), "mixed": false}
	if st.has("stroke_color"):
		out["stroke_color"] = {"value": st["stroke_color"], "mixed": false}

## Mientras se edita texto, avisar a los paneles cuando cambian la
## selección / cursor / formato de las letras (sin esto solo se enteraban al
## salir de la edición). Comparación barata por fotograma.
var _edit_key := ""

var _pages_sig := ""
var _pages_tick := 0

func _process(_dt: float) -> void:
	# VAL-01: al cambiar las páginas (añadir, borrar, reordenar, abrir) se
	# recalculan los números de página de los textos con {pág} / {total}.
	_pages_tick += 1
	if _pages_tick % 20 == 0 and is_inside_tree():
		var sig := PageFields.signature(get_tree())
		if sig != _pages_sig:
			_pages_sig = sig
			PageFields.refresh_all(get_tree())
	var vp := get_viewport() if is_inside_tree() else null
	var fo := vp.gui_get_focus_owner() if vp else null
	if fo == null and _edit_key == "":
		return
	var st := TextCore.selection_style(get_tree()) if is_inside_tree() else {}
	var key := ""
	if not st.is_empty():
		# Solo el FORMATO visible (no la posición del cursor): mover el cursor
		# o escribir sin cambiar de estilo no repinta todos los paneles
		# (costaba ~6 ms por tecla).
		key = "%d|%s|%s|%s|%s|%s|%s" % [st["shape"].get_instance_id(), st["size"], st["weight"],
			st["italic"], st.get("underline", false), st.get("color", ""), st.get("stroke_width", "")]
	if key != _edit_key:
		var was_editing := _edit_key != ""
		_edit_key = key
		if key != "" or was_editing:
			_sync_selection()
			changed.emit(current_props())

func _approx_eq(a, b) -> bool:
	if a is float and b is float: return is_equal_approx(a, b)
	if a is int and b is int: return a == b
	if a is Vector2 and b is Vector2: return a.is_equal_approx(b)
	if a is Color and b is Color: return a.is_equal_approx(b)
	if a is Array and b is Array: return a == b
	if a is Dictionary and b is Dictionary: return a == b
	return a == b

# ── escritura (con undo) ─────────────────────────────────────────────────────
## Aplica `value` a `prop` en TODAS las figuras seleccionadas, en UNA acción de
## undo. No hace nada si el valor no cambia.
## [shape, editor, start, end] del texto EN EDICIÓN con selección no vacía.
## Vacío si no hay (entonces color/tamaño van al bloque entero, como siempre).
func _editing_text_range() -> Array:
	var canvas = get_tree().get_first_node_in_group("_vectopen_canvas") if get_tree() else null
	if canvas == null or not ("current_tool" in canvas):
		return []
	var t = canvas.current_tool
	# OJO: bool(null) no existe como constructor: null-check explícito.
	var _ed_flag = t.get("is_editing") if t != null else null
	if t == null or _ed_flag == null or not bool(_ed_flag):
		return []
	var raw: Variant = t.get("current_editing_shape")
	if not is_instance_valid(raw) or not (raw is Node2D):
		return []
	var shape: Node2D = raw
	var ed: TextEdit = shape.get_node_or_null("TitleEdit")
	if ed == null:
		ed = shape.get_node_or_null("MultiLineEdit")
	if ed == null or not ed.visible:
		return []
	var sel = TextCore.sel_range(ed)
	if sel == null or int(sel["end"]) <= int(sel["start"]):
		return []
	return [shape, ed, int(sel["start"]), int(sel["end"])]

## Color/tamaño sobre la PALABRA seleccionada (runs, con undo propio).
## Devuelve true si lo enrutó (apply() entonces no toca el bloque).
func apply_text_range(prop: String, value) -> bool:
	if not (prop in ["fill_color", "font_size", "stroke_color", "stroke_width"]):
		return false
	var ctx := _editing_text_range()
	if ctx.is_empty():
		return false
	var shape: Node2D = ctx[0]
	var ed: TextEdit = ctx[1]
	var start: int = ctx[2]
	var end: int = ctx[3]
	var before: Array = (shape.get_meta("runs", []) as Array).duplicate(true)
	var mutator: Callable
	if prop == "fill_color":
		var c := value as Color
		mutator = func(r: Dictionary) -> Dictionary:
			r["color"] = c
			return r
	elif prop == "font_size":
		var sz := clampf(float(value), 4.0, 400.0)
		mutator = func(r: Dictionary) -> Dictionary:
			r["size"] = sz
			return r
	elif prop == "stroke_color":
		var c := value as Color
		mutator = func(r: Dictionary) -> Dictionary:
			r["stroke_color"] = c
			return r
	elif prop == "stroke_width":
		var w := maxf(0.0, float(value))
		mutator = func(r: Dictionary) -> Dictionary:
			r["stroke_width"] = w
			return r
	var dl := shape.get_node_or_null("DisplayLabel")
	var sync_tool_size := func() -> void:
		if ed.syntax_highlighter:
			ed.syntax_highlighter.clear_highlighting_cache()
		ed.queue_redraw()
		var canvas = get_tree().get_first_node_in_group("_vectopen_canvas") if get_tree() else null
		var t = canvas.current_tool if canvas and ("current_tool" in canvas) else null
		if t:
			if t.has_method("_update_shape_meta_size"):
				t._update_shape_meta_size(shape)
			elif t.has_method("_fit_height_to_text"):
				t._fit_height_to_text(shape, ed.text)
	var do_fn := func() -> void:
		TextRuns.apply_range(shape, dl, ed.text.length(), start, end, mutator)
		if dl and dl.has_method("apply_stroke_meta"):
			dl.apply_stroke_meta()
		sync_tool_size.call()
		_post_write()
	var undo_fn := func() -> void:
		shape.set_meta("runs", before)
		if dl and dl.has_method("set_rich_runs"):
			dl.set_rich_runs(before)
		if dl and dl.has_method("apply_stroke_meta"):
			dl.apply_stroke_meta()
		sync_tool_size.call()
		_post_write()
	var hm := get_node_or_null("/root/HistoryManager")
	if hm and hm.has_method("register_action"):
		hm.register_action("Inspector · %s (selección)" % prop)
		hm.add_do(do_fn)
		hm.add_undo(undo_fn)
		hm.commit()
	do_fn.call()
	return true

## Propiedades de LETRA: con texto seleccionado en el editor nativo se aplican
## SOLO a la selección (como Word/InDesign); el resto del texto no cambia.
const _CHAR_PROPS := ["fill_color", "font_size", "stroke_color", "stroke_width", "font_weight",
	"font_italic", "underline", "strikethrough", "letter_spacing", "baseline_shift", "font_family"]

## [shape, vrt, inicio, fin] del texto EN EDICIÓN con letras seleccionadas
## en el editor nativo; vacío si no hay selección.
func _native_text_selection() -> Array:
	var ctx := TextCore.editing_context(get_tree())
	if ctx.is_empty() or not (ctx[1] is Object) or not ctx[1].has_method("get_runs_meta"):
		return []
	var vrt = ctx[1]
	var sel: Vector2i = vrt.get_selection_range()
	var a := mini(sel.x, sel.y)
	var b := maxi(sel.x, sel.y)
	if b <= a:
		return []
	return [ctx[0], vrt, a, b]

## Aplica `prop` a las letras seleccionadas (tramos del editor nativo), con
## deshacer. Devuelve true si lo hizo.
func apply_text_selection(prop: String, value) -> bool:
	if not (prop in _CHAR_PROPS):
		return false
	var ctx := _native_text_selection()
	if ctx.is_empty():
		return false
	var shape: Node2D = ctx[0]
	var vrt = ctx[1]
	var a: int = ctx[2]
	var b: int = ctx[3]
	var base_family := String(shape.get_meta("font_family", ""))
	var mut: Callable
	match prop:
		"fill_color":
			mut = func(r: Dictionary) -> void: r["color"] = value as Color
		"font_size":
			mut = func(r: Dictionary) -> void: r["size"] = clampf(float(value), 4.0, 400.0)
		"stroke_color":
			mut = func(r: Dictionary) -> void:
				r["stroke_color"] = value as Color
				if float(r.get("stroke_width", 0.0)) <= 0.0:
					r["stroke_width"] = maxf(1.0, float(shape.get_meta("stroke_width", 1.0)))
		"stroke_width":
			mut = func(r: Dictionary) -> void:
				r["stroke_width"] = maxf(0.0, float(value))
				if not r.has("stroke_color"):
					r["stroke_color"] = shape.get_meta("stroke_color", Color.BLACK)
		"font_weight":
			mut = func(r: Dictionary) -> void:
				r["weight"] = clampi(int(value), 100, 900)
				r["bold"] = int(value) >= 700
		"font_italic":
			mut = func(r: Dictionary) -> void: r["italic"] = bool(value)
		"underline":
			mut = func(r: Dictionary) -> void: r["underline"] = bool(value)
		"strikethrough":
			mut = func(r: Dictionary) -> void: r["strikethrough"] = bool(value)
		"letter_spacing":
			mut = func(r: Dictionary) -> void: r["letter_spacing"] = float(value)
		"baseline_shift":
			mut = func(r: Dictionary) -> void: r["baseline_shift"] = float(value)
		"font_family":
			mut = func(r: Dictionary) -> void:
				var f := String(value)
				if f == "" or f == base_family:
					r.erase("family")
				else:
					r["family"] = f
	var before: Array = (vrt.get_runs_meta() as Array).duplicate(true)
	var after: Array = []
	var pos := 0
	for r in TextRuns.split_runs(before.duplicate(true), [a, b]):
		var rr: Dictionary = (r as Dictionary).duplicate()
		var l := int(rr.get("length", 0))
		if pos >= a and pos < b:
			mut.call(rr)
		after.append(rr)
		pos += l
	after = TextRuns.merge_runs(after)
	# Sin cambios (p. ej. un panel que se sincroniza y reaplica el mismo
	# valor): nada de historial ni avisos — si no, rebotes y pasos fantasma.
	if var_to_str(after) == var_to_str(TextRuns.merge_runs(before.duplicate(true))):
		return true
	_text_tool_call("checkpoint_text_edit")
	var set_runs := func(runs: Array) -> void:
		if not is_instance_valid(shape):
			return
		TextCore.register_run_fonts(vrt, runs)
		vrt.set_runs_meta(runs)
		shape.set_meta("runs", runs.duplicate(true))
		var dl := _text_label(shape)
		if dl and dl.has_method("set_rich_runs"):
			dl.set_rich_runs(runs)
		vrt.queue_redraw()
		_refit_text_shape(shape)
		_post_write()
	var hm := get_node_or_null("/root/HistoryManager")
	if hm and hm.has_method("register_action"):
		hm.register_action("Texto · %s (selección)" % prop)
		hm.add_do(func() -> void: set_runs.call(after))
		hm.add_undo(func() -> void: set_runs.call(before))
		hm.commit()
	set_runs.call(after)
	_text_tool_call("reset_text_checkpoint")
	return true

func _text_tool_call(m: String) -> void:
	var canvas = get_tree().get_first_node_in_group("_vectopen_canvas") if get_tree() else null
	var t = canvas.current_tool if canvas and ("current_tool" in canvas) else null
	if t and t.has_method(m):
		t.call(m)

## Mayúsculas / minúsculas / tipo título / invertir: con letras
## seleccionadas en edición, SOLO esas; si no, el texto entero de cada
## objeto seleccionado. Con deshacer.
func apply_case(mode: String) -> void:
	var ctx := _native_text_selection()
	if not ctx.is_empty():
		var shape: Node2D = ctx[0]
		var vrt = ctx[1]
		var a: int = ctx[2]
		var b: int = ctx[3]
		_text_tool_call("checkpoint_text_edit")
		var old_text := String(vrt.get_text())
		var old_runs: Array = (vrt.get_runs_meta() as Array).duplicate(true)
		var piece := TextCore.change_case(old_text.substr(a, b - a), mode)
		if piece == old_text.substr(a, b - a):
			return
		var new_text := old_text.substr(0, a) + piece + old_text.substr(b)
		# Mismo formato: si la longitud cambia (ß → SS), el último tramo afectado absorbe la diferencia.
		var new_runs: Array = old_runs.duplicate(true)
		if piece.length() != b - a:
			new_runs = TextRuns.split_runs(new_runs, [a, b])
			var pos := 0
			for r in new_runs:
				pos += int(r.get("length", 0))
				if pos >= b:
					r["length"] = int(r["length"]) + piece.length() - (b - a)
					break
		var set_state := func(t: String, runs: Array, sel_end: int) -> void:
			if not is_instance_valid(shape):
				return
			vrt.set_text(t)
			TextCore.register_run_fonts(vrt, runs)
			vrt.set_runs_meta(runs)
			shape.set_meta("text", t)
			shape.set_meta("runs", runs.duplicate(true))
			var dl := _text_label(shape)
			if dl:
				if "text" in dl:
					dl.text = t
				if dl.has_method("set_rich_runs"):
					dl.set_rich_runs(runs)
			if vrt.is_editing():
				vrt.set_selection_range(a, sel_end)
			vrt.queue_redraw()
			_refit_text_shape(shape)
			_post_write()
		var hm := get_node_or_null("/root/HistoryManager")
		if hm and hm.has_method("register_action"):
			hm.register_action("Texto · mayúsculas/minúsculas (selección)")
			hm.add_do(func() -> void: set_state.call(new_text, new_runs, a + piece.length()))
			hm.add_undo(func() -> void: set_state.call(old_text, old_runs, b))
			hm.commit()
		set_state.call(new_text, new_runs, a + piece.length())
		_text_tool_call("reset_text_checkpoint")
		return
	for shape in selection():
		var cur = _read(shape, "text")
		if cur != null:
			apply("text", TextCore.change_case(String(cur), mode))

# ── DEGRADADO DE MALLA: el color de relleno colorea el PUNTO elegido ────────
## Con la herramienta de malla activa y un punto elegido, el color de relleno
## (muestra del inspector, ventana de color…) va a ese punto, como en
## Illustrator. Devuelve [figura, índice] o [].
var _mesh_live_orig = null

func _mesh_point_target(shape) -> Array:
	var c := get_tree().get_first_node_in_group("_vectopen_canvas") if is_inside_tree() else null
	if c == null or not ("current_tool" in c) or not is_instance_valid(c.current_tool):
		return []
	var tool = c.current_tool
	if tool.get_script() == null or not String(tool.get_script().resource_path).ends_with("MeshFillTool.gd"):
		return []
	var MF = load("res://script_gdscript/shapes/mesh_fill.gd")
	var idx: int = tool.get_script().selected
	if not MF.has(shape) or idx < 0 or idx >= (MF.of(shape)["colors"] as PackedColorArray).size():
		return []
	return [shape, idx]

func _mesh_set_point(shape, idx: int, col: Color) -> void:
	var MF = load("res://script_gdscript/shapes/mesh_fill.gd")
	var d: Dictionary = MF.copy(MF.of(shape))
	var cs: PackedColorArray = d["colors"]
	cs[idx] = col
	d["colors"] = cs
	MF.set_mesh(shape, d)

func _mesh_commit_point(shape, idx: int, before: Color, after: Color) -> void:
	_mesh_set_point(shape, idx, after)
	var hm := get_node_or_null("/root/HistoryManager")
	if hm and not before.is_equal_approx(after):
		hm.register_action("Color de punto de malla")
		hm.add_do(func() -> void:
			if is_instance_valid(shape):
				_mesh_set_point(shape, idx, after))
		hm.add_undo(func() -> void:
			if is_instance_valid(shape):
				_mesh_set_point(shape, idx, before))
		hm.commit()
	var ge := get_node_or_null("/root/GlobalEvents")
	if ge and ge.has_signal("object_style_changed"):
		ge.emit_safe("object_style_changed")

## Propiedad → otras que su escritura cambia de paso (ver _write).
const SIDE_EFFECT_PROPS := {
	"text_orientation": ["text_language"],
	"text_direction": ["text_align"],
}

## Dar color al trazo de un contenedor que no tiene grosor: se le pone uno
## visible (antes quedaba guardado y no se veía nada).
const LAYOUT_STROKE := 2.0

func _needs_layout_stroke(shape, prop: String, value) -> bool:
	if not (prop in ["stroke_color", "stroke_paint", "stroke_style"]) or not _AutoLayoutRef.is_layout(shape):
		return false
	if prop == "stroke_style":
		return int(value) > 0 and float(_read(shape, "stroke_width")) <= 0.0
	var c = value.get("color", Color.WHITE) if value is Dictionary else value
	return c is Color and (c as Color).a > 0.0 and float(_read(shape, "stroke_width")) <= 0.0

func reveal_layout_stroke(shape, prop: String, value) -> void:
	if is_instance_valid(shape) and _needs_layout_stroke(shape, prop, value):
		_write(shape, "stroke_width", LAYOUT_STROKE)

## Quién lleva el relleno y el trazo: en un contenedor, su fondo. Sin esto, un
## color liso sobre su degradado no guardaba el degradado para deshacer.
func _paint_owner(s) -> Node:
	if _AutoLayoutRef.is_layout(s):
		var bg = _AutoLayoutRef.background(s)
		if bg:
			return bg
	return s

func _has_shape_gradient(s) -> bool:
	var o = _paint_owner(s)
	return (o is VectorShape or o is VectorPath) and o.has_gradient_fill()

func apply(prop: String, value) -> void:
	if prop == "fill_color" and value is Color:
		_sync_selection()
		if _selection.size() == 1:
			var mt := _mesh_point_target(_selection[0])
			if not mt.is_empty():
				var MF = load("res://script_gdscript/shapes/mesh_fill.gd")
				var before: Color = _mesh_live_orig if _mesh_live_orig is Color else (MF.of(mt[0])["colors"] as PackedColorArray)[mt[1]]
				_mesh_live_orig = null
				_mesh_commit_point(mt[0], mt[1], before, value)
				return
	if apply_text_selection(prop, value):
		return
	if apply_text_range(prop, value):
		return
	_sync_selection()
	if _selection.is_empty() or not (prop in PROPS):
		return
	before_write.emit(prop)
	var recs := []
	for s in _selection:
		var letters := _path_text_redirect(s, prop)
		if letters != null:
			s = letters   # texto en trazado: se cambia (y se deshace) en su texto
		var before = _read(s, prop)
		if before == null:
			continue
		var has_grad: bool = _has_shape_gradient(s) or (s is Line2D and s.gradient is Gradient) or (_is_text(s) and s.has_meta(TEXT_GRAD_META))
		var so = _paint_owner(s)
		var has_sgrad: bool = so.has_method("has_gradient_stroke") and so.has_gradient_stroke()
		var reveal := _needs_layout_stroke(s, prop, value)
		if not reveal and not (prop == "fill_color" and has_grad) and not (prop == "stroke_color" and has_sgrad):
			if _approx_eq(before, value):
				continue
		# Color plano sobre un trazo con degradado: deshacer debe devolver el
		# degradado entero, no solo el color.
		var rec := {"s": s, "before": before}
		if prop == "stroke_color" and has_sgrad:
			rec["before_paint"] = _read_stroke_paint(so)
		if prop == "fill_color" and has_grad and not (s is Line2D):
			rec["before_fill"] = _read_fill_paint(_paint_owner(s))
		if prop == "width" or prop == "height":
			var g = _geom_state(s)
			if g != null:
				rec["geom"] = g
		# Propiedades que este cambio toca de paso (vertical → idioma japonés,
		# derecha a izquierda → alinear a la derecha): deshacer las devuelve.
		var side := {}
		for sp in SIDE_EFFECT_PROPS.get(prop, []):
			var sv = _read(s, sp)
			if sv != null:
				side[sp] = sv
		if reveal:
			side["stroke_width"] = _read(s, "stroke_width")
		if not side.is_empty():
			rec["side"] = side
		recs.append(rec)
	if recs.is_empty():
		return
	var do_fn := func() -> void:
		for r in recs:
			if r.has("geom_after"):
				_set_geom_state(r["s"], r["geom_after"])
			else:
				_write(r["s"], prop, value)
				reveal_layout_stroke(r["s"], prop, value)
		_post_write()
	var undo_fn := func() -> void:
		for r in recs:
			if r.has("before_paint"):
				_write(r["s"], "stroke_paint", r["before_paint"])
			elif r.has("before_fill"):
				_write(r["s"], prop, r["before"])
				_write(r["s"], "fill_paint", r["before_fill"])
			elif r.has("geom"):
				_set_geom_state(r["s"], r["geom"])
			else:
				_write(r["s"], prop, r["before"])
			if r.has("side"):
				for sp in r["side"]:
					_write(r["s"], sp, r["side"][sp])
		_post_write()
	var hm := get_node_or_null("/root/HistoryManager")
	if hm and hm.has_method("register_action"):
		hm.register_action("Inspector · %s" % prop)
		hm.add_do(do_fn)
		hm.add_undo(undo_fn)
		hm.commit()
	do_fn.call()
	for r in recs:
		if r.has("geom"):
			r["geom_after"] = _geom_state(r["s"])
			_geom_live.erase(r["s"])
	prop_written.emit(prop)

## Aplica un conjunto de propiedades en UNA sola acción de undo.
func apply_multi(props_values: Dictionary, action_name: String = "Inspector · transform") -> void:
	_sync_selection()
	if _selection.is_empty() or props_values.is_empty():
		return
	for p in props_values:
		before_write.emit(p)
	var recs := []
	for p in props_values:
		if not (p in PROPS):
			continue
		var val = props_values[p]
		for s in _selection:
			var before = _read(s, p)
			if before == null:
				continue
			var has_grad: bool = _has_shape_gradient(s) or (s is Line2D and s.gradient is Gradient) or (_is_text(s) and s.has_meta(TEXT_GRAD_META))
			if not (p == "fill_color" and has_grad):
				if _approx_eq(before, val):
					continue
			recs.append({"s": s, "prop": p, "before": before, "after": val})
			if p == "fill_color" and has_grad and not (s is Line2D):
				recs[-1]["before_fill"] = _read_fill_paint(_paint_owner(s))
	if recs.is_empty():
		return
	# Geometría por figura (W/H): una sola foto antes y otra después.
	var geo := {}
	for r in recs:
		if (r["prop"] == "width" or r["prop"] == "height") and not geo.has(r["s"]):
			var g = _geom_state(r["s"])
			if g != null:
				geo[r["s"]] = {"before": g}
	var do_fn := func() -> void:
		for r in recs:
			if geo.has(r["s"]) and geo[r["s"]].has("after") and (r["prop"] == "width" or r["prop"] == "height"):
				continue
			_write(r["s"], r["prop"], r["after"])
		for s in geo:
			if geo[s].has("after"):
				_set_geom_state(s, geo[s]["after"])
		_post_write()
	var undo_fn := func() -> void:
		for r in recs:
			if geo.has(r["s"]) and (r["prop"] == "width" or r["prop"] == "height"):
				continue
			_write(r["s"], r["prop"], r["before"])
			if r.has("before_fill"):
				_write(r["s"], "fill_paint", r["before_fill"])
		for s in geo:
			_set_geom_state(s, geo[s]["before"])
		_post_write()
	var hm := get_node_or_null("/root/HistoryManager")
	if hm and hm.has_method("register_action"):
		hm.register_action(action_name)
		hm.add_do(do_fn)
		hm.add_undo(undo_fn)
		hm.commit()
	do_fn.call()
	for s in geo:
		geo[s]["after"] = _geom_state(s)
		_geom_live.erase(s)
	for r in recs:
		prop_written.emit(String(r["prop"]))

## Registra UNA acción de undo para un cambio de propiedad YA aplicado en vivo
## (p.ej. arrastrar un dial). `before`: {figura: valor_previo}. El "after" se lee
## de cada figura ahora mismo. No re-ejecuta la escritura (ya está hecha).
func commit_live(prop: String, before: Dictionary) -> void:
	if not (prop in PROPS):
		_set_draft(false)
		return
	if prop == "fill_color" and _mesh_live_orig is Color and before.size() == 1:
		var shp = before.keys()[0]
		var mt := _mesh_point_target(shp)
		if not mt.is_empty():
			var MF = load("res://script_gdscript/shapes/mesh_fill.gd")
			var now: Color = (MF.of(shp)["colors"] as PackedColorArray)[mt[1]]
			var orig: Color = _mesh_live_orig
			_mesh_live_orig = null
			_mesh_set_point(shp, mt[1], orig)
			_mesh_commit_point(shp, mt[1], orig, now)
			_set_draft(false)
			return
	var recs := []
	for s in before:
		if not is_instance_valid(s):
			continue
		var aft = _read(s, prop)
		if aft == null or _approx_eq(before[s], aft):
			continue
		var rec := {"s": s, "before": before[s], "after": aft}
		var g = _take_live_geom(s) if (prop == "width" or prop == "height") else null
		if g != null:
			rec["geom"] = g
			rec["geom_after"] = _geom_state(s)
		recs.append(rec)
	if recs.is_empty():
		_set_draft(false)
		return
	var do_fn := func() -> void:
		for r in recs:
			if r.has("geom_after"):
				_set_geom_state(r["s"], r["geom_after"])
			else:
				_write(r["s"], prop, r["after"])
		_post_write()
	var undo_fn := func() -> void:
		for r in recs:
			if r.has("geom"):
				_set_geom_state(r["s"], r["geom"])
			else:
				_write(r["s"], prop, r["before"])
		_post_write()
	var hm := get_node_or_null("/root/HistoryManager")
	if hm and hm.has_method("register_action"):
		hm.register_action("Inspector · %s" % prop)
		hm.add_do(do_fn)
		hm.add_undo(undo_fn)
		hm.commit()
	_post_write()   # fin del arrastre: ahora sí el aviso completo (calidad, capas…)
	prop_written.emit(prop)

## Registra UNA acción de undo conjunta para múltiples propiedades YA aplicadas en vivo.
## `props_before`: {prop_name: {figura: valor_previo}}
func commit_live_multi(props_before: Dictionary, action_name: String = "Inspector · transform") -> void:
	var recs := []
	for p in props_before:
		if not (p in PROPS):
			continue
		var before: Dictionary = props_before[p]
		for s in before:
			if not is_instance_valid(s):
				continue
			var aft = _read(s, p)
			if aft == null or _approx_eq(before[s], aft):
				continue
			recs.append({"s": s, "prop": p, "before": before[s], "after": aft})
	var geo := {}
	for p in props_before:
		if p == "width" or p == "height":
			for s in props_before[p]:
				if is_instance_valid(s) and not geo.has(s):
					var g = _take_live_geom(s)
					if g != null:
						geo[s] = {"before": g, "after": _geom_state(s)}
	if recs.is_empty():
		return
	var is_geo := func(r: Dictionary) -> bool:
		return geo.has(r["s"]) and (r["prop"] == "width" or r["prop"] == "height")
	var do_fn := func() -> void:
		for r in recs:
			if not is_geo.call(r):
				_write(r["s"], r["prop"], r["after"])
		for s in geo:
			_set_geom_state(s, geo[s]["after"])
		_post_write()
	var undo_fn := func() -> void:
		for r in recs:
			if not is_geo.call(r):
				_write(r["s"], r["prop"], r["before"])
		# el color liso quita el degradado: los rellenos completos, al final
		for r in recs:
			if r["prop"] in ["fill_paint", "stroke_paint"] and r["before"] is Dictionary and r["before"].get("type", "solid") != "solid":
				_write(r["s"], r["prop"], r["before"])
		for s in geo:
			_set_geom_state(s, geo[s]["before"])
		_post_write()
	var hm := get_node_or_null("/root/HistoryManager")
	if hm and hm.has_method("register_action"):
		hm.register_action(action_name)
		hm.add_do(do_fn)
		hm.add_undo(undo_fn)
		hm.commit()
	for r in recs:
		prop_written.emit(String(r["prop"]))

const LetterFx = preload("res://script_gdscript/text/letter_fx.gd")
const TextFx = preload("res://script_gdscript/text/text_fx.gd")
const FilterFx = preload("res://script_gdscript/shapes/filter_fx.gd")

## ── W/H de figuras sin tamaño propio ──────────────────────────────────────
## En trazados, polígonos libres, líneas e imágenes W/H se miden en la caja
## GLOBAL y se escriben escalando la geometría local: con la figura girada,
## volver a escribir el valor anterior no devuelve la misma forma. Deshacer
## guarda y repone la geometría entera.
var _geom_live := {}

func _geom_state(s) -> Variant:
	if not is_instance_valid(s) or _is_text(s) or "artboard_size" in s or "size" in s:
		return null
	for campo in ["vertices", "points", "polygon"]:
		if campo in s:
			var st := {"field": campo, "pts": PackedVector2Array(s.get(campo))}
			if campo == "vertices" and s is VectorShape and s.has_doc_vertices():
				st["doc"] = s.get_doc_vertices().duplicate()
			return st
	if s is Path2D and s.curve:
		return {"curve": (s.curve as Curve2D).duplicate(), "subs": _Compound.data(s)}
	if s is Sprite2D:
		return {"scale": (s as Sprite2D).scale}
	if s is Node2D and String(s.get_meta("shape_type", "")) == "group":
		if _mt == null or not _mt.has_method("_add_resize_target"):
			return null
		var parts := {}
		var l: Array = []
		_mt._add_resize_target(s, l)
		for p in l:
			parts[p] = _mt._snapshot(p)
		return {"parts": parts}
	return null

func _set_geom_state(s, st) -> void:
	if not is_instance_valid(s) or not (st is Dictionary):
		return
	if st.has("doc"):
		var dv: Array[DVec2] = []
		dv.assign(st["doc"])
		s.set_doc_vertices(dv)
	elif st.has("field"):
		s.set(st["field"], st["pts"])
	elif st.has("curve"):
		var cv: Curve2D = s.curve
		var src: Curve2D = st["curve"]
		cv.clear_points()
		for i in src.point_count:
			cv.add_point(src.get_point_position(i), src.get_point_in(i), src.get_point_out(i))
		_Compound.set_data(s, st.get("subs", []))
	elif st.has("scale"):
		s.scale = st["scale"]
	elif st.has("parts") and _mt:
		for p in st["parts"]:
			if is_instance_valid(p):
				_mt._restore_transform(p, st["parts"][p])

## Al EMPEZAR a arrastrar W/H: foto de la geometría para que commit_live
## pueda deshacer exacto.
func snapshot_live_geom(shapes: Array) -> void:
	_geom_live.clear()
	for s in shapes:
		var g = _geom_state(s)
		if g != null:
			_geom_live[s] = g

## Geometría de ANTES del arrastre (de snapshot_live_geom).
func _take_live_geom(s) -> Variant:
	var g = _geom_live.get(s, null)
	_geom_live.erase(s)
	return g

## Con efectos de letras activos, el editor nativo pinta runs DERIVADOS (por
## letra): antes de escribir se le dan los runs reales, para que lo que
## _sync_vrt_runs lea de vuelta no hornee los efectos, y después se repintan.
func _write(shape, prop, value) -> void:
	if not is_instance_valid(shape):
		return
	if prop == "fill_color" and value is Color:
		var mt := _mesh_point_target(shape)
		if not mt.is_empty():
			# vista previa en vivo del color del punto (el paso de deshacer lo
			# hace apply / commit_live desde el color de antes)
			var MF = load("res://script_gdscript/shapes/mesh_fill.gd")
			if not (_mesh_live_orig is Color):
				_mesh_live_orig = (MF.of(shape)["colors"] as PackedColorArray)[mt[1]]
			_mesh_set_point(shape, mt[1], value)
			return
	if _AutoLayoutRef.is_layout(shape) and _AutoLayoutRef.bg_prop(String(prop)):
		_write(_AutoLayoutRef.ensure_background(shape), prop, value)
		return
	var ptxt := _path_text_redirect(shape, prop)
	if ptxt != null:
		_write(ptxt, prop, value)
		if ObjectBrushRef.refresh_ref(shape):
			shape.queue_redraw()
		return
	var vrt = shape.get_node_or_null("VectorRichText") if shape is Node else null
	var fx: bool = vrt != null and _is_text(shape) and LetterFx.has_fx(shape) and not vrt.is_editing() \
		and not (prop in ["letter_proportions", "letter_wave", "letter_tracking_ramp"])
	if fx:
		TextCore.set_vrt_runs(vrt, shape.get_meta("runs", []), false)
	_write_prop(shape, prop, value)
	_Symbols.note_write(shape, prop, value)
	_GlobalColors.note_write(shape, prop)
	if fx and is_instance_valid(shape):
		TextCore.refresh_letter_fx(shape)

## Trazo de pincel de objeto en modo PATRÓN (con piezas de inicio / esquina / final).
func _is_pattern_stroke(shape: Node) -> bool:
	if not (shape is Line2D) or String(shape.get_meta("brush_style", "")) != "object" or shape.has_meta("brush_ref"):
		return false
	var bo: Dictionary = shape.get_meta("brush_obj", {})
	return String((bo.get("params", {}) as Dictionary).get("mode", "stamp")) == "pattern"

func _write_prop(shape, prop, value) -> void:
	if not is_instance_valid(shape):
		return
	if _TableProps.handles(String(prop)):
		_TableProps.write(shape, String(prop), value)
		return
	if _BlendRef.handles(String(prop)):
		_BlendRef.write_prop(shape, String(prop), value)
		return
	if _RepeatRef.handles(String(prop)):
		_RepeatRef.write_prop(shape, String(prop), value)
		return
	if _ArtRef.handles(String(prop)):
		_ArtRef.write_prop(shape, String(prop), value)
		return
	if _AutoLayoutRef.handles(String(prop)):
		_AutoLayoutRef.write_prop(shape, String(prop), value)
		return
	if prop == "casts_shadow":
		shape.set_meta("casts_shadow", bool(value))
		for l in get_tree().get_nodes_in_group("_vectopen_lights"):
			l.call_deferred("refresh_occluders")
		return
	if prop == "group_shadow_joint":
		shape.set_meta("group_shadow", "joint" if bool(value) else "separate")
		for sh in shape.find_children("_LightShadow", "", true, false):
			sh.queue_free()
		for l in get_tree().get_nodes_in_group("_vectopen_lights"):
			l.call_deferred("refresh_occluders")
		return
	if String(prop).begins_with("lamp_"):
		if String(shape.get_meta("shape_type", "")) == "light" and prop in shape:
			shape.set(prop, value)
		return
	match prop:
		"name":
			var t := String(value).strip_edges()
			if t != "" and t != String(_read(shape, "name")):
				shape.name = NameUtils.unique_child_name(shape.get_parent(), t + " (en trazado)") if ObjectBrushRef.is_linked(shape) else t
		"pos_x":
			if shape is VectorShape:
				shape.set_doc_position(DVec2.new(float(value), shape.get_doc_position().y))
			else:
				shape.global_position = Vector2(float(value), shape.global_position.y)
		"pos_y":
			if shape is VectorShape:
				shape.set_doc_position(DVec2.new(shape.get_doc_position().x, float(value)))
			else:
				shape.global_position = Vector2(shape.global_position.x, float(value))
		"rotation":
			if shape is VectorShape:
				shape.set_doc_rotation(deg_to_rad(float(value)))
			else:
				shape.global_rotation = deg_to_rad(float(value))
		"opacity":
			shape.modulate.a = clampf(float(value), 0.0, 1.0)
		"visible":
			shape.visible = bool(value)
		"width", "height":
			_write_extent(shape, prop, maxf(1.0, float(value)))
		"fill_color":
			if _is_text(shape):
				if shape.has_meta(TEXT_GRAD_META):   # un color liso quita el degradado
					_write_text_fill_grad(shape, null)
				_write_text_color(shape, "font_color", value)
			else:
				# Elegir un color plano quita el degradado.
				if _has_shape_gradient(shape):
					shape.clear_fill_gradient()
				if "fill_color" in shape: shape.fill_color = value
				elif shape is Polygon2D: shape.color = value
				elif shape is Line2D: BrushFill.set_fill(shape, value)
		"stroke_color":
			if _is_text(shape):
				_write_text_color(shape, "font_outline_color", value)
			elif "stroke_color" in shape:
				# Un color plano en el trazo quita su degradado.
				if shape.has_method("clear_stroke_gradient") and shape.has_gradient_stroke():
					shape.clear_stroke_gradient()
				shape.stroke_color = value
			elif shape is Line2D:
				if shape.gradient is Gradient:
					shape.gradient = null
				shape.default_color = value
		"stroke_width":
			if _is_text(shape):
				_write_text_outline_size(shape, maxf(0.0, float(value)))
			elif "stroke_width" in shape:
				shape.stroke_width = maxf(0.0, float(value))
				# A uniform width from the inspector replaces any per-side widths
				if shape.has_method("clear_side_strokes"):
					shape.clear_side_strokes()
			elif shape is Line2D: shape.width = maxf(0.1, float(value))
		"corner_radius":
			if "corner_radius" in shape: shape.corner_radius = maxf(0.0, float(value))
		"corner_style_tl", "corner_style_tr", "corner_style_br", "corner_style_bl":
			if shape is VectorRectangle:
				var kw := ["corner_style_tl", "corner_style_tr", "corner_style_br", "corner_style_bl"].find(prop)
				var cv := VectorRectangle.CORNER_STYLES.find(String(value))
				shape.set_corner_style_at(kw, cv if cv >= 0 else 0)
		"corner_style":
			if shape is VectorRectangle:
				var ci := VectorRectangle.CORNER_STYLES.find(String(value))
				shape.corner_style = ci if ci >= 0 else int(value) if String(value).is_valid_int() else 0
		"corner_tl":
			if "corner_tl" in shape: shape.corner_tl = maxf(0.0, float(value))
		"corner_tr":
			if "corner_tr" in shape: shape.corner_tr = maxf(0.0, float(value))
		"corner_br":
			if "corner_br" in shape: shape.corner_br = maxf(0.0, float(value))
		"corner_bl":
			if "corner_bl" in shape: shape.corner_bl = maxf(0.0, float(value))
		"fill_paint":
			_write_fill_paint(shape, value)
		"stroke_paint":
			_write_stroke_paint(shape, value)
		"text_orientation":
			if _is_text(shape):
				shape.set_meta("text_orientation", "vertical" if String(value) == "vertical" else "horizontal")
				if String(value) == "vertical" and String(shape.get_meta("text_language", "")) == "":
					shape.set_meta("text_language", "ja")   # forma de letra japonesa por defecto
				_apply_script_to_text(shape)
				_refit_text_shape(shape)
		"text_direction", "text_language":
			if _is_text(shape):
				shape.set_meta(prop, String(value))
				# derecha → izquierda: alineado a la derecha si no se eligió otro
				if prop == "text_direction" and String(value) == "rtl" and String(shape.get_meta("text_align", "left")) == "left":
					_write_text_align(shape, "right")
				_apply_script_to_text(shape)
		"ot_liga", "ot_dlig", "ot_smcp", "ot_onum", "ot_tnum", "ot_frac", "ot_zero", "ot_ss01", "ot_swsh":
			if _is_text(shape):
				var of: Dictionary = (shape.get_meta("ot_features", {}) as Dictionary).duplicate()
				of[prop] = bool(value)
				shape.set_meta("ot_features", of)
				_apply_script_to_text(shape)
		"text_align":
			_write_text_align(shape, value)
		"text_valign":
			_write_text_valign(shape, value)
		"text":
			_write_text_content(shape, String(value))
		"font_size":
			_write_font_size(shape, value)
		"line_spacing":
			_write_line_spacing(shape, value)
		"letter_spacing":
			if _is_text(shape):
				shape.set_meta("letter_spacing", float(value))   # admite 0.5 px (antes int → se perdía)
				var dl2 := _text_label(shape)
				if dl2 and dl2.has_method("apply_font_from_meta"):
					dl2.apply_font_from_meta()
				var vrt2 = shape.get_node_or_null("VectorRichText")
				if vrt2:
					TextCore.apply_letter_spacing(shape, vrt2, float(value))
					if dl2 and dl2.has_method("set_rich_runs"):
						dl2.set_rich_runs(shape.get_meta("runs", []))
					vrt2.queue_redraw()
				_refit_text_shape(shape)
		"font_family", "font_weight", "font_italic":
			_write_font_face(shape, prop, value)
		"letter_proportions":
			_write_letter_proportions(shape, value)
		"letter_wave", "letter_tracking_ramp":
			_write_letter_fx(shape, prop, value)
		"indent_left", "indent_right", "indent_first", "space_before", "space_after":
			_write_indent(shape, prop, value)
		"list_type":
			if _is_text(shape):
				var kind := String(value)
				if kind == "none" or not kind in TextCore.LIST_TYPES:
					shape.remove_meta("list_type")
				else:
					shape.set_meta("list_type", kind)
				_after_paragraph_style(shape)
		"tab_stops":
			if _is_text(shape):
				if String(value) == "":
					shape.remove_meta("tab_stops")
				else:
					shape.set_meta("tab_stops", String(value))
				_after_paragraph_style(shape)
		"drop_cap", "drop_cap_chars", "drop_cap_gap":
			if _is_text_frame(shape):
				match prop:
					"drop_cap": shape.set_meta(prop, clampi(int(value), 0, 20))
					"drop_cap_chars": shape.set_meta(prop, clampi(int(value), 1, 50))
					_: shape.set_meta(prop, clampf(float(value), 0.0, 500.0))
				_after_paragraph_style(shape)
		"list_start":
			if _is_text(shape):
				shape.set_meta("list_start", clampi(int(value), 0, 9999))
				_after_paragraph_style(shape)
		"list_indent":
			if _is_text(shape):
				shape.set_meta("list_indent", clampf(float(value), 0.0, 1000.0))
				_after_paragraph_style(shape)
		"columns", "column_gap":
			_write_columns(shape, prop, value)
		"stroke_cap_start":
			var ival := int(value)
			if "stroke_cap_start" in shape: shape.stroke_cap_start = ival
			elif shape is Line2D: shape.begin_cap_mode = clampi(ival, 0, 2) as Line2D.LineCapMode
			shape.set_meta("stroke_cap_start", ival)
		"stroke_cap_end":
			var ival := int(value)
			if "stroke_cap_end" in shape: shape.stroke_cap_end = ival
			elif shape is Line2D: shape.end_cap_mode = clampi(ival, 0, 2) as Line2D.LineCapMode
			shape.set_meta("stroke_cap_end", ival)
		"stroke_style":
			var ival := int(value)
			if "stroke_style" in shape: shape.stroke_style = ival
			shape.set_meta("stroke_style", ival)
		"stroke_pointer_start":
			var ival := int(value)
			if "stroke_pointer_start" in shape: shape.stroke_pointer_start = ival
			shape.set_meta("stroke_pointer_start", ival)
		"stroke_pointer_end":
			var ival := int(value)
			if "stroke_pointer_end" in shape: shape.stroke_pointer_end = ival
			shape.set_meta("stroke_pointer_end", ival)
		"stroke_bias":
			var bias := StrokeProfile.normalize_bias(value)
			if "stroke_bias" in shape:
				shape.stroke_bias = bias
			elif shape is Line2D:
				if StrokeProfile.is_symmetric(bias):
					shape.remove_meta("stroke_bias")
				else:
					shape.set_meta("stroke_bias", bias)
				var rr = shape.get_node_or_null("StrokeRender")
				if rr:
					rr.queue_redraw()
		"stroke_profile":
			var prof := StrokeProfile.normalize(value)
			if "stroke_profile" in shape:
				shape.stroke_profile = prof
			elif shape is Line2D:
				# Pincel: el perfil pasa a ser su width_curve (sustituye a la de
				# presión; uniforme = sin curva).
				shape.width_curve = StrokeProfile.to_curve(prof)
			shape.set_meta("stroke_profile", prof)
		"stroke_pointer_scale":
			var fv := clampf(float(value), 0.25, 5.0)
			if "stroke_pointer_scale" in shape: shape.stroke_pointer_scale = fv
			shape.set_meta("stroke_pointer_scale", fv)
		"stroke_align":
			var ival := int(value)
			if "stroke_align" in shape: shape.stroke_align = ival
			shape.set_meta("stroke_align", ival)
		"stroke_dash_len":
			var fval := maxf(1.0, float(value))
			if "stroke_dash_len" in shape: shape.stroke_dash_len = fval
			shape.set_meta("stroke_dash_len", fval)
		"stroke_dash_gap":
			var fval := maxf(1.0, float(value))
			if "stroke_dash_gap" in shape: shape.stroke_dash_gap = fval
			shape.set_meta("stroke_dash_gap", fval)
		"stroke_join":
			if "stroke_join" in shape:
				shape.stroke_join = clampi(int(value), 0, 2)
				shape.set_meta("stroke_join", shape.stroke_join)
		"stroke_dash_offset":
			if "stroke_dash_offset" in shape:
				shape.stroke_dash_offset = float(value)
				shape.set_meta("stroke_dash_offset", shape.stroke_dash_offset)
		"stroke_dash_pattern":
			if "stroke_dash_pattern" in shape:
				var pat: PackedFloat32Array = value if value is PackedFloat32Array else StrokeGeomRef.parse_pattern(str(value))
				shape.stroke_dash_pattern = pat
				shape.set_meta("stroke_dash_pattern", pat)
		"stroke_behind_fill":
			if "stroke_behind_fill" in shape:
				shape.stroke_behind_fill = bool(value)
				shape.set_meta("stroke_behind_fill", shape.stroke_behind_fill)
		"stroke_miter_limit":
			if "stroke_miter_limit" in shape:
				shape.stroke_miter_limit = clampf(float(value), 1.0, 50.0)
				shape.set_meta("stroke_miter_limit", shape.stroke_miter_limit)
		"effects":
			var eff_arr: Array = value if value is Array else []
			if "effects" in shape:
				shape.effects = eff_arr.duplicate(true)
			shape.set_meta("effects", eff_arr.duplicate(true))
			if _is_text(shape) or shape is Line2D:
				TextFx.sync(shape)   # textos y trazos de pincel: su propio nodo de efectos
				if shape is Line2D:
					shape.queue_redraw()   # efectos de forma: el pincel rehace su eje
			else:
				# imágenes y grupos: sombra propia (antes no se dibujaba nada)
				var layer_fx = load("res://script_gdscript/shapes/layer_fx.gd")
				if layer_fx.handles(shape):
					layer_fx.sync(shape)
				# grupos: efectos de FORMA sobre todo su contenido
				load("res://script_gdscript/shapes/group_shape_fx.gd").sync(shape)
		"custom_shader":
			# Pestaña Shader: shader del usuario (meta + motor de filtros).
			if value is Dictionary and not (value as Dictionary).is_empty():
				shape.set_meta("custom_shader", (value as Dictionary).duplicate(true))
			elif shape.has_meta("custom_shader"):
				shape.remove_meta("custom_shader")
			FilterFx.sync(shape)
		"filters":
			# Pestaña Filtros: meta en cualquier objeto + su nodo de render.
			var flt: Array = value if value is Array else []
			shape.set_meta("filters", flt.duplicate(true))
			FilterFx.sync(shape)
		"shape_mode":
			if "shape_mode" in shape: shape.shape_mode = String(value)
		"start_angle_deg":
			if "start_angle_deg" in shape: shape.start_angle_deg = float(value)
		"end_angle_deg":
			if "end_angle_deg" in shape: shape.end_angle_deg = float(value)
		"inner_radius_ratio":
			if "inner_radius_ratio" in shape: shape.inner_radius_ratio = clampf(float(value), 0.01, 0.95)
		"points_count":
			if "points_count" in shape: shape.points_count = maxi(3, int(value))
		"sides":
			if "sides" in shape:
				shape.is_regular = true
				shape.sides = maxi(3, int(value))
		"is_regular":
			if "is_regular" in shape: shape.is_regular = bool(value)
		"poly_angle", "poly_aspect", "inner_corner_radius", "star_angle", "bulge", "bulge_skew", "twist", "radial_twist", "alt_radius", "alt_angle", "lame_exp", "wave_amp", "wave_phase", "taper_x", "taper_y", "corner_round":
			if prop in shape: shape.set(prop, float(value))
		"wave_freq":
			if prop in shape: shape.set(prop, int(value))
		"brush_texture", "brush_texture_mode", "brush_texture_scale", "brush_texture_strength":
			if shape is Line2D:
				var tx: Dictionary = (shape.get_meta("brush_texture", {}) if shape.has_meta("brush_texture") else {}).duplicate()
				match prop:
					"brush_texture":
						if String(value) == "none" or String(value) == "":
							tx = {}
						else:
							tx["name"] = String(value)
					"brush_texture_mode": tx["mode"] = String(value)
					"brush_texture_scale": tx["scale"] = clampf(float(value), 0.05, 20.0)
					_: tx["strength"] = clampf(float(value), 0.0, 1.0)
				if tx.is_empty():
					if shape.has_meta("brush_texture"):
						shape.remove_meta("brush_texture")
				elif tx.has("name"):
					shape.set_meta("brush_texture", tx)
				var br = shape.get_node_or_null("StrokeRender")
				if br and br.has_method("_update_material"):
					br._update_material()
				shape.queue_redraw()
		"brush_texture_image":
			if shape is Line2D and String(value) != "":
				var ti: Dictionary = (shape.get_meta("brush_texture", {}) if shape.has_meta("brush_texture") else {}).duplicate()
				ti["name"] = "image"
				ti["path"] = String(value)
				# Incrustada en el documento: se ve aunque la imagen se mueva o
				# se comparta el .vtp.
				ti["png"] = load("res://script_gdscript/shapes/stroke_textures.gd").embed(String(value))
				shape.set_meta("brush_texture", ti)
				var bri = shape.get_node_or_null("StrokeRender")
				if bri and bri.has_method("_update_material"):
					bri._update_material()
				shape.queue_redraw()
		"blend_mode":
			_BlendModes.apply(shape, value)
		"brush_nib_angle":
			if shape is Line2D:
				shape.set_meta("nib_angle", wrapf(float(value), -180.0, 180.0))
				var nr: Node = shape.get_node_or_null("StrokeRender")
				if nr:
					nr.queue_redraw()
				shape.queue_redraw()
		"brush_color_jitter":
			if shape is Line2D:
				var jv := clampf(float(value), 0.0, 1.0)
				if jv <= 0.001:
					if shape.has_meta("brush_color_jitter"):
						shape.remove_meta("brush_color_jitter")
				else:
					shape.set_meta("brush_color_jitter", jv)
				shape.queue_redraw()
		"brush_geo", "brush_geo_amount", "brush_geo_size":
			if shape is Line2D:
				var gx: Dictionary = (shape.get_meta("brush_geo", {}) if shape.has_meta("brush_geo") else {}).duplicate()
				match prop:
					"brush_geo":
						if String(value) == "none" or String(value) == "":
							gx = {}
						else:
							gx["type"] = String(value)
					"brush_geo_amount": gx["amount"] = clampf(float(value), 0.0, 5.0)
					_: gx["size"] = clampf(float(value), 0.2, 20.0)
				if gx.is_empty() or not gx.has("type"):
					if shape.has_meta("brush_geo"):
						shape.remove_meta("brush_geo")
				else:
					shape.set_meta("brush_geo", gx)
				shape.queue_redraw()
				if shape.has_meta("effects"):
					TextFx.sync(shape)   # la sombra sigue a la forma nueva
		"path_text_align", "path_text_offset", "path_text_flip":
			if shape is Line2D and shape.has_meta("brush_ref"):
				var bo: Dictionary = (shape.get_meta("brush_obj", {}) as Dictionary).duplicate(true)
				var prm: Dictionary = bo.get("params", {})
				match prop:
					"path_text_align": prm["align"] = {"start": 0.0, "center": 0.5, "end": 1.0}.get(String(value), 0.0)
					"path_text_offset": prm["offset"] = clampf(float(value), -1.0, 1.0)
					_: prm["flip"] = bool(value)
				bo["params"] = prm
				shape.set_meta("brush_obj", bo)
				shape.queue_redraw()
		"path_text_spacing", "path_text_start", "path_text_end":
			if shape is Line2D and shape.has_meta("brush_ref"):
				var bo2: Dictionary = (shape.get_meta("brush_obj", {}) as Dictionary).duplicate(true)
				var prm2: Dictionary = bo2.get("params", {})
				match prop:
					"path_text_spacing": prm2["tracking"] = clampf(float(value), -0.5, 5.0)
					"path_text_start": prm2["start_at"] = clampf(float(value), 0.0, 1.0)
					_: prm2["end_at"] = clampf(float(value), 0.0, 1.0)
				bo2["params"] = prm2
				shape.set_meta("brush_obj", bo2)
				shape.queue_redraw()
		"pattern_start_piece", "pattern_corner_piece", "pattern_end_piece":
			if _is_pattern_stroke(shape):
				var bop: Dictionary = (shape.get_meta("brush_obj", {}) as Dictionary).duplicate(true)
				var pp: Dictionary = bop.get("params", {})
				var n_src: int = (bop.get("src", []) as Array).size()
				pp[prop.trim_prefix("pattern_")] = clampi(int(round(float(value))) - 1, -1, maxi(n_src - 1, -1))
				bop["params"] = pp
				shape.set_meta("brush_obj", bop)
				shape.queue_redraw()
				for rc in shape.get_children(true):
					if rc.has_method("visual_mesh"):   # el renderizador del trazo
						rc.queue_redraw()
		"path_text_valign", "path_text_reverse", "path_text_overflow":
			if shape is Line2D and shape.has_meta("brush_ref"):
				var bo4: Dictionary = (shape.get_meta("brush_obj", {}) as Dictionary).duplicate(true)
				var prm4: Dictionary = bo4.get("params", {})
				if prop == "path_text_valign":
					var va := String(value)
					prm4["valign"] = va if va in ["baseline", "top", "center"] else "baseline"
				elif prop == "path_text_overflow":
					prm4["overflow"] = "hide" if String(value) == "hide" else "fit"
				else:
					prm4["reverse"] = bool(value)
				bo4["params"] = prm4
				shape.set_meta("brush_obj", bo4)
				shape.queue_redraw()
		"path_text_shift":
			if shape is Line2D and shape.has_meta("brush_ref"):
				var bo5: Dictionary = (shape.get_meta("brush_obj", {}) as Dictionary).duplicate(true)
				var prm5: Dictionary = bo5.get("params", {})
				prm5["shift"] = clampf(float(value), -1000.0, 1000.0)
				bo5["params"] = prm5
				shape.set_meta("brush_obj", bo5)
				shape.queue_redraw()
		"path_text_range":
			if shape is Line2D and shape.has_meta("brush_ref") and value is Vector2:
				var bo3: Dictionary = (shape.get_meta("brush_obj", {}) as Dictionary).duplicate(true)
				var prm3: Dictionary = bo3.get("params", {})
				prm3["start_at"] = clampf(value.x, 0.0, 1.0)
				prm3["end_at"] = clampf(value.y, 0.0, 1.0)
				bo3["params"] = prm3
				shape.set_meta("brush_obj", bo3)
				shape.queue_redraw()
		"path_text_content", "path_text_size":
			var tsrc := path_text_source(shape)
			if tsrc != null:
				_write_prop(tsrc, "text" if prop == "path_text_content" else "font_size", value)
				# Rehacer ya (no esperar al siguiente fotograma).
				if ObjectBrushRef.refresh_ref(shape):
					shape.queue_redraw()
		"drop_curvature":
			# Gota paramétrica: se regenera su contorno con la curvatura nueva.
			if shape.has_meta("drop_radius") and shape.has_method("set_doc_vertices"):
				var c := clampf(float(value), 0.0, 1.0)
				shape.set_meta("drop_curvature", c)
				var pts: PackedVector2Array = load("res://script_gdscript/tools/WaterDropTool.gd").drop_points(
					float(shape.get_meta("drop_radius")), float(shape.get_meta("drop_rotation", 0.0)), c)
				shape.set_doc_vertices(DVec2.array_from_v2(pts))
				shape.queue_redraw()
		"model_path":
			if "model_path" in shape:
				shape.model_path = String(value)
				if shape.has_method("load_model") and not String(value).is_empty():
					shape.load_model(String(value))
		"light_preset", "model_shadows", "light_color", "ambient_energy", "camera_ortho", "shadow_softness", \
				"extrude_depth", "extrude_bevel", "extrude_material", "mode3d", "revolve_angle", "revolve_axis", \
				"revolve_sides", "bevel_shape", "ground_shadow", "ground_shadow_strength":
			if prop in shape:
				shape.set(prop, value)
		"model_rotation_x":
			if "model_rotation" in shape:
				var mr: Vector3 = shape.model_rotation
				shape.model_rotation = Vector3(float(value), mr.y, mr.z)
		"model_rotation_y":
			if "model_rotation" in shape:
				var mr: Vector3 = shape.model_rotation
				shape.model_rotation = Vector3(mr.x, float(value), mr.z)
		"model_rotation_z":
			if "model_rotation" in shape:
				var mr: Vector3 = shape.model_rotation
				shape.model_rotation = Vector3(mr.x, mr.y, float(value))
		"camera_distance":
			if "camera_distance" in shape:
				shape.camera_distance = float(value)
		"camera_fov":
			if "camera_fov" in shape:
				shape.camera_fov = float(value)
		"light_energy":
			if "light_energy" in shape:
				shape.light_energy = float(value)
		"light_rotation_x":
			if "light_rotation" in shape:
				var lr: Vector3 = shape.light_rotation
				shape.light_rotation = Vector3(float(value), lr.y, lr.z)
		"light_rotation_y":
			if "light_rotation" in shape:
				var lr: Vector3 = shape.light_rotation
				shape.light_rotation = Vector3(lr.x, float(value), lr.z)
	if shape.has_method("request_render_update"):
		shape.request_render_update()
	if shape.has_method("queue_redraw"):
		shape.queue_redraw()

## Familia / peso / itálica de una figura de texto: meta + fuente resuelta por
## FontCore aplicada al DisplayLabel (y al editor inline si existe).
func _write_font_face(shape, prop: String, value) -> void:
	if not _is_text(shape):
		return
	match prop:
		"font_family": shape.set_meta("font_family", String(value))
		"font_weight":
			var w := 400
			if value is int or value is float:
				w = int(value)
			elif value is String:
				match value.to_lower():
					"medium": w = 500
					"bold": w = 700
					"black": w = 900
					"light": w = 300
					_: w = int(value) if value.is_valid_int() else 400
			shape.set_meta("font_weight", w)
		"font_italic": shape.set_meta("font_italic", bool(value))
	var fc := get_node_or_null("/root/FontCore")
	if fc == null:
		return
	var f: Font = fc.get_font(fc.spec_from_node(shape))
	var dl: Control = shape.get_node_or_null("DisplayLabel")
	if dl:
		if dl.has_method("apply_font_from_meta"):
			dl.apply_font_from_meta()
		elif f:
			dl.add_theme_font_override("font", f)
		dl.queue_redraw()
	if f:
		var me: Control = shape.get_node_or_null("MultiLineEdit")
		if me == null: me = shape.get_node_or_null("LineEdit")
		if me == null: me = shape.get_node_or_null("TitleEdit")
		if me:
			me.add_theme_font_override("font", f)
		var vrt = shape.get_node_or_null("VectorRichText")
		if vrt:
			TextCore.apply_vrt_fonts(vrt, shape)
			vrt.add_theme_font_override("font", f)
			# Solo con letras SELECCIONADAS en edición se tocan los runs; para el
			# objeto entero basta la fuente base (apply_vrt_fonts). Antes, sin
			# selección, esto se aplicaba a TODOS los runs y borraba la negrita/
			# cursiva puesta por letra al cambiar el grosor del texto.
			var vsel: Vector2i = vrt.get_selection_range() if vrt.has_method("get_selection_range") else Vector2i.ZERO
			if vrt.is_editing() and vsel.x != vsel.y:
				if prop == "font_weight":
					var fw: int = int(shape.get_meta("font_weight", 400))
					vrt.apply_bold_to_selection(fw >= 700)
				elif prop == "font_italic":
					vrt.apply_italic_to_selection(bool(value))
			vrt.queue_redraw()
			_sync_vrt_runs(shape)
	_refit_text_shape(shape)

## Aplica un paint {type, ...} al relleno de la figura.
##  · solid  → fill_color (y quita el degradado)
##  · linear/radial → fill_gradient + tipo + ángulo (VectorShape); Line2D usa
##    su `gradient` nativo.
## Degradado en el RELLENO de un texto (encargo 17): se guarda en esta meta y
## se pinta con el efecto «superposición de degradado» a opacidad completa,
## recortado a las letras (TextFx). Con sus dos puntos (`p0`, `p1`) se dibujan
## todos los tipos (text_fill_gradient.gdshader). Ojo:
## el ángulo de fill_paint va en RADIANES y el del efecto en grados.
const TEXT_GRAD_META := "text_fill_grad"
const _TextFxRef = preload("res://script_gdscript/text/text_fx.gd")
const _TextGrad = preload("res://script_gdscript/text/text_gradient.gd")

func _write_text_fill_grad(shape, value) -> void:
	var fx: Array = (shape.get_meta("effects", []) as Array).duplicate(true) if shape.has_meta("effects") else []
	fx = fx.filter(func(e) -> bool: return not (e is Dictionary and bool(e.get("_fill_paint", false))))
	if value == null:
		if shape.has_meta(TEXT_GRAD_META):
			shape.remove_meta(TEXT_GRAD_META)
	else:
		var stops: Array = []
		for st in value.get("stops", []):
			if st is Array and st.size() >= 2:
				stops.append([float(st[0]), st[1] if st[1] is Color else Color.WHITE])
		if stops.size() < 2:
			return
		var d := {"type": String(value.get("type", "linear")), "angle": float(value.get("angle", 0.0)), "stops": stops}
		# Dos puntos en la caja del texto (tecla G), como las figuras. Sin
		# ellos el lineal sigue cubriendo las letras según su ángulo.
		var p0 = value.get("p0", Vector2(-1, -1))
		var p1 = value.get("p1", Vector2(-1, -1))
		if not (p0 is Vector2 and p1 is Vector2 and p0 != Vector2(-1, -1) and p1 != Vector2(-1, -1)):
			p0 = null
			if _TextGrad.type_of(d["type"]) != 0:
				p0 = Vector2(0.5, 0.5)
				p1 = p0 + Vector2.from_angle(d["angle"]) * 0.45
		if p0 != null:
			d["p0"] = p0
			d["p1"] = p1
		shape.set_meta(TEXT_GRAD_META, d)
		var fe := {"type": "gradient_overlay", "enabled": true, "opacity": 1.0, "_fill_paint": true,
			"angle": rad_to_deg(d["angle"]), "colors": stops.map(func(x): return x[1]), "offsets": stops.map(func(x): return x[0])}
		if p0 != null:
			fe.merge({"p0": p0, "p1": p1, "grad_type": _TextGrad.type_of(d["type"])})
		fx.insert(0, fe)
		# solo cambió el degradado (arrastre en el lienzo): sin rehacer capas
		var tf = shape.get_node_or_null("TextFx")
		if tf and tf.has_method("swap_fill_gradient") and tf.swap_fill_gradient(fx):
			return
	if fx.is_empty():
		shape.remove_meta("effects")
	else:
		shape.set_meta("effects", fx)
	_TextFxRef.sync(shape)

func _write_fill_paint(shape, value, line_body: bool = false) -> void:
	if not (value is Dictionary):
		return
	var kind := String(value.get("type", "solid"))
	if shape is Line2D and not line_body:
		# relleno del pincel: color plano (un degradado usa su primer color)
		var fc: Color = value.get("color", Color(0, 0, 0, 0))
		if kind != "solid":
			var st = value.get("stops", [])
			if st is Array and not st.is_empty() and st[0] is Array and (st[0] as Array).size() >= 2 and st[0][1] is Color:
				fc = st[0][1]
		BrushFill.set_fill(shape, fc)
		return
	if _is_text(shape) and kind != "solid":
		_write_text_fill_grad(shape, value)
		return
	if kind == "solid":
		var c: Color = value.get("color", Color.WHITE)
		if _is_text(shape):
			if shape.has_meta(TEXT_GRAD_META):
				_write_text_fill_grad(shape, null)
			_write_text_color(shape, "font_color", c)
			return
		if _has_shape_gradient(shape):
			shape.clear_fill_gradient()
		elif shape is Line2D and shape.gradient is Gradient:
			shape.gradient = null
		if shape is Line2D and shape.has_meta("brush_grad"):
			shape.remove_meta("brush_grad")
			var rr0: Node = shape.get_node_or_null("StrokeRender")
			if rr0:
				rr0.queue_redraw()
		if "fill_color" in shape: shape.fill_color = c
		elif shape is Polygon2D: shape.color = c
		elif shape is Line2D: shape.default_color = c
		if shape.has_method("queue_redraw"):
			shape.queue_redraw()
		return
	# degradado
	var g := Gradient.new()
	var stops_val = value.get("stops", [])
	if stops_val is Gradient:
		g = stops_val
	elif stops_val is Array and not stops_val.is_empty():
		var offsets: Array[float] = []
		var colors: Array[Color] = []
		for i in range(stops_val.size()):
			var s = stops_val[i]
			if s is Array and s.size() >= 2:
				offsets.append(float(s[0]))
				colors.append(s[1] if s[1] is Color else Color.WHITE)
			elif s is Dictionary:
				offsets.append(float(s.get("offset", 0.0)))
				colors.append(s.get("color", Color.WHITE) if s.get("color") is Color else Color.WHITE)
			elif s is Color:
				offsets.append(0.0 if stops_val.size() < 2 else float(i) / float(stops_val.size() - 1))
				colors.append(s)
		if offsets.size() >= 2:
			g.offsets = PackedFloat32Array(offsets)
			g.colors = PackedColorArray(colors)
	if shape is VectorShape or shape is VectorPath:
		if kind == "radial":
			shape.fill_gradient_type = 1
		elif kind in ["conic", "angular", "sweep"]:
			shape.fill_gradient_type = 2
		elif kind == "diamond":
			shape.fill_gradient_type = 3
		elif kind in ["box", "square"]:
			shape.fill_gradient_type = 4
		elif kind == "spiral":
			shape.fill_gradient_type = 5
		elif kind in ["reflected", "reflexionado", "mirror"]:
			shape.fill_gradient_type = 6
		else:
			shape.fill_gradient_type = 0
		if value.has("p0") and value["p0"] is Vector2 and value["p0"] != Vector2(-1, -1):
			shape.fill_gradient_p0 = value["p0"]
		if value.has("p1") and value["p1"] is Vector2 and value["p1"] != Vector2(-1, -1):
			shape.fill_gradient_p1 = value["p1"]
		if value.has("angle"):
			shape._internal_point_update = true
			shape.fill_gradient_angle = float(value["angle"])
			shape._internal_point_update = false
		shape.fill_gradient = g
	elif shape is Line2D:
		# Degradado 2D con dos puntos (el render de calidad del pincel).
		var rr = load("res://script_gdscript/shapes/brush_stroke_render.gd").attach(shape)
		shape.gradient = null
		rr.fill_gradient = g
		rr.fill_gradient_type = 1 if kind == "radial" else 0
		if value.has("p0") and value.has("p1"):
			rr.set_gradient_points(value["p0"], value["p1"])
		elif not shape.has_meta("brush_grad_a"):
			rr.set_gradient_points(Vector2(0.1, 0.5), Vector2(0.9, 0.5))
	elif shape is Polygon2D:
		shape.color = Color.WHITE
		shape.texture = _grad_tex_for(g)
	if shape.has_method("queue_redraw"):
		shape.queue_redraw()

## Pintura del trazo: color plano o degradado (lineal / radial).
func _read_stroke_paint(shape) -> Variant:
	if shape is Line2D:
		return _read_fill_paint(shape, true)   # en una línea, el cuerpo ES el trazo
	if not ("stroke_color" in shape) or _is_text(shape):
		return null
	if shape.has_method("has_gradient_stroke") and shape.has_gradient_stroke():
		var g: Gradient = shape.stroke_gradient
		var stops: Array = []
		for i in g.get_point_count():
			stops.append([g.get_offset(i), g.get_color(i)])
		return {"type": "radial" if int(shape.stroke_gradient_type) == 1 else "linear",
			"angle": float(shape.stroke_gradient_angle), "stops": stops}
	return {"type": "solid", "color": shape.stroke_color}

func _write_stroke_paint(shape, value) -> void:
	if not (value is Dictionary):
		return
	if shape is Line2D:
		_write_fill_paint(shape, value, true)
		return
	if not ("stroke_color" in shape) or _is_text(shape):
		return
	var kind := String(value.get("type", "solid"))
	if kind == "solid":
		if shape.has_method("clear_stroke_gradient"):
			shape.clear_stroke_gradient()
		shape.stroke_color = value.get("color", shape.stroke_color)
		return
	if not shape.has_method("has_gradient_stroke"):
		return
	var g := _gradient_from_stops(value.get("stops", []))
	if g.get_point_count() < 2:
		return
	shape.stroke_gradient_type = 1 if kind == "radial" else 0
	shape.stroke_gradient_angle = float(value.get("angle", 0.0))
	# Un trazo invisible (grosor 0) con degradado no se vería: darle grosor.
	if float(shape.stroke_width) <= 0.0:
		shape.stroke_width = 2.0
	shape.stroke_color.a = 1.0 if shape.stroke_color.a <= 0.0 else shape.stroke_color.a
	shape.stroke_gradient = g

func _gradient_from_stops(stops_val) -> Gradient:
	if stops_val is Gradient:
		return (stops_val as Gradient).duplicate()
	var g := Gradient.new()
	var offsets := PackedFloat32Array()
	var colors := PackedColorArray()
	if stops_val is Array:
		for i in stops_val.size():
			var st = stops_val[i]
			if st is Array and st.size() >= 2:
				offsets.append(float(st[0]))
				colors.append(st[1] if st[1] is Color else Color.WHITE)
			elif st is Dictionary:
				offsets.append(float(st.get("offset", 0.0)))
				colors.append(st.get("color") if st.get("color") is Color else Color.WHITE)
			elif st is Color:
				offsets.append(float(i) / maxf(1.0, float(stops_val.size() - 1)))
				colors.append(st)
	if offsets.size() >= 2:
		g.offsets = offsets
		g.colors = colors
	return g

func _grad_tex_for(g: Gradient) -> GradientTexture2D:
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 256
	t.height = 1
	return t

## Color de relleno / contorno de una figura de texto → override de tema del
## DisplayLabel + meta persistida.
func _write_text_color(shape, theme_key: String, value: Color) -> void:
	var meta_key := "text_color" if theme_key == "font_color" else "text_outline_color"
	shape.set_meta(meta_key, value)
	if theme_key == "font_outline_color":
		shape.set_meta("stroke_color", value)
	var dl := _text_label(shape)
	if dl:
		dl.add_theme_color_override(theme_key, value)
		if dl.has_method("apply_stroke_meta"):
			dl.apply_stroke_meta()
		else:
			dl.queue_redraw()
	var vrt = shape.get_node_or_null("VectorRichText")
	if vrt:
		if theme_key == "font_color":
			vrt.set_text_color(value)
		else:
			var sw: float = float(shape.get_meta("stroke_width", 0.0))
			vrt.set_stroke_color(value)
			vrt.set_stroke_width(sw)
		vrt.queue_redraw()
		_sync_vrt_runs(shape)
	var ed: Control = shape.get_node_or_null("MultiLineEdit")
	if ed == null:
		ed = shape.get_node_or_null("TitleEdit")
	if ed and ed is TextEdit:
		if theme_key == "font_color":
			ed.add_theme_color_override("font_color", value)
		if ed.syntax_highlighter:
			ed.syntax_highlighter.clear_highlighting_cache()
		ed.queue_redraw()

## El editor nativo (VectorRichText) aplica color/tamaño/trazo/estilo a SUS
## runs: copiarlos al meta y a la etiqueta. Sin esto, al confirmar la edición
## la herramienta le devolvía los runs VIEJOS del meta y se perdía el cambio
## (p.ej. un título a 64 volvía a 24 al salir de editar; el color de la
## selección no se guardaba).
func _sync_vrt_runs(shape) -> void:
	var vrt = shape.get_node_or_null("VectorRichText")
	if vrt == null or not vrt.has_method("get_runs_meta"):
		return
	if String(vrt.get_text()) != String(shape.get_meta("text", "")):
		return
	var vruns: Array = vrt.get_runs_meta()
	shape.set_meta("runs", vruns)
	var dl := _text_label(shape)
	if dl and dl.has_method("set_rich_runs"):
		dl.set_rich_runs(vruns)

func _write_text_outline_size(shape, v: float) -> void:
	shape.set_meta("text_outline", int(v))
	shape.set_meta("stroke_width", maxf(0.0, float(v)))
	var dl := _text_label(shape)
	if dl:
		dl.add_theme_constant_override("outline_size", int(v))
		if dl.has_method("apply_stroke_meta"):
			dl.apply_stroke_meta()
		else:
			dl.queue_redraw()
	var vrt = shape.get_node_or_null("VectorRichText")
	if vrt:
		var sc: Color = shape.get_meta("stroke_color", Color.BLACK)
		vrt.set_stroke_color(sc)
		vrt.set_stroke_width(maxf(0.0, float(v)))
		_sync_vrt_runs(shape)
		vrt.queue_redraw()

## Contenido de una figura de texto → meta + DisplayLabel + editor inline.
func _write_text_content(shape, txt: String) -> void:
	if not _is_text(shape):
		return
	shape.set_meta("text", txt)
	# VAL-01: {pág} / {total} se muestran con el número (se guardan como marcador).
	var shown := PageFields.resolve(txt, shape)
	var dl := _text_label(shape)
	if dl and "text" in dl:
		dl.text = shown
	var vrt = shape.get_node_or_null("VectorRichText")
	if vrt:
		vrt.set_text(shown)
		vrt.queue_redraw()
	var me: Node = shape.get_node_or_null("MultiLineEdit")
	if me == null: me = shape.get_node_or_null("LineEdit")
	if me == null: me = shape.get_node_or_null("TitleEdit")
	if me and "text" in me:
		me.text = txt
	_refit_text_shape(shape)

## Alineación horizontal del texto: "left"|"center"|"right"|"fill".
func _write_text_align(shape, value) -> void:
	if not _is_text(shape):
		return
	var mode := String(value)
	shape.set_meta("text_align", mode)
	var dl := _text_label(shape)
	if dl and "horizontal_alignment" in dl:
		var ha: HorizontalAlignment = {
			"left": HORIZONTAL_ALIGNMENT_LEFT, "center": HORIZONTAL_ALIGNMENT_CENTER,
			"right": HORIZONTAL_ALIGNMENT_RIGHT, "fill": HORIZONTAL_ALIGNMENT_FILL,
		}.get(mode, HORIZONTAL_ALIGNMENT_LEFT)
		dl.horizontal_alignment = ha
		if dl is WorldTextLabel:
			dl._outline_dirty = true
			dl._polys_baked = false
			dl._refresh_local_rect()
		dl.queue_redraw()
	var vrt = shape.get_node_or_null("VectorRichText")
	if vrt:
		vrt.set_paragraph_align(mode)
		vrt.queue_redraw()

## Alineación vertical del texto: "top"|"middle"|"bottom".
func _write_text_valign(shape, value) -> void:
	if not _is_text(shape):
		return
	var mode := String(value)
	shape.set_meta("text_valign", mode)
	var dl := _text_label(shape)
	if dl and "vertical_alignment" in dl:
		var va: VerticalAlignment = {
			"top": VERTICAL_ALIGNMENT_TOP, "middle": VERTICAL_ALIGNMENT_CENTER,
			"bottom": VERTICAL_ALIGNMENT_BOTTOM,
		}.get(mode, VERTICAL_ALIGNMENT_TOP)
		dl.vertical_alignment = va
		if dl is WorldTextLabel:
			dl._outline_dirty = true
			dl._polys_baked = false
			dl._refresh_local_rect()
		dl.queue_redraw()
	# El nativo no recibía la alineación vertical (solo la etiqueta).
	var vrt_v = shape.get_node_or_null("VectorRichText")
	if vrt_v and vrt_v.has_method("set_vertical_alignment"):
		vrt_v.set_vertical_alignment(mode)
		vrt_v.queue_redraw()

## Interlineado de una figura de texto: meta + constante de tema en la etiqueta
## de display (Label soporta la constante "line_spacing").
func _write_line_spacing(shape, value) -> void:
	if not _is_text(shape):
		return
	var ls := int(clampf(float(value), -100.0, 400.0))
	shape.set_meta("line_spacing", ls)
	var dl: Control = shape.get_node_or_null("DisplayLabel")
	if dl and dl is Label:
		dl.add_theme_constant_override("line_spacing", ls)
		# El overlay vectorial (zoom alto / runs / trazo) cachea la geometría.
		if dl.has_method("invalidate_layout"):
			dl.invalidate_layout()
		dl.queue_redraw()
	var vrt = shape.get_node_or_null("VectorRichText")
	if vrt:
		vrt.set_paragraph_line_spacing(float(ls))
		vrt.queue_redraw()
	var me: Control = shape.get_node_or_null("MultiLineEdit")
	if me and me is TextEdit:
		me.add_theme_constant_override("line_spacing", ls)
		me.queue_redraw()
	_refit_text_shape(shape)

## Tamaño de fuente de una figura de texto: meta + etiqueta de display
## (WorldTextLabel.world_font_size o theme override) + editor inline.
func _write_font_size(shape, value) -> void:
	if not _is_text(shape):
		return
	var fs := int(clampf(float(value), 4.0, 400.0))
	shape.set_meta("font_size", fs)
	var dl: Control = shape.get_node_or_null("DisplayLabel")
	if dl:
		if "world_font_size" in dl:
			dl.world_font_size = fs
		else:
			dl.add_theme_font_size_override("font_size", fs)
		dl.queue_redraw()
	var vrt = shape.get_node_or_null("VectorRichText")
	if vrt:
		vrt.set_font_size(float(fs))
		_sync_vrt_runs(shape)
		vrt.queue_redraw()
	var me: Control = shape.get_node_or_null("MultiLineEdit")
	if me == null: me = shape.get_node_or_null("LineEdit")
	if me == null: me = shape.get_node_or_null("TitleEdit")
	if me:
		me.add_theme_font_size_override("font_size", fs)
		if me.has_method("queue_redraw"):
			me.queue_redraw()
	_refit_text_shape(shape)

func _write_letter_proportions(shape, value) -> void:
	if not _is_text(shape):
		return
	if value == null or (value is Dictionary and value.is_empty()):
		if shape.has_meta("letter_proportions"):
			shape.remove_meta("letter_proportions")
	elif value is Dictionary:
		shape.set_meta("letter_proportions", value)
	var dl: Control = shape.get_node_or_null("DisplayLabel")
	if dl:
		if dl.has_method("set_letter_proportions"):
			dl.set_letter_proportions(value if value is Dictionary else {})
		elif dl.has_method("queue_redraw"):
			dl.queue_redraw()
	_after_letter_fx(shape)

## Onda / arco e interletra progresiva (panel Letras avanzadas): metas del
## texto; el motor nativo y el overlay las pintan letra a letra.
func _write_letter_fx(shape, prop: String, value) -> void:
	if not _is_text(shape):
		return
	if value is Dictionary and not (value as Dictionary).is_empty():
		shape.set_meta(prop, (value as Dictionary).duplicate())
	elif shape.has_meta(prop):
		shape.remove_meta(prop)
	var dl = shape.get_node_or_null("DisplayLabel")
	if dl and dl.has_method("invalidate_layout"):
		dl.invalidate_layout()
	_after_letter_fx(shape)

## Tras cambiar cualquier efecto de letras: repintar y reajustar la caja
## (con las proporciones la primera letra puede ser el doble de grande).
func _after_letter_fx(shape) -> void:
	TextCore.refresh_letter_fx(shape)
	if String(shape.get_meta("shape_type", "")) == "text_title":
		_refit_text_shape(shape)

## Sangrías Publisher (unidades de mundo): left/right 0..500,
## first -500..500 (negativa = francesa); espacio antes / después de cada
## párrafo 0..1000. Meta + re-bake del overlay.
func _write_indent(shape, prop: String, value) -> void:
	if not _is_text(shape):
		return
	var v := float(value)
	if prop == "indent_first":
		v = clampf(v, -500.0, 500.0)
	elif prop.begins_with("space_"):
		v = clampf(v, 0.0, 1000.0)
	else:
		v = clampf(v, 0.0, 500.0)
	shape.set_meta(prop, v)
	var dl: Control = shape.get_node_or_null("DisplayLabel")
	if dl:
		if dl.has_method("apply_indent_meta"):
			dl.apply_indent_meta()
		elif dl.has_method("queue_redraw"):
			dl.queue_redraw()
	var vrt = shape.get_node_or_null("VectorRichText")
	if vrt:
		var il = float(shape.get_meta("indent_left", 0.0))
		var ir = float(shape.get_meta("indent_right", 0.0))
		var fi = float(shape.get_meta("indent_first", 0.0))
		vrt.set_paragraph_indents(il, ir, fi)
		TextCore.apply_paragraph_spacing(shape, vrt)
		vrt.queue_redraw()
	var me: Control = shape.get_node_or_null("MultiLineEdit")
	if me and me is TextEdit:
		var sb := me.get_theme_stylebox("normal")
		if sb is StyleBoxFlat:
			if prop == "indent_left":
				sb.content_margin_left = v
			elif prop == "indent_right":
				sb.content_margin_right = v
			me.queue_redraw()
	_refit_text_shape(shape)

## Cambió la lista: nativo primero (de él sale el hueco de la marca), luego
## la etiqueta y la caja.
func _after_paragraph_style(shape) -> void:
	TextCore.apply_paragraph_spacing(shape, shape.get_node_or_null("VectorRichText"))
	var dl: Control = shape.get_node_or_null("DisplayLabel")
	if dl and dl.has_method("apply_indent_meta"):
		dl.apply_indent_meta()
	_refit_text_shape(shape)

## ¿Marco de texto (párrafo con ancho), no texto de punto?
func _is_text_frame(shape) -> bool:
	return _is_text(shape) and String(shape.get_meta("shape_type", "")) == "text_paragraph"

func _write_columns(shape: Node2D, prop: String, value: Variant) -> void:
	if not _is_text_frame(shape):
		return
	if prop == "columns":
		shape.set_meta("columns", clampi(int(value), 1, 16))
	elif prop == "column_gap":
		shape.set_meta("column_gap", maxf(0.0, float(value)))
	var vrt = shape.get_node_or_null("VectorRichText")
	if vrt:
		var cols = int(shape.get_meta("columns", 1))
		var gap = float(shape.get_meta("column_gap", 20.0))
		vrt.set_columns(cols, gap)
		vrt.queue_redraw()
	# Con otras columnas el texto ocupa otro alto: el marco se reajusta (antes,
	# al deshacer un cambio de columnas el alto se quedaba en el del cambio).
	_refit_text_shape(shape)
	_refit_text_later(shape)

## El editor nativo maqueta un par de fotogramas después de cambiar fuente o
## tamaño: el ajuste inmediato puede leer la medida vieja (el recuadro quedaba
## unos píxeles corto, también al deshacer). Se repite una vez más tarde.
var _refit_pending := {}

func _refit_text_later(shape: Node2D) -> void:
	if _refit_pending.has(shape) or not is_inside_tree():
		return
	_refit_pending[shape] = true
	for _i in 2:
		await get_tree().process_frame
	_refit_pending.erase(shape)
	if is_instance_valid(shape):
		_refit_text_now(shape)

func _refit_text_shape(shape: Node2D) -> void:
	_refit_text_now(shape)
	if is_instance_valid(shape) and _is_text(shape):
		_refit_text_later(shape)

func _refit_text_now(shape: Node2D) -> void:
	if not is_instance_valid(shape) or not _is_text(shape):
		return
	var vrt = shape.get_node_or_null("VectorRichText")
	var dl: Control = shape.get_node_or_null("DisplayLabel")
	var me: Control = shape.get_node_or_null("MultiLineEdit")
	if me == null: me = shape.get_node_or_null("TitleEdit")
	var st := String(shape.get_meta("shape_type", ""))
	if st == "text_paragraph" and vrt and vrt.has_method("is_vertical") and vrt.is_vertical():
		# VERTICAL: el alto del marco lo decide el usuario (las columnas se
		# cortan ahí) y el ancho crece con las columnas, hacia la izquierda
		var vh := float(shape.get_meta("height", 300.0))
		vrt.set_frame_size(Vector2(1.0, vh))
		var vw := maxf(40.0, vrt.get_content_size().x)
		vrt.set_frame_size(Vector2(vw, vh))
		vrt.custom_minimum_size = Vector2(vw, vh)
		vrt.size = Vector2(vw, vh)
		shape.set_meta("width", vw)
		for c in [dl, me]:
			if c:
				c.custom_minimum_size = Vector2(vw, vh)
				c.size = Vector2(vw, vh)
	elif st == "text_paragraph":
		var w := float(shape.get_meta("width", 350.0))
		var h := 100.0
		if vrt:
			vrt.set_frame_size(Vector2(w, 100000.0))
			var csz: Vector2 = vrt.get_content_size()
			h = maxf(40.0, csz.y + LetterFx.wave_extent(shape, String(shape.get_meta("text", "")).length()))
			# Varias columnas: con el marco «infinito» todo cae en la primera y
			# el alto era el de UNA columna (la 2.ª quedaba vacía y el texto
			# desbordaba la página). Se busca el alto mínimo en que el texto
			# cabe repartido en todas (columnas equilibradas, como InDesign).
			var ncol := int(shape.get_meta("columns", 1))
			if ncol > 1 and vrt.has_method("is_overset"):
				var lo := maxf(20.0, h / ncol)
				var hi := h
				for _i in 12:
					var mid := (lo + hi) * 0.5
					vrt.set_frame_size(Vector2(w, mid))
					if vrt.is_overset():
						lo = mid
					else:
						hi = mid
					if hi - lo < 1.0:
						break
				h = maxf(40.0, ceilf(hi) + 2.0)
			vrt.set_frame_size(Vector2(w, h))
			vrt.custom_minimum_size = Vector2(w, h)
			vrt.size = Vector2(w, h)
		elif dl is WorldTextLabel:
			h = maxf(40.0, dl.wrapped_content_height(str(shape.get_meta("text", ""))))
		shape.set_meta("height", h)
		if dl:
			dl.custom_minimum_size = Vector2(w, h)
			dl.size = Vector2(w, h)
		if me:
			me.custom_minimum_size = Vector2(w, h)
			me.size = Vector2(w, h)
	elif st == "text_title":
		var sz := Vector2(250.0, 40.0)
		if vrt:
			var csz: Vector2 = vrt.get_content_size()
			# El motor nativo no cuenta el desplazamiento vertical de la onda.
			csz.y += LetterFx.wave_extent(shape, String(shape.get_meta("text", "")).length())
			sz = Vector2(maxf(csz.x + 24.0, 120.0), maxf(csz.y + 6.0, 36.0))
			vrt.custom_minimum_size = sz
			vrt.size = sz
		elif dl is WorldTextLabel:
			var rsz = dl.get_world_minimum_size(str(shape.get_meta("text", "")))
			sz = Vector2(maxf(rsz.x + 24.0, 120.0), maxf(rsz.y + 6.0, 36.0))
		shape.set_meta("width", sz.x)
		shape.set_meta("height", sz.y)
		if dl:
			dl.custom_minimum_size = sz
			dl.size = sz
		if me:
			me.custom_minimum_size = sz
			me.size = sz

func _write_extent(shape, prop: String, v: float) -> void:
	if _is_text(shape):
		var w := float(shape.get_meta("width", 350.0))
		var h := float(shape.get_meta("height", 65.0))
		if prop == "width": w = v
		else: h = v
		shape.set_meta("width", w)
		shape.set_meta("height", h)
		if _mt and _mt.has_method("_update_text_node_sizes"):
			_mt._update_text_node_sizes(shape, w, h)
		else:
			var dl: Control = shape.get_node_or_null("DisplayLabel")
			var me: Control = shape.get_node_or_null("MultiLineEdit")
			if not me: me = shape.get_node_or_null("LineEdit")
			if not me: me = shape.get_node_or_null("TitleEdit")
			if dl:
				if dl is WorldTextLabel:
					dl.set_world_size(Vector2(w, h))
				else:
					dl.custom_minimum_size = Vector2(w, h)
					dl.size = Vector2(w, h)
			if me:
				me.custom_minimum_size = Vector2(w, h)
				me.size = Vector2(w, h)
			var vrt: Control = shape.get_node_or_null("VectorRichText")
			if vrt:
				vrt.set_frame_size(Vector2(w, h))
				vrt.custom_minimum_size = Vector2(w, h)
				vrt.size = Vector2(w, h)
		# Marco de texto: con otro ancho el texto ocupa otro alto; el marco se
		# ajusta (también al deshacer: antes se quedaba con el alto viejo).
		if prop == "width" and _is_text_frame(shape):
			_refit_text_shape(shape)
			_refit_text_later(shape)
		return
	if "artboard_size" in shape:
		var sz: Vector2 = shape.artboard_size
		if prop == "width": sz.x = v
		else: sz.y = v
		shape.artboard_size = sz
		return
	if "size" in shape:
		var sz: Vector2 = shape.get("size")
		if prop == "width": sz.x = v
		else: sz.y = v
		if shape is VectorShape and shape.has_doc_extent():
			shape.set_doc_extent(DVec2.from_v2(sz))
		else:
			shape.set("size", sz)
		return
	# Figuras basadas en una lista de puntos locales: polígono (`vertices`),
	# Line2D (`points`), Polygon2D (`polygon`). Se escala la lista sobre el
	# centro de su caja local (misma idea que MoveTool al redimensionar por
	# vértices).
	var pts_field := ""
	for campo in ["vertices", "points", "polygon"]:
		if campo in shape:
			pts_field = campo
			break
	if pts_field != "":
		var verts: PackedVector2Array = shape.get(pts_field)
		if verts.is_empty():
			return
		var lb := _local_bounds(verts)
		var f := _extent_factor(lb.size, prop, v - _stroke_extra(shape, lb.size, prop))
		var c := lb.get_center()
		var nv := PackedVector2Array()
		for p in verts:
			nv.append(c + (p - c) * f)
		if pts_field == "vertices" and shape is VectorShape and shape.has_doc_vertices():
			shape.set_doc_vertices(DVec2.array_from_v2(nv))
		else:
			shape.set(pts_field, nv)
		return

	# Trazo Bézier (Path2D): escala puntos y tiradores sobre el centro del
	# bounding box local de la curva horneada.
	if shape is Path2D and shape.curve:
		var cv: Curve2D = shape.curve
		if cv.point_count == 0:
			return
		var full: Rect2 = _Compound.merge_rect(shape, _local_bounds(cv.get_baked_points()))   # con todas las partes
		var lbs := full.size
		var f := _extent_factor(lbs, prop, v - _stroke_extra(shape, lbs, prop))
		var c := full.get_center()
		_Compound.scale(shape, f, c)
		for i in cv.point_count:
			cv.set_point_position(i, c + (cv.get_point_position(i) - c) * f)
			cv.set_point_in(i, cv.get_point_in(i) * f)
			cv.set_point_out(i, cv.get_point_out(i) * f)
		return

	if prop == "width" and "width" in shape:
		shape.set("width", v)
		return
	elif prop == "height" and "height" in shape:
		shape.set("height", v)
		return

	# Último recurso — Sprite2D (imagen): no tiene geometría propia, se escala el
	# nodo para alcanzar el ancho/alto pedido, medido en su caja global actual
	# (get_rect() + to_global ya es escala-consciente).
	# Grupo: se escalan sus piezas, sin mover su centro.
	if String(shape.get_meta("shape_type", "")) == "group" and _mt and _mt.has_method("_global_rect"):
		var r0: Rect2 = _mt._global_rect(shape)
		var cur := r0.size.x if prop == "width" else r0.size.y
		if cur > 0.001:
			_mt.scale_group(shape, r0.get_center(), v / cur if prop == "width" else 1.0, v / cur if prop == "height" else 1.0)
		return
	if shape is Sprite2D:
		var gb := _bounds(shape)
		var axis := gb.x if prop == "width" else gb.y
		if axis > 0.001:
			var factor := v / axis
			var sc: Vector2 = shape.scale
			shape.scale = (Vector2(sc.x * factor, sc.y) if prop == "width"
				else Vector2(sc.x, sc.y * factor))

## Lo que el grosor del trazo añade a la caja medida (W/H la incluye): sin
## descontarlo, pedir 129 dejaba 131. Solo sin girar ni escalar.
func _stroke_extra(shape, geo: Vector2, prop: String) -> float:
	if not (shape is Line2D or shape is Path2D) or absf(shape.global_rotation) > 0.001 or not (shape.global_scale as Vector2).is_equal_approx(Vector2.ONE):
		return 0.0
	var b := _bounds(shape)
	return maxf(0.0, b.x - geo.x if prop == "width" else b.y - geo.y)

## Factor de escala por eje: solo cambia el eje que se edita, el otro se mantiene.
func _extent_factor(current: Vector2, prop: String, v: float) -> Vector2:
	return Vector2(
		v / current.x if prop == "width" and current.x > 0.001 else 1.0,
		v / current.y if prop == "height" and current.y > 0.001 else 1.0)

func _local_bounds(pts: PackedVector2Array) -> Rect2:
	if pts.is_empty():
		return Rect2()
	var r := Rect2(pts[0], Vector2.ZERO)
	for i in range(1, pts.size()):
		r = r.expand(pts[i])
	return r

func _sync_doc(shape) -> void:
	if shape is VectorShape:
		shape.doc_position = DVec2.from_v2(shape.position)

func _post_write() -> void:
	_set_draft(false)
	if _mt and _mt.has_method("_update_bounding_box"):
		_mt._update_bounding_box()
	var ge := get_node_or_null("/root/GlobalEvents")
	if ge:
		# object_style_changed vuelve a entrar en _on_event → changed: antes
		# los paneles se sincronizaban DOS veces por escritura (~8 ms extra).
		_in_post_write = true
		ge.emit_safe("object_style_changed")
		_in_post_write = false
	changed.emit(current_props())

var _in_post_write := false
var _live_pending := false
var _draft_shapes: Array = []

## Escritura EN VIVO (arrastres): sin object_style_changed (la caja de
## selección pesada, capas, miniaturas…) y con UN solo aviso por fotograma
## aunque lleguen varios movimientos. El aviso completo llega al soltar
## (commit_live / apply → _post_write).
## `sync_panels = false` (arrastre en un selector de color): ni siquiera
## sincroniza los paneles (~35 oyentes, ~15 ms por fotograma); al soltar,
## el paso de deshacer hace el aviso completo.
## `draft`: contorno del texto en baja resolución durante el gesto (solo
## para lo que rehace el contorno: tamaño, letras avanzadas…). Los efectos no
## lo tocan: con borrador el texto cambiaba de calidad al arrastrar y al soltar
## (parpadeo) y se rehacía el contorno dos veces.
func post_write_live(sync_panels: bool = true, draft: bool = true) -> void:
	if draft:
		_set_draft(true)
	_live_sync = _live_sync or sync_panels
	if _live_pending:
		return
	_live_pending = true
	_flush_live.call_deferred()

var _live_sync := false

func _flush_live() -> void:
	_live_pending = false
	if _mt and _mt.has_method("_update_bounding_box"):
		_mt._update_bounding_box()
	if _live_sync:
		changed.emit(current_props())
	_live_sync = false

## Contorno vectorial en baja resolución mientras se arrastra (modo sin
## extensión nativa: rehornear 512 px por paso costaba ~34 ms).
func _set_draft(on: bool) -> void:
	if on:
		for s in _selection:
			if not is_instance_valid(s) or s in _draft_shapes:
				continue
			var dl = s.get_node_or_null("DisplayLabel") if s is Node else null
			if dl and dl.has_method("set_draft") and dl.has_method("is_vector_override_active") and dl.is_vector_override_active():
				dl.set_draft(true)
				_draft_shapes.append(s)
	elif not _draft_shapes.is_empty():
		for s in _draft_shapes:
			if is_instance_valid(s):
				var dl = s.get_node_or_null("DisplayLabel")
				if dl and dl.has_method("set_draft"):
					dl.set_draft(false)
		_draft_shapes.clear()

# ── alineación / distribución ────────────────────────────────────────────────
## mode: left | center_h | right | top | middle | bottom
## `modes`: un String ("left") o un Array (["left","top"]) para alinear en los
## dos ejes a la vez. Referencia: caja combinada de la selección (2+) o el
## artboard que la contiene (1). Una sola acción de undo.
## Referencia de alinear: "auto" (selección si hay 2+, si no la página),
## "selection", "page" (la página de cada objeto) o "key" (objeto clave: el
## último seleccionado, que no se mueve — como Illustrator / Affinity).
var align_to := "auto"

func align(modes, to: String = "") -> void:
	_sync_selection()
	if _selection.is_empty():
		return
	var mode_ref := to if to != "" else align_to
	var key_obj: Node = _selection[_selection.size() - 1] if mode_ref == "key" and _selection.size() >= 2 else null
	var ref := _align_reference(mode_ref)
	if ref.size == Vector2.ZERO:
		return
	var lista: Array = modes if modes is Array else [modes]
	if "full_rect" in lista or "full_size" in lista:
		_align_full_rect(ref)
		return
	var moves := []
	for s in _selection:
		if s == key_obj:
			continue   # el objeto clave no se mueve
		var r: Rect2 = _visual_rect(s)
		if mode_ref == "page" and _selection.size() >= 2:
			ref = _page_rect_of(s)
			if ref.size == Vector2.ZERO:
				continue
		var d := Vector2.ZERO
		for mode in lista:
			match mode:
				"left":     d.x = ref.position.x - r.position.x
				"center_h": d.x = ref.get_center().x - r.get_center().x
				"right":    d.x = ref.end.x - r.end.x
				"top":      d.y = ref.position.y - r.position.y
				"middle":   d.y = ref.get_center().y - r.get_center().y
				"bottom":   d.y = ref.end.y - r.end.y
		if d != Vector2.ZERO:
			moves.append({"s": s, "before": s.global_position, "after": s.global_position + d})
	_commit_moves("Alinear " + "+".join(lista), moves)

func _align_full_rect(ref: Rect2) -> void:
	var recs := []
	for s in _selection:
		if not is_instance_valid(s):
			continue
		var before_pos: Vector2 = s.global_position
		var before_size: Vector2 = Vector2.ZERO
		if "size" in s:
			before_size = s.size
		elif s is VectorShape and s.has_doc_extent():
			before_size = s.get_doc_extent().to_v2()
		var before_meta = s.get_meta("anchor_preset", "")
		var after_pos: Vector2 = ref.position
		var after_size: Vector2 = ref.size
		recs.append({
			"s": s,
			"before_pos": before_pos, "after_pos": after_pos,
			"before_size": before_size, "after_size": after_size,
			"before_meta": before_meta, "after_meta": "full_rect"
		})
	if recs.is_empty():
		return
	var apply_rec := func(r: Dictionary, is_after: bool) -> void:
		var s = r["s"]
		if not is_instance_valid(s):
			return
		var pos: Vector2 = r["after_pos"] if is_after else r["before_pos"]
		var sz: Vector2 = r["after_size"] if is_after else r["before_size"]
		var meta: String = r["after_meta"] if is_after else r["before_meta"]
		s.global_position = pos
		if meta != "":
			s.set_meta("anchor_preset", meta)
		elif s.has_meta("anchor_preset"):
			s.remove_meta("anchor_preset")
		if sz != Vector2.ZERO:
			_write_extent(s, "width", sz.x)
			_write_extent(s, "height", sz.y)
		_sync_doc(s)
	var do_fn := func() -> void:
		for r in recs:
			apply_rec.call(r, true)
		_post_write()
	var undo_fn := func() -> void:
		for r in recs:
			apply_rec.call(r, false)
		_post_write()
	var hm := get_node_or_null("/root/HistoryManager")
	if hm and hm.has_method("register_action"):
		hm.register_action("Alinear Todo Tamaño")
		hm.add_do(do_fn)
		hm.add_undo(undo_fn)
		hm.commit()
	do_fn.call()


## axis: h | v (también "horizontal" / "vertical": el inspector de Modern y el
## menú contextual lo llamaban así y se repartía en el OTRO eje).
## mode: "gaps" = huecos iguales entre bordes (3+), "centers" = centros a la
## misma distancia (3+). gap >= 0: separación FIJA en px (2+), desde el
## primero (o el objeto clave).
func distribute(axis: String, mode: String = "gaps", gap_fixed: float = -1.0) -> void:
	_sync_selection()
	axis = "v" if axis.begins_with("v") else "h"
	if gap_fixed >= 0.0:
		_distribute_fixed(axis, gap_fixed)
		return
	if mode == "centers":
		_distribute_centers(axis)
		return
	if _selection.size() < 3:
		return
	var items := []
	for s in _selection:
		items.append({"s": s, "r": _visual_rect(s)})
	items.sort_custom(func(a, b):
		var ka: float = a["r"].get_center().x if axis == "h" else a["r"].get_center().y
		var kb: float = b["r"].get_center().x if axis == "h" else b["r"].get_center().y
		return ka < kb)
	var first_r: Rect2 = items[0]["r"]
	var last_r: Rect2 = items[items.size() - 1]["r"]
	var span: float
	var sum_sizes := 0.0
	if axis == "h":
		span = last_r.end.x - first_r.position.x
		for it in items: sum_sizes += it["r"].size.x
	else:
		span = last_r.end.y - first_r.position.y
		for it in items: sum_sizes += it["r"].size.y
	var gap := (span - sum_sizes) / float(items.size() - 1)
	var cursor: float = first_r.position.x if axis == "h" else first_r.position.y
	var moves := []
	for it in items:
		var s = it["s"]
		var r: Rect2 = it["r"]
		var d := Vector2.ZERO
		if axis == "h":
			d.x = cursor - r.position.x
			cursor += r.size.x + gap
		else:
			d.y = cursor - r.position.y
			cursor += r.size.y + gap
		if d != Vector2.ZERO:
			moves.append({"s": s, "before": s.global_position, "after": s.global_position + d})
	_commit_moves("Distribuir " + axis, moves)

## Separación fija entre bordes (2+ objetos), en el orden en que están.
func _distribute_fixed(axis: String, gap: float) -> void:
	if _selection.size() < 2:
		return
	var items := _sorted_items(axis)
	var cursor: float = items[0]["r"].end.x + gap if axis == "h" else items[0]["r"].end.y + gap
	var moves := []
	for i in range(1, items.size()):
		var s = items[i]["s"]
		var r: Rect2 = items[i]["r"]
		var d := Vector2(cursor - r.position.x, 0.0) if axis == "h" else Vector2(0.0, cursor - r.position.y)
		cursor += (r.size.x if axis == "h" else r.size.y) + gap
		if d != Vector2.ZERO:
			moves.append({"s": s, "before": s.global_position, "after": s.global_position + d})
	_commit_moves("Distribuir %s · %s px" % [axis, String.num(gap, 1)], moves)

## Centros a la misma distancia (3+), entre el primero y el último.
func _distribute_centers(axis: String) -> void:
	if _selection.size() < 3:
		return
	var items := _sorted_items(axis)
	var c0: float = items[0]["r"].get_center().x if axis == "h" else items[0]["r"].get_center().y
	var c1: float = items[-1]["r"].get_center().x if axis == "h" else items[-1]["r"].get_center().y
	var step := (c1 - c0) / float(items.size() - 1)
	var moves := []
	for i in range(1, items.size() - 1):
		var s = items[i]["s"]
		var r: Rect2 = items[i]["r"]
		var target := c0 + step * i
		var d := Vector2(target - r.get_center().x, 0.0) if axis == "h" else Vector2(0.0, target - r.get_center().y)
		if not d.is_zero_approx():
			moves.append({"s": s, "before": s.global_position, "after": s.global_position + d})
	_commit_moves("Distribuir centros " + axis, moves)

func _sorted_items(axis: String) -> Array:
	var items := []
	for s in _selection:
		items.append({"s": s, "r": _visual_rect(s)})
	items.sort_custom(func(a, b):
		var ka: float = a["r"].get_center().x if axis == "h" else a["r"].get_center().y
		var kb: float = b["r"].get_center().x if axis == "h" else b["r"].get_center().y
		return ka < kb)
	return items

func _page_rect_of(s: Node) -> Rect2:
	var mgr := get_tree().get_first_node_in_group("artboard_manager") if get_tree() else null
	if mgr and mgr.has_method("owning_artboard"):
		var ab = mgr.owning_artboard(s)
		if is_instance_valid(ab):
			return Rect2(ab.global_position, ab.artboard_size)
	return Rect2()

func _align_reference(mode_ref: String = "auto") -> Rect2:
	if mode_ref == "key" and _selection.size() >= 2:
		return _visual_rect(_selection[_selection.size() - 1])
	if mode_ref == "page":
		return _page_rect_of(_selection[0])
	if _selection.size() >= 2:
		var u := Rect2()
		for s in _selection:
			u = _visual_rect(s) if u.size == Vector2.ZERO else u.merge(_visual_rect(s))
		return u
	# selección única → el artboard que la contiene
	var mgr := get_tree().get_first_node_in_group("artboard_manager") if get_tree() else null
	if mgr and mgr.has_method("owning_artboard"):
		var ab = mgr.owning_artboard(_selection[0])
		if is_instance_valid(ab):
			return Rect2(ab.global_position, ab.artboard_size)
	return Rect2()

## VAL-26: caja para ALINEAR / DISTRIBUIR. Un título tiene una caja mínima
## (120 × 36 + margen) para poder pincharlo; para alinear cuenta solo lo que
## se ve (el contenido del texto nativo), como Illustrator o Figma.
func _visual_rect(s: Node) -> Rect2:
	# (la herramienta Mover da la geometría; si aún no existe o se borró, se
	# busca de nuevo y, sin ella, la caja del propio objeto)
	if not is_instance_valid(_mt):
		_mt = _get_move_tool()
	var r: Rect2
	if is_instance_valid(_mt) and _mt.has_method("_global_rect"):
		r = _mt._global_rect(s)
	elif s is CanvasItem and s.has_method("get_global_transform"):
		var lb: Vector2 = _bounds(s) if s is Node2D else Vector2.ZERO
		r = Rect2((s as Node2D).global_position, lb) if s is Node2D else Rect2()
	else:
		r = Rect2()
	if s is Node2D and String(s.get_meta("shape_type", "")) == "text_title":
		var vrt = s.get_node_or_null("VectorRichText")
		if vrt and vrt.has_method("get_content_size"):
			var csz: Vector2 = vrt.get_content_size()
			if csz.x > 0.0 and csz.y > 0.0:
				var xf: Transform2D = (vrt as CanvasItem).get_global_transform()
				var off := 0.0
				var box_w: float = (vrt as Control).size.x if vrt is Control else csz.x
				match String(s.get_meta("text_align", "left")):
					"center": off = (box_w - csz.x) / 2.0
					"right": off = box_w - csz.x
				return Rect2(xf.origin + Vector2(off, 0.0) * xf.get_scale(), csz * xf.get_scale())
	return r

func _commit_moves(accion: String, moves: Array) -> void:
	if moves.is_empty():
		return
	var do_fn := func() -> void:
		for m in moves:
			if is_instance_valid(m["s"]):
				m["s"].global_position = m["after"]
				_sync_doc(m["s"])
		_post_write()
	var undo_fn := func() -> void:
		for m in moves:
			if is_instance_valid(m["s"]):
				m["s"].global_position = m["before"]
				_sync_doc(m["s"])
		_post_write()
	var hm := get_node_or_null("/root/HistoryManager")
	if hm and hm.has_method("register_action"):
		hm.register_action(accion)
		hm.add_do(do_fn)
		hm.add_undo(undo_fn)
		hm.commit()
	do_fn.call()

## null si `empty`; si no, el valor (Variant: sin aviso de ternario incompatible).
static func _opt(empty: bool, v: Variant) -> Variant:
	if empty:
		return null
	return v
