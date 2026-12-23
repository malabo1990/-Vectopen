# =============================================================================
# RUTA: res://script_gdscript/shapes/vector_light.gd
# LUZ 2D (informe de propuestas §2): objeto del documento que ilumina la
# página con las luces 2D de Godot.
#   · tipo: "point" (radial, desde un punto) o "directional" (como el sol);
#   · color, intensidad, radio (alcance), ángulo (dirección), caída (dureza
#     del borde: 0 suave … 1 dura), modo: sumar / mezclar / restar;
#   · sombras dinámicas: las figuras de la página proyectan sombra (se les
#     pone un oclusor interno con su contorno, que se rehace al cambiarlas).
# Se guarda en el .vtp (kind "light") y sale en PNG/JPEG/WEBP (la copia de
# exportación la vuelve a crear). SVG/PDF no tienen luces: no salen ahí.
# El símbolo (sol / flecha y su alcance) solo se dibuja en el lienzo.
# =============================================================================
extends Node2D

const GROUP := "_vectopen_lights"
const OCC_NAME := "_LightOccluder"
## Tipos de luz (registro: añadir aquí los futuros, con su etiqueta y si
## usan alcance / dirección / apertura). El panel y el inspector lo leen.
const TYPES := ["point", "spot", "directional", "ambient", "line", "gobo"]
const TYPE_INFO := {
	"point": {"label": "Puntual", "radius": true, "angle": false, "cone": false, "shadows": true},
	"spot": {"label": "Foco", "radius": true, "angle": true, "cone": true, "shadows": true},
	"directional": {"label": "Direccional (sol)", "radius": false, "angle": true, "cone": false, "shadows": true},
	"ambient": {"label": "Ambiente", "radius": false, "angle": false, "cone": false, "shadows": false},
	# luz de LÍNEA / ÁREA: tubo de luz a lo largo de un segmento (fluorescente,
	# ventana alargada); la sombra sale desde el punto del segmento más cercano
	"line": {"label": "Línea / área", "radius": true, "angle": true, "cone": false, "shadows": true, "length": true},
	# luz con TEXTURA (gobo): proyecta un patrón (ventana, persiana, hojas…)
	"gobo": {"label": "Con textura (gobo)", "radius": true, "angle": true, "cone": false, "shadows": true, "pattern": true},
}
## Patrones del gobo (id → etiqueta).
const PATTERNS := [["window", "Ventana"], ["blinds", "Persiana"], ["leaves", "Hojas"], ["dots", "Puntos"], ["image", "Imagen…"]]
const CAST_META := "casts_shadow"   # false en un objeto = no proyecta sombra
## Capa de iluminación del CONTENIDO del documento: las luces solo alumbran
## lo que la tiene (la página y sus objetos). La caja de selección, los
## tiradores y el resto del editor no → no se tiñen (antes el azul salía cian).
const DOC_LIGHT_BIT := 2
const MODES := {"add": Light2D.BLEND_MODE_ADD, "mix": Light2D.BLEND_MODE_MIX, "sub": Light2D.BLEND_MODE_SUB}

var lamp_type := "point":
	set(v):
		lamp_type = v if v in TYPES else "point"
		rebuild()
var lamp_color := Color(1.0, 0.92, 0.75):
	set(v):
		lamp_color = v
		rebuild()
var lamp_energy := 1.0:
	set(v):
		lamp_energy = clampf(v, 0.0, 16.0)
		rebuild()
var lamp_radius := 300.0:
	set(v):
		lamp_radius = clampf(v, 4.0, 20000.0)
		rebuild()
var lamp_angle := 45.0:      # grados (dirección de la luz direccional)
	set(v):
		lamp_angle = wrapf(v, -180.0, 180.0)
		rebuild()
var lamp_falloff := 0.0:     # 0 = borde muy suave · 1 = duro
	set(v):
		lamp_falloff = clampf(v, 0.0, 1.0)
		rebuild()
var lamp_mode := "add":
	set(v):
		lamp_mode = v if MODES.has(v) else "add"
		rebuild()
var lamp_shadows := true:
	set(v):
		lamp_shadows = v
		rebuild()
var lamp_cone := 45.0:       # apertura del foco (grados)
	set(v):
		lamp_cone = clampf(v, 5.0, 170.0)
		rebuild()
var lamp_shadow_color := Color(0, 0, 0, 0.85):
	set(v):
		lamp_shadow_color = v
		rebuild()
var lamp_shadow_soft := 0.3:  # 0 = sombra nítida · 1 = muy difuminada
	set(v):
		lamp_shadow_soft = clampf(v, 0.0, 1.0)
		rebuild()
var lamp_shadow_length := 150.0:   # px que se alarga la sombra
	set(v):
		lamp_shadow_length = clampf(v, 0.0, 20000.0)
		rebuild()
var lamp_height := 0.5:   # altura de la luz: 0 = rasante (sombras largas) · 1 = cenital (cortas)
	set(v):
		lamp_height = clampf(v, 0.0, 1.0)
		rebuild()
var lamp_shadow_fade := 0.7:   # 0 = sombra uniforme · 1 = se desvanece del todo hacia su final
	set(v):
		lamp_shadow_fade = clampf(v, 0.0, 1.0)
		rebuild()
var lamp_length := 300.0:   # longitud de la luz de línea (px)
	set(v):
		lamp_length = clampf(v, 1.0, 50000.0)
		rebuild()
var lamp_pattern := "window":   # patrón del gobo
	set(v):
		lamp_pattern = String(v)
		rebuild()
var lamp_gobo_path := "":   # imagen propia del gobo (patrón «image»)
	set(v):
		lamp_gobo_path = String(v)
		rebuild()
## Solo alumbra SU página (antes alumbraba también lo cercano de otras
## páginas y la direccional / ambiente, todas).
var lamp_page_only := true:
	set(v):
		lamp_page_only = bool(v)
		rebuild()
## Solo alumbra SU GRUPO (si la luz está dentro de un grupo): el brillo de
## una pantalla, un faro… sin teñir el resto de la página (0.2.6).
var lamp_group_only := false:
	set(v):
		lamp_group_only = bool(v)
		rebuild()
		var st := get_tree() if is_inside_tree() else null
		if st:
			on_history_step.call_deferred(st)

