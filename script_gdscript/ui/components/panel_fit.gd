# =============================================================================
# RUTA: res://script_gdscript/ui/components/panel_fit.gd
# Que un panel de herramienta (Pincel, Bézier y nodos) quepa siempre en la
# ventana: si sobresale por abajo (o por arriba) se sube, y si es más alto que
# la ventana se limita y se desplaza por dentro. Antes la parte de abajo
# quedaba tapada por el borde.
# =============================================================================
extends RefCounted

static func fit(panel: Control, scroll: ScrollContainer) -> void:
	if not is_instance_valid(panel) or not panel.is_inside_tree() or not panel.visible or not is_instance_valid(scroll):
		return
	var vp := panel.get_viewport_rect().size
	var content := scroll.get_child(0) as Control
	var want := content.get_combined_minimum_size().y if content else panel.size.y
	if is_docked(panel):
		# acoplado: se desplaza el inspector; una barra propia lo ensanchaba
		# y sobresalía por la derecha
		scroll.custom_minimum_size.y = want
		return
	var room := vp.y - 16.0
	# Espacio REAL: desde donde lo coloca su contenedor (bajo la barra de
	# arriba) hasta el borde inferior. Con la ventana entera, el gestor lo
	# volvía a bajar y sobresalía por abajo (1024×600 al 85 %).
	var frame_pad := maxf(panel.size.y - scroll.size.y, 0.0)
	var below := vp.y - 8.0 - panel.global_position.y - frame_pad
	if below >= 240.0:
		room = minf(room, below + 4.0)
	scroll.custom_minimum_size.y = minf(want, room - 4.0)
	panel.reset_size()
	var r := panel.get_global_rect()
	var dy := 0.0
	if r.end.y > vp.y - 8.0:
		dy = vp.y - 8.0 - r.end.y
	if r.position.y + dy < 8.0:
		dy = 8.0 - r.position.y
	if dy != 0.0:
		panel.global_position.y += dy

## Acoplado en el inspector (Modern): lo coloca y desplaza su contenedor.
static func is_docked(panel: Control) -> bool:
	var p := panel.get_parent()
	return p != null and p.get_parent() is ToolPanelDock
