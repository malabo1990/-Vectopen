# =============================================================================
# RUTA: res://script_gdscript/ui/panels/effects/fx_icons.gd
# ICONO PROPIO de cada efecto del panel Efectos (Forma y Apariencia): mismo
# estilo que los iconos de la app (24 × 24, línea de 1,6 px, puntas
# redondeadas). Se generan desde SVG en el código y se tiñen con el color que
# se pida (el del texto del tema): no dependen de archivos importados.
# =============================================================================
extends RefCounted

const _HEAD := '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="#FFFFFF" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round">'

const SVG := {
	# ── Forma ──
	"Offset Path": '<rect x="8" y="8" width="8" height="8" rx="1"/><rect x="3.5" y="3.5" width="17" height="17" rx="4" stroke-dasharray="2.2 2.2"/>',
	"Round Corners": '<path d="M4 20V11a7 7 0 0 1 7-7h9"/><circle cx="11" cy="11" r="1.2" fill="#FFFFFF" stroke="none"/>',
	"Mirror": '<path d="M12 3v18" stroke-dasharray="2 2"/><path d="M9.5 6.5L3.5 17.5h6z"/><path d="M14.5 6.5l6 11h-6z" fill="#FFFFFF" fill-opacity="0.35"/>',
	"Radial Repeat": '<circle cx="12" cy="4.6" r="2"/><circle cx="18.4" cy="8.3" r="2"/><circle cx="18.4" cy="15.7" r="2"/><circle cx="12" cy="19.4" r="2"/><circle cx="5.6" cy="15.7" r="2"/><circle cx="5.6" cy="8.3" r="2"/><circle cx="12" cy="12" r="0.8" fill="#FFFFFF" stroke="none"/>',
	"Grid Repeat": '<rect x="4" y="4" width="6.5" height="6.5" rx="1"/><rect x="13.5" y="4" width="6.5" height="6.5" rx="1"/><rect x="4" y="13.5" width="6.5" height="6.5" rx="1"/><rect x="13.5" y="13.5" width="6.5" height="6.5" rx="1"/>',
	"Transform": '<rect x="3.5" y="11" width="7" height="7" rx="1"/><rect x="8.5" y="8" width="7" height="7" rx="1" stroke-opacity="0.75"/><rect x="13.5" y="5" width="7" height="7" rx="1" stroke-opacity="0.5"/>',
	"Roughen": '<path d="M4 7l3-2 2 2 3-3 2 3 3-1 3 3-2 3 2 3-3 2-1 3-3-1-3 2-2-3-3 1-1-3-2-2 2-3z"/>',
	"Zig Zag": '<path d="M3 15l3-6 3 6 3-6 3 6 3-6 3 6"/>',
	"Pucker Bloat": '<path d="M12 3c1 5 4 8 9 9-5 1-8 4-9 9-1-5-4-8-9-9 5-1 8-4 9-9z"/>',
	"Twist": '<path d="M12 12c0-1.5 1.5-2.5 3-2 2 .7 2.5 3.3 1 5-1.8 2-5.2 2-7-.2-2.2-2.6-1.5-6.8 1.5-8.3 3.5-1.8 8.2-.3 9.8 3.4"/>',
	"Arc": '<path d="M3.5 16c2.5-6 14.5-6 17 0"/><path d="M3.5 20c2.5-4.5 14.5-4.5 17 0"/><path d="M3.5 16v4M20.5 16v4"/>',
	"Wave": '<path d="M3 12c2.2-5 4.3-5 6 0s3.8 5 6 0 4.3-5 6 0"/>',
	"Bulge": '<path d="M5 5c3 2 11 2 14 0-2 3-2 11 0 14-3-2-11-2-14 0 2-3 2-11 0-14z"/><circle cx="12" cy="12" r="2.2" stroke-opacity="0.6"/>',
	"Bend Along": '<path d="M3.5 17a10 10 0 0 1 17 0"/><path d="M6.5 19.5a6.5 6.5 0 0 1 11 0" stroke-opacity="0.6"/><path d="M3.5 17l3 2.5M20.5 17l-3 2.5"/>',
	"Perspective": '<path d="M8 5h8l4 14H4z"/><path d="M12 5v14" stroke-dasharray="1.8 2"/>',
	"Sketch": '<path d="M4 17c3-.4 5-6 8-8.5s5-2 8-3"/><path d="M4.5 19c3.2-.8 5-5.6 8.3-8s4.8-2.4 7.7-2.6" stroke-opacity="0.6"/><path d="M3.5 15c2.6 0 4.9-6.4 7.6-8.6" stroke-opacity="0.45"/>',
	"Hatch": '<rect x="4" y="4" width="16" height="16" rx="2"/><path d="M4 12l8-8M4 20L20 4M12 20l8-8" stroke-opacity="0.75"/>',
	# ── Herramientas de edición de trazados ──
	"tool_knife": '<path d="M20.5 3.5L9 15l-3 1 1-3L18.5 1.5z" transform="translate(0 2)"/><path d="M3 21c3-1 5-1 8 0s5 1 8 0" stroke-dasharray="2 2"/>',
	"tool_scissors": '<circle cx="6" cy="7" r="2.6"/><circle cx="6" cy="17" r="2.6"/><path d="M8.2 8.4L20 17M8.2 15.6L20 7"/>',
	"tool_eraser": '<path d="M15 4l5 5-9.5 9.5H6L3.5 16z"/><path d="M10 9l5 5M6 18.5h14"/>',
	"tool_table": '<rect x="3.5" y="4.5" width="17" height="15" rx="1.5"/><path d="M3.5 9.5h17M3.5 14.5h17M9.5 9.5v10M15 9.5v10"/>',
	"tool_blend": '<circle cx="6" cy="12" r="3"/><circle cx="18" cy="12" r="3"/><circle cx="10" cy="12" r="2.6" stroke-opacity="0.65"/><circle cx="14" cy="12" r="2.6" stroke-opacity="0.45"/>',
	# ── Apariencia ──
	"Drop Shadow": '<rect x="7" y="7" width="13" height="13" rx="2" fill="#FFFFFF" fill-opacity="0.35" stroke="none"/><rect x="4" y="4" width="13" height="13" rx="2"/>',
	"Inner Shadow": '<rect x="4" y="4" width="16" height="16" rx="2"/><path d="M7 17V7h10" stroke-opacity="0.6" stroke-width="2.4"/>',
	"Outline": '<rect x="7" y="7" width="10" height="10" rx="1.5"/><rect x="3.5" y="3.5" width="17" height="17" rx="3.5"/>',
	"Blur": '<circle cx="12" cy="12" r="4.5"/><circle cx="12" cy="12" r="8.5" stroke-dasharray="1.6 2.4" stroke-opacity="0.7"/>',
	"Color Overlay": '<rect x="4" y="4" width="16" height="16" rx="2"/><rect x="7" y="7" width="10" height="10" rx="1" fill="#FFFFFF" fill-opacity="0.5" stroke="none"/>',
	"Gradient Overlay": '<rect x="4" y="4" width="16" height="16" rx="2"/><path d="M8 8v8" stroke-opacity="1"/><path d="M12 8v8" stroke-opacity="0.6"/><path d="M16 8v8" stroke-opacity="0.3"/>',
	"Inner Glow": '<rect x="4" y="4" width="16" height="16" rx="2"/><rect x="7" y="7" width="10" height="10" rx="3" stroke-dasharray="1.4 1.8" stroke-opacity="0.7"/>',
	"3D": '<path d="M12 3l8 4.5v9L12 21l-8-4.5v-9z"/><path d="M4 7.5l8 4.5 8-4.5M12 12v9"/>',
	"Bevel Emboss": '<rect x="4" y="4" width="16" height="16" rx="1"/><rect x="8" y="8" width="8" height="8"/><path d="M4 4l4 4M20 4l-4 4M4 20l4-4M20 20l-4-4"/>',
	"Extrusion": '<rect x="4" y="9" width="11" height="11" rx="1"/><path d="M4 9l5-5h11v11l-5 5M15 9l5-5"/>',
}

static var _cache := {}

## Icono del efecto `kind` teñido de `col` (null si no hay).
static func icon(kind: String, col: Color, px: int = 16) -> Texture2D:
	if not SVG.has(kind):
		return null
	var key := "%s|%s|%d" % [kind, col.to_html(), px]
	if _cache.has(key):
		return _cache[key]
	var img := Image.new()
	var src: String = _HEAD + String(SVG[kind]) + "</svg>"
	if img.load_svg_from_string(src, float(px) / 24.0) != OK:
		return null
	img.convert(Image.FORMAT_RGBA8)
	for y in img.get_height():
		for x in img.get_width():
			var a := img.get_pixel(x, y).a
			if a > 0.0:
				img.set_pixel(x, y, Color(col.r, col.g, col.b, a * col.a))
	var tex := ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex

static func clear_cache() -> void:
	_cache.clear()
