# =============================================================================
# RUTA: res://script_gdscript/shapes/paths/path_settings.gd
# AJUSTES de las herramientas de trazados (unión inteligente, recorte,
# simplificar, desplazar y relleno inteligente): uno para toda la app, se
# recuerdan al cerrar.
# =============================================================================
extends RefCounted

const FILE := "user://vectopen_draw.cfg"
const SECTION := "paths"

const DEFAULTS := {
	"join_on": false,            # unión inteligente al dibujar
	"join_reach": 8.0,           # px de pantalla
	"join_close": true,
	"join_smooth": false,
	"trim_join": true,           # al recortar, unir los extremos que coinciden
	"simplify_mode": "balanced", # light · balanced · strong
	"simplify_keep": true,
	"simplify_corner": 35.0,
	"smooth_amount": 50.0,       # %
	"smooth_keep": true,
	"offset_distance": 10.0,
	"offset_inside": false,
	"offset_side": 0,
	"offset_join": 1,
	"offset_miter": 4.0,
	"offset_cap": 0,
	"offset_reverse": false,
	"offset_replace": false,
	"fill_mode": "auto",         # auto · exact · small · medium · large · custom
	"fill_gap": 12.0,            # px, con «A medida»
	"fill_screen": false,        # el hueco se mide en px de pantalla
	"fill_show": true,           # teñir las zonas y marcar los huecos
	"fill_kind": "color",        # color · gradient · pattern · palette
	"fill_ink": Color("7fb069"), # el último color del cubo
	"fill_from": Color("ffd38a"),
	"fill_to": Color("d9486e"),
	"fill_grad": "linear",
	"fill_angle": 90.0,
	"fill_pattern": "lib:dots",
	"fill_scale": 100.0,
	"fill_harmony": "analogous",
}

static var _data := {}

static func value(key: String) -> Variant:
	if _data.is_empty():
		_data = DEFAULTS.duplicate()
		var cfg := ConfigFile.new()
		if cfg.load(FILE) == OK:
			for k in DEFAULTS:
				var v: Variant = cfg.get_value(SECTION, k, DEFAULTS[k])
				if typeof(v) == typeof(DEFAULTS[k]):
					_data[k] = v
	return _data[key]

static func store(key: String, v: Variant) -> void:
	if value(key) == v:
		return
	_data[key] = v
	var cfg := ConfigFile.new()
	cfg.load(FILE)
	cfg.set_value(SECTION, key, v)
	cfg.save(FILE)
