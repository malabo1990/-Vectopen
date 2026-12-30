# =============================================================================
# RUTA: res://script_gdscript/shapes/art_engine.gd
# MOTOR DE ARTE PROCEDURAL (0.3.3). Separado de los patrones (patterns.gd):
# generadores matemáticos con SEMILLA — mismos ajustes, mismo dibujo —, sin IA
# generativa. Cada familia, en su archivo de shapes/art/.
#
#   · GENERATORS: catálogo por categorías con sus ajustes (solo los que usa).
#   · `build(id, params, size)` → capas de geometría (función pura: el panel la
#     llama desde un hilo). Capa: {ink, color, fill, stroke, width, closed,
#     nonzero, multiply, parts: [nodos de Curve2D]…}.
#   · Los objetos del lienzo los hace art_object.gd.
# =============================================================================
extends RefCounted

const L = preload("res://script_gdscript/shapes/art/art_lib.gd")
const Dots = preload("res://script_gdscript/shapes/art/art_dots.gd")
const Geo = preload("res://script_gdscript/shapes/art/art_geometry.gd")
const Org = preload("res://script_gdscript/shapes/art/art_organic.gd")
const Palettes = preload("res://script_gdscript/shapes/palettes.gd")

const CATEGORIES := ["Semitonos y puntos", "Geometría", "Orgánicos", "Líneas y movimiento", "Volumen"]

## Ajustes: clave → [etiqueta, mínimo, máximo, paso, sufijo]
const PARAMS := {
	"seed": ["Semilla", 0, 99999, 1, ""],
	"cell": ["Separación", 1, 1000, 0.5, " px"],
	"size": ["Tamaño", 5, 200, 1, " %"],
	"amount": ["Cantidad", 1, 100, 1, ""],
	"levels": ["Complejidad", 1, 40, 1, ""],
	"freq": ["Frecuencia", 0.1, 40, 0.1, ""],
	"amp": ["Intensidad", 0, 100, 1, " %"],
	"angle": ["Rotación", -180, 180, 1, "°"],
	"dir": ["Dirección del tono", -180, 180, 1, "°"],
	"rand": ["Aleatoriedad", 0, 100, 1, " %"],
	"contrast": ["Contraste", 0, 100, 1, " %"],
	"width": ["Grosor", 0.1, 100, 0.1, " px"],
	"round": ["Redondeo", 0, 100, 1, " %"],
	"gap": ["Hueco", 0, 200, 0.5, " px"],
	"inks": ["Tintas", 1, 4, 1, ""],
}
const OPTIONS := {
	"tone": ["Tono", [["linear", "Degradado"], ["radial", "Desde el centro"], ["sphere", "Esfera 3D"], ["noise", "Ruido"], ["wave", "Ondas"], ["image", "Imagen"]]],
	"shape": ["Forma", [["circle", "Círculo"], ["square", "Cuadrado"], ["diamond", "Rombo"], ["triangle", "Triángulo"], ["hexagon", "Hexágono"], ["cross", "Cruz"]]],
}
const _TONE := ["tone", "dir", "contrast"]

## Paletas de serie: [nombre, fondo, colores…]
const PALETTES := [
	["Tinta", "ffffff", ["1b1b1f"]],
	["Imprenta", "fffdf7", ["00a0c6", "d6246e", "f5c400", "1b1b1f"]],
	["Océano", "f3f7f6", ["0b3c49", "13717e", "3aa6a0", "9ad4c5", "f2c078"]],
	["Terracota", "fbf3e7", ["7a2e1d", "c8553d", "e9a66b", "2f4b4a", "8fb0a0"]],
	["Bauhaus", "f4efe4", ["d3362d", "1f4e9c", "f0b429", "1d1d1f", "e9ddc7"]],
	["Bosque", "f5f3e7", ["1f3b2c", "3f6b45", "86a55b", "d4b95e", "a65e2e"]],
	["Ocaso", "1f1633", ["ffd9a0", "ff9b71", "f25f5c", "a23b72", "4b2a63"]],
	["Noche", "0e1420", ["e8eef7", "8fb8de", "4a7fb5", "2b4c7e", "f2a541"]],
	["Neón", "0b0b14", ["00e5c3", "ff3d8b", "ffd23f", "7b61ff", "f7f7fb"]],
	["Pastel", "fffaf5", ["f3a6b2", "f8cfa4", "bcdcc4", "a9c5e8", "cdb7e6"]],
	["Relieve", "eaf2ef", ["12355b", "2a6f97", "61a5a6", "b8d8ba", "f4e8c1", "e0a458", "a4532d"]],
	["Mineral", "f6f4f1", ["33383d", "6d7b84", "a7b4b7", "d5cfc4", "b0793c"]],
]

