# =============================================================================
# RUTA: res://script_gdscript/shapes/brush_stroke_render.gd
# RENDER DE CALIDAD de un trazo de pincel (Line2D) + su DEGRADADO.
#
# · Line2D dibuja un trazo grueso de puntos densos con un círculo en cada
#   unión: con grosor variable (presión) el borde salía festoneado. Este nodo
#   hijo dibuja el mismo trazo con la geometría precisa de los trazados
#   (StrokeGeom: tira continua con inglete, uniones y remates redondos) y el
#   Line2D deja de pintarse (self_modulate alfa 0). El Line2D sigue siendo el
#   modelo: puntos, grosor, curva de presión, color — borrador, guardado,
#   efectos y selección no cambian.
# · Degradado 2D (lineal / radial) con DOS PUNTOS en el espacio, como las
#   figuras: color por vértice. Expone la misma API que VectorShape
#   (fill_gradient, get_gradient_p0_norm, set_gradient_points…) para que la
#   caja de selección (tecla G) dibuje y arrastre sus controles.
# Los datos viven como metas del Line2D (se guardan con él).
# =============================================================================
extends Node2D

const StrokeGeom = preload("res://script_gdscript/shapes/stroke_geom.gd")
const ObjectBrush = preload("res://script_gdscript/shapes/object_brush.gd")
const StrokeTextures = preload("res://script_gdscript/shapes/stroke_textures.gd")
const PathFx = preload("res://script_gdscript/shapes/path_fx.gd")
const STROKE_SHADER := preload("res://shaders/brush_stroke.gdshader")
## Material compartido de los trazos sin degradado (no rompe el agrupado de
## dibujo); con degradado cada trazo tiene el suyo (uniformes propios).
static var _shared_mats: Dictionary = {}   # estilo → material compartido
## Estilo del pincel → uniforme `style` del sombreador.
const STYLE_IDS := {"pencil": 1, "marker": 2, "airbrush": 3}
## Durezas del lápiz: [oscuridad del grafito, cuánto grano rellena, suavidad].
## Las duras (H) dejan ver mucho papel y son grises; las blandas (B) cubren
## más, son más oscuras y de borde más suave.
const PENCIL_GRADES := {
	"2H": [0.45, 0.36, 0.05], "H": [0.55, 0.45, 0.06], "HB": [0.66, 0.55, 0.07],
	"B": [0.75, 0.64, 0.08], "2B": [0.83, 0.72, 0.09], "4B": [0.91, 0.82, 0.11],
	"6B": [0.96, 0.90, 0.13], "8B": [1.0, 0.97, 0.15],
}
const GRADE_ORDER := ["2H", "H", "HB", "B", "2B", "4B", "6B", "8B"]
const DEFAULT_GRADE := "HB"

static func _set_grade(mat: ShaderMaterial, grade: String) -> void:
	var gp: Array = PENCIL_GRADES.get(grade, PENCIL_GRADES[DEFAULT_GRADE])
	mat.set_shader_parameter("pencil_dark", float(gp[0]))
	mat.set_shader_parameter("pencil_fill", float(gp[1]))
	mat.set_shader_parameter("pencil_soft", float(gp[2]))

## Caligrafía: ángulo de la plumilla (grados) y anchura mínima relativa.
const NIB_ANGLE_DEG := 45.0
const NIB_MIN := 0.12
const NODE_NAME := "StrokeRender"

var line: Line2D = null
## Sombreador del trazo (antialias + textura + degradado). Va en el elemento
## hijo que pinta la malla, no en este nodo: este, si el trazo es
## semitransparente, es un GRUPO (se compone entero y luego se le aplica la
## opacidad), así un trazo que se cruza consigo mismo no se oscurece en el
## cruce, en las uniones ni en los remates.
var stroke_material: ShaderMaterial = null
var vector_material: ShaderMaterial = null
var _mesh_ci := RID()
var _internal_point_update := false
var _grad_tex: GradientTexture1D = null

## Añade (o devuelve) el render de `l`.
static func attach(l: Line2D) -> Node2D:
	if not is_instance_valid(l):
		return null
	var r := l.get_node_or_null(NODE_NAME) as Node2D
	if r == null:
		r = load("res://script_gdscript/shapes/brush_stroke_render.gd").new()
		r.name = NODE_NAME
		l.add_child(r)
	r.line = l
	r._hide_native()
	r._update_material()
	r.queue_redraw()
	return r

static func of(l: Node) -> Node2D:
	return l.get_node_or_null(NODE_NAME) as Node2D if is_instance_valid(l) else null

func _ready() -> void:
	if line == null:
		line = get_parent() as Line2D
	_turns += 1
	_turn = _turns
	set_process(is_instance_valid(line) and line.has_meta("brush_ref"))
	if is_processing():
		_sync_ref()
	_hide_native()
	_update_material()
	if line and not line.draw.is_connected(queue_redraw):
		# El Line2D se redibuja al cambiar puntos / grosor / curva / color.
		line.draw.connect(queue_redraw)

## Trazo ENLAZADO (texto en trazado, VGSE fase 3): si cambian el texto o
## el trazado de los que sale, se rehace solo.
var _ref_key := 0

## Mover / girar / escalar el texto en trazado lleva consigo su trazado y su
## texto de origen (como Illustrator). Antes el texto se separaba de la curva.
## Funciona igual con arrastre, flechas, inspector o deshacer: se aplica a
## ellos el mismo cambio que sufrió el trazo enlazado.
var _ref_xf_set := false
var _ref_line_xf := Transform2D.IDENTITY
var _ref_others: Dictionary = {}   # nodo → su transform la última vez

var _ref_nodes := {}
var _ref_parent: Node = null

## Mantiene el enlace con su texto y su trazado aunque cambien de nombre o el
## texto entre en una máscara, un grupo o una fusión (antes se perdía).
func _sync_ref() -> void:
	var parent := line.get_parent()
	if parent == null or not line.is_inside_tree():
		return
	var ref: Dictionary = line.get_meta("brush_ref", {})
	var moved := _ref_parent != parent
	var fixed := {}
	# copia con su propio texto dentro (object_brush.gd, embed)
	var own := line.get_node_or_null(ObjectBrush.OWN)
	if own:
		var want := String(line.name) + "/" + ObjectBrush.OWN
		if String(ref.get("source", "")) != want:
			ref = ref.duplicate()
			ref["source"] = want
			line.set_meta("brush_ref", ref)
		_ref_nodes["source"] = own
	if line.has_meta(ObjectBrush.PATH_COPY):   # se copió con su curva
		var pc = instance_from_id(int(line.get_meta(ObjectBrush.PATH_COPY)))
		if is_instance_valid(pc) and pc.is_inside_tree():
			line.remove_meta(ObjectBrush.PATH_COPY)
			ref = ref.duplicate()
			ref["path"] = String(parent.get_path_to(pc))
			ref.erase("rel")
			ref["joined"] = true   # va con SU curva: la sigue también dentro de un grupo
			line.set_meta("brush_ref", ref)
			_ref_nodes["path"] = pc
	for key in ["source", "path"]:
		var now := parent.get_node_or_null(NodePath(String(ref.get(key, ""))))
		var old = _ref_nodes.get(key)
		var old_ok: bool = is_instance_valid(old) and old.is_inside_tree()
		if old_ok and now != old and (now == null or moved):
			fixed[key] = String(parent.get_path_to(old))
			now = old
		if now != null:
			_ref_nodes[key] = now
	if moved:
		_ref_parent = parent
		_ref_xf_set = false
	var src = _ref_nodes.get("source")
	if is_instance_valid(src) and src.is_inside_tree():
		var other: Line2D = ObjectBrush.line_of_source(src)
		if other == null:
			src.set_meta(ObjectBrush.LINE_META, line.get_instance_id())
		elif other != line and own == null and is_node_ready():
			# otra copia (símbolo, página duplicada, documento anterior) comparte
			# el texto: esta se queda con el suyo
			ObjectBrush.embed(other, line)
			_ref_nodes.erase("source")
			_ref_nodes.erase("path")
			return
		if not src.visible and not ObjectBrush.inner_layers(src).is_empty():
			# capas metidas en el texto oculto (documentos anteriores): al visible
			ObjectBrush.move_layers.call_deferred(src, line)
	var path = _ref_nodes.get("path")
	if is_instance_valid(path) and path.is_inside_tree():
		var rel: Transform2D = line.get_global_transform().affine_inverse() * path.get_global_transform()
		var saved = ObjectBrush.ref_rel(line)
		if path.get_parent() == parent:
			# (una COPIA conserva la suya: sin ella, moverla arrastraba la curva
			# de todas y deformaba las letras de las demás)
			# (al abrir un documento, su texto entra después que ella)
			if own == null and not String(ref.get("source", "")).ends_with("/" + ObjectBrush.OWN) and saved is Transform2D and (saved as Transform2D).is_equal_approx(rel):
				fixed["rel"] = null   # juntos otra vez, en su sitio
		elif saved == null:
			fixed["rel"] = [rel.x.x, rel.x.y, rel.y.x, rel.y.y, rel.origin.x, rel.origin.y]
	if fixed.is_empty():
		return
	ref = ref.duplicate()
	for k in fixed:
		if fixed[k] == null:
			ref.erase(k)
		else:
			ref[k] = fixed[k]
	line.set_meta("brush_ref", ref)

