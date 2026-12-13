# =============================================================================
# RUTA: res://script_gdscript/shapes/responsive_layout.gd
# DISEÑO RESPONSIVO Y RESTRICCIONES DE COMPOSICIÓN (A4, A3, Móvil, Tablet,
# Pantalla panorámica, Cartel publicitario).
#
# No se limita a escalar: adapta la composición real según reglas por objeto:
#   · Mantener márgenes y distancias (pin_left/right/top/bottom, gap)
#   · Cambiar orientación (horizontal ↔ vertical)
#   · Reorganizar columnas automáticamente (`flow_group`)
#   · Ocultar elementos secundarios en formatos compactos (`hide_below_width` / `priority`)
#   · Adaptar tipografía dentro de límites legibles (`base_font_size`, `min_font`, `max_font`)
#   · Reorganizar pares imagen + texto (lado a lado en panorámica, apilado en móvil)
#   · No destructivo: guarda la geometría base (`_resp_base`) para cambiar de
#     formato una y otra vez sin degradar la composición original.
# =============================================================================
extends RefCounted

const RULE_META := "responsive_rule"
const BASE_META := "_resp_base"
const DOC_META := "responsive_doc"

const PRESETS := {
	"mobile": {"name": "Móvil", "size": Vector2(390, 844), "columns": 1, "margin": 20.0, "compact": true},
	"tablet": {"name": "Tablet", "size": Vector2(768, 1024), "columns": 2, "margin": 32.0, "compact": false},
	"a4": {"name": "A4", "size": Vector2(595, 842), "columns": 2, "margin": 36.0, "compact": false},
	"a3": {"name": "A3", "size": Vector2(842, 1191), "columns": 2, "margin": 48.0, "compact": false},
	"widescreen": {"name": "Panorámica 16:9", "size": Vector2(1920, 1080), "columns": 3, "margin": 64.0, "compact": false},
	"billboard": {"name": "Cartel publicitario", "size": Vector2(2400, 800), "columns": 4, "margin": 72.0, "compact": false},
}

const DEFAULT_RULE := {
	"pin_left": true,
	"pin_right": false,
	"pin_top": true,
	"pin_bottom": false,
	"fill_width": false,
	"fill_height": false,
	"priority": "primary",          # "primary" | "secondary" | "decorative"
	"hide_below_width": 0.0,        # si > 0, se oculta cuando ancho < valor
	"flow_group": "",               # nombre del flujo (ej. "cards" o "hero")
	"flow_order": 0,
	"role": "",                     # "" | "image" | "text" | "header" | "footer"
	"min_font": 12.0,
	"max_font": 72.0,
	"scale_font": true,
}

static func set_rule(node: Node2D, rule: Dictionary) -> void:
	if not is_instance_valid(node):
		return
	var r := DEFAULT_RULE.duplicate(true)
	if node.has_meta(RULE_META) and node.get_meta(RULE_META) is Dictionary:
		r.merge(node.get_meta(RULE_META) as Dictionary, true)
	r.merge(rule, true)
	node.set_meta(RULE_META, r)

static func get_rule(node: Node2D) -> Dictionary:
	var r := DEFAULT_RULE.duplicate(true)
	if is_instance_valid(node) and node.has_meta(RULE_META) and node.get_meta(RULE_META) is Dictionary:
		r.merge(node.get_meta(RULE_META) as Dictionary, true)
	return r

static func _node_size(n: Node2D) -> Vector2:
	if "size" in n and n.get("size") is Vector2:
		return n.get("size")
	if n.has_meta("width") and n.has_meta("height"):
		return Vector2(float(n.get_meta("width")), float(n.get_meta("height")))
	return Vector2(100.0, 60.0)

static func _set_node_size(n: Node2D, sz: Vector2) -> void:
	var s := Vector2(maxf(4.0, sz.x), maxf(4.0, sz.y))
	if "size" in n and n.get("size") is Vector2:
		n.set("size", s)
	if n.has_meta("width"):
		n.set_meta("width", s.x)
	if n.has_meta("height"):
		n.set_meta("height", s.y)
	n.queue_redraw()

## Captura el estado base de todos los elementos hijos para poder cambiar de
## formato sin degradar la composición original.
static func capture_base(container: Node, base_size: Vector2) -> void:
	if not is_instance_valid(container):
		return
	container.set_meta(DOC_META, {"base_size": base_size, "active_preset": "custom"})
	for c in container.get_children():
		if not (c is Node2D) or c.has_meta(&"_vectopen_internal"):
			continue
		var nd := c as Node2D
		if not nd.has_meta(BASE_META):
			nd.set_meta(BASE_META, {
				"pos": nd.position,
				"size": _node_size(nd),
				"visible": nd.visible,
				"font_size": float(nd.get_meta("font_size", 18.0)),
			})

