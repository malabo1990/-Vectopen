# =============================================================================
# RUTA: res://script_gdscript/text/text_fx.gd
# EFECTOS DEL PANEL "EFECTOS" APLICADOS A TEXTOS (título y párrafo).
# Antes se guardaban en el meta "effects" del texto pero no se dibujaba nada.
#
# Un nodo controlador ("TextFx") por texto con efectos crea capas hermanas
# del editor nativo / label:
#   detrás  (TextFxBack):  sombra (CanvasGroup + desenfoque GPU), 3D, contorno
#   delante (TextFxFront): sombra / brillo interior (recortados a las letras),
#                          desenfoque, superposición de color y de degradado
# La geometría son los polígonos de los glifos del overlay vectorial
# (WorldTextLabel), que ya están en caché: dibujar cuesta muy poco y solo se
# repinta cuando cambian el texto, los efectos o el zoom (para el desenfoque).
# =============================================================================
extends Node

const _PathFxT = preload("res://script_gdscript/shapes/path_fx.gd")
const _Pat = preload("res://script_gdscript/shapes/patterns.gd")

const NAME := "TextFx"
const BLUR_SHADER := "res://shaders/text_fx_blur.gdshader"
const INNER_SHADER := "res://shaders/text_fx_inner.gdshader"
const OUTLINE_SHADER := "res://shaders/text_fx_outline.gdshader"
const LIGHT_MUL_SHADER := "res://shaders/text_fx_light_mul.gdshader"
const LIGHT_SCR_SHADER := "res://shaders/text_fx_light_scr.gdshader"
const FxLight = preload("res://script_gdscript/shapes/fx_light.gd")
const _BackHost = preload("res://script_gdscript/text/text_fx_back_host.gd")

var shape: Node2D = null
var _back: Node2D = null
var _front: Node2D = null
var _top: Node2D = null      # solo máscaras con contenido: relieve y brillos, encima de él
var _sig := ""
var _zoom := -1.0
var _polys_ref: Array = []
var _hid_label := false

# ── API ─────────────────────────────────────────────────────────────────────
## Crea / actualiza / quita los efectos del texto según su meta "effects".
static func sync(s: Node2D) -> void:
	if not is_instance_valid(s):
		return
	var node = s.get_node_or_null(NAME)
	if enabled_effects(s).is_empty() and not _has_shape(s) and not _has_pattern(s):
		if node:
			node.teardown()
			# Fuera del árbol YA: si no, un sync en el mismo frame lo reutilizaría
			# moribundo (queue_free) y el efecto nuevo desaparecería al final.
			s.remove_child(node)
			node.queue_free()
		return
	var fresh: bool = node == null
	if node == null:
		node = load("res://script_gdscript/text/text_fx.gd").new()
		node.name = NAME
		node.shape = s
		s.add_child(node)
	node.shape = s
	# Ya existente: refresco normal (rehace capas solo si cambian los efectos de
	# apariencia; si solo cambia la forma, repinta). Antes cada cambio en vivo
	# destruía y rehacía todas las capas (y el horneado).
	node.refresh(fresh)

## ¿Texto con efectos de FORMA (propios o de su grupo)? Se pintan sus letras
## deformadas (text_shape_fx.gd) en lugar del texto original.
static func _has_shape(s: Node) -> bool:
	return load("res://script_gdscript/text/text_shape_fx.gd").has_shape(s)

## ¿Texto con PATRÓN de relleno (panel Patrones)? Se pinta en las letras.
static func _has_pattern(s: Node) -> bool:
	if s.has_meta("brush_ref"):
		return false   # texto en curva: lo pinta él mismo (brush_stroke_render.gd)
	return _Pat.has_fill(s) or _pat_stroke(s)

## Patrón en el TRAZO de un texto normal. (Como máscara lo pinta mask_stroke.)
static func _pat_stroke(s: Node) -> bool:
	if s is Line2D or not _Pat.has_stroke(s) or int((s as CanvasItem).clip_children) != CanvasItem.CLIP_CHILDREN_DISABLED:
		return false
	var dl := s.get_node_or_null("DisplayLabel")
	return dl != null and dl.has_method("has_stroke") and dl.has_stroke()

## Un grupo de efecto (CanvasGroup) DENTRO de otro no se dibuja bien en vivo
## (cuadro negro, efecto perdido): pasa si el objeto o algo que lo contiene
## tiene un filtro, un shader o es una máscara. Ahí se usa siempre el horneado.
func _in_group() -> bool:
	var n: Node = shape
	while n is CanvasItem:
		if n is CanvasGroup or int((n as CanvasItem).clip_children) != CanvasItem.CLIP_CHILDREN_DISABLED:
			return true
		var f := n.get_node_or_null("FilterFx")
		if f and not bool(f.get("_susp")):
			return true
		n = n.get_parent()
	return false
var _nested := false
var _tick := 0

static func canonical(t: String) -> String:
	return FxLight.canonical(t)

static func enabled_effects(s: Node2D) -> Array:
	var raw = s.get_meta("effects", []) if s.has_meta("effects") else []
	var out: Array = []
	if raw is Array:
		# "3D" antiguo → Extrusión + Bisel y relieve
		for fx in FxLight.migrate_list(raw):
			# los efectos de FORMA cambian el eje del pincel (brush_stroke_render),
			# no se pintan aquí
			if fx is Dictionary and bool(fx.get("enabled", true)) and not _PathFxT.is_shape_fx(String(fx.get("type", ""))):
				out.append(fx)
	return out

# ── ciclo ───────────────────────────────────────────────────────────────────
func _ready() -> void:
	if shape == null:
		shape = get_parent() as Node2D
	# DBG-04: en diferido. En _ready el padre aún está montando sus hijos y
	# recolocar las capas (move_child) fallaba con «Parent node is busy».
	refresh.call_deferred(true)

func _process(_dt: float) -> void:
	refresh(false)
	_tick += 1
	if _tick % 8 == 0 and not _groups.is_empty():
		var ns := _in_group()
		if ns != _nested:
			_nested = ns
			if _baked.is_empty():
				_show_groups()
				_bake_at = Time.get_ticks_msec()
	if _tick % 8 == 0 and _want_top() != is_instance_valid(_top):
		refresh(true)   # entró o salió el contenido de la máscara
	_sync_back_host()
	_update_centers()
	if _bake_at > 0 and Time.get_ticks_msec() >= _bake_at and not _baking:
		_bake_at = 0
		_bake()

func teardown() -> void:
	_unbake()
	_bake_at = 0
	var host = _back.get_parent() if is_instance_valid(_back) else null
	for n in [_back, _front, _top]:
		if is_instance_valid(n):
			if n.get_parent():
				n.get_parent().remove_child(n)
			n.queue_free()
	if host and String(host.name).begins_with(_BackHost.PREFIX):
		if host.get_parent():
			host.get_parent().remove_child(host)
		host.queue_free()
	_back = null
	_front = null
	_top = null
	_restore_label()

## Texto MÁSCARA: la capa trasera (sombra, 3D, contorno) pasa a un nodo hermano
## justo antes del texto; dentro del texto la recortaban sus propias letras.
func _sync_back_host() -> void:
	if not is_instance_valid(_back) or not is_instance_valid(shape) or (shape is Line2D and not _is_curve()):
		return
	var par := shape.get_parent()
	var masking: bool = par != null and shape.is_inside_tree() \
		and int(shape.clip_children) != CanvasItem.CLIP_CHILDREN_DISABLED \
		and _back.get_child_count() > 0
	var bp := _back.get_parent()
	if masking:
		if bp == shape:
			var host := par.get_node_or_null(_BackHost.host_name(shape))
			if host == null:
				host = _BackHost.new()
				host.name = _BackHost.host_name(shape)
				host.text = shape
				host.set_meta(&"_vectopen_internal", true)
				par.add_child(host)
			shape.remove_child(_back)
			host.add_child(_back)
			host.sync()
	elif bp != shape and bp != null and bp.has_method("release"):
		bp.release()

