# =============================================================================
# RUTA: res://script_gdscript/shapes/group_look.gd
# EFECTOS DE APARIENCIA de GRUPOS e IMÁGENES dentro del pase de filtros
# (filter_fx_look.gdshaderinc). Antes solo existían la sombra y el contorno
# (layer_fx.gd): desenfoque, superposiciones, brillo y sombra interior, 3D,
# bisel y extrusión se guardaban y no se veían en un grupo (p. ej. una fusión
# 3D con texto en curva, patrón y máscara).
# Solo con sombra o contorno sigue layer_fx.gd (vectorial y sin pase extra).
# =============================================================================
extends RefCounted

const FxLight = preload("res://script_gdscript/shapes/fx_light.gd")
## Tipo -> código del shader. El código es también el orden en que se aplican.
const OPS := {"blur": 40, "hatch": 41, "color_overlay": 42, "gradient_overlay": 43, "inner_glow": 44,
	"inner_shadow": 45, "3d": 46, "bevel_emboss": 46, "extrusion": 47, "outline": 48, "drop_shadow": 49}

static func _layer_fx() -> GDScript:
	return load("res://script_gdscript/shapes/layer_fx.gd")

static func _list(s: Node) -> Array:
	var raw = s.get_meta("effects", []) if s.has_meta("effects") else []
	if not (raw is Array) or (raw as Array).is_empty() or not _layer_fx().handles(s):
		return []
	return FxLight.migrate_list(raw).filter(func(e) -> bool:
		return e is Dictionary and bool(e.get("enabled", true)) and OPS.has(FxLight.canonical(String(e.get("type", "")))))

## Efectos de `s` que dibuja el pase de filtros ([] = ninguno: los de siempre).
static func effects(s: Node) -> Array:
	var l := _list(s)
	var take := false
	for e in l:
		match FxLight.canonical(String(e["type"])):
			"outline":
				pass
			"drop_shadow":
				# un grupo de render no se pinta dentro de otro: con filtro, su
				# sombra la dibuja el mismo pase
				var ff := load("res://script_gdscript/shapes/filter_fx.gd")
				take = take or not ff.enabled_filters(s).is_empty() or not ff.get_custom(s).is_empty()
			"hatch":
				take = take or raster_hatch(s)
			_:
				take = true
	if not take:
		return []
	return l.filter(func(e) -> bool: return FxLight.canonical(String(e["type"])) != "hatch" or raster_hatch(s))

## Tramado de un grupo con textos: sus letras no se cortan en franjas una a una.
static func raster_hatch(g: Node) -> bool:
	for c in g.find_children("*", "Node2D", true, false):
		if c.has_meta("brush_ref") or String(c.get_meta("shape_type", "")).begins_with("text"):
			return true
	return false

static func _col(e: Dictionary, k: String, def: Color, mul := 1.0) -> Vector4:
	var c: Color = FxLight._col(e.get(k), def)
	return Vector4(c.r, c.g, c.b, clampf(c.a * mul, 0.0, 1.0))

