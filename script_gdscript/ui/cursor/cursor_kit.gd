# =============================================================================
# RUTA: res://script_gdscript/ui/cursor/cursor_kit.gd
# CURSOR MODERNO DE VECTOPEN: puntero vectorial profesional (triángulo estilizado
# con muesca trasera, borde blanco fino y sombra suave) + insignia contextual
# abajo a la derecha con el icono de la herramienta activa (polígono, rectángulo,
# elipse, estrella, pluma, nodo, pincel, texto, 3D, etc.).
# Se rasteriza desde SVG al tamaño exacto y se entrega como CURSOR DEL SISTEMA
# (lo dibuja el compositor, sin retraso).
#   normal (negro) · cancelado (rojo) · desactivado (gris) · confirmado (verde)
#   espera (degradado que gira, varios fotogramas)
# La punta activa es el vértice de arriba a la izquierda (4.5, 4.5).
# =============================================================================
extends RefCounted

const BASE := 32                     # lado del lienzo SVG a escala 1
const TIP := Vector2(4.5, 4.5)       # punta (punto activo) a escala 1
# Puntero profesional estilo Affinity / Figma: punta precisa + muesca cóncava
const TRI := "M4.5 4.5 L21.5 9.0 L13.4 13.0 L9.8 20.8 Z"

const COLORS := {
	"normal": Color(0.08, 0.08, 0.10),
	"cancel": Color(0.95, 0.16, 0.16),
	"disabled": Color(0.55, 0.55, 0.58),
	"confirm": Color(0.09, 0.66, 0.22),
}
const WAIT_FRAMES := 12

static var _cache: Dictionary = {}

static func _hex(c: Color) -> String:
	return "#" + c.to_html(false)

## Normaliza el nombre de herramienta recibido de ToolManager / GlobalEvents
## a un identificador de insignia limpio ("" = sin insignia, solo flecha).
static func normalize_badge(tool_name: String) -> String:
	var k := tool_name.strip_edges().to_lower()
	k = k.replace("tool", "").replace(" ", "").replace("_", "").replace("-", "")
	match k:
		"", "select", "move", "movetool", "selection", "arrow":
			return ""
		"triangle", "triangulo":
			return "triangle"
		"polygon", "poligono", "poly", "pentagon", "pentagono":
			return "polygon"
		"rectangle", "rect", "rectangulo", "square", "cuadrado":
			return "rectangle"
		"ellipse", "elipse", "circle", "circulo", "oval":
			return "ellipse"
		"star", "star4", "star5", "estrella":
			return "star"
		"drop", "gota", "teardrop", "waterdrop":
			return "drop"
		"pen", "pluma", "bezier", "beziercurve", "curve":
			return "pen"
		"nodeselection", "node", "nodo", "directselect":
			return "node"
		"brush", "pincel":
			return "brush"
		"pencil", "lapiz", "freehand", "manoalzada":
			return "pencil"
		"text", "texto", "paragraph", "parrafo", "type":
			return "text"
		"knife", "cuchillo":
			return "knife"
		"trim", "recortar":
			return "trim"
		"scissors", "tijeras":
			return "scissors"
		"eraser", "vectoreraser", "borrador":
			return "eraser"
		"artboard", "mesa":
			return "artboard"
		"fx", "effects", "efectos":
			return "fx"
		"eyedropper", "cuentagotas", "picker":
			return "eyedropper"
		"gradient", "degradado":
			return "gradient"
		"shapebuilder", "fusioninteligente":
			return "shape_builder"
		"table", "tabla":
			return "table"
		"layout", "contenedor", "container":
			return "layout"
		"light", "luz", "lighting":
			return "light"
		"blend", "fusion":
			return "blend"
		"smartfill", "rellenointeligente", "cubo":
			return "bucket"
		"mesh", "malla":
			return "mesh"
		"model3d", "3d", "extrude":
			return "3d"
		"hand", "pan", "mano":
			return "hand"
		"zoom", "lupa":
			return "zoom"
		_:
			return ""

