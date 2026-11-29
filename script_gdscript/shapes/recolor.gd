# =============================================================================
# RUTA: res://script_gdscript/shapes/recolor.gd
# RECOLOREAR ILUSTRACIÓN (como Illustrator): todos los colores de una
# selección (rellenos, bordes, degradados, trazos de pincel, textos y efectos
# con color, también dentro de grupos) se listan y se cambian A LA VEZ:
#   · uno por otro (mapa color → color);
#   · o todos con tono / saturación / luminosidad (armonía que se conserva).
# =============================================================================
extends RefCounted

const PROPS := ["fill_color", "stroke_color", "default_color"]

## Objetos coloreables bajo `nodes` (los grupos se recorren).
static func leaves(nodes: Array) -> Array:
	var out: Array = []
	for n in nodes:
		_walk(n, out)
	return out

static func _walk(n: Node, out: Array) -> void:
	if not is_instance_valid(n):
		return
	var colored := false
	for p in PROPS:
		if p in n:
			colored = true
	if n.has_meta("text_color") or n.has_meta("shape_type") and String(n.get_meta("shape_type")).begins_with("text"):
		colored = true
	if colored:
		out.append(n)
	if String(n.get_meta("shape_type", "")) == "group" or (n is Node2D and not colored):
		for c in n.get_children():
			if c is Node2D:
				_walk(c, out)

static func _key(c: Color) -> String:
	return Color(c.r, c.g, c.b).to_html(false)

## Colores únicos (sin alfa) con cuántas veces aparecen, de más a menos.
static func colors(nodes: Array) -> Array:
	var count := {}
	var sample := {}
	for n in leaves(nodes):
		for c in _colors_of(n):
			var k := _key(c)
			count[k] = int(count.get(k, 0)) + 1
			sample[k] = Color(c.r, c.g, c.b)
	var keys := count.keys()
	keys.sort_custom(func(a, b) -> bool: return int(count[a]) > int(count[b]))
	var out: Array = []
	for k in keys:
		out.append({"color": sample[k], "count": count[k]})
	return out

static func _colors_of(n: Node) -> Array:
	var out: Array = []
	for p in PROPS:
		if p in n and n.get(p) is Color and (n.get(p) as Color).a > 0.0:
			if p == "stroke_color" and "stroke_width" in n and float(n.get("stroke_width")) <= 0.0:
				continue
			out.append(n.get(p))
	for gk in ["fill_gradient", "stroke_gradient"]:
		if gk in n and n.get(gk) is Gradient:
			var g: Gradient = n.get(gk)
			for i in g.get_point_count():
				out.append(g.get_color(i))
	if n.has_meta("text_color") and n.get_meta("text_color") is Color:
		out.append(n.get_meta("text_color"))
	return out

## Color nuevo para `c` según el mapa (por color sin alfa) y el ajuste hsl.
static func map_color(c: Color, mapping: Dictionary, adjust: Dictionary) -> Color:
	var k := _key(c)
	var out := c
	if mapping.has(k):
		var m: Color = mapping[k]
		out = Color(m.r, m.g, m.b, c.a)
	var dh := float(adjust.get("hue", 0.0)) / 360.0
	var ds := float(adjust.get("saturation", 0.0)) / 100.0
	var dl := float(adjust.get("lightness", 0.0)) / 100.0
	if dh != 0.0 or ds != 0.0 or dl != 0.0:
		var h := fposmod(out.h + dh, 1.0)
		var s := clampf(out.s * (1.0 + ds), 0.0, 1.0)
		var v := clampf(out.v + dl * (1.0 - out.v if dl > 0.0 else out.v), 0.0, 1.0)
		out = Color.from_hsv(h, s, v, out.a)
	return out

## Cambios a hacer: [[nodo, propiedad, valor_nuevo]…] (los gradientes como
## copia nueva; text_color como meta "@text_color").
static func plan(nodes: Array, mapping: Dictionary, adjust: Dictionary) -> Array:
	var out: Array = []
	for n in leaves(nodes):
		for p in PROPS:
			if p in n and n.get(p) is Color:
				var c: Color = n.get(p)
				var nc := map_color(c, mapping, adjust)
				if not nc.is_equal_approx(c):
					out.append([n, p, nc])
		for gk in ["fill_gradient", "stroke_gradient"]:
			if gk in n and n.get(gk) is Gradient:
				var g: Gradient = (n.get(gk) as Gradient).duplicate()
				var changed := false
				for i in g.get_point_count():
					var nc2 := map_color(g.get_color(i), mapping, adjust)
					if not nc2.is_equal_approx(g.get_color(i)):
						g.set_color(i, nc2)
						changed = true
				if changed:
					out.append([n, gk, g])
		if n.has_meta("text_color") and n.get_meta("text_color") is Color:
			var tc: Color = n.get_meta("text_color")
			var ntc := map_color(tc, mapping, adjust)
			if not ntc.is_equal_approx(tc):
				out.append([n, "@text_color", ntc])
	return out
