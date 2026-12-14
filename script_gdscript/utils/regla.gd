# ==============================================================================
# SCRIPT ÚNICO COMPLETO: Asignado a tu nodo raíz de reglas
# Soporta: Arrastrar, Seleccionar, Mover, Borrar, Flashes y Colores Exportados
# ==============================================================================
extends Control

@onready var regla_horizontal: PanelContainer = $"regla horizontal"
@onready var regla_vertical: PanelContainer = $"regla vertical"

var camera: Camera2D

## Estilo de la regla (Ajustes › Regla): "moderna" (2026-12-14, petición del
## usuario: sin barra de fondo, solo rayas suaves, valor que sigue al ratón,
## raya del eje 0 y la selección marcada con un rectángulo suave) o "clasica".
const STYLE_CFG := "user://vectopen_ruler.cfg"
var estilo: String = "minimalista"
const _QA = preload("res://script_gdscript/ui/quick_access/quick_access.gd")

# ------------------------------------------------------------------------------
# PROPIEDADES EXPORTADAS PARA EL INSPECTOR
# ------------------------------------------------------------------------------
@export_category("Estilo de Guías")
@export var color_guia_normal: Color = Color(0, 0.7, 0.9, 0.4)     # Azul translúcido estándar
@export var color_guia_seleccionada: Color = Color(0, 0.9, 1, 0.8) # Azul brillante al tocarla
@export var color_guia_previsualizacion: Color = Color(1, 0.6, 0, 0.8) # Naranja al arrastrar una nueva

@export_category("Feedback Visual (Flashes)")
@export var color_flash_crear: Color = Color(0, 1, 0, 0.3)   # Verde sutil
@export var color_flash_eliminar: Color = Color(1, 0, 0, 0.3) # Rojo sutil

# Configuración de interacción
const TOLERANCIA_SELECCION: float = 6.0 

# Posición del mouse en pantalla
var mouse_pantalla: Vector2 = Vector2.ZERO

# Listas de guías (Coordenadas del lienzo)
var guias_horizontales: Array[float] = []
var guias_verticales: Array[float] = []

# Estados de arrastre para NUEVAS guías
var arrastrando_nueva_h: bool = false
var arrastrando_nueva_v: bool = false

# Estados para MODIFICAR guías existentes
var indice_guia_activa: int = -1
var moviendo_guia_h: bool = false
var moviendo_guia_v: bool = false
var indice_guia_hover: int = -1
var hover_es_horizontal: bool = false

# Colores dinámicos internos para la animación del flash
var color_actual_flash_h: Color = Color(0, 0, 0, 0)
var color_actual_flash_v: Color = Color(0, 0, 0, 0)
var _btn_settings_original_icon: Texture2D = null

func _ready() -> void:
	var cf := ConfigFile.new()
	if cf.load(STYLE_CFG) == OK:
		estilo = String(cf.get_value("ruler", "style", "minimalista"))
	await get_tree().process_frame
	camera = get_viewport().get_camera_2d()
	
	if not camera:
		push_warning("Reglas: No se detectó la Camera2D activa.")
		return

	# Conectar señales de dibujo nativas de los PanelContainer
	if regla_horizontal:
		regla_horizontal.draw.connect(_dibujar_regla_horizontal)
		regla_horizontal.mouse_filter = Control.MOUSE_FILTER_STOP
		regla_horizontal.gui_input.connect(_input_regla_horizontal)
		
	if regla_vertical:
		regla_vertical.draw.connect(_dibujar_regla_vertical)
		regla_vertical.mouse_filter = Control.MOUSE_FILTER_STOP
		regla_vertical.gui_input.connect(_input_regla_vertical)
	
	set_focus_mode(Control.FOCUS_ALL)
	z_index = 5
	_aplicar_estilo_tema()
	var tm = get_node_or_null("/root/ThemeManager")
	if tm and tm.has_signal("theme_changed"):
		tm.theme_changed.connect(func(_mode): _aplicar_estilo_tema())
	_actualizar_vistas()

## Where the two rulers meet. When the settings button that used to sit there
## is hidden (Modern / Pro), fill the square with the ruler color so the corner
## reads as part of the rulers instead of an empty gap.
func _update_ruler_corner(btn: Control, bg_col: Color, border_col: Color) -> void:
	var corner := get_node_or_null("RulerCorner") as Panel
	if corner == null:
		corner = Panel.new()
		corner.name = "RulerCorner"
		corner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(corner)
	if btn:
		corner.anchor_left = btn.anchor_left
		corner.anchor_right = btn.anchor_right
		corner.anchor_top = btn.anchor_top
		corner.anchor_bottom = btn.anchor_bottom
		corner.offset_left = btn.offset_left
		corner.offset_right = btn.offset_right
		corner.offset_top = btn.offset_top
		corner.offset_bottom = btn.offset_bottom
		move_child(corner, btn.get_index())
	corner.visible = btn == null or not btn.visible
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg_col
	sb.border_color = border_col
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	corner.add_theme_stylebox_override("panel", sb)