## Micro-icono SVG limpio (SIN círculo negro de fondo) en la esquina inferior
## derecha (17..30, 17..30): mismo trazo oscuro + halo blanco fino que el puntero,
## replicando las siluetas de la barra de herramientas.
static func _badge_svg(badge: String) -> String:
	if badge == "":
		return ""
	var geom := ""
	match badge:
		"triangle":
			geom = "<polygon points='23.5,17.6 29.6,28.6 17.4,28.6'/>"
		"polygon":
			# Pentágono como pentagon.svg de la barra
			geom = "<polygon points='23.5,17.2 29.6,21.6 27.3,28.8 19.7,28.8 17.4,21.6'/>"
		"rectangle":
			geom = "<rect x='17.6' y='19.8' width='11.8' height='8.4' rx='1.0'/>"
		"artboard":
			# Marcas de corte extendidas (icono de Mesa de trabajo, inconfundible con Rectángulo)
			geom = "<path d='M20.2 16.8 V29.8 M16.8 20.2 H29.8 M27.2 20.2 V27.2 H20.2'/>"
		"ellipse":
			geom = "<ellipse cx='23.5' cy='23.8' rx='5.8' ry='4.6'/>"
		"star":
			geom = "<polygon points='23.5,17.2 25.3,21.2 29.7,21.6 26.4,24.5 27.4,28.8 23.5,26.5 19.6,28.8 20.6,24.5 17.3,21.6 21.7,21.2'/>"
		"drop":
			geom = "<path d='M23.5 17.4 C23.5 17.4 28.4 22.4 28.4 25.2 A4.9 4.9 0 1 1 18.6 25.2 C18.6 22.4 23.5 17.4 23.5 17.4 Z'/>"
		"pen":
			# Réplica exacta de res://icon/UI/design_nodoblack.svg (curva Bézier + nodo central hueco + 2 tiradores con punto)
			geom = "<path d='M18.0 24.6 C21.4 24.1 23.5 21.7 24.6 17.8 M23.3 22.9 L27.3 23.0 M22.1 23.3 L23.8 28.1'/><circle cx='22.1' cy='22.9' r='1.55'/><circle cx='27.3' cy='23.0' r='1.35'/><circle cx='23.8' cy='28.1' r='1.35'/>"
		"node":
			geom = "<path d='M17.4 27.6 Q23.5 18.4 29.6 27.6'/><rect x='21.4' y='20.4' width='4.2' height='4.2'/>"
		"brush":
			geom = "<path d='M18.0 28.2 C19.8 28.2 21.0 27.0 21.6 25.4 L28.4 18.6 L26.6 16.8 L19.8 23.6 C18.4 24.2 17.8 26.0 18.0 28.2 Z'/>"
		"pencil":
			geom = "<path d='M18.0 28.8 L19.6 24.6 L26.4 17.8 L28.8 20.2 L22.0 27.0 Z'/>"
		"text":
			geom = "<path d='M18.4 18.6 H28.6 M23.5 18.6 V28.8 M21.0 28.8 H26.0'/>"
		"knife":
			geom = "<path d='M18.0 28.6 L28.8 17.8 M22.4 24.2 L28.8 24.2'/>"
		"trim":
			geom = "<path d='M23.5 17.4 V29.4 M17.6 23.4 H21.6'/><path d='M25.4 23.4 H29.6' stroke-dasharray='1.4 1.6'/>"
		"scissors":
			geom = "<circle cx='20.0' cy='26.8' r='2.1'/><circle cx='27.0' cy='26.8' r='2.1'/><path d='M21.4 25.0 L27.4 18.0 M25.6 25.0 L19.6 18.0'/>"
		"eraser":
			geom = "<path d='M19.4 28.0 H25.2 L29.0 24.2 L24.8 20.0 L18.2 26.6 Z'/>"
		"eyedropper":
			geom = "<path d='M18.0 28.8 L20.6 28.0 L27.6 21.0 L25.6 19.0 L18.6 26.0 Z M24.6 18.0 L28.6 22.0'/>"
		"gradient":
			geom = "<rect x='17.6' y='19.8' width='11.8' height='8.2' rx='1.2'/><path d='M21.5 19.8 V28.0 M25.5 19.8 V28.0'/>"
		"shape_builder":
			geom = "<circle cx='21.4' cy='23.5' r='3.6'/><circle cx='25.6' cy='23.5' r='3.6'/>"
		"table":
			geom = "<rect x='17.6' y='18.6' width='11.8' height='10.0' rx='1.0'/><path d='M17.6 22.4 H29.4 M23.5 18.6 V28.6'/>"
		"layout":
			geom = "<rect x='17.6' y='18.6' width='4.8' height='10.0' rx='0.8'/><rect x='24.4' y='18.6' width='5.0' height='4.2' rx='0.8'/><rect x='24.4' y='24.4' width='5.0' height='4.2' rx='0.8'/>"
		"light":
			geom = "<circle cx='23.5' cy='23.5' r='2.8'/><path d='M23.5 17.2 V19.0 M23.5 28.0 V29.8 M17.2 23.5 H19.0 M28.0 23.5 H29.8'/>"
		"blend":
			geom = "<rect x='17.8' y='21.6' width='6.2' height='6.2' rx='0.8'/><circle cx='26.0' cy='21.2' r='3.4'/>"
		"bucket":
			geom = "<path d='M17.4 23.6 L22.4 18.6 L27.4 23.6 L22.4 28.6 Z M21.0 17.2 L22.4 18.6'/><path d='M29.0 25.6 C30.2 27.2 30.2 28.8 29.0 28.8 C27.8 28.8 27.8 27.2 29.0 25.6 Z'/>"
		"mesh":
			geom = "<rect x='17.6' y='18.6' width='11.8' height='10.0' rx='1.0'/><path d='M17.6 23.6 Q23.5 21.4 29.4 23.6 M23.5 18.6 Q25.6 23.6 23.5 28.6'/>"
		"3d":
			geom = "<polygon points='23.5,17.4 29.2,20.6 29.2,26.8 23.5,30.0 17.8,26.8 17.8,20.6'/><path d='M17.8 20.6 L23.5 23.8 L29.2 20.6 M23.5 23.8 V30.0'/>"
		"fx":
			geom = "<path d='M23.5 17.4 L25.2 21.8 L29.6 23.5 L25.2 25.2 L23.5 29.6 L21.8 25.2 L17.4 23.5 L21.8 21.8 Z'/>"
		"hand":
			geom = "<path d='M20.2 28.6 V22.2 M22.4 28.6 V19.6 M24.6 28.6 V20.0 M26.8 27.8 V22.2 M20.2 26.2 C20.2 29.0 26.8 29.0 26.8 26.2'/>"
		"zoom":
			geom = "<circle cx='22.2' cy='22.2' r='3.8'/><path d='M25.2 25.2 L29.0 29.0'/>"
		_:
			return ""
	# Sombra sutil + halo blanco + trazo oscuro limpio (sin círculo negro)
	var out := ""
	out += "<g transform='translate(0.7 1.1)' fill='none' stroke='black' stroke-opacity='0.24' stroke-width='3.0' stroke-linecap='round' stroke-linejoin='round'>%s</g>" % geom
	out += "<g fill='none' stroke='white' stroke-width='3.2' stroke-linecap='round' stroke-linejoin='round'>%s</g>" % geom
	out += "<g fill='none' stroke='#14151a' stroke-width='1.6' stroke-linecap='round' stroke-linejoin='round'>%s</g>" % geom
	if badge == "pen":
		# Nodo central blanco y los dos puntos de tirador rellenos en negro, idéntico a design_nodoblack.svg
		out += "<circle cx='22.1' cy='22.9' r='1.55' fill='white' stroke='#14151a' stroke-width='1.35'/>"
		out += "<circle cx='27.3' cy='23.0' r='1.35' fill='#14151a'/>"
		out += "<circle cx='23.8' cy='28.1' r='1.35' fill='#14151a'/>"
	return out