# ── seguir a la curva desde dentro de un grupo ───────────────────────────────
var _fp_path: Node2D = null
var _fp_xf := Transform2D.IDENTITY     # la curva, la última vez
var _fp_line := Transform2D.IDENTITY   # el texto, la última vez

## El texto está en una fusión, un grupo o una máscara y su curva fuera: lo que
## se mueva, gire o escale la CURVA lo hace también el texto. Antes, al crear una
## fusión 3D, guardaba su sitio fijo y dejaba de seguir al círculo (2026-12-23).
## Al revés no: el grupo se puede separar de la curva, y esa distancia se conserva.
func _follow_path() -> void:
	var path = _ref_nodes.get("path")
	var ref: Dictionary = line.get_meta("brush_ref", {})
	if not ref.has("rel") or not is_instance_valid(path) or not path.is_inside_tree() \
			or (line.has_node(ObjectBrush.OWN) and not ref.has("joined")):   # un clon tiene su propio sitio
		_fp_path = null
		return
	var p1: Transform2D = path.get_global_transform()
	var g1 := line.get_global_transform()
	if _fp_path != path or absf(_fp_xf.determinant()) < 1e-9 or absf(g1.determinant()) < 1e-9:
		_fp_path = path
		_fp_xf = p1
		_fp_line = g1
		return
	if p1.is_equal_approx(_fp_xf):
		_fp_line = g1
		return
	var d := p1 * _fp_xf.affine_inverse()
	_fp_xf = p1
	if g1.is_equal_approx(d * _fp_line):   # se movieron juntos (los dos elegidos, su página…)
		_fp_line = g1
		return
	var B = load("res://script_gdscript/shapes/blend.gd")
	var par := line.get_parent()
	if d.x.is_equal_approx(Vector2.RIGHT) and d.y.is_equal_approx(Vector2.DOWN):
		# solo se movió: la fusión entera va con ella, sin rehacer nada
		var who: Node2D = par if B.is_single_blend(par) else line
		who.global_position += d.origin
		if who == line and B.is_blend(par):
			B.rebuild(par)
	else:
		var r: Transform2D = g1.affine_inverse() * d * g1 * (ObjectBrush.ref_rel(line) as Transform2D)
		ref = ref.duplicate()
		ref["rel"] = [r.x.x, r.x.y, r.y.x, r.y.y, r.origin.x, r.origin.y]
		line.set_meta("brush_ref", ref)
	_fp_line = line.get_global_transform()

## Forma de una curva (tamaño, puntos, esquinas…), una vez por fotograma aunque la
## compartan 500 textos. Antes solo se miraban los trazados Bézier: al cambiar el
## TAMAÑO de un círculo su texto no se enteraba.
static var _shape_keys := {}
static var _shape_frame := -1

static func _shape_key(n: Node) -> int:
	var fr := Engine.get_process_frames()
	if fr != _shape_frame:
		_shape_frame = fr
		_shape_keys.clear()
	var id := n.get_instance_id()
	if not _shape_keys.has(id):
		var k := 0
		if "curve" in n and n.curve != null:
			k = hash((n.curve as Curve2D).get_baked_points())
		elif n is Line2D:
			k = hash((n as Line2D).points)
		elif n.has_method("get_effect_points"):
			k = hash(n.get_effect_points())
		_shape_keys[id] = k
	return _shape_keys[id]

func _carry_linked() -> void:
	var parent := line.get_parent()
	if parent == null:
		return
	var ref: Dictionary = line.get_meta("brush_ref", {})
	var others: Array = []
	for key in ["path", "source"]:
		var n := parent.get_node_or_null(NodePath(String(ref.get(key, "")))) as Node2D
		if n and n.get_parent() == parent and not (key == "path" and ref.has("rel")):
			others.append(n)
	if not _ref_xf_set:
		_ref_xf_set = true
		_ref_line_xf = line.transform
		for n in others:
			_ref_others[n] = n.transform
		return
	if not line.transform.is_equal_approx(_ref_line_xf):
		var delta := line.transform * _ref_line_xf.affine_inverse()
		for n in others:
			var before: Transform2D = _ref_others.get(n, n.transform)
			# si ya se movió igual (estaba seleccionado también), no repetir
			if not n.transform.is_equal_approx(delta * before):
				n.transform = delta * n.transform
		_ref_line_xf = line.transform
	for n in others:
		_ref_others[n] = n.transform

func _process(_delta: float) -> void:
	if not is_instance_valid(line) or not line.has_meta("brush_ref"):
		set_process(false)
		return
	# Con muchos textos en curva se repasan por turnos; al momento, los elegidos
	# y los que se mueven (500 clones releían su texto en cada fotograma).
	var fr := Engine.get_process_frames()
	if fr != _hot_frame:
		_hot_frame = fr
		_stride = clampi(_seen / 24, 1, 40)
		_seen = 0
		_hot.clear()
		var sm := get_node_or_null("/root/SelectionManager")
		if sm:
			for n in sm.get_selected():
				_hot[n] = true
	_seen += 1
	if _stride > 1 and _ref_xf_set and line.get_parent() == _ref_parent and line.transform.is_equal_approx(_ref_line_xf) \
			and (fr + _turn) % _stride != 0 and not _hot.has(line) and not _hot.has(_ref_parent) and not _hot.has(_ref_nodes.get("path")):
		return
	_sync_ref()
	_carry_linked()
	_follow_path()
	# Dos firmas: el CONTENIDO del texto (letras, formato, escala) y la
	# COLOCACIÓN (curva y su posición relativa al trazo). Mover todo junto no
	# rehace nada; mover solo la curva recoloca sin releer las letras. Antes,
	# cualquier movimiento releía y retriangulaba todas las letras (50 textos
	# en trazado movidos: ~100 ms por fotograma).
	var ks := _ref_watch_key(true)
	var kp := _ref_watch_key(false)
	if fresh_copy:
		fresh_copy = false
		_ref_key = ks
	if ks != _ref_key:
		_ref_key = ks
		_ref_path_key = kp
		if ObjectBrush.refresh_ref(line):
			queue_redraw()
			load("res://script_gdscript/shapes/blend.gd").sync_soon(line)   # su volumen 3D
	elif kp != _ref_path_key:
		_ref_path_key = kp
		if ObjectBrush.refresh_ref(line, false):
			queue_redraw()
			var B = load("res://script_gdscript/shapes/blend.gd")
			if B.is_blend(line.get_parent()):   # su volumen 3D, en el mismo fotograma
				B.rebuild(line.get_parent())

var _ref_path_key := 0
var fresh_copy := false   # copia recién hecha: sus letras ya están al día
static var _hot_frame := -1
static var _hot := {}
static var _seen := 0
static var _stride := 1
static var _turns := 0
var _turn := 0

## `source_part`: firma del texto de origen (contenido, formato y escala, no
## su posición); si no, la de la curva (puntos y transform RELATIVO al trazo).
func _ref_watch_key(source_part: bool = true) -> int:
	var ref: Dictionary = line.get_meta("brush_ref", {})
	var parent := line.get_parent()
	if parent == null:
		return 0
	var parts: Array = []
	for key in (["source"] if source_part else ["path"]):
		var n := parent.get_node_or_null(NodePath(String(ref.get(key, ""))))
		if n == null:
			parts.append(null)
			continue
		if n is CanvasItem:
			var gx: Transform2D = (n as CanvasItem).get_global_transform()
			if source_part:
				parts.append(Transform2D(gx.x, gx.y, Vector2.ZERO))   # escala / giro, no posición
			elif not ref.has("rel"):
				parts.append(line.get_global_transform().affine_inverse() * gx)
			else:
				parts.append(ref["rel"])
		else:
			parts.append(null)
		if source_part:   # cualquier ajuste del texto (formato, OpenType, degradado…)
			for mk in n.get_meta_list():
				if mk != ObjectBrush.LINE_META:
					parts.append(hash(n.get_meta(mk)))
		if not source_part or ("curve" in n and n.curve != null):
			parts.append(_shape_key(n))
		for c in n.get_children():
			if c is CanvasItem and not c.has_method("get_glyph_outlines"):
				parts.append((c as CanvasItem).get_transform())
		var vrt = n.get_node_or_null("VectorRichText")
		if vrt and vrt.has_method("get_text"):
			parts.append(vrt.get_text())
	return hash(parts)

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _mesh_ci.is_valid():
		RenderingServer.free_rid(_mesh_ci)
		_mesh_ci = RID()

func _mesh_item() -> RID:
	if not _mesh_ci.is_valid():
		_mesh_ci = RenderingServer.canvas_item_create()
		RenderingServer.canvas_item_set_parent(_mesh_ci, get_canvas_item())
		var mat_to_use := vector_material if vector_material != null else stroke_material
		if mat_to_use:
			RenderingServer.canvas_item_set_material(_mesh_ci, mat_to_use.get_rid())
	return _mesh_ci

func set_vector_material(sm: ShaderMaterial) -> void:
	vector_material = sm
	if sm != null:
		RenderingServer.canvas_item_set_material(_mesh_item(), sm.get_rid())
	else:
		_update_material()
	queue_redraw()

var _group: CanvasGroup = null

