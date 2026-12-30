# =============================================================================
# RUTA: res://script_gdscript/tools/move/model3d_handles.gd
# BARRA DE NAVEGACIÓN 3D EN EL LIENZO (2026-12-11), al estilo de Blender.
# Antes el 3D solo se manejaba con atajos ocultos (clic central, Mayús, Ctrl,
# Alt, teclado numérico): con lápiz o ratón sin botón central no había forma.
# Junto al modelo seleccionado, una columna de botones a tamaño fijo:
#   · ARRASTRAR: orbitar · desplazar · zoom · girar la luz
#   · CLIC: perspectiva/ortográfica · encuadrar · restablecer · editar en 3D
# Girar la luz, la proyección y restablecer se deshacen con Ctrl+Z; mirar
# alrededor (órbita, desplazar, zoom) es navegación y no deja paso.
# =============================================================================
extends RefCounted

const HandleUndo = preload("res://script_gdscript/tools/move/handle_undo.gd")

const BTN := 22.0       # px de pantalla (compacta)
const GAP := 1.0
const MARGIN := 12.0
# tema claro (blanco), como las píldoras de medida del lienzo
const COL_BG := Color(1.0, 1.0, 1.0, 0.97)
const COL_HI := Color(0.92, 0.94, 0.97, 1.0)
const COL_BD := Color(0.80, 0.82, 0.86, 1.0)
const COL_ICON := Color(0.22, 0.25, 0.30, 1.0)
const COL_ACT := Color(0.95, 0.45, 0.10, 1.0)
const COL_TIP_TXT := Color(0.14, 0.16, 0.20, 1.0)

## [id, ayuda, arrastrable]
const ITEMS := [
	["orbit", "Orbitar (arrastra) · también clic central", true],
	["pan", "Desplazar la vista (arrastra) · Mayús + clic central", true],
	["zoom", "Zoom de cámara (arrastra arriba/abajo) · rueda", true],
	["light", "Girar la luz (arrastra) · Alt + clic central", true],
	["", "", false],
	["ortho", "Perspectiva / ortográfica (5)", false],
	["frame", "Encuadrar el modelo (F)", false],
	["reset", "Restablecer la vista (Inicio)", false],
	["edit", "Editar en 3D: posar y vistas (doble clic) · Esc sale", false],
]

var model: Node2D = null
var hover := ""
var drag := ""
var _last := Vector2.ZERO
var _before: Array = []

static func target(selected: Array) -> Node2D:
	if selected.size() != 1:
		return null
	var n = selected[0]
	if is_instance_valid(n) and n is Node2D and n.has_method("rotate_orbit") and (n as Node2D).is_visible_in_tree():
		return n as Node2D
	return null

## Rectángulo global del modelo (sus cuatro esquinas transformadas).
static func _model_rect(m: Node2D) -> Rect2:
	var sz: Vector2 = m.get("size") if "size" in m else Vector2(200, 200)
	var xf := m.get_global_transform()
	var r := Rect2(xf * (-sz * 0.5), Vector2.ZERO)
	for corner in [Vector2(sz.x, -sz.y) * 0.5, sz * 0.5, Vector2(-sz.x, sz.y) * 0.5]:
		r = r.expand(xf * corner)
	return r

## Rectángulos (en coordenadas globales) de cada botón.
static func layout(m: Node2D, zoom: float) -> Dictionary:
	var out := {}
	if not is_instance_valid(m):
		return out
	var z := maxf(zoom, 0.0002)
	var r := _model_rect(m)
	var x := r.end.x + MARGIN / z
	var y := r.position.y
	for it in ITEMS:
		var id := String(it[0])
		if id == "":
			y += 5.0 / z
			continue
		out[id] = Rect2(Vector2(x, y), Vector2(BTN, BTN) / z)
		y += (BTN + GAP) / z
	return out

func hit(gp: Vector2, zoom: float) -> String:
	if not is_instance_valid(model):
		return ""
	var lay := layout(model, zoom)
	for id in lay:
		if (lay[id] as Rect2).grow(2.0 / maxf(zoom, 0.0002)).has_point(gp):
			return String(id)
	return ""

static func is_drag_item(id: String) -> bool:
	for it in ITEMS:
		if String(it[0]) == id:
			return bool(it[2])
	return false

static func help(id: String) -> String:
	for it in ITEMS:
		if String(it[0]) == id:
			return TranslationServer.translate(String(it[1]))
	return ""