## SOLO OBJETOS ELEGIDOS (0.3): la luz alumbra y hace dar sombra únicamente a
## los objetos de `lamp_targets` (identificadores estables, meta "light_uid");
## el resto de la página ni se ilumina ni hace sombra con esta luz.
var lamp_targets: Array = []:
	set(v):
		lamp_targets = (v as Array).duplicate() if v is Array else []
		_targets_changed()
var lamp_targets_only := false:
	set(v):
		lamp_targets_only = bool(v)
		_targets_changed()

func _targets_changed() -> void:
	rebuild()
	var st := get_tree() if is_inside_tree() else null
	if st:
		on_history_step.call_deferred(st)

const UID_META := "light_uid"

## Identificador estable de un objeto (se crea la primera vez y se guarda).
static func uid_of(n: Node) -> String:
	if not n.has_meta(UID_META):
		n.set_meta(UID_META, "%x%x" % [Time.get_ticks_usec() & 0xffffff, randi() & 0xffffff])
	return String(n.get_meta(UID_META))

func uses_targets() -> bool:
	return lamp_targets_only and not lamp_targets.is_empty()

## ¿`n` (o un grupo que lo contiene) es uno de los objetos elegidos?
func is_target(n: Node) -> bool:
	var page := _page()
	var c := n
	while c and c != page:
		if c.has_meta(UID_META) and lamp_targets.has(String(c.get_meta(UID_META))):
			return true
		c = c.get_parent()
	return false

## Capa de luz propia de esta luz (comparte los 4 huecos de los grupos).
func target_bit() -> int:
	return group_bit(self)

var _light: Light2D = null
static var _tex_cache := {}

func _init() -> void:
	name = "Luz"
	set_meta("shape_type", "light")

## Ajustes de fábrica (botón «Restablecer» del panel).
const DEFAULTS := {"color": Color(1.0, 0.92, 0.75), "energy": 1.2, "radius": 300.0, "angle": 45.0,
	"cone": 45.0, "falloff": 0.0, "mode": "add", "shadows": true, "shadow_color": Color(0, 0, 0, 0.6),
	"shadow_soft": 0.3, "shadow_length": 150.0, "shadow_fade": 0.7, "height": 0.5, "page_only": true, "group_only": false, "length": 300.0, "pattern": "window", "gobo_path": "", "targets_only": false, "targets": []}

## Firma de lo que mueve las sombras (esta luz y la posición de las figuras):
## si cambia —arrastrar la luz o una figura, el panel, los tiradores— las
## sombras se rehacen en ese mismo fotograma (tiempo real).
var _light_sig := 0
var _hq_pending := false
var _shapes_sig := 0
var _sig_tick := 0

func _process(_d: float) -> void:
	if not _on_canvas():
		return
	var page := _page()
	if page == null:
		return
	if page_bit(page) != _page_bit_seen:
		mark_content(page)
		rebuild()
	var changed := false
	var ls := hash([global_transform, params(), visible])
	if ls != _light_sig:
		if _light_sig != 0:
			# se está moviendo / girando: calidad rápida hasta que pare
			_ShadowNode.fast_until = Time.get_ticks_msec() + 250
			_hq_pending = true
		_light_sig = ls
		changed = true
	elif _hq_pending and Time.get_ticks_msec() >= _ShadowNode.fast_until:
		# ya paró: redibujar todas las sombras en calidad completa
		_hq_pending = false
		for sh in page.find_children("_LightShadow", "", true, false):
			sh.queue_redraw()
	_sig_tick += 1
	# Las figuras las vigila UNA sola luz por página (antes cada luz recorría
	# todas las figuras: con 6 luces y 500 figuras, 3000 por fotograma)
	if (changed or _sig_tick % 2 == 0) and _is_leader(page):
		var parts: Array = []
		for sh in _shapes_under(page):
			parts.append((sh as Node2D).global_transform)
		var ss := hash(parts)
		if ss != _shapes_sig:
			_shapes_sig = ss
			changed = true
	if changed and _light_moving() and Engine.get_process_frames() - _last_refresh_frame < 2:
		# arrastrando la luz: sombras a 30 Hz (la vista sigue a 60 fps); el
		# cambio queda pendiente y se aplica en el fotograma siguiente
		_refresh_pending = true
		changed = false
	elif _refresh_pending and not changed:
		changed = true
	if changed:
		_refresh_pending = false
		_last_refresh_frame = Engine.get_process_frames()
		refresh_occluders()
		# relieves (bisel / 3D) que siguen a la luz de la escena
		for sh in _shapes_under(page):
			if sh.has_method("uses_scene_light") and sh.uses_scene_light():
				sh._update_light_dirs()

var _refresh_pending := false
var _last_refresh_frame := -10

## La luz se está moviendo / girando ahora mismo (calidad rápida activa).
func _light_moving() -> bool:
	return _hq_pending and Time.get_ticks_msec() < _ShadowNode.fast_until

func _ready() -> void:
	add_to_group(GROUP)
	light_mask = 0   # el símbolo y la caja de la luz no se iluminan a sí mismos
	rebuild()
	# al abrir un documento la luz puede cargarse antes que las figuras:
	# los oclusores se calculan otra vez cuando la página ya está completa
	(func() -> void:
		# (puede haberse quitado ya: borrarla justo al crearla, deshacer)
		var tree := get_tree()
		if tree == null:
			return
		await tree.process_frame
		if is_inside_tree():
			for ab in get_tree().get_nodes_in_group("artboards"):
				mark_content(ab)
			var pg := _page()
			if pg and not pg.is_in_group("artboards"):
				mark_content(pg)
			refresh_occluders()).call_deferred()