## Opacidad del trazo como grupo (ver stroke_material): la malla se pinta
## opaca dentro de un CanvasGroup interno y el grupo lleva la opacidad.
func _set_group(alpha: float) -> void:
	# El lápiz siempre en grupo (ver _shader_for: escribe sin mezclar).
	# Lápiz: grupo (escritura sin mezclar) SOLO si el trazo se pliega; cada
	# grupo es un pase aparte en la GPU (2000 lápices = más de la mitad del
	# fotograma con 10 000 elementos).
	var translucent := alpha < 0.999 or _pencil_folds
	if translucent and _group == null:
		_group = CanvasGroup.new()
		_group.name = "OpacityGroup"
		add_child(_group, false, Node.INTERNAL_MODE_FRONT)
	if _group:
		_group.visible = translucent
		_group.self_modulate.a = alpha
	var host := _group.get_canvas_item() if translucent else get_canvas_item()
	RenderingServer.canvas_item_set_parent(_mesh_item(), host)

func _hide_native() -> void:
	if is_instance_valid(line):
		# Como MÁSCARA, el Line2D tiene que pintarse: Godot recorta con lo que
		# dibuja el padre (con alfa 0 no se veía nada del contenido).
		line.self_modulate.a = 1.0 if is_mask() else 0.0

## ¿El trazo de pincel hace de máscara de recorte?
func is_mask() -> bool:
	return is_instance_valid(line) and line.clip_children != CanvasItem.CLIP_CHILDREN_DISABLED

# ── dibujo ───────────────────────────────────────────────────────────────────
func _draw() -> void:
	var ci := _mesh_item()
	RenderingServer.canvas_item_clear(ci)
	if not is_instance_valid(line):
		return
	var pts := line.points
	if pts.is_empty() or line.width <= 0.0:
		return
	var obj_mask := is_mask() and String(line.get_meta("brush_style", "")) == "object"
	if is_mask():
		_hide_native()
		if not obj_mask:
			return   # la máscara no se ve: solo recorta (su Line2D da la forma)
	elif line.self_modulate.a != 0.0:
		line.self_modulate.a = 0.0   # dejó de ser máscara
	# VGSE: geometría DERIVADA en caché (eje, malla, UV). Solo se recalcula
	# si cambia lo que la define; color, degradado u opacidad solo repintan.
	if line.has_meta(ObjectBrush.TINT):
		_draw_volume(ci)
		return
	ensure_geom()
	var ax: Array = _geom["ax"]
	pts = ax[0]
	var half: PackedFloat32Array = ax[1]
	var cum: PackedFloat32Array = ax[2]
	var n := pts.size()
	var total := maxf(cum[n - 1], 0.0001)
	var m: Dictionary = _geom["m"]
	var verts: PackedVector2Array = m["points"]
	var idx: PackedInt32Array = m["indices"]
	if idx.is_empty():
		return
	var cols: PackedColorArray
	var gio0: Object = StrokeGeom._native_geom()
	if _geom.has("pencil_a") and gio0 and not (line.gradient and not has_gradient_fill()):
		# Lápiz: opacidad por vértice ya calculada con la forma (caché); aquí
		# solo el color (nativo).
		cols = gio0.colors_from_alpha(_geom["pencil_a"], Color(1, 1, 1, line.default_color.a) if has_gradient_fill() else line.default_color)
	elif m.has("colors"):
		# Pincel de objeto: los colores de las figuras estampadas.
		cols = m["colors"]
	else:
		cols = _colors(verts, pts, cum, total, m, half, ax[3] if ax.size() > 3 else PackedFloat32Array())
	var gio: Object = StrokeGeom._native_geom()
	if m.has("a") and gio and gio.has_method("colors_from_alpha") and not (line.gradient and not has_gradient_fill()):
		# Aerógrafo por sellos, en nativo (108 000 vértices: ~15 ms en GDScript).
		cols = gio.colors_from_alpha(m["a"], cols[0])
	elif m.has("a"):
		# Aerógrafo por sellos: cada sello con su opacidad (flujo por presión).
		var sa: PackedFloat32Array = m["a"]
		var c0: Color = cols[0]
		cols = PackedColorArray()
		cols.resize(verts.size())
		for i in verts.size():
			var c := c0
			if line.gradient and not has_gradient_fill():
				c = line.gradient.sample(clampf(float(i) / maxf(1.0, verts.size() - 1.0), 0.0, 1.0))
			c.a *= sa[i]
			cols[i] = c
	# Variación de color a lo largo del trazo (VGSE fase 4): tono y luz que
	# cambian suave por la longitud recorrida (solo pintura: no rehace la forma).
	var jit := float(line.get_meta("brush_color_jitter", 0.0)) if line.has_meta("brush_color_jitter") else 0.0
	if jit > 0.001 and m.has("k"):
		cols = _jitter_colors(cols, m["k"], cum, jit, line.width, verts.size())
	# Opacidad del pincel → del grupo; la malla, opaca (sin solapes visibles).
	var alpha := line.default_color.a
	_set_group(alpha)
	if alpha < 0.999 and alpha > 0.0:
		for i in cols.size():
			cols[i].a = clampf(cols[i].a / alpha, 0.0, 1.0)
	# UX-16: la TEXTURA del estilo (grano del lápiz, bordes del marcador,
	# difuminado del aerógrafo, bisel caligráfico). Antes se ignoraba y todos
	# los estilos salían como una banda lisa.
	# El estilo (grano del lápiz, tinta del rotulador, aerógrafo) lo pinta el
	# sombreador sin imágenes; antes eran texturas repetidas en el Line2D.
	# Patrón aplicado a pincel (Line2D): funciona tanto en ranura Relleno como Trazo
	var _PatRef = load("res://script_gdscript/shapes/patterns.gd")
	# TEXTO EN TRAZADO o pincel de figuras como máscara: recortan sus letras /
	# figuras, no la banda del trazo → se pintan en el propio Line2D.
	var out_ci := get_canvas_item()
	if obj_mask:
		out_ci = line.get_canvas_item()
		RenderingServer.canvas_item_clear(out_ci)
		ci = out_ci
	paint_rev += 1
	if fx_hide and not obj_mask:
		return   # desenfoque: las letras las pinta su capa de efectos (text_fx.gd)
	if ObjectBrush.is_linked(line) and _draw_letters(ci, out_ci, obj_mask, idx, verts, cols, m.get("edge", PackedByteArray())):
		return
	var pat_slot := "stroke" if _PatRef.has_stroke(line) else ""
	if pat_slot == "" and _PatRef.has_fill(line):
		# Si el pincel encierra un área, _BrushFill pinta el relleno con patrón;
		# si es un trazo abierto sin área, pintamos la banda del trazo para que sea visible.
		var bf_node := line.get_node_or_null("_BrushFill")
		var has_area: bool = not ObjectBrush.is_linked(line) and bf_node != null and "_polys" in bf_node and not (bf_node.get("_polys") as Array).is_empty()
		if not has_area:
			pat_slot = "fill"
	if pat_slot != "":
		var pf: Dictionary = _PatRef.fill_of(line, pat_slot)
		var pid := String(pf.get("id", ""))
		var pdef: Dictionary = _PatRef.get_def(pid)
		if not pdef.is_empty():
			var ptex: Texture2D = _PatRef.texture(pid, _PatRef.view_scale(self) * maxf(float(pf.get("scale", 1.0)), 0.001))
			if ptex != null:
				texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
				texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
				var inv_p: Transform2D = _PatRef.tile_xform(pf).affine_inverse()
				var tsz: Vector2 = _PatRef.tile_size(pdef)
				var tp_p: PackedVector2Array = inv_p * verts
				var uvs_p := PackedVector2Array()
				uvs_p.resize(tp_p.size())
				for ii in tp_p.size():
					uvs_p[ii] = tp_p[ii] / tsz
				var pcol := PackedColorArray([Color(1, 1, 1, clampf(float(pf.get("opacity", 1.0)), 0.0, 1.0))])
				if obj_mask:
					line.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
				RenderingServer.canvas_item_add_triangle_array(out_ci, idx, verts, pcol, uvs_p, PackedInt32Array(), PackedFloat32Array(), ptex.get_rid())
				return
	if _share != null and jit <= 0.001 and alpha >= 0.999:
		_mesh = _share.mesh()
		RenderingServer.canvas_item_add_mesh(ci, _mesh.get_rid())
		return
	RenderingServer.canvas_item_add_triangle_array(ci, idx, verts, cols, _geom["uvs"])

# ── forma compartida (shared_letters.gd) ─────────────────────────────────────
const SharedLetters = preload("res://script_gdscript/shapes/shared_letters.gd")
var _share = null
var _mesh: ArrayMesh = null
var face: Line2D = null       # de un volumen 3D: el texto de delante

## Geometría al día; la de otro trazo idéntico si ya está calculada.
func ensure_geom() -> void:
	var key := _geom_key()
	if key != _geom_cache_key or _geom.is_empty():
		var shareable := String(line.get_meta("brush_style", "")) == "object"
		_share = SharedLetters.find(key, line) if shareable else null
		if _share:
			_geom = _share.geom
		else:
			_geom = _build_geom()
			if shareable:
				_share = SharedLetters.store(key, line, _geom)
		_geom_cache_key = key
		geom_builds += 1
		_bounds_changed_notify()
		var folds := style_id(line) == 1 and bool(_geom.get("folds", false))
		if folds != _pencil_folds:
			_pencil_folds = folds
			_update_material()
	# La malla corresponde al estado ACTUAL (recién hecha o con la misma
	# firma completa): renovar las referencias baratas que usa visual_mesh().
	_built_sig = _cheap_sig()
	_built_obj = line.get_meta("brush_obj") if line.has_meta("brush_obj") else null

