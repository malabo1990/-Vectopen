## Iconos del panel Contenedor, dibujados con líneas (estilo Penpot / Figma):
## toman el color del texto del botón, así siguen al tema y al estado activo.
## Se dibujan en una rejilla de 16 × 16 centrada en el control.
extends RefCounted

## Dibuja el icono `id` en `c` cada vez que el control se pinta. `id` puede
## cambiar con set_meta("layout_icon", …); «turn» lo gira 90° (modo columna).
static func attach(c: Control, id: String) -> void:
	c.set_meta(&"layout_icon", id)
	c.draw.connect(func() -> void: _paint(c))

## Dentro de un campo: el icono va pegado a la izquierda, no centrado.
static func attach_left(c: Control, id: String) -> void:
	c.set_meta(&"layout_icon_left", true)
	attach(c, id)

static func set_turn(c: Control, on: bool) -> void:
	if bool(c.get_meta(&"layout_icon_turn", false)) != on:
		c.set_meta(&"layout_icon_turn", on)
		c.queue_redraw()

static func _color(c: Control) -> Color:
	if c is Button:
		var b := c as Button
		if b.disabled:
			return b.get_theme_color("font_disabled_color")
		# mismo contraste que el texto del panel, también sin activar (lo activo
		# se distingue por el fondo del botón)
		return ProUIStyle.col("PANEL_TEXT")
	return ProUIStyle.col("TEXT_SECONDARY")

