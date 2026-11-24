# =============================================================================
# RUTA: res://script_gdscript/ui/cursor/cursor_kit.gd
# CURSOR MODERNO DE VECTOPEN: triángulo con borde blanco y sombra suave
# (se ve sobre cualquier fondo). Se rasteriza desde SVG al tamaño exacto
# (accesibilidad: normal / grande / muy grande, y la escala de la pantalla)
# y se entrega como CURSOR DEL SISTEMA: lo dibuja el compositor, sin retraso.
#   normal (negro) · cancelado (rojo) · desactivado (gris) · confirmado (verde)
#   espera (degradado que gira, varios fotogramas)
# La punta activa es el vértice de arriba a la izquierda.
# =============================================================================
extends RefCounted

const BASE := 32                     # lado del lienzo SVG a escala 1
const TIP := Vector2(4.5, 4.5)       # punta (punto activo) a escala 1
const TRI := "M4.5 4.5 L27 6.5 L13.5 24 Z"

const COLORS := {
	"normal": Color(0.07, 0.07, 0.08),
	"cancel": Color(1.0, 0.1, 0.1),
	"disabled": Color(0.55, 0.55, 0.56),
	"confirm": Color(0.07, 0.62, 0.17),
}
const WAIT_FRAMES := 12

static var _cache: Dictionary = {}

static func _hex(c: Color) -> String:
	return "#" + c.to_html(false)

## SVG del cursor. `fill` es un color o, para la espera, el ángulo del degradado.
static func svg(state: String, wait_angle: float = 0.0) -> String:
	var fill := ""
	var defs := ""
	if state == "wait":
		defs = ("<defs><linearGradient id='g' x1='0' y1='0' x2='0' y2='1' gradientTransform='rotate(%.1f .5 .5)'>"
			+ "<stop offset='0' stop-color='#2f5bff'/><stop offset='.45' stop-color='#ff2a6a'/>"
			+ "<stop offset='1' stop-color='#22ff3a'/></linearGradient></defs>") % wait_angle
		fill = "url(#g)"
	else:
		fill = _hex(COLORS.get(state, COLORS["normal"]))
	var s := "<svg xmlns='http://www.w3.org/2000/svg' width='%d' height='%d' viewBox='0 0 %d %d'>" % [BASE, BASE, BASE, BASE]
	s += defs
	# sombra suave: capas desplazadas cada vez más finas y opacas
	for k in [[5.5, 0.07], [4.0, 0.10], [2.6, 0.16]]:
		s += "<path d='%s' transform='translate(1.4 2.2)' fill='black' fill-opacity='%.2f' stroke='black' stroke-opacity='%.2f' stroke-width='%.1f' stroke-linejoin='round'/>" % [TRI, k[1], k[1], k[0]]
	s += "<path d='%s' fill='%s' stroke='white' stroke-width='2.4' stroke-linejoin='round'/>" % [TRI, fill]
	s += "</svg>"
	return s

## Textura del cursor a `scale` (1 = 32 px). Cacheada.
static func texture(state: String, scale: float, frame: int = 0) -> Texture2D:
	var key := "%s|%.2f|%d" % [state, scale, frame]
	if _cache.has(key):
		return _cache[key]
	var img := Image.new()
	var ang := 360.0 * frame / WAIT_FRAMES
	if img.load_svg_from_string(svg(state, ang), scale) != OK or img.is_empty():
		return null
	var tex := ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex

static func hotspot(scale: float) -> Vector2:
	return (TIP * scale).floor()

static func clear_cache() -> void:
	_cache.clear()
