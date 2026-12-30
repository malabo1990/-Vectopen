# =============================================================================
# RUTA: res://script_gdscript/system/export_raster.gd
# LO QUE EL VECTOR NO SABE EXPRESAR, COMO IMAGEN EN SU SITIO.
# SVG, PDF y EPS no tienen shaders, filtros, 3D, malla de degradado ni casi
# ningún efecto: antes desaparecían del archivo con un simple aviso. Ahora
# prepare() dibuja SOLO esos objetos (fondo transparente, a la resolución
# elegida) y vector_export.collect(…, raster) los coloca en su orden; el
# resto del documento sigue siendo vectorial.
#
# prepare() → {id de instancia: {image, rect, mode[, clip]}}
#   · full  — la imagen sustituye al objeto.
#   · under — la imagen (sombra) va detrás y el objeto sigue en vectorial.
#   · flat  — la imagen lleva también lo que hay debajo (EPS no tiene
#             transparencia; el cristal desenfoca el fondo).
# Todos los objetos se dibujan a la vez, en unos pocos fotogramas.
# Sin nada que rasterizar no cuesta ni un fotograma.
# =============================================================================
extends RefCounted

const VE = preload("res://script_gdscript/system/vector_export.gd")
const PathFxR = preload("res://script_gdscript/shapes/path_fx.gd")
const Blend = preload("res://script_gdscript/shapes/blend_modes.gd")
const VLight = preload("res://script_gdscript/shapes/vector_light.gd")
const MAX_SIDE := 8192.0
const MAX_BATCH_PX := 24_000_000.0   # ~96 MB de imagen a la vez
## Escala por defecto: 288 ppp en imprenta, 192 en pantalla.
const DEFAULT_SCALE := {"SVG": 2.0, "PDF": 3.0, "EPS": 3.0}

const UNPREMUL := """shader_type canvas_item;
render_mode blend_disabled, unshaded;
void fragment() {
	vec4 t = textureLod(TEXTURE, UV, 0.0);
	COLOR = t.a > 0.0 ? vec4(min(t.rgb / t.a, vec3(1.0)), t.a) : vec4(0.0);
}
"""

## settings: embed_effects (true), effects_scale (px por px; 0 = automático).
static func prepare(ab: Node2D, only: Array, fmt: String, settings: Dictionary = {}) -> Dictionary:
	var out := {}
	if not bool(settings.get("embed_effects", true)) or not is_instance_valid(ab) or not ab.is_inside_tree() \
			or DisplayServer.get_name() == "headless":
		return out
	if ab.has_method("wake_now"):
		ab.wake_now()
	var jobs: Array = []
	for n in (only if not only.is_empty() else ab.get_children()):
		if is_instance_valid(n):
			_plan(n, ab, fmt, jobs)
	if jobs.is_empty():
		return out
	var k := float(settings.get("effects_scale", 0.0))
	if k <= 0.0:
		k = float(DEFAULT_SCALE.get(fmt, 2.0))
	var page := Rect2(Vector2.ZERO, ab.artboard_size).grow(float(ab.get("bleed")) if "bleed" in ab else 0.0)
	var i := 0
	while i < jobs.size():
		var batch: Array = []
		var px := 0.0
		while i < jobs.size() and (batch.is_empty() or px < MAX_BATCH_PX):
			var j: Dictionary = jobs[i]
			i += 1
			var r := _extent(j["node"], ab)
			if only.is_empty():
				r = r.intersection(page)
			if not r.has_area():
				out[j["id"]] = {"image": null, "mode": j["mode"]}
				continue
			r = Rect2(r.position.floor(), Vector2.ZERO).expand(r.end.ceil())
			j["rect"] = r
			j["k"] = minf(k, MAX_SIDE / maxf(r.size.x, r.size.y))
			px += r.get_area() * j["k"] * j["k"]
			batch.append(j)
		await _render(ab, batch, out)
		if not is_instance_valid(ab) or not ab.is_inside_tree():
			return out
	return out

