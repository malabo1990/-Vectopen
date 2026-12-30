# =============================================================================
# RUTA: res://script_gdscript/tools/move/model3d_param_handles.gd
# TIRADORES PARAMÉTRICOS 3D EN EL LIENZO (2026-12-11), como los de polígonos:
#   · Extruir:     ◆ profundidad (esquina inferior derecha, hacia fuera)
#                  ● bisel (esquina superior izquierda, hacia dentro)
#   · Revolución:  ◆ ángulo (en un arco alrededor) · ◆ lados (arriba, ↑↓)
#                  ◆ eje (borde izquierdo, ←→)
#   · Todos:       ● sombra en el suelo (abajo, ↓ más fuerte; a 0 se apaga)
# Rendimiento: la malla se rehace como mucho cada 30 ms mientras se arrastra
# y siempre al soltar; un paso de Ctrl+Z por arrastre; Esc vuelve atrás.
# =============================================================================
extends RefCounted

const HandleUndo = preload("res://script_gdscript/tools/move/handle_undo.gd")
const Bar = preload("res://script_gdscript/tools/move/model3d_handles.gd")

const GRAB_PX := 9.0
const THROTTLE_MS := 30
const COL := Color(0.95, 0.38, 0.14, 1.0)
const COL_IN := Color(0.16, 0.58, 0.96, 1.0)
const COL_SH := Color(0.35, 0.38, 0.45, 1.0)
const PROPS := ["extrude_depth", "extrude_bevel", "revolve_angle", "revolve_sides", "revolve_axis",
	"ground_shadow", "ground_shadow_strength"]

var model: Node2D = null
var hover := ""
var drag := ""
var _before: Array = []
var _start_gm := Vector2.ZERO
var _start_val := 0.0
var _pending := {}
var _last_apply := 0

static func target(selected: Array) -> Node2D:
	var m := Bar.target(selected)
	if m == null or not m.has_method("is_extruded"):
		return null
	if not (m.is_extruded() or m.is_primitive()):
		return null   # modelos importados y maniquí: sin parámetros de forma
	return m

func _is_revolve() -> bool:
	return String(model.get("mode3d")) == "revolve" and not model.is_primitive()

## Posiciones globales de cada tirador visible.
func points(zoom: float) -> Dictionary:
	var out := {}
	if not is_instance_valid(model):
		return out
	var k := 1.0 / maxf(zoom, 0.0002)
	var r := Bar._model_rect(model)
	var c := r.get_center()
	if not model.is_primitive():
		if _is_revolve():
			var rad := minf(r.size.x, r.size.y) * 0.5 + 14.0 * k
			var a := deg_to_rad(float(model.get("revolve_angle")) - 90.0)
			out["angle"] = c + Vector2(cos(a), sin(a)) * rad
			out["sides"] = Vector2(c.x, r.position.y - 16.0 * k)
			out["axis"] = Vector2(r.position.x - 16.0 * k, c.y)
		else:
			out["depth"] = r.end + Vector2(12.0, 12.0) * k
			var bev := minf(float(model.get("extrude_bevel")) * 0.5, minf(r.size.x, r.size.y) * 0.25)
			out["bevel"] = r.position + Vector2(10.0 * k + bev, 10.0 * k + bev)
	var sh := float(model.get("ground_shadow_strength")) if bool(model.get("ground_shadow")) else 0.0
	out["shadow"] = Vector2(c.x, r.end.y + (14.0 + sh * 40.0) * k)
	return out

func hit(gm: Vector2, zoom: float) -> String:
	var tol_sq := pow(GRAB_PX / maxf(zoom, 0.0002), 2.0)
	var pts := points(zoom)
	for key in pts:
		if gm.distance_squared_to(pts[key]) <= tol_sq:
			return String(key)
	return ""

func label(key: String) -> String:
	if not is_instance_valid(model):
		return ""
	match key:
		"depth": return TranslationServer.translate("Profundidad %d px") % int(roundf(float(model.get("extrude_depth"))))
		"bevel": return TranslationServer.translate("Bisel %d px") % int(roundf(float(model.get("extrude_bevel"))))
		"angle": return TranslationServer.translate("Ángulo %d°") % int(roundf(float(model.get("revolve_angle"))))
		"sides": return TranslationServer.translate("Lados %d (↑↓)") % int(model.get("revolve_sides"))
		"axis": return TranslationServer.translate("Eje %d px (←→)") % int(roundf(float(model.get("revolve_axis"))))
		"shadow":
			return ("Sombra suelo %d%%" % int(roundf(float(model.get("ground_shadow_strength")) * 100.0))) \
				if bool(model.get("ground_shadow")) else "Sombra suelo: arrastra ↓"
	return ""

func begin(key: String, gm: Vector2) -> void:
	drag = key
	_start_gm = gm
	_before = HandleUndo.snapshot([model], [], false, PROPS)
	_pending = {}
	match key:
		"depth": _start_val = float(model.get("extrude_depth"))
		"bevel": _start_val = float(model.get("extrude_bevel"))
		"angle": _start_val = float(model.get("revolve_angle"))
		"sides": _start_val = float(model.get("revolve_sides"))
		"axis": _start_val = float(model.get("revolve_axis"))
		"shadow": _start_val = float(model.get("ground_shadow_strength")) if bool(model.get("ground_shadow")) else 0.0

