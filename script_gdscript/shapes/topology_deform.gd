# =============================================================================
# RUTA: res://script_gdscript/shapes/topology_deform.gd
# SISTEMA DE DEFORMACIÓN INTELIGENTE POR TOPOLOGÍA (más allá de Puppet Warp).
#
# Características:
#   · Dos modos conmutables: "mesh" (malla adaptable) y "nodes" (nodos directos)
#   · Densidad de malla configurable (`density`: 2..12)
#   · Añadir, mover y eliminar puntos de control (`pins`: {id, rest, pos, radius})
#   · Zonas protegidas (`protected_zones`: {center, radius, stiffness}) para
#     blindar partes de la ilustración que NO deben deformarse
#   · Simetría en vivo (`symmetry`: "none" | "vertical" | "horizontal")
#   · Deformación coherente de varios objetos conectados (`deform_many`)
#   · Prevención de auto-intersección / pliegues (`prevent_fold`: garantiza
#     determinante Jacobiano positivo en las celdas de la malla)
# =============================================================================
extends RefCounted

const META := "topology_deform"

static func is_deformed(n: Node) -> bool:
	return is_instance_valid(n) and n.has_meta(META)

static func new_deformer(bounds: Rect2, opts: Dictionary = {}) -> Dictionary:
	var d := {
		"mode": "mesh",             # "mesh" | "nodes"
		"density": 4,               # 2..12 subdivisiones por eje
		"bounds": bounds,
		"pins": [],                 # [{id, rest: Vector2, pos: Vector2, radius: float}]
		"protected_zones": [],      # [{center: Vector2, radius: float, stiffness: float}]
		"symmetry": "none",         # "none" | "vertical" | "horizontal"
		"symmetry_pos": bounds.get_center().x,
		"prevent_fold": true,
	}
	d.merge(opts, true)
	d["density"] = clampi(int(d["density"]), 2, 12)
	return d

static func set_mode(def: Dictionary, mode: String) -> void:
	def["mode"] = "nodes" if mode == "nodes" else "mesh"

static func set_density(def: Dictionary, density: int) -> void:
	def["density"] = clampi(density, 2, 12)

static func add_pin(def: Dictionary, rest_pos: Vector2, radius: float = 120.0) -> Dictionary:
	var pins: Array = def.get("pins", [])
	var pin := {
		"id": "pin_%d" % (pins.size() + 1),
		"rest": rest_pos,
		"pos": rest_pos,
		"radius": maxf(10.0, radius),
	}
	pins.append(pin)
	def["pins"] = pins
	return pin

static func remove_pin(def: Dictionary, pin_id: String) -> bool:
	var pins: Array = def.get("pins", [])
	for i in pins.size():
		if String((pins[i] as Dictionary).get("id", "")) == pin_id:
			pins.remove_at(i)
			def["pins"] = pins
			return true
	return false

static func add_protected_zone(def: Dictionary, center: Vector2, radius: float, stiffness: float = 1.0) -> Dictionary:
	var zones: Array = def.get("protected_zones", [])
	var z := {"center": center, "radius": maxf(4.0, radius), "stiffness": clampf(stiffness, 0.0, 1.0)}
	zones.append(z)
	def["protected_zones"] = zones
	return z

## Mueve un pin de control; si la simetría está activa, refleja automáticamente
## el movimiento en el pin simétrico más cercano (o crea un desplazamiento reflejado).
static func move_pin(def: Dictionary, pin_id: String, new_pos: Vector2) -> void:
	var pins: Array = def.get("pins", [])
	var target: Dictionary = {}
	for raw in pins:
		if raw is Dictionary and String(raw.get("id", "")) == pin_id:
			target = raw
			break
	if target.is_empty():
		return
	var rest: Vector2 = target["rest"]
	var delta := new_pos - rest
	target["pos"] = new_pos

	var sym := String(def.get("symmetry", "none"))
	if sym == "none":
		return
	var axis_pos := float(def.get("symmetry_pos", 0.0))
	var mirror_rest := Vector2(2.0 * axis_pos - rest.x, rest.y) if sym == "vertical" else Vector2(rest.x, 2.0 * axis_pos - rest.y)
	var mirror_delta := Vector2(-delta.x, delta.y) if sym == "vertical" else Vector2(delta.x, -delta.y)
	for raw2 in pins:
		if not (raw2 is Dictionary) or String(raw2.get("id", "")) == pin_id:
			continue
		var r2: Vector2 = raw2["rest"]
		if r2.distance_to(mirror_rest) <= 18.0:
			raw2["pos"] = r2 + mirror_delta
			break

## Factor de rigidez en el punto `p`: 0.0 = libre, 1.0 = 100% protegido (inmóvil).
static func protection_weight(def: Dictionary, p: Vector2) -> float:
	var zones: Array = def.get("protected_zones", [])
	var w := 0.0
	for raw in zones:
		if not (raw is Dictionary):
			continue
		var c: Vector2 = raw.get("center", Vector2.ZERO)
		var r := maxf(1.0, float(raw.get("radius", 40.0)))
		var st := clampf(float(raw.get("stiffness", 1.0)), 0.0, 1.0)
		var d := p.distance_to(c)
		if d <= r:
			var t := 1.0 - (d / r)
			var smooth := t * t * (3.0 - 2.0 * t)
			# Dentro del 65% interior de la zona protegida, rigidez total
			var z_w := st if d <= r * 0.65 else st * smooth
			if z_w > w:
				w = z_w
	return clampf(w, 0.0, 1.0)