## Pulsar un botón. `tool` = la herramienta Mover (para entrar/salir del 3D).
func press(id: String, gp: Vector2, tool: Object) -> void:
	if not is_instance_valid(model):
		return
	if is_drag_item(id):
		drag = id
		_last = gp
		_before = HandleUndo.snapshot([model], [], false, ["light_rotation"]) if id == "light" else []
		if model.has_method("begin_interactive_orbit"):
			model.begin_interactive_orbit()
		return
	match id:
		"ortho":
			var b := HandleUndo.snapshot([model], [], false, ["camera_ortho"])
			model.toggle_ortho()
			var mm := model
			HandleUndo.commit("3D · proyección", b, HandleUndo.snapshot([model], [], false, ["camera_ortho"]), func() -> void:
				if is_instance_valid(mm) and mm.has_method("request_render_update"):
					mm.request_render_update())
		"frame":
			model.frame_model()
		"reset":
			load("res://script_gdscript/shapes/VectorModel3D.gd").reset_view_undoable([model])
		"edit":
			if tool != null:
				if is_instance_valid(tool.get("active_3d_model")):
					tool.call("_exit_3d_mode")
				else:
					tool.call("_enter_3d_mode", model)

## Arrastre: `screen_delta` en píxeles de pantalla.
func update(gp: Vector2, zoom: float) -> void:
	if drag == "" or not is_instance_valid(model):
		return
	var d := (gp - _last) * maxf(zoom, 0.0002)
	_last = gp
	match drag:
		"orbit": model.rotate_orbit(d.x, d.y)
		"pan": model.pan_view(d.x, d.y)
		"zoom": model.zoom_camera(-d.y * 0.05)
		"light": model.rotate_light(d.x, d.y)

func finish() -> void:
	if drag == "":
		return
	if is_instance_valid(model):
		if model.has_method("end_interactive_orbit"):
			model.end_interactive_orbit()
		if drag == "light" and not _before.is_empty():
			var mm := model
			HandleUndo.commit("3D · girar luz", _before, HandleUndo.snapshot([model], [], false, ["light_rotation"]), func() -> void:
				if is_instance_valid(mm) and mm.has_method("request_render_update"):
					mm.request_render_update())
	drag = ""
	_before = []

func cancel() -> void:
	if drag == "light" and not _before.is_empty():
		HandleUndo.restore(_before)
	if is_instance_valid(model) and model.has_method("end_interactive_orbit"):
		model.end_interactive_orbit()
	drag = ""
	_before = []

# ── dibujo (tamaño fijo en pantalla) ─────────────────────────────────────────
func draw(c: Node2D, zoom: float, editing_3d: bool) -> void:
	if not is_instance_valid(model) or not is_instance_valid(c):
		return
	var z := maxf(zoom, 0.0002)
	var lay := layout(model, z)
	if lay.is_empty():
		return
	# dos tarjetas blancas (arrastrar · pulsar) con sombra suave
	for grp in [["orbit", "light"], ["ortho", "edit"]]:
		var a: Rect2 = lay[grp[0]]
		var b: Rect2 = lay[grp[1]]
		var card := Rect2(c.to_local(a.position) - Vector2(2, 2) / z, (b.end - a.position) + Vector2(4, 4) / z)
		c.draw_rect(Rect2(card.position + Vector2(0, 1.5) / z, card.size), Color(0, 0, 0, 0.12), true)
		c.draw_rect(card, COL_BG, true)
		c.draw_rect(card, COL_BD, false, 1.0 / z)
	for id in lay:
		var rr: Rect2 = lay[id]
		var lr := Rect2(c.to_local(rr.position), rr.size)
		var active: bool = id == drag or (id == "edit" and editing_3d) or (id == "ortho" and bool(model.get("camera_ortho")))
		if id == hover or id == drag or active:
			c.draw_rect(lr.grow(-1.0 / z), COL_HI, true)
		_icon(c, String(id), lr.get_center(), (BTN * 0.26) / z, 1.25 / z, COL_ACT if active else COL_ICON)
	# ayuda del botón bajo el ratón
	var hid := drag if drag != "" else hover
	if hid != "" and lay.has(hid):
		var font := ThemeDB.fallback_font
		if font:
			var txt := help(hid)
			var fs := 11
			var tsz := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs) / z
			var hr: Rect2 = lay[hid]
			var pos := c.to_local(Vector2(hr.end.x + 8.0 / z, hr.position.y + (hr.size.y - tsz.y) * 0.5))
			var box := Rect2(pos - Vector2(6, 4) / z, tsz + Vector2(12, 8) / z)
			c.draw_rect(box, COL_BG, true)
			c.draw_rect(box, COL_BD, false, 1.0 / z)
			c.draw_set_transform(pos + Vector2(0.0, tsz.y * 0.8), 0.0, Vector2(1.0 / z, 1.0 / z))
			c.draw_string(font, Vector2.ZERO, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, COL_TIP_TXT)
			c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