## Volumen 3D: la forma del texto de delante, una vez por paso con su color.
func _draw_volume(ci: RID) -> void:
	# su Line2D no se ve: tampoco se envía a la GPU
	RenderingServer.canvas_item_clear(line.get_canvas_item())
	if not is_instance_valid(face) or face.get_parent() != line.get_parent():
		face = ObjectBrush.vol_face(line)
	var fr := of(face) if face else null
	if fr == null:
		return
	fr.ensure_geom()
	if fr._share == null or (fr._geom["m"]["indices"] as PackedInt32Array).is_empty():
		return
	_share = fr._share
	_geom = fr._geom
	if _geom_cache_key != fr._geom_cache_key:
		_geom_cache_key = fr._geom_cache_key
		geom_builds += 1
	_set_group(1.0)
	var v: Dictionary = line.get_meta(ObjectBrush.TINT)
	_vol_meshes = []
	for s in v["steps"]:
		var am: ArrayMesh = _share.mesh(v["base"], v["end"], s[1])
		_vol_meshes.append(am)
		RenderingServer.canvas_item_add_mesh(ci, am.get_rid(), s[0], Color(1, 1, 1, s[2] * line.default_color.a))
	paint_rev += 1

var _vol_meshes: Array = []

## Caja de todo el volumen (la de la cara, en cada paso).
func _vol_bounds() -> Rect2:
	var f := ObjectBrush.vol_face(line)
	var fr := of(f) if f else null
	if fr == null:
		return Rect2()
	if fr.line == null:
		fr.line = f
	fr.ensure_geom()
	var b: Rect2 = fr.visual_bounds()
	if not b.has_area():
		return b
	var steps: Array = line.get_meta(ObjectBrush.TINT)["steps"]
	var out := Rect2()
	for s in steps:
		var q: Rect2 = (s[0] as Transform2D) * b
		out = q if not out.has_area() else out.merge(q)
	return out

## TEXTO EN TRAZADO: contorno y relleno de las letras por separado cuando hace
## falta (máscara, patrón, degradado). false = un color normal: todo junto.
func _draw_letters(ci: RID, out_ci: RID, masked: bool, idx: PackedInt32Array, verts: PackedVector2Array, cols: PackedColorArray, edge: PackedByteArray) -> bool:
	var P = load("res://script_gdscript/shapes/patterns.gd")
	var parts := _parts()
	var fills: PackedInt32Array = parts[0]
	var edges: PackedInt32Array = parts[1]
	var by := ""
	if masked:
		# igual que un texto normal: recorta el relleno, el contorno o los dos
		# (con «relleno», el contorno lo pinta detrás mask_stroke.gd; con «trazos»,
		# las letras van encima del contenido: mask_fill.gd)
		by = load("res://script_gdscript/shapes/mask_mode.gd").mode_of(line)
		if by == "fill":
			edges = PackedInt32Array()
		elif by == "stroke" and not edges.is_empty() and not load("res://script_gdscript/shapes/mask_fill.gd").wants(line):
			fills = PackedInt32Array()
	var src = _ref_nodes.get("source")
	var ic := get_node_or_null("/root/InspectorCore")
	var grad: bool = is_instance_valid(src) and ic != null and src.has_meta(ic.TEXT_GRAD_META)
	if not masked and not grad and not P.has_fill(line) and not P.has_stroke(line):
		return false
	if P.has_fill(line) or P.has_stroke(line):
		texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		if masked:
			line.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	if not edges.is_empty() and not _paint_pattern(out_ci, "stroke", edges, verts):
		RenderingServer.canvas_item_add_triangle_array(out_ci, edges, verts, cols)
	if fills.is_empty():
		return true
	if _paint_pattern(out_ci, "fill", fills, verts):
		return true
	if not grad or not _draw_text_gradient(out_ci, fills, verts):
		RenderingServer.canvas_item_add_triangle_array(ci if edges.is_empty() and not P.has_stroke(line) else out_ci, fills, verts, cols, _geom["uvs"])
	if parts[1].is_empty():
		_paint_pattern(out_ci, "stroke", fills, verts)   # sin contorno: sobre su color
	return true

## Letras (contorno y relleno, con su patrón o degradado) en `to`: dentro del
## desenfoque se pinta exactamente lo mismo que fuera de él.
func paint_letters(to: CanvasItem) -> void:
	if _geom.is_empty():
		return
	paint_edges(to)
	paint_fills(to)

## Solo el relleno de las letras (máscara de «trazos»: encima del contenido).
func paint_fills(to: CanvasItem) -> void:
	if _geom.is_empty():
		return
	to.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	to.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var m: Dictionary = _geom["m"]
	var f: PackedInt32Array = _parts()[0]
	var ci := to.get_canvas_item()
	if f.is_empty() or _paint_pattern(ci, "fill", f, m["points"]) or _draw_text_gradient(ci, f, m["points"]):
		return
	RenderingServer.canvas_item_add_triangle_array(ci, f, m["points"], m["colors"])

## Se incrementa en cada repintado: la capa de efectos sabe que debe seguirlo.
var paint_rev := 0
var fx_hide := false:
	set(v):
		if v != fx_hide:
			fx_hide = v
			queue_redraw()

## Lo mismo, guardado con la forma (lo comparten todos los clones).
func _parts() -> Array:
	if not _geom.has("split"):
		_geom["split"] = _split(_geom["m"]["indices"], (_geom["m"] as Dictionary).get("edge", PackedByteArray()))
	return _geom["split"]

## Triángulos de las letras: [relleno, contorno].
static func _split(idx: PackedInt32Array, edge: PackedByteArray) -> Array:
	if edge.is_empty() or edge.find(1) < 0:
		return [idx, PackedInt32Array()]
	var fill := PackedInt32Array()
	var out := PackedInt32Array()
	for t in range(0, idx.size() - 2, 3):
		if edge[idx[t]] == 1:
			out.append_array([idx[t], idx[t + 1], idx[t + 2]])
		else:
			fill.append_array([idx[t], idx[t + 1], idx[t + 2]])
	return [fill, out]

func _paint_pattern(to: RID, slot: String, idx: PackedInt32Array, verts: PackedVector2Array) -> bool:
	var P = load("res://script_gdscript/shapes/patterns.gd")
	if not (P.has_stroke(line) if slot == "stroke" else P.has_fill(line)):
		return false
	var f: Dictionary = P.fill_of(line, slot)
	var def: Dictionary = P.get_def(String(f.get("id", "")))
	if def.is_empty():
		return false
	var tex: Texture2D = P.texture(String(f["id"]), P.view_scale(self) * maxf(float(f.get("scale", 1.0)), 0.001))
	if tex == null:
		return false
	var uv: PackedVector2Array = Transform2D.IDENTITY.scaled(Vector2.ONE / P.tile_size(def)) * P.tile_xform(f).affine_inverse() * verts
	RenderingServer.canvas_item_add_triangle_array(to, idx, verts, PackedColorArray([Color(1, 1, 1, clampf(float(f.get("opacity", 1.0)), 0.0, 1.0))]),
		uv, PackedInt32Array(), PackedFloat32Array(), tex.get_rid())
	return true

## Contorno de las letras en `to` (máscara «relleno»: va detrás, mask_stroke.gd).
func paint_edges(to: CanvasItem) -> void:
	if _geom.is_empty():
		return
	var m: Dictionary = _geom["m"]
	var e: PackedInt32Array = _parts()[1]
	if e.is_empty():
		return
	to.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	if not _paint_pattern(to.get_canvas_item(), "stroke", e, m["points"]):
		RenderingServer.canvas_item_add_triangle_array(to.get_canvas_item(), e, m["points"], m["colors"])

var _text_grad_tex: GradientTexture2D = null

## Degradado del texto original, repartido por la caja de las letras.
func _draw_text_gradient(out_ci: RID, idx: PackedInt32Array, verts: PackedVector2Array) -> bool:
	var src = _ref_nodes.get("source")
	var ic := get_node_or_null("/root/InspectorCore")
	if not is_instance_valid(src) or ic == null or not src.has_meta(ic.TEXT_GRAD_META):
		return false
	var fp = ic._read(src, "fill_paint")
	if not (fp is Dictionary) or not (fp.get("stops") is Array) or (fp["stops"] as Array).size() < 2:
		return false
	var g := Gradient.new()
	var offs := PackedFloat32Array()
	var gc := PackedColorArray()
	for st in fp["stops"]:
		offs.append(float(st[0]))
		gc.append(st[1])
	g.offsets = offs
	g.colors = gc
	if _text_grad_tex == null:
		_text_grad_tex = GradientTexture2D.new()
		_text_grad_tex.width = 256
		_text_grad_tex.height = 256
	_text_grad_tex.gradient = g
	var radial := String(fp.get("type", "linear")) != "linear"
	_text_grad_tex.fill = GradientTexture2D.FILL_RADIAL if radial else GradientTexture2D.FILL_LINEAR
	var dir := Vector2.from_angle(deg_to_rad(float(fp.get("angle", 0.0)))) * 0.5
	_text_grad_tex.fill_from = Vector2(0.5, 0.5) if radial else Vector2(0.5, 0.5) - dir
	_text_grad_tex.fill_to = Vector2(1.0, 0.5) if radial else Vector2(0.5, 0.5) + dir
	var b := Rect2(verts[0], Vector2.ZERO)
	for q in verts:
		b = b.expand(q)
	var uv := Transform2D(0.0, -b.position).scaled(Vector2.ONE / b.size.max(Vector2(0.001, 0.001))) * verts
	RenderingServer.canvas_item_add_triangle_array(out_ci, idx, verts, PackedColorArray([Color.WHITE]), uv, PackedInt32Array(), PackedFloat32Array(), _text_grad_tex.get_rid())
	return true

