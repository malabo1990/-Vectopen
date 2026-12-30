# =============================================================================
# RUTA: res://script_gdscript/shapes/palettes.gd
# PALETAS MATEMÁTICAS (0.3.3): armonías de color calculadas, sin IA ni listas
# fijas. Se trabaja en OKLCH (claridad, viveza y tono PERCEPTUALES): girar el
# tono no cambia lo claro que se ve un color, como pasa con HSV (un amarillo y
# un azul con la misma «V» no pesan igual).
#
# Las usan «Recolorear ilustración», los patrones y el arte procedural. Misma
# base, mismo número y misma semilla = misma paleta.
# =============================================================================
extends RefCounted

const _Blend = preload("res://script_gdscript/shapes/blend.gd")

## [id, etiqueta, tonos en grados desde la base]
const KINDS := [
	["analogous", "Análogos", [0.0, 28.0, -28.0]],
	["complementary", "Complementarios", [0.0, 180.0]],
	["split", "Complementarios divididos", [0.0, 150.0, 210.0]],
	["triadic", "Tríada", [0.0, 120.0, 240.0]],
	["tetradic", "Cuadrada", [0.0, 90.0, 180.0, 270.0]],
	["mono", "Un solo tono", [0.0]],
	["golden", "Ángulo áureo", []],
	["cosine", "Ondas de color", []],
]
const GOLDEN := 137.50776405

static func kind_ids() -> Array:
	return KINDS.map(func(k) -> String: return k[0])

# ── OKLCH ───────────────────────────────────────────────────────────────────
## Color → (claridad 0-1, viveza, tono en grados).
static func to_lch(c: Color) -> Vector3:
	var o := _Blend._oklab(c)
	return Vector3(o.x, Vector2(o.y, o.z).length(), fposmod(rad_to_deg(atan2(o.z, o.y)), 360.0))

## (claridad, viveza, tono) → color. Si la pantalla no puede darlo se baja la
## viveza, no se recorta (recortar cambia el tono).
static func from_lch(l: float, chroma: float, hue: float) -> Color:
	l = clampf(l, 0.0, 1.0)
	var dir := Vector2.RIGHT.rotated(deg_to_rad(hue))
	if _fits(l, dir * chroma):
		return _Blend._from_oklab(Vector3(l, dir.x * chroma, dir.y * chroma))
	var lo := 0.0
	var hi := chroma
	for i in 14:
		var mid := (lo + hi) * 0.5
		if _fits(l, dir * mid):
			lo = mid
		else:
			hi = mid
	return _Blend._from_oklab(Vector3(l, dir.x * lo, dir.y * lo))

static func _fits(l: float, ab: Vector2) -> bool:
	var a := l + 0.3963377774 * ab.x + 0.2158037573 * ab.y
	var b := l - 0.1055613458 * ab.x - 0.0638541728 * ab.y
	var c := l - 0.0894841775 * ab.x - 1.2914855480 * ab.y
	a = a * a * a
	b = b * b * b
	c = c * c * c
	for v in [4.0767416621 * a - 3.3077115913 * b + 0.2309699292 * c,
			-1.2684380046 * a + 2.6097574011 * b - 0.3413193965 * c,
			-0.0041960863 * a - 0.7034186147 * b + 1.7076147010 * c]:
		if v < -0.0005 or v > 1.0005:
			return false
	return true