## Cambia el estilo ("moderna" / "clasica") y lo redibuja.
func set_ruler_style(s: String) -> void:
	estilo = s if s in ["clasica", "minimalista"] else "moderna"
	_aplicar_estilo_tema()
	var aui = get_parent().get_node_or_null("AdaptiveUIManager") if get_parent() else null
	if aui and aui.has_method("apply_ruler_gap"):
		aui.apply_ruler_gap()

## Minimalista (2026-12-14): sin rayas ni números; solo indicadores (valor
## del ratón y bordes de la selección) en pastillas gris oscuro con texto
## blanco, y el rectángulo suave de lo seleccionado.
func _es_minimalista() -> bool:
	return estilo == "minimalista"

func _es_moderna() -> bool:
	return estilo != "clasica"

## ¿El fondo que hay DETRÁS de la regla es oscuro? (color del lienzo; el
## tema de la interfaz no siempre lo cambia: con tema claro el lienzo puede
## seguir oscuro y las rayas negras no se veían).
func _tema_oscuro() -> bool:
	return RenderingServer.get_default_clear_color().get_luminance() < 0.5

func _aplicar_estilo_tema() -> void:
	var tm = get_node_or_null("/root/ThemeManager")
	var S = tm.Slot if tm else null
	var bg_col: Color = tm.get_color(S.RULER_BG) if (tm and S) else Color(0.19, 0.19, 0.19, 1.0)
	var border_col: Color = tm.get_color(S.BORDER) if (tm and S) else Color(0.28, 0.28, 0.32, 1.0)
	if _es_moderna():
		# Sin barra: fondo y borde transparentes (solo quedan las rayas)
		bg_col = Color(0, 0, 0, 0)
		border_col = Color(0, 0, 0, 0)
	
	var sb_h := StyleBoxFlat.new()
	sb_h.bg_color = bg_col
	sb_h.border_width_bottom = 1
	sb_h.border_color = border_col
	if regla_horizontal:
		regla_horizontal.add_theme_stylebox_override("panel", sb_h)
		
	var sb_v := StyleBoxFlat.new()
	sb_v.bg_color = bg_col
	sb_v.border_width_right = 1
	sb_v.border_color = border_col
	if regla_vertical:
		regla_vertical.add_theme_stylebox_override("panel", sb_v)
		
	var btn_settings = get_node_or_null("Button") as Button
	_update_ruler_corner(btn_settings, bg_col, border_col)
	if btn_settings:
		var btn_hov: Color = tm.get_color(S.BUTTON_HOVER) if (tm and S) else bg_col.lightened(0.1)
		var btn_prs: Color = tm.get_color(S.BUTTON_PRESSED) if (tm and S) else bg_col.darkened(0.1)
		var icon_col: Color = tm.get_color(S.ICON_PRIMARY) if (tm and S) else Color.WHITE
		var text_col: Color = tm.get_color(S.PANEL_TEXT) if (tm and S) else Color.WHITE
		var accent: Color = tm.get_color(S.ACCENT) if (tm and S) else Color.CYAN

		var sb_btn := StyleBoxFlat.new()
		sb_btn.bg_color = bg_col
		sb_btn.border_width_right = 1
		sb_btn.border_width_bottom = 1
		sb_btn.border_color = border_col

		var sb_btn_h := sb_btn.duplicate()
		sb_btn_h.bg_color = btn_hov

		var sb_btn_p := sb_btn.duplicate()
		sb_btn_p.bg_color = btn_prs

		btn_settings.add_theme_stylebox_override("normal", sb_btn)
		btn_settings.add_theme_stylebox_override("hover", sb_btn_h)
		btn_settings.add_theme_stylebox_override("pressed", sb_btn_p)
		btn_settings.add_theme_stylebox_override("focus", sb_btn)

		btn_settings.modulate = Color.WHITE
		if _btn_settings_original_icon == null and btn_settings.icon != null:
			_btn_settings_original_icon = btn_settings.icon
		var raw_btn_icon: Texture2D = _btn_settings_original_icon if _btn_settings_original_icon != null else btn_settings.icon
		if raw_btn_icon and tm and tm.has_method("make_white_icon"):
			btn_settings.icon = tm.make_white_icon(raw_btn_icon, 14)
		btn_settings.add_theme_color_override("icon_normal_color", icon_col)
		btn_settings.add_theme_color_override("icon_hover_color", text_col)
		btn_settings.add_theme_color_override("icon_pressed_color", accent)
		btn_settings.add_theme_color_override("icon_focus_color", icon_col)
		
	_actualizar_vistas()

