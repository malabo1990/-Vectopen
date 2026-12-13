# =============================================================================
# RUTA: res://script_gdscript/tools/move/topology_handles.gd
# TIRADORES DIRECTOS EN EL LIENZO PARA DEFORMACIÓN POR TOPOLOGÍA.
# Dibuja la malla adaptable, las chinchetas (pins), las zonas protegidas
# (círculos rojos rígidos) y el eje de simetría; permite arrastrar pins en vivo.
# =============================================================================
extends RefCounted

const Topo = preload("res://script_gdscript/shapes/topology_deform.gd")
const TextShapeFx = preload("res://script_gdscript/text/text_shape_fx.gd")

const HIT_PX := 13.0
const COL_MESH := Color(0.24, 0.80, 0.62, 0.55)
const COL_PIN := Color(0.98, 0.98, 1.0, 1.0)
const COL_PIN_ACT := Color(0.96, 0.65, 0.14, 1.0)
const COL_EDGE := Color(0.12, 0.16, 0.22, 0.95)
const COL_PROTECT := Color(0.95, 0.32, 0.32, 0.72)
const COL_SYM := Color(0.62, 0.52, 0.98, 0.75)

var host: Node2D = null
var drag_pin_id := ""
var hover_pin_id := ""

static func target(selected: Array) -> Node2D:
	if selected.size() != 1:
		return null
	var n = selected[0]
	if is_instance_valid(n) and n is Node2D and Topo.is_deformed(n) and n.is_visible_in_tree():
		return n as Node2D
	return null

func hit(gp: Vector2, zoom: float) -> String:
	if not is_instance_valid(host) or not Topo.is_deformed(host):
		return ""
	var def: Dictionary = host.get_meta(Topo.META)
	var xf := host.get_global_transform()
	var r := HIT_PX / maxf(zoom, 0.0002)
	for raw in (def.get("pins", []) as Array):
		if raw is Dictionary:
			var wp: Vector2 = xf * (raw["pos"] as Vector2)
			if gp.distance_to(wp) <= r:
				return String(raw.get("id", ""))
	return ""

func begin(pin_id: String) -> void:
	drag_pin_id = pin_id

func update(gp: Vector2) -> void:
	if drag_pin_id == "" or not is_instance_valid(host) or not Topo.is_deformed(host):
		return
	var def: Dictionary = host.get_meta(Topo.META)
	var lp: Vector2 = host.get_global_transform().affine_inverse() * gp
	Topo.move_pin(def, drag_pin_id, lp)
	host.set_meta(Topo.META, def)
	if TextShapeFx.has_shape(host):
		TextShapeFx.sync(host)
	host.queue_redraw()

func finish() -> void:
	drag_pin_id = ""

func draw(c: Node2D, zoom: float) -> void:
	if not is_instance_valid(host) or not is_instance_valid(c) or not Topo.is_deformed(host):
		return
	var def: Dictionary = host.get_meta(Topo.META)
	var xf := host.get_global_transform()
	var z := maxf(zoom, 0.0002)
	var lw := 1.25 / z

	# 1. Malla adaptable (si está en modo "mesh")
	if String(def.get("mode", "mesh")) == "mesh":
		var grid := Topo.build_deformed_grid(def)
		var cols: int = grid["cols"]
		var rows: int = grid["rows"]
		var pts: Array = grid["points"]
		for j in rows:
			for i in cols:
				var idx := j * cols + i
				var p0 := c.to_local(xf * (pts[idx] as Vector2))
				if i + 1 < cols:
					var p1 := c.to_local(xf * (pts[idx + 1] as Vector2))
					c.draw_line(p0, p1, COL_MESH, lw * 0.85, true)
				if j + 1 < rows:
					var p2 := c.to_local(xf * (pts[idx + cols] as Vector2))
					c.draw_line(p0, p2, COL_MESH, lw * 0.85, true)

	# 2. Zonas protegidas (rígidas)
	for raw_z in (def.get("protected_zones", []) as Array):
		if raw_z is Dictionary:
			var cc := c.to_local(xf * (raw_z["center"] as Vector2))
			var rr := float(raw_z.get("radius", 30.0)) * xf.get_scale().x
			c.draw_arc(cc, rr, 0.0, TAU, 32, COL_PROTECT, lw, true)

	# 3. Eje de simetría
	var sym := String(def.get("symmetry", "none"))
	if sym != "none":
		var b: Rect2 = def.get("bounds", Rect2(0, 0, 100, 100))
		var ap := float(def.get("symmetry_pos", b.get_center().x))
		if sym == "vertical":
			c.draw_line(c.to_local(xf * Vector2(ap, b.position.y - 20)), c.to_local(xf * Vector2(ap, b.end.y + 20)), COL_SYM, lw, true)
		else:
			c.draw_line(c.to_local(xf * Vector2(b.position.x - 20, ap)), c.to_local(xf * Vector2(b.end.x + 20, ap)), COL_SYM, lw, true)

	# 4. Chinchetas (pins)
	for raw_p in (def.get("pins", []) as Array):
		if raw_p is Dictionary:
			var pid := String(raw_p.get("id", ""))
			var lp := c.to_local(xf * (raw_p["pos"] as Vector2))
			var act := pid == drag_pin_id or pid == hover_pin_id
			var rad := (6.5 if act else 5.0) / z
			c.draw_circle(lp, rad, COL_PIN_ACT if act else COL_PIN)
			c.draw_arc(lp, rad, 0.0, TAU, 16, COL_EDGE, lw, true)
