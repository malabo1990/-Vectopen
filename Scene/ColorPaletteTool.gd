# ==========================================
# RUTA: res://scripts/ColorPaletteTool.gd
# CONFIGURACIÓN: Asignar al nodo raíz de la herramienta de paletas
# ==========================================
extends Control
class_name ColorPaletteTool

# --- REFERENCIAS DE INTERFAZ ---
@export var slider_palette_size: HSlider       # Deslizador para elegir cantidad de colores
@export var label_palette_count: Label        # Texto numérico (ej: "5")
@export var container_samples: FlowContainer   # Contenedor auto-ajustable
@export var nodo_color_rect: ColorRect         # Tu color plano activo de referencia

# --- CONFIGURACIÓN DE DISEÑO MINIMALISTA (Estilo estándar/un editor profesional) ---
@export var sample_min_size: Vector2 = Vector2(38, 52)
@export var font_size_hex: int = 9

# Variable interna para vigilar el color real en cada frame de forma ultra-precisa
var _color_anterior_referencia: Color = Color.TRANSPARENT

func _ready() -> void:
	_verificar_referencias()
	_configurar_componentes()
	
	# Conectar señales de cambio de color
	_connect_color_signals()
	
	_aplicar_tema()
	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_signal("theme_changed") and not tm.theme_changed.is_connected(_on_theme_changed):
		tm.theme_changed.connect(_on_theme_changed)

	# Forzar la primera construcción limpia de la interfaz
	_actualizar_paleta_interfaz(int(slider_palette_size.value))

func _on_theme_changed(_mode: String) -> void:
	_aplicar_tema()
	_actualizar_paleta_interfaz(int(slider_palette_size.value))

## The panel, labels and slider were hardcoded for a white theme.
func _aplicar_tema() -> void:
	var panel_sb := ProUIStyle.flat(ProUIStyle.col("PANEL_SURFACE"), 10, ProUIStyle.col("BORDER"))
	panel_sb.shadow_color = Color(0, 0, 0, 0.35 if ProUIStyle.is_dark() else 0.10)
	panel_sb.shadow_size = 12
	panel_sb.shadow_offset = Vector2(0, 4)
	add_theme_stylebox_override("panel", panel_sb)
	if is_instance_valid(container_samples):
		container_samples.add_theme_constant_override("h_separation", 4)
		container_samples.add_theme_constant_override("v_separation", 4)
		var holder := container_samples.get_parent()
		if holder is PanelContainer:
			holder.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	for l in find_children("", "Label", true, false):
		if container_samples and container_samples.is_ancestor_of(l):
			continue
		var is_title := String(l.name).begins_with("Titulo")
		(l as Label).add_theme_color_override("font_color", ProUIStyle.col("PANEL_TEXT") if is_title else ProUIStyle.col("TEXT_SECONDARY"))
		(l as Label).add_theme_font_size_override("font_size", 12 if is_title else 11)
	if is_instance_valid(slider_palette_size):
		ProUIStyle.style_slider(slider_palette_size)

func _process(_delta: float) -> void:
	# Poliar cambio de color como fallback para paleta dinámica en tiempo real
	if is_instance_valid(nodo_color_rect):
		var current := nodo_color_rect.color
		if current != _color_anterior_referencia:
			_color_anterior_referencia = current
			_actualizar_paleta_interfaz(int(slider_palette_size.value))

# Conectar con el sistema ToggleVisibility para regenerar la paleta al mostrar el panel
func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		if is_visible_in_tree():
			_actualizar_paleta_interfaz(int(slider_palette_size.value))

func _connect_color_signals() -> void:
	# Conectar señales para actualizar la paleta cuando el color cambia
	if GlobalEvents:
		# UX-20: SIN escuchar GlobalEvents.color_changed: cada paleta sigue solo
		# a SU selector (lo vigila _process). Con la señal global, el color
		# elegido para el trazo se escribía en la muestra del selector del
		# relleno y acababa también en el relleno.
		if GlobalEvents.has_signal("gradient_changed") and not GlobalEvents.gradient_changed.is_connected(_on_gradient_changed):
			GlobalEvents.gradient_changed.connect(_on_gradient_changed)

func _on_color_changed(new_color: Color) -> void:
	if is_instance_valid(nodo_color_rect):
		nodo_color_rect.color = new_color
		_color_anterior_referencia = new_color
		_actualizar_paleta_interfaz(int(slider_palette_size.value))