func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		mouse_pantalla = event.position
		_verificar_hover_guias()
		
		if indice_guia_activa >= 0:
			if moviendo_guia_h and camera and indice_guia_activa < guias_horizontales.size():
				guias_horizontales[indice_guia_activa] = _snap_guia(_pantalla_a_lienzo_y(mouse_pantalla.y))
			elif moviendo_guia_v and camera and indice_guia_activa < guias_verticales.size():
				guias_verticales[indice_guia_activa] = _snap_guia(_pantalla_a_lienzo_x(mouse_pantalla.x))
			
		_actualizar_vistas()

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			if indice_guia_hover != -1:
				grab_focus()
				indice_guia_activa = indice_guia_hover
				if hover_es_horizontal:
					moviendo_guia_h = true
					moviendo_guia_v = false
				else:
					moviendo_guia_v = true
					moviendo_guia_h = false
			else:
				indice_guia_activa = -1 
		else:
			# --- ACCIÓN AL SOLTAR EL CLIC ---
			if arrastrando_nueva_h and camera:
				var limit_y = regla_horizontal.global_position.y + regla_horizontal.size.y
				if mouse_pantalla.y > limit_y:
					guias_horizontales.append(_snap_guia(_pantalla_a_lienzo_y(mouse_pantalla.y)))
					_lanzar_flash(true, color_flash_crear)
				arrastrando_nueva_h = false

			elif arrastrando_nueva_v and camera:
				var limit_x = regla_vertical.global_position.x + regla_vertical.size.x
				if mouse_pantalla.x > limit_x:
					guias_verticales.append(_snap_guia(_pantalla_a_lienzo_x(mouse_pantalla.x)))
					_lanzar_flash(false, color_flash_crear)
				arrastrando_nueva_v = false
				
			elif moviendo_guia_h and indice_guia_activa >= 0 and indice_guia_activa < guias_horizontales.size():
				var limit_y = regla_horizontal.global_position.y + regla_horizontal.size.y
				if mouse_pantalla.y <= limit_y:
					guias_horizontales.remove_at(indice_guia_activa)
					_lanzar_flash(true, color_flash_eliminar)
				indice_guia_activa = -1
				moviendo_guia_h = false
				
			elif moviendo_guia_v and indice_guia_activa >= 0 and indice_guia_activa < guias_verticales.size():
				var limit_x = regla_vertical.global_position.x + regla_vertical.size.x
				if mouse_pantalla.x <= limit_x:
					guias_verticales.remove_at(indice_guia_activa)
					_lanzar_flash(false, color_flash_eliminar)
				indice_guia_activa = -1
				moviendo_guia_v = false
				
			moviendo_guia_h = false
			moviendo_guia_v = false
			_verificar_hover_guias()
			_actualizar_vistas()

	# Borrar guías con teclado: X, Supr o Retroceso (UX-10)
	if event is InputEventKey and event.pressed and indice_guia_activa != -1:
		if VectopenInput.is_delete_event(event):
			if hover_es_horizontal and indice_guia_activa >= 0 and indice_guia_activa < guias_horizontales.size():
				guias_horizontales.remove_at(indice_guia_activa)
				_lanzar_flash(true, color_flash_eliminar)
			elif not hover_es_horizontal and indice_guia_activa >= 0 and indice_guia_activa < guias_verticales.size():
				guias_verticales.remove_at(indice_guia_activa)
				_lanzar_flash(false, color_flash_eliminar)
			
			moviendo_guia_h = false
			moviendo_guia_v = false
			indice_guia_activa = -1
			indice_guia_hover = -1
			mouse_default_cursor_shape = Control.CURSOR_ARROW
			_actualizar_vistas()

func _process(_delta: float) -> void:
	if camera:
		_actualizar_vistas()