func params() -> Dictionary:
	return {"type": lamp_type, "color": lamp_color, "energy": lamp_energy, "radius": lamp_radius,
		"angle": lamp_angle, "falloff": lamp_falloff, "mode": lamp_mode, "shadows": lamp_shadows,
		"cone": lamp_cone, "shadow_color": lamp_shadow_color, "shadow_soft": lamp_shadow_soft,
		"shadow_length": lamp_shadow_length, "shadow_fade": lamp_shadow_fade,
		"height": lamp_height, "page_only": lamp_page_only, "group_only": lamp_group_only, "length": lamp_length, "pattern": lamp_pattern, "gobo_path": lamp_gobo_path,
		"targets_only": lamp_targets_only, "targets": lamp_targets.duplicate()}

func set_params(p: Dictionary) -> void:
	for k in p:
		if ("lamp_" + String(k)) in self:
			set("lamp_" + String(k), p[k])

## Cono del foco: radial recortado a `cone` grados hacia +X (la luz se gira).
static func _cone_tex(falloff: float, cone: float) -> Texture2D:
	# variantes cada 2° y 128 px: generar 256² píxeles en GDScript al cambiar
	# la apertura costaba decenas de ms por fotograma
	var key := "cone_%.2f_%d" % [snappedf(falloff, 0.1), int(cone / 2.0) * 2]
	if _tex_cache.has(key):
		return _tex_cache[key]
	cone = float(int(cone / 2.0) * 2)
	var n := 128
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var half := deg_to_rad(cone) * 0.5
	var soft_a := maxf(half * 0.25, 0.02)
	var inner := clampf(falloff * 0.9, 0.0, 0.9)
	for y in n:
		for x in n:
			var v := Vector2(x + 0.5 - n / 2.0, y + 0.5 - n / 2.0) / (n / 2.0)
			var r := v.length()
			if r >= 1.0:
				continue
			var ang := absf(v.angle())
			var a_edge := clampf((half - ang) / soft_a, 0.0, 1.0)
			var r_fall := 1.0 if r <= inner else clampf(1.0 - (r - inner) / maxf(1.0 - inner, 0.001), 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a_edge * r_fall * r_fall))
	var t := ImageTexture.create_from_image(img)
	_tex_cache[key] = t
	return t

## Tubo de luz: segmento horizontal de semilongitud `ratio` (en unidades del
## alcance) con caída suave alrededor. Ancho = 128·(1+ratio) px, alto 128.
static func _line_tex(falloff: float, ratio: float) -> Texture2D:
	ratio = clampf(snappedf(ratio, 0.25), 0.0, 12.0)
	var key := "line_%.2f_%.2f" % [snappedf(falloff, 0.1), ratio]
	if _tex_cache.has(key):
		return _tex_cache[key]
	var h := 64
	var w := int(64 * (1.0 + ratio))
	var img := Image.create(w * 2, h * 2, false, Image.FORMAT_RGBA8)
	var inner := clampf(falloff * 0.9, 0.0, 0.9)
	var hl := float(w - h)   # semilongitud del segmento en px de la textura
	for y in h * 2:
		for x in w * 2:
			var px := Vector2(x + 0.5 - w, y + 0.5 - h)
			var q := Vector2(clampf(px.x, -hl, hl), 0.0)
			var r := px.distance_to(q) / h
			if r >= 1.0:
				continue
			var fall := 1.0 if r <= inner else clampf(1.0 - (r - inner) / maxf(1.0 - inner, 0.001), 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, fall * fall))
	var t := ImageTexture.create_from_image(img)
	_tex_cache[key] = t
	return t

## Gobo: el patrón multiplicado por la caída radial (256 px).
static func _gobo_tex(falloff: float, pattern: String, path: String = "") -> Texture2D:
	# imagen propia: su BRILLO hace de máscara (blanco = pasa la luz)
	var mask: Image = null
	if pattern == "image":
		var CS = load("res://scripts/canvas/canvas_serializer.gd")
		var allowed: bool = path != "" and (not bool(CS.safe_mode) or path.begins_with("res://"))   # visor seguro: sin rutas externas
		if allowed and FileAccess.file_exists(path):
			mask = Image.new()
			if mask.load(path) != OK:
				mask = null
		if mask == null:
			pattern = "window"
		else:
			pattern = "image:%s:%d" % [path, FileAccess.get_modified_time(path)]
	var key := "gobo_%s_%.1f" % [pattern, snappedf(falloff, 0.1)]
	if _tex_cache.has(key):
		return _tex_cache[key]
	var n := 256
	if mask:
		if mask.is_compressed():
			mask.decompress()
		mask.convert(Image.FORMAT_RGBA8)
		mask.resize(n, n, Image.INTERPOLATE_BILINEAR)
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var inner := clampf(falloff * 0.9, 0.0, 0.9)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var blobs: Array = []
	for i in 26:
		blobs.append([Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1)), rng.randf_range(0.08, 0.22)])
	for y in n:
		for x in n:
			var v := Vector2(x + 0.5 - n / 2.0, y + 0.5 - n / 2.0) / (n / 2.0)
			var r := v.length()
			if r >= 1.0:
				continue
			var fall := 1.0 if r <= inner else clampf(1.0 - (r - inner) / maxf(1.0 - inner, 0.001), 0.0, 1.0)
			var m := 1.0
			if mask:
				var mc := mask.get_pixel(x, y)
				m = mc.get_luminance() * mc.a
			match pattern:
				"window":   # cuatro cristales con marco en cruz
					var fx := absf(v.x)
					var fy := absf(v.y)
					m = 0.0 if (fx < 0.06 or fy < 0.06 or fx > 0.82 or fy > 0.82) else 1.0
				"blinds":   # persiana: franjas horizontales
					m = 1.0 if fposmod(v.y * 6.0, 1.0) < 0.62 else 0.0
				"leaves":   # manchas de luz entre hojas
					m = 0.25
					for b in blobs:
						if v.distance_to(b[0]) < float(b[1]):
							m = 1.0
							break
				"dots":
					var cell := Vector2(fposmod(v.x * 5.0, 1.0), fposmod(v.y * 5.0, 1.0)) - Vector2(0.5, 0.5)
					m = 1.0 if cell.length() < 0.3 else 0.0
			img.set_pixel(x, y, Color(1, 1, 1, fall * fall * m))
	var t := ImageTexture.create_from_image(img)
	_tex_cache[key] = t
	return t