var _pencil_folds := false
var _notify_pending := false

## La forma de un trazo SELECCIONADO cambió (efectos de forma, deshacer…):
## el recuadro de selección se recalcula con la malla nueva (antes se quedaba
## con la caja calculada antes de rehacerla).
func _bounds_changed_notify() -> void:
	if _notify_pending or not is_instance_valid(line):
		return
	var sm := get_node_or_null("/root/SelectionManager")
	if sm == null or not sm.has_method("is_selected"):
		return
	# el trazo o un grupo que lo contiene
	var sel := false
	var n: Node = line
	while n is Node2D and not ("artboard_size" in n):
		if sm.is_selected(n):
			sel = true
			break
		n = n.get_parent()
	if not sel:
		return
	_notify_pending = true
	(func() -> void:
		_notify_pending = false
		# el trazo pudo salir del árbol entretanto (p. ej. «Relleno vectorial
		# al terminar» lo cambia por una figura): entonces no hay nada que avisar
		if not is_inside_tree():
			return
		var ge := get_node_or_null("/root/GlobalEvents")
		if ge:
			ge.object_style_changed.emit()).call_deferred()

## ¿El trazo se PLIEGA sobre sí mismo? (giro con radio menor que el medio
## grosor: el lado interior de la malla se solapa). Solo entonces el lápiz
## necesita su grupo (sin él, el solape se pinta dos veces: cuñas negras).
static func _has_folds(pts: PackedVector2Array, half: PackedFloat32Array) -> bool:
	for i in range(1, pts.size() - 1):
		var a := pts[i] - pts[i - 1]
		var b := pts[i + 1] - pts[i]
		var la := a.length()
		var lb := b.length()
		if la < 1e-6 or lb < 1e-6:
			continue
		var th := absf(a.angle_to(b))
		if th < 0.05:
			continue
		if half[i] * tan(minf(th, 3.0) * 0.5) > minf(la, lb):
			return true
	return false

## Colores con variación suave de tono y luz por la longitud recorrida.
static func _jitter_colors(cols: PackedColorArray, ks: PackedInt32Array, cum: PackedFloat32Array, amount: float, width: float, nverts: int) -> PackedColorArray:
	var out := PackedColorArray()
	out.resize(nverts)
	var single := cols.size() == 1
	var period := maxf(width * 6.0, 0.5)
	for i in nverts:
		var c: Color = cols[0] if single else cols[mini(i, cols.size() - 1)]
		var t := cum[ks[mini(i, ks.size() - 1)]] / period
		var n1 := sin(t * 1.7) * 0.6 + sin(t * 0.63 + 1.3) * 0.4
		var n2 := sin(t * 1.13 + 2.1) * 0.5 + sin(t * 0.41) * 0.5
		var h := fposmod(c.h + n1 * 0.08 * amount, 1.0)
		var v := clampf(c.v + n2 * 0.25 * amount * (1.0 if c.v < 0.5 else -1.0), 0.0, 1.0)
		var s2 := clampf(c.s + absf(n1) * 0.2 * amount, 0.0, 1.0) if c.s > 0.05 else c.s
		out[i] = Color.from_hsv(h, s2, v, c.a)
	return out

## Veces que se ha recalculado la geometría (pruebas y perfiles).
var geom_builds := 0
var _geom: Dictionary = {}
var _geom_cache_key := 0

## Lo que define la forma: puntos, grosor, curva de presión, remates,
## estilo y ángulo de plumilla. NO el color, el degradado ni la opacidad.
static var _oh: Array = []   # [datos, hash]: los clones comparten los datos
static func _obj_hash(d: Dictionary) -> int:
	for e in _oh:
		if is_same(e[0], d):
			return e[1]
	var h := hash(d)
	if _oh.size() >= 12:
		_oh.pop_back()
	_oh.push_front([d, h])
	return h

func _geom_key() -> int:
	var wk := 0
	var wc := line.width_curve
	if wc:
		var acc := PackedFloat32Array()
		for i in wc.point_count:
			var q := wc.get_point_position(i)
			acc.append_array([q.x, q.y, wc.get_point_left_tangent(i), wc.get_point_right_tangent(i)])
		wk = hash([wc.get_instance_id(), acc, wc.bake_resolution, wc.min_value, wc.max_value])
	return hash([line.points, line.width, wk, line.begin_cap_mode, line.end_cap_mode,
		String(line.get_meta("brush_style", "")), float(line.get_meta("nib_angle", NIB_ANGLE_DEG)),
		_obj_hash(line.get_meta("brush_obj", {})), line.has_meta("brush_texture"), hash(line.get_meta("brush_geo", {})),
		shape_fx_key(line), line.get_meta("stroke_bias", PackedVector2Array())])

## Malla que se dibuja ({points, indices}, en local del trazo) si ya está
## calculada para la forma ACTUAL; si no, vacío (no se fuerza: con miles de
## trazos fuera de pantalla saldría caro).
func visual_mesh() -> Dictionary:
	# Firma BARATA (no el hash de todos los puntos): se consulta en cada
	# movimiento del ratón para miles de trazos.
	if _geom.is_empty() or not is_instance_valid(line) or line.has_meta(ObjectBrush.TINT) or _cheap_sig() != _built_sig:
		return {}
	# los datos del pincel de figuras se sustituyen enteros al cambiar
	if line.has_meta("brush_obj") and not is_same(line.get_meta("brush_obj"), _built_obj):
		return {}
	return _geom.get("m", {})

var _built_sig: Array = []
var _built_obj = null

func _cheap_sig() -> Array:
	var pts := line.points
	var n := pts.size()
	if n == 0:
		return [0]
	@warning_ignore("integer_division")
	return [n, pts[0], pts[n / 2], pts[n - 1], line.width, line.get_meta("brush_style", ""), shape_fx_key(line),
		line.width_curve.get_instance_id() if line.width_curve else 0, hash(line.get_meta("stroke_bias", PackedVector2Array()))]

var _bounds_key := 0
var _bounds := Rect2()

## Caja LOCAL de lo que se ve (presión, remates, figuras, texto en trazado);
## Rect2() si la malla aún no está calculada.
func visual_bounds() -> Rect2:
	if not is_instance_valid(line):
		return Rect2()   # copia recién hecha, aún sin entrar en la escena
	if line.has_meta(ObjectBrush.TINT):
		return _vol_bounds()
	var m := visual_mesh()
	if m.is_empty():
		# Texto en trazado cambiando (negrita, distancia…): la caja anterior
		# hasta el próximo dibujo; antes saltaba a todo el trazado.
		if line.has_meta("brush_ref") and _bounds.has_area() and _built_sig.size() > 4 and _cheap_sig().slice(0, 4) == _built_sig.slice(0, 4):
			return _bounds
		return Rect2()
	if _bounds_key == _geom_cache_key and _bounds.has_area():
		return _bounds   # misma malla que la última vez
	var v: PackedVector2Array = m.get("points", PackedVector2Array())
	if v.is_empty():
		return Rect2()
	var mn := v[0]
	var mx := v[0]
	for q in v:
		mn = mn.min(q)
		mx = mx.max(q)
	_bounds = Rect2(mn, mx - mn)
	_bounds_key = _geom_cache_key
	return _bounds

func _build_geom() -> Dictionary:
	if not has_fx(line):
		return _build_geom_axis(centerline(line))
	var axes := fx_axes(line)
	# EFECTOS DE FORMA: un trazo por cada eje resultante, en UNA malla.
	var parts: Array = []
	for a in axes:
		var g := _build_geom_axis(centerline(line, a))
		if not (g["m"]["indices"] as PackedInt32Array).is_empty():
			parts.append(g)
	if parts.is_empty():
		return _build_geom_axis(centerline(line, PackedVector2Array()))
	return _merge_geoms(parts)