## `shift`: pasos finos (ángulo de 15 en 15).
func update(gm: Vector2, zoom: float, shift: bool) -> void:
	if drag == "" or not is_instance_valid(model):
		return
	var d := gm - _start_gm             # en px del lienzo
	var ds := d * maxf(zoom, 0.0002)    # en px de pantalla
	match drag:
		"depth":
			_pending["extrude_depth"] = maxf(0.5, roundf(_start_val + (d.x + d.y) * 0.5 * 2.0))
		"bevel":
			_pending["extrude_bevel"] = maxf(0.0, roundf(_start_val + (d.x + d.y) * 0.5 * 2.0))
		"angle":
			var r := Bar._model_rect(model)
			var a := rad_to_deg((gm - r.get_center()).angle()) + 90.0
			a = fposmod(a, 360.0)
			if a < 1.0:
				a = 360.0
			if shift:
				a = maxf(15.0, snappedf(a, 15.0))
			_pending["revolve_angle"] = roundf(a)
		"sides":
			_pending["revolve_sides"] = clampi(int(roundf(_start_val - ds.y / (24.0 if shift else 6.0))), 6, 256)
		"axis":
			_pending["revolve_axis"] = maxf(0.0, roundf(_start_val - d.x))
		"shadow":
			var v := clampf(_start_val + ds.y / 120.0, 0.0, 1.0)
			_pending["ground_shadow"] = v > 0.02
			_pending["ground_shadow_strength"] = snappedf(maxf(v, 0.02), 0.01)
	var now := Time.get_ticks_msec()
	if drag == "shadow" or now - _last_apply >= THROTTLE_MS:
		_flush()
		_last_apply = now

func _flush() -> void:
	for p in _pending:
		if model.get(p) != _pending[p]:
			model.set(p, _pending[p])
	_pending = {}

func finish() -> void:
	if drag == "" or not is_instance_valid(model):
		drag = ""
		return
	_flush()
	var mm := model
	HandleUndo.commit("3D · " + label(drag).get_slice(" ", 0).to_lower(), _before,
		HandleUndo.snapshot([model], [], false, PROPS), func() -> void:
			if is_instance_valid(mm) and mm.has_method("request_render_update"):
				mm.request_render_update())
	drag = ""
	_before = []

func cancel() -> void:
	if drag != "":
		_pending = {}
		HandleUndo.restore(_before)
	drag = ""
	_before = []

# ── dibujo ───────────────────────────────────────────────────────────────────
func draw(c: Node2D, zoom: float) -> void:
	if not is_instance_valid(model):
		return
	var k := 1.0 / maxf(zoom, 0.0002)
	var pts := points(zoom)
	var r := Bar._model_rect(model)
	var cen := c.to_local(r.get_center())
	if pts.has("angle") and (hover == "angle" or drag == "angle"):
		var rad := minf(r.size.x, r.size.y) * 0.5 + 14.0 * k
		c.draw_arc(cen, rad, -PI * 0.5, deg_to_rad(float(model.get("revolve_angle")) - 90.0), 48, Color(COL, 0.45), 2.0 * k, true)
	for key in pts:
		var p := c.to_local(pts[key])
		var on: bool = hover == key or drag == key
		var col := COL_IN if key == "bevel" else (COL_SH if key == "shadow" else COL)
		var rr := (6.4 if on else 4.8) * k
		if key in ["depth", "angle", "sides", "axis"]:
			var dm := PackedVector2Array([p + Vector2(0, -rr), p + Vector2(rr, 0), p + Vector2(0, rr), p + Vector2(-rr, 0)])
			c.draw_colored_polygon(dm, col if on else Color.WHITE)
			c.draw_polyline(dm + PackedVector2Array([dm[0]]), col, (2.0 if on else 1.5) * k, true)
		else:
			c.draw_circle(p, rr, col if on else Color.WHITE)
			c.draw_arc(p, rr, 0.0, TAU, 20, col, (2.0 if on else 1.5) * k, true)
	var act := drag if drag != "" else hover
	var font := ThemeDB.fallback_font
	if act != "" and pts.has(act) and font:
		var txt := label(act)
		var tsz := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11)
		var pad := Vector2(7.0, 4.0)
		var ph: Vector2 = c.to_local(pts[act]) + Vector2(12.0, -10.0) * k
		var box := Rect2(ph, (tsz + pad * 2.0) * k)
		c.draw_rect(box, Color(0.11, 0.12, 0.15, 0.90), true)
		c.draw_rect(box, Color(1, 1, 1, 0.25), false, k)
		c.draw_set_transform(ph + Vector2(pad.x, pad.y + tsz.y * 0.8) * k, 0.0, Vector2(k, k))
		c.draw_string(font, Vector2.ZERO, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.WHITE)
		c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