static func _flat_tex() -> Texture2D:
	if _tex_cache.has("flat"):
		return _tex_cache["flat"]
	var img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	var t := ImageTexture.create_from_image(img)
	_tex_cache["flat"] = t
	return t

static func _radial(falloff: float) -> Texture2D:
	var key := snappedf(falloff, 0.05)
	if _tex_cache.has(key):
		return _tex_cache[key]
	var g := Gradient.new()
	# caída suave hasta el final del alcance (no un corte): curva tipo
	# cuadrática, la luz se apaga poco a poco hacia el borde
	var inner := clampf(key * 0.9, 0.0, 0.9)
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	g.set_offset(0, inner)
	for f in [0.25, 0.5, 0.75]:
		var a := pow(1.0 - f, 2.0)
		g.add_point(inner + (1.0 - inner) * f, Color(1, 1, 1, a))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 256
	t.height = 256
	_tex_cache[key] = t
	return t

## Rehace la luz de Godot con los parámetros (y los oclusores si hay sombras).
func rebuild() -> void:
	if not is_inside_tree():
		return
	# TODAS las luces son PointLight2D: DirectionalLight2D ignora la máscara de
	# capas en Godot 4.7 y teñía la caja de selección y los tiradores (azul →
	# cian). La direccional / ambiente = textura plana enorme (igual en toda la
	# página); su dirección solo cuenta para las sombras (las calculamos aquí).
	if _light and not (_light is PointLight2D):
		_light.queue_free()
		_light = null
	if _light == null:
		_light = PointLight2D.new()
		_light.name = "_Light"
		_light.set_meta(&"_vectopen_internal", true)
		add_child(_light, false, Node.INTERNAL_MODE_FRONT)
	_light.color = lamp_color
	_light.energy = lamp_energy
	_light.blend_mode = MODES[lamp_mode]
	# La sombra la dibujamos nosotros (light_shadow_node.gd: sombra EXTERIOR
	# detrás de cada figura); la de Godot dejaba la figura oscura por dentro.
	_light.shadow_enabled = false
	var pg := _page()
	_page_bit_seen = page_bit(pg) if pg else 0
	_light.range_item_cull_mask = _page_bit_seen if (lamp_page_only and _page_bit_seen != 0) else DOC_LIGHT_BIT
	var grp := light_group()
	if lamp_group_only and grp:
		_light.range_item_cull_mask = group_bit(grp)
	if uses_targets():
		_light.range_item_cull_mask = target_bit()
	var pl := _light as PointLight2D
	match lamp_type:
		"spot":
			pl.texture = _cone_tex(lamp_falloff, lamp_cone)
			pl.rotation = deg_to_rad(lamp_angle) - global_rotation
			pl.texture_scale = lamp_radius / 64.0   # textura de 128 px
		"line":
			var ratio := lamp_length * 0.5 / maxf(lamp_radius, 1.0)
			pl.texture = _line_tex(lamp_falloff, ratio)
			pl.rotation = deg_to_rad(lamp_angle) - global_rotation
			pl.texture_scale = lamp_radius / 64.0
		"gobo":
			pl.texture = _gobo_tex(lamp_falloff, lamp_pattern, lamp_gobo_path)
			pl.rotation = deg_to_rad(lamp_angle) - global_rotation
			pl.texture_scale = lamp_radius / 128.0
		"directional", "ambient":
			pl.texture = _flat_tex()
			pl.rotation = 0.0
			pl.texture_scale = 40000.0 / 4.0   # cubre de sobra cualquier página
		_:
			pl.texture = _radial(lamp_falloff)
			pl.rotation = 0.0
			pl.texture_scale = lamp_radius / 128.0
	# las sombras las rehace _process UNA vez por fotograma (antes cada
	# propiedad las rehacía al momento y otra vez en _process)
	if not is_inside_tree():
		refresh_occluders()
	queue_redraw()

# ── sombras: oclusores internos en las figuras de la misma página ───────────
func _page() -> Node:
	var p := get_parent()
	while p and not ("artboard_size" in p) and p.get_parent() and not (p.get_parent() is SubViewport):
		if p.name == "VectorDrawingLayer":
			p = p.get_parent()
			break
		p = p.get_parent()
	return p

static func _shapes_under(root: Node) -> Array:
	var out: Array = []
	for c in root.get_children():
		if c is Node2D and not String(c.name).begins_with("_") and not c.has_meta(&"_vectopen_internal"):
			if c.get_script() and String(c.get_script().resource_path).ends_with("vector_light.gd"):
				continue
			if joint_group(c):
				# GRUPO con sombra conjunta: una sola sombra con su silueta
				# (antes cada pieza daba la suya y se sombreaban entre ellas)
				out.append(c)
				for sh in c.find_children("_LightShadow", "", true, false):
					if sh.get_parent() != c:
						sh.queue_free()
				continue
			if casts(c):
				out.append(c)
			if not _is_text(c):
				out.append_array(_shapes_under(c))
	return out

static func is_group(n: Node) -> bool:
	return String(n.get_meta("shape_type", "")) == "group"

## ¿El grupo da UNA sombra conjunta? (por defecto sí; «separate» = cada pieza
## la suya). Un grupo con una luz «solo su grupo» dentro: piezas separadas.
static func joint_group(n: Node) -> bool:
	if not is_group(n) or String(n.get_meta("group_shadow", "joint")) == "separate":
		return false
	for l in n.find_children("*", "Node2D", true, false):
		if l.is_in_group(GROUP) and bool(l.get("lamp_group_only")):
			return false
	return true