# ==============================================================================
# ENTRADAS DE LAS BARRAS DE REGLA
# ==============================================================================
func _input_regla_horizontal(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		if indice_guia_hover == -1:
			arrastrando_nueva_h = true

func _input_regla_vertical(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		if indice_guia_hover == -1:
			arrastrando_nueva_v = true

# ==============================================================================
# DETECCIÓN DE CERCANÍA (Hover) A LAS GUÍAS
# ==============================================================================
func _verificar_hover_guias() -> void:
	if not camera or arrastrando_nueva_h or arrastrando_nueva_v or moviendo_guia_h or moviendo_guia_v:
		return

	var view_size = get_viewport_rect().size
	var lienzo_start = camera.get_screen_center_position() - (view_size / 2) / camera.zoom
	
	indice_guia_hover = -1
	
	for i in range(guias_horizontales.size()):
		var screen_y = (guias_horizontales[i] - lienzo_start.y) * camera.zoom.y
		if abs(mouse_pantalla.y - screen_y) < TOLERANCIA_SELECCION:
			indice_guia_hover = i
			hover_es_horizontal = true
			mouse_default_cursor_shape = Control.CURSOR_VSPLIT
			return
			
	for i in range(guias_verticales.size()):
		var screen_x = (guias_verticales[i] - lienzo_start.x) * camera.zoom.x
		if abs(mouse_pantalla.x - screen_x) < TOLERANCIA_SELECCION:
			indice_guia_hover = i
			hover_es_horizontal = false
			mouse_default_cursor_shape = Control.CURSOR_HSPLIT
			return
			
	mouse_default_cursor_shape = Control.CURSOR_ARROW

# ==============================================================================
# RENDERIZADO Y DIBUJO
# ==============================================================================
func _dibujar_regla_horizontal() -> void:
	if not camera: return
	if _es_moderna():
		_dibujar_moderna(regla_horizontal, true)
		return
	var size_h = regla_horizontal.size
	
	if color_actual_flash_h.a > 0.0:
		regla_horizontal.draw_rect(Rect2(Vector2.ZERO, size_h), color_actual_flash_h)
		
	var tm = get_node_or_null("/root/ThemeManager")
	var S = tm.Slot if tm else null
	var text_col: Color = tm.get_color(S.PANEL_TEXT) if (tm and S) else Color.WHITE
	var tick_sub_col: Color = tm.get_color(S.BORDER) if (tm and S) else Color.DARK_GRAY
	var tick_main_col: Color = text_col

	var zoom = camera.zoom.x
	var lienzo_start_x = camera.get_screen_center_position().x - (get_viewport_rect().size.x / 2) / zoom
	var paso_pixeles = _calcular_paso(zoom)
	var offset_gx = regla_horizontal.global_position.x
	var visible_start_x = lienzo_start_x + (offset_gx / zoom)
	var ox: float = origen().x
	var x_actual = floor((visible_start_x - ox) / paso_pixeles) * paso_pixeles + ox
	while true:
		var pos_x = (x_actual - lienzo_start_x) * zoom - offset_gx
		if pos_x > size_h.x: break
		var sub_paso = paso_pixeles / 10.0
		for i in range(10):
			var sub_x = pos_x + (i * sub_paso * zoom)
			if sub_x > size_h.x: break
			if sub_x >= 0:
				regla_horizontal.draw_line(Vector2(sub_x, size_h.y - (4.0 if i != 5 else 8.0)), Vector2(sub_x, size_h.y), tick_sub_col, 1.0)
		if pos_x >= 0:
			regla_horizontal.draw_line(Vector2(pos_x, size_h.y - 14), Vector2(pos_x, size_h.y), tick_main_col, 1.2)
			regla_horizontal.draw_string(ThemeDB.fallback_font, Vector2(pos_x + 3, 12), str(roundi(x_actual - ox)), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, text_col)
		x_actual += paso_pixeles

	var mouse_x_local = regla_horizontal.get_local_mouse_position().x
	if mouse_x_local >= 0 and mouse_x_local <= size_h.x:
		regla_horizontal.draw_line(Vector2(mouse_x_local, 0), Vector2(mouse_x_local, size_h.y), Color.CYAN, 1.0)

func _dibujar_regla_vertical() -> void:
	if not camera: return
	if _es_moderna():
		_dibujar_moderna(regla_vertical, false)
		return
	var size_v = regla_vertical.size
	
	if color_actual_flash_v.a > 0.0:
		regla_vertical.draw_rect(Rect2(Vector2.ZERO, size_v), color_actual_flash_v)
		
	var tm = get_node_or_null("/root/ThemeManager")
	var S = tm.Slot if tm else null
	var text_col: Color = tm.get_color(S.PANEL_TEXT) if (tm and S) else Color.WHITE
	var tick_sub_col: Color = tm.get_color(S.BORDER) if (tm and S) else Color.DARK_GRAY
	var tick_main_col: Color = text_col

	var zoom = camera.zoom.y
	var lienzo_start_y = camera.get_screen_center_position().y - (get_viewport_rect().size.y / 2) / zoom
	var paso_pixeles = _calcular_paso(zoom)
	var offset_gy = regla_vertical.global_position.y
	var visible_start_y = lienzo_start_y + (offset_gy / zoom)
	var oy: float = origen().y
	var y_actual = floor((visible_start_y - oy) / paso_pixeles) * paso_pixeles + oy
	while true:
		var pos_y = (y_actual - lienzo_start_y) * zoom - offset_gy
		if pos_y > size_v.y: break
		var sub_paso = paso_pixeles / 10.0
		for i in range(10):
			var sub_y = pos_y + (i * sub_paso * zoom)
			if sub_y > size_v.y: break
			if sub_y >= 0:
				regla_vertical.draw_line(Vector2(size_v.x - (4.0 if i != 5 else 8.0), sub_y), Vector2(size_v.x, sub_y), tick_sub_col, 1.0)
		if pos_y >= 0:
			regla_vertical.draw_line(Vector2(size_v.x - 14, pos_y), Vector2(size_v.x, pos_y), tick_main_col, 1.2)
			regla_vertical.draw_string(ThemeDB.fallback_font, Vector2(3, pos_y + 10), str(roundi(y_actual - oy)), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, text_col)
		y_actual += paso_pixeles

	var mouse_y_local = regla_vertical.get_local_mouse_position().y
	if mouse_y_local >= 0 and mouse_y_local <= size_v.y:
		regla_vertical.draw_line(Vector2(0, mouse_y_local), Vector2(size_v.x, mouse_y_local), Color.CYAN, 1.0)

# ==============================================================================
# REGLA MODERNA
# ==============================================================================
## Rayas suaves (gris claro u oscuro según el tema), números discretos, la
## raya del eje 0 en el color contrario al tema, la selección como un
## rectángulo redondeado suave y el valor del ratón en una pastilla.
## Pastilla con un valor, centrada en `m` a lo largo de la regla.
func _pastilla(r: Control, horiz: bool, m: float, txt: String, bg: Color, fg: Color, with_tick := true) -> void:
	var font := ThemeDB.fallback_font
	var fs := 9
	var sz: Vector2 = r.size
	var length: float = sz.x if horiz else sz.y
	var thick: float = sz.y if horiz else sz.x
	var tw: float = font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var psb := StyleBoxFlat.new()
	psb.bg_color = bg
	psb.set_corner_radius_all(6)
	psb.anti_aliasing = true
	if horiz:
		var pr := Rect2(clampf(m - tw * 0.5 - 5.0, 0.0, maxf(0.0, length - tw - 10.0)), 2.0, tw + 10.0, 13.0)
		if with_tick:
			r.draw_line(Vector2(m, pr.end.y), Vector2(m, thick), bg, 1.0, true)
		r.draw_style_box(psb, pr)
		r.draw_string(font, Vector2(pr.position.x + 5.0, pr.position.y + 10.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, fg)
	else:
		var pr := Rect2(1.0, clampf(m - 7.0, 0.0, maxf(0.0, length - 14.0)), minf(thick - 2.0, tw + 8.0), 14.0)
		if with_tick:
			r.draw_line(Vector2(pr.end.x, m), Vector2(thick, m), bg, 1.0, true)
		r.draw_style_box(psb, pr)
		r.draw_string(font, Vector2(pr.position.x + 4.0, pr.position.y + 10.5), txt, HORIZONTAL_ALIGNMENT_LEFT, pr.size.x - 6.0, fs, fg)

func _dibujar_moderna(r: Control, horiz: bool) -> void:
	var sz: Vector2 = r.size
	var dark := _tema_oscuro()
	var ink := Color.WHITE if dark else Color.BLACK          # contrario al tema
	var tick := Color(ink, 0.22)
	var tick_main := Color(ink, 0.38)
	var label_col := Color(ink, 0.50)
	var flash: Color = color_actual_flash_h if horiz else color_actual_flash_v
	if flash.a > 0.0:
		r.draw_rect(Rect2(Vector2.ZERO, sz), Color(flash, flash.a * 0.5))
	var zoom: float = camera.zoom.x if horiz else camera.zoom.y
	var vp := get_viewport_rect().size
	var cen := camera.get_screen_center_position()
	var start: float = (cen.x - vp.x * 0.5 / zoom) if horiz else (cen.y - vp.y * 0.5 / zoom)
	var off: float = r.global_position.x if horiz else r.global_position.y
	var o: float = origen().x if horiz else origen().y
	var length: float = sz.x if horiz else sz.y
	var thick: float = sz.y if horiz else sz.x
	var to_px := func(world: float) -> float: return (world - start) * zoom - off
	var font := ThemeDB.fallback_font
	# Selección: rectángulo suave en la regla
	var sel := _rango_seleccion(horiz)
	if sel.y > sel.x:
		var a: float = to_px.call(sel.x)
		var b: float = to_px.call(sel.y)
		if b >= 0.0 and a <= length:
			a = maxf(a, 0.0)
			b = minf(b, length)
			var acc := Color(0.24, 0.56, 1.0)
			var tm = get_node_or_null("/root/ThemeManager")
			if tm and tm.Slot:
				acc = tm.get_color(tm.Slot.ACCENT)
			var sb := StyleBoxFlat.new()
			sb.bg_color = Color(acc, 0.16)
			sb.border_color = Color(acc, 0.55)
			sb.set_border_width_all(1)
			sb.set_corner_radius_all(4)
			sb.anti_aliasing = true
			var rr := Rect2(a, 3.0, b - a, thick - 6.0) if horiz else Rect2(3.0, a, thick - 6.0, b - a)
			r.draw_style_box(sb, rr)
	if _es_minimalista():
		var dark_pill := Color(0.16, 0.16, 0.18, 0.92)
		var mm: float = r.get_local_mouse_position().x if horiz else r.get_local_mouse_position().y
		var near := func(px: float) -> bool: return mm >= 0.0 and mm <= length and absf(px - mm) < (36.0 if horiz else 18.0)
		if sel.y > sel.x:
			var a2: float = to_px.call(sel.x)
			var b2: float = to_px.call(sel.y)
			if a2 >= 0.0 and a2 <= length and not near.call(a2):
				_pastilla(r, horiz, a2, str(roundi(sel.x - o)), dark_pill, Color.WHITE, false)
			if b2 >= 0.0 and b2 <= length and absf(b2 - a2) > 34.0 and not near.call(b2):
				_pastilla(r, horiz, b2, str(roundi(sel.y - o)), dark_pill, Color.WHITE, false)
		if mm >= 0.0 and mm <= length:
			_pastilla(r, horiz, mm, str(roundi(start + (mm + off) / zoom - o)), Color(0.12, 0.12, 0.14, 0.95), Color.WHITE)
		return
	# Rayas y números
	var paso: float = _calcular_paso(zoom)
	var w: float = floor((start + off / zoom - o) / paso) * paso + o
	var guard := 0
	while guard < 400:
		guard += 1
		var px: float = to_px.call(w)
		if px > length:
			break
		var sub: float = paso / 10.0
		for i in range(10):
			var sp: float = px + i * sub * zoom
			if sp > length:
				break
			if sp >= 0.0:
				var h: float = 3.0 if i != 5 else 6.0
				if horiz:
					r.draw_line(Vector2(sp, thick - h), Vector2(sp, thick), tick, 1.0)
				else:
					r.draw_line(Vector2(thick - h, sp), Vector2(thick, sp), tick, 1.0)
		if px >= 0.0:
			if horiz:
				r.draw_line(Vector2(px, thick - 9.0), Vector2(px, thick), tick_main, 1.0)
				r.draw_string(font, Vector2(px + 3.0, 11.0), str(roundi(w - o)), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, label_col)
			else:
				r.draw_line(Vector2(thick - 9.0, px), Vector2(thick, px), tick_main, 1.0)
				r.draw_string(font, Vector2(2.0, px + 10.0), str(roundi(w - o)), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, label_col)
		w += paso
	# Eje 0: raya suave en el color contrario al tema
	var z: float = to_px.call(o)
	if z >= 0.0 and z <= length:
		var zc := Color(ink, 0.75)
		if horiz:
			r.draw_line(Vector2(z, 2.0), Vector2(z, thick), zc, 1.5, true)
		else:
			r.draw_line(Vector2(2.0, z), Vector2(thick, z), zc, 1.5, true)
	# Valor del ratón: pastilla que sigue al puntero
	var m: float = r.get_local_mouse_position().x if horiz else r.get_local_mouse_position().y
	if m >= 0.0 and m <= length:
		var world_m: float = start + (m + off) / zoom
		var txt := str(roundi(world_m - o))
		var fs := 9
		var tw: float = font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var pill_bg := Color(ink, 0.92)
		var pill_fg := Color.BLACK if dark else Color.WHITE
		var psb := StyleBoxFlat.new()
		psb.bg_color = pill_bg
		psb.set_corner_radius_all(6)
		psb.anti_aliasing = true
		if horiz:
			var pr := Rect2(clampf(m - tw * 0.5 - 5.0, 0.0, maxf(0.0, length - tw - 10.0)), 2.0, tw + 10.0, 13.0)
			r.draw_line(Vector2(m, pr.end.y), Vector2(m, thick), pill_bg, 1.0, true)
			r.draw_style_box(psb, pr)
			r.draw_string(font, Vector2(pr.position.x + 5.0, pr.position.y + 10.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, pill_fg)
		else:
			var pr := Rect2(1.0, clampf(m - 7.0, 0.0, maxf(0.0, length - 14.0)), minf(thick - 2.0, tw + 8.0), 14.0)
			r.draw_line(Vector2(pr.end.x, m), Vector2(thick, m), pill_bg, 1.0, true)
			r.draw_style_box(psb, pr)
			r.draw_string(font, Vector2(pr.position.x + 4.0, pr.position.y + 10.5), txt, HORIZONTAL_ALIGNMENT_LEFT, pr.size.x - 6.0, fs, pill_fg)

## Rango (mundo) que ocupa la selección en el eje: x (horizontal) o y.
## Vector2(min, max); Vector2.ZERO si no hay selección.
func _rango_seleccion(horiz: bool) -> Vector2:
	var sm := get_node_or_null("/root/SelectionManager")
	if sm == null or not sm.has_method("get_selected"):
		return Vector2.ZERO
	var sel: Array = sm.get_selected()
	if sel.is_empty() or sel.size() > 300:
		return Vector2.ZERO
	var rr := Rect2()
	var first := true
	for n in sel:
		if not (n is Node2D) or not is_instance_valid(n):
			continue
		var b: Rect2 = _QA._outline_rect(n)
		if b.size == Vector2.ZERO and b.position == Vector2.ZERO:
			continue
		rr = b if first else rr.merge(b)
		first = false
	if first:
		return Vector2.ZERO
	return Vector2(rr.position.x, rr.end.x) if horiz else Vector2(rr.position.y, rr.end.y)

func _draw() -> void:
	if not camera: return
	var zoom = camera.zoom
	var view_size = get_viewport_rect().size
	var lienzo_start = camera.get_screen_center_position() - (view_size / 2) / zoom
	var gpos = global_position

	# Delimitar estrictamente el área visible del lienzo (sin dibujar sobre inspectores ni barras)
	var min_x: float = 0.0
	var max_x: float = view_size.x
	var min_y: float = 0.0
	var max_y: float = view_size.y

	var p = get_parent()
	if p:
		var di = p.find_child("DockedInspector", true, false) as Control
		if di and di.visible:
			max_x = minf(max_x, di.global_position.x)
		var ps = p.find_child("ProStudio", true, false) as Control
		if ps and ps.visible:
			max_x = minf(max_x, ps.global_position.x)
		var lay = p.find_child("Layout", true, false) as Control
		if _is_left_dock(lay):
			min_x = maxf(min_x, lay.global_position.x + lay.size.x)
		var topb = p.find_child("ModernTopBar", true, false) as Control
		if topb and topb.visible:
			min_y = maxf(min_y, topb.global_position.y + topb.size.y)
		var ptop = p.find_child("ProTopBar", true, false) as Control
		if ptop and ptop.visible:
			min_y = maxf(min_y, ptop.global_position.y + ptop.size.y)
		var pctx = p.find_child("ProContextBar", true, false) as Control
		if pctx and pctx.visible:
			min_y = maxf(min_y, pctx.global_position.y + pctx.size.y)
		var pstat = p.find_child("ProStatusBar", true, false) as Control
		if pstat and pstat.visible:
			max_y = minf(max_y, pstat.global_position.y)

	# Dibujar guías horizontales fijadas
	for i in range(guias_horizontales.size()):
		var local_y = (guias_horizontales[i] - lienzo_start.y) * zoom.y - gpos.y
		if local_y >= min_y and local_y <= max_y:
			var col = color_guia_seleccionada if (indice_guia_activa == i and hover_es_horizontal) else color_guia_normal
			draw_line(Vector2(min_x, local_y), Vector2(max_x, local_y), col, 1.2 if idx_activo(i, true) else 1.0)

	# Dibujar guías verticales fijadas
	for i in range(guias_verticales.size()):
		var local_x = (guias_verticales[i] - lienzo_start.x) * zoom.x - gpos.x
		if local_x >= min_x and local_x <= max_x:
			var col = color_guia_seleccionada if (indice_guia_activa == i and not hover_es_horizontal) else color_guia_normal
			draw_line(Vector2(local_x, min_y), Vector2(local_x, max_y), col, 1.2 if idx_activo(i, false) else 1.0)

	# Previsualización dinámica al crear
	if arrastrando_nueva_h:
		var local_my = mouse_pantalla.y - gpos.y
		if local_my >= min_y and local_my <= max_y:
			draw_line(Vector2(min_x, local_my), Vector2(max_x, local_my), color_guia_previsualizacion, 1.0)
			_etiqueta_coord(true, local_my, _pantalla_a_lienzo_y(mouse_pantalla.y))
	if arrastrando_nueva_v:
		var local_mx = mouse_pantalla.x - gpos.x
		if local_mx >= min_x and local_mx <= max_x:
			draw_line(Vector2(local_mx, min_y), Vector2(local_mx, max_y), color_guia_previsualizacion, 1.0)
			_etiqueta_coord(false, local_mx, _pantalla_a_lienzo_x(mouse_pantalla.x))

	# Etiqueta de coordenada al mover una guía existente (estilo Figma/Illustrator)
	if moviendo_guia_h and indice_guia_activa >= 0 and indice_guia_activa < guias_horizontales.size():
		var sy: float = (guias_horizontales[indice_guia_activa] - lienzo_start.y) * zoom.y - gpos.y
		_etiqueta_coord(true, sy, guias_horizontales[indice_guia_activa])
	if moviendo_guia_v and indice_guia_activa >= 0 and indice_guia_activa < guias_verticales.size():
		var sx: float = (guias_verticales[indice_guia_activa] - lienzo_start.x) * zoom.x - gpos.x
		_etiqueta_coord(false, sx, guias_verticales[indice_guia_activa])

## ¿El panel de capas está ACOPLADO a la izquierda (Modern / Pro)? En Smart
## flota a la derecha: antes se tomaba igual como borde izquierdo y las guías
## quedaban fuera de la pantalla (no se veía ninguna).
func _is_left_dock(lay: Control) -> bool:
	if lay == null or not lay.is_visible_in_tree():
		return false
	var vs := get_viewport_rect().size
	var r := lay.get_global_rect()
	return r.position.x < vs.x * 0.5 and r.size.x < vs.x * 0.5

## Pastilla con la coordenada de mundo junto a la guía que se arrastra.
func _etiqueta_coord(es_horizontal: bool, screen_pos: float, world_coord: float) -> void:
	var font := ThemeDB.fallback_font
	if not font:
		return

	var vp_size := get_viewport_rect().size
	var min_x := (regla_vertical.position.x + regla_vertical.size.x) if regla_vertical else 0.0
	var max_x := (regla_horizontal.position.x + regla_horizontal.size.x) if regla_horizontal else vp_size.x
	var min_y := (regla_horizontal.position.y + regla_horizontal.size.y) if regla_horizontal else 0.0
	var max_y := vp_size.y

	var p = get_parent()
	if is_instance_valid(p):
		var di = p.find_child("DockedInspector", true, false) as Control
		if di and di.visible:
			max_x = minf(max_x, di.position.x)
		var ps = p.find_child("ProStudio", true, false) as Control
		if ps and ps.visible:
			max_x = minf(max_x, ps.position.x)
		var lay = p.find_child("Layout", true, false) as Control
		if _is_left_dock(lay):
			min_x = maxf(min_x, lay.position.x + lay.size.x)
		var topb = p.find_child("ModernTopBar", true, false) as Control
		if topb and topb.visible:
			min_y = maxf(min_y, topb.position.y + topb.size.y)
		var ptop = p.find_child("ProTopBar", true, false) as Control
		if ptop and ptop.visible:
			min_y = maxf(min_y, ptop.position.y + ptop.size.y)

	# Si la posición en pantalla cae fuera del área del lienzo visible, no dibujar
	if es_horizontal:
		if screen_pos < min_y or screen_pos > max_y:
			return
	else:
		if screen_pos < min_x or screen_pos > max_x:
			return

	var txt := str(roundi(world_coord - (origen().y if es_horizontal else origen().x)))
	var fs := 10
	var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var pad := Vector2(6, 3)
	var box_w := tw + pad.x * 2
	var box_h := fs + pad.y * 2

	var org: Vector2
	var left_label_x = min_x + 4.0
	var top_label_y = min_y + 4.0

	if es_horizontal:
		var orig_y := screen_pos - 8.0 - pad.y * 2.0
		if orig_y < min_y + 4.0:
			orig_y = screen_pos + 8.0
		org = Vector2(left_label_x, orig_y)
	else:
		var orig_x := screen_pos + 8.0
		if orig_x + box_w > max_x - 4.0:
			orig_x = screen_pos - box_w - 8.0
		org = Vector2(orig_x, top_label_y)

	# Asegurar que la caja quede completamente dentro del lienzo visible
	if org.x < min_x or (org.x + box_w) > max_x:
		return
	if org.y < min_y or (org.y + box_h) > max_y:
		return

	var caja := Rect2(org, Vector2(box_w, box_h))
	draw_rect(caja, Color(0.12, 0.12, 0.14, 0.92), true)
	draw_string(font, org + Vector2(pad.x, fs + pad.y - 1), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)

## Redondea la coord de una guía: al paso de cuadrícula si está activa, si no al píxel.
func _snap_guia(world_coord: float) -> float:
	var sm := get_node_or_null("/root/SnapManager")
	if sm and sm.grid_enabled and sm.grid_size > 0.0:
		return round(world_coord / sm.grid_size) * sm.grid_size
	return round(world_coord)

func idx_activo(idx: int, es_h: bool) -> bool:
	return indice_guia_activa == idx and hover_es_horizontal == es_h

# ==============================================================================
# SISTEMA DE DESTELLOS ANIMADOS (Flashes)
# ==============================================================================
func _lanzar_flash(es_horizontal: bool, color_inicial: Color) -> void:
	var tween = create_tween()
	if es_horizontal:
		color_actual_flash_h = color_inicial
		tween.tween_property(self, "color_actual_flash_h:a", 0.0, 0.4).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	else:
		color_actual_flash_v = color_inicial
		tween.tween_property(self, "color_actual_flash_v:a", 0.0, 0.4).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

func _actualizar_vistas() -> void:
	if regla_horizontal: regla_horizontal.queue_redraw()
	if regla_vertical: regla_vertical.queue_redraw()
	queue_redraw()
	_publicar_guias_al_snap()

## Publica las guías (coords de mundo) al SnapManager para que las figuras
## puedan imantarse a ellas al arrastrar. `guias_verticales` = coords X (líneas
## verticales); `guias_horizontales` = coords Y (líneas horizontales).
func _publicar_guias_al_snap() -> void:
	var sm := get_node_or_null("/root/SnapManager")
	if sm and sm.has_method("set_guides"):
		sm.set_guides(guias_verticales, guias_horizontales)

# ==============================================================================
# CONVERSIONES MATEMÁTICAS
# ==============================================================================
## Origen de las reglas: la esquina superior izquierda de la página activa
## (como Inkscape / Affinity / Illustrator). Antes medían en coordenadas
## globales del lienzo: cada página nueva va a la derecha de la anterior, así
## que los números nunca coincidían con la página (empezaba en 100, 1000…).
var _canvas_ref: Node = null

func origen() -> Vector2:
	if not is_instance_valid(_canvas_ref):
		_canvas_ref = get_tree().get_first_node_in_group("_vectopen_canvas") if is_inside_tree() else null
	if _canvas_ref:
		var am := _canvas_ref.get_node_or_null("manager_script")
		if am and am.has_method("get_active_artboard"):
			var ab = am.get_active_artboard()
			if is_instance_valid(ab) and ab is Node2D:
				return (ab as Node2D).global_position
	return Vector2.ZERO

func _calcular_paso(zoom: float) -> int:
	if zoom > 6: return 10
	if zoom > 2: return 50
	if zoom < 0.4: return 500
	return 100

func _pantalla_a_lienzo_x(px: float) -> float:
	return (camera.get_screen_center_position().x - (get_viewport_rect().size.x / 2) / camera.zoom.x) + (px / camera.zoom.x)

func _pantalla_a_lienzo_y(px: float) -> float:
	return (camera.get_screen_center_position().y - (get_viewport_rect().size.y / 2) / camera.zoom.y) + (px / camera.zoom.y)

# ── API pública para Panel de Configuración ──────────────────────────────

func set_ruler_h_visible(v: bool) -> void:
	if regla_horizontal: regla_horizontal.visible = v

func set_ruler_v_visible(v: bool) -> void:
	if regla_vertical: regla_vertical.visible = v

func is_ruler_h_visible() -> bool:
	return regla_horizontal.visible if regla_horizontal else false

func is_ruler_v_visible() -> bool:
	return regla_vertical.visible if regla_vertical else false

func clear_all_guides() -> void:
	guias_horizontales.clear()
	guias_verticales.clear()
	queue_redraw()
	_publicar_guias_al_snap()

## Guías activas en coords de mundo (para el imán / API externa).
func get_guides_x() -> Array:
	return guias_verticales.duplicate()

func get_guides_y() -> Array:
	return guias_horizontales.duplicate()

func toggle_guides_visible(v: bool) -> void:
	if not v:
		clear_all_guides()
