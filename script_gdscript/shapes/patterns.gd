# =============================================================================
# RUTA: res://script_gdscript/shapes/patterns.gd
# PATRONES (recurso de relleno, NO destructivo) — como las muestras de motivo
# de Illustrator o los patrones de Inkscape:
#   · El PATRÓN es un recurso del documento (se guarda en el .vtp, meta
#     "doc_patterns" del ArtboardsContainer): un motivo que se repite en
#     mosaico. Tipos: vectorial (SVG), bitmap (imagen), procedural
#     (geométrico, decorativo, textura, material) y continuo / en ladrillo
#     (desplazamiento de filas).
#   · Un OBJETO lo usa como RELLENO (meta "fill_pattern" = {id, escala, giro,
#     desplazamiento, opacidad}). Varios objetos comparten el mismo patrón:
#     editar el patrón cambia todos; la escala, el giro y el desplazamiento son
#     de cada objeto. La figura no cambia (se quita el patrón y vuelve su color).
# Alto rendimiento: el motivo (siempre SVG o imagen) se rasteriza con el motor
# SVG nativo de Godot (ThorVG, C++) a la resolución que pide el zoom, con
# mipmaps, y la figura se dibuja con UNA orden de triángulos con UV en
# repetición: en la GPU, sin nodos ni copias del motivo. Mil objetos con el
# mismo patrón comparten una textura.
# =============================================================================
extends RefCounted

const META_DOC := "doc_patterns"     # {id: definición}
const META_ORDER := "doc_patterns_order"
const META_FILL := "fill_pattern"    # en el objeto: {id, scale, rot, off, opacity}
const META_STROKE := "stroke_pattern"   # lo mismo para el TRAZO (0.2.6)

static func meta_for(slot: String) -> String:
	return META_STROKE if slot == "stroke" else META_FILL

static var _tex_cache := {}          # clave → ImageTexture
static var _tex_size := {}           # clave → bytes
static var _tex_bytes := 0
const CACHE_BYTES := 48_000_000

# ── documento ───────────────────────────────────────────────────────────────
static func container() -> Node:
	return preload("res://script_gdscript/text/text_styles.gd").container()

static func table(c: Node = null) -> Dictionary:
	if c == null:
		c = container()
	return c.get_meta(META_DOC, {}) if c else {}

static func order(c: Node = null) -> Array:
	if c == null:
		c = container()
	var t := table(c)
	var o: Array = (c.get_meta(META_ORDER, []) as Array).filter(func(id) -> bool: return t.has(id)) if c else []
	for id in t:
		if not (id in o):
			o.append(id)
	return o

## Definición de un patrón: del documento o de la biblioteca de serie.
static func get_def(id: String) -> Dictionary:
	var t := table()
	if t.has(id):
		return t[id]
	if id.begins_with("lib:"):
		return library_def(id)
	return {}

## Añade (o sustituye) un patrón del documento. Devuelve su id.
static func put(def: Dictionary, id: String = "") -> String:
	var c := container()
	if c == null:
		return ""
	var t: Dictionary = table(c).duplicate()
	if id == "":
		var n := 1
		while t.has("p%d" % n):
			n += 1
		id = "p%d" % n
	var d := def.duplicate(true)
	d["rev"] = int(d.get("rev", 0)) + 1
	t[id] = d
	c.set_meta(META_DOC, t)
	var o := order(c)
	if not (id in o):
		o.append(id)
	c.set_meta(META_ORDER, o)
	_refresh_users(id)
	return id

static func remove(id: String) -> void:
	var c := container()
	if c == null:
		return
	var t: Dictionary = table(c).duplicate()
	t.erase(id)
	c.set_meta(META_DOC, t)
	c.set_meta(META_ORDER, order(c).filter(func(x) -> bool: return x != id))

## Para el .vtp (manifest) — mismo esquema que GlobalColors.
static func to_data(c: Node) -> Dictionary:
	if c == null or table(c).is_empty():
		return {}
	return {"table": table(c), "order": order(c)}

static func from_data(c: Node, d) -> void:
	if c == null:
		return
	if d is Dictionary and (d as Dictionary).has("table"):
		c.set_meta(META_DOC, (d["table"] as Dictionary).duplicate(true))
		c.set_meta(META_ORDER, (d.get("order", []) as Array).duplicate())
	else:
		if c.has_meta(META_DOC):
			c.remove_meta(META_DOC)
		if c.has_meta(META_ORDER):
			c.remove_meta(META_ORDER)

# ── biblioteca de serie ─────────────────────────────────────────────────────
## Categorías y patrones de serie (id → nombre). Procedurales: parámetros fg,
## bg, size (lado del mosaico, px), thick (grosor relativo 0..1).
const _M = preload("res://script_gdscript/shapes/pattern_motifs.gd")
const LIBRARY := _M.LIBRARY
const _NAMES := {
	"stripes": "Rayas", "stripes_diag": "Rayas diagonales", "dots": "Puntos", "grid": "Cuadrícula", "checker": "Cuadros", "chevron": "Zigzag",
	"diamonds": "Rombos", "hexagons": "Hexágonos", "triangles": "Triángulos", "waves": "Ondas", "crosshatch": "Tramado cruzado", "circles": "Círculos",
	"stars": "Estrellas", "hearts": "Corazones", "flowers": "Flores", "leaves": "Hojas", "scales": "Escamas", "confetti": "Confeti",
	"noise": "Ruido", "grain": "Grano", "paper": "Papel", "fabric": "Tela", "bricks": "Ladrillo", "wood": "Madera",
	"stone": "Piedra", "tiles": "Baldosas",
}