## Silueta del grupo (unión de las sombras de sus piezas) en su espacio.
static func _group_polys(g: Node2D) -> Array:
	var inv := g.global_transform.affine_inverse()
	var parts: Array = []
	var sigs: Array = []
	for d in _casters_in(g):
		var xf: Transform2D = inv * (d as Node2D).global_transform
		sigs.append([d.get_instance_id(), xf, int(_poly_cache.get(d.get_instance_id(), [0])[0])])
		for p in shadow_polys(d):
			parts.append(xf * (p as PackedVector2Array))
	var sig := hash(sigs)
	var c = _poly_cache.get(g.get_instance_id())
	if c and int(c[0]) == sig:
		return c[1]
	var merged: Array = []
	for p in parts:
		if merged.is_empty():
			merged = [p]
			continue
		var next: Array = []
		var acc: PackedVector2Array = p
		var rest: Array = []
		for m in merged:
			var u: Array = Geometry2D.merge_polygons(acc, m)
			var outers := u.filter(func(q) -> bool: return not Geometry2D.is_polygon_clockwise(q))
			if outers.size() == 1:
				acc = outers[0]   # se tocaban: una sola silueta
			else:
				rest.append(m)
		next.append(acc)
		next.append_array(rest)
		merged = next
	_poly_cache[g.get_instance_id()] = [sig, merged]
	return merged

static func _casters_in(root: Node) -> Array:
	var out: Array = []
	for c in root.get_children():
		if c is Node2D and not String(c.name).begins_with("_") and not c.has_meta(&"_vectopen_internal") and (c as CanvasItem).visible:
			if c.get_script() and String(c.get_script().resource_path).ends_with("vector_light.gd"):
				continue
			if casts(c) and c.get_meta(CAST_META, true) != false:
				out.append(c)
			if not _is_text(c):
				out.append_array(_casters_in(c))
	return out

## Grupo en el que está la luz (el más cercano), o null.
func light_group() -> Node2D:
	var p := get_parent()
	while p and not ("artboard_size" in p) and p.name != "VectorDrawingLayer":
		if is_group(p):
			return p as Node2D
		p = p.get_parent()
	return null

## Bit de luz de un grupo (4 bits reservados, 16..19).
const GROUP_BIT_FIRST := 16
const GROUP_SLOTS := 4
const GROUP_META := "_light_group_bit"
static var _next_group_slot := 0

static func group_bit(g: Node) -> int:
	if g.has_meta(GROUP_META):
		return int(g.get_meta(GROUP_META))
	var b := 1 << (GROUP_BIT_FIRST + (_next_group_slot % GROUP_SLOTS))
	_next_group_slot += 1
	g.set_meta(GROUP_META, b)
	return b

static func _is_text(n: Node) -> bool:
	return String(n.get_meta("shape_type", "")).begins_with("text")

## ¿Este objeto puede dar sombra? Figuras, trazados Bézier, trazos de pincel
## y textos / párrafos.
static func casts(n: Node) -> bool:
	return n.has_method("get_effect_points") or n is Line2D or (_is_text(n) and n.get_node_or_null("DisplayLabel") != null)

static var _poly_cache := {}   # instance_id → [firma, polígonos]

## Contorno(s) que hacen sombra, en coordenadas locales de `n`:
##   · figura: su contorno;
##   · Bézier cerrado con relleno: su contorno (con el borde); abierto o sin
##     relleno: la BANDA del trazo;
##   · trazo de pincel: la banda del trazo;
##   · texto / párrafo: las letras.
static func shadow_polys(n: Node2D) -> Array:
	if is_group(n):
		return _group_polys(n)
	var sig := 0
	if n is Line2D:
		sig = hash([(n as Line2D).points, (n as Line2D).width, n.get_meta("brush_obj", {}) if n.has_meta("brush_ref") else 0])
	elif n is VectorPath:
		var vp := n as VectorPath
		sig = hash([vp.curve.get_baked_points() if vp.curve else PackedVector2Array(), vp.closed, vp.stroke_width, vp.fill_color.a])
	elif _is_text(n):
		var lb: Node = n.get_node_or_null("DisplayLabel")
		if lb and lb.has_method("_get_triangle_polys"):
			lb._get_triangle_polys()   # rehornea si se invalidaron (barato si no)
		sig = hash([lb.get("text"), lb.get("base_font_size"), (lb as Control).size, (lb as Control).position, n.get_meta("runs", []), lb.get("glyph_version")]) if lb else 0
	else:
		sig = _geom_sig(n)
	var c = _poly_cache.get(n.get_instance_id())
	if c and int(c[0]) == sig:
		return c[1]
	var out: Array = []
	if n is Line2D and n.has_meta("brush_ref"):   # texto en trazado: sus letras
		out = load("res://script_gdscript/shapes/object_brush.gd").letter_polys(n)
	elif n is Line2D:
		out = _band((n as Line2D).points, (n as Line2D).width * 0.5)
	elif n is VectorPath:
		var vp := n as VectorPath
		if vp.closed and vp.fill_color.a > 0.01:
			var pts := VectorPath.closed_points(vp.curve)
			if vp.stroke_width > 0.0:
				for g in Geometry2D.offset_polygon(pts, vp.stroke_width * 0.5, Geometry2D.JOIN_ROUND):
					if not Geometry2D.is_polygon_clockwise(g):
						out.append(g)
			if out.is_empty() and pts.size() >= 3:
				out = [pts]
		elif vp.curve:
			out = _band(vp.curve.get_baked_points(), maxf(vp.stroke_width, 1.0) * 0.5)
	elif _is_text(n):
		var lb = n.get_node_or_null("DisplayLabel")
		if lb and lb.has_method("shadow_polygons"):
			var xf: Transform2D = (lb as Control).get_transform()
			for p in lb.shadow_polygons():
				out.append(xf * (p as PackedVector2Array))
	else:
		var pts2: PackedVector2Array = n.get_effect_points()
		if pts2.size() >= 3:
			out = [pts2]
	if _poly_cache.size() > 4000:
		_poly_cache.clear()
		_bb_cache.clear()
	_poly_cache[n.get_instance_id()] = [sig, out]
	return out

## Firma BARATA de la forma de una figura (sin generar su contorno, que en
## un rectángulo redondeado o una estrella cuesta): sus propiedades de forma.
const _GEOM_PROPS := ["size", "corner_radius", "corner_styles", "sides", "points_count", "inner_radius_ratio",
	"poly_angle", "poly_aspect", "shape_mode", "start_angle_deg", "end_angle_deg", "vertices", "base_vertices",
	"inner_corner_radius", "star_angle", "is_regular", "radius", "radius_x", "radius_y"]