func _exit_tree() -> void:
	# Si el texto se borra, las capas se van con él (son hermanas).
	pass

## Repinta si cambió algo: glifos (texto/formato) o efectos. Un cambio SOLO
## de zoom no redibuja nada: únicamente actualiza el radio del desenfoque
## (los polígonos están en espacio del texto). Antes cada paso de zoom
## redibujaba todas las capas de todos los textos (163 ms/frame con 100).
var _fx_ref = null
var _xf_ref := Transform2D()

var _shaped := false
var _shape_geom = null
var _pat_ref = null
var _stroke_sig_ref := ""
var _pst_ref = null
var _rev := -1
var _letters_dirty := false

func _is_curve() -> bool:
	return shape is Line2D and shape.has_meta("brush_ref")

func refresh(force: bool) -> void:
	if not is_instance_valid(shape):
		return
	var dl = _geom()
	if dl == null or not dl.has_method("_get_triangle_polys"):
		return
	if is_instance_valid(_front) and _front.get_parent() == shape:
		_place_front(_front)   # reordenar en Capas no deja el contenido debajo
	if is_instance_valid(_top) and _top.get_index() != shape.get_child_count() - 1:
		shape.move_child(_top, -1)
	var polys: Array = dl._get_triangle_polys()
	var raw = shape.get_meta("effects") if shape.has_meta("effects") else null
	var z := shape.get_global_transform_with_canvas().get_scale().x
	var fx_changed := force or not is_same(raw, _fx_ref)
	var fx: Array = []
	var shaped := _has_shape(shape)
	if shaped != _shaped:
		fx_changed = true
	var pat = shape.get_meta(_Pat.META_FILL) if shape.has_meta(_Pat.META_FILL) else null
	if not is_same(pat, _pat_ref):
		_pat_ref = pat
		fx_changed = true
	var pst = shape.get_meta(_Pat.meta_for("stroke")) if shape.has_meta(_Pat.meta_for("stroke")) else null
	if not is_same(pst, _pst_ref):
		_pst_ref = pst
		fx_changed = true
	if _is_curve():
		# se repintó (color, patrón, degradado…): su copia en las capas también
		var rr := shape.get_node_or_null("StrokeRender")
		if rr and int(rr.paint_rev) != _rev:
			_rev = int(rr.paint_rev)
			_letters_dirty = true
	# trazo del texto (lo redibuja esta capa si el texto original está oculto)
	var stroke_sig := ""
	if dl.has_method("stroke_width"):
		stroke_sig = "%s|%s" % [dl.stroke_width(), dl.stroke_color().to_html()]
	if stroke_sig != _stroke_sig_ref:
		_stroke_sig_ref = stroke_sig
		fx_changed = true
	if fx_changed:
		fx = enabled_effects(shape)
		var sig := _signature(fx, shaped, pat, stroke_sig)
		fx_changed = force or sig != _sig
		_sig = sig
		_fx_ref = raw
	var xf := _glyph_xform(dl)
	var geom_changed := not is_same(polys, _polys_ref) or not xf.is_equal_approx(_xf_ref) or (_letters_dirty and _hid_label)
	_letters_dirty = false
	var zoom_changed := not is_equal_approx(z, _zoom)
	if not fx_changed and not geom_changed and not zoom_changed:
		return
	_polys_ref = polys
	_xf_ref = xf
	_zoom = z
	if fx_changed:
		_shaped = shaped
		_build_layers(enabled_effects(shape))
	if fx_changed or (zoom_changed and _baked.is_empty()):
		_update_uniforms(fx)
	elif zoom_changed:
		# se ve la textura horneada (los grupos están ocultos): uniformes al
		# rehornear o al volver a en vivo
		_uniforms_dirty = true
	if fx_changed or geom_changed:
		_redraw_all()
	# Horneado: tras unos instantes sin cambios, cada CanvasGroup (sombra,
	# desenfoque, interiores) se renderiza UNA vez a textura. Un zoom grande
	# (×1,5) lo rehace con la resolución adecuada.
	if fx_changed or geom_changed:
		if _nested:
			_bake_at = Time.get_ticks_msec()   # lo anterior sigue a la vista hasta tener lo nuevo
		else:
			_unbake()
			_bake_at = Time.get_ticks_msec() + BAKE_DELAY_MS
	elif _baked_zoom > 0.0 and (z / _baked_zoom > 1.5 or _baked_zoom / z > 1.5):
		# Zoom: se sigue mostrando la textura horneada (escalada) y se
		# rehornea a la nueva resolución al parar. Volver a en vivo durante el
		# zoom costaba ~0,3 ms por texto y frame.
		_bake_at = Time.get_ticks_msec() + BAKE_DELAY_MS
	elif zoom_changed and _baked.is_empty() and _bake_at == 0:
		# en vivo por zoom alto: al alejarse se vuelve a hornear
		_bake_at = Time.get_ticks_msec() + BAKE_DELAY_MS
	elif zoom_changed and _bake_at > 0:
		# sigue el zoom: el rehorneado espera a que pare (hornear lee la
		# imagen de la GPU y frena el fotograma; con 100 textos, en mitad
		# del gesto)
		_bake_at = Time.get_ticks_msec() + BAKE_DELAY_MS

func _signature(fx: Array, shaped: bool, pat, stroke_sig: String) -> String:
	return var_to_str(fx) + str(shaped) + var_to_str(pat if _has_pattern(shape) else null) + stroke_sig \
		+ (var_to_str(_pst_ref) if _pat_stroke(shape) else "")

## Efectos nuevos que SOLO cambian el degradado del relleno (arrastrar sus
## puntos o sus colores en el lienzo): se guardan y se ponen al día los
## uniformes de su capa. false = hay que rehacer las capas (sync normal).
func swap_fill_gradient(raw: Array) -> bool:
	var old = shape.get_meta("effects") if shape.has_meta("effects") else null
	if not (old is Array) or old.size() != raw.size() or not is_same(old, _fx_ref) or not is_instance_valid(_front):
		return false
	var e: Dictionary = raw[0]
	var was = old[0]
	if not (was is Dictionary and was.get("_fill_paint", false) and was.has("p0") and e.has("p0")) or covers_fill(was) != covers_fill(e):
		return false
	for i in range(1, raw.size()):
		if raw[i] != old[i]:
			return false
	for d in _front.get_children():
		if String(d.get_meta("kind", "")) == "gradient_overlay" and (d.get_meta("fx", {}) as Dictionary).get("_fill_paint", false):
			d.set_meta("fx", e)
			_grad_uniforms(d, e)
			shape.set_meta("effects", raw)
			_fx_ref = raw
			_sig = _signature(enabled_effects(shape), _shaped, _pat_ref, _stroke_sig_ref)
			return true
	return false

# ── geometría ────────────────────────────────────────────────────────────────
## Fuente de polígonos: el label vectorial del texto o, en un trazo de pincel
## (Line2D), su silueta (stroke_fx_geom.gd, misma interfaz).
var _stroke_geom = null

func _geom():
	if _has_shape(shape):
		if _shape_geom == null:
			_shape_geom = load("res://script_gdscript/text/text_shape_fx.gd").new(shape)
		return _shape_geom
	if shape is Line2D:
		if _stroke_geom == null:
			_stroke_geom = load("res://script_gdscript/text/stroke_fx_geom.gd").new(shape)
		return _stroke_geom
	return shape.get_node_or_null("DisplayLabel")