const _DEFAULTS := {
	"stripes": [Color(0.15, 0.2, 0.3), Color(0.95, 0.95, 0.92), 20, 0.5],
	"stripes_diag": [Color(0.85, 0.3, 0.25), Color(1, 1, 1), 20, 0.4],
	"dots": [Color(0.2, 0.25, 0.4), Color(1, 1, 1), 20, 0.45],
	"grid": [Color(0.35, 0.4, 0.5), Color(1, 1, 1), 24, 0.08],
	"checker": [Color(0.15, 0.15, 0.18), Color(0.95, 0.95, 0.95), 24, 0.5],
	"chevron": [Color(0.15, 0.45, 0.55), Color(0.97, 0.95, 0.9), 32, 0.25],
	"diamonds": [Color(0.55, 0.25, 0.45), Color(0.98, 0.94, 0.96), 28, 0.5],
	"hexagons": [Color(0.25, 0.3, 0.35), Color(0.96, 0.93, 0.85), 30, 0.12],
	"triangles": [Color(0.95, 0.6, 0.2), Color(0.18, 0.2, 0.28), 30, 0.5],
	"waves": [Color(0.2, 0.45, 0.75), Color(0.93, 0.97, 1), 40, 0.15],
	"crosshatch": [Color(0.2, 0.2, 0.2), Color(1, 1, 1), 14, 0.12],
	"circles": [Color(0.3, 0.5, 0.35), Color(0.96, 0.98, 0.94), 32, 0.1],
	"stars": [Color(0.95, 0.75, 0.1), Color(0.1, 0.15, 0.35), 40, 0.5],
	"hearts": [Color(0.9, 0.25, 0.35), Color(1, 0.95, 0.96), 40, 0.5],
	"flowers": [Color(0.9, 0.45, 0.6), Color(0.98, 0.97, 0.9), 48, 0.5],
	"leaves": [Color(0.25, 0.55, 0.3), Color(0.95, 0.97, 0.9), 48, 0.5],
	"scales": [Color(0.2, 0.5, 0.6), Color(0.85, 0.95, 0.95), 32, 0.12],
	"confetti": [Color(0.9, 0.3, 0.3), Color(1, 1, 1), 64, 0.5],
	"noise": [Color(0.2, 0.2, 0.2), Color(0.85, 0.85, 0.85), 128, 0.5],
	"grain": [Color(0.35, 0.3, 0.25), Color(0.92, 0.88, 0.8), 128, 0.3],
	"paper": [Color(0.8, 0.77, 0.7), Color(0.97, 0.95, 0.9), 256, 0.3],
	"fabric": [Color(0.3, 0.35, 0.5), Color(0.55, 0.6, 0.75), 64, 0.5],
	"bricks": [Color(0.7, 0.3, 0.2), Color(0.85, 0.82, 0.78), 60, 0.08],
	"wood": [Color(0.55, 0.35, 0.18), Color(0.75, 0.55, 0.32), 128, 0.5],
	"stone": [Color(0.5, 0.5, 0.48), Color(0.68, 0.67, 0.64), 128, 0.5],
	"tiles": [Color(0.3, 0.55, 0.65), Color(0.92, 0.93, 0.92), 40, 0.06],
}

static func library_ids() -> Array:
	var out: Array = []
	for cat in LIBRARY:
		for e in LIBRARY[cat]:
			out.append("lib:" + String(e))
	return out

static func library_name(id: String) -> String:
	var key := id.trim_prefix("lib:")
	return String(_M.DEFS[key][0]) if _M.has(key) else String(_NAMES.get(key, key))

## Definición procedural de serie (colores y tamaño por defecto).
static func library_def(id: String) -> Dictionary:
	var key := id.trim_prefix("lib:")
	if _M.has(key):
		var e: Array = _M.DEFS[key]
		var d := {"kind": "procedural", "proc": key, "name": e[0], "fg": "#" + String(e[1]), "bg": "#" + String(e[2]),
			"size": float(e[3]), "thick": float(e[4]), "seed": 7}
		if e.size() > 5:
			d.merge(e[5], true)
		return d
	if not _DEFAULTS.has(key):
		return {}
	var dv: Array = _DEFAULTS[key]
	return {"kind": "procedural", "proc": key, "name": library_name(id), "fg": _hex(dv[0]), "bg": _hex(dv[1]),
		"size": float(dv[2]), "thick": float(dv[3]), "seed": 7}

static func _hex(c: Color) -> String:
	return "#" + c.to_html(c.a < 0.999)

static func _col(v, d: Color) -> Color:
	if v is Color:
		return v
	if v is String and String(v) != "":
		return Color.html(String(v)) if Color.html_is_valid(String(v)) else d
	return d

# ── contenido del motivo (SVG o imagen) ─────────────────────────────────────
## Lado del MOSAICO (unidades del documento): uno o varios motivos, con su
## separación (pattern_motifs.gd).
static func tile_size(def: Dictionary) -> Vector2:
	return _M.tile_size(def, motif_size(def))