static func _geom_sig(n: Node) -> int:
	var parts: Array = []
	var any := false
	for k in _GEOM_PROPS:
		if k in n:
			parts.append(n.get(k))
			any = true
	if n.has_method("get_corner_radii"):
		parts.append(n.get_corner_radii())
	if n.has_meta("drop_curvature"):
		parts.append(n.get_meta("drop_curvature"))
	return hash(parts) if any else hash(n.get_effect_points())

## Banda de un trazo abierto de medio grosor `h` (uniones y puntas redondas).
static func _band(pts: PackedVector2Array, h: float) -> Array:
	var out: Array = []
	if pts.size() < 2 or h <= 0.0:
		return out
	for g in Geometry2D.offset_polyline(pts, h, Geometry2D.JOIN_ROUND, Geometry2D.END_ROUND):
		if not Geometry2D.is_polygon_clockwise(g) and g.size() >= 3:
			out.append(g)
	return out

## Sombras EXTERIORES de las figuras de la página (todas las luces con
## sombra): un nodo interno «_LightShadow» detrás de cada figura.
const _ShadowNode = preload("res://script_gdscript/shapes/light_shadow_node.gd")
## Rect de la silueta por figura: [polígonos (misma instancia), Rect2].
static var _bb_cache := {}

func refresh_occluders() -> void:
	if not is_inside_tree():
		return   # llamada en diferido sobre una luz ya quitada
	var page := _page()
	if page == null:
		return
	var lights: Array = []
	for l in page.find_children("*", "Node2D", true, false):
		if l.is_in_group(GROUP) and bool(l.get("lamp_shadows")) and bool(TYPE_INFO.get(String(l.get("lamp_type")), {}).get("shadows", false)) and (l as Node2D).visible:
			lights.append(l)
	var fill := ambient_fill(page)
	var shadowed := 0
	for s in _shapes_under(page):
		var old_occ: Node = s.get_node_or_null(OCC_NAME)
		if old_occ:
			old_occ.queue_free()   # documentos de antes: oclusores de Godot fuera
		var sh: Node2D = s.get_node_or_null("_LightShadow")
		if lights.is_empty() or s.get_meta(CAST_META, true) == false:
			if sh:
				sh.queue_free()
			continue
		var polys: Array = shadow_polys(s)
		if polys.is_empty():
			if sh:
				sh.queue_free()
			continue
		shadowed += 1
		if sh == null:
			sh = _ShadowNode.new()
			s.add_child(sh, false, Node.INTERNAL_MODE_FRONT)
		var list: Array = []
		var sxf: Transform2D = (s as Node2D).global_transform
		var inv := sxf.affine_inverse()
		var scale_k := maxf(sxf.get_scale().x, 0.0001)
		# centro de la silueta: solo se recalcula si cambió la silueta (antes se
		# recorrían todos sus puntos en cada fotograma al mover una luz)
		var bbc: Array = _bb_cache.get(s.get_instance_id(), [])
		var bb: Rect2
		if bbc.size() == 2 and is_same(bbc[0], polys):
			bb = bbc[1]
		else:
			bb = Rect2((polys[0] as PackedVector2Array)[0], Vector2.ZERO)
			for pl in polys:
				for q in pl:
					bb = bb.expand(q)
			_bb_cache[s.get_instance_id()] = [polys, bb]
		var gcenter: Vector2 = sxf * bb.get_center()
		for l in lights:
			if bool(l.get("lamp_group_only")) and l.has_method("light_group"):
				var lg: Node = l.light_group()
				if lg and not lg.is_ancestor_of(s):
					continue   # luz de un grupo: no da sombra fuera de él
			if l.has_method("uses_targets") and l.uses_targets() and not l.is_target(s):
				continue   # luz de objetos elegidos: los demás no dan sombra
			var info := shadow_for(l, gcenter, fill)
			if info.is_empty():
				continue   # la luz no llega a esta figura: sin sombra
			var off: Vector2 = inv.basis_xform(info["offset"])
			# cuanto más se separa la sombra, más difusa (penumbra)
			var spread: float = (info["offset"] as Vector2).length() * 0.35
			var entry := {"lid": l.get_instance_id(), "polys": polys, "psig": int(_poly_cache.get(s.get_instance_id(), [0])[0]), "off": off, "color": info["color"],
				"soft": float(l.lamp_shadow_soft) * (8.0 + spread) * float(info["soft_k"]) / scale_k,
				"fade": float(l.lamp_shadow_fade)}
			if info.has("src"):
				entry["src"] = inv * (info["src"] as Vector2)
				entry["grow"] = float(info["grow"])
			list.append(entry)
		# Solo se redibuja si SU sombra cambió (al girar un foco, las figuras
		# fuera de su cono no se tocan: antes se redibujaban las 500).
		var parts: Array = []
		for e in list:
			parts.append([e["psig"], e["off"], e["color"], e["soft"], e["fade"], e.get("src", 0), e.get("grow", 0)])
		var ssig := hash(parts)
		if int(sh.get_meta("_ssig", 0)) != ssig:
			sh.set_meta("_ssig", ssig)
			# solo se repintan las capas de las luces cuya sombra cambió
			sh.set_shadows(list)
	# Calidad según la cantidad: con muchas figuras con sombra, menos copias
	# por sombra (la vista sigue fluida).
	var cap := 48
	# Modo ligero (equipos antiguos): la mitad de copias por sombra.
	var pm := get_node_or_null("/root/PerformanceManager")
	if pm and bool(pm.get("light_mode")):
		cap = 20
	_ShadowNode.budget = clampi(int(6000.0 / maxf(float(shadowed), 1.0)), 6, cap)