## Iconos dibujados con líneas (no dependen de la fuente ni del tema).
static func _icon(c: Node2D, id: String, p: Vector2, r: float, w: float, col: Color) -> void:
	match id:
		"orbit":
			c.draw_arc(p, r, deg_to_rad(-200), deg_to_rad(80), 18, col, w, true)
			var tip := p + Vector2(cos(deg_to_rad(80)), sin(deg_to_rad(80))) * r
			c.draw_line(tip, tip + Vector2(-r * 0.55, -r * 0.05), col, w, true)
			c.draw_line(tip, tip + Vector2(r * 0.05, -r * 0.55), col, w, true)
			c.draw_circle(p, r * 0.22, col)
		"pan":
			for dv in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
				var e: Vector2 = p + dv * r
				c.draw_line(p, e, col, w, true)
				var side: Vector2 = Vector2(-dv.y, dv.x) * r * 0.32
				c.draw_line(e, e - dv * r * 0.35 + side, col, w, true)
				c.draw_line(e, e - dv * r * 0.35 - side, col, w, true)
		"zoom":
			var cc := p + Vector2(-r * 0.2, -r * 0.2)
			c.draw_arc(cc, r * 0.62, 0.0, TAU, 20, col, w, true)
			c.draw_line(cc + Vector2(r * 0.44, r * 0.44), p + Vector2(r, r), col, w * 1.4, true)
			c.draw_line(cc - Vector2(r * 0.3, 0), cc + Vector2(r * 0.3, 0), col, w, true)
			c.draw_line(cc - Vector2(0, r * 0.3), cc + Vector2(0, r * 0.3), col, w, true)
		"light":
			c.draw_circle(p, r * 0.38, col)
			for i in 8:
				var a := TAU * float(i) / 8.0
				var dv2 := Vector2(cos(a), sin(a))
				c.draw_line(p + dv2 * r * 0.6, p + dv2 * r, col, w, true)
		"ortho":
			# cubo en alambre: proyección
			var s := r * 0.7
			var o := Vector2(r * 0.35, -r * 0.35)
			var f := Rect2(p - Vector2(s, s) - o * 0.5, Vector2(s, s) * 2.0)
			c.draw_rect(f, col, false, w)
			c.draw_rect(Rect2(f.position + o, f.size), col, false, w)
			for k in [f.position, Vector2(f.end.x, f.position.y), f.end, Vector2(f.position.x, f.end.y)]:
				c.draw_line(k, k + o, col, w, true)
		"frame":
			var q := r * 0.95
			var l := r * 0.45
			for sx in [-1.0, 1.0]:
				for sy in [-1.0, 1.0]:
					var k2 := p + Vector2(sx, sy) * q
					c.draw_line(k2, k2 - Vector2(sx * l, 0), col, w, true)
					c.draw_line(k2, k2 - Vector2(0, sy * l), col, w, true)
			c.draw_circle(p, r * 0.18, col)
		"reset":
			# casita
			var roof := PackedVector2Array([p + Vector2(-r, -r * 0.05), p + Vector2(0, -r), p + Vector2(r, -r * 0.05)])
			c.draw_polyline(roof, col, w, true)
			c.draw_rect(Rect2(p + Vector2(-r * 0.7, -r * 0.05), Vector2(r * 1.4, r * 0.95)), col, false, w)
		"edit":
			# cubo con un lápiz: editar en 3D
			var s2 := r * 0.62
			var top := PackedVector2Array([p + Vector2(0, -s2 * 1.4), p + Vector2(s2 * 1.2, -s2 * 0.7), p + Vector2(0, 0), p + Vector2(-s2 * 1.2, -s2 * 0.7), p + Vector2(0, -s2 * 1.4)])
			c.draw_polyline(top, col, w, true)
			c.draw_line(p + Vector2(-s2 * 1.2, -s2 * 0.7), p + Vector2(-s2 * 1.2, s2 * 0.7), col, w, true)
			c.draw_line(p + Vector2(s2 * 1.2, -s2 * 0.7), p + Vector2(s2 * 1.2, s2 * 0.7), col, w, true)
			c.draw_line(p, p + Vector2(0, s2 * 1.4), col, w, true)
			c.draw_line(p + Vector2(-s2 * 1.2, s2 * 0.7), p + Vector2(0, s2 * 1.4), col, w, true)
			c.draw_line(p + Vector2(s2 * 1.2, s2 * 0.7), p + Vector2(0, s2 * 1.4), col, w, true)