## Lado del motivo.
static func motif_size(def: Dictionary) -> Vector2:
	if def.has("tile"):
		var t = def["tile"]
		return Vector2(float(t[0]), float(t[1])) if t is Array else Vector2(40, 40)
	var s := float(def.get("size", 40.0))
	if _M.has(String(def.get("proc", ""))):
		return _M.size(String(def["proc"]), s)
	match String(def.get("proc", "")):
		"hexagons":
			return Vector2(s * 1.7320508, s * 3.0) * 0.5
		"bricks":
			return Vector2(s, s * 0.5)
		"scales":
			return Vector2(s, s * 0.75)
	return Vector2(s, s)

## ¿Su contenido es una imagen (texturas, bitmap) en vez de SVG?
static func is_raster(def: Dictionary) -> bool:
	return String(def.get("kind", "")) == "bitmap" or String(def.get("proc", "")) in ["noise", "grain", "paper", "fabric", "wood", "stone"]

## SVG del mosaico entero: el motivo o, con separación, filas desplazadas o
## simetría, varios motivos colocados.
static func tile_svg(def: Dictionary) -> String:
	var svg := motif_svg(def)
	if not _M.arranged(def) or svg == "":
		return svg
	var vector := String(def.get("kind", "")) == "vector"
	var bgc := _col(def.get("bg"), Color(1, 1, 1, 0))
	var bare := def.duplicate()
	bare["bg"] = "#00000000"   # el fondo va una vez, debajo de todo
	if String(def.get("proc", "")) == "bricks":
		bare["bg"] = def.get("bg")   # sus juntas son el fondo
	var inner := svg if vector else motif_svg(bare)
	var a := inner.find(">", inner.find("<svg"))
	var b := inner.rfind("</svg>")
	return _M.arrange_svg(def, motif_size(def), inner.substr(a + 1, b - a - 1) if a >= 0 and b > a else "", _hex(bgc) if bgc.a > 0.001 else "")