## Cuánto alumbra la luz `l` el punto global `gp` (0 = nada, 1 = de lleno).
## Puntual: cae con la distancia hasta el alcance. Foco: además, solo dentro
## del cono. Direccional: igual en toda la página. Ambiente: sin dirección.
## Punto desde el que sale la luz hacia `gp`: el centro, o en la luz de
## línea el punto del segmento más cercano.
static func light_point(l: Node2D, gp: Vector2) -> Vector2:
	if String(l.get("lamp_type")) == "line":
		var half := float(l.get("lamp_length")) * 0.5 * maxf(l.global_transform.get_scale().x, 0.0001)
		var dir := Vector2.from_angle(deg_to_rad(float(l.get("lamp_angle"))))
		return Geometry2D.get_closest_point_to_segment(gp, l.global_position - dir * half, l.global_position + dir * half)
	return l.global_position

static func influence(l: Node2D, gp: Vector2) -> float:
	var t := String(l.get("lamp_type"))
	if t == "directional" or t == "ambient":
		return 1.0
	var d := gp - light_point(l, gp)
	var radius: float = float(l.get("lamp_radius")) * maxf(l.global_transform.get_scale().x, 0.0001)
	var k := clampf(1.0 - d.length() / maxf(radius, 0.001), 0.0, 1.0)
	if t == "spot" and k > 0.0:
		var half := deg_to_rad(float(l.get("lamp_cone"))) * 0.5
		var ang := absf(Vector2.from_angle(deg_to_rad(float(l.get("lamp_angle")))).angle_to(d))
		var edge := maxf(half * 0.25, 0.02)
		k *= clampf((half - ang) / edge, 0.0, 1.0)
	return k

## Sombra 2D que la luz `l` da a una figura con centro global `gp`, como
## sería de verdad. Depende de TODAS las propiedades de la luz:
##   · intensidad → más luz, sombra más marcada (poca luz, sombra tenue);
##   · alcance / apertura / dirección → solo donde llega la luz (influence);
##   · altura → rasante = sombra larga, cenital = corta; la puntual además
##     alarga la sombra cuanto más lejos está la figura;
##   · borde duro → luz dura = sombra nítida, luz suave = sombra difusa;
##   · color → la sombra toma el tono complementario (luz cálida, sombra fría);
##   · mezcla «Restar» → la figura tapa el oscurecimiento: su «sombra» aclara;
##   · `fill` = luz ambiente de la página, que rellena (aclara) las sombras.
## {"offset", "strength" 0..1, "soft_k", "color"} o {} si no hay sombra.
static func shadow_for(l: Node2D, gp: Vector2, fill: float = 0.0) -> Dictionary:
	var t := String(l.get("lamp_type"))
	if not bool(TYPE_INFO.get(t, {}).get("shadows", false)) or not bool(l.get("lamp_shadows")):
		return {}
	var k := influence(l, gp)
	var energy := float(l.get("lamp_energy"))
	var e := 1.0 - exp(-energy * 1.4)
	var strength := sqrt(k) * e * (1.0 - clampf(fill, 0.0, 0.9))
	if strength <= 0.01:
		return {}
	var length: float = float(l.get("lamp_shadow_length")) * maxf(l.global_transform.get_scale().x, 0.0001)
	var h := float(l.get("lamp_height"))
	var hf := (1.15 - h) * 1.6
	var dir: Vector2
	var amount := hf
	if t == "directional":
		dir = Vector2.from_angle(deg_to_rad(float(l.get("lamp_angle"))))
	else:
		var d := gp - light_point(l, gp)
		dir = d.normalized() if d.length() > 0.001 else Vector2.DOWN
		amount = (0.25 + 0.75 * (1.0 - k)) * hf
	var col: Color = l.get("lamp_shadow_color")
	if String(l.get("lamp_mode")) == "sub":
		col = Color(1, 1, 1, col.a * 0.6)
	else:
		var lc: Color = l.get("lamp_color")
		var comp := Color(1.0 - lc.r, 1.0 - lc.g, 1.0 - lc.b) * 0.5
		var a0 := col.a
		col = col.lerp(comp, 0.45 * lc.s)
		col.a = a0
	col.a *= strength
	var soft_k := 1.4 - float(l.get("lamp_falloff"))
	var out := {"offset": dir * length * amount, "strength": strength, "soft_k": soft_k, "color": col}
	if t != "directional":
		# Luz puntual / foco: proyección CENTRAL desde la luz. Cada punto de la
		# figura se aleja de la luz a lo largo de SU rayo, así que los bordes
		# de la sombra siguen los rayos que pasan por las esquinas (como de
		# verdad). La direccional (sol) son rayos paralelos: desplazamiento.
		var lp := light_point(l, gp)
		var dist := maxf((gp - lp).length(), 1.0)
		out["src"] = lp
		out["grow"] = 1.0 + length * amount / dist
	return out

static func _shadowed_count(page: Node) -> int:
	return page.find_children("_LightShadow", "", true, false).size()

## ¿Es esta la luz que vigila las figuras de su página? (la primera del grupo)
func _is_leader(page: Node) -> bool:
	for l in get_tree().get_nodes_in_group(GROUP):
		if is_instance_valid(l) and l._page() == page:
			return l == self
	return true

## Luz ambiente de la página (rellena las sombras): 0..0.9.
static func ambient_fill(page: Node) -> float:
	var f := 0.0
	if page == null or page.get_tree() == null:
		return f
	for a in page.get_tree().get_nodes_in_group(GROUP):
		if String(a.get("lamp_type")) == "ambient" and (a as Node2D).visible and String(a.get("lamp_mode")) != "sub" and a._page() == page:
			f += float(a.get("lamp_energy")) * 0.45
	return clampf(f, 0.0, 0.9)

## Bits de página (2..19 de los 20 de luz): cada página tiene el suyo y una
## luz «solo su página» alumbra solo ese bit. Se guarda en la propia página
## (meta), así una copia para exportar a imagen mantiene la relación.
const PAGE_BIT_FIRST := 2
const PAGE_SLOTS := 14   # bits 2..15 (16..19: luces de grupo)
const PAGE_MASK := ((1 << 20) - 1) & ~3
const PAGE_META := "_light_page_bit"
var _page_bit_seen := 0