## id → [nombre, categoría, estilo, paleta, ajustes{clave: valor de fábrica},
## cambios de etiqueta o límites]. «cell», «gap» y «width»: fracción del lado.
const GENERATORS := {
	"ht_classic": ["Semitono clásico", 0, "fill", "Tinta", {"tone": "linear", "shape": "circle", "cell": 0.026, "size": 100, "angle": 45, "dir": 90, "contrast": 50, "inks": 1}],
	"ht_radial": ["Semitono radial", 0, "fill", "Tinta", {"tone": "radial", "shape": "circle", "cell": 0.026, "size": 100, "angle": 45, "contrast": 55, "inks": 1}],
	"ht_linear": ["Semitono de líneas", 0, "fill", "Tinta", {"tone": "sphere", "cell": 0.02, "size": 100, "angle": 25, "dir": 90, "contrast": 50, "amp": 0, "freq": 3}, {"amp": {"label": "Ondulación"}}],
	"ht_wave": ["Semitono de ondas", 0, "fill", "Tinta", {"tone": "wave", "shape": "circle", "cell": 0.024, "size": 100, "angle": 0, "dir": 35, "freq": 4, "contrast": 45, "inks": 1}],
	"ht_concentric": ["Semitono concéntrico", 0, "fill", "Tinta", {"tone": "radial", "shape": "circle", "cell": 0.026, "size": 100, "angle": 0, "dir": 0, "contrast": 50}],
	"ht_spiral": ["Semitono en espiral", 0, "fill", "Tinta", {"tone": "radial", "shape": "circle", "cell": 0.026, "size": 100, "angle": 0, "dir": 0, "contrast": 50}],
	"ht_random": ["Semitono estocástico", 0, "fill", "Tinta", {"seed": 7, "tone": "linear", "shape": "circle", "cell": 0.026, "size": 100, "dir": 0, "contrast": 50}],
	"ht_hex": ["Semitono hexagonal", 0, "fill", "Tinta", {"tone": "linear", "shape": "hexagon", "cell": 0.032, "size": 100, "angle": 0, "dir": 45, "contrast": 50, "inks": 1}],
	"ht_3d": ["Semitono 3D", 0, "fill", "Tinta", {"tone": "sphere", "shape": "circle", "cell": 0.02, "size": 100, "angle": 45, "dir": 0, "contrast": 55, "inks": 1}],
	"dot_matrix": ["Matriz de puntos", 0, "fill", "Noche", {"seed": 7, "tone": "noise", "shape": "circle", "cell": 0.034, "size": 100, "levels": 5, "freq": 4, "dir": 0, "contrast": 60}, {"levels": {"min": 2, "max": 12}}],
	"organic_dots": ["Campo de puntos orgánico", 0, "fill", "Océano", {"seed": 7, "cell": 0.024, "size": 100, "freq": 2.2, "amp": 60}],
	"stippling": ["Punteado", 0, "fill", "Tinta", {"seed": 7, "tone": "sphere", "cell": 0.016, "size": 100, "dir": 0, "contrast": 55}],
	"voronoi_dots": ["Puntos de Voronoi", 0, "fill", "Terracota", {"seed": 7, "tone": "noise", "cell": 0.045, "size": 100, "freq": 2.5, "rand": 60, "dir": 0, "contrast": 55}],

	"tessellation": ["Teselación", 1, "fill", "Terracota", {"seed": 7, "kind": "triangles", "cell": 0.09, "gap": 0.0, "rand": 40}, {"kinds": [["triangles", "Triángulos"], ["hexagons", "Hexágonos"], ["rhombi", "Rombos"], ["kites", "Cometas"]]}],
	"geometric": ["Composición geométrica", 1, "fill", "Bauhaus", {"seed": 7, "cell": 0.14, "amount": 88}, {"amount": {"label": "Densidad", "suffix": " %"}}],
	"guilloche": ["Guilloché", 1, "line", "Océano", {"amount": 48, "freq": 8, "levels": 3, "amp": 55, "size": 100, "angle": 0, "width": 0.0011}, {"amount": {"label": "Líneas", "max": 200}, "freq": {"label": "Pétalos", "min": 1, "max": 60, "step": 1}, "levels": {"max": 9}}],
	"op_art": ["Op art", 1, "fill", "Tinta", {"kind": "bulge", "cell": 0.05, "amp": 85, "freq": 2, "angle": 0}, {"kinds": [["bulge", "Bola"], ["waves", "Ondas"], ["twist", "Remolino"], ["rings", "Anillos"]]}],

	"voronoi": ["Celdas de Voronoi", 2, "fill", "Océano", {"seed": 7, "cell": 0.1, "gap": 0.008, "round": 45, "rand": 85}],
	"perlin": ["Ruido en capas", 2, "fill", "Relieve", {"seed": 7, "levels": 7, "freq": 2.2, "amp": 15}, {"levels": {"label": "Capas", "min": 2, "max": 24}, "freq": {"max": 12}, "amp": {"label": "Deformación"}}],
	"reaction": ["Reacción-difusión", 2, "fill", "Tinta", {"seed": 7, "cell": 0.055, "levels": 12, "contrast": 50}, {"levels": {"label": "Pasos", "min": 3, "max": 24}, "contrast": {"label": "Manchas ↔ laberinto"}}],
	"fractal": ["Fractal", 2, "fill", "Bosque", {"seed": 7, "kind": "tree", "levels": 6, "size": 100, "amp": 45, "rand": 30, "angle": 0, "width": 0.004}, {"kinds": [["tree", "Árbol"], ["sierpinski", "Triángulo de Sierpinski"], ["koch", "Copo de Koch"], ["circles", "Círculos"], ["dragon", "Curva del dragón"]], "levels": {"max": 8}, "amp": {"label": "Apertura"}}],

	"contours": ["Curvas de nivel", 3, "line", "Terracota", {"seed": 7, "levels": 16, "freq": 2.2, "amp": 10, "width": 0.0018}, {"levels": {"label": "Niveles", "min": 2, "max": 60}, "freq": {"max": 12}, "amp": {"label": "Deformación"}}],
	"flow_field": ["Campo de flujo", 3, "line", "Ocaso", {"seed": 7, "cell": 0.014, "freq": 1.6, "amp": 60, "amount": 60, "angle": 0, "width": 0.006}, {"amount": {"label": "Largo", "suffix": " %"}, "freq": {"max": 12}, "amp": {"label": "Curvatura"}}],
	"moire": ["Moaré", 3, "line", "Tinta", {"kind": "lines", "cell": 0.016, "angle": 6, "amp": 12, "width": 0.006}, {"kinds": [["lines", "Líneas"], ["circles", "Círculos"], ["rays", "Rayos"]], "amp": {"label": "Desplazamiento"}}],
	"string_art": ["Arte con hilos", 3, "line", "Noche", {"shape": "circle", "amount": 260, "freq": 2, "size": 100, "angle": 0, "width": 0.0009}, {"amount": {"label": "Hilos", "min": 6, "max": 900}, "freq": {"label": "Multiplicador", "min": 1.1, "max": 60}, "shapes": ["circle", "triangle", "square", "hexagon"]}],

	"low_poly": ["Low poly", 4, "fill", "Relieve", {"seed": 7, "tone": "linear", "cell": 0.08, "rand": 80, "amp": 45, "dir": 90, "contrast": 50}, {"amp": {"label": "Relieve"}}],
	"isometric": ["Bloques isométricos", 4, "fill", "Océano", {"seed": 7, "cell": 0.1, "amp": 55, "rand": 45}, {"amp": {"label": "Altura"}}],
	"wireframe": ["Malla de alambre", 4, "hide", "Neón", {"seed": 7, "kind": "mesh", "amount": 44, "levels": 28, "freq": 3, "amp": 55, "width": 0.0018}, {"kinds": [["mesh", "Malla"], ["ridges", "Perfiles"]], "amount": {"label": "Columnas", "min": 4, "max": 160}, "levels": {"label": "Filas", "min": 3, "max": 90}, "freq": {"max": 12}, "amp": {"label": "Relieve"}}],
	"parametric": ["Diseño paramétrico", 4, "line", "Ocaso", {"levels": 6, "amount": 40, "amp": 45, "angle": 60, "size": 100, "width": 0.0016}, {"levels": {"label": "Puntas", "max": 24}, "amount": {"label": "Copias", "max": 160}, "amp": {"label": "Curvatura"}, "angle": {"min": -360, "max": 360}}],
}
## Tonos intermedios entre los colores de la paleta.
const _TONES := {"low_poly": 14}