## SVG del motivo (viewBox = su cuadro). Las piezas que cruzan el borde se
## repiten al otro lado: el mosaico encaja sin costuras.
static func motif_svg(def: Dictionary) -> String:
	var t := motif_size(def)
	if String(def.get("kind", "")) == "vector":
		var src := String(def.get("svg", ""))
		var vk := float(def.get("svg_scale", 1.0))   # tamaño cambiado en el panel
		if is_equal_approx(vk, 1.0) or src == "":
			return src
		var sa := src.find(">", src.find("<svg"))
		return '<svg xmlns="http://www.w3.org/2000/svg" width="%s" height="%s" viewBox="0 0 %s %s"><g transform="scale(%s)">%s</g></svg>' % [
			_n(t.x), _n(t.y), _n(t.x), _n(t.y), _n(vk), src.substr(sa + 1, src.rfind("</svg>") - sa - 1)]
	var fg := _hex(_col(def.get("fg"), Color.BLACK))
	var bgc := _col(def.get("bg"), Color(1, 1, 1, 0))
	var bg := '<rect width="%s" height="%s" fill="%s"/>' % [_n(t.x), _n(t.y), _hex(bgc)] if bgc.a > 0.001 else ""
	var s := float(def.get("size", 40.0))
	var k := clampf(float(def.get("thick", 0.5)), 0.01, 1.0)
	var b := PackedStringArray()
	if _M.has(String(def.get("proc", ""))):
		b.append(_M.body(String(def["proc"]), s, k, _col(def.get("fg"), Color.BLACK), bgc if bgc.a > 0.001 else Color.WHITE))
	match String(def.get("proc", "")):
		"stripes":
			b.append('<rect width="%s" height="%s" fill="%s"/>' % [_n(t.x), _n(t.y * k), fg])
		"stripes_diag":
			var w := s * k * 0.7071
			b.append('<path d="M0,0 L%s,0 L%s,%s L%s,%s Z M0,%s L%s,%s L0,%s Z" fill="%s"/>' % [
				_n(w), _n(s), _n(s - w), _n(s), _n(s), _n(s - w), _n(w), _n(s), _n(s), fg])
		"dots":
			b.append('<circle cx="%s" cy="%s" r="%s" fill="%s"/>' % [_n(s / 2), _n(s / 2), _n(s * k * 0.5), fg])
		"circles":
			b.append('<circle cx="%s" cy="%s" r="%s" fill="none" stroke="%s" stroke-width="%s"/>' % [_n(s / 2), _n(s / 2), _n(s * 0.35), fg, _n(s * k)])
		"grid":
			var w := maxf(s * k, 0.5)
			b.append('<rect width="%s" height="%s" fill="%s"/><rect width="%s" height="%s" fill="%s"/>' % [_n(s), _n(w), fg, _n(w), _n(s), fg])
		"crosshatch":
			var w := maxf(s * k, 0.5)
			b.append('<path d="M0,0 L%s,%s M%s,0 L0,%s M%s,%s L%s,%s M%s,%s L%s,%s" stroke="%s" stroke-width="%s" stroke-linecap="square"/>' % [
				_n(s), _n(s), _n(s), _n(s), _n(-s / 2), _n(s / 2), _n(s / 2), _n(s * 1.5), _n(s / 2), _n(-s / 2), _n(s * 1.5), _n(s / 2), fg, _n(w)])
		"checker":
			b.append('<rect width="%s" height="%s" fill="%s"/><rect x="%s" y="%s" width="%s" height="%s" fill="%s"/>' % [
				_n(s / 2), _n(s / 2), fg, _n(s / 2), _n(s / 2), _n(s / 2), _n(s / 2), fg])
		"chevron":
			var h := s * 0.5
			# sigue medio motivo por cada lado: así la punta del borde sale entera
			for dy in [0.0, s, -s]:
				b.append('<path d="M%s,%s L0,%s L%s,%s L%s,%s L%s,%s" fill="none" stroke="%s" stroke-width="%s" stroke-linejoin="miter"/>' % [
					_n(-s / 2), _n(dy), _n(h + dy), _n(s / 2), _n(dy), _n(s), _n(h + dy), _n(s * 1.5), _n(dy), fg, _n(s * k)])
		"diamonds":
			b.append('<path d="M%s,0 L%s,%s L%s,%s L0,%s Z" fill="%s"/>' % [_n(s / 2), _n(s), _n(s / 2), _n(s / 2), _n(s), _n(s / 2), fg])
		"triangles":
			b.append('<path d="M0,%s L%s,0 L%s,%s Z" fill="%s"/>' % [_n(s), _n(s / 2), _n(s), _n(s), fg])
		"waves":
			var a := s * 0.18
			var y := s / 2
			b.append('<path d="M0,%s C%s,%s %s,%s %s,%s C%s,%s %s,%s %s,%s" fill="none" stroke="%s" stroke-width="%s" stroke-linecap="square"/>' % [
				_n(y), _n(s * 0.25), _n(y - a), _n(s * 0.25), _n(y - a), _n(s / 2), _n(y), _n(s * 0.75), _n(y + a), _n(s * 0.75), _n(y + a), _n(s), _n(y), fg, _n(s * k)])
		"hexagons":
			var r := s / 2
			var w := maxf(s * k, 0.5)
			var hx := func(cx: float, cy: float) -> String:
				var p := PackedStringArray()
				for i in 6:
					var ang := deg_to_rad(60.0 * i + 30.0)
					p.append("%s,%s" % [_n(cx + cos(ang) * r), _n(cy + sin(ang) * r)])
				return '<polygon points="%s" fill="none" stroke="%s" stroke-width="%s"/>' % [" ".join(p), fg, _n(w)]
			for c in [Vector2(0, 0), Vector2(t.x, 0), Vector2(0, t.y), Vector2(t.x, t.y), Vector2(t.x / 2, t.y / 2)]:
				b.append(hx.call(c.x, c.y))
		"scales":
			var r := s / 2
			var w := maxf(s * k, 0.5)
			for c in [Vector2(0, 0), Vector2(s, 0), Vector2(s / 2, t.y / 2), Vector2(0, t.y), Vector2(s, t.y), Vector2(s / 2, -t.y / 2)]:
				b.append('<path d="M%s,%s A%s,%s 0 0 0 %s,%s" fill="none" stroke="%s" stroke-width="%s"/>' % [
					_n(c.x - r), _n(c.y), _n(r), _n(r), _n(c.x + r), _n(c.y), fg, _n(w)])
		"stars":
			b.append(_star_svg(Vector2(s / 2, s / 2), s * 0.32, 5, fg))
		"hearts":
			var u := s / 40.0
			b.append('<path transform="translate(%s,%s) scale(%s)" d="M20,32 C10,24 6,19 6,14 C6,10 9,7 13,7 C16,7 18,9 20,12 C22,9 24,7 27,7 C31,7 34,10 34,14 C34,19 30,24 20,32 Z" fill="%s"/>' % [_n(0), _n(0), _n(u), fg])
		"flowers":
			var c := Vector2(s / 2, s / 2)
			for i in 5:
				var ang := TAU * i / 5.0
				var p := c + Vector2.from_angle(ang) * s * 0.17
				b.append('<circle cx="%s" cy="%s" r="%s" fill="%s"/>' % [_n(p.x), _n(p.y), _n(s * 0.13), fg])
			b.append('<circle cx="%s" cy="%s" r="%s" fill="#f2c94c"/>' % [_n(c.x), _n(c.y), _n(s * 0.09)])
		"leaves":
			var u := s / 48.0
			b.append('<path transform="scale(%s)" d="M10,38 C10,20 22,10 38,10 C38,26 28,38 10,38 Z M10,38 L30,18" fill="%s" stroke="%s" stroke-width="1.2"/>' % [_n(u), fg, _hex(_col(def.get("bg"), Color.WHITE).darkened(0.25))])
		"confetti":
			var rng := RandomNumberGenerator.new()
			rng.seed = int(def.get("seed", 7))
			var pal := [fg, "#4c8bf5", "#f2c94c", "#34a853", "#a259ff"]
			for i in 14:
				var p := Vector2(rng.randf() * s, rng.randf() * s)
				var col: String = pal[i % pal.size()]
				var w := s * 0.05
				var h := s * 0.11
				var ang := rng.randf() * 180.0
				for o in [Vector2.ZERO, Vector2(-s, 0), Vector2(s, 0), Vector2(0, -s), Vector2(0, s)]:
					var q: Vector2 = p + o
					b.append('<rect x="%s" y="%s" width="%s" height="%s" rx="%s" fill="%s" transform="rotate(%s %s %s)"/>' % [
						_n(q.x - w / 2), _n(q.y - h / 2), _n(w), _n(h), _n(w * 0.3), col, _n(ang), _n(q.x), _n(q.y)])
		"bricks":
			var w := maxf(s * k * 0.5, 0.5)
			var mortar := fg
			# ladrillo de fondo + juntas (filas desplazadas medio ladrillo)
			bg = '<rect width="%s" height="%s" fill="%s"/>' % [_n(t.x), _n(t.y), _hex(_col(def.get("fg"), Color(0.7, 0.3, 0.2)))]
			mortar = _hex(bgc)
			b.append('<rect width="%s" height="%s" fill="%s"/>' % [_n(t.x), _n(w), mortar])
			b.append('<rect y="%s" width="%s" height="%s" fill="%s"/>' % [_n(t.y / 2), _n(t.x), _n(w), mortar])
			b.append('<rect x="0" width="%s" height="%s" fill="%s"/>' % [_n(w), _n(t.y / 2), mortar])
			b.append('<rect x="%s" y="%s" width="%s" height="%s" fill="%s"/>' % [_n(t.x / 2), _n(t.y / 2), _n(w), _n(t.y / 2), mortar])
		"tiles":
			var w := maxf(s * k, 0.5)
			b.append('<rect x="%s" y="%s" width="%s" height="%s" rx="%s" fill="%s"/>' % [_n(w / 2), _n(w / 2), _n(s - w), _n(s - w), _n(s * 0.06), fg])
	return '<svg xmlns="http://www.w3.org/2000/svg" width="%s" height="%s" viewBox="0 0 %s %s">%s%s</svg>' % [
		_n(t.x), _n(t.y), _n(t.x), _n(t.y), bg, "".join(b)]