# ── capas ───────────────────────────────────────────────────────────────────
func _ensure_layer(nm: String, front: bool) -> Node2D:
	if not front and is_instance_valid(_back) and _back.name == nm and _back.get_parent() != shape \
			and _back.get_parent() != null and String(_back.get_parent().name).begins_with(_BackHost.PREFIX):
		return _back   # fuera del texto mientras es máscara (_sync_back_host)
	var n := shape.get_node_or_null(nm) as Node2D
	if n == null:
		n = Node2D.new()
		n.name = nm
		shape.add_child(n)
	# Nodo interno de render: no es una capa del usuario (Capas lo oculta).
	n.set_meta(&"_vectopen_internal", true)
	# Un Line2D se dibuja ANTES que sus hijos: la capa trasera necesita
	# show_behind_parent para quedar debajo del trazo.
	n.show_behind_parent = (not front) and shape is Line2D
	# Detrás de todo (antes del editor / label) o delante de todo.
	if front:
		_place_front(n)
	else:
		shape.move_child(n, 0)
	return n

## La capa delantera va encima de las LETRAS (etiqueta y editor nativo) pero
## DEBAJO del contenido que el usuario mete en el texto (máscara): al final
## del todo, el patrón o el degradado puestos después de activar la máscara
## tapaban el contenido entero (2026-12-21).
func _place_front(n: Node) -> void:
	var want := shape.get_child_count() - 1
	if not (shape is Line2D):
		var last := -1
		for nm in ["DisplayLabel", "VectorRichText"]:
			var c := shape.get_node_or_null(nm)
			if c:
				last = maxi(last, c.get_index())
		if last >= 0:
			want = last if n.get_index() < last else last + 1
	elif shape.has_meta("brush_ref"):   # texto en curva: encima de sus letras, debajo de su contenido
		var c := shape.get_node_or_null("StrokeRender")
		if c:
			want = c.get_index() if n.get_index() < c.get_index() else c.get_index() + 1
	if n.get_index() != want:
		shape.move_child(n, want)

## MÁSCARA con contenido: el relieve (3D, bisel) y las sombras y brillos interiores
## son de TODO el texto. Debajo del contenido solo se veían donde este no llega
## (un rectángulo que cubre media frase dejaba media frase sin efecto). Los
## colores del relleno (superposiciones) siguen debajo: si no, lo taparían.
const _TOP_KINDS := ["3d", "bevel_emboss", "inner_shadow", "inner_glow"]

func _want_top() -> bool:
	if not is_instance_valid(shape) or int(shape.clip_children) == CanvasItem.CLIP_CHILDREN_DISABLED:
		return false
	if not enabled_effects(shape).any(func(e) -> bool: return canonical(String(e.get("type", ""))) in _TOP_KINDS):
		return false
	return not load("res://script_gdscript/shapes/object_brush.gd").inner_layers(shape).is_empty()

func _clear(n: Node) -> void:
	for c in n.get_children():
		n.remove_child(c)
		c.queue_free()

func _build_layers(fx: Array) -> void:
	_back = _ensure_layer("TextFxBack", false)
	_front = _ensure_layer("TextFxFront", true)
	if _want_top():
		if not is_instance_valid(_top):
			_top = Node2D.new()
			_top.name = "TextFxTop"
			_top.set_meta(&"_vectopen_internal", true)
			shape.add_child(_top)
	elif is_instance_valid(_top):
		_top.get_parent().remove_child(_top)
		_top.queue_free()
		_top = null
	var over: Node2D = _top if _top else _front
	_nested = _in_group()
	var keep: Array = []   # lo horneado sigue a la vista mientras se rehace
	for b in _baked:
		if _nested and is_instance_valid(b["sprite"]):
			var sp: Node = b["sprite"]
			keep.append([sp, sp.get_parent()])
			sp.get_parent().remove_child(sp)
	_clear(_back)
	_clear(_front)
	if _top:
		_clear(_top)
	for kp in keep:
		(kp[1] if is_instance_valid(kp[1]) and not kp[1].is_queued_for_deletion() else _front).add_child(kp[0])
	_groups.clear()
	_any_center = false
	var hide_label := false
	# DESENFOQUE: todo lo que forma la letra (trazo, relleno, patrón, color y
	# degradado) va DENTRO del desenfoque. Antes solo entraba el color liso: el
	# trazo desaparecía y el patrón salía nítido por encima.
	var blurred := fx.any(func(x) -> bool: return canonical(String(x.get("type", ""))) == "blur")
	var body: Node = _front
	if blurred:
		for x in fx:
			if canonical(String(x.get("type", ""))) == "blur":
				var gb := _group(body, BLUR_SHADER, x)
				if body == _front:
					body = gb
				else:   # dos desenfoques: no se anidan grupos, manda el mayor
					body.remove_child(gb)
					_groups.erase(gb)
					gb.queue_free()
					if float(x.get("radius", 5.0)) > float((body.get_meta("fx") as Dictionary).get("radius", 5.0)):
						body.set_meta("fx", x)
		hide_label = true
		if _is_curve():
			_tiled(_drawer(body, "curve_letters", {}))
	var own_stroke := _pat_stroke(shape) and not _has_shape(shape)
	if own_stroke:
		hide_label = true
	if not _is_curve() and not _has_shape(shape) and (blurred or own_stroke):
		_drawer(body, "glyphs_color", {})
	elif blurred and _has_shape(shape):
		_drawer(body, "glyphs_color", {})
	if _has_shape(shape) and not blurred:
		# las letras DEFORMADAS sustituyen al texto original
		_drawer(_front, "shape_glyphs", {})
		hide_label = true
	# PATRÓN de relleno: el mosaico dentro de las letras, debajo de las
	# superposiciones. Opaco = sustituye al color del texto (antes el panel
	# Patrones no aceptaba textos: solo se podía poner un color).
	if _has_pattern(shape):
		if _Pat.has_fill(shape):
			_tiled(_drawer(body, "pattern_fill", {}))
		hide_label = hide_label or _Pat.has_fill(shape) and float(_Pat.fill_of(shape).get("opacity", 1.0)) >= 0.999
	for e in fx:
		var t := canonical(String(e.get("type", "")))
		match t:
			"drop_shadow":
				var g := _group(_back, BLUR_SHADER, e)
				_drawer(g, "glyphs_offset", e)
			"extrusion":
				_drawer(_back, "extrude", e)
			"3d", "bevel_emboss":
				# 3D (iluminación, Affinity) / Bisel y relieve (Photoshop): la
				# máscara de las letras en dos grupos — sombras (multiplicar) y
				# luces (trama).
				for pass_name in ["mul", "scr"]:
					var gl := _group(over, LIGHT_MUL_SHADER if pass_name == "mul" else LIGHT_SCR_SHADER, e)
					gl.set_meta("light_pass", pass_name)
					_drawer(gl, "mask_alpha", e)
			"outline":
				var go := _group(_back, OUTLINE_SHADER, e)
				_drawer(go, "mask", e).material = null
				go.get_child(0).set_meta("kind", "mask_alpha")
			"inner_shadow", "inner_glow":
				# Letras en ROJO + letras desplazadas en VERDE (aditivo) → el
				# shader calcula dentro × (1 − desplazada desenfocada).
				var g := _group(over, INNER_SHADER, e)
				var add := CanvasItemMaterial.new()
				add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
				var d1 := _drawer(g, "mask", e)
				d1.material = add
				var d2 := _drawer(g, "mask_offset", e)
				d2.material = add
			"color_overlay":
				_drawer(body, "color_overlay", e)
				hide_label = hide_label or (covers_fill(e) and not _is_curve())
			"gradient_overlay":
				_drawer(body, "gradient_overlay", e)
				hide_label = hide_label or (covers_fill(e) and not _is_curve())
	# El texto original se oculta cuando el patrón o una superposición opaca
	# sustituyen su relleno: su TRAZO se iba con él (2026-12-21, petición del
	# usuario). Se redibuja aquí, DETRÁS (primer hijo), como lo pinta el texto:
	# trazo detrás del relleno. No con letras deformadas ni desenfoque (otro
	# contorno).
	if hide_label and not _has_shape(shape) and not (_is_curve() and blurred):
		var dl0 = _geom()
		if dl0 != null and dl0.has_method("has_stroke") and dl0.has_stroke():
			var ts := _tiled(_drawer(body, "text_stroke", {}))
			body.move_child(ts, 0)
	if hide_label:
		_hide_label()
	else:
		_restore_label()
	_show_groups()
	_sync_back_host()