## Adapta toda la composición dentro de `container` al preset indicado
## ("mobile", "tablet", "a4", "a3", "widescreen", "billboard") o tamaño custom.
static func apply_preset(container: Node, preset_name: String, custom_size: Vector2 = Vector2.ZERO) -> Dictionary:
	if not is_instance_valid(container):
		return {}
	var p_info: Dictionary = (PRESETS.get(preset_name, {}) as Dictionary).duplicate(true)
	var target_size: Vector2 = custom_size if custom_size != Vector2.ZERO else p_info.get("size", Vector2(1280, 720))
	var margin := float(p_info.get("margin", clampf(target_size.x * 0.04, 16.0, 72.0)))
	var cols := int(p_info.get("columns", 1 if target_size.x < 520.0 else (2 if target_size.x < 1200.0 else 3)))
	var is_compact := bool(p_info.get("compact", target_size.x < 520.0))
	var is_landscape := target_size.x >= target_size.y

	var doc: Dictionary = container.get_meta(DOC_META, {"base_size": target_size})
	var base_size: Vector2 = doc.get("base_size", target_size)
	if base_size.x < 1.0 or base_size.y < 1.0:
		base_size = target_size
	capture_base(container, base_size)
	doc["active_preset"] = preset_name
	doc["target_size"] = target_size
	container.set_meta(DOC_META, doc)

	var sx := target_size.x / base_size.x
	var sy := target_size.y / base_size.y
	var font_scale := clampf(sqrt(sx * sy), 0.65, 2.2)

	var flow_groups := {}   # group_name -> Array[Node2D]
	var adapted := 0
	var hidden_count := 0

	for c in container.get_children():
		if not (c is Node2D) or c.has_meta(&"_vectopen_internal"):
			continue
		var nd := c as Node2D
		var base: Dictionary = nd.get_meta(BASE_META, {"pos": nd.position, "size": _node_size(nd), "visible": true, "font_size": 18.0})
		var rule := get_rule(nd)

		# 1. Ocultar elementos secundarios/decorativos en formatos compactos
		var hide_below := float(rule.get("hide_below_width", 0.0))
		var prio := String(rule.get("priority", "primary"))
		var should_hide := (hide_below > 0.0 and target_size.x < hide_below) or (is_compact and prio == "decorative")
		nd.visible = bool(base.get("visible", true)) and not should_hide
		if not nd.visible:
			hidden_count += 1
			continue

		# 2. Adaptar tipografía dentro de [min_font, max_font]
		if bool(rule.get("scale_font", true)) and nd.has_meta("font_size"):
			var bf := float(base.get("font_size", 18.0))
			var nf := clampf(bf * font_scale, float(rule.get("min_font", 12.0)), float(rule.get("max_font", 72.0)))
			nd.set_meta("font_size", round(nf))

		var fg := String(rule.get("flow_group", ""))
		if not fg.is_empty():
			if not flow_groups.has(fg):
				flow_groups[fg] = []
			(flow_groups[fg] as Array).append(nd)
			adapted += 1
			continue

		# 3. Restricciones de márgenes / anclajes (pin_left/right/top/bottom)
		var bp: Vector2 = base["pos"]
		var bs: Vector2 = base["size"]
		var m_right := base_size.x - (bp.x + bs.x)
		var m_bottom := base_size.y - (bp.y + bs.y)
		var nx := bp.x
		var ny := bp.y
		var nw := bs.x
		var nh := bs.y

		var pl := bool(rule.get("pin_left", true))
		var pr := bool(rule.get("pin_right", false))
		var pt := bool(rule.get("pin_top", true))
		var pb := bool(rule.get("pin_bottom", false))

		if bool(rule.get("fill_width", false)) or (pl and pr):
			nx = minf(bp.x, margin) if is_compact else bp.x
			nw = maxf(24.0, target_size.x - nx - (margin if is_compact else m_right))
		elif pr and not pl:
			nx = target_size.x - m_right - nw
		elif not pl and not pr:
			nx = bp.x * sx

		if bool(rule.get("fill_height", false)) or (pt and pb):
			ny = bp.y
			nh = maxf(24.0, target_size.y - ny - m_bottom)
		elif pb and not pt:
			ny = target_size.y - m_bottom - nh
		elif not pt and not pb:
			ny = bp.y * sy

		nd.position = Vector2(nx, ny)
		_set_node_size(nd, Vector2(nw, nh))
		adapted += 1

	# 4. Reorganizar grupos de flujo (columnas adaptativas + orientación imagen/texto)
	var gap := clampf(margin * 0.5, 10.0, 32.0)
	var cursor_y := margin
	for fg_name in flow_groups.keys():
		var items: Array = flow_groups[fg_name]
		items.sort_custom(func(a, b) -> bool:
			return int(get_rule(a).get("flow_order", 0)) < int(get_rule(b).get("flow_order", 0)))
		var use_cols := mini(cols, items.size())
		# En formato vertical (móvil), pares imagen+texto se apilan en 1 columna;
		# en panorámica/cartel se colocan lado a lado.
		if not is_landscape and items.size() == 2:
			use_cols = 1
		elif is_landscape and items.size() == 2:
			use_cols = 2
		var cell_w := (target_size.x - margin * 2.0 - gap * float(use_cols - 1)) / float(maxi(1, use_cols))
		var row_max_h := 0.0
		for i in items.size():
			var nd2: Node2D = items[i]
			var base2: Dictionary = nd2.get_meta(BASE_META)
			var bs2: Vector2 = base2["size"]
			var aspect := bs2.y / maxf(bs2.x, 1.0)
			var col_i := i % use_cols
			if col_i == 0 and i > 0:
				cursor_y += row_max_h + gap
				row_max_h = 0.0
			var nh2 := clampf(cell_w * aspect, 40.0, target_size.y * 0.55)
			nd2.position = Vector2(margin + float(col_i) * (cell_w + gap), cursor_y)
			_set_node_size(nd2, Vector2(cell_w, nh2))
			if nh2 > row_max_h:
				row_max_h = nh2
		cursor_y += row_max_h + gap

	return {
		"preset": preset_name,
		"size": target_size,
		"columns": cols,
		"adapted": adapted,
		"hidden": hidden_count,
		"orientation": "landscape" if is_landscape else "portrait",
	}
