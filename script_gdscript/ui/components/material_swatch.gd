# =============================================================================
# RUTA: res://script_gdscript/ui/components/material_swatch.gd
# MUESTRAS DE MATERIAL: una esfera sombreada (hecha por código, en caché) por
# material —mate, brillante, plástico, metal— como en Affinity / Dimension.
# =============================================================================
extends RefCounted

static var _cache := {}

static func texture(kind: String, px: int = 34, base: Color = Color(0.42, 0.55, 0.78)) -> Texture2D:
	var key := "%s|%d|%s" % [kind, px, base.to_html()]
	if _cache.has(key):
		return _cache[key]
	var ss := 2
	var n := px * ss
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var L := Vector3(-0.55, 0.62, 0.56).normalized()
	var V := Vector3(0, 0, 1)
	var spec := {"matte": [0.0, 1.0], "glossy": [0.55, 48.0], "plastic": [0.32, 14.0], "metal": [0.9, 30.0]}.get(kind, [0.4, 30.0]) as Array
	var rad := n * 0.5 - 1.0
	for y in n:
		for x in n:
			var px2 := (x + 0.5 - n * 0.5) / rad
			var py := (n * 0.5 - (y + 0.5)) / rad
			var r2 := px2 * px2 + py * py
			if r2 > 1.0:
				continue
			var N := Vector3(px2, py, sqrt(1.0 - r2))
			var dif := maxf(N.dot(L), 0.0)
			var col: Color
			if kind == "metal":
				# plata con reflejo del entorno: horizonte claro, suelo oscuro
				var silver := Color(0.78, 0.8, 0.84)
				var env := lerpf(0.12, 1.05, clampf(N.y * 0.5 + 0.55, 0.0, 1.0))
				if absf(N.y) < 0.12:
					env = 1.15   # banda brillante del horizonte
				col = Color(silver.r * env, silver.g * env, silver.b * env)
				col = col.lerp(Color.WHITE, 0.15 * dif)
			else:
				var k := 0.28 + 0.78 * dif
				col = Color(base.r * k, base.g * k, base.b * k)
			var R := (2.0 * N.dot(L) * N - L).normalized()
			var sp := float(spec[0]) * pow(maxf(R.dot(V), 0.0), float(spec[1]))
			col = Color(minf(col.r + sp, 1.0), minf(col.g + sp, 1.0), minf(col.b + sp, 1.0))
			var edge := clampf((1.0 - sqrt(r2)) * rad / 1.5, 0.0, 1.0)   # borde suave
			col.a = edge
			img.set_pixel(x, y, col)
	img.resize(px, px, Image.INTERPOLATE_LANCZOS)
	var tex := ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex
