# =============================================================================
# RUTA: res://script_gdscript/system/export_slices.gd
# SECTORES DE EXPORTACIÓN (como los sectores de Illustrator o las «export
# slices» de Figma / Sketch): zonas con nombre dentro de una página que se
# exportan de golpe, cada una a PNG en varios tamaños (1×, 2×, 3×…), SVG o
# PDF. El sector es un rectángulo que NO se imprime ni se exporta con la
# página (solo el editor lo dibuja, discontinuo).
# =============================================================================
extends RefCounted

const VE = preload("res://script_gdscript/system/vector_export.gd")
const META := "export_slice"

static func is_slice(n: Node) -> bool:
	return is_instance_valid(n) and n.has_meta(META)

## Sectores de una página (en orden de capas).
static func slices_of(ab: Node) -> Array:
	var out: Array = []
	for c in ab.get_children():
		if is_slice(c):
			out.append(c)
	return out

## Rectángulo del sector en coordenadas de la página.
static func rect_of(s: Node2D) -> Rect2:
	var sz: Vector2 = s.get("size") if "size" in s else Vector2(100, 100)
	return Rect2(s.position - sz * 0.5, sz)

## Datos vectoriales del sector (la página recortada; sin los sectores).
static func slice_data(ab: Node2D, s: Node2D, transparent: bool = true, raster: Dictionary = {}) -> Dictionary:
	var hidden: Array = []
	for c in slices_of(ab):
		if (c as CanvasItem).visible:
			(c as CanvasItem).visible = false
			hidden.append(c)
	var data := VE.collect(ab, transparent, [], raster)
	for c in hidden:
		(c as CanvasItem).visible = true
	var r := rect_of(s)
	return VE.offset(data, -r.position, r.size)

static func _safe(n: String) -> String:
	var out := ""
	for ch in n:
		out += ch if ch.is_valid_identifier() or ch in "-_ ." or ch.unicode_at(0) > 127 or ch.is_valid_int() else "_"
	return out.strip_edges()

## Como export_all, pero con TODO lo que se ve: los PNG salen del mismo dibujo
## que «Exportar PNG» (patrones, filtros, efectos, 3D) y el SVG y el PDF llevan
## los efectos como imagen. Usar con await.
static func export_full(ab: Node2D, dir: String, formats: Array = ["png"], scales: Array = [1.0, 2.0]) -> Array:
	if DisplayServer.get_name() == "headless":
		return export_all(ab, dir, formats, scales)   # sin pantalla no hay nada que dibujar
	var vec := formats.filter(func(f) -> bool: return String(f) != "png")
	var written: Array = []
	if not vec.is_empty():
		var raster: Dictionary = await load("res://script_gdscript/system/export_raster.gd").prepare(ab, [], "PDF" if "pdf" in vec else "SVG")
		written = export_all(ab, dir, vec, scales, raster)
	if "png" in formats:
		DirAccess.make_dir_recursive_absolute(dir)
		for s in slices_of(ab):
			for k in scales:
				var img: Image = await ab.render_to_image(float(k), true, [], rect_of(s))
				var p := dir.path_join(_safe(String(s.name)) + _suffix(float(k)) + ".png")
				if img and not img.is_empty() and img.save_png(p) == OK:
					written.append(p)
	return written

static func _suffix(k: float) -> String:
	return "" if is_equal_approx(k, 1.0) else "@%sx" % str(k).trim_suffix(".0")

## Exporta todos los sectores de `ab` a `dir`. Formatos: "png" (con
## `scales`), "svg", "pdf". Devuelve las rutas escritas.
static func export_all(ab: Node2D, dir: String, formats: Array = ["png"], scales: Array = [1.0, 2.0], raster: Dictionary = {}) -> Array:
	DirAccess.make_dir_recursive_absolute(dir)
	var written: Array = []
	for s in slices_of(ab):
		var nm := _safe(String(s.name))
		var data := slice_data(ab, s, true, raster)
		for f in formats:
			match String(f):
				"svg":
					var p := dir.path_join(nm + ".svg")
					var fa := FileAccess.open(p, FileAccess.WRITE)
					if fa:
						fa.store_string(VE.to_svg(data))
						fa.close()
						written.append(p)
				"pdf":
					var p2 := dir.path_join(nm + ".pdf")
					var fb := FileAccess.open(p2, FileAccess.WRITE)
					if fb:
						fb.store_buffer(VE.to_pdf(data))
						fb.close()
						written.append(p2)
				"png":
					var svg := VE.to_svg(data)
					for k in scales:
						var img := Image.new()
						if img.load_svg_from_string(svg, float(k)) != OK:
							continue
						var p3 := dir.path_join(nm + _suffix(float(k)) + ".png")
						if img.save_png(p3) == OK:
							written.append(p3)
	return written