func _tiled(n: Node2D) -> Node2D:
	n.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	n.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	return n

func _show_groups() -> void:
	for g in _group_list():
		g.visible = not _nested

## ¿La superposición de color / degradado tapa POR COMPLETO el relleno de las
## letras (opaca)? Entonces sustituye al relleno y se oculta el texto original:
## sus bordes suavizados (otro render, el de la fuente) asomaban como un filo
## negro en los trazos inclinados (text_render_e2e).
static func covers_fill(e: Dictionary) -> bool:
	if clampf(float(e.get("opacity", 1.0)), 0.0, 1.0) < 0.999:
		return false
	match canonical(String(e.get("type", ""))):
		"color_overlay":
			return _col(e.get("color"), Color.RED).a >= 0.999
		"gradient_overlay":
			var cols = e.get("colors", [])
			if not (cols is Array) or cols.size() < 2:
				return true   # degradado de serie: opaco
			for c in cols:
				if _col(c, Color.BLACK).a < 0.999:
					return false
			return true
	return false

## Grupos (CanvasGroup) de las capas, en orden de creación: se guardan aquí
## para no buscarlos con find_children en cada fotograma (zoom/paneo con 100
## textos con efectos: ~8 ms por fotograma solo en búsquedas y uniformes).
var _groups: Array = []
## Algún grupo necesita el centro en pantalla (desenfoque radial / giratorio).
var _any_center := false
## Cambió el zoom mientras se veía la versión horneada: los uniformes se
## ponen al día al rehornear o al volver a en vivo (no en cada fotograma).
var _uniforms_dirty := false

func _group_list() -> Array:
	for g in _groups:
		if not is_instance_valid(g):
			_groups = _groups.filter(func(x): return is_instance_valid(x))
			break
	return _groups

func _group(parent: Node, shader_path: String, e: Dictionary) -> CanvasGroup:
	var g := CanvasGroup.new()
	_groups.append(g)
	g.use_mipmaps = true   # desenfoques grandes: se muestrea un mip suavizado
	var m := ShaderMaterial.new()
	m.shader = load(shader_path)
	g.material = m
	g.set_meta("fx", e)
	parent.add_child(g)
	return g

func _drawer(parent: Node, kind: String, e: Dictionary, on: Node2D = null) -> Node2D:
	var d: Node2D = on
	if d == null:
		d = Node2D.new()
		parent.add_child(d)
	d.set_meta("kind", kind)
	d.set_meta("fx", e)
	d.draw.connect(_draw_kind.bind(d))
	return d

func _update_uniforms(_fx: Array) -> void:
	_uniforms_dirty = false
	_any_center = false
	for g in _group_list():
		var e: Dictionary = g.get_meta("fx", {})
		var m := g.material as ShaderMaterial
		var t := canonical(String(e.get("type", "")))
		var radius := 0.0
		match t:
			"drop_shadow":
				radius = float(e.get("blur", 6.0))
				m.set_shader_parameter("u_use_tint", true)
				m.set_shader_parameter("u_tint", _col(e.get("color"), Color(0, 0, 0, 0.4)))
			"blur":
				radius = float(e.get("radius", 5.0))
				m.set_shader_parameter("u_use_tint", false)
				var bt: int = maxi(0, ["gaussian", "motion", "radial", "spin"].find(String(e.get("blur_type", "gaussian"))))
				var ba := deg_to_rad(float(e.get("angle", 0.0)))
				m.set_shader_parameter("u_type", bt)
				m.set_shader_parameter("u_dir", Vector2(cos(ba), sin(ba)))
				m.set_shader_parameter("u_zoom_k", float(e.get("radius", 5.0)) / 50.0)
				m.set_shader_parameter("u_spin", deg_to_rad(float(e.get("radius", 5.0))))
				g.set_meta("needs_center", bt >= 2)
				_any_center = _any_center or bt >= 2
			"inner_shadow":
				radius = maxf(0.5, float(e.get("blur", 4.0)))
				m.set_shader_parameter("u_color", _col(e.get("color"), Color(0, 0, 0, 0.5)))
			"3d", "bevel_emboss":
				FxLight.set_uniforms(m, null, e)
				m.set_shader_parameter("u_px_per_unit", _zoom)
				var sz := float(e.get("size", e.get("radius", 20.0)))
				radius = sz + float(e.get("soften", 0.0))
			"outline":
				# la dilatación ya viene en la geometría (_outline_polys)
				radius = 0.0
				m.set_shader_parameter("u_color", _col(e.get("color"), Color.BLACK))
			"inner_glow":
				# pleno en el borde y se apaga hacia dentro en ~radio
				radius = maxf(0.5, float(e.get("radius", 8.0)))
				var c := _col(e.get("color"), Color.WHITE)
				c.a *= clampf(float(e.get("opacity", 1.0)), 0.0, 1.0)
				m.set_shader_parameter("u_color", c)
				m.set_shader_parameter("u_gain", 2.0)
		m.set_shader_parameter("u_radius", radius * _zoom)
		# El halo gaussiano llega a 3σ = 1,5 × radio. Margen holgado en
		# px de pantalla Y en unidades del lienzo (antes radio × 2 sin
		# zoom: con zoom > 1 el desenfoque se cortaba en el borde).
		g.fit_margin = radius * 1.7 * maxf(1.0, _zoom) + 4.0
		if t == "blur" and String(e.get("blur_type", "gaussian")) in ["radial", "spin"]:
			g.fit_margin = 160.0   # el arrastre radial / giratorio sale lejos
		g.clear_margin = g.fit_margin

## Repinta solo el patrón (cambió su resolución por zoom o se editó).
func redraw_pattern() -> void:
	if not is_instance_valid(_front):
		return
	for n in _front.find_children("*", "Node2D", true, false):
		if String(n.get_meta("kind", "")) in ["pattern_fill", "text_stroke"]:
			(n as Node2D).queue_redraw()

func _redraw_all() -> void:
	for layer in [_back, _front, _top]:
		if not is_instance_valid(layer):
			continue
		for n in layer.find_children("*", "Node2D", true, false):
			if n.has_meta("kind"):
				(n as Node2D).queue_redraw()

