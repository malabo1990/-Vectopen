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
static func slice_data(ab: Node2D, s: Node2D, transparent: bool = true) -> Dictionary:
	var hidden: Array = []
	for c in slices_of(ab):
		if (c as CanvasItem).visible:
			(c as CanvasItem).visible = false
			hidden.append(c)
	var data := VE.collect(ab, transparent)
	for c in hidden:
		(c as CanvasItem).visible = true
	var r := rect_of(s)
	return VE.offset(data, -r.position, r.size)

static func _safe(n: String) -> String:
	var out := ""
	for ch in n:
		out += ch if ch.is_valid_identifier() or ch in "-_ ." or ch.unicode_at(0) > 127 or ch.is_valid_int() else "_"
	return out.strip_edges()

## Exporta todos los sectores de `ab` a `dir`. Formatos: "png" (con
## `scales`), "svg", "pdf". Devuelve las rutas escritas.
static func export_all(ab: Node2D, dir: String, formats: Array = ["png"], scales: Array = [1.0, 2.0]) -> Array:
	DirAccess.make_dir_recursive_absolute(dir)
	var written: Array = []
	for s in slices_of(ab):
		var nm := _safe(String(s.name))
		var data := slice_data(ab, s)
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
						var suffix := "" if is_equal_approx(float(k), 1.0) else "@%sx" % str(float(k)).trim_suffix(".0")
						var p3 := dir.path_join(nm + suffix + ".png")
						if img.save_png(p3) == OK:
							written.append(p3)
	return written
