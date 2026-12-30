# =============================================================================
# RUTA: res://script_gdscript/shapes/pattern_motifs.gd
# PATTERN STUDIO (0.3.3): motivos vectoriales de serie y COLOCACIÓN del mosaico
# (separación, filas desplazadas, simetría). Lo usa patterns.gd; aparte para que
# los patrones tradicionales no dependan del arte procedural (art_engine.gd) ni
# al revés.
#
# Un motivo es SVG en un cuadro de `size(def)`; lo que cruza el borde se repite
# al otro lado, así encaja sin costuras. La colocación junta 1, 2 o 4 motivos
# en un mosaico mayor (motivo recortado a su cuadro), sin rasterizar nada.
# =============================================================================
extends RefCounted

## id → [nombre, color, fondo, lado, grosor, extra]
const DEFS := {
	"squares_nested": ["Cuadros concéntricos", "2f4858", "f6f1e7", 40, 0.08],
	"semicircles": ["Semicírculos", "e4572e", "fdf3e3", 40, 0.5],
	"plus": ["Cruces", "355070", "f5f0f6", 28, 0.22],
	"grid_major": ["Papel milimetrado", "7aa6c2", "ffffff", 60, 0.025],
	"iso_grid": ["Rejilla isométrica", "9aa5b1", "ffffff", 36, 0.04],
	"gingham": ["Vichy", "d64545", "ffffff", 36, 0.5],
	"houndstooth": ["Pata de gallo", "1f2933", "f7f5f0", 32, 0.5],
	"argyle": ["Rombos escoceses", "2d6a4f", "f1ede2", 44, 0.03],
	"tartan": ["Tartán", "8d1f2d", "1f3a34", 64, 0.5],
	"daisy": ["Margaritas", "ffffff", "7fb7a3", 52, 0.5, {"row_shift": 0.5}],
	"sakura": ["Flor de cerezo", "f4a6b8", "fff7f3", 50, 0.5, {"row_shift": 0.5}],
	"tulips": ["Tulipanes", "e76f51", "fbf5e6", 50, 0.5, {"row_shift": 0.5}],
	"vine": ["Enredadera", "4f7f52", "f7f4e8", 56, 0.05],
	"sprig": ["Ramitas", "56765c", "faf6ee", 46, 0.05, {"symmetry": "x"}],
	"greek_key": ["Greca", "1d3557", "f1ead6", 44, 0.125],
	"quatrefoil": ["Cuatrifolio", "7b5ea7", "f6f1fa", 42, 0.5, {"row_shift": 0.5}],
	"ogee": ["Ojivas", "b08d57", "fbf8f1", 46, 0.07],
	"fans": ["Abanicos", "1b4965", "eef6f7", 44, 0.05],
	"damask": ["Damasco", "9c7a54", "f3ead9", 60, 0.5, {"row_shift": 0.5}],
	"azulejo": ["Azulejo", "24569c", "ffffff", 64, 0.06],
	"cubes": ["Cubos", "3d5a80", "e0fbfc", 40, 0.5],
	"herringbone": ["Espiga", "a4744a", "ead9c3", 60, 0.12],
	"basket": ["Cestería", "b07d48", "f5e8d3", 48, 0.12],
	"octagons": ["Octógonos y cuadros", "33475b", "f4f4ef", 42, 0.05],
	"trihex": ["Hexágonos y triángulos", "e09f3e", "335c67", 40, 0.5],
	"star8": ["Estrella y cruz", "0f7173", "f0ead2", 48, 0.05],
}

## Categorías del panel (los antiguos y los nuevos juntos).
const LIBRARY := {
	"Geométricos": ["stripes", "stripes_diag", "dots", "circles", "chevron", "waves", "diamonds", "squares_nested", "semicircles", "plus"],
	"Cuadrículas": ["grid", "grid_major", "iso_grid", "crosshatch"],
	"Cuadros": ["checker", "gingham", "houndstooth", "argyle", "tartan"],
	"Florales": ["flowers", "leaves", "daisy", "sakura", "tulips", "vine", "sprig"],
	"Ornamentales": ["greek_key", "quatrefoil", "ogee", "fans", "damask", "azulejo"],
	"Teselaciones": ["triangles", "hexagons", "scales", "cubes", "herringbone", "basket", "octagons", "trihex", "star8"],
	"Decorativos": ["stars", "hearts", "confetti"],
	"Texturas": ["noise", "grain", "paper", "fabric"],
	"Materiales": ["bricks", "wood", "stone", "tiles"],
}