func _on_gradient_changed(_gradient: Gradient) -> void:
	# Si el color actual es parte de un gradiente, actualizar
	if is_instance_valid(nodo_color_rect):
		_actualizar_paleta_interfaz(int(slider_palette_size.value))

# ── Configuración Inicial y Validaciones ──────────────────────────────────────

func _verificar_referencias() -> void:
	assert(slider_palette_size, "ERROR: Falta asignar 'slider_palette_size' en el Inspector.")
	assert(label_palette_count, "ERROR: Falta asignar 'label_palette_count' en el Inspector.")
	assert(container_samples, "ERROR: Falta asignar 'container_samples' en el Inspector.")
	assert(nodo_color_rect, "ERROR: Falta asignar 'nodo_color_rect' en el Inspector.")

## UX-20: panel compacto (antes 460×458 casi vacío), textos en español y el
## contador con el valor real (decía «2» con 3 colores).
const PANEL_W := 300.0
var _refit_done := false
const PAD := 14

func _configurar_componentes() -> void:
	slider_palette_size.min_value = 3 # Mínimo 3: [Blanco] [Color] [Negro]
	slider_palette_size.max_value = 11
	slider_palette_size.step = 1
	slider_palette_size.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if label_palette_count:
		label_palette_count.text = str(int(slider_palette_size.value))
		label_palette_count.custom_minimum_size.x = 18
	var title := find_child("Titulo_Colorpallete", true, false) as Label
	if title:
		title.text = tr("Tonos del color")
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	var count_lbl := find_child("Numero palette", true, false) as Label
	if count_lbl:
		count_lbl.text = tr("Colores")
	# La fila «Color:» no mostraba nada.
	var lone := find_child("Color", true, false) as Label
	if lone and lone.get_parent() is Control:
		(lone.get_parent() as Control).visible = false
	var margin := get_node_or_null("MarginContainer") as MarginContainer
	if margin:
		for side in ["margin_left", "margin_top", "margin_right", "margin_bottom"]:
			margin.add_theme_constant_override(side, PAD)
		var box := margin.get_node_or_null("BoxContainer") as BoxContainer
		if box:
			box.alignment = BoxContainer.ALIGNMENT_BEGIN
			box.add_theme_constant_override("separation", 10)
	var holder := container_samples.get_parent() as Control
	if holder:
		holder.size_flags_vertical = Control.SIZE_SHRINK_BEGIN

## Ajusta el panel a su contenido (ancho fijo, alto según las filas).
func _fit_size() -> void:
	var margin := get_node_or_null("MarginContainer") as Control
	if margin == null:
		return
	size = Vector2(PANEL_W, size.y)
	var h := margin.get_combined_minimum_size().y
	custom_minimum_size = Vector2(PANEL_W, h)
	size = Vector2(PANEL_W, h)
	# El FlowContainer calcula su alto con el ANCHO que tenía: con el ancho
	# nuevo, otra pasada (antes quedaba mucho espacio vacío debajo).
	if not _refit_done:
		_refit_done = true
		await get_tree().process_frame
		_refit_done = false
		if is_inside_tree():
			h = margin.get_combined_minimum_size().y
			custom_minimum_size = Vector2(PANEL_W, h)
			size = Vector2(PANEL_W, h)
	# Con el tamaño nuevo, el selector la vuelve a colocar dentro de la pantalla.
	var g := _gestor()
	if g and g.has_method("_on_picker_moved"):
		g._on_picker_moved()
	if not slider_palette_size.value_changed.is_connected(_on_slider_value_changed):
		slider_palette_size.value_changed.connect(_on_slider_value_changed)

func _on_slider_value_changed(value: float) -> void:
	if label_palette_count:
		label_palette_count.text = str(int(value))
	_actualizar_paleta_interfaz(int(value))

# ── Lógica Maestra de Renderizado (Blanco ➔ Color ➔ Negro) ───────────────────