static func _star_svg(c: Vector2, r: float, n: int, fill: String) -> String:
	var p := PackedStringArray()
	for i in n * 2:
		var ang := -PI / 2 + PI * i / n
		var rr := r if i % 2 == 0 else r * 0.45
		p.append("%s,%s" % [_n(c.x + cos(ang) * rr), _n(c.y + sin(ang) * rr)])
	return '<polygon points="%s" fill="%s"/>' % [" ".join(p), fill]

static func _n(v: float) -> String:
	return String.num(v, 3)

## Imagen de las texturas y materiales (ruido sin costuras, C++) o del bitmap.
static func tile_image(def: Dictionary, px: int) -> Image:
	if String(def.get("kind", "")) == "bitmap":
		var bmp := Image.new()
		var raw := Marshalls.base64_to_raw(String(def.get("png", "")))
		if raw.is_empty() or bmp.load_png_from_buffer(raw) != OK:
			return null
		return bmp
	var fg := _col(def.get("fg"), Color.BLACK)
	var bg := _col(def.get("bg"), Color.WHITE)
	var proc := String(def.get("proc", "noise"))
	var n := FastNoiseLite.new()
	n.seed = int(def.get("seed", 7))
	var w := px
	var h := px
	var img: Image
	match proc:
		"noise":
			n.noise_type = FastNoiseLite.TYPE_VALUE
			n.frequency = 0.25
		"grain":
			n.noise_type = FastNoiseLite.TYPE_VALUE
			n.frequency = 0.9
		"paper":
			n.noise_type = FastNoiseLite.TYPE_PERLIN
			n.frequency = 0.05
			n.fractal_octaves = 5
		"fabric":
			n.noise_type = FastNoiseLite.TYPE_CELLULAR
			n.frequency = 0.12
		"wood":
			n.noise_type = FastNoiseLite.TYPE_PERLIN
			n.frequency = 0.02
			n.fractal_octaves = 3
		"stone":
			n.noise_type = FastNoiseLite.TYPE_CELLULAR
			n.frequency = 0.04
			n.fractal_octaves = 3
	img = n.get_seamless_image(w, h, false, false, 0.15)
	img.convert(Image.FORMAT_RGBA8)
	var k := clampf(float(def.get("thick", 0.5)), 0.0, 1.0)
	# colorear: mezcla fg/bg según el valor del ruido (en C++ con un degradado)
	var g := Gradient.new()
	g.set_color(0, bg)
	g.set_color(1, fg)
	if proc == "wood":
		# vetas: bandas a partir del ruido
		g.add_point(0.35, fg.lerp(bg, 0.6))
		g.add_point(0.55, bg)
	elif proc == "fabric":
		g.add_point(0.5, bg.lerp(fg, 0.5))
	var gt := GradientTexture1D.new()
	gt.gradient = g
	gt.width = 256
	var lut := gt.get_image()
	var data := img.get_data()
	var out := PackedByteArray()
	out.resize(w * h * 4)
	var lut_px := lut.get_data()
	var contrast := lerpf(0.6, 1.8, k)
	for i in w * h:
		var v := data[i * 4] / 255.0
		v = clampf((v - 0.5) * contrast + 0.5, 0.0, 1.0)
		var li := int(v * 255.0) * 4
		out[i * 4] = lut_px[li]
		out[i * 4 + 1] = lut_px[li + 1]
		out[i * 4 + 2] = lut_px[li + 2]
		out[i * 4 + 3] = lut_px[li + 3]
	return Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, out)