## {ops: [{op, a, b, margin}], lights: PackedVector4Array, grad: Texture2D}
static func pack(fx: Array, node: CanvasItem) -> Dictionary:
	var ops: Array = []
	var lights := PackedVector4Array()
	var grad: Texture2D = null
	for e in fx:
		var t := FxLight.canonical(String(e["type"]))
		var f := func(k: String, d: float) -> float: return float(e.get(k, d))
		var off := Vector2(f.call("offset_x", 0.0), f.call("offset_y", 0.0))
		var o := {"op": OPS[t], "a": Vector4.ZERO, "margin": 0.0}
		match t:
			"blur":
				var r: float = maxf(0.0, f.call("radius", 5.0))
				var ty := maxi(0, ["gaussian", "motion", "radial", "spin"].find(String(e.get("blur_type", "gaussian"))))
				o["a"] = Vector4(r, 1.0 if bool(e.get("preserve_alpha", false)) else 0.0, ty, deg_to_rad(f.call("angle", 0.0)))
				o["margin"] = r * 1.7 if ty < 2 else 160.0
			"hatch":
				o["a"] = Vector4(f.call("spacing", 6.0), deg_to_rad(f.call("angle", 45.0)), f.call("thickness", 1.5), 0.0)
			"color_overlay":
				o["a"] = Vector4(clampf(f.call("opacity", 1.0), 0.0, 1.0), 0, 0, 0)
				o["b"] = _col(e, "color", Color.RED)
			"gradient_overlay":
				o["a"] = Vector4(clampf(f.call("opacity", 1.0), 0.0, 1.0), 0, 0, 0)
				grad = load("res://script_gdscript/text/text_fx.gd")._gradient_texture(e)
			"inner_glow":
				var r: float = maxf(0.5, f.call("radius", 8.0))
				o["a"] = Vector4(0, 0, r, 2.0)
				o["b"] = _col(e, "color", Color.WHITE, clampf(f.call("opacity", 1.0), 0.0, 1.0))
				o["margin"] = r * 1.7
			"inner_shadow":
				var r: float = maxf(0.5, f.call("blur", 4.0))
				var sp: float = maxf(0.0, f.call("spread", 0.0))
				o["a"] = Vector4(off.x, off.y, r + sp, 1.0 + 2.0 * sp / (r + sp))
				o["b"] = _col(e, "color", Color(0, 0, 0, 0.5))
				o["margin"] = (r + sp) * 1.7 + off.length()
			"3d", "bevel_emboss":
				if lights.size() >= 12:
					continue
				o["a"] = Vector4(lights.size(), 0, 0, 0)
				lights.append_array(_light(e, node))
				o["margin"] = (float(e.get("size", e.get("radius", 20.0))) + f.call("soften", 0.0)) * 1.7
			"extrusion":
				o["a"] = Vector4(maxf(0.0, f.call("depth", 8.0)), deg_to_rad(f.call("angle", 45.0)),
					clampf(f.call("highlight", 70.0) / 100.0, 0.0, 1.0), clampf(f.call("shadow", 60.0) / 100.0, 0.0, 1.0))
				o["margin"] = o["a"].x
			"outline":
				var w: float = maxf(0.0, f.call("width", 2.0))
				if w < 0.01:
					continue
				o["a"] = Vector4(w, 0, 0, 0)
				o["b"] = _col(e, "color", Color.BLACK)
				o["margin"] = w
			"drop_shadow":
				var r: float = maxf(0.0, f.call("blur", 6.0))
				var sp: float = maxf(0.0, f.call("spread", 0.0))
				o["a"] = Vector4(off.x, off.y, r, sp)
				o["b"] = _col(e, "color", Color(0, 0, 0, 0.4))
				o["margin"] = (r + sp) * 1.7 + off.length()
		ops.append(o)
	ops.sort_custom(func(p, q) -> bool: return int(p["op"]) < int(q["op"]))
	while lights.size() < 12:
		lights.append(Vector4.ZERO)
	return {"ops": ops, "lights": lights, "grad": grad}

## Los mismos valores que en figuras y textos (FxLight.set_uniforms), en 6 vec4.
static func _light(e: Dictionary, node: CanvasItem) -> Array:
	var m := ShaderMaterial.new()
	FxLight.set_uniforms(m, node, e)
	var g := func(k: String, d: Variant) -> Variant:
		var v = m.get_shader_parameter(k)
		return d if v == null else v
	var d: Dictionary = FxLight.BEVEL if FxLight.canonical(String(e["type"])) == "bevel_emboss" else FxLight.LIGHT_3D
	var ang: Array = FxLight.angles(node, e, d)
	var L: Vector3 = FxLight.light_dir(null, ang[0], ang[1])   # el pase mide en la pantalla
	var c := func(k: String, w: float) -> Vector4:
		var q: Color = g.call(k, Color.WHITE)
		return Vector4(q.r, q.g, q.b, w)
	return [Vector4(L.x, L.y, L.z, float(g.call("u_mode", 0))),
		Vector4(g.call("u_size", 20.0), g.call("u_relief", 12.0), g.call("u_soften", 0.0), g.call("u_fx_opacity", 1.0)),
		Vector4(g.call("u_diffuse", 1.0), g.call("u_specular", 0.0), g.call("u_shininess", 0.6), g.call("u_ambient", 0.0)),
		c.call("u_light_color", float(g.call("u_hi_opacity", 1.0))),
		c.call("u_specular_color", float(g.call("u_sh_opacity", 1.0))),
		c.call("u_ambient_color", float(int(g.call("u_profile", 0)) + 8 * int(g.call("u_style", 0))))]