const MAX_PARTS := 9000   # más de esto no se puede editar con soltura

static func ids(category: int = -1) -> Array:
	return GENERATORS.keys().filter(func(k) -> bool: return category < 0 or GENERATORS[k][1] == category)

static func title(id: String) -> String:
	return String(GENERATORS[id][0]) if GENERATORS.has(id) else id

static func _extra(id: String) -> Dictionary:
	return GENERATORS[id][5] if GENERATORS[id].size() > 5 else {}

## Ajustes que enseña el panel, en orden: [{key, label, min, max, step,
## suffix} | {key, label, options: [[id, etiqueta]…]}].
static func controls(id: String, params: Dictionary = {}) -> Array:
	var out: Array = []
	var ex := _extra(id)
	for k in GENERATORS[id][4]:
		if k == "kind":
			out.append({"key": k, "label": "Tipo", "options": ex["kinds"]})
		elif OPTIONS.has(k):
			var opts: Array = OPTIONS[k][1]
			if k == "shape" and ex.has("shapes"):
				opts = opts.filter(func(o) -> bool: return o[0] in ex["shapes"])
			out.append({"key": k, "label": OPTIONS[k][0], "options": opts})
		else:
			if not _applies(id, k, params):
				continue
			var d: Array = PARAMS[k]
			var c := {"key": k, "label": d[0], "min": d[1], "max": d[2], "step": d[3], "suffix": d[4]}
			c.merge(ex.get(k, {}), true)
			out.append(c)
	return out

## ¿El ajuste cambia algo con las opciones elegidas?
static func _applies(id: String, key: String, p: Dictionary) -> bool:
	var tone := String(p.get("tone", ""))
	match key:
		"dir": return tone in ["linear", "wave"]
		"freq": return tone in ["noise", "wave"] or not GENERATORS[id][4].has("tone") or id == "ht_linear"
		"seed": return id != "ht_random" or true
	if id == "fractal":
		var kind := String(p.get("kind", "tree"))
		match key:
			"amp", "rand": return kind == "tree"
			"width": return kind == "dragon"
	if id == "op_art":
		match key:
			"freq": return String(p.get("kind", "")) != "bulge"
			"angle": return String(p.get("kind", "")) in ["twist", "rings"]
	return true

## Ajustes de fábrica para un dibujo de `size`.
static func defaults(id: String, size: Vector2) -> Dictionary:
	var side := sqrt(maxf(size.x * size.y, 1.0))
	var p := {}
	for k in GENERATORS[id][4]:
		var v = GENERATORS[id][4][k]
		if k in ["cell", "gap", "width"]:
			v = snappedf(float(v) * side, 0.1 if k == "width" else 0.5)
			v = maxf(v, PARAMS[k][1] if k != "gap" else 0.0)
		p[k] = v
	set_palette(p, String(GENERATORS[id][3]))
	return p

static func set_palette(p: Dictionary, name: String) -> void:
	for e in PALETTES:
		if e[0] == name:
			p["bg"] = "#" + String(e[1])
			p["colors"] = (e[2] as Array).map(func(c) -> String: return "#" + String(c))

## Límite de detalle: con separaciones diminutas saldrían cientos de miles de
## piezas. Devuelve los ajustes corregidos.
static func limited(id: String, p: Dictionary, size: Vector2) -> Dictionary:
	if not p.has("cell"):
		return p
	var most: float = {"ht_linear": 90000.0, "moire": 60000.0, "flow_field": 26000.0, "isometric": 3000.0, "stippling": 14000.0, "reaction": 30000.0}.get(id, float(MAX_PARTS))
	var out := p.duplicate(true)
	out["cell"] = maxf(float(p["cell"]), sqrt(size.x * size.y / most))
	return out

## Contorno guardado en los ajustes ([x, y, x, y…]) ↔ puntos.
static func points(a: Variant) -> PackedVector2Array:
	if a is PackedVector2Array:
		return a
	var out := PackedVector2Array()
	for i in range(0, (a as Array).size() - 1, 2):
		out.append(Vector2(float(a[i]), float(a[i + 1])))
	return out