static func page_bit(page: Node) -> int:
	if page == null:
		return 0
	if page.has_meta(PAGE_META) and int(page.get_meta(PAGE_META)) < (1 << GROUP_BIT_FIRST):
		return int(page.get_meta(PAGE_META))
	# el hueco menos usado por las demás páginas
	var used := {}
	var tree := page.get_tree()
	if tree:
		for ab in tree.get_nodes_in_group("artboards"):
			if ab != page and ab.has_meta(PAGE_META):
				used[int(ab.get_meta(PAGE_META))] = int(used.get(int(ab.get_meta(PAGE_META)), 0)) + 1
	var best := 1 << PAGE_BIT_FIRST
	var best_n := 1 << 30
	for k in PAGE_SLOTS:
		var b := 1 << (PAGE_BIT_FIRST + k)
		var n := int(used.get(b, 0))
		if n < best_n:
			best_n = n
			best = b
	page.set_meta(PAGE_META, best)
	return best

## La página y lo suyo entran en la capa que alumbran las luces (la general y
## la de su página).
static func mark_content(page: Node) -> void:
	var bits := DOC_LIGHT_BIT | page_bit(page)
	if page is CanvasItem:
		var pc := page as CanvasItem
		pc.light_mask = (pc.light_mask & ~PAGE_MASK) | bits
	for ci in page.find_children("*", "CanvasItem", true, false):
		if ci.is_in_group(GROUP):
			continue   # el símbolo de la luz no
		var c := ci as CanvasItem
		c.light_mask = (c.light_mask & ~PAGE_MASK) | bits
	# luces «solo objetos elegidos»: esos objetos (y su contenido) entran en
	# la capa de la luz
	for l in page.find_children("*", "Node2D", true, false):
		if l.is_in_group(GROUP) and l.has_method("uses_targets") and l.uses_targets():
			var tb: int = l.target_bit()
			var ids: Array = l.lamp_targets
			for ci3 in page.find_children("*", "CanvasItem", true, false):
				if ci3.is_in_group(GROUP) or not ci3.has_meta(UID_META) or not ids.has(String(ci3.get_meta(UID_META))):
					continue
				(ci3 as CanvasItem).light_mask |= tb
				for d in ci3.find_children("*", "CanvasItem", true, false):
					(d as CanvasItem).light_mask |= tb
	# luces «solo su grupo»: el contenido de ese grupo entra en su capa
	for l in page.find_children("*", "Node2D", true, false):
		if l.is_in_group(GROUP) and bool(l.get("lamp_group_only")) and l.has_method("light_group"):
			var g: Node = l.light_group()
			if g == null:
				continue
			var gb := group_bit(g)
			if g is CanvasItem:
				(g as CanvasItem).light_mask |= gb
			for ci2 in g.find_children("*", "CanvasItem", true, false):
				if not ci2.is_in_group(GROUP):
					(ci2 as CanvasItem).light_mask |= gb

## Tras cada paso del historial: los oclusores siguen la forma de las figuras.
static var _had_lights := false

static func on_history_step(tree: SceneTree) -> void:
	if tree == null:
		return
	if tree.get_nodes_in_group(GROUP).is_empty():
		# sin luces: fuera las sombras que quedaran (luz borrada). Solo cuando
		# ACABA de quitarse la última luz: recorrer todo el documento en cada
		# paso hacía que crear miles de figuras fuera cuadrático.
		if _had_lights:
			_had_lights = false
			for ab in tree.get_nodes_in_group("artboards"):
				for sh in ab.find_children("_LightShadow", "", true, false):
					sh.queue_free()
		return
	_had_lights = true
	# TODAS las páginas entran en la capa de luz (cada una con su bit): una luz
	# sin «solo su página» alumbra también las demás
	for ab in tree.get_nodes_in_group("artboards"):
		mark_content(ab)
	for l in tree.get_nodes_in_group(GROUP):
		l.call_deferred("refresh_occluders")

# ── selección y símbolo en el lienzo ─────────────────────────────────────────
## Caja de selección: el símbolo (no el alcance de la luz).
func get_effect_points() -> PackedVector2Array:
	var r := 22.0   # zona cómoda para cogerla (el símbolo mide ~28 px)
	return PackedVector2Array([Vector2(-r, -r), Vector2(r, -r), Vector2(r, r), Vector2(-r, r)])

func _on_canvas() -> bool:
	var p := get_parent()
	while p:
		if p is SubViewport:
			return false   # copia de exportación (cuelga de la página) o visor
		if p.is_in_group("_vectopen_canvas"):
			return true
		p = p.get_parent()
	return false

func _draw() -> void:
	if not _on_canvas():
		return   # en la copia de exportación no se dibuja el símbolo
	var c := Color(1.0, 0.75, 0.1)
	draw_circle(Vector2.ZERO, 7.0, c)
	for i in 8:
		var a := TAU * i / 8.0
		draw_line(Vector2.from_angle(a) * 10.0, Vector2.from_angle(a) * 14.0, c, 2.0)
	if lamp_type == "point":
		draw_arc(Vector2.ZERO, lamp_radius, 0.0, TAU, 96, Color(c, 0.35), 1.0)
	elif lamp_type == "spot":
		var a0 := deg_to_rad(lamp_angle) - global_rotation
		var h := deg_to_rad(lamp_cone) * 0.5
		draw_line(Vector2.ZERO, Vector2.from_angle(a0 - h) * lamp_radius, Color(c, 0.5), 1.0)
		draw_line(Vector2.ZERO, Vector2.from_angle(a0 + h) * lamp_radius, Color(c, 0.5), 1.0)
		draw_arc(Vector2.ZERO, lamp_radius, a0 - h, a0 + h, 32, Color(c, 0.35), 1.0)
	elif lamp_type == "ambient":
		draw_arc(Vector2.ZERO, 20.0, 0.0, TAU, 32, Color(c, 0.6), 1.0)
	else:
		var d := Vector2.from_angle(deg_to_rad(lamp_angle) - global_rotation)
		draw_line(Vector2.ZERO, d * 60.0, c, 2.0)
		draw_line(d * 60.0, d * 60.0 - d.rotated(0.4) * 12.0, c, 2.0)
		draw_line(d * 60.0, d * 60.0 - d.rotated(-0.4) * 12.0, c, 2.0)
