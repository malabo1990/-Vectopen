# =============================================================================
# RUTA: res://script_gdscript/shapes/filter_stack.gd
# 33 FILTROS DE IMAGEN MÁS (2026-12-11), como los de G'MIC / Photoshop / GIMP:
# color, estilo, detalle y distorsión. Van en el MISMO pase del shader de
# filtros (shaders/filter_fx.gdshader): una pila de hasta 8, en el orden de la
# lista, sin pases ni texturas extra. Un filtro que no está, no cuesta nada.
#
# Cada definición: código del shader, familia, nombre (inglés + español),
# valores por defecto, filas del panel (mismo formato que SPECS del panel) y
# cómo se empaquetan sus valores en el shader:
#   pa = 4 números · pb / pc = color o 4 números.
# =============================================================================
extends RefCounted

const MAX_OPS := 16

const CATEGORIES := [["color", "Color"], ["style", "Estilo"], ["detail", "Detalle"], ["distort", "Distorsión"]]

const DEFS := {
	# ── COLOR ────────────────────────────────────────────────────────────────
	"brightness_contrast": {"code": 1, "cat": "color", "label": "Brightness / Contrast", "es": "Brillo y contraste",
		"def": {"brightness": 0.0, "contrast": 0.0},
		"specs": [["brightness", "Brightness", -100, 100, 1, "%"], ["contrast", "Contrast", -100, 100, 1, "%"]],
		"pa": ["brightness", "contrast"]},
	"exposure": {"code": 2, "cat": "color", "label": "Exposure", "es": "Exposición",
		"def": {"exposure": 0.0, "gamma": 1.0},
		"specs": [["exposure", "Exposure", -4, 4, 0.05, "EV"], ["gamma", "Gamma", 0.2, 3, 0.05, ""]],
		"pa": ["exposure", "gamma"]},
	"hue_saturation": {"code": 3, "cat": "color", "label": "Hue / Saturation", "es": "Tono y saturación",
		"def": {"hue": 0.0, "saturation": 0.0, "lightness": 0.0},
		"specs": [["hue", "Hue", -180, 180, 1, "°"], ["saturation", "Saturation", -100, 100, 1, "%"], ["lightness", "Lightness", -100, 100, 1, "%"]],
		"pa": ["hue", "saturation", "lightness"]},
	"vibrance": {"code": 4, "cat": "color", "label": "Vibrance", "es": "Intensidad",
		"def": {"amount": 50.0},
		"specs": [["amount", "Amount", -100, 100, 1, "%"]],
		"pa": ["amount"]},
	"temperature": {"code": 5, "cat": "color", "label": "Temperature", "es": "Temperatura",
		"def": {"temperature": 30.0, "tint": 0.0},
		"specs": [["temperature", "Temperature", -100, 100, 1, ""], ["tint", "Tint", -100, 100, 1, ""]],
		"pa": ["temperature", "tint"]},
	"invert": {"code": 6, "cat": "color", "label": "Invert", "es": "Invertir",
		"def": {"mix": 100.0},
		"specs": [["mix", "Mix", 0, 100, 1, "%"]],
		"pa": ["mix"]},
	"posterize": {"code": 7, "cat": "color", "label": "Posterize", "es": "Posterizar",
		"def": {"levels": 5.0},
		"specs": [["levels", "Levels", 2, 32, 1, ""]],
		"pa": ["levels"]},
	"threshold": {"code": 8, "cat": "color", "label": "Threshold", "es": "Umbral",
		"def": {"level": 50.0, "soft": 4.0, "dark": Color(0, 0, 0, 1), "light": Color(1, 1, 1, 1)},
		"specs": [["level", "Level", 0, 100, 1, "%"], ["soft", "Softness", 0, 50, 1, "%"], ["dark", "Shadows", "color"], ["light", "Highlights", "color"]],
		"pa": ["level", "soft"], "pb": "dark", "pc": "light"},
	"sepia": {"code": 9, "cat": "color", "label": "Sepia", "es": "Sepia",
		"def": {"amount": 100.0},
		"specs": [["amount", "Amount", 0, 100, 1, "%"]],
		"pa": ["amount"]},
	"black_white": {"code": 10, "cat": "color", "label": "Black & White", "es": "Blanco y negro",
		"def": {"red": 30.0, "green": 59.0, "blue": 11.0},
		"specs": [["red", "Reds", -200, 300, 1, "%"], ["green", "Greens", -200, 300, 1, "%"], ["blue", "Blues", -200, 300, 1, "%"]],
		"pa": ["red", "green", "blue"]},
	"split_toning": {"code": 11, "cat": "color", "label": "Split Toning", "es": "Virado partido",
		"def": {"amount": 60.0, "balance": 0.0, "shadows": Color(0.15, 0.35, 0.75, 1), "highlights": Color(1.0, 0.7, 0.35, 1)},
		"specs": [["shadows", "Shadows", "color"], ["highlights", "Highlights", "color"], ["balance", "Balance", -100, 100, 1, ""], ["amount", "Amount", 0, 100, 1, "%"]],
		"pa": ["amount", "balance"], "pb": "shadows", "pc": "highlights"},
	"solarize": {"code": 12, "cat": "color", "label": "Solarize", "es": "Solarizar",
		"def": {"threshold": 50.0},
		"specs": [["threshold", "Threshold", 0, 100, 1, "%"]],
		"pa": ["threshold"]},
	"cross_process": {"code": 13, "cat": "color", "label": "Cross Process", "es": "Proceso cruzado",
		"def": {"amount": 100.0},
		"specs": [["amount", "Amount", 0, 100, 1, "%"]],
		"pa": ["amount"]},
	# ── ESTILO ───────────────────────────────────────────────────────────────
	"thermal": {"code": 14, "cat": "style", "label": "Thermal", "es": "Cámara térmica",
		"def": {"mix": 100.0},
		"specs": [["mix", "Mix", 0, 100, 1, "%"]],
		"pa": ["mix"]},
	"night_vision": {"code": 15, "cat": "style", "label": "Night Vision", "es": "Visión nocturna",
		"def": {"gain": 130.0, "noise": 25.0},
		"specs": [["gain", "Gain", 50, 300, 1, "%"], ["noise", "Noise", 0, 100, 1, "%"]],
		"pa": ["gain", "noise"]},
	"vignette": {"code": 16, "cat": "style", "label": "Vignette", "es": "Viñeta",
		"def": {"amount": 60.0, "size": 55.0, "softness": 45.0, "color": Color(0, 0, 0, 1)},
		"specs": [["amount", "Amount", 0, 100, 1, "%"], ["size", "Size", 0, 150, 1, "%"], ["softness", "Softness", 1, 150, 1, "%"], ["color", "Color", "color"]],
		"pa": ["amount", "size", "softness"], "pb": "color"},
	"old_photo": {"code": 17, "cat": "style", "label": "Old Photo", "es": "Foto antigua",
		"def": {"amount": 100.0, "vignette": 45.0, "fade": 25.0},
		"specs": [["amount", "Amount", 0, 100, 1, "%"], ["vignette", "Vignette", 0, 100, 1, "%"], ["fade", "Fade", 0, 100, 1, "%"]],
		"pa": ["amount", "vignette", "fade"]},
	"dither": {"code": 30, "cat": "style", "label": "Ordered Dither", "es": "Trama Bayer",
		"def": {"levels": 2.0, "scale": 2.0},
		"specs": [["levels", "Levels", 2, 8, 1, ""], ["scale", "Size", 0.5, 16, 0.5, "px"]],
		"pa": ["levels", "scale"]},
	"scanlines": {"code": 31, "cat": "style", "label": "Scanlines", "es": "Líneas CRT",
		"def": {"spacing": 4.0, "strength": 40.0},
		"specs": [["spacing", "Spacing", 1, 40, 0.5, "px"], ["strength", "Strength", 0, 100, 1, "%"]],
		"pa": ["spacing", "strength"]},
	"crosshatch": {"code": 32, "cat": "style", "label": "Crosshatch", "es": "Plumilla",
		"def": {"spacing": 6.0, "strength": 100.0, "ink": Color(0.08, 0.08, 0.1, 1), "paper": Color(0.98, 0.96, 0.9, 1)},
		"specs": [["spacing", "Spacing", 2, 40, 0.5, "px"], ["strength", "Strength", 0, 100, 1, "%"], ["ink", "Ink", "color"], ["paper", "Paper", "color"]],
		"pa": ["spacing", "strength"], "pb": "ink", "pc": "paper"},
	# Un patrón (patterns.gd) fundido con la foto. La textura del mosaico la
	# pone filter_fx.gd. «opts»: valores con nombre → su número en el shader.
	"pattern": {"code": 33, "cat": "style", "label": "Blended Pattern", "es": "Patrón fundido",
		"def": {"id": "lib:dots", "mode": "multiply", "amount": 100.0, "scale": 100.0, "angle": 0.0, "off_x": 0.0, "off_y": 0.0,
			"relief": 0.0, "keep": 0.0, "zone": "all", "color": Color(0.8, 0.2, 0.2, 1), "range": 50.0},
		"opts": {"mode": ["normal", "multiply", "screen", "overlay", "soft_light", "darken", "lighten", "color", "difference"],
			"zone": ["all", "highlights", "shadows", "color"]},
		"specs": [["id", "Pattern", "pattern"], ["mode", "Blend", "option"], ["amount", "Amount", 0, 100, 1, "%"], ["scale", "Scale", 1, 5000, 1, "%"],
			["angle", "Angle", -360, 360, 1, "°"], ["relief", "Follow relief", -100, 100, 1, "%"], ["keep", "Keep light and shadow", 0, 100, 1, "%"],
			["zone", "Where", "option"], ["color", "Zone color", "color"], ["range", "Range", 1, 100, 1, "%"]],
		"pa": ["mode", "amount", "relief", "keep"], "pb": "color", "pc": ["zone", "range"]},
	# ── DETALLE (leen los píxeles vecinos) ───────────────────────────────────
	"sharpen": {"code": 18, "cat": "detail", "label": "Sharpen", "es": "Enfocar",
		"def": {"amount": 100.0, "radius": 1.0},
		"specs": [["amount", "Amount", 0, 500, 1, "%"], ["radius", "Radius", 0.25, 10, 0.25, "px"]],
		"pa": ["amount", "radius"]},
	"emboss": {"code": 19, "cat": "detail", "label": "Emboss", "es": "Relieve",
		"def": {"strength": 200.0, "angle": 135.0, "mix": 100.0},
		"specs": [["strength", "Strength", 0, 1000, 1, "%"], ["angle", "Angle", -180, 180, 1, "°"], ["mix", "Mix", 0, 100, 1, "%"]],
		"pa": ["strength", "angle", "mix"]},
	"edges": {"code": 20, "cat": "detail", "label": "Edge Detect", "es": "Bordes",
		"def": {"strength": 200.0, "mix": 100.0, "color": Color(1, 1, 1, 1), "back": Color(0, 0, 0, 1)},
		"specs": [["strength", "Strength", 0, 1000, 1, "%"], ["mix", "Mix", 0, 100, 1, "%"], ["color", "Lines", "color"], ["back", "Background", "color"]],
		"pa": ["strength", "mix"], "pb": "color", "pc": "back"},
	"sketch": {"code": 21, "cat": "detail", "label": "Pencil Sketch", "es": "Boceto a lápiz",
		"def": {"strength": 250.0, "mix": 100.0},
		"specs": [["strength", "Strength", 0, 1000, 1, "%"], ["mix", "Mix", 0, 100, 1, "%"]],
		"pa": ["strength", "mix"]},
	"oil_paint": {"code": 22, "cat": "detail", "label": "Oil Paint", "es": "Óleo",
		"def": {"radius": 4.0},
		"specs": [["radius", "Brush", 1, 12, 0.5, "px"]],
		"pa": ["radius"]},
	"cartoon": {"code": 23, "cat": "detail", "label": "Cartoon", "es": "Cómic",
		"def": {"levels": 6.0, "edges": 150.0},
		"specs": [["levels", "Levels", 2, 16, 1, ""], ["edges", "Outline", 0, 500, 1, "%"]],
		"pa": ["levels", "edges"]},
	"motion_blur": {"code": 24, "cat": "detail", "label": "Motion Blur", "es": "Desenfoque de movimiento",
		"def": {"length": 16.0, "angle": 0.0},
		"specs": [["length", "Length", 0, 300, 1, "px"], ["angle", "Angle", -180, 180, 1, "°"]],
		"pa": ["length", "angle"], "margin": ["length", 0.5]},
	"zoom_blur": {"code": 25, "cat": "detail", "label": "Radial Blur", "es": "Desenfoque radial",
		"def": {"amount": 20.0},
		"specs": [["amount", "Amount", 0, 100, 1, "%"]],
		"pa": ["amount"]},
	"bloom": {"code": 26, "cat": "detail", "label": "Bloom", "es": "Resplandor",
		"def": {"radius": 14.0, "intensity": 90.0, "threshold": 55.0},
		"specs": [["radius", "Radius", 0, 100, 1, "px"], ["intensity", "Intensity", 0, 400, 1, "%"], ["threshold", "Threshold", 0, 100, 1, "%"]],
		"pa": ["radius", "intensity", "threshold"], "margin": ["radius", 1.6], "mips": true},
	# ── DISTORSIÓN ───────────────────────────────────────────────────────────
	"twirl": {"code": 27, "cat": "distort", "label": "Twirl", "es": "Remolino",
		"def": {"angle": 180.0, "radius": 100.0},
		"specs": [["angle", "Angle", -1080, 1080, 1, "°"], ["radius", "Radius", 5, 200, 1, "%"]],
		"pa": ["angle", "radius"]},
	"ripple": {"code": 28, "cat": "distort", "label": "Ripple", "es": "Ondas",
		"def": {"amplitude": 6.0, "wavelength": 40.0, "angle": 0.0},
		"specs": [["amplitude", "Amplitude", 0, 100, 0.5, "px"], ["wavelength", "Wavelength", 2, 400, 1, "px"], ["angle", "Angle", -180, 180, 1, "°"]],
		"pa": ["amplitude", "wavelength", "angle"], "margin": ["amplitude", 1.0]},
	"kaleidoscope": {"code": 29, "cat": "distort", "label": "Kaleidoscope", "es": "Caleidoscopio",
		"def": {"segments": 6.0, "angle": 0.0},
		"specs": [["segments", "Segments", 2, 24, 1, ""], ["angle", "Angle", -180, 180, 1, "°"]],
		"pa": ["segments", "angle"]},
}