static func flat_points(pts: PackedVector2Array) -> Array:
	var out: Array = []
	for q in pts:
		out.append(snappedf(q.x, 0.01))
		out.append(snappedf(q.y, 0.01))
	return out

# ── construir ───────────────────────────────────────────────────────────────
## Capas del dibujo, recortadas al marco o a `clip` (contorno de la forma).
static func build(id: String, params: Dictionary, size: Vector2) -> Array:
	if not GENERATORS.has(id) or size.x < 1.0 or size.y < 1.0:
		return []
	var p := defaults(id, size)
	p.merge(params, true)
	p = limited(id, p, size)
	var base: Array = (p["colors"] as Array).map(func(c) -> Color: return Color(String(c)))
	if base.is_empty():
		base = [Color.BLACK]
	var q := p.duplicate()
	var derived := _TONES.has(id)
	if derived:
		base = spectrum(base, _TONES[id])
	elif id == "perlin" and base.size() < int(p["levels"]):
		derived = true
		base = spectrum(base, int(p["levels"]))
	if id in ["low_poly", "perlin"]:
		q["colors"] = base
	var raw: Array
	match int(GENERATORS[id][1]):
		0: raw = Dots.gen(id, q, size)
		1: raw = Geo.gen(id, q, size)
		2, 3: raw = Org.gen(id, q, size)
		_: raw = Geo.gen(id, q, size)
	var region := points(p.get("clip", []))
	var is_rect := region.size() < 3
	if is_rect:
		region = PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y)])
	var zones := {} if is_rect else L.zones(region)
	var style := String(GENERATORS[id][2])
	var bg := String(p.get("bg", ""))
	var out: Array = []
	if bg != "":
		out.append({"ink": -1, "color": Color(bg), "fill": true, "closed": true, "parts": [L.poly(region)]})
	if p.has("width") and style != "fill":   # el grosor tampoco se sale
		var hw := minf(float(p["width"]) * 0.5, minf(size.x, size.y) * 0.2)
		var small: Array = Geometry2D.offset_polygon(region, -hw, Geometry2D.JOIN_MITER)
		if not small.is_empty():
			region = small[0]
			zones = {} if is_rect else L.zones(region)
	for l in raw:
		var line: bool = style == "line" or l.get("open", false)
		var closed: bool = not l.get("open", false)
		var parts: Array = l["parts"]
		if line and closed:
			# contorno cerrado que se sale: se corta como línea abierta
			var inside: Array = []
			var cut: Array = []
			for part in parts:
				var c := L.clip_parts([part], true, region, is_rect, zones)
				if c.size() == 1 and c[0] == part:
					inside.append(part)
				else:
					var ring := L.flat(part, true, 14)
					ring.append(ring[0])
					cut.append(L.poly(ring))
			if not cut.is_empty():
				_add(out, l, base, p, false, true, style, L.clip_parts(cut, false, region, is_rect, zones), derived)
			parts = inside
		else:
			parts = L.clip_parts(parts, closed, region, is_rect, zones)
		_add(out, l, base, p, closed, line, style, parts, derived)
	return out

static func _add(out: Array, l: Dictionary, base: Array, p: Dictionary, closed: bool, line: bool, style: String, parts: Array, derived: bool) -> void:
	if parts.is_empty():
		return
	var ink := int(l["ink"]) % base.size()
	var col: Color = base[ink]
	var sh := float(l.get("shade", 0.0))
	if sh != 0.0:
		var o := Palettes.to_lch(col)
		col = Palettes.from_lch(clampf(o.x + sh * (0.6 + 0.4 * o.x), 0.05, 0.98), o.y, o.z)
	var e := {"ink": ink, "color": col, "fill": not line, "closed": closed, "parts": parts, "exact": sh == 0.0 and not derived}
	if line or style == "hide":
		e["stroke"] = true
		e["width"] = float(p.get("width", 1.0))
	if style == "hide":
		e["fill"] = String(p.get("bg", "")) != ""
		e["fill_color"] = Color(String(p["bg"])) if e["fill"] else Color(0, 0, 0, 0)
	elif not line:
		# lo que se solapa se suma (semitonos muy llenos, ramas); en los anillos
		# del op art, no: alternan lleno y vacío
		e["nonzero"] = String(p.get("kind", "")) != "rings"
		if e["nonzero"]:
			e["parts"] = parts.map(func(q) -> PackedVector2Array: return L.orient(q))
	if l.get("multiply", false):
		e["multiply"] = true
	out.append(e)