# ── qué hay que rasterizar ───────────────────────────────────────────────────
static func _plan(n: Node, ab: Node2D, fmt: String, jobs: Array) -> void:
	if not (n is Node2D) or not (n as Node2D).visible or String(n.name) in VE.SKIP or n is SubViewport \
			or n.has_meta("export_slice") or n.is_in_group(VLight.GROUP):
		return
	if n.has_meta(&"_vectopen_internal") and not n.has_meta(&"_blend_step"):
		return
	if n.has_method("step_node") and not (fmt == "EPS" and _translucent(n)):
		return   # pasos de una Fusión: el exportador los saca uno a uno
	var mode := mode_for(n, fmt)
	if mode != "":
		var j := {"node": n, "id": n.get_instance_id(), "mode": mode}
		if mode == "flat" and fmt != "EPS":   # cristal: solo dentro de su contorno
			var subs: Array = []
			for it in VE.collect(ab, true, [n])["items"]:
				if it["t"] == "path" and not it.has("is_stroke"):
					subs.append_array(it["subs"])
			if not subs.is_empty():
				j["clip"] = {"subs": subs}
		jobs.append(j)
		if mode != "under":
			return
	if n.has_method("get_source_shapes"):
		return
	for c in n.get_children():
		_plan(c, ab, fmt, jobs)

## "" = se puede escribir en vectorial.
static func mode_for(n: Node, fmt: String) -> String:
	if fmt == "EPS" and _translucent(n):
		return "flat"
	var full := false
	if n is VectorModel3D or n.has_meta("fill_mesh") or n.has_meta("brush_texture"):
		full = true
	elif n is Line2D and (n as Line2D).gradient != null:
		full = true
	elif n.get_meta("custom_shader", {}) is Dictionary and not (n.get_meta("custom_shader", {}) as Dictionary).is_empty():
		full = true
	elif (n as CanvasItem).material is ShaderMaterial and not Blend.is_blend_material(n):
		full = true
	elif not _gray(n.modulate) or not _gray(n.self_modulate):
		full = true   # teñido
	elif n.get_children().any(func(c) -> bool: return c.has_meta("_isfx_prev_alpha")):
		full = true   # imagen deformada por los efectos de su grupo
	var glass := false
	var raw: Variant = n.get_meta("filters", [])
	if raw is Array:
		for f in raw:
			if f is Dictionary and bool(f.get("enabled", true)):
				if String(f.get("type", "")) == "glass":
					glass = true
				else:
					full = true
	if glass:
		return "flat"
	var shadow := false
	if load("res://script_gdscript/shapes/group_look.gd").effects(n).any(func(e) -> bool: return String(e.get("type", "")) == "Hatch"):
		full = true   # tramado de un grupo con textos: solo existe en la imagen
	for fx in VE.effects_of(n):
		var t := String(fx.get("type", ""))
		if t == "Drop Shadow":
			shadow = true
		elif not PathFxR.is_shape_fx(t):
			full = true
	if full:
		return "full"
	if not shadow:
		return ""
	var is_text := String(n.get_meta("shape_type", "")).begins_with("text")
	if fmt == "SVG" and (is_text or n is VectorShape or n is Path2D) \
			and not (n.has_method("has_gradient_fill") and n.has_gradient_fill() and not (n.fill_gradient_type in [0, 1])):
		return ""   # filtro SVG
	return "under" if _solid(n) else "full"

static func _gray(c: Color) -> bool:
	return c.r > 0.998 and c.g > 0.998 and c.b > 0.998

static func _bin(a: float) -> bool:
	return a < 0.002 or a > 0.998

## ¿Todo lo que pinta es opaco? (entonces la imagen de la sombra puede llevar
## el objeto debajo sin que se note).
static func _solid(n: Node) -> bool:
	if n.has_method("step_node"):
		return n.is_solid()
	if n is CanvasItem and (not _bin(n.modulate.a) or not _bin(n.self_modulate.a)):
		return false
	if n is Sprite2D:
		return n.texture != null and n.texture.get_image() != null and n.texture.get_image().detect_alpha() == Image.ALPHA_NONE
	if String(n.get_meta("blend_mode", "normal")) != "normal" or n.has_meta("fill_pattern") or n.has_meta("stroke_pattern"):
		return false
	for k in ["fill_color", "stroke_color", "default_color"]:
		if k in n and n.get(k) is Color and not _bin((n.get(k) as Color).a):
			return false
	for k in ["fill_gradient", "stroke_gradient"]:
		if k in n and n.get(k) is Gradient:
			for c in (n.get(k) as Gradient).colors:
				if c.a < 0.998:
					return false
	if n.get_meta("text_color", Color.BLACK) is Color and not _bin((n.get_meta("text_color", Color.BLACK) as Color).a):
		return false
	for c in n.get_children():
		if c is Node2D and not (String(c.name) in VE.SKIP) and not _solid(c):
			return false
	return true