# ── paletas ─────────────────────────────────────────────────────────────────
## `n` colores. El primero es SIEMPRE la base. `variant` cambia el resultado
## sin salirse de la armonía (0 = la clásica).
static func make(kind: String, base: Color, n: int, variant: int = 0) -> Array[Color]:
	n = clampi(n, 1, 64)
	var out: Array[Color] = [Color(base.r, base.g, base.b)]
	var o := to_lch(base)
	# base gris: no tiene tono; se le da un poco de viveza a los demás
	var chroma := o.y if o.y > 0.02 else 0.11
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s·%d" % [kind, variant])
	var wob := func(amount: float) -> float: return rng.randf_range(-amount, amount) if variant != 0 else 0.0
	match kind:
		"mono":
			return _mono(out[0], o, n, variant)
		"golden":
			for i in range(1, n):
				out.append(from_lch(clampf(o.x + [0.0, 0.1, -0.1][i % 3] + wob.call(0.08), 0.32, 0.9), chroma, o.z + GOLDEN * (i + variant * 7)))
			return out
		"cosine":
			# color(t) = centro + amplitud · cos(2π (f·t + fase)) en cada eje
			var f := 1.0 + (variant % 3) * 0.5
			var ph := rng.randf() if variant != 0 else 0.0
			for i in range(1, n):
				var t := float(i) / n
				var l := clampf(o.x + 0.2 * (cos(TAU * (t * f + ph)) - cos(TAU * ph)), 0.28, 0.93)
				out.append(from_lch(l, chroma * (0.75 + 0.25 * cos(TAU * (t + ph))), o.z + 360.0 * t))
			return out
	var hues: Array = [0.0]
	for k in KINDS:
		if k[0] == kind:
			hues = k[2]
	# cada vuelta a los tonos, otra claridad: así diez colores de una tríada
	# siguen siendo tres tonos, pero se distinguen
	var steps := [0.0, 0.16, -0.17, 0.27, -0.28, 0.09, -0.09]
	for i in range(1, n):
		@warning_ignore("integer_division")
		var ring := i / hues.size()
		var l: float = o.x + steps[ring % steps.size()] + wob.call(0.07)
		if ring > 0:   # sin salirse: rebota en los extremos
			l = 0.3 + pingpong(l - 0.3, 0.64)
		out.append(from_lch(l, chroma * (1.0 if ring == 0 else 0.86), o.z + float(hues[i % hues.size()]) + wob.call(14.0)))
	return out

## Un solo tono, de oscuro a claro, con la base en su sitio (y la primera).
static func _mono(base: Color, o: Vector3, n: int, variant: int) -> Array[Color]:
	var out: Array[Color] = [base]
	if n < 2:
		return out
	var chroma := o.y
	var lo := 0.26
	var hi := 0.95
	var rest: Array = []
	for i in n:
		rest.append(lerpf(lo, hi, float(i) / (n - 1)))
	# la muestra más cercana a la base la ocupa la base
	rest.sort_custom(func(a, b) -> bool: return absf(a - o.x) < absf(b - o.x))
	rest.remove_at(0)
	rest.sort()
	for l in rest:
		var edge := clampf(1.0 - absf(l - 0.6) * 1.1, 0.3, 1.0)
		out.append(from_lch(l, chroma * edge, o.z + variant * 6.0 * (l - o.x)))
	return out

## Degradado perceptual de `n` colores entre dos.
static func ramp(a: Color, b: Color, n: int) -> Array[Color]:
	var out: Array[Color] = []
	for i in maxi(n, 1):
		out.append(_Blend._from_oklab(_Blend._oklab(a).lerp(_Blend._oklab(b), 0.0 if n < 2 else float(i) / (n - 1))))
	return out

# ── recolorear ──────────────────────────────────────────────────────────────
static func is_neutral(c: Color) -> bool:
	return to_lch(c).y < 0.03

## Reparto para recolorear: {color viejo en hex → color nuevo}. Se casan por
## CLARIDAD (el más oscuro con el más oscuro): la ilustración conserva sus luces
## y sombras. `keep_neutral`: blanco, negro y grises se quedan como están.
static func assign(from: Array, palette: Array, keep_neutral := true) -> Dictionary:
	var src: Array = from.filter(func(c) -> bool: return not (keep_neutral and is_neutral(c)))
	var out := {}
	if src.is_empty() or palette.is_empty():
		return out
	var by_l := func(a, b) -> bool: return to_lch(a).x < to_lch(b).x
	src.sort_custom(by_l)
	var pal := palette.duplicate()
	pal.sort_custom(by_l)
	for i in src.size():
		@warning_ignore("integer_division")
		var k := i if src.size() <= pal.size() else i * pal.size() / src.size()
		out[(src[i] as Color).to_html(false)] = pal[mini(k, pal.size() - 1)]
	return out