static func has(id: String) -> bool:
	return DEFS.has(id)

static func size(id: String, s: float) -> Vector2:
	match id:
		"iso_grid", "cubes", "trihex": return Vector2(s, s * 1.7320508)
		"argyle": return Vector2(s, s * 1.5)
		"fans": return Vector2(s, s * 0.5)
	return Vector2(s, s)

static func _n(v: float) -> String:
	return String.num(v, 3)

## Medida del motivo (0…1) en el SVG: centésimas del lado. No en fracciones: el
## dibujante SVG de Godot redondea el grosor a 1/32 de unidad y las líneas finas
## desaparecían.
static func _u(v: float) -> String:
	return String.num(v * 100.0, 2)

static func _pt(p: Vector2) -> String:
	return "%s,%s" % [_u(p.x), _u(p.y)]

static func _poly(pts: Array, attrs: String) -> String:
	return '<polygon points="%s" %s/>' % [" ".join(pts.map(_pt)), attrs]

static func _ring(c: Vector2, r: float, n: int, start := 0.0) -> Array:
	var out: Array = []
	for i in n:
		out.append(c + Vector2.from_angle(start + TAU * i / n) * r)
	return out

## Contenido SVG del motivo `id` (sin fondo), en unidades del documento.
static func body(id: String, s: float, k: float, fg: Color, bg: Color) -> String:
	var f := "#" + fg.to_html(false)
	var g := "#" + bg.to_html(false)
	var mid := "#" + fg.lerp(Color(bg.r, bg.g, bg.b), 0.5).to_html(false)
	var soft := "#" + fg.lerp(Color(bg.r, bg.g, bg.b), 0.78).to_html(false)
	var line := 'fill="none" stroke="%s" stroke-width="%s"' % [f, _u(maxf(k, 0.004))]
	var o := PackedStringArray()
	match id:
		"squares_nested":
			for r in [0.42, 0.26, 0.1]:
				o.append('<rect x="%s" y="%s" width="%s" height="%s" %s/>' % [_u(0.5 - r), _u(0.5 - r), _u(r * 2), _u(r * 2), line])
		"semicircles":
			o.append('<path d="M0,50 A25,25 0 0 1 50,50 Z M50,50 A25,25 0 0 0 100,50 Z" fill="%s"/><path d="M0,0 A25,25 0 0 0 50,0 Z M50,100 A25,25 0 0 1 100,100 Z" fill="%s"/>' % [f, mid])
		"plus":
			var a := k * 0.5
			o.append('<path d="M%s,22 H%s V%s H78 V%s H%s V78 H%s V%s H22 V%s H%s Z" fill="%s"/>' % [_u(.5 - a), _u(.5 + a), _u(.5 - a), _u(.5 + a), _u(.5 + a), _u(.5 - a), _u(.5 + a), _u(.5 - a), _u(.5 - a), f])
		"grid_major":
			var d := ""
			for i in range(1, 5):
				d += "M%s,0 V100 M0,%s H100 " % [_u(i * 0.2), _u(i * 0.2)]
			o.append('<path d="%s" fill="none" stroke="%s" stroke-width="%s"/>' % [d.strip_edges(), mid, _u(k * 0.45)])
			o.append('<path d="M0,0 V100 M100,0 V100 M0,0 H100 M0,100 H100" %s/>' % line)
		"iso_grid":
			o.append('<path d="M0,0 L100,173.205 M100,0 L0,173.205 M0,0 H100 M0,86.6025 H100 M0,173.205 H100" %s/>' % line)
		"gingham":
			o.append('<path d="M0,0 H50 V100 H0 Z" fill="%s" fill-opacity="0.5"/><path d="M0,0 H100 V50 H0 Z" fill="%s" fill-opacity="0.5"/>' % [f, f])
		"houndstooth":
			o.append('<g transform="scale(.25)" fill="%s"><path d="M0,0 H200 V200 H0 Z M200,0 H300 L200,100 Z M400,0 V100 L300,200 H200 Z M0,200 H100 L0,300 Z M200,200 V300 L100,400 H0 Z"/></g>' % f)
		"argyle":
			o.append('<path d="M50,0 L100,75 L50,150 L0,75 Z" fill="%s"/><path d="M0,0 L100,150 M100,0 L0,150" fill="none" stroke="%s" stroke-width="%s" stroke-dasharray="6 4"/>' % [f, "#" + fg.darkened(0.45).to_html(false), _u(k)])
		"tartan":
			var pale := "#" + fg.lerp(Color.WHITE, 0.72).to_html(false)
			o.append('<g fill="%s"><path d="M8,0 H46 V100 H8 Z" fill-opacity=".6"/><path d="M0,8 H100 V46 H0 Z" fill-opacity=".6"/></g>' % f)
			o.append('<g fill="%s" fill-opacity=".55"><path d="M62,0 H65 V100 H62 Z M86,0 H89 V100 H86 Z M0,62 H100 V65 H0 Z M0,86 H100 V89 H0 Z"/></g>' % pale)
		"daisy":
			for i in 10:
				o.append('<ellipse cx="50" cy="30" rx="5.5" ry="15" fill="%s" transform="rotate(%s 50 50)"/>' % [f, _n(i * 36.0)])
			o.append('<circle cx="50" cy="50" r="9" fill="#f2b632"/>')
		"sakura":
			for i in 5:
				o.append('<path d="M50,50 C38,42 36,26 45,17 L50,22 L55,17 C64,26 62,42 50,50 Z" fill="%s" stroke="%s" stroke-width="1.2" transform="rotate(%s 50 50)"/>' % [f, g, _n(i * 72.0)])
			o.append('<circle cx="50" cy="50" r="4.5" fill="%s"/>' % ("#" + fg.darkened(0.35).to_html(false)))
		"tulips":
			o.append('<path d="M50,46 V86 M50,82 C36,80 30,68 29,56 C40,60 48,70 50,82 C52,70 60,60 71,56 C70,68 64,80 50,82" fill="#5b8c5a" stroke="#5b8c5a" stroke-width="2.5" stroke-linejoin="round"/>')
			o.append('<path d="M50,50 C33,50 31,34 34,16 L43,27 L50,13 L57,27 L66,16 C69,34 67,50 50,50 Z" fill="%s"/>' % f)
		"vine":
			o.append('<path d="M0,50 C12.5,20 37.5,20 50,50 C62.5,80 87.5,80 100,50" %s stroke-linecap="square"/>' % line)
			for e in [[0.25, 0.28, -60.0], [0.25, 0.28, 150.0], [0.75, 0.72, 30.0], [0.75, 0.72, -120.0], [0.5, 0.5, -20.0], [0.0, 0.5, 200.0], [1.0, 0.5, 200.0]]:
				o.append('<path d="M0,0 C5,-10 15,-10 22,0 C15,7 5,7 0,0 Z" fill="%s" transform="translate(%s %s) rotate(%s)"/>' % [f, _u(e[0]), _u(e[1]), _n(e[2])])
		"sprig":
			o.append('<path d="M30,90 C36,60 50,36 72,14" %s stroke-linecap="round"/>' % line)
			for e in [[0.35, 0.7, -150.0], [0.35, 0.7, 5.0], [0.44, 0.5, -140.0], [0.44, 0.5, 8.0], [0.56, 0.32, -130.0], [0.56, 0.32, 15.0], [0.71, 0.15, -55.0]]:
				o.append('<path d="M0,0 C5,-8 13,-8 20,0 C13,6 5,6 0,0 Z" fill="%s" transform="translate(%s %s) rotate(%s)"/>' % [f, _u(e[0]), _u(e[1]), _n(e[2])])
		"greek_key":
			o.append('<path d="M0,78 H20 V17 H82 V60 H45 V40" %s stroke-linejoin="miter" stroke-linecap="square"/><path d="M0,78 H100" %s/>' % [line, line])
		"quatrefoil":
			o.append('<path d="M50,50 m-16,-16 a17,17 0 1 1 32,0 a17,17 0 1 1 0,32 a17,17 0 1 1 -32,0 a17,17 0 1 1 0,-32 Z" fill="%s"/><circle cx="50" cy="50" r="10" fill="%s"/>' % [f, g])
		"ogee":
			o.append('<path d="M50,0 C50,25 0,25 0,50 C0,75 50,75 50,100 C50,75 100,75 100,50 C100,25 50,25 50,0" %s stroke-linejoin="round"/>' % line)
			o.append('<path d="M50,20 C52,36 70,38 70,50 C70,62 52,64 50,80 C48,64 30,62 30,50 C30,38 48,36 50,20 Z" fill="%s"/><circle cx="0" cy="0" r="7" fill="%s"/><circle cx="100" cy="0" r="7" fill="%s"/><circle cx="0" cy="100" r="7" fill="%s"/><circle cx="100" cy="100" r="7" fill="%s"/>' % [soft, f, f, f, f])
		"fans":
			# de arriba abajo: cada fila tapa la mitad baja de la anterior
			for j in range(-2, 5):
				for i in [-1, 0, 1, 2]:
					var c := Vector2(i + (0.5 if j % 2 != 0 else 0.0), j * 0.25 + 0.25)
					for r in [0.5, 0.37, 0.24, 0.11]:
						o.append('<circle cx="%s" cy="%s" r="%s" fill="%s" stroke="%s" stroke-width="%s"/>' % [_u(c.x), _u(c.y), _u(r), f if r < 0.2 else g, f, _u(k)])
		"damask":
			for sx in [1, -1]:
				o.append('<path transform="translate(50 0) scale(%d 1)" d="M0,6 C10,16 17,24 10,38 C25,29 37,42 29,55 C22,64 10,60 8,52 C10,68 7,82 0,94 Z" fill="%s"/>' % [sx, f])
			o.append('<path d="M50,30 C55,38 55,44 50,50 C45,44 45,38 50,30 Z M50,62 C53,68 53,76 50,82 C47,76 47,68 50,62 Z" fill="%s"/>' % g)
		"azulejo":
			for c in [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)]:
				o.append('<circle cx="%s" cy="%s" r="42" %s/><circle cx="%s" cy="%s" r="30" fill="%s"/><circle cx="%s" cy="%s" r="13" fill="%s"/>' % [_u(c.x), _u(c.y), line, _u(c.x), _u(c.y), mid, _u(c.x), _u(c.y), g])
			for i in 4:
				o.append('<path d="M50,50 C40,36 44,22 50,10 C56,22 60,36 50,50 Z" fill="%s" transform="rotate(%d 50 50)"/>' % [f, i * 90])
			o.append(_poly(_ring(Vector2(0.5, 0.5), 0.1, 4, 0.0), 'fill="%s"' % g))
		"cubes":
			var a := 1.0 / 1.7320508
			for c in [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1.7320508), Vector2(1, 1.7320508), Vector2(0.5, 0.8660254)]:
				var h := _ring(c, a, 6, -PI / 2.0)   # 0 arriba, 1 dcha-arriba, 2 dcha-abajo, 3 abajo…
				o.append(_poly([h[5], h[0], h[1], c], 'fill="%s"' % soft))
				o.append(_poly([h[1], h[2], h[3], c], 'fill="%s"' % f))
				o.append(_poly([h[3], h[4], h[5], c], 'fill="%s"' % mid))
		"herringbone":
			var u := 0.25
			var j := k * u * 0.5
			for m in 4:
				for ox in [-4, 0, 4]:
					for oy in [-4, 0, 4]:
						var x := float(m + ox)
						var y := float(m + oy)
						for r in [Rect2(x, y, 2, 1), Rect2(x + 2, y - 1, 1, 2)]:
							var q := Rect2(r.position * u, r.size * u).grow(-j)
							if q.intersects(Rect2(0, 0, 1, 1)):
								o.append('<rect x="%s" y="%s" width="%s" height="%s" rx="0.6" fill="%s"/>' % [_u(q.position.x), _u(q.position.y), _u(q.size.x), _u(q.size.y), f if r.size.x > r.size.y else mid])
		"basket":
			var w := 0.5 / 3.0
			var j := k * w * 0.5
			for b in [[0.0, 0.0, true], [0.5, 0.0, false], [0.0, 0.5, false], [0.5, 0.5, true]]:
				for i in 3:
					var r := Rect2(b[0], float(b[1]) + i * w, 0.5, w) if b[2] else Rect2(float(b[0]) + i * w, b[1], w, 0.5)
					r = r.grow(-j)
					o.append('<rect x="%s" y="%s" width="%s" height="%s" rx="2" fill="%s"/>' % [_u(r.position.x), _u(r.position.y), _u(r.size.x), _u(r.size.y), f if b[2] else mid])
		"octagons":
			var c := 0.2071068   # corte de la esquina: octógono regular
			for q in [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)]:
				o.append(_poly([q + Vector2(0, -c), q + Vector2(c, 0), q + Vector2(0, c), q + Vector2(-c, 0)], 'fill="%s"' % f))
			o.append('<path d="M%s,0 H%s M%s,100 H%s M0,%s V%s M100,%s V%s" %s/>' % [_u(c), _u(1 - c), _u(c), _u(1 - c), _u(c), _u(1 - c), _u(c), _u(1 - c), line])
		"trihex":
			for c in [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1.7320508), Vector2(1, 1.7320508), Vector2(0.5, 0.8660254)]:
				o.append(_poly(_ring(c, 0.5, 6), 'fill="%s"' % f))
				o.append(_poly(_ring(c, 0.3, 6), 'fill="%s"' % mid))
		"star8":
			var p: Array = []
			for i in 16:
				p.append(Vector2(0.5, 0.5) + Vector2.from_angle(TAU * i / 16.0) * (0.5 if i % 2 == 0 else 0.3826834))
			o.append(_poly(p, 'fill="%s" stroke="%s" stroke-width="%s" stroke-linejoin="round"' % [f, g, _u(k)]))
			o.append(_poly(_ring(Vector2(0.5, 0.5), 0.2, 8, PI / 8.0), 'fill="none" stroke="%s" stroke-width="%s"' % [g, _u(k * 0.7)]))
	return '<g transform="scale(%s)">%s</g>' % [_n(s * 0.01), "".join(o)]