## SVG del cursor. `fill` es un color o, para la espera, el ángulo del degradado.
static func svg(state: String, wait_angle: float = 0.0, badge: String = "") -> String:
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
	# Sombra suave multicapa bajo el puntero
	for k in [[4.0, 0.08], [2.6, 0.13], [1.6, 0.20]]:
		s += "<path d='%s' transform='translate(0.9 1.5)' fill='black' fill-opacity='%.2f' stroke='black' stroke-opacity='%.2f' stroke-width='%.1f' stroke-linejoin='round'/>" % [TRI, k[1], k[1], k[0]]
	# Puntero profesional con borde blanco fino y nítido
	s += "<path d='%s' fill='%s' stroke='white' stroke-width='1.65' stroke-linejoin='round'/>" % [TRI, fill]
	# Insignia contextual de la herramienta abajo a la derecha
	s += _badge_svg(badge)
	s += "</svg>"
	return s

## Textura del cursor a `scale` (1 = 32 px). Cacheada por (estado, escala, frame, badge).
static func texture(state: String, scale: float, frame: int = 0, badge: String = "") -> Texture2D:
	var key := "%s|%.2f|%d|%s" % [state, scale, frame, badge]
	if _cache.has(key):
		return _cache[key]
	var img := Image.new()
	var ang := 360.0 * frame / WAIT_FRAMES
	if img.load_svg_from_string(svg(state, ang, badge), scale) != OK or img.is_empty():
		return null
	var tex := ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex

static func hotspot(scale: float) -> Vector2:
	return (TIP * scale).floor()

static func clear_cache() -> void:
	_cache.clear()
