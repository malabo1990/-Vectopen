# =============================================================================
# RUTA: res://script_gdscript/shapes/envelope_warp.gd
# DEFORMACIÓN ENVOLVENTE INTERACTIVA (Envelope Mesh Warp 2×2 / 3×3 + Presets
# de texto/formas: Bandera, Pez, Elevar, Arco superior/inferior, Perspectiva).
#
# Evalúa una superficie de Bézier bicúbica / bicuadrática o bilineal sobre la
# rejilla de control (cols × rows) normalizada en [0, 1] × [0, 1], mapeando
# cualquier contorno o glifo suavemente y de forma no destructiva.
# =============================================================================
extends RefCounted

const META := "envelope_warp"
const PRESETS := ["custom", "flag", "fish", "rise", "arch_upper", "arch_lower", "bulge", "perspective"]

static func is_enveloped(n: Node) -> bool:
	return is_instance_valid(n) and n.has_meta(META)

## Crea una rejilla identidad (cols × rows) en coordenadas normalizadas [0..1].
static func identity_grid(cols: int = 2, rows: int = 2) -> Array:
	var c := clampi(cols, 2, 5)
	var r := clampi(rows, 2, 5)
	var pts: Array = []
	for j in r:
		var v := float(j) / float(r - 1)
		for i in c:
			var u := float(i) / float(c - 1)
			pts.append(Vector2(u, v))
	return pts

## Genera una rejilla 3×3 predefinida para un preset clásico de Illustrator/Corel.
static func preset_grid(preset: String, amount: float = 0.35) -> Dictionary:
	# «flag» necesita 4 columnas (u = 0, 1/3, 2/3, 1) porque con 3 columnas
	# sin(u * TAU) vale 0 en los 3 puntos (0, π, 2π) y la bandera quedaba plana.
	var cols := 4 if preset == "flag" else 3
	var rows := 3
	var pts := identity_grid(cols, rows)
	var a := clampf(amount, -1.0, 1.0)
	for j in rows:
		for i in cols:
			var idx := j * cols + i
			var u := float(i) / float(cols - 1)
			var v := float(j) / float(rows - 1)
			var p := Vector2(u, v)
			match preset:
				"flag":
					p.y += sin(u * TAU) * a * 0.55
				"fish":
					var env := sin(u * PI)
					p.y = 0.5 + (v - 0.5) * (1.0 + a * 0.9 * env)
				"rise":
					p.y -= (u - 0.5) * a * 0.65
				"arch_upper":
					if j == 0:
						p.y -= sin(u * PI) * a * 0.6
					elif j == 1:
						p.y -= sin(u * PI) * a * 0.3
				"arch_lower":
					if j == rows - 1:
						p.y += sin(u * PI) * a * 0.6
					elif j == 1:
						p.y += sin(u * PI) * a * 0.3
				"bulge":
					var d := sin(u * PI) * a * 0.55
					p.y = 0.5 + (v - 0.5) * (1.0 + d)
				"perspective":
					var sx := 1.0 - (1.0 - v) * a * 0.65
					p.x = 0.5 + (u - 0.5) * sx
			pts[idx] = p
	return {"cols": cols, "rows": rows, "preset": preset, "amount": a, "points": pts}

static func _bernstein(n: int, i: int, t: float) -> float:
	var c := 1.0
	for k in i:
		c = c * float(n - k) / float(k + 1)
	return c * pow(t, float(i)) * pow(1.0 - t, float(n - i))

## Evalúa el punto deformado en coordenadas locales de `bounds` dado (u, v) ∈ [0..1]².
static func eval_uv(grid: Dictionary, bounds: Rect2, u: float, v: float) -> Vector2:
	var cols := maxi(2, int(grid.get("cols", 2)))
	var rows := maxi(2, int(grid.get("rows", 2)))
	var pts: Array = grid.get("points", [])
	if pts.size() != cols * rows:
		return bounds.position + Vector2(u * bounds.size.x, v * bounds.size.y)
	var uc := clampf(u, 0.0, 1.0)
	var vc := clampf(v, 0.0, 1.0)
	var acc := Vector2.ZERO
	for j in rows:
		var bv := _bernstein(rows - 1, j, vc)
		for i in cols:
			var bu := _bernstein(cols - 1, i, uc)
			var gp: Vector2 = pts[j * cols + i]
			acc += gp * (bu * bv)
	return bounds.position + Vector2(acc.x * bounds.size.x, acc.y * bounds.size.y)

## Deforma una polilínea `poly` dentro de su caja `bounds` usando la envolvente `grid`.
static func deform_points(poly: PackedVector2Array, bounds: Rect2, grid: Dictionary) -> PackedVector2Array:
	if poly.is_empty() or bounds.size.x < 0.001 or bounds.size.y < 0.001:
		return poly
	var out := PackedVector2Array()
	out.resize(poly.size())
	for i in poly.size():
		var p := poly[i]
		var u := (p.x - bounds.position.x) / bounds.size.x
		var v := (p.y - bounds.position.y) / bounds.size.y
		out[i] = eval_uv(grid, bounds, u, v)
	return out

## Adjunta una envolvente a `node` (guarda su malla en meta `"envelope_warp"`).
static func attach(node: Node2D, preset: String = "flag", amount: float = 0.35) -> Dictionary:
	var g := preset_grid(preset, amount)
	if is_instance_valid(node):
		node.set_meta(META, g)
	return g

static func set_control_point(node: Node2D, index: int, uv: Vector2) -> void:
	if not is_enveloped(node):
		return
	var g: Dictionary = (node.get_meta(META) as Dictionary).duplicate(true)
	var pts: Array = g.get("points", [])
	if index < 0 or index >= pts.size():
		return
	pts[index] = uv
	g["points"] = pts
	g["preset"] = "custom"
	node.set_meta(META, g)