func _actualizar_paleta_interfaz(cantidad: int) -> void:
	if not is_inside_tree() or not is_instance_valid(nodo_color_rect): 
		return
	
	# 1. Limpieza absoluta e inmediata de los hijos del FlowContainer
	for child in container_samples.get_children():
		container_samples.remove_child(child)   # fuera ya: no cuenta en el tamaño
		child.queue_free()
		
	var color_base = nodo_color_rect.color
	
	# 2. Bucle matemático de interpolación lineal (.lerp)
	for i in range(cantidad):
		var color_calculado: Color
		var ratio := float(i) / float(cantidad - 1)
		
		if ratio < 0.5:
			# Tramo Izquierdo: De Blanco Puro a Color de Referencia
			var t = ratio / 0.5
			color_calculado = Color.WHITE.lerp(color_base, t)
		elif ratio > 0.5:
			# Tramo Derecho: De Color de Referencia a Negro Puro
			var t = (ratio - 0.5) / 0.5
			color_calculado = color_base.lerp(Color.BLACK, t)
		else:
			# Centro Perfecto
			color_calculado = color_base
			
		# 3. Muestra + su código debajo (antes el código iba DENTRO de la
		# muestra y no cabía: «#3366E6» se salía por los lados)
		var hex := "#" + color_calculado.to_html(false).to_upper()
		var cell := VBoxContainer.new()
		cell.add_theme_constant_override("separation", 3)
		cell.custom_minimum_size = Vector2(46, 0)
		cell.mouse_filter = Control.MOUSE_FILTER_STOP
		cell.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		cell.tooltip_text = hex

		# Rounded swatch; the reference color gets an interactive ring
		var is_base := color_calculado.is_equal_approx(color_base)
		var tm := get_node_or_null("/root/ThemeManager")
		var ring: Color = tm.get_interactive_color() if (tm and tm.has_method("get_interactive_color")) else ProUIStyle.col("ACCENT")
		var swatch := Panel.new()
		swatch.custom_minimum_size = Vector2(46, 34)
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sw := ProUIStyle.flat(color_calculado, 7, ring if is_base else ProUIStyle.col("BORDER"))
		if is_base:
			sw.set_border_width_all(2)
		swatch.add_theme_stylebox_override("panel", sw)
		cell.add_child(swatch)
		var color_box := ColorRect.new()   # keeps the color for the click handler
		color_box.color = color_calculado
		color_box.visible = false
		cell.add_child(color_box)

		var label_hex := Label.new()
		label_hex.text = hex.substr(1)
		label_hex.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label_hex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label_hex.add_theme_font_size_override("font_size", font_size_hex)
		label_hex.add_theme_color_override("font_color", ProUIStyle.col("PANEL_TEXT") if is_base else ProUIStyle.col("TEXT_SECONDARY"))
		cell.add_child(label_hex)

		# Evento de clic: Si pulsas la muestra, se convierte en el nuevo color de referencia
		cell.gui_input.connect(func(event): _on_cell_clicked(event, color_box.color))

		container_samples.add_child(cell)
	_fit_size.call_deferred()

func _on_cell_clicked(event: InputEvent, color_seleccionado: Color) -> void:
	if not (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT):
		return
	accept_event()   # el clic es de la paleta: nunca llega al lienzo
	# UX-20: se aplica al SOLTAR. Aplicarlo al pulsar regeneraba la paleta a
	# mitad del clic: la muestra desaparecía, el «soltar» caía en el lienzo y
	# el objeto se deseleccionaba.
	if not event.pressed:
		if is_instance_valid(nodo_color_rect):
			nodo_color_rect.color = color_seleccionado
			_color_anterior_referencia = color_seleccionado
		
		# UX-20: el color va a lo que se esté editando con el selector (relleno o
		# trazo, con su deshacer), y el selector lo muestra. Antes siempre iba
		# al relleno y el selector seguía con el color anterior.
		var gestor := _gestor()
		if gestor and gestor.has_method("establecer_color"):
			gestor.establecer_color(color_seleccionado, true)
			return
		var cc := (get_tree().root.get_node_or_null("ColorCore") if is_inside_tree() else null) if get_tree() else get_node_or_null("/root/ColorCore")
		if cc and cc.has_method("set_color"):
			cc.set_color(color_seleccionado)
		elif "object_style_changed" in GlobalEvents:
			GlobalEvents.object_style_changed.emit()

func _gestor() -> Node:
	var n: Node = get_parent()
	while n:
		if n.get_script() and n.get_script().get_global_name() == "GestorColor":
			return n
		n = n.get_parent()
	return null