## El dibujo como SVG (miniaturas y «convertir en imagen»).
static func svg(layers: Array, size: Vector2) -> String:
	var o := PackedStringArray()
	for l in layers:
		var d := PackedStringArray()
		for part in l["parts"]:
			var n: int = part.size() / 3
			d.append("M%.2f %.2f" % [part[2].x, part[2].y])
			for i in (n if l["closed"] else n - 1):
				var j := (i + 1) % n
				var a: Vector2 = part[i * 3 + 2]
				var b: Vector2 = part[j * 3 + 2]
				var c1: Vector2 = a + part[i * 3 + 1]
				var c2: Vector2 = b + part[j * 3]
				d.append("L%.2f %.2f" % [b.x, b.y] if c1 == a and c2 == b else "C%.2f %.2f %.2f %.2f %.2f %.2f" % [c1.x, c1.y, c2.x, c2.y, b.x, b.y])
			if l["closed"]:
				d.append("Z")
		var fill: Color = l.get("fill_color", l["color"])
		o.append('<path d="%s" fill="%s"%s fill-rule="%s"%s%s/>' % [" ".join(d), "#" + fill.to_html(false) if l["fill"] else "none",
			' fill-opacity="%.3f"' % fill.a if fill.a < 1.0 else "", "nonzero" if l.get("nonzero", false) else "evenodd",
			' stroke="#%s" stroke-opacity="%.3f" stroke-width="%.3f" stroke-linecap="round" stroke-linejoin="round"' % [l["color"].to_html(false), l["color"].a, l["width"]] if l.get("stroke", false) else "",
			' style="mix-blend-mode:multiply"' if l.get("multiply", false) else ""])
	return '<svg xmlns="http://www.w3.org/2000/svg" width="%.2f" height="%.2f" viewBox="0 0 %.2f %.2f">%s</svg>' % [size.x, size.y, size.x, size.y, "".join(o)]

static func image(layers: Array, size: Vector2, scale: float) -> Image:
	var img := Image.new()
	return img if img.load_svg_from_string(svg(layers, size), scale) == OK and not img.is_empty() else null

## Miniatura cuadrada: el mismo generador con menos piezas y más grandes.
static func thumb(id: String, px: int) -> Image:
	var size := Vector2(240, 240)
	var p := defaults(id, size)
	for k in ["cell", "gap", "width"]:
		if p.has(k):
			p[k] = float(p[k]) * {"cell": 2.3, "gap": 1.6, "width": 3.0}[k]
	if GENERATORS[id][2] == "line" and p.has("amount") and id != "flow_field":
		@warning_ignore("integer_division")
		p["amount"] = int(p["amount"]) / 3
	if id == "wireframe":
		p.merge({"amount": 16, "levels": 11}, true)
	if id == "contours":
		p["levels"] = 8
	return image(build(id, p, size), size, px / size.x)

## `n` tonos que pasan por todos los colores de la paleta.
static func spectrum(cols: Array, n: int) -> Array:
	var out: Array = []
	for i in n:
		var t := float(i) / maxi(n - 1, 1) * (cols.size() - 1)
		var k := mini(int(t), maxi(cols.size() - 2, 0))
		out.append(cols[0] if cols.size() < 2 else Palettes._Blend._from_oklab(Palettes._Blend._oklab(cols[k]).lerp(Palettes._Blend._oklab(cols[k + 1]), t - k)))
	return out

## Otra paleta con armonía (OKLCH) desde un color y una semilla.
static func random_palette(n: int, seed_n: int) -> Dictionary:
	var r := L.rng(seed_n)
	var kinds := ["analogous", "complementary", "split", "triadic", "tetradic", "golden", "cosine"]
	var hue := r.randf() * 360.0
	var base := Palettes.from_lch(r.randf_range(0.42, 0.66), r.randf_range(0.09, 0.17), hue)
	var dark := r.randf() < 0.35
	return {"bg": "#" + Palettes.from_lch(0.17 if dark else 0.97, 0.03 if dark else 0.012, hue + 40.0).to_html(false),
		"colors": Array(Palettes.make(kinds[r.randi() % kinds.size()], base, n, 1 + r.randi() % 50)).map(func(c) -> String: return "#" + (c as Color).to_html(false))}
