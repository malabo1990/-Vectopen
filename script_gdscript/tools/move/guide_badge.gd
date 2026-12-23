extends RefCounted
## INSIGNIAS de los tiradores de guía (texto en curva, ángulos de un círculo):
## un disco con sombra, borde blanco y un dibujo propio. Inicio = verde ▶,
## final = rojo ■, deslizar / girar = azul, distancia = naranja. Cada una se
## distingue también por su dibujo, no solo por el color.

const START := Color(0.09, 0.64, 0.33)
const END := Color(0.88, 0.18, 0.20)
const SLIDE := Color(0.16, 0.47, 0.95)
const DIST := Color(0.93, 0.50, 0.05)
const R_PX := 10.0

static func color_of(kind: String) -> Color:
	match kind:
		"start": return START
		"end": return END
		"dist": return DIST
	return SLIDE

## `at` y `dir` en el espacio de `c`; `k` = unidades por píxel de pantalla;
## `anchor`: punto de la curva al que pertenece (con su palito), o null.
static func draw(c: CanvasItem, kind: String, at: Vector2, dir: Vector2, k: float, on: bool, anchor: Variant = null, r_px: float = R_PX) -> void:
	var col := color_of(kind)
	var r := r_px * k * (1.18 if on else 1.0)
	if anchor is Vector2:
		var a: Vector2 = anchor
		c.draw_line(a, at, Color(1, 1, 1, 0.9), 3.5 * k, true)
		c.draw_line(a, at, col, 1.75 * k, true)
		c.draw_circle(a, 4.0 * k, Color.WHITE, true, -1.0, true)
		c.draw_circle(a, 2.75 * k, col, true, -1.0, true)
	if on:
		c.draw_circle(at, r + 5.0 * k, Color(col, 0.22), true, -1.0, true)
	c.draw_circle(at + Vector2(0, 1.5 * k), r + 2.5 * k, Color(0, 0, 0, 0.16), true, -1.0, true)
	c.draw_circle(at, r + 1.75 * k, Color.WHITE, true, -1.0, true)
	c.draw_circle(at, r, col.lightened(0.08) if on else col, true, -1.0, true)
	var u := dir.normalized() if dir != Vector2.ZERO else Vector2.RIGHT
	var v := Vector2(-u.y, u.x)
	var g := r * 0.5
	match kind:
		"start":   # ▶ hacia donde se lee
			c.draw_colored_polygon(PackedVector2Array([at + u * g * 1.15, at - u * g * 0.7 + v * g, at - u * g * 0.7 - v * g]), Color.WHITE)
		"end":   # ■ parada
			var s := g * 0.8
			c.draw_colored_polygon(PackedVector2Array([at + (u + v) * s, at + (u - v) * s, at - (u + v) * s, at + (v - u) * s]), Color.WHITE)
		_:   # ◀ ▶ a lo largo de `dir`
			for sg: float in [1.0, -1.0]:
				c.draw_colored_polygon(PackedVector2Array([at + u * sg * g * 1.35, at + u * sg * g * 0.35 + v * g * 0.75, at + u * sg * g * 0.35 - v * g * 0.75]), Color.WHITE)

## Separa dos insignias que caerían una encima de otra, sin saltos: cuánto se
## aparta cada una (px) si están a `d` px.
static func spread(d: float, r_px: float = R_PX) -> float:
	return maxf(0.0, (r_px * 2.0 + 7.0) - d) * 0.5