# ── colocación: separación, desplazamiento y simetría ───────────────────────
const SYMMETRY := [["none", "Ninguna"], ["x", "Horizontal"], ["y", "Vertical"], ["xy", "En las dos direcciones"], ["turn", "Media vuelta"]]

## ¿Hay algo que colocar? (si no, el mosaico es el motivo tal cual)
static func arranged(def: Dictionary) -> bool:
	return float(def.get("gap_x", 0.0)) != 0.0 or float(def.get("gap_y", 0.0)) != 0.0 or fposmod(float(def.get("row_shift", 0.0)), 1.0) != 0.0 \
		or fposmod(float(def.get("col_shift", 0.0)), 1.0) != 0.0 or String(def.get("symmetry", "none")) != "none"

## Cuántos motivos lleva el mosaico y de qué tamaño es la casilla.
static func cells(def: Dictionary, motif: Vector2) -> Array:
	var sym := String(def.get("symmetry", "none"))
	var row := fposmod(float(def.get("row_shift", 0.0)), 1.0) != 0.0
	var col := fposmod(float(def.get("col_shift", 0.0)), 1.0) != 0.0 and not row   # una cosa u otra
	var nx := 2 if col or sym in ["x", "xy", "turn"] else 1
	var ny := 2 if row or sym in ["y", "xy"] else 1
	var cell := Vector2(maxf(motif.x + float(def.get("gap_x", 0.0)), 1.0), maxf(motif.y + float(def.get("gap_y", 0.0)), 1.0))
	return [nx, ny, cell]