static func _paint(c: Control) -> void:
	var k := 1.0
	var at := c.size * 0.5
	if c.has_meta(&"layout_icon_left"):
		at.x = 15.0
	var xf := Transform2D(0.0, Vector2(k, k), 0.0, (at - Vector2(8, 8)).round())
	if bool(c.get_meta(&"layout_icon_turn", false)):
		# transponer: lo horizontal pasa a vertical
		xf = Transform2D(Vector2(0, k), Vector2(k, 0), xf.origin)
	c.draw_set_transform_matrix(xf)
	var col := _color(c)
	var soft := Color(col, col.a * 0.45)
	var line := func(x1: float, y1: float, x2: float, y2: float, cl: Color = col, w: float = 1.5) -> void:
		c.draw_line(Vector2(x1, y1), Vector2(x2, y2), cl, w, true)
	var box := func(x: float, y: float, w: float, h: float, cl: Color = col) -> void:
		c.draw_rect(Rect2(x, y, w, h), cl)
	var frame := func(x: float, y: float, w: float, h: float, cl: Color = col) -> void:
		c.draw_rect(Rect2(x, y, w, h), cl, false, 1.3)
	var arrow := func(from: Vector2, to: Vector2) -> void:
		var d := (to - from).normalized() * 3.5
		c.draw_line(from, to, col, 1.5, true)
		c.draw_polyline(PackedVector2Array([to - d.rotated(0.75), to, to - d.rotated(-0.75)]), col, 1.5, true)
	match String(c.get_meta(&"layout_icon", "")):
		"dot":
			# cuadrícula de alineación: punto; el elegido, tres barras
			if c is Button and (c as Button).button_pressed:
				c.draw_circle(Vector2(8, 8), 4.0, col)
			else:
				c.draw_circle(Vector2(8, 8), 1.6, ProUIStyle.col("TEXT_SECONDARY"))
		"row": arrow.call(Vector2(2, 8), Vector2(14, 8))
		"column": arrow.call(Vector2(8, 2), Vector2(8, 14))
		"grid":
			for p in [Vector2(2, 2), Vector2(9, 2), Vector2(2, 9), Vector2(9, 9)]: frame.call(p.x, p.y, 5.0, 5.0)
		"wrap":
			c.draw_polyline(PackedVector2Array([Vector2(2, 4), Vector2(13, 4), Vector2(13, 11), Vector2(5, 11)]), col, 1.5, true)
			arrow.call(Vector2(8, 11), Vector2(3, 11))
		"reverse":
			arrow.call(Vector2(2, 5), Vector2(14, 5))
			arrow.call(Vector2(14, 11), Vector2(2, 11))
		"auto":
			# el marco abraza al contenido
			frame.call(5.0, 5.0, 6.0, 6.0, soft)
			line.call(1.0, 2.0, 1.0, 14.0); line.call(15.0, 2.0, 15.0, 14.0)
			line.call(2.0, 8.0, 5.0, 8.0); line.call(11.0, 8.0, 14.0, 8.0)
		"presets":
			frame.call(2.0, 2.0, 12.0, 3.5); frame.call(2.0, 8.0, 5.0, 6.0); frame.call(9.0, 8.0, 5.0, 6.0)
		"release":
			for i in 4:
				var a := Vector2(2, 2) if i == 0 else (Vector2(14, 2) if i == 1 else (Vector2(14, 14) if i == 2 else Vector2(2, 14)))
				line.call(a.x, a.y, a.x + (4.0 if a.x < 8.0 else -4.0), a.y)
				line.call(a.x, a.y, a.x, a.y + (4.0 if a.y < 8.0 else -4.0))
			line.call(5.5, 5.5, 10.5, 10.5); line.call(10.5, 5.5, 5.5, 10.5)
		"dist_normal":
			line.call(2.0, 2.0, 2.0, 14.0, soft)
			box.call(4.0, 4.0, 3.0, 8.0); box.call(8.5, 4.0, 3.0, 8.0)
		"dist_between":
			line.call(1.0, 2.0, 1.0, 14.0, soft); line.call(15.0, 2.0, 15.0, 14.0, soft)
			box.call(2.0, 4.0, 3.0, 8.0); box.call(11.0, 4.0, 3.0, 8.0)
		"dist_around":
			line.call(1.0, 2.0, 1.0, 14.0, soft); line.call(15.0, 2.0, 15.0, 14.0, soft)
			box.call(3.2, 4.0, 3.0, 8.0); box.call(9.8, 4.0, 3.0, 8.0)
			line.call(8.0, 2.0, 8.0, 14.0, soft, 1.0)
		"dist_evenly":
			line.call(1.0, 2.0, 1.0, 14.0, soft); line.call(15.0, 2.0, 15.0, 14.0, soft)
			box.call(4.0, 4.0, 2.7, 8.0); box.call(9.3, 4.0, 2.7, 8.0)
		"stretch":
			line.call(2.0, 1.0, 14.0, 1.0, soft); line.call(2.0, 15.0, 14.0, 15.0, soft)
			box.call(3.5, 2.5, 3.0, 11.0); box.call(9.5, 2.5, 3.0, 11.0)
		"gap":
			frame.call(1.0, 3.0, 4.0, 10.0, soft); frame.call(11.0, 3.0, 4.0, 10.0, soft)
			line.call(8.0, 3.0, 8.0, 13.0, col, 2.0)
		"row_gap":
			frame.call(3.0, 1.0, 10.0, 4.0, soft); frame.call(3.0, 11.0, 10.0, 4.0, soft)
			line.call(3.0, 8.0, 13.0, 8.0, col, 2.0)
		"pad":
			frame.call(1.5, 1.5, 13.0, 13.0); box.call(5.0, 5.0, 6.0, 6.0, soft)
		"pad_sides":
			line.call(4.0, 1.5, 12.0, 1.5); line.call(4.0, 14.5, 12.0, 14.5)
			line.call(1.5, 4.0, 1.5, 12.0); line.call(14.5, 4.0, 14.5, 12.0)
		"pad_top", "pad_right", "pad_bottom", "pad_left":
			frame.call(2.0, 2.0, 12.0, 12.0, soft)
			match String(c.get_meta(&"layout_icon")):
				"pad_top": line.call(2.0, 2.5, 14.0, 2.5, col, 2.5)
				"pad_right": line.call(13.5, 2.0, 13.5, 14.0, col, 2.5)
				"pad_bottom": line.call(2.0, 13.5, 14.0, 13.5, col, 2.5)
				_: line.call(2.5, 2.0, 2.5, 14.0, col, 2.5)
		"columns":
			frame.call(1.5, 2.0, 13.0, 12.0); line.call(6.0, 2.0, 6.0, 14.0); line.call(10.3, 2.0, 10.3, 14.0)
		"wrap_width", "grow":
			line.call(1.0, 3.0, 1.0, 13.0); line.call(15.0, 3.0, 15.0, 13.0)
			arrow.call(Vector2(8, 8), Vector2(13, 8)); arrow.call(Vector2(8, 8), Vector2(3, 8))
		"tracks":
			frame.call(1.0, 3.0, 3.5, 10.0); frame.call(6.0, 3.0, 9.0, 10.0)
		"stroke_width":
			line.call(2.0, 3.0, 14.0, 3.0, col, 1.0); line.call(2.0, 7.0, 14.0, 7.0, col, 2.0); line.call(2.0, 12.0, 14.0, 12.0, col, 3.5)
		"radius":
			c.draw_arc(Vector2(11, 11), 8.0, PI, PI * 1.5, 12, col, 1.6, true)
			line.call(3.0, 11.0, 3.0, 14.0); line.call(11.0, 3.0, 14.0, 3.0)
		"prev": arrow.call(Vector2(13, 8), Vector2(3, 8))
		"next": arrow.call(Vector2(3, 8), Vector2(13, 8))
		"fill":
			frame.call(1.0, 2.0, 14.0, 12.0); box.call(3.0, 4.0, 10.0, 8.0)
		"absolute":
			frame.call(1.5, 5.0, 9.5, 9.5, soft); box.call(7.0, 1.5, 7.5, 7.5)
		"col_span":
			frame.call(1.5, 2.0, 13.0, 12.0, soft); box.call(3.0, 5.0, 10.0, 6.0)
		"row_span":
			frame.call(2.0, 1.5, 12.0, 13.0, soft); box.call(5.0, 3.0, 6.0, 10.0)
		"margin":
			box.call(5.0, 5.0, 6.0, 6.0)
			for q in [2.0, 6.5, 11.0]:
				line.call(q, 1.5, q + 3.0, 1.5); line.call(q, 14.5, q + 3.0, 14.5)
				line.call(1.5, q, 1.5, q + 3.0); line.call(14.5, q, 14.5, q + 3.0)
		"min":
			line.call(8.0, 2.0, 8.0, 14.0, soft)
			arrow.call(Vector2(1, 8), Vector2(6, 8)); arrow.call(Vector2(15, 8), Vector2(10, 8))
		"max":
			line.call(1.0, 2.0, 1.0, 14.0); line.call(15.0, 2.0, 15.0, 14.0)
			box.call(3.5, 5.0, 9.0, 6.0, soft)
		"self_auto":
			line.call(2.0, 8.0, 5.0, 8.0); line.call(6.5, 8.0, 9.5, 8.0); line.call(11.0, 8.0, 14.0, 8.0)
		"self_start":
			line.call(2.0, 2.0, 14.0, 2.0); box.call(5.5, 4.0, 5.0, 7.0)
		"self_center":
			line.call(1.0, 8.0, 15.0, 8.0, soft); box.call(5.5, 4.0, 5.0, 8.0)
		"self_end":
			line.call(2.0, 14.0, 14.0, 14.0); box.call(5.5, 5.0, 5.0, 7.0)
		"self_stretch":
			line.call(2.0, 1.5, 14.0, 1.5); line.call(2.0, 14.5, 14.0, 14.5); box.call(5.5, 3.5, 5.0, 9.0)
	c.draw_set_transform_matrix(Transform2D.IDENTITY)