## Textura del motivo para dibujarlo a `px_per_unit` píxeles por unidad. Se
## redondea a potencias de 2 (bandas de zoom) y se guarda en caché.
static func texture(id: String, px_per_unit: float = 1.0) -> Texture2D:
	var def := get_def(id)
	if def.is_empty():
		return null
	var t := tile_size(def)
	var raster := is_raster(def)
	var want := maxf(t.x, t.y) * px_per_unit
	var px := 64
	while px < want and px < 2048:
		px *= 2
	if raster and String(def.get("kind", "")) != "bitmap":
		px = clampi(px, 64, 512)   # el ruido no gana detalle con más píxeles
	var key := "%s|%d|%d" % [id, int(def.get("rev", 0)), px]
	if _tex_cache.has(key):
		var hit: Texture2D = _tex_cache[key]
		_tex_cache.erase(key)
		_tex_cache[key] = hit   # al final: la última usada
		return hit
	var img: Image
	if raster:
		img = tile_image(def, px)
		if img and String(def.get("kind", "")) == "bitmap" and maxi(img.get_width(), img.get_height()) > px:
			var sc := float(px) / maxi(img.get_width(), img.get_height())
			img.resize(maxi(1, int(img.get_width() * sc)), maxi(1, int(img.get_height() * sc)), Image.INTERPOLATE_LANCZOS)
		if img and _M.arranged(def):
			img = _M.arrange_image(def, motif_size(def), img, px, _col(def.get("bg"), Color(1, 1, 1, 0)))
	else:
		img = Image.new()
		var scale := float(px) / maxf(t.x, t.y)
		if img.load_svg_from_string(tile_svg(def), scale) != OK:
			return null
	if img == null or img.is_empty():
		return null
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_tex_cache[key] = tex
	_tex_size[key] = img.get_data_size()
	_tex_bytes += _tex_size[key]
	while _tex_bytes > CACHE_BYTES and _tex_cache.size() > 1:   # fuera, las que llevan más sin usarse
		var old: String = _tex_cache.keys()[0]
		_tex_bytes -= int(_tex_size[old])
		_tex_cache.erase(old)
		_tex_size.erase(old)
	return tex

# ── uso en los objetos ──────────────────────────────────────────────────────
static func fill_of(n: Object, slot: String = "fill") -> Dictionary:
	if is_photo(n):
		return filter_fill(n)
	var mk := meta_for(slot)
	if n == null or not n.has_meta(mk):
		return {}
	var f = n.get_meta(mk)
	return f if f is Dictionary and String((f as Dictionary).get("id", "")) != "" else {}

## FOTO: no tiene relleno que cambiar, así que su patrón es un FILTRO fundido
## con ella (filter_stack.gd ▸ "pattern"). Aquí se lee y se escribe con los
## mismos valores que el relleno de una figura: el panel, la API y el deshacer
## no distinguen una cosa de otra.
const PHOTO_KEYS := ["mode", "zone", "color", "range", "relief", "keep"]

static func is_photo(n: Object) -> bool:
	return n is Sprite2D

static func filter_fill(n: Object) -> Dictionary:
	var list = n.get_meta("filters") if n != null and n.has_meta("filters") else null
	if not (list is Array):
		return {}
	for f in list:
		if f is Dictionary and String(f.get("type", "")) == "pattern" and bool(f.get("enabled", true)):
			var out := {"id": String(f.get("id", "")), "scale": float(f.get("scale", 100.0)) / 100.0, "rot": float(f.get("angle", 0.0)),
				"off": [float(f.get("off_x", 0.0)), float(f.get("off_y", 0.0))], "sy": float(f.get("sy", 1.0)), "opacity": float(f.get("amount", 100.0)) / 100.0}
			for k in PHOTO_KEYS:
				if f.has(k):
					out[k] = f[k]
			return out
	return {}

## Primera vez: unas doce repeticiones a lo ancho, sea la foto pequeña o enorme.
static func _photo_scale(n: Sprite2D, id: String) -> float:
	var t := tile_size(get_def(id))
	return clampf(snappedf(n.get_rect().size.x / 12.0 / maxf(t.x, 0.01), 0.01), 0.05, 50.0)

static func _apply_photo(n: Sprite2D, id: String, params: Dictionary) -> void:
	var FF = load("res://script_gdscript/shapes/filter_fx.gd")
	var prev := filter_fill(n)
	var f: Dictionary = FF.make("pattern")
	if prev.is_empty():
		prev = {"scale": _photo_scale(n, id)}
	prev = prev.merged(params, true)
	var off: Array = prev.get("off", [0.0, 0.0])
	f.merge({"id": id, "scale": float(prev.get("scale", 1.0)) * 100.0, "angle": float(prev.get("rot", 0.0)), "off_x": float(off[0]),
		"off_y": float(off[1]), "amount": float(prev.get("opacity", 1.0)) * 100.0}, true)
	if not is_equal_approx(float(prev.get("sy", 1.0)), 1.0):
		f["sy"] = float(prev["sy"])
	for k in PHOTO_KEYS:
		if prev.has(k):
			f[k] = prev[k]
	_write_photo(n, f)

## Cambia (o quita, con {}) su filtro de patrón sin tocar los demás ni su orden.
static func _write_photo(n: Sprite2D, f: Dictionary) -> void:
	var out: Array = []
	var done := f.is_empty()
	for x in n.get_meta("filters", []) if n.get_meta("filters", []) is Array else []:
		if not (x is Dictionary and String(x.get("type", "")) == "pattern"):
			out.append(x)
		elif not done:
			out.append(f)
			done = true
	if not done:
		out.append(f)
	if out.is_empty():
		n.remove_meta("filters")
	else:
		n.set_meta("filters", out)
	load("res://script_gdscript/shapes/filter_fx.gd").sync(n)

