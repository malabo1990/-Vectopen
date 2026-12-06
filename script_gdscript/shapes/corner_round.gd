# =============================================================================
# RUTA: res://script_gdscript/shapes/corner_round.gd
# Redondeo de esquinas por ARCO CIRCULAR EXACTO (como Affinity Designer y SVG),
# común a polígonos y estrellas. Antes usaba una Bézier cuadrática con el punto
# de control en la punta, lo que en ángulos agudos (puntas de estrella de 36°)
# dejaba la punta afilada/picuda en vez de realmente redonda.
# =============================================================================
extends RefCounted

## `radii[i]` = radio circular del vértice i (si el array es más corto, se repite
## el último). `max_frac` = fracción máxima del lado más corto que puede ocupar.
static func round(raw: PackedVector2Array, radii: PackedFloat32Array, max_frac: float = 0.45) -> PackedVector2Array:
	var n := raw.size()
	if n < 3 or radii.is_empty():
		return raw
	var out := PackedVector2Array()
	for i in n:
		var p_prev := raw[(i - 1 + n) % n]
		var p := raw[i]
		var p_next := raw[(i + 1) % n]
		var want: float = radii[mini(i, radii.size() - 1)]
		if want <= 0.1:
			out.append(p)
			continue
		var e1 := p_prev - p
		var e2 := p_next - p
		var l1 := e1.length()
		var l2 := e2.length()
		if l1 < 0.001 or l2 < 0.001:
			out.append(p)
			continue
		var u1 := e1 / l1
		var u2 := e2 / l2
		var dot_v := clampf(u1.dot(u2), -0.9999, 0.9999)
		var interior := acos(dot_v)       # ángulo interior entre los dos lados
		var sweep := PI - interior        # ángulo de giro del arco circular
		if sweep < 0.14 or interior < 0.05:
			out.append(p)
			continue
		var half := interior * 0.5
		var tan_half := tan(half)
		var sin_half := sin(half)
		var max_d := minf(l1, l2) * max_frac
		var d := minf(want / tan_half, max_d)
		if d <= 0.1:
			out.append(p)
			continue
		var eff_r := d * tan_half
		var a := p + u1 * d
		var b := p + u2 * d
		var bis := (u1 + u2).normalized()
		var center := p + bis * (eff_r / sin_half)
		var ang_a := (a - center).angle()
		var ang_b := (b - center).angle()
		var delta := wrapf(ang_b - ang_a, -PI, PI)
		# Muestreo adaptativo suave: ~6° por paso en arcos grandes (144° en estrellas → 20 pasos)
		var steps := clampi(int(ceil(absf(delta) / 0.11)), 3, 24)
		for s in steps + 1:
			var ang := ang_a + delta * (float(s) / float(steps))
			out.append(center + Vector2(cos(ang), sin(ang)) * eff_r)
	return out