## Desenfoque radial / giratorio: centro del texto en UV de pantalla (cambia
## al desplazar la vista). Solo para los grupos que lo usan y en vivo.
func _update_centers() -> void:
	if not _any_center or not is_instance_valid(_front) or not is_instance_valid(shape):
		return
	var vp := shape.get_viewport()
	if vp == null:
		return
	var vs := vp.get_visible_rect().size
	var c_local := Vector2(float(shape.get_meta("width", 0.0)), float(shape.get_meta("height", 0.0))) * 0.5
	if shape is Line2D:
		c_local = _geom().bounds().get_center()
	var c_screen: Vector2 = shape.get_global_transform_with_canvas() * c_local
	for g in _group_list():
		if g.get_meta("needs_center", false) and g.visible and _front.is_ancestor_of(g):
			(g.material as ShaderMaterial).set_shader_parameter("u_center", c_screen / vs)

# ── horneado a textura ───────────────────────────────────────────────────────
const BAKE_DELAY_MS := 300
## Resolución máxima del horneado (px de textura por unidad del texto); con
## más zoom se dibuja en vivo.
const BAKE_MAX_SC := 4.0
var _bake_at := 0
var _baking := false
var _baked_zoom := 0.0
var _baked: Array = []   # [{group, sprite}]

func _unbake() -> void:
	if _uniforms_dirty and not _baked.is_empty():
		_update_uniforms([])
	for b in _baked:
		if is_instance_valid(b["sprite"]):
			b["sprite"].queue_free()
		if is_instance_valid(b["group"]):
			b["group"].visible = not _nested
	_baked.clear()
	_baked_zoom = 0.0

## Rect (espacio del texto) que ocupa el contenido de un grupo + su margen.
func _group_rect(g: CanvasGroup, dl) -> Rect2:
	var xf := _glyph_xform(dl)
	var r := Rect2()
	var first := true
	for p in dl._get_triangle_polys():
		for v in p["poly"]:
			var w: Vector2 = xf * v
			if first:
				r = Rect2(w, Vector2.ZERO)
				first = false
			else:
				r = r.expand(w)
	var e: Dictionary = g.get_meta("fx", {})
	var off := Vector2(float(e.get("offset_x", 0.0)), float(e.get("offset_y", 0.0)))
	if canonical(String(e.get("type", ""))) == "drop_shadow":
		r = r.merge(Rect2(r.position + off, r.size))
	var radius := maxf(float(e.get("blur", 0.0)), float(e.get("radius", 0.0)))
	if canonical(String(e.get("type", ""))) in ["3d", "bevel_emboss"]:
		radius = float(e.get("size", e.get("radius", 20.0))) + float(e.get("soften", 0.0))
	elif canonical(String(e.get("type", ""))) == "outline":
		radius = float(e.get("width", 2.0))
	if canonical(String(e.get("type", ""))) in ["outline", "drop_shadow", "blur"]:
		# rodean también el trazo de la letra (_stroke_extra)
		var mx := 0.0
		for v in _stroke_extra(dl, 1.0).values():
			mx = maxf(mx, float(v))
		radius += mx
	var bt := String(e.get("blur_type", "gaussian"))
	if bt == "radial":
		return r.grow(r.size.length() * 0.5 * radius / 50.0 + 6.0)
	if bt == "spin":
		return r.grow(r.size.length() * 0.5 + 6.0)
	return r.grow(radius * 2.0 + maxf(0.0, float(e.get("spread", 0.0))) + 4.0)

func _bake() -> void:
	if not is_instance_valid(shape) or not is_inside_tree():
		return
	var dl = _geom()
	if dl == null:
		return
	if _uniforms_dirty:
		_update_uniforms([])
	var groups: Array = _group_list().duplicate()
	if groups.is_empty():
		return
	if not _nested and maxf(0.05, shape.get_global_transform_with_canvas().get_scale().x) * 1.25 > BAKE_MAX_SC:
		# MUY cerca: la textura (máx. 4 px por unidad) se veía a escalones
		# ampliada ×5-×20; en vivo se pinta a la resolución de la pantalla
		# (y con tanto zoom hay pocos textos a la vista). ANTES de vaciar
		# _baked: si no, _unbake no reponía los grupos ni quitaba la textura.
		_unbake()
		return
	_baking = true
	var old: Array = _baked.duplicate()
	_baked.clear()
	var z := maxf(0.05, shape.get_global_transform_with_canvas().get_scale().x)
	var sc0 := clampf(z * 1.25, 1.0, BAKE_MAX_SC * (2.0 if _nested else 1.0))     # px de textura por unidad del texto
	var jobs: Array = []
	for g in groups:
		var rect := _group_rect(g, dl)
		var sc := sc0
		if _nested:   # aquí no hay versión en vivo: siempre tiene que caber
			sc = minf(sc, sqrt(6.0e6 / maxf(rect.get_area(), 1.0)))
		var px := Vector2i(ceili(rect.size.x * sc), ceili(rect.size.y * sc))
		if px.x < 2 or px.y < 2 or px.x * px.y > 4096 * 4096:
			continue
		var vp := SubViewport.new()
		vp.size = px
		var mul_pass: bool = String(g.get_meta("light_pass", "")) == "mul"
		# la pasada de sombras (multiplicar) se hornea sobre BLANCO y se pinta
		# con un sprite en multiplicar; el resto, transparente y premultiplicado
		vp.transparent_bg = not mul_pass
		if mul_pass:
			var white := Polygon2D.new()
			white.polygon = PackedVector2Array([Vector2.ZERO, Vector2(px.x, 0), Vector2(px), Vector2(0, px.y)])
			white.color = Color.WHITE
			vp.add_child(white)
		vp.disable_3d = true
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		var root := Node2D.new()
		root.transform = Transform2D(0.0, Vector2(sc, sc), 0.0, -rect.position * sc)
		vp.add_child(root)
		var cg := CanvasGroup.new()
		var m := (g.material as ShaderMaterial).duplicate() as ShaderMaterial
		var ur = m.get_shader_parameter("u_radius")
		if ur != null:
			m.set_shader_parameter("u_radius", float(ur) / maxf(_zoom, 0.0001) * sc)
		if g.has_meta("light_pass"):
			m.set_shader_parameter("u_px_per_unit", sc)
		if g.get_meta("needs_center", false):
			var cl := Vector2(float(shape.get_meta("width", 0.0)), float(shape.get_meta("height", 0.0))) * 0.5
			m.set_shader_parameter("u_center", (cl - rect.position) / rect.size)
		cg.material = m
		cg.use_mipmaps = true
		cg.fit_margin = g.fit_margin
		cg.clear_margin = g.clear_margin
		root.add_child(cg)
		for d in g.get_children():
			if d is Node2D and d.has_meta("kind"):
				var nd := Node2D.new()
				nd.set_meta("kind", d.get_meta("kind"))
				nd.set_meta("fx", d.get_meta("fx"))
				if d.has_meta("off"):
					nd.set_meta("off", d.get_meta("off"))
				nd.material = d.material
				nd.texture_repeat = d.texture_repeat
				nd.texture_filter = d.texture_filter
				nd.draw.connect(_draw_kind.bind(nd))
				cg.add_child(nd)
		add_child(vp)
		jobs.append({"group": g, "vp": vp, "rect": rect, "sc": sc})
	await RenderingServer.frame_post_draw
	for j in jobs:
		var vp: SubViewport = j["vp"]
		var g: CanvasGroup = j["group"]
		if is_instance_valid(g) and is_instance_valid(vp):
			var img := vp.get_texture().get_image()
			var tex := ImageTexture.create_from_image(img)
			var spr := Sprite2D.new()
			spr.texture = tex
			spr.centered = false
			spr.position = j["rect"].position
			spr.scale = Vector2.ONE / float(j["sc"])
			var pm := CanvasItemMaterial.new()
			pm.blend_mode = CanvasItemMaterial.BLEND_MODE_MUL if String(g.get_meta("light_pass", "")) == "mul" else CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
			spr.material = pm
			g.get_parent().add_child(spr)
			g.get_parent().move_child(spr, g.get_index())
			g.visible = false
			_baked.append({"group": g, "sprite": spr})
		if is_instance_valid(vp):
			vp.queue_free()
	for b in old:
		if is_instance_valid(b["sprite"]):
			b["sprite"].queue_free()
	_baked_zoom = z
	_baking = false