## Nombre de cada valor con nombre (inglés, español).
const OPT_NAMES := {
	"normal": ["Normal", "Normal"], "multiply": ["Multiply", "Multiplicar"], "screen": ["Screen", "Pantalla"], "overlay": ["Overlay", "Superponer"],
	"soft_light": ["Soft light", "Luz suave"], "darken": ["Darken", "Oscurecer"], "lighten": ["Lighten", "Aclarar"],
	"difference": ["Difference", "Diferencia"],
	"mode/color": ["Color", "Color"],
	"all": ["Whole image", "Toda la imagen"], "highlights": ["Light areas", "Zonas claras"], "shadows": ["Dark areas", "Zonas oscuras"], "zone/color": ["One color", "Un color"],
}
static func opt_name(key: String, v: String) -> Array:
	return OPT_NAMES.get(key + "/" + v, OPT_NAMES.get(v, [v, v]))

## Textos del panel (además de los de filters_panel.gd).
const ES := {
	"Brightness": "Brillo", "Contrast": "Contraste", "Exposure": "Exposición", "Gamma": "Gamma", "Hue": "Tono",
	"Lightness": "Luminosidad", "Temperature": "Temperatura", "Levels": "Niveles", "Level": "Nivel", "Softness": "Suavidad",
	"Reds": "Rojos", "Greens": "Verdes", "Blues": "Azules", "Balance": "Equilibrio", "Threshold": "Umbral", "Gain": "Ganancia",
	"Noise": "Ruido", "Vignette": "Viñeta", "Fade": "Desvaído", "Spacing": "Separación", "Strength": "Fuerza", "Ink": "Tinta",
	"Paper": "Papel", "Radius": "Radio", "Lines": "Líneas", "Background": "Fondo", "Brush": "Pincel", "Outline": "Contorno",
	"Length": "Longitud", "Amplitude": "Amplitud", "Wavelength": "Longitud de onda", "Segments": "Segmentos",
	"Color": "Color", "Style": "Estilo", "Detail": "Detalle", "Distortion": "Distorsión", "Effects": "Efectos",
	"Pattern": "Patrón", "Blend": "Modo de fusión", "Scale": "Escala", "Follow relief": "Seguir el relieve",
	"Keep light and shadow": "Respetar luces y sombras", "Where": "Dónde", "Zone color": "Color de la zona", "Range": "Alcance",
}