## Une las mallas de varios ejes (índices y referencias al eje desplazados).
static func _merge_geoms(parts: Array) -> Dictionary:
	if parts.size() == 1:
		return parts[0]
	# (los Packed*Array son VALORES: se acumulan en variables locales y se
	# guardan al final; append sobre m["x"] modificaría una copia)
	var ax_pts := PackedVector2Array()
	var ax_half := PackedFloat32Array()
	var ax_cum := PackedFloat32Array()
	var ax_flow := PackedFloat32Array()
	var pts := PackedVector2Array()
	var idx := PackedInt32Array()
	var floats := {}   # "v" / "a" / "beyond" → PackedFloat32Array
	var cols := PackedColorArray()
	var has_cols := false
	var kk := PackedInt32Array()
	var has_k := false
	var uvs := PackedVector2Array()
	var pencil_a := PackedFloat32Array()
	var edge := PackedByteArray()   # letra o contorno: sin esto, al repetir o reflejar un texto en curva el contorno se pintaba como relleno
	var folds := false
	var cum_off := 0.0
	for g in parts:
		var ax: Array = g["ax"]
		var gm: Dictionary = g["m"]
		var k_off := ax_pts.size()
		var v_off := pts.size()
		ax_pts.append_array(ax[0])
		ax_half.append_array(ax[1])
		var c: PackedFloat32Array = ax[2]
		for x in c:
			ax_cum.append(x + cum_off)
		if c.size() > 0:
			cum_off += c[c.size() - 1]
		if ax.size() > 3:
			ax_flow.append_array(ax[3])
		pts.append_array(gm["points"])
		for i in gm["indices"]:
			idx.append(i + v_off)
		for key in ["v", "a", "beyond"]:
			if gm.has(key):
				var acc: PackedFloat32Array = floats.get(key, PackedFloat32Array())
				acc.append_array(gm[key])
				floats[key] = acc
		if gm.has("edge"):
			edge.append_array(gm["edge"])
		if gm.has("colors"):
			has_cols = true
			cols.append_array(gm["colors"])
		if gm.has("k"):
			has_k = true
			for i in gm["k"]:
				kk.append(i + k_off)
		uvs.append_array(g["uvs"])
		if g.has("pencil_a"):
			pencil_a.append_array(g["pencil_a"])
		folds = folds or bool(g.get("folds", false))
	var m := {"points": pts, "indices": idx}
	for key in floats:
		m[key] = floats[key]
	if has_cols:
		m["colors"] = cols
	if has_k:
		m["k"] = kk
	if edge.size() == pts.size():
		m["edge"] = edge
	var out := {"ax": [ax_pts, ax_half, ax_cum, ax_flow], "m": m, "uvs": uvs, "folds": folds}
	if not pencil_a.is_empty():
		out["pencil_a"] = pencil_a
	return out

func _build_geom_axis(ax: Array) -> Dictionary:
	var pts: PackedVector2Array = ax[0]
	var half: PackedFloat32Array = ax[1]
	var cum: PackedFloat32Array = ax[2]
	var total := maxf(cum[pts.size() - 1], 0.0001) if pts.size() > 0 else 1.0
	if String(line.get_meta("brush_style", "")) == "object":
		# Pincel de objeto (VGSE fase 2): figuras estampadas a lo largo del eje.
		var bo: Dictionary = line.get_meta("brush_obj", {})
		var src: Array = ObjectBrush.pieces_of(bo.get("src", []))
		if src.is_empty():
			src = ObjectBrush.preset("star")
		var mo: Dictionary = ObjectBrush.build(pts, half, src, bo.get("params", {}))
		var ouv := PackedVector2Array()
		ouv.resize((mo["points"] as PackedVector2Array).size())
		ouv.fill(Vector2(0.0, 0.5))
		return {"ax": ax, "m": mo, "uvs": ouv}
	var air := String(line.get_meta("brush_style", "")) == "airbrush"
	var m := StrokeGeom.stamps(pts, half, ax[3]) if air \
		else StrokeGeom.strip_mesh(pts, half, _cap(line.begin_cap_mode), _cap(line.end_cap_mode), true)
	var verts: PackedVector2Array = m["points"]
	var uvs := PackedVector2Array()
	if not (m["indices"] as PackedInt32Array).is_empty():
		# Con textura «a lo largo» hace falta la u (longitud recorrida).
		uvs = _uvs(verts, pts, cum, total, half, m.get("v", PackedFloat32Array()), line.has_meta("brush_texture"))
		if line.has_meta("brush_texture") and m.has("k"):
			# Textura «a lo largo»: u = longitud recorrida en teselas de 2
			# grosores, por el punto del eje de CADA vértice (la malla no es
			# una tira de 2 vértices por punto: _uvs lo suponía).
			var kt: PackedInt32Array = m["k"]
			var tile := maxf(line.width * 2.0, 0.001)
			for i in mini(uvs.size(), kt.size()):
				uvs[i].x = cum[kt[i]] / tile
		if String(line.get_meta("brush_style", "")) == "pencil" and m.has("k"):
			# Lápiz: u = longitud recorrida (unidades del lienzo) para las vetas
			# de la mina a lo largo del trazo.
			var ks: PackedInt32Array = m["k"]
			for i in mini(uvs.size(), ks.size()):
				uvs[i].x = cum[ks[i]]
	var out := {"ax": ax, "m": m, "uvs": uvs, "folds": _has_folds(pts, half) if String(line.get_meta("brush_style", "")) == "pencil" else false}
	var gio: Object = StrokeGeom._native_geom()
	if String(line.get_meta("brush_style", "")) == "pencil" and m.has("k") and gio and gio.has_method("pencil_alpha"):
		out["pencil_a"] = gio.pencil_alpha(m["k"], m.get("beyond", PackedFloat32Array()), cum, half,
			ax[3] if ax.size() > 3 else PackedFloat32Array(), total)
	return out

## EFECTOS DE FORMA del trazo de pincel (meta "effects", activos).
static func shape_fx(l: Node) -> Array:
	if not is_instance_valid(l) or not l.has_meta("effects"):
		return []
	var raw = l.get_meta("effects")
	return PathFx.active(raw) if raw is Array else []

## ¿Efectos de forma propios o de un GRUPO que lo contiene?
static func has_fx(l: Node) -> bool:
	return not shape_fx(l).is_empty() or not PathFx.group_chain(l).is_empty()

static func shape_fx_key(l: Node) -> int:
	var fx := shape_fx(l)
	var chain := PathFx.group_chain(l)
	if fx.is_empty() and chain.is_empty():
		return 0
	return hash([fx.hash(), PathFx.chain_key(l, chain)])

## Efectos que trabajan POR VÉRTICE (cada vértice es una esquina): en un trazo
## a mano alzada (cientos de puntos juntos) se aplican sobre el eje
## SIMPLIFICADO, si no saldría ruido en lugar de dientes / curvas.
const _VERTEX_FX := ["Zig Zag", "Pucker Bloat", "Round Corners"]

## Ejes del trazo tras sus efectos de forma (propios y de sus grupos):
## [l.points] si no tiene. «Desplazar trazado» da contornos cerrados.
static func fx_axes(l: Line2D) -> Array:
	var fxs := shape_fx(l)
	var chain := PathFx.group_chain(l)
	if (fxs.is_empty() and chain.is_empty()) or l.points.size() < 2:
		return [l.points]
	var key := hash([fxs.hash(), l.points, l.width, PathFx.chain_key(l, chain)])
	if l.has_meta("_pfx_axes_key") and int(l.get_meta("_pfx_axes_key")) == key:
		return l.get_meta("_pfx_axes")
	var base := l.points
	var closes := false
	var all_fx: Array = fxs.duplicate()
	for e in chain:
		all_fx.append_array(e[1])
	for f in all_fx:
		var t := String(f.get("type", ""))
		if t in _VERTEX_FX:
			base = simplify(l.points, maxf(l.width * 0.75, 2.0))
		if t == "Offset Path" and int(f.get("side", 0)) == 0:
			closes = true
	var rings: Array = PathFx.apply([base], false, fxs) if not fxs.is_empty() else [base]
	if not chain.is_empty():
		rings = PathFx.apply_chain(l, rings, PathFx._own_offset(fxs), chain)
	var out: Array = []
	for r in rings:
		var q: PackedVector2Array = r
		if closes and q.size() >= 3 and not q[0].is_equal_approx(q[q.size() - 1]):
			q = q.duplicate()
			q.append(q[0])
		if q.size() >= 2:
			out.append(q)
	if out.is_empty():
		out = [l.points]
	l.set_meta("_pfx_axes_key", key)
	l.set_meta("_pfx_axes", out)
	return out

## Ramer–Douglas–Peucker: los puntos que definen la forma (tolerancia `eps`).
static func simplify(pts: PackedVector2Array, eps: float) -> PackedVector2Array:
	var n := pts.size()
	if n < 3:
		return pts
	var keep := PackedByteArray()
	keep.resize(n)
	keep[0] = 1
	keep[n - 1] = 1
	var stack: Array = [Vector2i(0, n - 1)]
	while not stack.is_empty():
		var se: Vector2i = stack.pop_back()
		var dmax := 0.0
		var imax := -1
		for i in range(se.x + 1, se.y):
			var d := Geometry2D.get_closest_point_to_segment(pts[i], pts[se.x], pts[se.y]).distance_to(pts[i])
			if d > dmax:
				dmax = d
				imax = i
		if imax >= 0 and dmax > eps:
			keep[imax] = 1
			stack.append(Vector2i(se.x, imax))
			stack.append(Vector2i(imax, se.y))
	var out := PackedVector2Array()
	for i in n:
		if keep[i]:
			out.append(pts[i])
	return out