# ── ocultar el texto original (desenfoque) ──────────────────────────────────
func _visible_text_nodes() -> Array:
	var out: Array = []
	if shape is Line2D:
		# Con render de calidad, la que se ve es la de StrokeRender.
		var rr := shape.get_node_or_null("StrokeRender")
		return [rr] if rr else [shape]   # self_modulate solo apaga ese nodo
	var vrt = shape.get_node_or_null("VectorRichText")
	if vrt:
		out.append(vrt)
	else:
		var dl = shape.get_node_or_null("DisplayLabel")
		if dl:
			out.append(dl)
	return out

func _hide_label() -> void:
	if _hid_label:
		return
	if _is_curve():
		var rr := shape.get_node_or_null("StrokeRender")
		if rr:
			rr.fx_hide = true
		_hid_label = true
		return
	for n in _visible_text_nodes():
		n.set_meta("fx_prev_alpha", n.self_modulate.a)
		n.self_modulate.a = 0.0
	_hid_label = true

func _restore_label() -> void:
	if not _hid_label or not is_instance_valid(shape):
		return
	if _is_curve():
		var rr := shape.get_node_or_null("StrokeRender")
		if rr:
			rr.fx_hide = false
		_hid_label = false
		return
	for n in _visible_text_nodes():
		if n.has_meta("fx_prev_alpha"):
			n.self_modulate.a = float(n.get_meta("fx_prev_alpha"))
			n.remove_meta("fx_prev_alpha")
	_hid_label = false

# ── dibujo ──────────────────────────────────────────────────────────────────
static func _col(v, def: Color) -> Color:
	if v is Color:
		return v
	if v is String:
		return Color.from_string(v, def)
	if v is Array and v.size() >= 3:
		return Color(float(v[0]), float(v[1]), float(v[2]), float(v[3]) if v.size() > 3 else 1.0)
	return def

## Transformación de los polígonos del overlay al espacio del texto.
func _glyph_xform(dl) -> Transform2D:
	var k := float(maxi(1, dl.get_theme_font_size("font_size"))) / float(maxi(1, int(dl.get("_outline_fs"))))
	return dl.get_transform() * Transform2D(0.0, Vector2(k, k), 0.0, Vector2.ZERO)

func _text_color(dl) -> Color:
	if shape.has_meta("text_color") and shape.get_meta("text_color") is Color:
		return shape.get_meta("text_color")
	return dl.get_theme_color("font_color") if dl.has_method("get_theme_color") else Color.BLACK

func _draw_kind(d: Node2D) -> void:
	if not is_instance_valid(shape):
		return
	var dl = _geom()
	if dl == null:
		return
	var polys: Array = dl._get_triangle_polys()
	if polys.is_empty():
		return
	var e: Dictionary = d.get_meta("fx", {})
	var kind := String(d.get_meta("kind"))
	var xf := _glyph_xform(dl)
	var k := xf.get_scale().x
	match kind:
		"glyphs_offset":   # sombra: glifos desplazados (+ extensión)
			var off := Vector2(float(e.get("offset_x", 4.0)), float(e.get("offset_y", 4.0)))
			d.draw_set_transform_matrix(Transform2D(0.0, off) * xf)
			var sx := _stroke_extra(dl, k)
			if sx.is_empty():
				for p in polys:
					d.draw_colored_polygon(p["poly"], Color.WHITE)
			else:
				# la sombra es de la letra CON su trazo
				for poly in _outline_polys(d, polys, 0.0, sx):
					d.draw_colored_polygon(poly, Color.WHITE)
			var spread := float(e.get("spread", 0.0))
			if spread > 0.05:
				_stroke_all(d, dl, Color.WHITE, spread * 2.0 / k)
		"mask_alpha":
			d.draw_set_transform_matrix(xf)
			if canonical(String(e.get("type", ""))) == "outline":
				# Contorno: glifos DILATADOS `width` (offset geométrico exacto,
				# esquinas redondeadas) — sin anillos ni festones.
				# …alrededor de lo que SE VE: con trazo de letra, desde su borde
				# exterior (como el Trazo de capa de Photoshop). Antes nacía del
				# borde de la letra y el trazo lo tapaba.
				for poly in _outline_polys(d, polys, maxf(0.5, float(e.get("width", 2.0))) / k, _stroke_extra(dl, k)):
					d.draw_colored_polygon(poly, Color.WHITE)
			else:
				for p in polys:
					d.draw_colored_polygon(p["poly"], Color.WHITE)
		"mask":
			d.draw_set_transform_matrix(xf)
			for p in polys:
				d.draw_colored_polygon(p["poly"], Color(1, 0, 0, 1))
		"mask_offset":
			var off2 := Vector2.ZERO
			if d.has_meta("off"):
				off2 = d.get_meta("off")
			elif canonical(String(e.get("type", ""))) == "inner_shadow":
				off2 = Vector2(float(e.get("offset_x", 2.0)), float(e.get("offset_y", 2.0)))
			d.draw_set_transform_matrix(Transform2D(0.0, off2) * xf)
			for p in polys:
				d.draw_colored_polygon(p["poly"], Color(0, 1, 0, 1))
		"shape_glyphs":    # efectos de forma: malla ya triangulada (en caché)
			if not dl.has_method("mesh"):
				return
			var m: Dictionary = dl.mesh()
			var mi: PackedInt32Array = m["indices"]
			if mi.is_empty():
				return
			var runs2: Array = dl._effective_runs()
			var base2 := _text_color(dl)
			var mr: PackedInt32Array = m["runs"]
			var cols := PackedColorArray()
			cols.resize(mr.size())
			var last_r := -2
			var last_c := base2
			for i in mr.size():
				var ri2 := mr[i]
				if ri2 != last_r:
					last_r = ri2
					last_c = base2
					if ri2 >= 0 and ri2 < runs2.size() and runs2[ri2] is Dictionary and runs2[ri2].has("color"):
						last_c = runs2[ri2]["color"]
				cols[i] = last_c
			d.draw_set_transform_matrix(xf)
			RenderingServer.canvas_item_add_triangle_array(d.get_canvas_item(), mi, m["points"], cols)
		"glyphs_color":    # desenfoque: el texto con sus colores
			d.draw_set_transform_matrix(xf)
			var runs: Array = dl._effective_runs() if dl.has_method("_effective_runs") else []
			var base := _text_color(dl)
			for p in polys:
				var ri := int(p.get("run", 0))
				var c := base
				if ri >= 0 and ri < runs.size() and runs[ri] is Dictionary and runs[ri].has("color"):
					c = runs[ri]["color"]
				d.draw_colored_polygon(p["poly"], c)
		"outline":
			var w := maxf(0.5, float(e.get("width", 2.0)))
			_stroke_all(d, dl, _col(e.get("color"), Color.BLACK), w * 2.0 / k, xf)
		"color_overlay":
			var c2 := _col(e.get("color"), Color.RED)
			c2.a *= clampf(float(e.get("opacity", 1.0)), 0.0, 1.0)
			d.draw_set_transform_matrix(xf)
			for p in polys:
				d.draw_colored_polygon(p["poly"], c2)
		"gradient_overlay":
			_draw_gradient(d, polys, e, xf)
		"pattern_fill":
			_draw_pattern(d, polys, xf)
		"curve_letters":
			var rr := shape.get_node_or_null("StrokeRender")
			if rr:
				rr.paint_letters(d)
		"text_stroke":
			if _pat_stroke(shape):
				var grown: Array = _outline_polys(d, polys, 0.0, _stroke_extra(dl, k)).map(func(q): return {"poly": q})
				_draw_pattern(d, grown, xf, "stroke")
			else:
				_draw_text_stroke(d, dl, xf)
		"extrude":
			_draw_extrude(d, dl, polys, e, xf)

