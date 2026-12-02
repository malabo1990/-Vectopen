# =============================================================================
# RUTA: res://script_gdscript/ui/components/rot_ball.gd
# BOLA DE ROTACIÓN 3D (como el cubo de Illustrator / Affinity): un cubo en
# alambre con el giro actual; arrastrar lo gira (horizontal = Y, vertical =
# X, con Mayús = Z). Vista previa al arrastrar y un solo cambio al soltar.
# =============================================================================
extends Control

signal preview(rot: Vector3)
signal committed(before: Vector3, after: Vector3)

var rotation_deg := Vector3.ZERO:
	set(v):
		rotation_deg = v
		queue_redraw()
var accent := Color(0.3, 0.55, 0.95)
var line := Color(0.5, 0.5, 0.55)
var surface := Color(0.95, 0.95, 0.96)
var border := Color(0.8, 0.8, 0.82)
var _drag := false
var _before := Vector3.ZERO

const EDGES := [[0, 1], [1, 3], [3, 2], [2, 0], [4, 5], [5, 7], [7, 6], [6, 4], [0, 4], [1, 5], [2, 6], [3, 7]]
## caras: [vértices, normal]
const FACES := [[[0, 1, 3, 2], Vector3(0, 0, -1)], [[4, 5, 7, 6], Vector3(0, 0, 1)], [[0, 1, 5, 4], Vector3(0, -1, 0)],
	[[2, 3, 7, 6], Vector3(0, 1, 0)], [[0, 2, 6, 4], Vector3(-1, 0, 0)], [[1, 3, 7, 5], Vector3(1, 0, 0)]]

func _init() -> void:
	custom_minimum_size = Vector2(92, 92)
	mouse_default_cursor_shape = Control.CURSOR_MOVE
	tooltip_text = tr("Arrastra para girar (Mayús: girar en Z)")

func _basis() -> Basis:
	return Basis.from_euler(Vector3(deg_to_rad(rotation_deg.x), deg_to_rad(rotation_deg.y), deg_to_rad(rotation_deg.z)))

func _draw() -> void:
	var c := size * 0.5
	var r := minf(size.x, size.y) * 0.5 - 2.0
	draw_circle(c, r, surface)
	draw_arc(c, r, 0, TAU, 64, border, 1.0, true)
	# ecuador y meridiano (guía de la bola)
	draw_arc(c, r * 0.98, 0, TAU, 48, Color(border, 0.5), 1.0, true)
	var b := _basis()
	var s := r * 0.42
	var pts: Array = []
	var zs: Array = []
	for i in 8:
		var v := Vector3(-1 if i & 1 == 0 else 1, -1 if i & 2 == 0 else 1, -1 if i & 4 == 0 else 1)
		var w := b * v
		pts.append(c + Vector2(w.x, -w.y) * s)
		zs.append(w.z)
	# caras que miran a la cámara (la frontal del modelo, en el color de acento)
	for f in FACES:
		var n: Vector3 = b * (f[1] as Vector3)
		if n.z <= 0.02:
			continue
		var poly := PackedVector2Array()
		for k in f[0]:
			poly.append(pts[k])
		var front := (f[1] as Vector3).z > 0.5
		var col := Color(accent, 0.55 * n.z + 0.15) if front else Color(line, 0.10 + 0.12 * n.z)
		draw_colored_polygon(poly, col)
	for e in EDGES:
		var zmid: float = (zs[e[0]] + zs[e[1]]) * 0.5
		draw_line(pts[e[0]], pts[e[1]], Color(line, 0.35 if zmid < 0 else 0.95), 1.2, true)

func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		if ev.pressed:
			_drag = true
			_before = rotation_deg
		elif _drag:
			_drag = false
			if rotation_deg != _before:
				committed.emit(_before, rotation_deg)
		accept_event()
	elif ev is InputEventMouseMotion and _drag:
		var d: Vector2 = ev.relative * 0.8
		var r := rotation_deg
		if ev.shift_pressed:
			r.z = wrapf(r.z - d.x, -180.0, 180.0)
		else:
			r.y = wrapf(r.y + d.x, -180.0, 180.0)
			r.x = clampf(r.x + d.y, -90.0, 90.0)
		rotation_deg = Vector3(roundf(r.x), roundf(r.y), roundf(r.z))
		preview.emit(rotation_deg)
		accept_event()