## EPS no tiene transparencia ni patrones ni modos de fusión: eso se aplana.
static func _translucent(n: Node) -> bool:
	if String(n.get_meta("blend_mode", "normal")) != "normal" or not _bin(n.modulate.a) or not VE.effects_of(n).filter(
			func(fx) -> bool: return not PathFxR.is_shape_fx(String(fx.get("type", "")))).is_empty():
		return true
	if n.has_meta("fill_pattern") or n.has_meta("stroke_pattern") or n is VectorModel3D or n.has_meta("custom_shader") \
			or not (n.get_meta("filters", []) as Array).is_empty() or n.has_meta("fill_mesh"):
		return true
	return not n.get_children().any(func(c) -> bool: return c is Node2D and not (String(c.name) in VE.SKIP)) and not _solid(n)

## Caja del objeto en la página con sitio para sus efectos. Generosa: luego
## se recorta a lo que se haya pintado.
static func _extent(n: Node2D, ab: Node2D) -> Rect2:
	var r: Rect2 = VE.bounds(VE.collect(ab, true, [n]))
	if not r.has_area():
		return r
	return r.grow(_margin(n) * maxf((ab.get_global_transform().affine_inverse() * n.global_transform).get_scale().length() * 0.7072, 0.01) + 4.0)

static func _margin(n: Node) -> float:
	var m := 0.0
	var lists: Array = VE.effects_of(n)
	if n.get_meta("filters", []) is Array:
		lists = lists + (n.get_meta("filters", []) as Array)
	for fx in lists:
		if not (fx is Dictionary):
			continue
		var s := 0.0
		for k in fx:
			if (fx[k] is float or fx[k] is int) and not (String(k) in ["opacity", "angle", "seed", "intensity", "tint", "saturation", "altitude", "mix", "scale"]):
				s += absf(float(fx[k])) * (3.0 if String(k) in ["blur", "radius", "softness"] else 1.0)
			elif fx[k] is Vector2:
				s += (fx[k] as Vector2).length()
		m = maxf(m, minf(s, 600.0))
	for c in n.get_children():
		if c is Node2D and not (String(c.name) in VE.SKIP):
			m = maxf(m, _margin(c))
	return m

# ── dibujar ──────────────────────────────────────────────────────────────────
static func _render(ab: Node2D, batch: Array, out: Dictionary) -> void:
	if batch.is_empty():
		return
	var host := Node.new()
	host.name = "_ExportRaster"
	var vps: Array = []
	for j in batch:
		var flat: bool = j["mode"] == "flat"
		var vp := SubViewport.new()
		var r: Rect2 = j["rect"]
		vp.size = Vector2i((r.size * float(j["k"])).round()).max(Vector2i.ONE)
		vp.transparent_bg = not flat
		smooth(vp)
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		var root := Node2D.new()
		root.scale = Vector2(j["k"], j["k"])
		root.position = -r.position * float(j["k"])
		if flat:
			_backdrop(ab, j["node"], root)
		else:
			add_copy(root, j["node"], ab, true)
		vp.add_child(root)
		host.add_child(vp)
		vps.append(vp)
		if flat:
			# el objeto solo, a baja resolución: dice qué trozo recortar
			var probe := SubViewport.new()
			probe.size = Vector2i(r.size.round()).max(Vector2i.ONE)
			probe.transparent_bg = true
			probe.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			var solo := Node2D.new()
			solo.position = -r.position
			add_copy(solo, j["node"], ab, true)
			probe.add_child(solo)
			host.add_child(probe)
			j["probe"] = probe
	ab.add_child(host)
	for vp in host.get_children():
		load("res://script_gdscript/shapes/nested_masks.gd").refresh_under(vp.get_child(0), vp)
	var tree := ab.get_tree()
	for i in 4:   # texto nativo, capas de efectos y 3D necesitan más de uno
		await tree.process_frame
		if not is_instance_valid(host):
			return
		if i == 0:
			sharpen(host)
	var imgs: Array = await straight_images(host, vps, tree)
	for i in batch.size():
		if i >= imgs.size():
			break
		var j: Dictionary = batch[i]
		var img: Image = imgs[i]
		var res := {"image": null, "rect": j["rect"], "mode": j["mode"]}
		if img and not img.is_empty():
			var used := img.get_used_rect()
			if j.has("probe"):
				var u: Rect2i = (j["probe"] as SubViewport).get_texture().get_image().get_used_rect().grow(1)
				var k: float = j["k"]
				used = Rect2i(Rect2(Vector2(u.position) * k, Vector2(u.size) * k)).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
			if used.has_area():
				res["image"] = img if used.size == img.get_size() else img.get_region(used)
				res["rect"] = Rect2(j["rect"].position + Vector2(used.position) / float(j["k"]), Vector2(used.size) / float(j["k"]))
		if j.has("clip"):
			res["clip"] = j["clip"]
		out[j["id"]] = res
	if is_instance_valid(host):
		host.queue_free()