static func tile_size(def: Dictionary, motif: Vector2) -> Vector2:
	if not arranged(def):
		return motif
	var c := cells(def, motif)
	return Vector2(c[0], c[1]) * (c[2] as Vector2)

## Sitio y volteo de cada motivo: [Transform2D…] (motivo → mosaico), con las
## repeticiones que cruzan el borde.
static func placements(def: Dictionary, motif: Vector2) -> Array:
	var c := cells(def, motif)
	var cell: Vector2 = c[2]
	var tile := Vector2(c[0], c[1]) * cell
	var sym := String(def.get("symmetry", "none"))
	var out: Array = []
	for r in int(c[1]):
		for k in int(c[0]):
			var fx: bool = sym in ["x", "xy"] and k % 2 == 1
			var fy: bool = sym in ["y", "xy"] and r % 2 == 1
			if sym == "turn" and (k + r) % 2 == 1:
				fx = true
				fy = true
			var at := Vector2(k, r) * cell + (cell - motif) * 0.5
			if int(c[1]) == 2 and r % 2 == 1:
				at.x += fposmod(float(def.get("row_shift", 0.0)), 1.0) * cell.x
			elif int(c[0]) == 2 and k % 2 == 1:
				at.y += fposmod(float(def.get("col_shift", 0.0)), 1.0) * cell.y
			var x := Transform2D(Vector2(-1 if fx else 1, 0), Vector2(0, -1 if fy else 1), at + Vector2(motif.x if fx else 0.0, motif.y if fy else 0.0))
			for ox in [-1, 0, 1]:
				for oy in [-1, 0, 1]:
					var o := Vector2(ox, oy) * tile
					if Rect2(at + o, motif).intersects(Rect2(Vector2.ZERO, tile)):
						out.append(Transform2D(x.x, x.y, x.origin + o))
	return out