## Glifos dilatados `w` (unidades de los glifos), cacheados en el dibujante
## mientras no cambien los glifos ni el ancho.
## La caché vive en el controlador (no en el dibujante): reconstruir capas
## (arrastrar un valor) u hornear crea dibujantes nuevos y antes se recalculaba
## el offset de TODAS las letras cada vez.
var _ol_cache: Dictionary = {"w": -1.0, "src": null, "out": []}

## Medio trazo de letra por run (unidades de los glifos): {run: extra}.
## Vacío si el texto no tiene trazo visible.
func _stroke_extra(dl, k: float) -> Dictionary:
	if not dl.has_method("_effective_runs") or not dl.has_method("stroke_width"):
		return {}
	var out := {}
	var runs: Array = dl._effective_runs()
	var def_w: float = dl.stroke_width()
	var def_c: Color = dl.stroke_color() if dl.has_method("stroke_color") else Color.BLACK
	for i in maxi(1, runs.size()):
		var r: Dictionary = runs[i] if i < runs.size() and runs[i] is Dictionary else {}
		var w := float(r.get("stroke_width", def_w))
		var c: Color = r.get("stroke_color", def_c) if r.get("stroke_color", def_c) is Color else def_c
		if w > 0.001 and c.a > 0.001:
			out[i] = w * 0.5 / maxf(k, 0.000001)
	return out

func _outline_polys(_d: Node2D, polys: Array, w: float, extra: Dictionary = {}) -> Array:
	var ck := w + float(hash(extra)) * 1e-12 if not extra.is_empty() else w
	if is_equal_approx(float(_ol_cache["w"]), ck) and is_same(_ol_cache["src"], polys) and _ol_cache.get("x", {}) == extra:
		return _ol_cache["out"]
	var out: Array = []
	var w0 := w
	for p in polys:
		var src := PackedVector2Array(p["poly"])
		if src.size() < 3:
			continue
		w = w0 + float(extra.get(int(p.get("run", 0)), 0.0))
		if w <= 0.001:
			out.append(src)
			continue
		# Caché POR LETRA independiente de su posición: al escribir solo se
		# calcula el contorno de las letras nuevas (antes +6 ms por cambio).
		var origin := src[0]
		var rel: PackedVector2Array = Transform2D(0.0, -origin) * src
		var key := "%d|%.3f" % [hash(rel), w]
		var res: Array = _ol_glyphs.get(key, [])
		if not _ol_glyphs.has(key):
			res = _outline_one(rel, w)
			if _ol_glyphs.size() > 1024:
				_ol_glyphs.clear()
			_ol_glyphs[key] = res
		var back := Transform2D(0.0, origin)
		for poly in res:
			out.append(back * PackedVector2Array(poly))
	_ol_cache = {"w": ck, "src": polys, "out": out, "x": extra}
	return out

static func _largest(polys: Array) -> PackedVector2Array:
	var best := PackedVector2Array()
	var best_a := -1.0
	for g in polys:
		var a := 0.0
		var n: int = g.size()
		for i in n:
			a += g[i].cross(g[(i + 1) % n])
		if absf(a) > best_a:
			best_a = absf(a)
			best = g
	return best

## Une el hueco `hole` al contorno `outer` por los dos vértices más
## cercanos (puente de ida y vuelta): polígono simple con el hueco.
static func _bridge(outer: PackedVector2Array, hole: PackedVector2Array) -> PackedVector2Array:
	var bi := 0
	var bj := 0
	var bd := INF
	for i in outer.size():
		@warning_ignore("integer_division")
		for j in range(0, hole.size(), maxi(1, hole.size() / 48)):
			var dd := outer[i].distance_squared_to(hole[j])
			if dd < bd:
				bd = dd
				bi = i
				bj = j
	var res := PackedVector2Array()
	for i in range(bi + 1):
		res.append(outer[i])
	for k in range(hole.size() + 1):
		res.append(hole[(bj + k) % hole.size()])
	for i in range(bi, outer.size()):
		res.append(outer[i])
	return res

static var _ol_glyphs: Dictionary = {}

## Contorno (dilatación `w`) de UNA letra: exterior(es) con sus huecos unidos.
static func _outline_one(src: PackedVector2Array, w: float) -> Array:
	var out: Array = []
	var grown := Geometry2D.offset_polygon(src, w, Geometry2D.JOIN_ROUND)
	if grown.size() == 1:
		out.append(grown[0])
		return out
	# Exterior(es) + huecos (orientación contraria, p.ej. el de la "o" ya
	# encogido): cada hueco se une al exterior con un puente de ancho cero
	# para que el polígono siga siendo simple y se triangule.
	var outer_cw := Geometry2D.is_polygon_clockwise(_largest(grown))
	var outers: Array = []
	var holes: Array = []
	for g in grown:
		if g.size() < 3:
			continue
		if Geometry2D.is_polygon_clockwise(g) == outer_cw:
			outers.append(g)
		else:
			holes.append(g)
	for o in outers:
		var poly := PackedVector2Array(o)
		for h in holes:
			if Geometry2D.is_point_in_polygon(h[0], o):
				poly = _bridge(poly, h)
		out.append(poly)
	return out

func _stroke_all(d: Node2D, dl, col: Color, width_local: float, xf = null) -> void:
	if xf != null:
		d.draw_set_transform_matrix(xf)
	for s in dl._get_stroke_polys():
		for c in s.get("contours", []):
			var ring := PackedVector2Array(c)
			if ring.size() < 2:
				continue
			ring.append(ring[0])
			d.draw_polyline(ring, col, width_local, true)

func _bbox(polys: Array) -> Rect2:
	var r := Rect2()
	var first := true
	for p in polys:
		for v in p["poly"]:
			if first:
				r = Rect2(v, Vector2.ZERO)
				first = false
			else:
				r = r.expand(v)
	return r

## Textura del degradado (ángulo incluido) generada aquí y cacheada:
## GradientTexture2D se rellena en diferido y el primer dibujo salía blanco.
static var _grad_cache: Dictionary = {}

static func _gradient_texture(e: Dictionary) -> Texture2D:
	var cols = e.get("colors", [])
	var offs = e.get("offsets", [])
	var key := var_to_str([cols, offs, float(e.get("angle", 0.0))])
	if _grad_cache.has(key):
		return _grad_cache[key]
	var g := Gradient.new()
	if cols is Array and cols.size() >= 2:
		g.colors = PackedColorArray(cols.map(func(c): return _col(c, Color.BLACK)))
		g.offsets = PackedFloat32Array(offs) if offs is Array and offs.size() == cols.size() else PackedFloat32Array([0.0, 1.0])
	else:
		g.colors = PackedColorArray([Color(0.95, 0.3, 0.2), Color(0.25, 0.3, 0.95)])
	var a := deg_to_rad(float(e.get("angle", 0.0)))
	var dir := Vector2(cos(a), sin(a))
	# Proyección máxima de las esquinas: el degradado cubre toda la caja.
	var span := absf(dir.x) + absf(dir.y)
	const N := 64
	var img := Image.create(N, N, false, Image.FORMAT_RGBA8)
	for y in N:
		for x in N:
			var p := Vector2((x + 0.5) / N - 0.5, (y + 0.5) / N - 0.5)
			img.set_pixel(x, y, g.sample(clampf(p.dot(dir) / span + 0.5, 0.0, 1.0)))
	var tex := ImageTexture.create_from_image(img)
	if _grad_cache.size() > 64:
		_grad_cache.clear()
	_grad_cache[key] = tex
	return tex