## Color que manda en el centro de la foto: el primero al elegir «Un color».
static func photo_color(n: Object) -> Color:
	var tex: Texture2D = (n as Sprite2D).texture if n is Sprite2D else null
	var img := tex.get_image() if tex else null
	if img == null or img.is_empty() or (img.is_compressed() and img.decompress() != OK):
		return Color(0.8, 0.2, 0.2)
	var s := img.get_size()
	@warning_ignore("integer_division")
	var part := img.get_region(Rect2i(s * 2 / 5, (s / 5).max(Vector2i.ONE)))
	part.resize(1, 1, Image.INTERPOLATE_TRILINEAR)
	return Color(part.get_pixel(0, 0), 1.0)

static func has_fill(n: Object, slot: String = "fill") -> bool:
	return not fill_of(n, slot).is_empty() and not get_def(String(fill_of(n, slot)["id"])).is_empty()

## ¿Tiene patrón en el trazo?
static func has_stroke(n: Object) -> bool:
	return has_fill(n, "stroke")

## Pone el patrón `id` como relleno de `n` (no destructivo: su color sigue
## guardado y vuelve al quitarlo). `params`: scale, rot (grados), off [x,y],
## opacity.
static func apply(n: Node, id: String, params: Dictionary = {}, slot: String = "fill") -> void:
	if is_photo(n):
		_apply_photo(n as Sprite2D, id, params)
		return
	var prev := fill_of(n, slot)
	var f := {"id": id, "scale": float(params.get("scale", prev.get("scale", 1.0))),
		"rot": float(params.get("rot", prev.get("rot", 0.0))),
		"off": params.get("off", prev.get("off", [0.0, 0.0])), "sy": float(params.get("sy", prev.get("sy", 1.0))),
		"opacity": float(params.get("opacity", prev.get("opacity", 1.0)))}
	n.set_meta(meta_for(slot), f)
	if n is CanvasItem:
		(n as CanvasItem).texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
		(n as CanvasItem).texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		(n as CanvasItem).queue_redraw()
	if n is Line2D:
		var sr := n.get_node_or_null("StrokeRender") as CanvasItem
		if is_instance_valid(sr):
			sr.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
			sr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			sr.queue_redraw()
		var _BF = load("res://script_gdscript/shapes/brush_fill.gd")
		if _BF != null:
			_BF.apply(n as Line2D)
	_sync_text(n)
	_watch(n)

static func clear(n: Node, slot: String = "fill") -> void:
	if is_photo(n):
		_write_photo(n as Sprite2D, {})
		return
	if n.has_meta(meta_for(slot)):
		n.remove_meta(meta_for(slot))
	_sync_text(n)
	if n.has_meta(META_FILL) or n.has_meta(META_STROKE):
		if n is CanvasItem:
			(n as CanvasItem).queue_redraw()
		if n is Line2D:
			var sr0 := n.get_node_or_null("StrokeRender") as CanvasItem
			if is_instance_valid(sr0):
				sr0.queue_redraw()
			var _BF0 = load("res://script_gdscript/shapes/brush_fill.gd")
			if _BF0 != null:
				_BF0.apply(n as Line2D)
		return   # la otra ranura sigue usando la textura repetida
	if n is CanvasItem:
		(n as CanvasItem).texture_repeat = CanvasItem.TEXTURE_REPEAT_PARENT_NODE
		(n as CanvasItem).texture_filter = CanvasItem.TEXTURE_FILTER_PARENT_NODE
		(n as CanvasItem).queue_redraw()
	if n is Line2D:
		var sr := n.get_node_or_null("StrokeRender") as CanvasItem
		if is_instance_valid(sr):
			sr.queue_redraw()
		var _BF2 = load("res://script_gdscript/shapes/brush_fill.gd")
		if _BF2 != null:
			_BF2.apply(n as Line2D)

## Píxeles de pantalla por unidad local del nodo.
static func view_scale(n: CanvasItem) -> float:
	if n == null or not n.is_inside_tree():
		return 1.0
	return absf(n.get_global_transform_with_canvas().get_scale().x)

## Transformación del mosaico en el espacio local del objeto.
static func tile_xform(f: Dictionary) -> Transform2D:
	var off = f.get("off", [0.0, 0.0])
	var o := Vector2(float(off[0]), float(off[1])) if off is Array and (off as Array).size() >= 2 else Vector2.ZERO
	# «sy»: alto respecto al ancho (encajar un número entero de repeticiones)
	return Transform2D(deg_to_rad(float(f.get("rot", 0.0))), Vector2(1.0, clampf(float(f.get("sy", 1.0)), 0.01, 100.0)) * maxf(float(f.get("scale", 1.0)), 0.001), 0.0, o)

## Dibuja el relleno de patrón de `ci` en los polígonos `polys` (espacio local).
## Devuelve false si no hay patrón válido (se dibuja el relleno normal).
static func draw_fill(ci: CanvasItem, polys: Array) -> bool:
	if not has_fill(ci):
		return false
	for poly in polys:
		var pts: PackedVector2Array = poly
		if pts.size() < 3:
			continue
		var idx := Geometry2D.triangulate_polygon(pts)
		if idx.size() >= 3:
			draw_fill_mesh(ci, idx, pts)
	return true