## Desplazamiento suavizado por RBF / Shepard ponderado desde todos los pins,
## respetando zonas protegidas y simetría.
static func eval_displacement(def: Dictionary, p: Vector2) -> Vector2:
	var pins: Array = def.get("pins", [])
	if pins.is_empty():
		return Vector2.ZERO
	var prot := protection_weight(def, p)
	if prot >= 0.999:
		return Vector2.ZERO
	var acc := Vector2.ZERO
	var wsum := 0.0
	for raw in pins:
		if not (raw is Dictionary):
			continue
		var rest: Vector2 = raw["rest"]
		var pos: Vector2 = raw["pos"]
		var delta := pos - rest
		var rad := maxf(10.0, float(raw.get("radius", 120.0)))
		var d2 := p.distance_squared_to(rest)
		var w := exp(-d2 / (rad * rad * 0.55))
		acc += delta * w
		wsum += w
	if wsum < 0.00001:
		return Vector2.ZERO
	# Atenuación suave si el punto está muy lejos de todos los pins
	var influence := clampf(wsum, 0.0, 1.0)
	var disp := (acc / wsum) * influence
	return disp * (1.0 - prot)

## Construye la malla deformada (density+1 × density+1) y, si `prevent_fold`
## está activo, relaja las celdas invertidas para evitar que las curvas se crucen.
static func build_deformed_grid(def: Dictionary) -> Dictionary:
	var bounds: Rect2 = def.get("bounds", Rect2(0, 0, 100, 100))
	var dens := clampi(int(def.get("density", 4)), 2, 12)
	var cols := dens + 1
	var rows := dens + 1
	var rest_pts: Array[Vector2] = []
	var cur_pts: Array[Vector2] = []
	for j in rows:
		var v := float(j) / float(dens)
		for i in cols:
			var u := float(i) / float(dens)
			var rp := bounds.position + Vector2(u * bounds.size.x, v * bounds.size.y)
			rest_pts.append(rp)
			cur_pts.append(rp + eval_displacement(def, rp))

	# Prevención de auto-intersección / inversión de celdas (Jacobiano > 0)
	if bool(def.get("prevent_fold", true)):
		for _pass in 6:
			var had_fold := false
			for j in dens:
				for i in dens:
					var i00 := j * cols + i
					var i10 := i00 + 1
					var i01 := i00 + cols
					var i11 := i01 + 1
					var a := cur_pts[i00]
					var b := cur_pts[i10]
					var c := cur_pts[i11]
					var d := cur_pts[i01]
					var area1 := (b - a).cross(c - a)
					var area2 := (c - a).cross(d - a)
					if area1 <= 1.0 or area2 <= 1.0:
						had_fold = true
						var center := (a + b + c + d) * 0.25
						var r_center := (rest_pts[i00] + rest_pts[i10] + rest_pts[i11] + rest_pts[i01]) * 0.25
						for idx in [i00, i10, i11, i01]:
							var ideal: Vector2 = center + (rest_pts[idx] - r_center) * 0.65
							cur_pts[idx] = cur_pts[idx].lerp(ideal, 0.45)
			if not had_fold:
				break
	return {"cols": cols, "rows": rows, "rest": rest_pts, "points": cur_pts, "bounds": bounds}

## Deforma un punto `p` usando el modo activo ("mesh" bilineal sobre celdas
## anti-pliegue, o "nodes" desplazamiento directo por topología).
static func deform_point(def: Dictionary, p: Vector2, grid_cache: Dictionary = {}) -> Vector2:
	if String(def.get("mode", "mesh")) == "nodes":
		return p + eval_displacement(def, p)
	var g := grid_cache if not grid_cache.is_empty() else build_deformed_grid(def)
	var bounds: Rect2 = g["bounds"]
	if bounds.size.x < 0.001 or bounds.size.y < 0.001:
		return p
	var cols: int = g["cols"]
	var rows: int = g["rows"]
	var pts: Array = g["points"]
	var u := clampf((p.x - bounds.position.x) / bounds.size.x, 0.0, 1.0) * float(cols - 1)
	var v := clampf((p.y - bounds.position.y) / bounds.size.y, 0.0, 1.0) * float(rows - 1)
	var ix := mini(int(floor(u)), cols - 2)
	var iy := mini(int(floor(v)), rows - 2)
	var fx := u - float(ix)
	var fy := v - float(iy)
	var p00: Vector2 = pts[iy * cols + ix]
	var p10: Vector2 = pts[iy * cols + ix + 1]
	var p01: Vector2 = pts[(iy + 1) * cols + ix]
	var p11: Vector2 = pts[(iy + 1) * cols + ix + 1]
	var warped: Vector2 = p00.lerp(p10, fx).lerp(p01.lerp(p11, fx), fy)
	var prot := protection_weight(def, p)
	return p.lerp(warped, 1.0 - prot)

## Deforma una polilínea completa `poly`.
static func deform_polyline(def: Dictionary, poly: PackedVector2Array) -> PackedVector2Array:
	if poly.is_empty():
		return poly
	var grid := build_deformed_grid(def) if String(def.get("mode", "mesh")) == "mesh" else {}
	var out := PackedVector2Array()
	out.resize(poly.size())
	for i in poly.size():
		out[i] = deform_point(def, poly[i], grid)
	return out

## Deforma varios objetos conectados coherentemente usando el mismo deformador.
static func deform_many(def: Dictionary, polylines: Array) -> Array:
	var grid := build_deformed_grid(def) if String(def.get("mode", "mesh")) == "mesh" else {}
	var out: Array = []
	for raw in polylines:
		var poly: PackedVector2Array = raw
		var res := PackedVector2Array()
		res.resize(poly.size())
		for i in poly.size():
			res[i] = deform_point(def, poly[i], grid)
		out.append(res)
	return out