## Mosaico SVG: `inner` (motivo sin fondo) en todos sus sitios sobre `bg_rect`.
static func arrange_svg(def: Dictionary, motif: Vector2, inner: String, bg: String) -> String:
	var tile := tile_size(def, motif)
	var id := "m%x" % (hash(inner) & 0xffffff)
	var o := PackedStringArray()
	for x in placements(def, motif):
		o.append('<g transform="matrix(%s 0 0 %s %s %s)"><g clip-path="url(#%s)">%s</g></g>' % [_n(x.x.x), _n(x.y.y), _n(x.origin.x), _n(x.origin.y), id, inner])
	var back := '<rect width="%s" height="%s" fill="%s"/>' % [_n(tile.x), _n(tile.y), bg] if bg != "" else ""
	return '<svg xmlns="http://www.w3.org/2000/svg" width="%s" height="%s" viewBox="0 0 %s %s"><defs><clipPath id="%s"><rect width="%s" height="%s"/></clipPath></defs>%s%s</svg>' % [
		_n(tile.x), _n(tile.y), _n(tile.x), _n(tile.y), id, _n(motif.x), _n(motif.y), back, "".join(o)]

## Lo mismo con una imagen (texturas y fotos).
static func arrange_image(def: Dictionary, motif: Vector2, img: Image, px: int, bg: Color) -> Image:
	var tile := tile_size(def, motif)
	var k := float(px) / maxf(tile.x, tile.y)
	var out := Image.create(maxi(1, roundi(tile.x * k)), maxi(1, roundi(tile.y * k)), false, Image.FORMAT_RGBA8)
	out.fill(bg)
	var small := img.duplicate() as Image
	small.convert(Image.FORMAT_RGBA8)
	var sz := Vector2i(maxi(1, ceili(motif.x * k)), maxi(1, ceili(motif.y * k)))
	small.resize(sz.x, sz.y, Image.INTERPOLATE_LANCZOS)
	var flips := {}
	for x in placements(def, motif):
		var key := Vector2i(int(x.x.x), int(x.y.y))
		if not flips.has(key):
			var f := small.duplicate() as Image
			if key.x < 0:
				f.flip_x()
			if key.y < 0:
				f.flip_y()
			flips[key] = f
		var at: Vector2 = x.origin - Vector2(motif.x if key.x < 0 else 0.0, motif.y if key.y < 0 else 0.0)
		out.blend_rect(flips[key], Rect2i(Vector2i.ZERO, sz), Vector2i((at * k).round()))
	return out