## Patrón en el TRAZO: la malla del trazo (tira de triángulos) con la
## textura del patrón. false si no hay patrón de trazo válido.
static func draw_stroke_mesh(ci: CanvasItem, idx: PackedInt32Array, pts: PackedVector2Array) -> bool:
	if not has_stroke(ci):
		return false
	return draw_fill_mesh(ci, idx, pts, "stroke")

## Igual con una malla ya teselada (trazados con huecos: par-impar de lyon).
static func draw_fill_mesh(ci: CanvasItem, idx: PackedInt32Array, pts: PackedVector2Array, slot: String = "fill") -> bool:
	var f := fill_of(ci, slot)
	if f.is_empty():
		return false
	var id := String(f["id"])
	var def := get_def(id)
	if def.is_empty():
		return false
	var tex := _live_texture(ci, slot, id, def, f)
	if tex == null:
		return false
	if ci.texture_repeat != CanvasItem.TEXTURE_REPEAT_ENABLED:
		ci.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
		ci.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var inv := tile_xform(f).affine_inverse()
	var t := tile_size(def)
	var tp := inv * pts   # al espacio del mosaico (nativo)
	var uvs := PackedVector2Array()
	uvs.resize(tp.size())
	for i in tp.size():
		uvs[i] = tp[i] / t
	var col := PackedColorArray([Color(1, 1, 1, clampf(float(f.get("opacity", 1.0)), 0.0, 1.0))])
	RenderingServer.canvas_item_add_triangle_array(ci.get_canvas_item(), idx, pts, col, uvs, PackedInt32Array(), PackedFloat32Array(), tex.get_rid())
	_watch(ci)
	return true

## Representante de color (para exportar a formatos sin patrones).
static func average_color(id: String) -> Color:
	var tex := texture(id, 0.0)
	if tex == null:
		return Color(0.5, 0.5, 0.5)
	var img := tex.get_image()
	img.resize(1, 1, Image.INTERPOLATE_BILINEAR)
	return img.get_pixel(0, 0)

# ── zoom: rehacer con más resolución al acercarse ───────────────────────────
static var _users := {}   # id de instancia → nodo con patrón
static var _held := {}    # «id de instancia|ranura» → [patrón, versión, textura]: la que está dibujando
static var zooming := false   # lo pone pattern_lod.gd: mientras, vale la textura que haya

static func _live_texture(ci: CanvasItem, slot: String, id: String, def: Dictionary, f: Dictionary) -> Texture2D:
	var k := "%d|%s" % [ci.get_instance_id(), slot]
	var rev := int(def.get("rev", 0))
	var h: Array = _held.get(k, [])
	if zooming and not h.is_empty() and h[0] == id and h[1] == rev:
		return h[2]
	var tex := texture(id, view_scale(ci) * maxf(float(f.get("scale", 1.0)), 0.001))
	_held[k] = [id, rev, tex]
	return tex

## Deja hecha la textura que pedirá `n` (para repartir el trabajo por turnos).
static func warm(n: CanvasItem) -> void:
	for slot in ["fill", "stroke"]:
		var f := fill_of(n, slot)
		if not f.is_empty():
			texture(String(f["id"]), view_scale(n) * maxf(float(f.get("scale", 1.0)), 0.001))

static func forget(id: int) -> void:
	_users.erase(id)
	for slot in ["fill", "stroke"]:
		_held.erase("%d|%s" % [id, slot])
static var _watcher: Node = null

static func _watch(n: Node) -> void:
	_users[n.get_instance_id()] = weakref(n)
	if (_watcher == null or not is_instance_valid(_watcher)) and n.is_inside_tree():
		var w: Node = load("res://script_gdscript/shapes/pattern_lod.gd").new()
		w.name = "_PatternLod"
		n.get_tree().root.add_child.call_deferred(w)
		_watcher = w

## Un TEXTO no dibuja su relleno él mismo: el patrón lo pinta su capa de
## efectos (text_fx.gd) sobre las letras. Crearla / quitarla / repintarla.
static func _is_text(n: Object) -> bool:
	return n is Node2D and String((n as Node).get_meta("shape_type", "")).begins_with("text_")

static func _sync_text(n: Node) -> void:
	if _is_text(n):
		load("res://script_gdscript/text/text_fx.gd").sync(n as Node2D)

## Repinta un objeto con patrón (en un texto, su capa de efectos).
static func redraw_user(n: CanvasItem) -> void:
	n.queue_redraw()
	var ff := n.get_node_or_null("FilterFx")
	if ff and ff.has_method("_pattern_params"):
		ff._pattern_params()
	if _is_text(n):
		var fx := n.get_node_or_null("TextFx")
		if fx and fx.has_method("redraw_pattern"):
			fx.redraw_pattern()

## Repinta los objetos que usan `id` (tras editar el patrón).
static func _refresh_users(id: String) -> void:
	for k in _users.keys():
		var n = (_users[k] as WeakRef).get_ref()
		if n == null:
			forget(k)
		elif _uses(n, id):
			redraw_user(n as CanvasItem)

static func _uses(n: Object, id: String) -> bool:
	return id in [String(fill_of(n).get("id", "")), String(fill_of(n, "stroke").get("id", "")), String(filter_fill(n).get("id", ""))]

static func users_of(id: String) -> Array:
	var out: Array = []
	for k in _users.keys():
		var n = (_users[k] as WeakRef).get_ref()
		if n and _uses(n, id):
			out.append(n)
	return out