static func has(t: String) -> bool:
	return DEFS.has(t)

static func order() -> Array:
	var out: Array = []
	for c in CATEGORIES:
		for k in DEFS:
			if String(DEFS[k]["cat"]) == String(c[0]):
				out.append(k)
	return out

static func _v4(f: Dictionary, d: Dictionary, spec) -> Vector4:
	if spec is String:
		var c = f.get(spec, d["def"].get(spec, Color.WHITE))
		var col: Color = c if c is Color else (Color.from_string(String(c), Color.WHITE) if c is String else Color.WHITE)
		return Vector4(col.r, col.g, col.b, col.a)
	var out := Vector4.ZERO
	if spec is Array:
		for i in mini(4, (spec as Array).size()):
			var k := String(spec[i])
			var v = f.get(k, d["def"].get(k, 0.0))
			if d.has("opts") and d["opts"].has(k):
				out[i] = maxi(0, (d["opts"][k] as Array).find(String(v)))
			else:
				out[i] = float(v)
	return out

## Pila del shader a partir de los filtros activos, en su orden (máx. 16).
## Devuelve {n, op: PackedInt32Array, pa/pb/pc: PackedVector4Array, margin, mips}.
## `looks` = efectos de apariencia del grupo o la imagen (group_look.gd).
static func pack(filters: Array, looks: Array = []) -> Dictionary:
	var ops := PackedInt32Array()
	var pa := PackedVector4Array()
	var pb := PackedVector4Array()
	var pc := PackedVector4Array()
	var margin := 0.0
	var mips := false
	for f in filters:
		if ops.size() >= MAX_OPS:
			break
		if not (f is Dictionary):
			continue
		var t := String(f.get("type", ""))
		if not DEFS.has(t) or not bool(f.get("enabled", true)):
			continue
		var d: Dictionary = DEFS[t]
		ops.append(int(d["code"]))
		pa.append(_v4(f, d, d.get("pa", [])))
		pb.append(_v4(f, d, d.get("pb", [])))
		pc.append(_v4(f, d, d.get("pc", [])))
		if d.has("margin"):
			var mk: Array = d["margin"]
			margin += absf(float(f.get(String(mk[0]), d["def"].get(String(mk[0]), 0.0)))) * float(mk[1])
		if bool(d.get("mips", false)):
			mips = true
	for lk in looks:
		if ops.size() >= MAX_OPS:
			break
		ops.append(int(lk["op"]))
		pa.append(lk["a"])
		pb.append(lk.get("b", Vector4.ZERO))
		pc.append(Vector4.ZERO)
		margin += float(lk["margin"])
		mips = true
	var n := ops.size()
	while ops.size() < MAX_OPS:
		ops.append(0)
		pa.append(Vector4.ZERO)
		pb.append(Vector4.ZERO)
		pc.append(Vector4.ZERO)
	return {"n": n, "op": ops, "pa": pa, "pb": pb, "pc": pc, "margin": margin, "mips": mips}