## Copia de `n` bajo `root` (coordenadas de la página). `bare`: sin su modo de
## fusión (lo aplica el archivo exportado).
static func add_copy(root: Node2D, n: Node2D, ab: Node2D, bare: bool = false) -> void:
	var Ser = load("res://scripts/canvas/canvas_serializer.gd")
	var e: Dictionary = Ser._serialize_element(n)
	if e.is_empty():
		return
	if bare:
		e.erase("blend_mode")
	var holder := Node2D.new()
	var p := n.get_parent()
	if p is Node2D and p != ab:
		holder.transform = ab.get_global_transform().affine_inverse() * (p as Node2D).get_global_transform()
	root.add_child(holder)
	Ser.instantiate_elements(holder, [e])

## La página hasta `n` incluido, con su fondo.
static func _backdrop(ab: Node2D, n: Node2D, root: Node2D) -> void:
	var bg := ColorRect.new()
	bg.color = Color.WHITE.blend(ab.fill_color) if "fill_color" in ab else Color.WHITE
	bg.position = Vector2(-20000, -20000)
	bg.size = Vector2(80000, 80000)
	root.add_child(bg)
	load("res://script_gdscript/shapes/master_pages.gd").attach_to_copy(ab, root)
	var chain: Array = []
	var cur: Node = n
	while cur and cur != ab:
		chain.push_front(cur)
		cur = cur.get_parent()
	for c: Node in chain:
		for s in c.get_parent().get_children():
			if s == c:
				break
			if s is Node2D and s.visible and not s.has_meta(&"_vectopen_internal") and not (String(s.name) in VE.SKIP) and s.name != "_MasterLayer":
				add_copy(root, s, ab)
	add_copy(root, n, ab)

## VAL-25: nitidez del texto a la escala de la imagen, no a la del lienzo.
static func sharpen(root: Node) -> void:
	for lb in root.find_children("DisplayLabel", "", true, false):
		if lb.has_method("_sync_vrt_oversampling"):
			lb._sync_vrt_oversampling()

## SUAVIZADO de bordes de una imagen exportada (antes no llevaba ninguno: líneas
## y curvas salían dentadas en PNG, JPG y WebP). Con Vulkan / Metal / D3D12, el
## de la tarjeta gráfica, con menos muestras cuanto más grande es la imagen (la
## memoria se multiplica por ellas).
static func smooth(vp: SubViewport) -> void:
	var px := vp.size.x * vp.size.y
	vp.msaa_2d = Viewport.MSAA_8X if px <= 8_300_000 else (Viewport.MSAA_4X if px <= 25_000_000 \
		else (Viewport.MSAA_2X if px <= 50_000_000 else Viewport.MSAA_DISABLED))

## Con OpenGL (web y equipos antiguos) no existe ese suavizado en 2D: la imagen
## se dibuja al doble y se reduce. 1 ó 2.
static func oversample(size: Vector2) -> int:
	if RenderingServer.get_current_rendering_method() != "gl_compatibility":
		return 1
	return 2 if maxf(size.x, size.y) <= 4096.0 and size.x * size.y <= 9_000_000.0 else 1

## Imágenes de `vps`. Un SubViewport transparente guarda el color MULTIPLICADO
## por el alfa: sombras, desenfoques y bordes salían oscurecidos al ponerlos
## sobre otro fondo. Una segunda pasada en la GPU lo deshace.
## `ss`: los `vps` están dibujados `ss` veces más grandes; se reducen aquí.
static func straight_images(host: Node, vps: Array, tree: SceneTree, ss := 1) -> Array:
	var src: Array = []
	var mat: ShaderMaterial = null
	for vp: SubViewport in vps:
		if not vp.transparent_bg:
			src.append(vp)
			continue
		if mat == null:
			mat = ShaderMaterial.new()
			mat.shader = Shader.new()
			mat.shader.code = UNPREMUL
		var v2 := SubViewport.new()
		@warning_ignore("integer_division")
		v2.size = vp.size / ss
		v2.transparent_bg = true
		v2.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		var tr := TextureRect.new()
		tr.texture = vp.get_texture()
		# (al reducir a la mitad, la muestra lineal cae justo entre 4 puntos: su media)
		tr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR if ss > 1 else CanvasItem.TEXTURE_FILTER_NEAREST
		tr.material = mat
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.size = v2.size
		v2.add_child(tr)
		host.add_child(v2)
		src.append(v2)
	if mat != null:
		for i in 2:
			await tree.process_frame
			if not is_instance_valid(host):
				return []
	return src.map(func(v: SubViewport) -> Image: return v.get_texture().get_image())