## Tira de color del degradado (256×1), cacheada.
static var _ramp_cache: Dictionary = {}

static func _ramp(e: Dictionary) -> Texture2D:
	var key := var_to_str([e["colors"], e["offsets"]])
	if _ramp_cache.has(key):
		return _ramp_cache[key]
	var g := Gradient.new()
	g.offsets = PackedFloat32Array(e["offsets"])
	g.colors = PackedColorArray((e["colors"] as Array).map(func(c): return _col(c, Color.BLACK)))
	var img := Image.create(256, 1, false, Image.FORMAT_RGBA8)
	for x in 256:
		img.set_pixel(x, 0, g.sample(x / 255.0))
	var tex := ImageTexture.create_from_image(img)
	if _ramp_cache.size() > 64:
		_ramp_cache.clear()
	_ramp_cache[key] = tex
	return tex

const GRAD_SHADER := "res://script_gdscript/text/text_fill_gradient.gdshader"

func _grad_uniforms(d: Node2D, e: Dictionary) -> void:
	var m := d.material as ShaderMaterial
	if m == null:
		m = ShaderMaterial.new()
		m.shader = load(GRAD_SHADER)
		d.material = m
	m.set_shader_parameter("u_ramp", _ramp(e))
	m.set_shader_parameter("u_p0", e["p0"])
	m.set_shader_parameter("u_p1", e["p1"])
	m.set_shader_parameter("u_type", int(e.get("grad_type", 0)))

func _draw_gradient(d: Node2D, polys: Array, e: Dictionary, xf: Transform2D) -> void:
	if e.get("p0") is Vector2 and e.get("p1") is Vector2 and e.get("colors") is Array and e.get("offsets") is Array:
		var box: Rect2 = load("res://script_gdscript/text/text_gradient.gd").box_of(shape)
		var bs := box.size.max(Vector2(0.001, 0.001))
		_grad_uniforms(d, e)
		(d.material as ShaderMaterial).set_shader_parameter("u_size", bs)
		var to_uv := Transform2D(0.0, Vector2.ONE / bs, 0.0, -box.position / bs) * xf
		d.draw_set_transform_matrix(xf)
		var white := Color(1, 1, 1, clampf(float(e.get("opacity", 1.0)), 0.0, 1.0))
		for p in polys:
			d.draw_colored_polygon(p["poly"], white, to_uv * (p["poly"] as PackedVector2Array))
		return
	var tex := _gradient_texture(e)
	var bb := _bbox(polys)
	var op := clampf(float(e.get("opacity", 1.0)), 0.0, 1.0)
	d.draw_set_transform_matrix(xf)
	for p in polys:
		var pts: PackedVector2Array = p["poly"]
		var uvs := PackedVector2Array()
		uvs.resize(pts.size())
		for i in pts.size():
			uvs[i] = (pts[i] - bb.position) / Vector2(maxf(bb.size.x, 0.001), maxf(bb.size.y, 0.001))
		d.draw_colored_polygon(pts, Color(1, 1, 1, op), uvs, tex)

## Trazo del texto (con sus colores y grosores por tramo), como lo dibuja la
## etiqueta (world_text_label.gd): en el espacio del contorno, ancho completo,
## detrás del relleno.
func _draw_text_stroke(d: Node2D, dl, xf: Transform2D) -> void:
	var runs: Array = dl._effective_runs() if dl.has_method("_effective_runs") else []
	var base_scale := float(dl.get("_outline_fs")) / float(maxi(1, int(dl.get("base_font_size"))))
	var def_sw: float = dl.stroke_width() * base_scale
	var def_sc: Color = dl.stroke_color()
	d.draw_set_transform_matrix(xf)
	for st in dl._get_stroke_polys():
		var ri: int = int(st.get("run", 0))
		var sw := def_sw
		var sc := def_sc
		if ri >= 0 and ri < runs.size() and runs[ri] is Dictionary:
			if runs[ri].has("stroke_width"):
				sw = float(runs[ri]["stroke_width"]) * base_scale
			if runs[ri].has("stroke_color"):
				sc = runs[ri]["stroke_color"]
		if sw <= 0.001 or sc.a <= 0.001:
			continue
		for c in st.get("contours", []):
			var ring := PackedVector2Array(c)
			if ring.size() < 2:
				continue
			if not ring[0].is_equal_approx(ring[-1]):
				ring.append(ring[0])
			d.draw_polyline(ring, sc, sw, true)

## Patrón en las letras: misma colocación del mosaico que en una figura
## (escala, giro, desplazamiento en el espacio del objeto: patterns.gd).
func _draw_pattern(d: Node2D, polys: Array, xf: Transform2D, slot: String = "fill") -> void:
	var f := _Pat.fill_of(shape, slot)
	if f.is_empty():
		return
	var def := _Pat.get_def(String(f["id"]))
	if def.is_empty():
		return
	var tex := _Pat.texture(String(f["id"]), _Pat.view_scale(d) * maxf(float(f.get("scale", 1.0)), 0.001))
	if tex == null:
		return
	var inv := _Pat.tile_xform(f).affine_inverse()
	var t := _Pat.tile_size(def)
	var col := Color(1, 1, 1, clampf(float(f.get("opacity", 1.0)), 0.0, 1.0))
	d.draw_set_transform_matrix(Transform2D.IDENTITY)
	for p in polys:
		var pts: PackedVector2Array = xf * (p["poly"] as PackedVector2Array)
		if pts.size() < 3:
			continue
		var tp: PackedVector2Array = inv * pts
		var uvs := PackedVector2Array()
		uvs.resize(tp.size())
		for i in tp.size():
			uvs[i] = tp[i] / t
		d.draw_colored_polygon(pts, col, uvs, tex)

## Extrusión 3D: malla con paredes iluminadas y degradado de profundidad
## (script_gdscript/shapes/fx_extrude.gd). Antes: copias oscuras apiladas,
## que se veían como una sombra. La malla se cachea por glifos + parámetros.
func _draw_extrude(d: Node2D, dl, polys: Array, e: Dictionary, xf: Transform2D) -> void:
	var key := [polys, var_to_str(e), xf]
	# (get_meta con defecto null avisa si falta: se comprueba con has_meta)
	var cached = d.get_meta("mesh_key") if d.has_meta("mesh_key") else null
	var mesh: ArrayMesh = d.get_meta("mesh") if cached != null and d.has_meta("mesh") and is_same(cached[0], polys) and cached[1] == key[1] and (cached[2] as Transform2D).is_equal_approx(xf) else null
	if mesh == null:
		var contours: Array = []
		for st in dl._get_stroke_polys():
			for c in st.get("contours", []):
				contours.append(xf * PackedVector2Array(c))
		var caps: Array = []
		for p in polys:
			caps.append(xf * PackedVector2Array(p["poly"]))
		mesh = load("res://script_gdscript/shapes/fx_extrude.gd").build(contours, caps, e, _text_color(dl))
		d.set_meta("mesh", mesh)
		d.set_meta("mesh_key", key)
	if mesh:
		d.draw_set_transform_matrix(Transform2D())
		d.draw_mesh(mesh, null)