## Eje del trazo tal como se pinta: [puntos, medio grosor, longitud acumulada].
## Lo usan el render y «Convertir trazo en contorno» (misma forma exacta).
static func centerline(l: Line2D, axis: PackedVector2Array = PackedVector2Array()) -> Array:
	var pts := StrokeGeom.clean(axis if axis.size() > 0 else l.points, clampf(l.width * 0.05, 0.0005, 2.0), false)
	# Un punto al menos cada grosor: en un tramo recto la limpieza deja solo
	# los extremos, y lo que va por vértice (presión del lápiz, desvanecido
	# de las puntas) se estiraba por todo el trazo (salía a medio tono).
	var geo: Dictionary = l.get_meta("brush_geo", {}) if l.has_meta("brush_geo") else {}
	var geo_period := maxf(l.width * float(geo.get("size", 1.5)), 0.05)
	pts = _densify(pts, maxf(minf(l.width, geo_period / 8.0) if not geo.is_empty() else l.width, 0.02))
	if not geo.is_empty():
		pts = _geo_fx(pts, l.width * float(geo.get("amount", 0.5)), geo_period, String(geo.get("type", "wave")), hash(l.points[0]) if l.points.size() > 0 else 0)
	var n := pts.size()
	var half := PackedFloat32Array()
	half.resize(n)
	var cum := PackedFloat32Array()
	cum.resize(n)
	for i in range(1, n):
		cum[i] = cum[i - 1] + pts[i].distance_to(pts[i - 1])
	var total := maxf(cum[n - 1], 0.0001) if n > 0 else 1.0
	var wc := l.width_curve
	var flow := PackedFloat32Array()
	var air := String(l.get_meta("brush_style", "")) == "airbrush"
	var pencil := String(l.get_meta("brush_style", "")) == "pencil"
	var nib := String(l.get_meta("brush_style", "")) == "calligraphy"
	var nib_dir := Vector2.from_angle(deg_to_rad(float(l.get_meta("nib_angle", NIB_ANGLE_DEG))))
	for i in n:
		var f := wc.sample_baked(cum[i] / total) if wc else 1.0
		if nib and n > 1:
			# Plumilla plana: el trazo es ancho de través y fino a lo largo
			# del ángulo de la plumilla (geometría pura: se exporta y se
			# puede convertir en contorno).
			# Dirección medida en un tramo de longitud (no entre puntos
			# vecinos: en la vista previa están muy juntos y el grosor
			# salía dentado).
			var win := maxf(l.width * 0.6, 2.0)
			var a := i
			while a > 0 and cum[i] - cum[a] < win:
				a -= 1
			var b := i
			while b < n - 1 and cum[b] - cum[i] < win:
				b += 1
			var t := (pts[b] - pts[a]).normalized()
			f *= NIB_MIN + (1.0 - NIB_MIN) * absf(t.cross(nib_dir))
		if air:
			# La presión en el aerógrafo es sobre todo flujo: poco cambio de
			# anchura (si no, con poca presión quedaba una línea dura y fina).
			flow.append(clampf(pow(f, 0.8), 0.0, 1.0))
			f = 0.6 + 0.4 * f
		elif pencil:
			# Lápiz (como Krita): la presión cambia el GROSOR (rozar = fino)
			# y la oscuridad (va al sombreador como «flujo»).
			flow.append(clampf(f, 0.0, 1.0))
			f = 0.3 + 0.7 * f
		half[i] = maxf(l.width * 0.5 * f, l.width * 0.01)
	# ancho asimétrico (herramienta de ancho con Alt)
	if l.has_meta("stroke_bias"):
		var SPb = load("res://script_gdscript/shapes/stroke_profile.gd")
		var bias: PackedVector2Array = SPb.normalize_bias(l.get_meta("stroke_bias"))
		if not SPb.is_symmetric(bias):
			pts = SPb.apply_bias(pts, half, bias, false)
	return [pts, half, cum, flow]

## EFECTO GEOMÉTRICO del eje (VGSE fase 5): ondulado, zigzag o rugoso; mueve
## los puntos por la normal (forma REAL: se respeta al convertir en contorno,
## en la sombra y al exportar). Extremos fijos (fundido en el primer y el
## último periodo).
static func _geo_fx(pts: PackedVector2Array, amp: float, period: float, kind: String, rnd_seed: int) -> PackedVector2Array:
	var n := pts.size()
	if n < 3 or amp <= 0.0:
		return pts
	var cum := PackedFloat32Array()
	cum.resize(n)
	for i in range(1, n):
		cum[i] = cum[i - 1] + pts[i].distance_to(pts[i - 1])
	var total := cum[n - 1]
	var out := pts.duplicate()
	for i in range(1, n - 1):
		var d := (pts[i + 1] - pts[i - 1]).normalized()
		var nrm := Vector2(-d.y, d.x)
		var t := cum[i] / period
		var f := 0.0
		match kind:
			"zigzag":
				f = 1.0 - 4.0 * absf(fposmod(t + 0.25, 1.0) - 0.5)
			"rough":
				var k := int(floor(t * 2.0))
				var a := float(hash([rnd_seed, k]) & 0xFFFF) / 32767.5 - 1.0
				var b := float(hash([rnd_seed, k + 1]) & 0xFFFF) / 32767.5 - 1.0
				var fr := t * 2.0 - k
				f = lerpf(a, b, fr * fr * (3.0 - 2.0 * fr))
			_:
				f = sin(t * TAU)
		var fade := clampf(minf(cum[i], total - cum[i]) / maxf(period, 0.001), 0.0, 1.0)
		out[i] = pts[i] + nrm * f * amp * fade
	return out

static func _densify(pts: PackedVector2Array, step: float) -> PackedVector2Array:
	if pts.size() < 2:
		return pts
	var out := PackedVector2Array([pts[0]])
	for i in range(1, pts.size()):
		var a := pts[i - 1]
		var b := pts[i]
		var k := int(a.distance_to(b) / step)
		for j in range(1, k + 1):
			var t := float(j) / float(k + 1)
			out.append(a.lerp(b, t))
		out.append(b)
	return out

## Estilo del trazo para el sombreador (meta «brush_style»: también en
## documentos guardados). 0 = pluma / caligráfico.
static func style_id(l: Line2D) -> int:
	if not is_instance_valid(l):
		return 0
	return int(STYLE_IDS.get(String(l.get_meta("brush_style", "")), 0))

## UV de la tira (StrokeGeom.strip_mesh: 2 vértices por punto, a cada lado):
## u a lo largo (en mosaico cada «grosor», o estirada en el aerógrafo) y v a
## lo ancho. Remates y uniones (añadidos al final): v según la distancia al
## eje (centro = 0,5; borde = 1), así un aerógrafo no deja manchas en las puntas.
## `across`: la v que da StrokeGeom (exacta y sin buscar el punto más
## cercano); `textured`: solo entonces hace falta la u.
func _uvs(verts: PackedVector2Array, pts: PackedVector2Array, cum: PackedFloat32Array, total: float,
		half: PackedFloat32Array, across: PackedFloat32Array = PackedFloat32Array(), textured: bool = true) -> PackedVector2Array:
	var uv := PackedVector2Array()
	uv.resize(verts.size())
	var stretch := String(line.get_meta("brush_style", "")) == "airbrush"
	var tile := maxf(line.width * 2.0, 1.0)
	var n := pts.size()
	var has_v := across.size() == verts.size()
	for i in verts.size():
		var k := -1
		if i < n * 2:
			@warning_ignore("integer_division")
			k = i / 2
		elif textured or not has_v:
			k = _nearest(pts, verts[i])
		var u := 0.0
		if textured and k >= 0:
			u = cum[k] / total if stretch else cum[k] / tile
		var v: float
		if has_v:
			v = across[i]
		elif i < n * 2:
			v = 0.0 if i % 2 == 0 else 1.0
		else:
			v = 0.5 + 0.5 * clampf(verts[i].distance_to(pts[k]) / maxf(half[k], 0.001), 0.0, 1.0)
		uv[i] = Vector2(u, v)
	return uv

static func _cap(mode: int) -> int:
	match mode:
		Line2D.LINE_CAP_ROUND:
			return 1
		Line2D.LINE_CAP_BOX:
			return 2
	return 0

## Color por vértice: degradado 2D, el degradado a lo largo del Line2D, o
## el color liso.
func _colors(verts: PackedVector2Array, pts: PackedVector2Array, cum: PackedFloat32Array, total: float,
		m: Dictionary = {}, half: PackedFloat32Array = PackedFloat32Array(), flow: PackedFloat32Array = PackedFloat32Array()) -> PackedColorArray:
	var base := line.default_color
	var ks: PackedInt32Array = m.get("k", PackedInt32Array())
	var has_k := ks.size() == verts.size()
	var air := String(line.get_meta("brush_style", "")) == "airbrush" and has_k
	var pencil := String(line.get_meta("brush_style", "")) == "pencil" and has_k
	var c_base := Color(1, 1, 1, base.a) if has_gradient_fill() else base
	if not air and not pencil and not line.gradient:
		# El color lo pone el shader (degradado 2D) o es liso.
		return PackedColorArray([c_base])
	var bey: PackedFloat32Array = m.get("beyond", PackedFloat32Array())
	var out2 := PackedColorArray()
	out2.resize(verts.size())
	for i in verts.size():
		var k: int
		if has_k:
			k = ks[i]
		else:
			@warning_ignore("integer_division")
			k = mini(i / 2, pts.size() - 1) if i < pts.size() * 2 else _nearest(pts, verts[i])
		var c := c_base
		if line.gradient and not has_gradient_fill():
			c = line.gradient.sample(cum[k] / total)
		if air:
			# Aerógrafo: la presión es FLUJO (más o menos pintura) y las puntas
			# se desvanecen a lo largo ~1,5 grosores, como un spray de verdad.
			var h := half[k]
			var d := minf(cum[k], total - cum[k]) - (bey[i] if i < bey.size() else 0.0)
			c.a *= smoothstep(-h, h * 1.5, d) * (flow[k] if k < flow.size() else 1.0)
		elif pencil:
			# El sombreador lee la presión en el alfa (rellena más o menos
			# grano); la opacidad del pincel la pone el grupo.
			var hp := half[k]
			var dp := minf(cum[k], total - cum[k]) - (bey[i] if i < bey.size() else 0.0)
			# Hacia la punta queda menos grafito (la mina apenas apoya): sin
			# el «botón» oscuro y de borde liso en cada extremo.
			c.a *= maxf(flow[k] if k < flow.size() else 1.0, 0.02) * lerpf(0.25, 1.0, smoothstep(-hp, hp * 1.2, dp))
		out2[i] = c
	return out2

static func _nearest(pts: PackedVector2Array, v: Vector2) -> int:
	var best := 0
	var bd := INF
	for i in pts.size():
		var d := pts[i].distance_squared_to(v)
		if d < bd:
			bd = d
			best = i
	return best

## Shader del degradado: activo si hay degradado. Mover los puntos / cambiar
## el tipo solo toca uniformes (sin recalcular ni redibujar la malla).
func _update_material() -> void:
	if not is_instance_valid(line):
		return
	var g := fill_gradient
	var sid := style_id(line)
	var grade := String(line.get_meta("pencil_grade", DEFAULT_GRADE)) if sid == 1 else ""
	var overwrite := sid == 1 and _pencil_folds
	var key := "%d:%s:%s" % [sid, grade, "f" if overwrite else ""]
	var tex: Dictionary = line.get_meta("brush_texture", {}) if line.has_meta("brush_texture") else {}
	if (g == null or g.get_point_count() < 2) and tex.is_empty():
		if not _shared_mats.has(key):
			var sm := ShaderMaterial.new()
			sm.shader = _shader_for(sid) if overwrite else STROKE_SHADER
			sm.set_shader_parameter("style", sid)
			_set_grade(sm, grade)
			_shared_mats[key] = sm
		_use_material(_shared_mats[key])
		return
	var mat := stroke_material
	if mat == null or _shared_mats.values().has(mat):
		mat = ShaderMaterial.new()
		mat.set_shader_parameter("use_grad", true)
		_use_material(mat)
	mat.shader = _shader_for(sid) if overwrite else STROKE_SHADER
	mat.set_shader_parameter("style", sid)
	_set_grade(mat, grade)
	if _grad_tex == null:
		_grad_tex = GradientTexture1D.new()
		_grad_tex.width = 256
	if _grad_tex.gradient != g:
		_grad_tex.gradient = g   # la textura sigue los cambios de las paradas
	# Textura dentro del trazo (VGSE fase 4)
	mat.set_shader_parameter("use_tex", not tex.is_empty())
	if not tex.is_empty():
		var tname := String(tex.get("name", "canvas"))
		mat.set_shader_parameter("stroke_tex", StrokeTextures.image_texture(String(tex.get("path", "")), String(tex.get("png", ""))) if tname == "image" else StrokeTextures.get_texture(tname))
		mat.set_shader_parameter("tex_mode", 1.0 if String(tex.get("mode", "along")) == "paper" else 0.0)
		mat.set_shader_parameter("tex_scale", float(tex.get("scale", 1.0)))
		mat.set_shader_parameter("tex_strength", float(tex.get("strength", 1.0)))
	if g == null or g.get_point_count() < 2:
		mat.set_shader_parameter("use_grad", false)
		return
	mat.set_shader_parameter("use_grad", true)
	mat.set_shader_parameter("grad_tex", _grad_tex)
	mat.set_shader_parameter("p0", _a())
	mat.set_shader_parameter("p1", _b())
	mat.set_shader_parameter("gtype", fill_gradient_type)

## Lápiz: escribe cada píxel SIN mezclar dentro de su grupo interno. En
## los giros más cerrados que el grosor la malla se pliega y, con mezcla,
## esos triángulos se pintaban dos veces (cuñas negras). El valor del lápiz
## solo depende de la posición en el papel y de la presión, así que un
## píxel pintado dos veces queda igual. El grupo compone luego el trazo.
static var _pencil_shader: Shader = null

static func _shader_for(sid: int) -> Shader:
	if sid != 1:
		return STROKE_SHADER
	if _pencil_shader == null:
		_pencil_shader = Shader.new()
		_pencil_shader.code = STROKE_SHADER.code.replace("shader_type canvas_item;",
			"shader_type canvas_item;\nrender_mode blend_disabled;\n#define OVERWRITE")
	return _pencil_shader

func _use_material(mat: ShaderMaterial) -> void:
	stroke_material = mat
	if vector_material != null:
		RenderingServer.canvas_item_set_material(_mesh_item(), vector_material.get_rid())
	else:
		RenderingServer.canvas_item_set_material(_mesh_item(), mat.get_rid())

func _set_ends(a: Variant, b: Variant) -> void:
	if a != null:
		line.set_meta("brush_grad_a", a)
	if b != null:
		line.set_meta("brush_grad_b", b)
	_update_material()

# ── API de degradado (igual que VectorShape, para la caja de selección) ───────
## Rectángulo local del trazo: el MISMO que usa la caja de selección
## (bounding_box._local_rect_cloned) para normalizar los puntos.
func annot_rect() -> Rect2:
	if not is_instance_valid(line) or line.points.is_empty():
		return Rect2(Vector2(-10, -10), Vector2(20, 20))
	var mn := line.points[0]
	var mx := mn
	for p in line.points:
		mn = Vector2(minf(mn.x, p.x), minf(mn.y, p.y))
		mx = Vector2(maxf(mx.x, p.x), maxf(mx.y, p.y))
	return Rect2(mn, mx - mn).grow(maxf(6.0, line.width * 0.5))

func _to_norm(p: Vector2) -> Vector2:
	var r := annot_rect()
	return Vector2((p.x - r.position.x) / maxf(r.size.x, 0.0001), (p.y - r.position.y) / maxf(r.size.y, 0.0001))

func _from_norm(n: Vector2) -> Vector2:
	var r := annot_rect()
	return r.position + Vector2(n.x * r.size.x, n.y * r.size.y)

func _a() -> Vector2:
	return line.get_meta("brush_grad_a", _from_norm(Vector2(0.1, 0.5)))

func _b() -> Vector2:
	return line.get_meta("brush_grad_b", _from_norm(Vector2(0.9, 0.5)))

var fill_gradient: Gradient:
	get:
		return line.get_meta("brush_grad") if is_instance_valid(line) and line.has_meta("brush_grad") else null
	set(v):
		if not is_instance_valid(line):
			return
		var had := has_gradient_fill()
		if v:
			line.set_meta("brush_grad", v)
		elif line.has_meta("brush_grad"):
			line.remove_meta("brush_grad")
		_update_material()
		if had != has_gradient_fill():
			queue_redraw()   # cambia el color de los vértices (liso ↔ degradado)

## 0 lineal, 1 radial.
var fill_gradient_type: int:
	get:
		return int(line.get_meta("brush_grad_type", 0)) if is_instance_valid(line) else 0
	set(v):
		if is_instance_valid(line):
			line.set_meta("brush_grad_type", 1 if v == 1 else 0)
			_update_material()

var fill_gradient_p0: Vector2:
	get:
		return _to_norm(_a())
	set(v):
		_set_ends(_from_norm(v), null)

var fill_gradient_p1: Vector2:
	get:
		return _to_norm(_b())
	set(v):
		_set_ends(null, _from_norm(v))

## Ángulo del eje; al cambiarlo gira alrededor del centro (como las figuras).
var fill_gradient_angle: float:
	get:
		return (_b() - _a()).angle()
	set(v):
		if _internal_point_update or not is_instance_valid(line):
			return
		var a := _a()
		var b := _b()
		var c := (a + b) * 0.5
		var half_span := a.distance_to(b) * 0.5
		var d := Vector2(cos(v), sin(v)) * half_span
		_set_ends(c - d, c + d)

var fill_color: Color:
	get:
		return line.default_color if is_instance_valid(line) else Color.WHITE
	set(v):
		if is_instance_valid(line):
			line.default_color = v

func has_gradient_fill() -> bool:
	var g := fill_gradient
	return g != null and g.get_point_count() >= 2

func get_gradient_p0_norm() -> Vector2:
	return fill_gradient_p0

func get_gradient_p1_norm() -> Vector2:
	return fill_gradient_p1

func set_gradient_points(p0_norm: Vector2, p1_norm: Vector2) -> void:
	_set_ends(_from_norm(p0_norm), _from_norm(p1_norm))

func set_gradient_endpoint_0(p0_norm: Vector2) -> void:
	_set_ends(_from_norm(p0_norm), null)

func set_gradient_endpoint_1(p1_norm: Vector2) -> void:
	_set_ends(null, _from_norm(p1_norm))

## Degradado inicial al pulsar G: del color del trazo a blanco (o casi negro
## si es claro), de izquierda a derecha — igual que las figuras.
func ensure_default_gradient() -> void:
	if has_gradient_fill():
		return
	var g := Gradient.new()
	var base := line.default_color
	base.a = 1.0
	g.set_color(0, base)
	g.set_color(1, Color.WHITE if base.get_luminance() < 0.6 else Color(0.1, 0.1, 0.1, 1.0))
	fill_gradient = g
	set_gradient_points(Vector2(0.1, 0.5), Vector2(0.9, 0.5))
