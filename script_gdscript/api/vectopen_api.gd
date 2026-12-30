# =============================================================================
# RUTA: res://script_gdscript/api/vectopen_api.gd
# API PÚBLICA de Vectopen para scripts (pestaña Script) y complementos.
#
# Es la ÚNICA puerta que un script o complemento necesita: crear figuras,
# leer/escribir propiedades (las mismas del Inspector), selección, artboards,
# grupos, borrar/duplicar, importar SVG, deshacer/rehacer y registrar
# operadores/paneles (complementos). Por dentro usa los sistemas reales
# (InspectorCore, HistoryManager, SelectionManager, ArtboardManager), así que
# lo que hace un script es idéntico a lo que hace el usuario a mano.
#
# DESHACER: todo lo que se haga entre begin()/end() (o dentro de
# transaction()) es UN solo paso de deshacer. Fuera de una transacción, cada
# llamada que modifica es su propio paso. La pestaña Script envuelve cada
# ejecución en una transacción: "Ctrl+Z" deshace el script entero.
#
# Coordenadas: las de documento del artboard (origen arriba-izquierda);
# las figuras se colocan por su CENTRO, como en la app.
#
# Estabilidad: lo documentado con "##" es la API estable (API_VERSION). Los
# métodos que empiezan por "_" son internos y pueden cambiar.
# =============================================================================
class_name VectopenAPI
extends RefCounted

const API_VERSION := "1.0"
const SvgImport = preload("res://script_gdscript/system/svg_import.gd")

## Referencia de la API (autocompletado y ayuda de la pestaña Script).
## [grupo, firma, descripción]. Un test comprueba que coincide con el código.
const REFERENCE := [
	["Información", "version() -> String", "Versión de la API"],
	["Información", "info(texto)", "Escribe en la consola (también print())"],
	["Información", "warn(texto)", "Aviso en la consola"],
	["Información", "error(texto)", "Error: el script cuenta como fallido y se deshace"],
	["Información", "wait(segundos)", "Pausa (usar con await)"],
	["Artboards", "artboard() -> Node2D", "Artboard activo"],
	["Artboards", "artboards() -> Array", "Todos los artboards"],
	["Artboards", "set_active_artboard(artboard)", "Cambia el artboard activo"],
	["Artboards", "artboard_size(artboard = null) -> Vector2", "Tamaño del artboard"],
	["Consulta", "shapes(padre = null, recursivo = false) -> Array", "Objetos del artboard (o de un grupo)"],
	["Consulta", "find(nombre) -> Node2D", "Objeto por nombre"],
	["Consulta", "kind_of(objeto) -> String", "rectangle, ellipse, polygon, star, path, text, image, group…"],
	["Consulta", "is_shape(nodo) -> bool", "¿Es un objeto del documento?"],
	["Selección", "selection() -> Array", "Objetos seleccionados"],
	["Selección", "select(objeto_o_lista)", "Selecciona"],
	["Selección", "clear_selection()", "Quita la selección"],
	["Propiedades", "props() -> Array", "Nombres de propiedades del Inspector"],
	["Propiedades", "get_prop(objeto, prop)", "Lee una propiedad (Inspector o del nodo)"],
	["Propiedades", "set_prop(objeto, prop, valor) -> bool", "Cambia una propiedad (con deshacer). También «locked» (bloquear la capa)"],
	["Propiedades", "set_props(objeto, {prop: valor})", "Varias a la vez"],
	["Propiedades", "set_fill(objeto, color)", "Color de relleno"],
	["Propiedades", "set_stroke(objeto, color, grosor = -1)", "Color y grosor del trazo"],
	["Propiedades", "get_position(objeto) -> Vector2", "Centro en coordenadas del artboard"],
	["Propiedades", "set_position(objeto, pos)", "Mueve el centro a pos"],
	["Propiedades", "move(objeto, delta)", "Desplaza"],
	["Propiedades", "set_rotation(objeto, grados)", "Rotación en grados"],
	["Crear", "add_rect(centro, tamaño, radio = 0) -> Node2D", "Rectángulo"],
	["Crear", "add_ellipse(centro, tamaño) -> Node2D", "Elipse / círculo"],
	["Crear", "add_polygon(centro, radio, lados, radio_esquinas = 0) -> Node2D", "Polígono regular"],
	["Crear", "add_star(centro, radio, puntas = 5, ratio_interior = 0.5) -> Node2D", "Estrella"],
	["Crear", "add_shape(puntos) -> Node2D", "Polígono libre por vértices"],
	["Crear", "add_path(puntos, cerrado = false) -> Node2D", "Trazado de líneas rectas"],
	["Crear", "add_curve(curve2d, cerrado = false) -> Node2D", "Trazado Bézier (Curve2D con tiradores)"],
	["Crear", "add_line(a, b, grosor = 2, color = negro) -> Node2D", "Línea"],
	["Crear", "add_text(pos, texto, tamaño = 24, color = negro) -> Node2D", "Texto (pos = arriba-izquierda)"],
	["Crear", "add_text_box(rect, texto, tamaño = 14, color = negro, columnas = 1, separación = 20, nombre) -> Node2D", "Marco de texto: ajusta al ancho de rect, en columnas"],
	["Crear", "import_svg(svg_texto, pos = (0,0)) -> Node2D", "SVG como grupo de trazados"],
	["Crear", "add(nodo, padre = null) -> Node2D", "Añade un nodo ya configurado"],
	["Relleno inteligente", "fill_regions(opciones = {}) -> Array", "Zonas cerradas por líneas, cruces y huecos pequeños en la página activa: [{index, point, box, area}]. opciones: mode (auto, exact, small, medium, large, custom), gap (px, con custom), only (contar solo estos objetos)"],
	["Relleno inteligente", "smart_fill(donde, pintura, opciones = {}) -> Array", "Rellena zonas con un objeto independiente que sigue a las líneas al editarlas. donde: punto global, lista de puntos, \"all\" o índices de fill_regions(). pintura: Color, degradado {type: linear, stops…}, patrón {type: pattern, id, params} o una lista (se reparten). opciones: las de fill_regions, map, keep (no tocar las ya rellenas)"],
	["Relleno inteligente", "fill_map(opciones = {}) -> Dictionary", "Mapa de zonas de la página, para usarlo varias veces en opciones.map"],
	["Relleno inteligente", "close_gaps(opciones = {}) -> int", "Cierra de verdad los huecos que el relleno salta: alarga la punta de cada línea hasta la otra. Devuelve cuántos cerró"],
	["Organizar", "delete(objeto_o_lista)", "Borra"],
	["Organizar", "duplicate(objeto, desplazamiento = (20,20)) -> Node2D", "Copia"],
	["Organizar", "group(lista, nombre = \"Grupo\") -> Node2D", "Agrupa"],
	["Texto", "text_to_curves(texto) -> Node2D", "Convierte un texto en curvas: un grupo con una forma por letra (Ctrl+Mayús+O)"],
	["Texto", "text_styles() -> Array", "Estilos de texto del documento: [{id, name, props}]"],
	["Texto", "add_text_style(nombre, texto_o_props, vincular = []) -> String", "Crea un estilo de texto con nombre (desde un texto o {font_size, font_family, font_weight, font_italic, line_spacing, letter_spacing, fill_color, text_align}); devuelve su id"],
	["Texto", "apply_text_style(estilo, textos) -> bool", "Aplica un estilo (id o nombre) a uno o varios textos y los vincula"],
	["Texto", "update_text_style(estilo, texto_o_props) -> int", "Redefine el estilo: actualiza todos los textos vinculados (respeta sus retoques); devuelve cuántos cambió"],
	["Texto", "rename_text_style(estilo, nombre) -> bool", "Renombra un estilo de texto"],
	["Texto", "remove_text_style(estilo) -> bool", "Borra un estilo (sus textos quedan desvinculados, sin cambiar)"],
	["Texto", "text_style_of(texto) -> String", "Id del estilo vinculado al texto (\"\" si ninguno)"],
	["Texto", "detach_text_style(textos)", "Desvincula textos de su estilo"],
	["Trazo", "stroke_to_outline(trazo) -> Node2D", "Convierte un trazo de pincel en una figura rellena editable con su misma forma (Ctrl+Mayús+O)"],
	["Componentes", "make_symbol(objeto_o_lista, nombre = \"\") -> Node2D", "Convierte en componente vinculado (agrupa si hace falta): todas sus copias se actualizan al editar cualquiera"],
	["Componentes", "place_symbol(componente, centro) -> Node2D", "Coloca una copia nueva del componente (id o nombre)"],
	["Componentes", "symbols() -> Array", "Componentes del documento: [{id, name, count}]"],
	["Componentes", "symbol_of(objeto) -> String", "Id del componente al que pertenece el objeto (\"\" si ninguno)"],
	["Componentes", "detach_symbol(objeto) -> bool", "Desvincula una copia: queda como grupo normal"],
	["Fusión", "make_blend_chain([a, b, c…], opciones = {}, guia = null) -> Node2D", "Fusión de varios objetos en cadena (A → B → C …): intermedios entre cada par; la guía recorre toda la cadena"],
	["Objetos", "shape_to_path(figura) -> Node2D", "Convierte una figura (polígono, rectángulo, elipse, estrella…) en un trazado Bézier editable con la misma forma y estilo; un paso de deshacer"],
	["Fusión", "reverse_blend(fusion)", "Invierte el orden de la cadena de una fusión (C → B → A), con deshacer"],
	["Fusión", "release_blend(fusion)", "Suelta una fusión: quita los pasos y deja los objetos sueltos, con deshacer"],
	["Fusión", "make_blend(a, b, opciones = {}, guia = null) -> Node2D", "Fusión (Blend) entre dos figuras: intermedios de forma, color, trazo y opacidad. Opciones: mode \"steps\"|\"distance\", steps, spacing, orient; guia = trazado por el que se reparten. Se rehace sola al cambiar A, B o la guía"],
	["Fusión", "blend_set(fusion, opciones) -> void", "Cambia pasos / modo / separación / orientación de una fusión (un paso de deshacer)"],
	["Fusión", "expand_blend(fusion) -> void", "Expandir: los intermedios pasan a ser figuras independientes"],
	["Repetir", "make_repeat(objetos, opciones = {}, guia = null) -> Node2D", "Repetir en vivo. Opciones: mode \"grid\"|\"radial\"|\"mirror\"|\"path\"|\"scatter\", cols, rows, gap_x, gap_y, count, radius, sweep, rings, axes, axis_angle, spacing, area_w, area_h, min_gap, seed, end_scale, jitter_rot…; guia = trazado que siguen las copias o figura que limita el modo disperso"],
	["Repetir", "repeat_set(repeticion, opciones) -> void", "Cambia ajustes de una repetición (un deshacer)"],
	["Repetir", "repeat_params(repeticion) -> Dictionary", "Ajustes actuales de una repetición"],
	["Repetir", "expand_repeat(repeticion) -> void", "Expandir: las copias pasan a ser objetos normales"],
	["Repetir", "release_repeat(repeticion) -> Array", "Quita las copias; devuelve los originales sueltos"],
	["Arte procedural", "art_generators() -> Array", "Generadores con sus ajustes: [{id, name, category, controls}]. Todos con semilla o deterministas: mismos ajustes, mismo dibujo"],
	["Arte procedural", "make_art(id, destino = null, opciones = {}) -> Node2D", "Dibujo procedural vivo (semitonos, Voronoi, campo de flujo, low poly…). destino = figura cerrada (la llena), imagen (da el tono) o null (la página); opciones = ajustes del generador, «colors» [\"#rrggbb\"…] y «bg»"],
	["Arte procedural", "art_params(dibujo) -> Dictionary", "Ajustes del dibujo"],
	["Arte procedural", "art_set(dibujo, opciones)", "Cambia ajustes ({seed: 12}); {type: \"voronoi\"} cambia de generador"],
	["Arte procedural", "expand_art(dibujo)", "Convierte el dibujo en un grupo normal de trazados"],
	["Arte procedural", "art_to_image(dibujo, escala = 2.0) -> Sprite2D", "Convierte el dibujo en una imagen"],
	["Páginas", "data_merge(plantilla, csv, opciones = {}) -> Array", "Combinación de datos (catálogos): una ficha por fila del CSV (ruta o texto) a partir de la plantilla (grupo o texto con {campo}), en rejilla en páginas nuevas «Catálogo». Opciones: gap, margin. Devuelve las páginas; un paso de deshacer"],
	["Páginas", "make_toc(posicion = Vector2(60, 60)) -> Node2D", "Índice: un texto con el nombre y el número de cada página (sin las maestras); se actualiza solo al renombrar / añadir páginas"],
	["Páginas", "set_master_page(pagina, es_maestra = true) -> void", "Marca una página como MAESTRA (cabecera, pie, número de página…): lo suyo aparece debajo de las páginas que la usan"],
	["Páginas", "use_master(paginas, maestra) -> void", "Las páginas (una o lista) usan esa maestra (nombre o nodo; \"\" = ninguna)"],
	["Páginas", "use_master_parity(maestra_pares, maestra_impares) -> void", "Maestras distintas para las páginas pares (izquierda) e impares (derecha), como un libro"],
	["Archivo", "print_dialog() -> Window", "Abre el diálogo Imprimir (impresora o PDF, copias, páginas, papel, mosaico, marcas de corte)"],
	["Archivo", "printers() -> Dictionary", "Impresoras del sistema: {list, default, error} (CUPS en Linux / macOS, cola de Windows)"],
	["Archivo", "print_pages(impresora, ajustes = {}) -> Dictionary", "Imprime sin diálogo, con efectos (await). ajustes: copies, pages (all/current/range), range, paper (A4…), orientation, scale (fit/actual/tile), marks, bleed, duplex"],
	["Exportar", "add_slice(rect, nombre) -> Node2D", "Sector de exportación: una zona con nombre de la página (no se imprime ni sale al exportar la página)"],
	["Exportar", "export_slices(carpeta, formatos = [\"png\"], escalas = [1, 2]) -> Array", "Exporta todos los sectores de la página activa (PNG a 1×, 2×…, SVG o PDF), con efectos (await). Devuelve las rutas"],
	["Color", "artwork_colors(objetos) -> Array", "Recolorear: colores únicos de la selección (rellenos, bordes, degradados, textos) con cuántas veces salen"],
	["Color", "make_palette(tipo, base, cuantos = 5, variante = 0) -> Array[Color]", "Paleta calculada (OKLCH): analogous, complementary, split, triadic, tetradic, mono, golden o cosine. El primer color es la base"],
	["Color", "recolor(objetos, mapa = {}, ajuste = {}) -> int", "Recolorear ilustración: mapa {\"#rrggbb\": Color} y/o ajuste {hue, saturation, lightness}; un deshacer. Devuelve cuántos cambios"],
	["Edición de trazados", "knife(objetos, linea_global) -> Array", "Cuchillo: parte las figuras y trazados que cruza la línea (coordenadas globales). Devuelve las piezas"],
	["Edición de trazados", "erase_vector(objetos, trazo_global, grosor) -> Array", "Borrador vectorial: quita de las figuras la zona del trazo con ese grosor"],
	["Edición de trazados", "scissors(objeto, punto_global, tolerancia = 6) -> Array", "Tijeras: corta el contorno en el punto (un cerrado pasa a abierto; un abierto, en dos)"],
	["Edición de trazados", "outline_stroke(objeto) -> Node2D", "Contornear trazo: el borde pasa a ser una figura rellena del color del trazo (con el relleno aparte, en un grupo)"],
	["Efectos de forma", "add_path_effect(node, tipo, params = {}) -> bool", "Añade un efecto de forma en vivo (Desplazar trazado, Redondear esquinas, Espejo, Repetición radial / en cuadrícula, Transformar, Aspereza, Zigzag, Fruncir y engordar, Torcer, Arco, Onda, Abombar, Doblar, Perspectiva, Boceto, Tramado) a una figura, trazado, trazo de pincel, texto o grupo (el grupo los aplica a todo su contenido). tipo en inglés: \"Offset Path\", \"Mirror\"…"],
	["Efectos de forma", "expand_shape_fx(node) -> Node2D", "Expandir: convierte los efectos de forma en trazados normales (uno o un grupo) con el mismo estilo; en un trazo de pincel, trazos de pincel; en un texto, sus letras como trazados; en un grupo, todo su contenido; un paso de deshacer"],
	["Efectos de forma", "node_has_shape_fx(node) -> bool", "¿El objeto tiene efectos de forma activos? (figuras, trazados, trazos de pincel, textos y grupos; también los heredados de su grupo)"],
	["Páginas", "arrange_spreads() -> void", "Pliegos enfrentados: coloca las páginas como un libro abierto (la 1 sola a la derecha, luego 2-3, 4-5…)"],
	["Contenedores", "make_layout(objetos, opciones = {}) -> Node2D", "Auto Layout: hace contenedor un grupo (o agrupa la selección; un rectángulo solo se convierte en contenedor con ese fondo). Opciones: mode \"row\"|\"column\"|\"grid\"|\"wrap\", gap, padding, align \"start\"|\"center\"|\"end\"|\"space-between\", cross, columns, wrap_width, auto (fondo a la medida)"],
	["Contenedores", "release_layout(contenedor) -> void", "Quita el Auto Layout: los objetos quedan donde están"],
	["Luces", "add_light(posicion, tipo = \"point\", opciones = {}) -> Node2D", "Luz 2D: tipo \"point\" (radial) o \"directional\" (sol); opciones: color, energy, radius, angle, falloff (0–1), mode \"add\"|\"mix\"|\"sub\", shadows (las figuras de la página proyectan sombra). Sale en PNG/JPEG/WEBP"],
	["Archivo", "preview_document(ruta = \"\") -> Window", "VTP Preview: abre un .vtp en un visor de solo lectura (sin ruta, pide el archivo); no toca el documento abierto ni ejecuta su código"],
	["Componentes", "set_symbol_sync(activo)", "Sincronizar: apagado, los cambios dentro de una copia son retoques locales"],
	["Componentes", "sync_symbols() -> int", "Propaga ya los cambios pendientes (normalmente es automático)"],
	["Texto", "text_on_path(texto, trazado, params) -> Line2D", "Texto en trazado: el texto sigue la curva una vez, apoyado en ella y enlazado (se rehace al editar el texto o la curva). params: align (0 inicio · 0,5 centro · 1 final), offset, flip"],
	["Texto", "release_text_on_path(trazo) -> Node2D", "Separa un texto en trazado: vuelve a mostrar el texto original y quita el trazo"],
	["Colores", "global_colors() -> Array", "Colores globales del documento: [{id, name, color}]"],
	["Colores", "add_global_color(nombre, color) -> String", "Crea un color global (muestra del documento); devuelve su id"],
	["Colores", "apply_global_color(color, objetos, canal = \"fill\") -> bool", "Vincula el relleno (\"fill\") o el trazo (\"stroke\") de los objetos al color global (id o nombre)"],
	["Colores", "set_global_color(color, nuevo) -> int", "Cambia el color global y todos los objetos que lo usan; devuelve cuántos"],
	["Colores", "rename_global_color(color, nombre) -> bool", "Renombra un color global"],
	["Tablas", "add_table(rect, filas, columnas, datos = [], opciones = {}) -> Node2D", "Tabla: cabecera, cebreado, bordes; datos = [[texto…]…]; opciones: header, zebra, font_size, align (por columna), border, colors"],
	["Tablas", "table_set_cell(tabla, fila, columna, texto)", "Cambia el texto de una celda"],
	["Tablas", "table_insert_row(tabla, en = -1)", "Añade una fila (al final con -1)"],
	["Tablas", "table_delete_row(tabla, fila)", "Borra una fila"],
	["Tablas", "table_insert_col(tabla, en = -1, ancho = 120)", "Añade una columna"],
	["Tablas", "table_delete_col(tabla, columna)", "Borra una columna"],
	["Tablas", "table_set(tabla, opciones)", "Cambia opciones: col_w, row_h, align, header, zebra, font_size, border, colors"],
	["Tablas", "table_data(tabla) -> Array", "Textos de la tabla [[…]…]"],
	["Organizar", "simplify_path(objeto_o_lista, tolerancia = 1.0, opciones = {}) -> int", "Simplifica trazados Bézier (también dentro de grupos): menos nodos con la misma forma (± tolerancia px). opciones: corner (grados de una esquina), keep_corners. Devuelve los nodos quitados"],
	["Organizar", "smooth_path(objeto_o_lista, cantidad = 50, opciones = {}) -> int", "Alisa trazados Bézier y trazos de pincel: quita el temblor y deja pocos nodos, sin encoger la forma. cantidad: 1-100. opciones: keep_corners, corner (grados de una esquina). Devuelve cuántos han cambiado"],
	["Organizar", "trim_section(objeto, punto_global, otros = [], unir = true) -> Array", "Recorte inteligente: quita el tramo entre cruces más cercano al punto; lo demás conserva su curva. Devuelve los trazados nuevos"],
	["Organizar", "trim_stroke(lista, linea_global, unir = true) -> Array", "Quita todos los tramos entre cruces que toca la línea"],
	["Organizar", "trim_ends(lista, unir = true) -> int", "Quita las puntas sueltas que asoman tras los cruces y une las esquinas. Devuelve cuántas"],
	["Organizar", "page_paths(pagina = null) -> Array", "Trazados y figuras de la página que se pueden recortar (también dentro de grupos)"],
	["Organizar", "apply_trim(parejas, accion = \"Recorte inteligente\") -> Array", "Cambia trazados por sus trozos en un solo paso de Deshacer. parejas: [[trazado, [trozos nuevos]], …]. Devuelve los trozos"],
	["Organizar", "join_path(trazado, lista = [], opciones = {}) -> Node2D", "Unión inteligente: engancha un trazado a los que cruza y quita lo que sobra. opciones: reach (hueco máximo), close, smooth"],
	["Organizar", "offset_path(objeto_o_lista, distancia, opciones = {}) -> Array", "Contorno paralelo como trazado nuevo (distancia negativa: hacia dentro). opciones: join (0 pico, 1 redonda, 2 bisel), miter, side (abiertos: 0 los dos lados, 1 izquierda, 2 derecha), cap (0 redondo, 1 recto, 2 cuadrado), reverse, replace"],
	["Organizar", "count_nodes(objeto_o_lista) -> int", "Nodos (puntos) de los trazados, también dentro de grupos"],
	["Organizar", "make_mask(mascara, objetos) -> bool", "Máscara de recorte: `objetos` quedan dentro de `mascara` (una figura o trazado) y recortados por su forma"],
	["Organizar", "release_mask(mascara) -> Array", "Suelta la máscara: los objetos vuelven a su sitio sin recorte; devuelve la lista"],
	["Organizar", "arrange(objeto, donde)", "Orden de capas: front, back, up, down"],
	["Organizar", "align(lista, modo)", "left, center_h, right, top, middle, bottom ([] = selección)"],
	["Organizar", "distribute(lista, eje)", "Reparte 3+ objetos: \"h\" o \"v\""],
	["Organizar", "boolean(op, lista) -> Node", "union, subtract, intersect, exclude, flatten, release"],
	["Efectos", "effect_types() -> Array", "Tipos de efecto: de forma (Offset Path, Mirror…) y de apariencia (Drop Shadow, Blur, 3D…)"],
	["Efectos", "add_effect(objeto, tipo, params = {}) -> Dictionary", "Añade un efecto"],
	["Efectos", "clear_effects(objeto, tipo = \"\")", "Quita efectos"],
	["Efectos", "filter_types() -> Array", "Tipos de filtro (glass, grain, neon…)"],
	["Efectos", "add_filter(objeto, tipo, params = {}) -> Dictionary", "Añade un filtro"],
	["Patrones", "pattern_ids() -> Array", "Patrones de serie («lib:stripes»…) y del documento"],
	["Patrones", "set_pattern(objeto, id, params = {}) -> bool", "Rellena con un patrón (scale, rot, off, opacity)"],
	["Patrones", "clear_pattern(objeto)", "Quita el patrón (vuelve su relleno)"],
	["Patrones", "pattern_from_selection(objetos, separación = 0) -> String", "Patrón vectorial con esos objetos como motivo"],
	["Patrones", "pattern_from_image(ruta) -> String", "Patrón bitmap desde una imagen"],
	["Efectos", "clear_filters(objeto)", "Quita los filtros"],
	["Shaders", "shaders() -> Array", "Shaders guardados en la biblioteca"],
	["Shaders", "shader_templates() -> Array", "Plantillas de shader"],
	["Shaders", "shader_code(nombre) -> String", "Código de un shader o plantilla"],
	["Shaders", "save_shader(nombre, codigo) -> Array", "Guarda en la biblioteca; devuelve errores"],
	["Shaders", "apply_shader(objeto_o_lista, nombre_o_codigo) -> bool", "Aplica un shader"],
	["Shaders", "remove_shader(objeto_o_lista)", "Quita el shader"],
	["Shaders", "get_shader(objeto) -> Dictionary", "Shader aplicado ({} si no hay)"],
	["Documento", "add_artboard(tamaño, nombre) -> Node2D", "Artboard nuevo (y activo)"],
	["Documento", "add_image(ruta_o_image, centro) -> Node2D", "Imagen"],
	["Documento", "export(ruta, artboard = null, opciones = {}) -> bool", ".svg .pdf .eps .png .jpg .webp .vtp .vop .tscn .scn (await). opciones: scale, quality, transparent, text_curves, embed_effects, effects_scale, nodes (solo esos objetos), document (.vtp con todas las páginas)"],
	["Documento", "export_pdf_pages(ruta, artboards = []) -> bool", "Todas las páginas (o las indicadas) en un PDF de varias páginas (await)"],
	["Documento", "svg(artboard = null) -> String", "SVG del artboard como texto"],
	["Documento", "vectorize_presets() -> Array", "Presets de vectorización"],
	["Documento", "vectorize(imagen, preset, ocultar = true, sin_fondo = true) -> Node2D", "Imagen → trazados Bézier (await); sin_fondo quita el trazado blanco del fondo"],
	["Deshacer", "begin(nombre)", "Abre un paso de deshacer"],
	["Deshacer", "end()", "Cierra el paso abierto con begin()"],
	["Deshacer", "transaction(nombre, funcion)", "Ejecuta funcion como un paso"],
	["Deshacer", "rollback()", "Deshace lo hecho desde begin()"],
	["Deshacer", "in_transaction() -> bool", "¿Hay un paso abierto?"],
	["Deshacer", "undo()", "Deshacer"],
	["Deshacer", "redo()", "Rehacer"],
	["Complementos", "register_operator(id, etiqueta, funcion, ayuda = \"\")", "Registra una acción"],
	["Complementos", "unregister_operator(id)", "Quita una acción"],
	["Complementos", "operators(complemento = \"\") -> Array", "Acciones registradas"],
	["Complementos", "run_operator(id) -> bool", "Ejecuta una acción registrada"],
	["Formas", "shape_curve(shape) -> Dictionary", "Curva de una figura (puntos y tiradores) en coordenadas locales"],
	["Patrones", "set_stroke_pattern(node, id, params = {}) -> bool", "Patrón en el trazo (escala, giro, desplazamiento, opacidad)"],
	["Máscaras", "set_mask_by(mask_shape, by = \"stroke\") -> bool", "Cómo recorta la máscara: relleno, trazo o ambos"],
	["3D", "to_3d(node, params = {}) -> Node2D", "Convierte una figura / grupo en 3D (extruir o revolución), no destructivo"],
	["3D", "release_3d(model) -> Node2D", "«Volver a 2D»: saca el dibujo original del modelo"],
	["3D", "edit_3d_source(model, on = true) -> bool", "«Editar forma»: edita el dibujo 2D y el 3D se rehace en vivo"],
	["3D", "add_mannequin(pos = Vector2.INF, pose = \"stand\", height_px = 420.0) -> Node2D", "Maniquí 3D de referencia (poses y articulaciones)"],
	["3D", "set_mannequin_pose(model, pose) -> bool", "Pose del maniquí: stand, walk, run, sit, wave, think, jump, hero, tpose"],
	["3D", "add_primitive(kind, pos = Vector2.INF, side_px = 260.0, color = Color(0.27, 0.55, 0.95), material = \"glossy\") -> Node2D", "Figura 3D: cube, sphere, cylinder, cone, pyramid, torus, capsule, prism"],
	["3D", "export_3d(model, path) -> bool", "Exporta el modelo 3D a .glb o .obj"],
	["3D", "trace_3d(model, opts = {}) -> Node2D", "Dibujo de línea del modelo 3D desde su cámara, en trazados: detail 0..1, silhouette, width, color, fill"],
]

## Nombre del método de una entrada de REFERENCE ("add_rect(…)" → "add_rect").
static func reference_method(entry: Array) -> String:
	return String(entry[1]).get_slice("(", 0)

## Mensajes de los scripts / complementos (`info`, `warn`, `error`).
## (`print()` dentro de un script también llega a la consola.)
signal message(text: String, level: String)
## La selección del canvas cambió.
signal selection_changed(nodes: Array)

var _host: Node = null
var _tx: Array = []          # [{do: Callable, undo: Callable}]
var _tx_depth := 0
var _tx_name := ""
var _tx_dirty := false       # hay escrituras de propiedades pendientes de aviso
var _ops: Dictionary = {}    # id -> {label, callable, owner, tooltip}

func _init(host: Node = null) -> void:
	_host = host
	var ge := _n("GlobalEvents")
	if ge and ge.has_signal("selection_changed"):
		ge.selection_changed.connect(func(s: Array) -> void: selection_changed.emit(s))

func _n(autoload: String) -> Node:
	if not is_instance_valid(_host) or not _host.is_inside_tree():
		return null
	return _host.get_node_or_null("/root/" + autoload)

# ── información ──────────────────────────────────────────────────────────────
## Versión de esta API ("1.0").
func version() -> String:
	return API_VERSION

## Escribe en la consola de la pestaña Script (y en la salida de Godot).
func info(text: Variant) -> void:
	print("[Vectopen] ", text)
	message.emit(str(text), "info")

func warn(text: Variant) -> void:
	push_warning(str(text))
	message.emit(str(text), "warning")

func error(text: Variant) -> void:
	push_error(str(text))
	load("res://script_gdscript/system/bug_report.gd").capture_feature("Scripts / API", String(str(text)).get_slice(":", 0), str(text), {}, false)
	message.emit(str(text), "error")

## Espera `seconds` (usar con await dentro de run(): `await api.wait(0.2)`).
func wait(seconds: float) -> void:
	if is_instance_valid(_host) and _host.is_inside_tree():
		await _host.get_tree().create_timer(seconds).timeout

# ── artboards ────────────────────────────────────────────────────────────────
func _manager() -> Node:
	if not is_instance_valid(_host) or not _host.is_inside_tree():
		return null
	return ArtboardManager.find(_host.get_tree())

## Artboard activo (donde se crean las figuras).
func artboard() -> Node2D:
	var m := _manager()
	if m:
		return m.get_active_artboard()
	var canvas := _host.get_tree().get_first_node_in_group("_vectopen_canvas") if _host and _host.is_inside_tree() else null
	var c = canvas.get_node_or_null("ArtboardsContainer") if canvas else null
	if c:
		for ch in c.get_children():
			if "artboard_size" in ch:
				return ch
	return null

## Todos los artboards del documento.
func artboards() -> Array:
	var m := _manager()
	return Array(m.all_artboards()) if m else ([artboard()] if artboard() else [])

func set_active_artboard(ab: Node2D) -> void:
	var m := _manager()
	if m and is_instance_valid(ab):
		m.set_active_artboard(ab)

## Tamaño del artboard (activo si no se indica).
func artboard_size(ab: Node2D = null) -> Vector2:
	var a := ab if ab else artboard()
	return a.artboard_size if a and "artboard_size" in a else Vector2.ZERO

# ── consulta ─────────────────────────────────────────────────────────────────
## ¿Es `n` un objeto del documento (figura, texto, imagen, grupo)?
static func is_shape(n: Node) -> bool:
	if n == null or not (n is Node2D) or n.name in ["Contorno_Stroke", "Render_Visual"]:
		return false
	if "artboard_size" in n:
		return false
	if n is VectorShape or n is Line2D or n is Polygon2D or n is Sprite2D or n is Path2D:
		return true
	return n.has_meta("shape_type") or n.get_child_count() > 0

## Tipo legible: rectangle, ellipse, polygon, star, path, text, image, group…
func kind_of(n: Node) -> String:
	if not is_instance_valid(n):
		return ""
	if n is VectorRectangle: return "rectangle"
	if n is VectorCircle: return "ellipse"
	if n is VectorStar: return "star"
	if n is VectorPolygon: return "drop" if String(n.get_meta("shape_kind", "")) == "drop" else "polygon"
	if n is Path2D: return "path"
	if n is Line2D: return "line"
	if n is Sprite2D: return "image"
	if n is Polygon2D: return "polygon2d"
	var st := String(n.get_meta("shape_type", ""))
	if st.begins_with("text"): return "text"
	if st != "": return st
	return "group" if n.get_child_count() > 0 else "node"

## Objetos de `parent` (por defecto el artboard activo). `recursive` entra
## en los grupos.
func shapes(parent: Node = null, recursive: bool = false) -> Array:
	var p := parent if parent else artboard()
	var out: Array = []
	if p == null:
		return out
	for ch in p.get_children():
		if is_shape(ch):
			out.append(ch)
			if recursive and kind_of(ch) == "group":
				out.append_array(shapes(ch, true))
	return out

## Primer objeto con ese nombre (busca en todo el artboard activo).
func find(name: String, parent: Node = null) -> Node2D:
	for s in shapes(parent, true):
		if String(s.name) == name:
			return s
	return null

# ── selección ────────────────────────────────────────────────────────────────
func selection() -> Array:
	var sm := _n("SelectionManager")
	if sm and sm.has_method("get_selected"):
		return Array(sm.get_selected()).filter(func(s) -> bool: return is_instance_valid(s))
	return []

func select(nodes: Variant) -> void:
	var sm := _n("SelectionManager")
	if sm:
		sm.set_selection(nodes if nodes is Array else [nodes])

func clear_selection() -> void:
	var sm := _n("SelectionManager")
	if sm:
		sm.clear()

# ── propiedades ──────────────────────────────────────────────────────────────
## Propiedades del Inspector (las que `get_prop`/`set_prop` entienden siempre).
func props() -> Array:
	var ic := _n("InspectorCore")
	return Array(ic.PROPS) if ic else []

## Lee una propiedad. Acepta las del Inspector ("fill_color", "width",
## "corner_radius", "text"…) y cualquier propiedad del nodo ("position"…).
func get_prop(node: Node, prop: String) -> Variant:
	if not is_instance_valid(node):
		return null
	var ic := _n("InspectorCore")
	if ic and prop in ic.PROPS:
		return ic._read(node, prop)
	return node.get(prop) if prop in node else (node.get_meta(prop) if node.has_meta(prop) else null)

## Cambia una propiedad (con deshacer). Devuelve false si no existe.
func set_prop(node: Node, prop: String, value: Variant) -> bool:
	if not is_instance_valid(node):
		error("set_prop: objeto no válido")
		return false
	var ic := _n("InspectorCore")
	var before: Variant = null
	var writer: Callable
	if ic and prop in ic.PROPS and ic._read(node, prop) != null:
		before = ic._read(node, prop)
		writer = func(v: Variant) -> void: ic._write(node, prop, v)
	elif prop == "locked":
		# Bloqueo de capa (como el candado del panel Capas): meta "locked".
		before = bool(node.get_meta("locked", false))
		writer = func(v: Variant) -> void:
			if bool(v): node.set_meta("locked", true)
			elif node.has_meta("locked"): node.remove_meta("locked")
	elif prop in node:
		before = node.get(prop)
		writer = func(v: Variant) -> void:
			node.set(prop, v)
			if node is CanvasItem:
				node.queue_redraw()
	else:
		error("set_prop: «%s» no tiene la propiedad «%s»" % [node.name, prop])
		return false
	writer.call(value)
	# Avisar a la UI (inspector, capas) solo si le afecta: antes, con algo
	# seleccionado, cada set_prop de OTRO objeto reconstruía el inspector
	# (crear 10 000 figuras por script: ~10 ms cada una en vez de 0,6).
	if _affects_ui(node, prop):
		_tx_dirty = true
	_record("Script · %s" % prop,
		func() -> void:
			if is_instance_valid(node): writer.call(value),
		func() -> void:
			if is_instance_valid(node): writer.call(before),
		true)
	return true

## ¿El cambio se ve en la UI? Sí si el objeto está seleccionado (inspector)
## o si es su nombre / visibilidad / bloqueo (panel Capas).
func _affects_ui(node: Node, prop: String) -> bool:
	if prop in ["name", "visible", "locked"]:
		return true
	var sm := _n("SelectionManager")
	if sm == null or not sm.has_method("is_selected"):
		return true
	return sm.is_selected(node)

## Varias propiedades a la vez: {"fill_color": Color.RED, "width": 200}.
func set_props(node: Node, values: Dictionary) -> void:
	begin("Script · propiedades")
	for k in values:
		set_prop(node, String(k), values[k])
	end()

func set_fill(node: Node, color: Color) -> void:
	set_prop(node, "fill_color", color)

func set_stroke(node: Node, color: Color, width: float = -1.0) -> void:
	begin("Script · trazo")
	set_prop(node, "stroke_color", color)
	if width >= 0.0:
		set_prop(node, "stroke_width", width)
	end()

## Centro del objeto en coordenadas del artboard.
func get_position(node: Node) -> Vector2:
	return Vector2(float(get_prop(node, "pos_x")), float(get_prop(node, "pos_y"))) \
		if node is VectorShape else (node as Node2D).position

func set_position(node: Node, pos: Vector2) -> void:
	if node is VectorShape:
		begin("Script · mover")
		set_prop(node, "pos_x", pos.x)
		set_prop(node, "pos_y", pos.y)
		end()
	else:
		set_prop(node, "position", pos)

func move(node: Node, delta: Vector2) -> void:
	set_position(node, get_position(node) + delta)

## Rotación en GRADOS.
func set_rotation(node: Node, degrees: float) -> void:
	set_prop(node, "rotation", degrees)

# ── crear ────────────────────────────────────────────────────────────────────
func _style_new(node: Node2D) -> void:
	var dp := _n("DrawPreferences")
	if "fill_color" in node:
		node.set("fill_color", dp.fill_color if dp else Color(0.88, 0.88, 0.88))
		node.set("stroke_color", dp.stroke_color if dp else Color(0.1, 0.1, 0.1))
		node.set("stroke_width", float(dp.get("stroke_width")) if dp and dp.get("stroke_width") != null else 2.0)

## Añade `node` (ya configurado) al artboard activo o a `parent`, con deshacer.
func add(node: Node2D, parent: Node = null) -> Node2D:
	var p := parent if parent else artboard()
	if p == null or not is_instance_valid(node):
		error("add: no hay artboard activo")
		return null
	if String(node.name) == "" or String(node.name).begins_with("@"):
		node.name = "Objeto"
	node.name = NameUtils.unique_child_name(p, String(node.name))
	p.add_child(node)
	node.owner = p if "artboard_size" in p else p.owner
	# El índice se mira AL DESHACER, no aquí: get_index() justo después de
	# add_child reconstruye la lista de hijos (O(n)) y crear miles de figuras
	# seguidas se volvía cuadrático (20 000 → 25 s).
	var idx := [-1]
	_record("Crear %s" % node.name,
		func() -> void:
			if is_instance_valid(node) and is_instance_valid(p) and node.get_parent() == null:
				p.add_child(node)
				if idx[0] >= 0:
					p.move_child(node, mini(idx[0], p.get_child_count() - 1)),
		func() -> void:
			if is_instance_valid(node) and node.get_parent() == p:
				idx[0] = node.get_index()
				var sm := _n("SelectionManager")
				if sm and sm.is_selected(node):
					sm.deselect(node)
				p.remove_child(node),
		false)
	var ge := _n("GlobalEvents")
	if ge and ge.has_method("emit_safe"):
		ge.emit_safe("object_created")
	return node

## Rectángulo centrado en `center`.
func add_rect(center: Vector2, size: Vector2, radius: float = 0.0, name: String = "Rectángulo") -> Node2D:
	var r := VectorRectangle.new()
	r.name = name
	r.size = size
	r.set_doc_position(DVec2.from_v2(center))
	r.corner_radius = radius
	_style_new(r)
	return add(r)

## Elipse (o círculo) centrada en `center`.
func add_ellipse(center: Vector2, size: Vector2, name: String = "Elipse") -> Node2D:
	var c := VectorCircle.new()
	c.name = name
	c.size = size
	c.set_doc_position(DVec2.from_v2(center))
	_style_new(c)
	return add(c)

## Polígono regular de `sides` lados (3 = triángulo … 64 ≈ círculo).
func add_polygon(center: Vector2, radius: float, sides: int, corner_radius: float = 0.0, name: String = "") -> Node2D:
	var p := VectorPolygon.new()
	p.name = name if name != "" else "Polígono %d" % sides
	p.set_doc_position(DVec2.from_v2(center))
	p.radius = radius
	p.corner_radius = corner_radius
	p.sides = clampi(sides, 3, 128)
	p.is_regular = true
	_style_new(p)
	return add(p)

## Estrella de `points` puntas; `inner_ratio` = radio interior / exterior.
func add_star(center: Vector2, radius: float, points: int = 5, inner_ratio: float = 0.5, name: String = "Estrella") -> Node2D:
	var s := VectorStar.new()
	s.name = name
	s.size = Vector2(radius, radius) * 2.0
	s.points_count = clampi(points, 3, 64)
	s.inner_radius_ratio = clampf(inner_ratio, 0.05, 0.95)
	s.set_doc_position(DVec2.from_v2(center))
	_style_new(s)
	return add(s)

## Polígono libre por sus vértices (coordenadas del artboard).
func add_shape(points: PackedVector2Array, name: String = "Forma") -> Node2D:
	if points.size() < 3:
		error("add_shape: hacen falta 3 puntos o más")
		return null
	var c := Vector2.ZERO
	for v in points:
		c += v
	c /= points.size()
	var local := PackedVector2Array()
	for v in points:
		local.append(v - c)
	var p := VectorPolygon.new()
	p.name = name
	p.is_regular = false
	p.set_doc_position(DVec2.from_v2(c))
	p.set_doc_vertices(DVec2.array_from_v2(local))
	_style_new(p)
	return add(p)

## Trazado por puntos (líneas rectas). `closed` cierra y rellena.
func add_path(points: PackedVector2Array, closed: bool = false, name: String = "Trazado") -> Node2D:
	var curve := Curve2D.new()
	for v in points:
		curve.add_point(v)
	return add_curve(curve, closed, name)

## Trazado Bézier: Curve2D con tiradores (in/out) en coordenadas del artboard.
func add_curve(curve: Curve2D, closed: bool = false, name: String = "Trazado") -> Node2D:
	if curve == null or curve.point_count < 2:
		error("add_curve: hacen falta 2 puntos o más")
		return null
	var path := VectorPath.new()
	path.name = name
	path.curve = curve
	path.closed = closed
	_style_new(path)
	if not closed:
		path.fill_color = Color(0, 0, 0, 0)
	return add(path)

## Línea recta de `a` a `b`.
func add_line(a: Vector2, b: Vector2, width: float = 2.0, color: Color = Color.BLACK) -> Node2D:
	var n := add_path(PackedVector2Array([a, b]), false, "Línea")
	if n:
		n.stroke_width = width
		n.stroke_color = color
	return n

## Texto; `pos` = esquina superior izquierda.
func add_text(pos: Vector2, text: String, font_size: int = 24, color: Color = Color.BLACK, parent: Node = null) -> Node2D:
	var t := Node2D.new()
	t.name = "Texto"
	t.set_meta("shape_type", "text_title")
	t.set_meta("text", text)
	t.set_meta("font_size", font_size)
	t.set_meta("text_color", color)
	var label := WorldTextLabel.new()
	label.name = "DisplayLabel"
	label.base_font_size = font_size
	label.text = text
	label.add_theme_color_override("font_color", color)
	label.add_theme_font_size_override("font_size", font_size)
	t.add_child(label)
	# (el editor en línea se crea al editar: TextCore.ensure_inline_editor)
	if ClassDB.class_exists("VectorRichText"):
		var vrt = ClassDB.instantiate("VectorRichText")
		vrt.name = "VectorRichText"
		vrt.set_is_paragraph(false)
		TextCore.apply_vrt_fonts(vrt, t)
		# set_text() reinicia el formato del nativo: primero el texto, después
		# color y tamaño (antes salía siempre a 24 px y en negro).
		vrt.set_text(text)
		vrt.set_text_color(color)
		vrt.set_font_size(float(font_size))
		t.add_child(vrt)
		label.self_modulate = Color(1, 1, 1, 0)   # VAL-49: transparente, no visible=false (el CullManager vuelve a encender visible → texto doble)
	t.position = pos
	var size := label.get_theme_font(&"font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size) \
		if label.get_theme_font(&"font") else Vector2(text.length() * font_size * 0.6, font_size * 1.2)
	t.set_meta("size", size)
	t.set_meta("width", size.x)
	t.set_meta("height", size.y)
	var out := add(t, parent)
	# El Inspector lee width/height: ajustarlos al texto como hace la
	# herramienta (antes mostraba 350 × 65 fijos).
	var ic: Node = (Engine.get_main_loop() as SceneTree).root.get_node_or_null("InspectorCore") if Engine.get_main_loop() is SceneTree else null
	if out and ic and ic.has_method("_refit_text_shape"):
		ic._refit_text_shape(out)
		# (InspectorCore repite el ajuste cuando el editor nativo ya ha maquetado.)
	return out

## Marco de texto (párrafo): el texto se ajusta al ancho de `rect` y puede
## repartirse en `columns` columnas separadas `gap` px (VAL-09: la API solo
## creaba textos de punto, de una línea).
func add_text_box(rect: Rect2, text: String, font_size: int = 14, color: Color = Color.BLACK,
		columns: int = 1, gap: float = 20.0, name: String = "Párrafo") -> Node2D:
	var t := Node2D.new()
	t.name = name
	t.set_meta("shape_type", "text_paragraph")
	t.set_meta("text", text)
	t.set_meta("font_size", font_size)
	t.set_meta("text_color", color)
	t.set_meta("width", rect.size.x)
	t.set_meta("height", rect.size.y)
	t.set_meta("size", rect.size)
	t.set_meta("columns", clampi(columns, 1, 16))
	t.set_meta("column_gap", maxf(0.0, gap))
	var label := WorldTextLabel.new()
	label.name = "DisplayLabel"
	label.base_font_size = font_size
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = rect.size
	label.size = rect.size
	label.set_world_size(rect.size)
	label.text = text
	label.add_theme_color_override("font_color", color)
	label.add_theme_font_size_override("font_size", font_size)
	t.add_child(label)
	var edit := TextEdit.new()
	edit.name = "MultiLineEdit"
	edit.visible = false
	edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	edit.custom_minimum_size = rect.size
	edit.size = rect.size
	t.add_child(edit)
	if ClassDB.class_exists("VectorRichText"):
		var vrt = ClassDB.instantiate("VectorRichText")
		vrt.name = "VectorRichText"
		vrt.set_is_paragraph(true)
		TextCore.apply_vrt_fonts(vrt, t)
		vrt.set_frame_size(rect.size)
		vrt.set_text(text)
		vrt.set_text_color(color)
		vrt.set_font_size(float(font_size))
		vrt.set_columns(clampi(columns, 1, 16), maxf(0.0, gap))
		t.add_child(vrt)
		label.self_modulate = Color(1, 1, 1, 0)   # VAL-49: transparente, no visible=false (el CullManager vuelve a encender visible → texto doble)
	t.position = rect.position
	var out := add(t)
	# Como add_text: el marco nace ajustado a su contenido (si no, el primer
	# cambio lo reajustaba y deshacer no volvía al alto de creación).
	var ic: Node = (Engine.get_main_loop() as SceneTree).root.get_node_or_null("InspectorCore") if Engine.get_main_loop() is SceneTree else null
	if out and ic and ic.has_method("_refit_text_shape"):
		ic._refit_text_shape(out)
		if ic.has_method("_refit_text_later"):
			ic._refit_text_later(out)   # y otra vez cuando el texto nativo ha maquetado
	return out

## Importa un SVG (texto) como grupo de objetos editables (trazados Bézier,
## texto, imágenes). `pos` = esquina sup.-izq. del SVG en el artboard.
func import_svg(svg_text: String, pos: Vector2 = Vector2.ZERO, name: String = "SVG") -> Node2D:
	var data := SvgImport.parse(svg_text)
	if (data["items"] as Array).is_empty():
		error("import_svg: el SVG no tiene nada que importar")
		return null
	var g := SvgImport.build(data, name)
	g.position = pos
	return add(g)

# ── organizar ────────────────────────────────────────────────────────────────
## Borra objetos (con deshacer).
func delete(nodes: Variant) -> void:
	var list: Array = ObjectBrushA.with_sources(nodes if nodes is Array else [nodes])
	var recs: Array = []
	var sm := _n("SelectionManager")
	for n in list:
		if is_instance_valid(n) and n.get_parent():
			recs.append([n, n.get_parent(), n.get_index()])
	if recs.is_empty():
		return
	for r in recs:
		if sm and sm.is_selected(r[0]):
			sm.deselect(r[0])
		r[1].remove_child(r[0])
	_record("Eliminar",
		func() -> void:
			for r in recs:
				if is_instance_valid(r[0]) and r[0].get_parent() == r[1]:
					r[1].remove_child(r[0]),
		func() -> void:
			for i in range(recs.size() - 1, -1, -1):
				var r: Array = recs[i]
				if is_instance_valid(r[0]) and is_instance_valid(r[1]) and r[0].get_parent() == null:
					r[1].add_child(r[0])
					r[1].move_child(r[0], mini(r[2], r[1].get_child_count() - 1)),
		false)
	var ge := _n("GlobalEvents")
	if ge and ge.has_method("emit_safe"):
		ge.emit_safe("object_deleted")

## Copia un objeto (desplazado `offset`) y devuelve la copia.
func duplicate(node: Node2D, offset: Vector2 = Vector2(20, 20)) -> Node2D:
	if not is_instance_valid(node) or node.get_parent() == null:
		return null
	var c: Node2D = node.duplicate(Node.DUPLICATE_SIGNALS | Node.DUPLICATE_GROUPS | Node.DUPLICATE_SCRIPTS)
	ObjectBrushA.own_copies(node, c)
	var added := add(c, node.get_parent())
	if added:
		_resync_texts(added)
	if added and offset != Vector2.ZERO:
		if added is VectorShape:
			added.set_doc_position(DVec2.from_v2(node.get_doc_position().to_v2() + offset))
		else:
			added.position = node.position + offset
	return added

## VAL-22: el texto nativo (VectorRichText) guarda parte de su estado fuera de
## las propiedades que copia `duplicate()`: tras copiar, cada texto se vuelve
## a montar desde sus metas, como al abrir un archivo.
static func _resync_texts(root_node: Node) -> void:
	TextCore.resync_texts(root_node)

## Agrupa objetos del mismo padre en un grupo nuevo.
func group(nodes: Array, name: String = "Grupo") -> Node2D:
	var valid: Array = nodes.filter(func(n) -> bool: return is_instance_valid(n) and n.get_parent() != null)
	if valid.is_empty():
		return null
	var parent: Node = valid[0].get_parent()
	valid.sort_custom(func(a, b) -> bool: return a.get_index() < b.get_index())
	var g := Node2D.new()
	g.name = NameUtils.unique_child_name(parent, name)
	g.set_meta("shape_type", "group")
	var first_idx: int = valid[0].get_index()
	var moves: Array = []   # [node, index]
	for n in valid:
		moves.append([n, n.get_index()])
	var do_fn := func() -> void:
		if g.get_parent() == null:
			parent.add_child(g)
			parent.move_child(g, mini(first_idx, parent.get_child_count() - 1))
			g.owner = parent if "artboard_size" in parent else parent.owner
		for m in moves:
			if is_instance_valid(m[0]) and m[0].get_parent() == parent:
				parent.remove_child(m[0])
				g.add_child(m[0])
				m[0].owner = g.owner
	var undo_fn := func() -> void:
		for i in range(moves.size()):
			var m: Array = moves[i]
			if is_instance_valid(m[0]) and m[0].get_parent() == g:
				g.remove_child(m[0])
				parent.add_child(m[0])
				parent.move_child(m[0], mini(m[1], parent.get_child_count() - 1))
				m[0].owner = g.owner
		if g.get_parent() == parent:
			parent.remove_child(g)
	do_fn.call()
	_record("Agrupar", do_fn, undo_fn, false)
	return g

## «Convertir a curvas» (Ctrl+Mayús+O): el texto pasa a un GRUPO con una
## forma por letra (con su color, contorno y posición exactos, tal como se ve
## en pantalla). Con deshacer. Devuelve el grupo o null si no es un texto.
func text_to_curves(node: Node2D) -> Node2D:
	if not is_instance_valid(node) or node.get_parent() == null:
		return null
	if not String(node.get_meta("shape_type", "")).begins_with("text_"):
		return null
	# El editor que YA tiene el texto conserva su formato (colores por tramo);
	# crear uno nuevo lo reiniciaría.
	var vrt = node.get_node_or_null("VectorRichText")
	if vrt == null:
		vrt = TextCore.ensure_vrt(node)
	if vrt == null or not vrt.has_method("get_glyph_outlines"):
		error("text_to_curves: falta el motor de texto nativo")
		return null
	var outlines: Array = vrt.get_glyph_outlines()
	if outlines.is_empty():
		return null
	# Texto que es MÁSCARA: sus letras pasan a ser un grupo, que no recorta;
	# el contenido desaparecía en silencio con el texto. Se avisa y no se toca.
	if int(node.clip_children) != 0 and node.get_children().any(func(c) -> bool: return c is Node2D and not c.has_meta(&"_vectopen_internal") and not (String(c.name) in ["TextFxBack", "TextFxFront"])):
		_notice("warning", "El texto es una máscara: quítala antes de convertirlo en curvas")
		error("text_to_curves: el texto es una máscara de recorte")
		return null
	var P = load("res://script_gdscript/shapes/patterns.gd")
	var pat: Dictionary = P.fill_of(node) if P.has_fill(node) else {}
	var parent := node.get_parent()
	var idx := node.get_index()
	var g := Node2D.new()
	g.name = NameUtils.unique_child_name(parent, String(node.name) + " (curvas)")
	g.set_meta("shape_type", "group")
	g.set_meta("from_text", true)   # doble clic → nodos de la letra directamente
	g.transform = node.transform
	g.modulate = node.modulate
	# Coordenadas locales del editor nativo → coordenadas del texto.
	var to_node: Transform2D = (vrt as CanvasItem).get_transform() if vrt is CanvasItem else Transform2D.IDENTITY
	var text := String(node.get_meta("text", ""))
	var taken := {}
	for o in outlines:
		var subs: Array = o["subs"]
		if subs.is_empty():
			continue
		var p := Path2D.new()
		p.set_script(load("res://script_gdscript/shapes/VectorPath.gd"))
		var ch := String(o.get("char", ""))
		p.name = NameUtils.unique_name_in(taken, ch if ch.strip_edges() != "" else "Letra")
		var curves: Array[Curve2D] = []
		for sd in subs:
			var c := Curve2D.new()
			var an: PackedVector2Array = sd["anchors"]
			for i in an.size():
				c.add_point(to_node * an[i], to_node.basis_xform(sd["ins"][i]), to_node.basis_xform(sd["outs"][i]))
			curves.append(c)
		p.curve = curves[0]
		p.closed = true
		if curves.size() > 1:
			p.subpaths = curves.slice(1)
		p.fill_color = o["fill"]
		var sw := float(o.get("stroke_width", 0.0))
		p.stroke_width = sw if sw > 0.001 else 0.0
		p.stroke_color = o["stroke_color"] if sw > 0.001 else Color(0, 0, 0, 0)
		g.add_child(p)
		# el PATRÓN del texto pasa a cada letra, en el mismo sitio (las letras
		# están en las coordenadas del texto); antes salían en su color
		if not pat.is_empty():
			P.apply(p, String(pat["id"]), pat)
	if g.get_child_count() == 0:
		g.free()
		return null
	g.set_meta("source_text", text)
	var do_fn := func() -> void:
		if node.get_parent() == parent:
			parent.remove_child(node)
		if g.get_parent() == null:
			parent.add_child(g)
			parent.move_child(g, mini(idx, parent.get_child_count() - 1))
			g.owner = parent if "artboard_size" in parent else parent.owner
	var undo_fn := func() -> void:
		if g.get_parent() == parent:
			parent.remove_child(g)
		if node.get_parent() == null:
			parent.add_child(node)
			parent.move_child(node, mini(idx, parent.get_child_count() - 1))
	do_fn.call()
	_record("Convertir a curvas", do_fn, undo_fn, false)
	var sm := _n("SelectionManager")
	if sm and sm.has_method("select"):
		sm.select(g)
	return g

## «Convertir trazo en contorno» (VGSE fase 1): el trazo de pincel pasa a
## una figura RELLENA editable (Bézier) con la forma exacta que se ve —
## anchura por presión, remates, uniones, cruces—. Con deshacer.
## Figura (polígono, rectángulo, elipse, estrella, gota…) → TRAZADO BÉZIER
## editable con la misma forma, relleno, borde y posición (un paso de
## deshacer). Lados rectos: un nodo por esquina, exactos; curvas (elipse,
## esquinas redondeadas): cúbicas ajustadas que respetan las esquinas.
## Curva Bézier de una figura (la misma que da «Convertir en trazado Bézier»),
## sin crear nada: {curve, closed} o {}. La usa también «Unir» entre nodos
## de dos elementos (la figura se convierte en el mismo paso).
static func shape_curve(shape: Node2D) -> Dictionary:
	if not (shape is VectorShape) or not shape.has_method("get_effect_points"):
		return {}
	var pts: PackedVector2Array = shape.get_effect_points()
	if pts.size() < 3:
		return {}
	var CF := load("res://script_gdscript/shapes/curve_fit.gd")
	var c := Curve2D.new()
	var closed := true
	# Círculos, arcos, sectores y rectángulos redondeados: curva EXACTA con el
	# mínimo de nodos (antes se ajustaba el polígono: 9–12 nodos).
	var exact: Dictionary = load("res://script_gdscript/shapes/exact_curves.gd").for_shape(shape)
	if not exact.is_empty():
		c = exact["curve"]
		closed = bool(exact["closed"])
	elif pts.size() <= 12:
		for q in pts:
			c.add_point(q)
	else:
		var bb := Rect2(pts[0], Vector2.ZERO)
		for q in pts:
			bb = bb.expand(q)
		var err := clampf(maxf(bb.size.x, bb.size.y) * 0.002, 0.05, 0.5)
		c = CF.fit_closed(pts, err)
		if c == null or c.point_count < 3:
			c = Curve2D.new()
			for q in pts:
				c.add_point(q)
	return {"curve": c, "closed": closed}

func shape_to_path(shape: Node2D) -> Node2D:
	if not (shape is VectorShape) or not shape.has_method("get_effect_points") or shape.get_parent() == null:
		return null
	var sc := shape_curve(shape)
	if sc.is_empty():
		return null
	var c: Curve2D = sc["curve"]
	var closed: bool = sc["closed"]
	var parent := shape.get_parent()
	var idx := shape.get_index()
	var p := Path2D.new()
	p.set_script(load("res://script_gdscript/shapes/VectorPath.gd"))
	p.name = NameUtils.unique_child_name(parent, String(shape.name) + " (Bézier)")
	p.transform = shape.transform
	p.modulate = shape.modulate
	p.curve = c
	p.closed = closed
	for k in ["fill_color", "stroke_color", "stroke_width", "stroke_align", "stroke_style", "fill_gradient",
			"fill_gradient_type", "fill_gradient_angle", "fill_gradient_p0", "fill_gradient_p1", "effects", "blend_mode"]:
		if k in shape and k in p:
			p.set(k, shape.get(k))
	if not closed and "fill_color" in p:
		p.fill_color = Color(p.fill_color, 0.0)   # el arco abierto solo tiene trazo
	for m in ["casts_shadow", "locked"]:
		if shape.has_meta(m):
			p.set_meta(m, shape.get_meta(m))
	var do_fn := func() -> void:
		if shape.get_parent() == parent:
			parent.remove_child(shape)
		if p.get_parent() == null:
			parent.add_child(p)
			parent.move_child(p, mini(idx, parent.get_child_count() - 1))
	var undo_fn := func() -> void:
		if p.get_parent() == parent:
			parent.remove_child(p)
		if shape.get_parent() == null:
			parent.add_child(shape)
			parent.move_child(shape, mini(idx, parent.get_child_count() - 1))
	do_fn.call()
	_record("Convertir en trazado Bézier", do_fn, undo_fn, false)
	var sm := _n("SelectionManager")
	if sm and sm.has_method("select"):
		sm.select(p)
	return p

func stroke_to_outline(line: Node2D) -> Node2D:
	if not (line is Line2D) or line.get_parent() == null or (line as Line2D).points.size() < 1:
		return null
	var l := line as Line2D
	var R := load("res://script_gdscript/shapes/brush_stroke_render.gd")
	var SG := load("res://script_gdscript/shapes/stroke_geom.gd")
	var CF := load("res://script_gdscript/shapes/curve_fit.gd")
	var ax: Array = R.centerline(l)
	if String(l.get_meta("brush_style", "")) == "object":
		return _object_stroke_to_shapes(l, ax)
	var caps := {Line2D.LINE_CAP_ROUND: 1, Line2D.LINE_CAP_BOX: 2}
	var rings: Array = SG.outline(ax[0], ax[1], caps.get(l.begin_cap_mode, 0), caps.get(l.end_cap_mode, 0))
	if rings.is_empty():
		return null
	# Primero el anillo exterior más grande (curva principal), el resto subtrazados.
	rings.sort_custom(func(a, b): return absf(SG._area(a)) > absf(SG._area(b)))
	var err := clampf(l.width * 0.02, 0.05, 0.4)
	var curves: Array[Curve2D] = []
	for ring in rings:
		var closed_pts: PackedVector2Array = ring.duplicate()
		closed_pts.append(ring[0])
		var c: Curve2D = CF.fit(closed_pts, err)
		if c == null or c.point_count < 2:
			c = Curve2D.new()
			for q in ring:
				c.add_point(q)
		elif c.point_count > 2 and c.get_point_position(0).distance_to(c.get_point_position(c.point_count - 1)) < 0.01:
			# el cierre lo pone «closed»: sin nodo repetido
			c.set_point_in(0, c.get_point_in(c.point_count - 1))
			c.remove_point(c.point_count - 1)
		curves.append(c)
	var parent := l.get_parent()
	var idx := l.get_index()
	var p := Path2D.new()
	p.set_script(load("res://script_gdscript/shapes/VectorPath.gd"))
	p.name = NameUtils.unique_child_name(parent, String(l.name) + " (contorno)")
	p.transform = l.transform
	p.modulate = l.modulate
	p.curve = curves[0]
	p.closed = true
	if curves.size() > 1:
		p.subpaths = curves.slice(1)
	p.fill_color = l.default_color
	p.stroke_width = 0.0
	p.stroke_color = Color(0, 0, 0, 0)
	var do_fn := func() -> void:
		if l.get_parent() == parent:
			parent.remove_child(l)
		if p.get_parent() == null:
			parent.add_child(p)
			parent.move_child(p, mini(idx, parent.get_child_count() - 1))
			p.owner = parent if "artboard_size" in parent else parent.owner
	var undo_fn := func() -> void:
		if p.get_parent() == parent:
			parent.remove_child(p)
		if l.get_parent() == null:
			parent.add_child(l)
			parent.move_child(l, mini(idx, parent.get_child_count() - 1))
	do_fn.call()
	_record("Convertir trazo en contorno", do_fn, undo_fn, false)
	var sm := _n("SelectionManager")
	if sm and sm.has_method("select"):
		sm.select(p)
	return p

## Trazo de pincel de OBJETO / PATRÓN → grupo de figuras sueltas, una por
## estampa y pieza, con su color (en patrón, ya dobladas con la curva).
func _object_stroke_to_shapes(l: Line2D, ax: Array) -> Node2D:
	var OB := load("res://script_gdscript/shapes/object_brush.gd")
	var bo: Dictionary = l.get_meta("brush_obj", {})
	var src: Array = OB.from_data(bo.get("src", []))
	if src.is_empty():
		src = OB.preset("star")
	var rings: Array = OB.outlines(ax[0], ax[1], src, bo.get("params", {}))
	if rings.is_empty():
		return null
	var linked: bool = OB.is_linked(l)
	if linked and not OB.inner_layers(l).is_empty():
		# como en un texto normal: el contenido de la máscara desaparecía
		_notice("warning", "El texto es una máscara: quítala antes de convertirlo en curvas")
		error("text_to_curves: el texto es una máscara de recorte")
		return null
	var parent := l.get_parent()
	# su texto original (oculto) se va con él: ya no se usa
	var srcs: Array = OB.with_sources([l]).filter(func(n) -> bool: return n != l)
	var src_at: Array = srcs.map(func(n) -> Array: return [n.get_parent(), n.get_index()])
	var idx := l.get_index()
	var g := Node2D.new()
	g.name = NameUtils.unique_child_name(parent, String(l.name).replace(" (en trazado)", "") + " (curvas)" if linked else String(l.name) + " (figuras)")
	g.set_meta("shape_type", "group")
	g.transform = l.transform
	g.modulate = l.modulate
	var taken := {}
	for r in rings:
		var ring: PackedVector2Array = r["pts"]
		if ring.size() < 3:
			continue
		var p := Path2D.new()
		p.set_script(load("res://script_gdscript/shapes/VectorPath.gd"))
		p.name = NameUtils.unique_name_in(taken, "Figura")
		var c := Curve2D.new()
		for q in ring:
			c.add_point(q)
		p.curve = c
		p.closed = true
		var col: Color = r["col"]
		col.a *= l.default_color.a
		p.fill_color = col
		p.stroke_width = 0.0
		p.stroke_color = Color(0, 0, 0, 0)
		g.add_child(p)
	if g.get_child_count() == 0:
		g.free()
		return null
	var do_fn := func() -> void:
		if l.get_parent() == parent:
			parent.remove_child(l)
		if g.get_parent() == null:
			parent.add_child(g)
			parent.move_child(g, mini(idx, parent.get_child_count() - 1))
			g.owner = parent if "artboard_size" in parent else parent.owner
		for n in srcs:
			if n.get_parent():
				n.get_parent().remove_child(n)
	var undo_fn := func() -> void:
		for i in srcs.size():
			if srcs[i].get_parent() == null:
				src_at[i][0].add_child(srcs[i])
				src_at[i][0].move_child(srcs[i], mini(src_at[i][1], src_at[i][0].get_child_count() - 1))
		if g.get_parent() == parent:
			parent.remove_child(g)
		if l.get_parent() == null:
			parent.add_child(l)
			parent.move_child(l, mini(idx, parent.get_child_count() - 1))
	do_fn.call()
	_record("Convertir trazo en figuras", do_fn, undo_fn, false)
	var sm := _n("SelectionManager")
	if sm and sm.has_method("select"):
		sm.select(g)
	return g

## «Texto en trazado» (VGSE fase 3): el texto se coloca UNA vez siguiendo
## el trazado (Bézier, polígono, elipse…), a su tamaño, doblado con la
## curva. Queda ENLAZADO: al editar el texto o cambiar el trazado se rehace
## solo. El texto original se oculta (sigue en Capas para editarlo).
## params: align (0 inicio · 0,5 centro · 1 final), offset, flip.
func text_on_path(text: Node2D, path: Node2D, params: Dictionary = {}) -> Line2D:
	if not is_instance_valid(text) or not is_instance_valid(path) or text.get_parent() == null:
		return null
	var OB := load("res://script_gdscript/shapes/object_brush.gd")
	var parent := text.get_parent() as Node2D
	var pts: PackedVector2Array = OB.path_points(path, parent, null, bool(params.get("repeat", false)))
	var so: Dictionary = OB.source_of(text, parent)
	if pts.size() < 2 or so.is_empty():
		error("text_on_path: hace falta un texto con letras y un trazado")
		return null
	var l := Line2D.new()
	l.name = NameUtils.unique_child_name(parent, String(text.name) + " (en trazado)")
	l.points = pts
	l.width = float(so["height"])
	l.default_color = Color.WHITE
	l.set_meta("brush_style", "object")
	var prm := {"mode": "pattern", "repeat": false, "align": 0.0, "offset": 0.0, "flip": false, "rotate": true, "baseline": true}
	prm.merge(params, true)
	l.set_meta("brush_obj", {"src": OB.to_data(so["src"]), "params": prm})
	l.set_meta("brush_ref", {"source": String(parent.get_path_to(text)), "path": String(parent.get_path_to(path)), "arc": 1})
	# ENCIMA del texto y de su guía (como Inkscape / Affinity / Illustrator):
	# antes quedaba debajo de la guía y un clic cogía la guía, no el texto.
	var idx := text.get_index() + 1
	if path.get_parent() == parent:
		idx = maxi(idx, path.get_index() + 1)
	var was_visible := text.visible
	var BL = load("res://script_gdscript/shapes/blend.gd")
	var look: Dictionary = ObjectBrushA.look_of(text)
	var end = text.get_meta(BL.END_META) if text.has_meta(BL.END_META) else null
	var do_fn := func() -> void:
		if l.get_parent() == null:
			parent.add_child(l)
			parent.move_child(l, mini(idx, parent.get_child_count() - 1))
			l.owner = parent if "artboard_size" in parent else parent.owner
			load("res://script_gdscript/shapes/brush_stroke_render.gd").attach(l)
		text.visible = false
		ObjectBrushA.move_layers(text, l, true)   # lo que tenía dentro (máscara) sigue con él
		ObjectBrushA.set_look(l, look)   # y sus patrones, efectos, shader…
		if end != null:
			text.remove_meta(BL.END_META)
			l.set_meta(BL.END_META, end)
			BL.rebuild(parent)
	var undo_fn := func() -> void:
		ObjectBrushA.move_layers(l, text, true)
		if end != null:
			l.remove_meta(BL.END_META)
			text.set_meta(BL.END_META, end)
		if l.get_parent():
			l.get_parent().remove_child(l)
		text.visible = was_visible
		if end != null:
			BL.rebuild(parent)
	do_fn.call()
	_record("Texto en trazado", do_fn, undo_fn, false)
	var sm := _n("SelectionManager")
	if sm and sm.has_method("select"):
		sm.select(l)
	return l

## Deshace un texto en trazado: vuelve a mostrar el texto y quita el trazo.
func release_text_on_path(line: Node2D) -> Node2D:
	if not (line is Line2D) or not line.has_meta("brush_ref") or line.get_parent() == null:
		return null
	var BL = load("res://script_gdscript/shapes/blend.gd")
	var parent := line.get_parent()
	var ref: Dictionary = line.get_meta("brush_ref")
	var text := parent.get_node_or_null(NodePath(String(ref.get("source", "")))) as Node2D
	if text == null:
		return null
	var idx := line.get_index()
	# NO destructivo: patrón, efectos, shader, material, máscara y fusión del
	# texto en curva pasan al texto suelto, que sigue en el mismo sitio de Capas.
	var look: Dictionary = ObjectBrushA.look_of(line)
	var look_before: Dictionary = ObjectBrushA.look_of(text)
	var home := text.get_parent()
	var home_idx := text.get_index()
	var home_xf := text.transform
	var end = line.get_meta(BL.END_META) if line.has_meta(BL.END_META) else null
	var do_fn := func() -> void:
		text.visible = true
		if home != parent:
			text.reparent(parent, true)
			parent.move_child(text, mini(idx, parent.get_child_count() - 1))
			text.global_position += ObjectBrushA.letters_rect(line).get_center() - ObjectBrushA.letters_rect(text).get_center()
		if home == line:   # copia con su texto dentro
			text.name = NameUtils.unique_child_name(parent, String(line.name).replace(" (en trazado)", ""))
		ObjectBrushA.move_layers(line, text, true)
		ObjectBrushA.set_look(text, look)
		if line.get_parent() == parent:
			parent.remove_child(line)
		if end != null:
			text.set_meta(BL.END_META, end)
		if BL.is_blend(parent):
			BL.rebuild(parent)
	var undo_fn := func() -> void:
		if line.get_parent() == null:
			parent.add_child(line)
			parent.move_child(line, mini(idx, parent.get_child_count() - 1))
		ObjectBrushA.set_look(text, look_before)
		ObjectBrushA.move_layers(text, line, true)
		if end != null:
			text.remove_meta(BL.END_META)
		if home != parent:
			if home == line:
				text.name = ObjectBrushA.OWN
			text.reparent(home, true)
			home.move_child(text, mini(home_idx, home.get_child_count() - 1))
			text.transform = home_xf
		text.visible = false
		if BL.is_blend(parent):
			BL.rebuild(parent)
	do_fn.call()
	_record("Separar texto del trazado", do_fn, undo_fn, false)
	var sm := _n("SelectionManager")
	if sm and sm.has_method("select"):
		sm.select(text)
	return text

# ── orden (capas) ────────────────────────────────────────────────────────────
## Cambia el orden de apilado: "front" (arriba del todo), "back", "up", "down".
func arrange(node: Node, where: String) -> void:
	if not is_instance_valid(node) or node.get_parent() == null:
		return
	var p := node.get_parent()
	var before := node.get_index()
	var last := p.get_child_count() - 1
	var after := before
	match where:
		"front": after = last
		"back": after = 0
		"up": after = mini(before + 1, last)
		"down": after = maxi(before - 1, 0)
		_:
			error("arrange: usa front, back, up o down")
			return
	if after == before:
		return
	p.move_child(node, after)
	_record("Orden",
		func() -> void:
			if is_instance_valid(node) and node.get_parent() == p: p.move_child(node, after),
		func() -> void:
			if is_instance_valid(node) and node.get_parent() == p: p.move_child(node, before),
		false)
	_tx_dirty = true
	if _tx_depth == 0:
		_flush()

# ── alinear, distribuir, booleanas ───────────────────────────────────────────
## Alinea objetos (o la selección si `nodes` está vacío). `mode`: left,
## center_h, right, top, middle, bottom (o una lista de ellos). Con un solo
## objeto se alinea al artboard.
func align(nodes: Array, mode: Variant) -> void:
	_with_selection(nodes, func() -> void:
		var ic := _n("InspectorCore")
		if ic: ic.align(mode))

## Reparte 3 objetos o más con el mismo espacio. `axis`: "h" o "v".
func distribute(nodes: Array, axis: String) -> void:
	_with_selection(nodes, func() -> void:
		var ic := _n("InspectorCore")
		if ic: ic.distribute(axis))

## Operación booleana: "union", "subtract", "intersect", "exclude",
## "flatten" (convertir en trazado) o "release" (deshacer la booleana).
## Devuelve el objeto resultante.
func boolean(op: String, nodes: Array) -> Node:
	var bc := _n("BooleanCore")
	if bc == null:
		return null
	var res: Array = [null]
	_absorb("Booleana " + op, func() -> void:
		res[0] = bc.apply_operation(op, nodes))
	if res[0] == null and not (op in ["release"]):
		error("boolean: no se pudo aplicar «%s» (¿2 objetos o más?)" % op)
	return res[0]

## Selecciona `nodes` (si hay), ejecuta `fn` y restaura la selección.
func _with_selection(nodes: Array, fn: Callable) -> void:
	var prev := selection()
	if not nodes.is_empty():
		select(nodes)
	var ic := _n("InspectorCore")
	if ic:
		ic._sync_selection()
	_absorb("Alinear", fn)
	if not nodes.is_empty():
		select(prev)

## Ejecuta `fn` (que usa un sistema de la app con su propio deshacer) y
## convierte los pasos que registró en parte de ESTE paso/transacción.
func _absorb(action_name: String, fn: Callable) -> void:
	var hm := _n("HistoryManager")
	var ur = hm._undo_redo if hm and "_undo_redo" in hm else null
	if ur == null:
		fn.call()
		return
	var n0: int = ur.undo_stack.size()
	fn.call()
	if ur.undo_stack.size() <= n0:
		return
	var actions: Array = ur.undo_stack.slice(n0)
	ur.undo_stack.resize(n0)
	_record(action_name,
		func() -> void:
			for a in actions:
				for c in a.do_callables:
					c.call(),
		func() -> void:
			for i in range(actions.size() - 1, -1, -1):
				var cs: Array = actions[i].undo_callables
				for j in range(cs.size() - 1, -1, -1):
					cs[j].call(),
		false)
	ur.version_changed.emit(ur.can_undo(), ur.can_redo())

# ── efectos, filtros y shaders ───────────────────────────────────────────────
## Tipos de efecto: Drop Shadow, Inner Shadow, Outline, Blur, Color Overlay,
## Gradient Overlay, Inner Glow, 3D, Bevel Emboss, Extrusion.
func effect_types() -> Array:
	return Array(_PathFxA.ORDER) + Array(EffectsPanel.EFFECT_ORDER)

## Añade un efecto con sus valores por defecto + `params`. Devuelve el efecto.
func add_effect(node: Node, type: String, params: Dictionary = {}) -> Dictionary:
	if not (type in EffectsPanel.EFFECT_ORDER) and not _PathFxA.is_shape_fx(type):
		error("add_effect: tipo desconocido «%s». Usa effect_types()" % type)
		return {}
	var fx := EffectsPanel.default_effect(type)
	fx.merge(params, true)
	var list: Array = get_prop(node, "effects") if get_prop(node, "effects") is Array else []
	list.append(fx)
	set_prop(node, "effects", list)
	return fx

## PATRONES (patterns.gd): ids de serie («lib:stripes»…) y del documento.
func pattern_ids() -> Array:
	var P = load("res://script_gdscript/shapes/patterns.gd")
	return P.library_ids() + P.order()

## Rellena `node` (o un grupo: sus figuras) con el patrón `id`. `params`:
## scale (1 = 100 %), rot (grados), off [x, y], opacity. Un paso de deshacer.
## Patrón en el TRAZO (como set_pattern, que es para el relleno).
func set_stroke_pattern(node: Node, id: String, params: Dictionary = {}) -> bool:
	var P = load("res://script_gdscript/shapes/patterns.gd")
	if P.get_def(id).is_empty():
		error("set_stroke_pattern: patrón desconocido «%s». Usa pattern_ids()" % id)
		return false
	var PP = load("res://script_gdscript/ui/panels/patterns/pattern_panel.gd")
	var ts: Array = PP.targets([node])
	if ts.is_empty():
		return false
	PP.apply_with_undo(ts, id, params, "stroke")
	return true

func set_pattern(node: Node, id: String, params: Dictionary = {}) -> bool:
	var P = load("res://script_gdscript/shapes/patterns.gd")
	if P.get_def(id).is_empty():
		error("set_pattern: patrón desconocido «%s». Usa pattern_ids()" % id)
		return false
	var PP = load("res://script_gdscript/ui/panels/patterns/pattern_panel.gd")
	var ts: Array = PP.targets([node])
	if ts.is_empty():
		return false
	PP.apply_with_undo(ts, id, params)
	return true

func clear_pattern(node: Node) -> void:
	var P = load("res://script_gdscript/shapes/patterns.gd")
	for n in load("res://script_gdscript/ui/panels/patterns/pattern_panel.gd").targets([node]):
		P.clear(n)

## Patrón vectorial del documento con `nodes` como motivo. Devuelve su id.
func pattern_from_selection(nodes: Array, gap: float = 0.0) -> String:
	return load("res://script_gdscript/ui/panels/patterns/pattern_panel.gd").create_from_nodes(nodes, gap)

## Patrón bitmap del documento desde una imagen. Devuelve su id.
func pattern_from_image(path: String) -> String:
	return load("res://script_gdscript/ui/panels/patterns/pattern_panel.gd").create_from_image(path)

## Quita todos los efectos (o solo los de `type`).
func clear_effects(node: Node, type: String = "") -> void:
	var list: Array = get_prop(node, "effects") if get_prop(node, "effects") is Array else []
	set_prop(node, "effects", [] if type == "" else list.filter(func(f) -> bool: return String(f.get("type", "")) != type))

## Tipos de filtro: glass, grain, duotone, neon, halftone, pixelate, chromatic…
func filter_types() -> Array:
	return FilterFx.ORDER + FilterFx.FilterStack.order()

## Añade un filtro con sus valores por defecto + `params`.
func add_filter(node: Node, type: String, params: Dictionary = {}) -> Dictionary:
	var f := FilterFx.make(type)
	if not FilterFx.is_known(String(f["type"])):
		error("add_filter: tipo desconocido «%s». Usa filter_types()" % type)
		return {}
	f.merge(params, true)
	var list: Array = (get_prop(node, "filters") as Array).duplicate(true) if get_prop(node, "filters") is Array else []
	list.append(f)
	set_prop(node, "filters", list)
	return f

func clear_filters(node: Node) -> void:
	set_prop(node, "filters", [])

## Nombres de los shaders guardados en la biblioteca (pestaña Shader).
func shaders() -> Array:
	return ShaderLib.list().map(func(it) -> String: return String(it["name"]))

## Nombres de las plantillas de shader.
func shader_templates() -> Array:
	return ShaderLib.TEMPLATES.keys()

## Código de un shader guardado o de una plantilla ("" si no existe).
func shader_code(name: String) -> String:
	for it in ShaderLib.list():
		if String(it["name"]) == name:
			return ShaderLib.load_code(String(it["path"]))
	if ShaderLib.TEMPLATES.has(name):
		return ShaderLib.template_code(name)
	return ""

## Guarda un shader en la biblioteca. Devuelve los errores ([] = compila).
func save_shader(name: String, code: String) -> Array:
	var errs := ShaderLib.validate(code)
	if errs.is_empty():
		ShaderLib.save(name, code)
	else:
		error("save_shader: «%s» no compila (línea %d: %s)" % [name, int(errs[0]["line"]), errs[0]["msg"]])
	return errs

## Aplica un shader a uno o varios objetos: nombre de la biblioteca, nombre
## de plantilla o código directamente. Devuelve false si no compila.
func apply_shader(nodes: Variant, shader: String) -> bool:
	var nm := shader
	var code := shader_code(shader)
	if code == "":
		if "shader_type" in shader:
			code = shader
			nm = "Shader"
		else:
			error("apply_shader: no hay ningún shader llamado «%s»" % shader)
			return false
	var errs := ShaderLib.validate(code)
	if not errs.is_empty():
		error("apply_shader: «%s» no compila (línea %d: %s)" % [nm, int(errs[0]["line"]), errs[0]["msg"]])
		return false
	var value := {"name": nm, "code": code, "margin": ShaderLib.margin_of(code), "params": {}, "enabled": true}
	begin("Shader · " + nm)
	for n in (nodes if nodes is Array else [nodes]):
		set_prop(n, "custom_shader", value.duplicate(true))
	end()
	return true

func remove_shader(nodes: Variant) -> void:
	begin("Quitar shader")
	for n in (nodes if nodes is Array else [nodes]):
		set_prop(n, "custom_shader", {})
	end()

## Shader aplicado a un objeto ({} si no tiene).
func get_shader(node: Node) -> Dictionary:
	var v = get_prop(node, "custom_shader")
	return v if v is Dictionary else {}

# ── artboards, imágenes, exportar, vectorizar ────────────────────────────────
## Crea un artboard nuevo (a la derecha del último) y lo activa.
func add_artboard(size: Vector2 = Vector2(794, 1123), name: String = "Artboard") -> Node2D:
	var first := artboard()
	var cont := first.get_parent() if first else null
	if cont == null:
		# Sin ninguna página (se borró la última): el contenedor del lienzo.
		var cv := (Engine.get_main_loop() as SceneTree).get_first_node_in_group("_vectopen_canvas")
		cont = cv.get_node_or_null("ArtboardsContainer") if cv else null
	if cont == null:
		error("add_artboard: no hay contenedor de artboards")
		return null
	var pos := Vector2.ZERO
	for a in artboards():
		pos.x = maxf(pos.x, a.global_position.x + a.artboard_size.x + 80.0)
		pos.y = a.global_position.y if pos.y == 0.0 else pos.y
	var ab := Node2D.new()
	ab.set_script(load("res://scripts/canvas/artboard.gd"))
	ab.name = NameUtils.unique_child_name(cont, name)
	ab.artboard_size = size
	cont.add_child(ab)
	ab.global_position = pos
	set_active_artboard(ab)
	_record("Nuevo artboard",
		func() -> void:
			if is_instance_valid(ab) and ab.get_parent() == null:
				cont.add_child(ab)
				ab.global_position = pos,
		func() -> void:
			if is_instance_valid(ab) and ab.get_parent() == cont:
				cont.remove_child(ab)
				if is_instance_valid(first): set_active_artboard(first),
		false)
	return ab

## Imagen (ruta de archivo o Image) centrada en `center`.
func add_image(source: Variant, center: Vector2, name: String = "Imagen") -> Node2D:
	var img: Image = source if source is Image else null
	if img == null:
		img = Image.new()
		if img.load(String(source)) != OK:
			# Lo que Godot no lee (p. ej. JPEG en CMYK) → lector nativo.
			img = load("res://script_gdscript/system/native_io.gd").load_image(String(source))
			if img == null:
				error("add_image: no se pudo cargar «%s»" % source)
				return null
		if name == "Imagen":
			name = "Foto_" + String(source).get_file().get_basename()
	var sp := Sprite2D.new()
	sp.name = name
	sp.texture = ImageTexture.create_from_image(img)
	sp.centered = false
	sp.position = center - Vector2(img.get_size()) / 2.0
	return add(sp)

## Exporta un artboard según la extensión: .svg .pdf .eps .png .jpg .webp
## .vtp .vop .tscn .scn. `options`: scale (imagen), quality 1-100, transparent,
## text_curves (SVG), embed_effects / effects_scale (efectos como imagen en
## SVG, PDF y EPS), nodes (solo esos objetos), document (.vtp entero).
## Usar con await. Devuelve true si se escribió.
func export(path: String, ab: Node2D = null, options: Dictionary = {}) -> bool:
	var a := ab if ab else artboard()
	var iem := _n("ImportExportManager")
	if a == null or iem == null:
		error("export: no hay artboard o exportador")
		return false
	var fmt := {"svg": "SVG", "pdf": "PDF", "eps": "EPS", "png": "PNG", "jpg": "JPEG", "jpeg": "JPEG",
		"webp": "WEBP", "vop": "VOP", "vtp": "VTP", "tscn": "TSCN", "scn": "SCN"}
	var ext := path.get_extension().to_lower()
	if not fmt.has(ext):
		error("export: formato no soportado «.%s»" % ext)
		return false
	var err: Error = await iem.export_nodes(a, options.get("nodes", []), fmt[ext], path, options)
	if err != OK:
		error("export: no se pudo escribir «%s» (%s)" % [path, error_string(err)])
	return err == OK

## Un PDF con varias páginas: todas las del documento o las de `abs`.
func export_pdf_pages(path: String, pages: Array = []) -> bool:
	var iem := _n("ImportExportManager")
	if iem == null:
		error("export_pdf_pages: no hay exportador")
		return false
	var list := pages if not pages.is_empty() else artboards()
	var err: Error = await iem.export_pdf_pages(list, path)
	if err != OK:
		error("export_pdf_pages: no se pudo escribir «%s» (%s)" % [path, error_string(err)])
	return err == OK

## SVG del artboard como texto.
func svg(ab: Node2D = null) -> String:
	var iem := _n("ImportExportManager")
	var a := ab if ab else artboard()
	return iem.export_to_svg_string(a) if iem and a else ""

## Presets de vectorización: Logo / icono, Ilustración, Foto (más detalle),
## Blanco y negro, Pixel art.
func vectorize_presets() -> Array:
	return VecPanel.PRESETS.keys()

## Vectoriza una imagen (Sprite2D) en trazados Bézier. Usar con await.
## Devuelve el grupo creado (o null).
func vectorize(sprite: Sprite2D, preset: String = "Ilustración", hide_original: bool = true, drop_white_bg: bool = true) -> Node2D:
	if not ClassDB.class_exists("VectorizerJob"):
		error("vectorize: " + VecPanel.unavailable_reason())
		return null
	if not is_instance_valid(sprite) or sprite.texture == null:
		error("vectorize: hace falta una imagen")
		return null
	var opts: Dictionary = (VecPanel.PRESETS.get(preset, VecPanel.PRESETS["Ilustración"]) as Dictionary).duplicate()
	opts["hierarchical"] = "stacked"
	opts["path_precision"] = 3
	var src := VecPanel._tmp_path("api_in.png")
	var out := VecPanel._tmp_path("api_out.svg")
	var img: Image = VecPanel.source_image(sprite)
	if img == null:
		error("vectorize: no se pudo leer la imagen")
		return null
	img.save_png(src)
	var j = ClassDB.instantiate("VectorizerJob")
	j.start_vectorize(ProjectSettings.globalize_path(src), ProjectSettings.globalize_path(out), opts,
		false, false, ProjectSettings.globalize_path("user://"))
	while not j.is_done():
		await _host.get_tree().process_frame
	var err: String = j.get_error()
	var text := FileAccess.get_file_as_string(out)
	VecPanel._cleanup([src, out])
	if err != "" or text == "":
		error("vectorize: " + (err if err != "" else "sin resultado"))
		load("res://script_gdscript/system/bug_report.gd").capture_feature("Vectorizar (script)", "nativo" if err != "" else "resultado",
			err if err != "" else "sin resultado", {"imagen": "%d×%d" % [img.get_width(), img.get_height()], "preajuste": preset})
		return null
	var g := VecPanel.build_group(sprite, text, 1.0, drop_white_bg, String(opts.get("mode", "spline")) == "spline")
	if g == null:
		error("vectorize: la imagen no produjo trazados")
		return null
	begin("Vectorizar")
	add(g, sprite.get_parent())
	if hide_original:
		set_prop(sprite, "visible", false)
	end()
	return g

# ── estilos de texto con nombre (VAL-24) ─────────────────────────────────────
const TextStyles = preload("res://script_gdscript/text/text_styles.gd")

func _ts_id(style: Variant) -> String:
	var s := String(style)
	if not TextStyles.get_style(s).is_empty():
		return s
	return TextStyles.find_by_name(s)

func _ts_call(fn: Callable) -> Variant:
	TextStyles.recorder = func(action: String, d: Callable, u: Callable) -> void:
		_record(action, d, u, false)
	var r = fn.call()
	TextStyles.recorder = Callable()
	return r

static func _as_list(v: Variant) -> Array:
	return v if v is Array else [v]

## Estilos de texto del documento: [{id, name, props}].
func text_styles() -> Array:
	return TextStyles.all()

## Crea un estilo de texto con nombre a partir de un texto (sus propiedades
## tipográficas) o de un diccionario de props. Los textos de `link` quedan
## vinculados. Devuelve el id ("" si falla).
func add_text_style(style_name: String, source: Variant, link: Variant = []) -> String:
	if not (source is Node or source is Dictionary):
		error("add_text_style: hace falta un texto o un diccionario de propiedades")
		return ""
	return String(_ts_call(func() -> String: return TextStyles.create(style_name, source, _as_list(link))))

## Aplica el estilo (id o nombre) a uno o varios textos y los vincula.
func apply_text_style(style: Variant, nodes: Variant) -> bool:
	var id := _ts_id(style)
	if id == "":
		error("apply_text_style: no existe el estilo «%s»" % style)
		return false
	return bool(_ts_call(func() -> bool: return TextStyles.apply(id, _as_list(nodes))))

## Redefine el estilo y actualiza todos los textos vinculados del documento.
func update_text_style(style: Variant, source: Variant) -> int:
	var id := _ts_id(style)
	if id == "":
		error("update_text_style: no existe el estilo «%s»" % style)
		return 0
	return int(_ts_call(func() -> int: return TextStyles.redefine(id, source)))

func rename_text_style(style: Variant, new_name: String) -> bool:
	var id := _ts_id(style)
	return id != "" and bool(_ts_call(func() -> bool: return TextStyles.rename(id, new_name)))

func remove_text_style(style: Variant) -> bool:
	var id := _ts_id(style)
	return id != "" and bool(_ts_call(func() -> bool: return TextStyles.remove(id)))

func text_style_of(node: Node) -> String:
	return TextStyles.style_of(node)

func detach_text_style(nodes: Variant) -> void:
	_ts_call(func() -> void: TextStyles.detach(_as_list(nodes)))

# ── colores globales del documento (encargo 25) ──────────────────────────────
const GlobalColors = preload("res://script_gdscript/shapes/global_colors.gd")

func _gc_id(c: Variant) -> String:
	var s := String(c)
	return s if GlobalColors.get_color(s) != null else GlobalColors.find_by_name(s)

func _gc_call(fn: Callable) -> Variant:
	GlobalColors.recorder = func(action: String, d: Callable, u: Callable) -> void: _record(action, d, u, false)
	var r = fn.call()
	GlobalColors.recorder = Callable()
	return r

func global_colors() -> Array:
	return GlobalColors.all()

func add_global_color(color_name: String, color: Color) -> String:
	return String(_gc_call(func() -> String: return GlobalColors.add(color_name, color)))

func apply_global_color(gc: Variant, nodes: Variant, channel: String = "fill") -> bool:
	var id := _gc_id(gc)
	if id == "":
		error("apply_global_color: no existe el color «%s»" % gc)
		return false
	return bool(_gc_call(func() -> bool: return GlobalColors.apply(id, _as_list(nodes), channel)))

func set_global_color(gc: Variant, color: Color) -> int:
	var id := _gc_id(gc)
	return 0 if id == "" else int(_gc_call(func() -> int: return GlobalColors.set_color(id, color)))

func rename_global_color(gc: Variant, new_name: String) -> bool:
	var id := _gc_id(gc)
	return id != "" and bool(_gc_call(func() -> bool: return GlobalColors.rename(id, new_name)))

# ── tablas ───────────────────────────────────────────────────────────────────
const Table = preload("res://script_gdscript/shapes/table.gd")

func _tbl_rec() -> Callable:
	return func(action: String, d: Callable, u: Callable) -> void: _record(action, d, u, false)

## Tabla en `rect` (esquina y ancho total; el alto lo dan las filas).
func add_table(rect: Rect2, rows: int, cols: int, data: Array = [], options: Dictionary = {}) -> Node2D:
	rows = maxi(1, rows)
	cols = maxi(1, cols)
	var spec := Table.default_spec(rows, cols, rect.size.x)
	spec.merge(options, true)
	for r in mini(rows, data.size()):
		for c in mini(cols, (data[r] as Array).size()):
			spec["data"][r][c] = str(data[r][c])
	if rect.size.y > 0.0 and not options.has("row_h"):
		spec["row_h"] = maxf(24.0, rect.size.y / rows)
	var g := Node2D.new()
	g.name = "Tabla"
	g.set_meta("shape_type", "group")
	g.set_meta(Table.META, spec)
	g.position = rect.position
	Table.rebuild(g)
	return add(g)

func _tbl(t: Node) -> Node2D:
	var tt := Table.table_of(t)
	if tt == null:
		error("tabla: el objeto no es una tabla")
	return tt

func table_set_cell(t: Node, row: int, col: int, text: String) -> void:
	var tt := _tbl(t)
	if tt: Table.edit(tt, "Tabla · celda", func(s: Dictionary) -> void: Table.op_set_cell(s, row, col, text), _tbl_rec())

func table_insert_row(t: Node, at: int = -1) -> void:
	var tt := _tbl(t)
	if tt: Table.edit(tt, "Tabla · añadir fila", func(s: Dictionary) -> void: Table.op_insert_row(s, int(s["rows"]) if at < 0 else at), _tbl_rec())

func table_delete_row(t: Node, row: int) -> void:
	var tt := _tbl(t)
	if tt: Table.edit(tt, "Tabla · borrar fila", func(s: Dictionary) -> void: Table.op_delete_row(s, row), _tbl_rec())

func table_insert_col(t: Node, at: int = -1, width: float = 120.0) -> void:
	var tt := _tbl(t)
	if tt: Table.edit(tt, "Tabla · añadir columna", func(s: Dictionary) -> void: Table.op_insert_col(s, int(s["cols"]) if at < 0 else at, width), _tbl_rec())

func table_delete_col(t: Node, col: int) -> void:
	var tt := _tbl(t)
	if tt: Table.edit(tt, "Tabla · borrar columna", func(s: Dictionary) -> void: Table.op_delete_col(s, col), _tbl_rec())

func table_set(t: Node, options: Dictionary) -> void:
	var tt := _tbl(t)
	if tt: Table.edit(tt, "Tabla · formato", func(s: Dictionary) -> void: s.merge(options, true), _tbl_rec())

func table_data(t: Node) -> Array:
	var tt := Table.table_of(t)
	if tt == null:
		return []
	Table.sync_from_children(tt)
	return (tt.get_meta(Table.META)["data"] as Array).duplicate(true)

# ── simplificar trazados (encargo 29) ────────────────────────────────────────
const CurveFit = preload("res://script_gdscript/shapes/curve_fit.gd")
const _StrokeGeomRef = preload("res://script_gdscript/shapes/stroke_geom.gd")

func _paths_in(nodes: Variant) -> Array:
	var out := []
	for n in _as_list(nodes):
		if not is_instance_valid(n):
			continue
		if n is VectorPath:
			out.append(n)
		for d in (n as Node).find_children("*", "", true, false):
			if d is VectorPath:
				out.append(d)
	return out

func count_nodes(nodes: Variant) -> int:
	var total := 0
	for p in _paths_in(nodes):
		total += p.curve.point_count if p.curve else 0
		for c in p.subpaths:
			total += c.point_count if c else 0
	return total

const _Simplify = preload("res://script_gdscript/shapes/paths/path_simplify.gd")

## Trazados con menos nodos y la misma forma, a menos de `tolerance` px de la
## original. opts: corner (grados desde los que un giro es esquina) y
## keep_corners. Devuelve cuántos nodos se han quitado.
func simplify_path(nodes: Variant, tolerance: float = 1.0, opts: Dictionary = {}) -> int:
	var paths := _paths_in(nodes)
	var before := count_nodes(paths)
	begin("Simplificar trazado")
	for p in paths:
		var nc: Curve2D = _Simplify.simplify(p.curve, p.closed, maxf(tolerance, 0.02), opts)["curve"]
		if nc != p.curve:
			set_prop(p, "curve", nc)
		if not p.subpaths.is_empty():
			var subs: Array[Curve2D] = []
			var changed := false
			for c in p.subpaths:
				var s2: Curve2D = _Simplify.simplify(c, p.closed, maxf(tolerance, 0.02), opts)["curve"]
				changed = changed or s2 != c
				subs.append(s2)
			if changed:
				set_prop(p, "subpaths", subs)
	end()
	return before - count_nodes(paths)

## Alisa trazados Bézier y trazos de pincel: sin temblor y con pocos nodos.
## amount: 1-100. opts: keep_corners, corner (grados). Devuelve cuántos objetos
## han cambiado.
func smooth_path(nodes: Variant, amount: float = 50.0, opts: Dictionary = {}) -> int:
	var list: Array = _paths_in(nodes)
	for n in _as_list(nodes):
		if is_instance_valid(n):
			for l in [n] + (n as Node).find_children("*", "Line2D", true, false):
				if l is Line2D and _Geometry.can_smooth(l) and not list.has(l):
					list.append(l)
	var changed := 0
	begin("Suavizar trazado")
	for n in list:
		var r: Dictionary = _Geometry.smoothed(n, amount, opts)
		if not r["changed"]:
			continue
		changed += 1
		if n is Line2D:
			set_prop(n, "points", _Geometry.brush_points(n, r["curves"][0]))
			continue
		var curves: Array = r["curves"].duplicate()
		set_prop(n, "curve", curves.pop_front())
		if not curves.is_empty():
			var subs: Array[Curve2D] = []
			subs.assign(curves)
			set_prop(n, "subpaths", subs)
	end()
	return changed

# ── RELLENO INTELIGENTE (shapes/fill/) ───────────────────────────────────────
const _SmartFill = preload("res://script_gdscript/shapes/fill/smart_fill.gd")

## Zonas cerradas por líneas, cruces y huecos pequeños en la página activa:
## [{index, point, box, area}] (global, de menor a mayor). opts: mode ("auto",
## "exact", "small", "medium", "large", "custom"), gap (px, con "custom"),
## only (contar solo estos objetos).
func fill_regions(opts: Dictionary = {}) -> Array:
	var map := fill_map(opts)
	return _SmartFill.Map.visible_faces(map).map(func(i: int) -> Dictionary:
		var f: Dictionary = map["faces"][i]
		return {"index": i, "point": _SmartFill.Map.inner_point(f), "box": f["box"], "area": f["area"]})

## Mapa de zonas de la página (para usarlo varias veces: opts["map"]).
func fill_map(opts: Dictionary = {}) -> Dictionary:
	return _SmartFill.map_of(artboard(), opts, _as_list(opts.get("only", [])))

## Rellena zonas. `where`: un punto global, varios, "all" o una lista de índices
## de fill_regions(). `paint`: Color, pintura del inspector ({"type": "linear",
## "stops"…}) o {"type": "pattern", "id", "params"}; con una lista, se reparten.
## Una zona ya rellena cambia de pintura. opts: como fill_regions, más map y
## keep (no tocar las que ya tienen relleno). Devuelve los rellenos.
func smart_fill(where: Variant, paint: Variant, opts: Dictionary = {}) -> Array:
	var map: Dictionary = opts["map"] if opts.has("map") else fill_map(opts)
	var ids: Array = []
	if where is String:
		ids = _SmartFill.Map.visible_faces(map)
	else:
		for w in _as_list(where):
			ids.append(int(w) if w is int or w is float else _SmartFill.Map.face_at(map, w, 0.0))
	var paints: Array = paint if paint is Array else [paint]
	var out: Array = []
	if paints.is_empty():
		return out
	begin("Relleno inteligente")
	var turn := 0
	for i in ids:
		if i < 0 or i >= map["faces"].size():
			continue
		var p: Variant = paints[turn % paints.size()]
		turn += 1
		var g := _fill_region(map, i, {"type": "solid", "color": p} if p is Color else p, bool(opts.get("keep", false)))
		if g and not out.has(g):
			out.append(g)
	end()
	return out

func _fill_region(map: Dictionary, i: int, paint: Dictionary, keep: bool) -> Node2D:
	var old := _SmartFill.fill_on(map, i)
	if old:
		if keep:
			return null
		var was := _SmartFill.paint_of(old)
		var put := func(p: Dictionary) -> void:
			if is_instance_valid(old):
				_SmartFill.put_paint(old, p)
		put.call(paint)
		_tx_dirty = _tx_dirty or _affects_ui(old, "fill_color")
		_record("Relleno inteligente", put.bind(paint), put.bind(was), true)
		return old
	var made := _SmartFill.make(map, i, paint)
	if made.is_empty():
		return null
	var g: Node2D = made["node"]
	var parent: Node = made["parent"]
	var at: int = made["index"]
	g.name = NameUtils.unique_child_name(parent, "Relleno")
	var put_in := func() -> void:
		if is_instance_valid(g) and is_instance_valid(parent) and g.get_parent() == null:
			parent.add_child(g)
			parent.move_child(g, mini(at, parent.get_child_count() - 1))
			g.owner = parent if "artboard_size" in parent else parent.owner
	var take_out := func() -> void:
		if is_instance_valid(g) and g.get_parent() == parent:
			var sm := _n("SelectionManager")
			if sm and sm.is_selected(g):
				sm.deselect(g)
			parent.remove_child(g)
	put_in.call()
	_SmartFill._remember(g, map, i)
	map["covers"].append(g)
	_record("Relleno inteligente", put_in, take_out, false)
	return g

## Cierra de verdad los huecos que el relleno salta: alarga la punta de cada
## línea hasta la otra. Devuelve cuántos cerró.
func close_gaps(opts: Dictionary = {}) -> int:
	var map: Dictionary = opts["map"] if opts.has("map") else fill_map(opts)
	var ends := {}   # objeto → {contorno: [[al final, punto global]…]}
	for l in map["links"]:
		var st: Dictionary = map["strands"][l["a"]]
		var n: Node = st.get("node")
		if (l["p"] as Vector2).distance_to(l["q"]) < 0.01 or not (n is VectorPath or n is Line2D) or _SmartFill.Src.PathFx.node_has(n):
			continue
		ends.get_or_add(n, []).append([int(st["ring"]), float(l["s"]) > 0.0, l["q"]])
	var done := 0
	begin("Cerrar huecos")
	for n in ends:
		var inv := (n as Node2D).global_transform.affine_inverse()
		if n is Line2D:
			var pts := (n as Line2D).points
			for e in ends[n]:
				if e[1]:
					pts.append(inv * e[2])
				else:
					pts.insert(0, inv * e[2])
				done += 1
			set_prop(n, "points", pts)
			continue
		var curves: Array = [n.curve] + n.subpaths
		for e in ends[n]:
			var c := (curves[e[0]] as Curve2D).duplicate() as Curve2D
			c.add_point(inv * e[2], Vector2.ZERO, Vector2.ZERO, -1 if e[1] else 0)
			curves[e[0]] = c
			done += 1
		set_prop(n, "curve", curves[0])
		if curves.size() > 1:
			var subs: Array[Curve2D] = []
			subs.assign(curves.slice(1))
			set_prop(n, "subpaths", subs)
	end()
	return done

# ── máscaras de recorte ──────────────────────────────────────────────────────
const ObjectBrushA = preload("res://script_gdscript/shapes/object_brush.gd")
## ¿Puede `n` recortar a sus hijos con su forma? (figuras, trazados, polígonos)
static func _can_mask(n: Node) -> bool:
	if _is_text_root(n) or ObjectBrushA.is_linked(n):
		return true
	return is_instance_valid(n) and "clip_children" in n and (n is VectorShape or n is Path2D or n is Polygon2D or n.has_method("get_evaluated_geometry"))

## Texto (título o párrafo) con su etiqueta: puede ser máscara (2026-12-21).
static func _is_text_root(n: Node) -> bool:
	return is_instance_valid(n) and n is Node2D and String(n.get_meta("shape_type", "")).begins_with("text_") \
		and n.get_node_or_null("DisplayLabel") != null

## Nodo que recorta: el propio objeto. Un texto recorta con sus letras
## (las dibuja su etiqueta en el contenedor: world_text_label.gd).
static func _clip_holder(n: Node) -> CanvasItem:
	return n as CanvasItem

static func _sync_text_mask(n: Node) -> void:
	var dl := n.get_node_or_null("DisplayLabel") if _is_text_root(n) else null
	if dl and dl.has_method("sync_text_mask"):
		dl.sync_text_mask()

## ¿Crear esta máscara dejaría una máscara dentro de otra? (VAL-43)
static func _nested_mask(mask_shape: Node, contents: Array) -> bool:
	var p := mask_shape.get_parent()
	while p and not ("artboard_size" in p):
		if int(p.get("clip_children")) != 0:
			return true
		p = p.get_parent()
	for n in contents:
		if int(n.get("clip_children")) != 0:
			return true
		for d in n.find_children("*", "CanvasItem", true, false):
			if int(d.get("clip_children")) != 0:
				return true
	return false

func _notice(level: String, msg: String) -> void:
	var ge := _n("GlobalEvents")
	if ge and ge.has_signal("user_notice"):
		ge.user_notice.emit(level, msg)

## Máscara de recorte: mete `nodes` dentro de `mask_shape` (conservando su
## posición en pantalla) y activa el recorte. Con relleno la máscara se ve;
## sin relleno solo recorta (como Illustrator). Un paso de deshacer.
## Modo de una máscara: "fill" (su relleno), "stroke" (su trazo con su
## grosor) o "both" (relleno y trazo). "" la quita. Un deshacer.
func set_mask_by(mask_shape: Node2D, by: String = "stroke") -> bool:
	var MM = load("res://script_gdscript/shapes/mask_mode.gd")
	if not is_instance_valid(mask_shape) or not ("clip_children" in mask_shape):
		error("set_mask_by: el objeto no puede ser máscara")
		return false
	if by != "" and not (by in MM.allowed(mask_shape)):
		error("set_mask_by: modo «%s» no válido para este objeto (posibles: %s)" % [by, MM.allowed(mask_shape)])
		return false
	var before: String = MM.mode_of(mask_shape)
	MM.apply(mask_shape, by)
	_record({"fill": "Máscara de relleno", "stroke": "Máscara de trazo", "both": "Máscara de relleno y trazo"}.get(by, "Quitar máscara"),
		func() -> void: MM.apply(mask_shape, by),
		func() -> void: MM.apply(mask_shape, before), false)
	return true

func make_mask(mask_shape: Node2D, nodes: Variant, by: String = "fill") -> bool:
	if by == "stroke" and not (ObjectBrushA.is_linked(mask_shape) and ObjectBrushA.has_edge(mask_shape)) and float(mask_shape.get("stroke_width") if "stroke_width" in mask_shape else 0.0) <= 0.0:
		error("make_mask: para recortar con el trazo, la máscara necesita grosor de trazo")
		return false
	if not _can_mask(mask_shape):
		error("make_mask: la máscara tiene que ser una figura, un trazado o un texto")
		return false
	var holder := _clip_holder(mask_shape)
	var is_text := _is_text_root(mask_shape)
	var list := _as_list(nodes).filter(func(n) -> bool: return is_instance_valid(n) and n != mask_shape and n is Node2D and not mask_shape.is_ancestor_of(n))
	if list.is_empty():
		error("make_mask: nada que recortar")
		return false
	# VAL-43: las máscaras ANIDADAS ya se dibujan (recorte propio de la
	# interior, nested_masks.gd); antes se rechazaban.
	var recs := []
	for n in list:
		recs.append({"n": n, "parent": n.get_parent(), "idx": n.get_index(), "xf": (n as Node2D).global_transform})
	var mode: int = CanvasItem.CLIP_CHILDREN_ONLY if (is_text or (by == "stroke" and mask_shape is Line2D and not ObjectBrushA.is_linked(mask_shape)) or (by != "stroke" and "fill_color" in mask_shape and (mask_shape.fill_color as Color).a <= 0.0)) else CanvasItem.CLIP_CHILDREN_AND_DRAW
	var before_clip: int = int(holder.clip_children)
	var had_meta: bool = mask_shape.has_meta("clip_mask")
	var do_fn := func() -> void:
		for r in recs:
			var n: Node2D = r["n"]
			if not is_instance_valid(n):
				continue
			n.get_parent().remove_child(n)
			holder.add_child(n)
			n.global_transform = r["xf"]
			if n is VectorShape:
				n.doc_position = DVec2.from_v2(n.position)
		holder.clip_children = mode as CanvasItem.ClipChildrenMode
		_redraw_path_text(mask_shape)
		mask_shape.set_meta("clip_mask", true)
		if is_text:
			_sync_text_mask(mask_shape)
		if by == "stroke":
			mask_shape.set_meta("mask_by", "stroke")
		mask_shape.queue_redraw()
	var undo_fn := func() -> void:
		for i in range(recs.size() - 1, -1, -1):
			var r: Dictionary = recs[i]
			var n: Node2D = r["n"]
			if not is_instance_valid(n) or not is_instance_valid(r["parent"]):
				continue
			n.get_parent().remove_child(n)
			r["parent"].add_child(n)
			r["parent"].move_child(n, mini(int(r["idx"]), r["parent"].get_child_count() - 1))
			n.global_transform = r["xf"]
			if n is VectorShape:
				n.doc_position = DVec2.from_v2(n.position)
		holder.clip_children = before_clip as CanvasItem.ClipChildrenMode
		_redraw_path_text(mask_shape)
		if is_text:
			_sync_text_mask(mask_shape)
		if by == "stroke" and mask_shape.has_meta("mask_by"):
			mask_shape.remove_meta("mask_by")
		if had_meta: mask_shape.set_meta("clip_mask", before_clip != 0)
		elif mask_shape.has_meta("clip_mask"): mask_shape.remove_meta("clip_mask")
		mask_shape.queue_redraw()
	do_fn.call()
	_tx_dirty = true
	_record("Máscara de recorte", do_fn, undo_fn, true)
	_layers_changed()
	return true

## Suelta una máscara: sus hijos vuelven al padre de la máscara (encima de
## ella) con la misma posición en pantalla, y se quita el recorte.
func release_mask(mask_shape: Node2D) -> Array:
	if not is_instance_valid(mask_shape):
		return []
	var holder := _clip_holder(mask_shape)
	var is_text := _is_text_root(mask_shape)
	if int(holder.get("clip_children")) == 0:
		return []
	var kids: Array = holder.get_children().filter(func(c) -> bool: return c is Node2D and is_shape(c))
	var parent := mask_shape.get_parent()
	var xfs := kids.map(func(c) -> Transform2D: return (c as Node2D).global_transform)
	var before_clip: int = int(holder.clip_children)
	var do_fn := func() -> void:
		var at := mask_shape.get_index() + 1
		for i in kids.size():
			var c: Node2D = kids[i]
			if not is_instance_valid(c):
				continue
			holder.remove_child(c)
			parent.add_child(c)
			parent.move_child(c, mini(at + i, parent.get_child_count() - 1))
			c.global_transform = xfs[i]
			if c is VectorShape:
				c.doc_position = DVec2.from_v2(c.position)
		holder.clip_children = CanvasItem.CLIP_CHILDREN_DISABLED
		_redraw_path_text(mask_shape)
		mask_shape.set_meta("clip_mask", false)
		if is_text:
			_sync_text_mask(mask_shape)
		mask_shape.queue_redraw()
	var undo_fn := func() -> void:
		for i in kids.size():
			var c: Node2D = kids[i]
			if not is_instance_valid(c):
				continue
			c.get_parent().remove_child(c)
			holder.add_child(c)
			c.global_transform = xfs[i]
			if c is VectorShape:
				c.doc_position = DVec2.from_v2(c.position)
		holder.clip_children = before_clip as CanvasItem.ClipChildrenMode
		_redraw_path_text(mask_shape)
		mask_shape.set_meta("clip_mask", true)
		if is_text:
			_sync_text_mask(mask_shape)
		mask_shape.queue_redraw()
	do_fn.call()
	_tx_dirty = true
	_record("Soltar máscara", do_fn, undo_fn, true)
	_layers_changed()
	return kids

func _redraw_path_text(n: Node) -> void:
	var r = n.get_node_or_null("StrokeRender") if ObjectBrushA.is_linked(n) else null
	if r:
		r._hide_native()
		r.queue_redraw()

func _layers_changed() -> void:
	var ge := _n("GlobalEvents")
	if ge and ge.has_method("emit_safe"):
		ge.emit_safe("object_created")

# ── componentes vinculados (VAL-23) ──────────────────────────────────────────
const Symbols = preload("res://script_gdscript/shapes/symbols.gd")

func _sym_id(sym: Variant) -> String:
	# también vale una copia ya colocada (lo que devuelve make_symbol)
	var s: String = Symbols.symbol_of(sym) if sym is Node else str(sym)
	for e in Symbols.all():
		if e["id"] == s:
			return s
	for e in Symbols.all():
		if String(e["name"]).to_lower() == s.to_lower():
			return String(e["id"])
	return ""

## Convierte en componente vinculado. Varios objetos (o uno que no es grupo)
## se agrupan primero. Devuelve la copia (el grupo).
func make_symbol(nodes: Variant, symbol_name: String = "") -> Node2D:
	var list := _as_list(nodes).filter(func(n) -> bool: return is_instance_valid(n))
	if list.is_empty():
		error("make_symbol: nada que convertir")
		return null
	begin("Componente · crear")
	var root: Node2D = list[0]
	if list.size() > 1 or String(root.get_meta("shape_type", "")) != "group" or Symbols.is_instance(root):
		root = group(list, symbol_name if symbol_name != "" else "Componente")
	var ok := root != null
	if ok:
		Symbols.recorder = func(action: String, d: Callable, u: Callable) -> void:
			_record(action, d, u, false)
		ok = Symbols.make(root, symbol_name) != ""
		Symbols.recorder = Callable()
	end()
	return root if ok else null

## Coloca una copia nueva del componente con su centro en `center`.
func place_symbol(sym: Variant, center: Vector2) -> Node2D:
	var id := _sym_id(sym)
	if id == "":
		error("place_symbol: no existe el componente «%s»" % sym)
		return null
	var g := Symbols.instantiate(id)
	var out := add(g)
	if out:
		var mt = _n("InspectorCore")._mt if _n("InspectorCore") else null
		var r: Rect2 = mt._global_rect(out) if mt and mt.has_method("_global_rect") else Rect2(out.global_position, Vector2.ZERO)
		var ab := out.get_parent() as Node2D
		var cur_center: Vector2 = (ab.to_local(r.get_center()) if ab else r.get_center())
		out.position += center - cur_center
	return out

func symbols() -> Array:
	return Symbols.all()

func symbol_of(node: Node) -> String:
	return Symbols.symbol_of(node)

func detach_symbol(node: Node) -> bool:
	Symbols.recorder = func(action: String, d: Callable, u: Callable) -> void:
		_record(action, d, u, false)
	var ok := Symbols.detach(node)
	Symbols.recorder = Callable()
	return ok

# ── fusión / Blend (informe de propuestas §3) ─────────────────────────────────
const Blend = preload("res://script_gdscript/shapes/blend.gd")

func _blend_rec() -> Callable:
	return func(action: String, d: Callable, u: Callable) -> void: _record(action, d, u, false)

## Fusión de VARIOS objetos (A → B → C …) en el orden de la lista.
func make_blend_chain(objs: Array, options: Dictionary = {}, spine: Node = null) -> Node2D:
	if objs.size() < 2 or objs.any(func(o) -> bool: return not (o is Node2D) or not is_instance_valid(o)):
		error("make_blend_chain: hacen falta dos figuras o más")
		return null
	var parent: Node = (objs[0] as Node).get_parent()
	if objs.any(func(o) -> bool: return (o as Node).get_parent() != parent) or (spine != null and spine.get_parent() != parent):
		error("make_blend_chain: las figuras (y la guía) deben estar en la misma capa")
		return null
	Blend.recorder = _blend_rec()
	var g := Blend.make_chain(objs, options, spine as Node2D)
	Blend.recorder = Callable()
	_notify_changed()
	return g

## Invierte el orden de la cadena de una fusión (con deshacer).
func reverse_blend(g: Node) -> void:
	var bg := Blend.blend_of(g)
	if bg == null:
		error("reverse_blend: no es una fusión")
		return
	Blend.recorder = _blend_rec()
	Blend.reverse(bg)
	Blend.recorder = Callable()
	_notify_changed()

## Suelta una fusión: quita los pasos y deja las claves sueltas (con deshacer).
func release_blend(g: Node) -> void:
	var bg := Blend.blend_of(g)
	if bg == null:
		error("release_blend: no es una fusión")
		return
	Blend.recorder = _blend_rec()
	Blend.release(bg)
	Blend.recorder = Callable()
	_notify_changed()

func make_blend(a: Node, b: Node, options: Dictionary = {}, spine: Node = null) -> Node2D:
	if not (a is Node2D and b is Node2D) or not is_instance_valid(a) or not is_instance_valid(b):
		error("make_blend: hacen falta dos figuras")
		return null
	if a.get_parent() != b.get_parent() or (spine != null and spine.get_parent() != a.get_parent()):
		error("make_blend: las figuras (y la guía) deben estar en la misma capa")
		return null
	Blend.recorder = _blend_rec()
	var g := Blend.make(a, b, options, spine as Node2D)
	Blend.recorder = Callable()
	_notify_changed()
	return g

func blend_set(g: Node, options: Dictionary) -> void:
	var bg := Blend.blend_of(g)
	if bg == null:
		error("blend_set: no es una fusión")
		return
	Blend.recorder = _blend_rec()
	Blend.set_params(bg, options)
	Blend.recorder = Callable()
	_notify_changed()

func expand_blend(g: Node) -> void:
	var bg := Blend.blend_of(g)
	if bg == null:
		error("expand_blend: no es una fusión")
		return
	Blend.recorder = _blend_rec()
	Blend.expand(bg)
	Blend.recorder = Callable()
	_notify_changed()

# ── repetir (0.3.3) ──────────────────────────────────────────────────────────
const Repeat = preload("res://script_gdscript/shapes/repeat.gd")

## Repite uno o varios objetos hermanos en un grupo vivo. `options`:
## {mode: "grid" | "radial" | "mirror" | "path" | "scatter", cols, rows, gap_x,
## count, radius, axes, spacing, seed…} (repeat.gd, DEFAULTS). `guide`: trazado
## que siguen las copias, o figura cerrada que limita el modo disperso.
func make_repeat(nodes: Variant, options: Dictionary = {}, guide: Node = null) -> Node2D:
	var list := _as_list(nodes).filter(func(n) -> bool: return is_instance_valid(n) and n != guide)
	if list.is_empty() or list.any(func(n) -> bool: return not Repeat.can_repeat(n)):
		error("make_repeat: hacen falta objetos que se puedan repetir (ni páginas, ni luces, ni modelos 3D)")
		return null
	var parent: Node = (list[0] as Node).get_parent()
	if list.any(func(n) -> bool: return (n as Node).get_parent() != parent) or (guide != null and guide.get_parent() != parent):
		error("make_repeat: los objetos (y la guía) deben estar en la misma capa")
		return null
	var opts := {}
	for k in options:
		opts[k] = Repeat.clean(String(k), options[k])
	Repeat.recorder = _blend_rec()
	var g := Repeat.make(list, opts, guide as Node2D)
	Repeat.recorder = Callable()
	_notify_changed()
	return g

func _repeat_do(who: String, g: Node, fn: Callable) -> Variant:
	var rg := Repeat.repeat_of(g)
	if rg == null:
		error("%s: no es una repetición" % who)
		return null
	Repeat.recorder = _blend_rec()
	var out = fn.call(rg)
	Repeat.recorder = Callable()
	_notify_changed()
	return out

## Cambia los parámetros de una repetición (un paso de deshacer).
func repeat_set(g: Node, options: Dictionary) -> void:
	var opts := {}
	for k in options:
		opts[k] = Repeat.clean(String(k), options[k])
	_repeat_do("repeat_set", g, func(rg: Node2D) -> void: Repeat.set_params(rg, opts))

func repeat_params(g: Node) -> Dictionary:
	var rg := Repeat.repeat_of(g)
	return Repeat.params(rg) if rg else {}

## Las copias pasan a ser objetos normales.
func expand_repeat(g: Node) -> void:
	_repeat_do("expand_repeat", g, func(rg: Node2D) -> void: Repeat.expand(rg))

## Quita las copias; devuelve los originales, ya sueltos.
func release_repeat(g: Node) -> Array:
	var out = _repeat_do("release_repeat", g, func(rg: Node2D) -> Array: return Repeat.release(rg))
	return out if out is Array else []

# ── arte procedural (0.3.3) ──────────────────────────────────────────────────
const Art = preload("res://script_gdscript/shapes/art_object.gd")

## Generadores: [{id, name, category, controls: [{key, label, min, max…}]}].
func art_generators() -> Array:
	var E := Art.Engine_
	return E.ids().map(func(id) -> Dictionary: return {"id": id, "name": E.title(id),
		"category": E.CATEGORIES[E.GENERATORS[id][1]], "controls": E.controls(id)})

## Dibujo procedural nuevo. `target`: una figura cerrada (la llena), una imagen
## (da el tono) o null (la página). `options`: ajustes del generador (seed,
## cell, tone…), «colors» y «bg».
func make_art(id: String, target: Node = null, options: Dictionary = {}) -> Node2D:
	if not Art.Engine_.GENERATORS.has(id):
		error("make_art: generador desconocido «%s» (%s)" % [id, ", ".join(Art.Engine_.ids())])
		return null
	var at := Art.frame_for((target if target else artboard()) as Node2D)
	if at.is_empty():
		error("make_art: el destino debe ser una figura cerrada, una imagen o una página")
		return null
	Art.recorder = _blend_rec()
	var g := Art.make(id, at, options)
	Art.recorder = Callable()
	_notify_changed()
	return g

func _art_do(who: String, g: Node, fn: Callable) -> Variant:
	var a := Art.art_of(g)
	if a == null:
		error("%s: no es arte procedural" % who)
		return null
	Art.recorder = _blend_rec()
	var out = fn.call(a)
	Art.recorder = Callable()
	_notify_changed()
	return out

## Cambia ajustes (un paso de deshacer). {type: "…"} cambia de generador.
func art_set(g: Node, options: Dictionary) -> void:
	_art_do("art_set", g, func(a: Node2D) -> void:
		var t := String(options.get("type", ""))
		if t != "" and Art.Engine_.GENERATORS.has(t) and t != String(a.get_meta(Art.META)["type"]):
			Art.retype(a, t, true, options)
		else:
			Art.set_params(a, options))

func art_params(g: Node) -> Dictionary:
	var a := Art.art_of(g)
	return Art.params(a) if a else {}

## Queda un grupo normal con sus trazados.
func expand_art(g: Node) -> void:
	_art_do("expand_art", g, func(a: Node2D) -> void: Art.expand(a))

## Lo cambia por una imagen; `scale`: píxeles por unidad.
func art_to_image(g: Node, scale: float = 2.0) -> Sprite2D:
	return _art_do("art_to_image", g, func(a: Node2D) -> Sprite2D: return Art.to_image(a, scale)) as Sprite2D

const AutoLayout = preload("res://script_gdscript/shapes/auto_layout.gd")
const MasterPages = preload("res://script_gdscript/shapes/master_pages.gd")

func _mp_rec() -> Callable:
	return func(action: String, d: Callable, u: Callable) -> void: _record(action, d, u, false)

const DataMerge = preload("res://script_gdscript/shapes/data_merge.gd")

func data_merge(template: Node, csv: String, options: Dictionary = {}) -> Array:
	if not (template is Node2D) or not is_instance_valid(template):
		error("data_merge: hace falta una plantilla (grupo o texto)")
		return []
	var text := FileAccess.get_file_as_string(csv) if FileAccess.file_exists(csv) else csv
	var base_dir: String = String(options.get("base_dir", csv.get_base_dir() if FileAccess.file_exists(csv) else ""))
	var rows := DataMerge.parse_csv(text)
	if rows.is_empty():
		error("data_merge: el CSV no tiene filas de datos")
		return []
	var src_page: Node2D = template.get_parent() as Node2D
	while src_page and not ("artboard_size" in src_page):
		src_page = src_page.get_parent() as Node2D
	var psize: Vector2 = src_page.artboard_size if src_page else Vector2(794, 1123)
	var box: Rect2 = AutoLayout.box(template)
	var gap := float(options.get("gap", 16.0))
	var margin := float(options.get("margin", 40.0))
	var cell := box.size + Vector2(gap, gap)
	var cols := maxi(1, int(floor((psize.x - margin * 2.0 + gap) / maxf(cell.x, 1.0))))
	var rws := maxi(1, int(floor((psize.y - margin * 2.0 + gap) / maxf(cell.y, 1.0))))
	var per := cols * rws
	var CS = load("res://scripts/canvas/canvas_serializer.gd")
	var data: Dictionary = CS._serialize_element(template)
	var pages: Array = []
	begin("Combinar datos")
	for i in rows.size():
		@warning_ignore("integer_division")
		var pi := i / per
		if pi >= pages.size():
			pages.append(add_artboard(psize, "Catálogo %d" % (pi + 1)))
		var page: Node2D = pages[pi]
		var holder := Node2D.new()
		CS.instantiate_elements(holder, [data])
		var copy: Node2D = holder.get_child(0)
		holder.remove_child(copy)
		holder.free()
		var k := i % per
		@warning_ignore("integer_division")
		var target := Vector2(margin + (k % cols) * cell.x, margin + (k / cols) * cell.y)
		var placed := add(copy, page)
		if placed == null:
			continue
		var cb: Rect2 = AutoLayout.box(placed)
		if placed is VectorShape:
			placed.set_doc_position(DVec2.from_v2(placed.position + target - cb.position))
		else:
			placed.position += target - cb.position
		var row: Dictionary = rows[i]
		var texts: Array = [placed] + placed.find_children("*", "Node2D", true, false)
		for t in texts:
			if not is_instance_valid(t):
				continue
			# imágenes: marcador «{campo}» → la foto de esa fila
			var f := DataMerge.image_field(t)
			if f != "" and row.has(f) and t != placed:
				var img := DataMerge.load_image(DataMerge.resolve_path(String(row[f]), base_dir))
				if img:
					DataMerge.place_image(t, img, AutoLayout.box(t))
				continue
			if t.has_meta("text") and String(t.get_meta("shape_type", "")).begins_with("text"):
				var old := String(t.get_meta("text"))
				var nv := DataMerge.fill(old, row)
				if nv != old:
					set_prop(t, "text", nv)
	end()
	_notify_changed()
	return pages

func make_toc(pos: Vector2 = Vector2(60, 60)) -> Node2D:
	var PF = load("res://script_gdscript/text/page_fields.gd")
	var list: Array = PF.pages(_host.get_tree() if _host else null)
	var lines := PackedStringArray()
	for i in list.size():
		lines.append("%s\t%d" % [String(list[i].name), i + 1])
	var ab := artboard()
	var w: float = (ab.artboard_size.x if ab else 600.0) - pos.x * 2.0
	var t := add_text_box(Rect2(pos, Vector2(maxf(w, 200.0), 30.0 * maxf(list.size(), 1))), "\n".join(lines), 16)
	if t:
		t.set_meta(PF.TOC_META, true)   # se actualiza solo (page_fields.refresh_tocs)
		# título ........ número, con el número en el margen derecho
		t.set_meta("tab_stops", "%d:right:." % int(maxf(w, 200.0)))
		load("res://script_gdscript/text/text_core.gd").apply_paragraph_spacing(t, t.get_node_or_null("VectorRichText"))
	return t

## Maestras distintas para páginas pares (izquierda) e impares (derecha).
func use_master_parity(even_master: Variant, odd_master: Variant) -> void:
	var PF = load("res://script_gdscript/text/page_fields.gd")
	var en := String(even_master.name) if even_master is Node else String(even_master)
	var on := String(odd_master.name) if odd_master is Node else String(odd_master)
	MasterPages.recorder = _mp_rec()
	MasterPages.set_master_parity(PF.pages(_host.get_tree() if _host else null), en, on)
	MasterPages.recorder = Callable()

## Pliegos enfrentados: las páginas como un libro abierto (1 sola, luego 2-3…).
func arrange_spreads() -> void:
	MasterPages.recorder = _mp_rec()
	MasterPages.arrange_spreads(_host.get_tree() if _host else null)
	MasterPages.recorder = Callable()

func set_master_page(page: Node, on: bool = true) -> void:
	if not (is_instance_valid(page) and "artboard_size" in page):
		error("set_master_page: hace falta una página")
		return
	MasterPages.recorder = _mp_rec()
	MasterPages.set_is_master(page, on)
	MasterPages.recorder = Callable()

func use_master(pages_v: Variant, master: Variant) -> void:
	var list := _as_list(pages_v).filter(func(p) -> bool: return is_instance_valid(p) and "artboard_size" in p)
	var nm := String(master.name) if master is Node else String(master)
	MasterPages.recorder = _mp_rec()
	MasterPages.set_master(list, nm)
	MasterPages.recorder = Callable()

func make_layout(nodes: Variant, options: Dictionary = {}) -> Node2D:
	var list := _as_list(nodes).filter(func(n) -> bool: return is_instance_valid(n) and n is Node2D)
	if list.is_empty():
		error("make_layout: nada seleccionado")
		return null
	begin("Contenedor · crear")
	var g: Node2D = null
	var bg: Node2D = null
	if list.size() == 1 and String(list[0].get_meta("shape_type", "")) == "group":
		g = list[0]
	elif list.size() == 1 and list[0] is VectorRectangle:
		# un rectángulo solo: se convierte en contenedor con ese fondo
		bg = list[0]
		g = group([bg], "Contenedor")
	else:
		g = group(list, "Contenedor")
	if g == null:
		end()
		return null
	AutoLayout.recorder = func(action: String, d: Callable, u: Callable) -> void: _record(action, d, u, false)
	AutoLayout.make(g, options, bg)
	AutoLayout.recorder = Callable()
	end()
	_notify_changed()
	return g

func release_layout(g: Node) -> void:
	if not AutoLayout.is_layout(g):
		error("release_layout: no es un contenedor")
		return
	AutoLayout.recorder = func(action: String, d: Callable, u: Callable) -> void: _record(action, d, u, false)
	AutoLayout.release(g)
	AutoLayout.recorder = Callable()
	_notify_changed()

const _VectorLightScript = preload("res://script_gdscript/shapes/vector_light.gd")

func add_light(pos: Vector2, type: String = "point", options: Dictionary = {}) -> Node2D:
	var l: Node2D = _VectorLightScript.new()
	l.position = pos
	var p := {"type": type}
	p.merge(options, true)
	l.set_params(p)
	return add(l)

func preview_document(p: String = "") -> Window:
	return load("res://script_gdscript/ui/vtp_preview.gd").open(Engine.get_main_loop() as SceneTree, p)

func set_symbol_sync(enabled: bool) -> void:
	Symbols.sync_enabled = enabled

func sync_symbols() -> int:
	return Symbols.sync_now()

# ── deshacer / transacciones ─────────────────────────────────────────────────
## Abre una transacción: todo hasta end() es UN paso de deshacer.
func begin(action_name: String = "Script") -> void:
	if _tx_depth == 0:
		_tx = []
		_tx_name = action_name
	_tx_depth += 1

## Cierra la transacción abierta con begin().
func end() -> void:
	if _tx_depth == 0:
		return
	_tx_depth -= 1
	if _tx_depth > 0:
		return
	var steps := _tx
	_tx = []
	_flush()
	if steps.is_empty():
		return
	var notify := func() -> void: _notify_changed()
	var hm := _n("HistoryManager")
	if hm:
		hm.register_action(_tx_name)
		hm.add_do(func() -> void:
			for s in steps:
				s["do"].call()
			notify.call())
		hm.add_undo(func() -> void:
			for i in range(steps.size() - 1, -1, -1):
				steps[i]["undo"].call()
			notify.call())
		hm.commit()

## Ejecuta `fn` como UN paso de deshacer llamado `action_name`.
func transaction(action_name: String, fn: Callable) -> void:
	begin(action_name)
	fn.call()
	end()

## Descarta una transacción abierta (p.ej. tras un error) DESHACIENDO lo hecho.
func rollback() -> void:
	var steps := _tx
	_tx = []
	_tx_depth = 0
	for i in range(steps.size() - 1, -1, -1):
		steps[i]["undo"].call()
	_flush()

func in_transaction() -> bool:
	return _tx_depth > 0

func undo() -> void:
	var hm := _n("HistoryManager")
	if hm:
		hm.undo()

func redo() -> void:
	var hm := _n("HistoryManager")
	if hm:
		hm.redo()

func _record(action_name: String, do_fn: Callable, undo_fn: Callable, is_prop: bool) -> void:
	if _tx_depth > 0:
		_tx.append({"do": do_fn, "undo": undo_fn})
		return
	var hm := _n("HistoryManager")
	if hm:
		hm.register_action(action_name)
		hm.add_do(func() -> void:
			do_fn.call()
			_notify_changed())
		hm.add_undo(func() -> void:
			undo_fn.call()
			_notify_changed())
		hm.commit()
	if is_prop:
		_flush()

## Un solo aviso a la UI (Inspector, capas, caja de selección) por lote.
func _flush() -> void:
	if not _tx_dirty:
		return
	_tx_dirty = false
	_notify_changed()

func _notify_changed() -> void:
	var ic := _n("InspectorCore")
	if ic and ic.has_method("_post_write"):
		ic._sync_selection()
		ic._post_write()

# ── complementos: operadores ─────────────────────────────────────────────────
## Registra una acción con nombre que el usuario puede ejecutar desde la
## pestaña Complementos (y otros scripts con run_operator). `fn` no recibe
## argumentos; corre como UN paso de deshacer.
func register_operator(id: String, label: String, fn: Callable, tooltip: String = "", owner: String = "") -> void:
	_ops[id] = {"id": id, "label": label, "callable": fn, "tooltip": tooltip, "owner": owner}

func unregister_operator(id: String) -> void:
	_ops.erase(id)

func operators(owner: String = "") -> Array:
	var out: Array = []
	for id in _ops:
		if owner == "" or _ops[id]["owner"] == owner:
			out.append(_ops[id])
	return out

## Ejecuta un operador registrado. Devuelve false si no existe o falló.
func run_operator(id: String) -> bool:
	if not _ops.has(id):
		error("Operador desconocido: %s" % id)
		return false
	var fn: Callable = _ops[id]["callable"]
	if not fn.is_valid():
		error("El operador «%s» ya no es válido" % id)
		return false
	begin(String(_ops[id]["label"]))
	fn.call()
	end()
	return true

const TextCore = preload("res://script_gdscript/text/text_core.gd")
const ShaderLib = preload("res://script_gdscript/shapes/shader_library.gd")
const FilterFx = preload("res://script_gdscript/shapes/filter_fx.gd")
const EffectsPanel = preload("res://script_gdscript/ui/panels/effects/effects.gd")
const VecPanel = preload("res://script_gdscript/ui/panels/effects/vectorize_panel.gd")


# ── EFECTOS DE FORMA (path_fx.gd) ────────────────────────────────────────────
const _PathFxA = preload("res://script_gdscript/shapes/path_fx.gd")

## Añade un efecto de forma en vivo a `node` (va antes de los de apariencia).
func add_path_effect(node: Node, kind: String, params: Dictionary = {}) -> bool:
	if not is_instance_valid(node) or not ("effects" in node or _fx_in_meta(node)):
		error("add_path_effect: el objeto no admite efectos")
		return false
	if _fx_in_meta(node) and not node.has_meta("effects"):
		node.set_meta("effects", [])
	if not _PathFxA.is_shape_fx(kind):
		error("add_path_effect: tipo desconocido «%s» (%s)" % [kind, ", ".join(_PathFxA.ORDER)])
		return false
	var fx := _PathFxA.defaults(kind)
	fx["type"] = kind
	EffectsPanel.fit_to_text(fx, node)
	fx.merge(params, true)
	fx["type"] = kind
	fx["enabled"] = true
	var list: Array = ((node.get_meta("effects") if _fx_in_meta(node) else node.get("effects")) as Array).duplicate(true)
	var at := 0
	for i in list.size():
		if list[i] is Dictionary and _PathFxA.is_shape_fx(String(list[i].get("type", ""))):
			at = i + 1
	list.insert(at, fx)
	return set_prop(node, "effects", list)

## ¿Tiene efectos de forma activos? (figuras, trazados y trazos de pincel)
static func node_has_shape_fx(node: Node) -> bool:
	if not is_instance_valid(node):
		return false
	if node is Line2D:
		return _BrushRA.has_fx(node)
	if _PathFxA.is_group(node):
		return not _PathFxA.group_fx(node).is_empty()
	if _TextShapeA.has_shape(node):
		return true
	return node.has_method("has_shape_fx") and node.has_shape_fx()

const _TextShapeA = preload("res://script_gdscript/text/text_shape_fx.gd")

## ¿Usa sus efectos en la meta "effects"? (pinceles, grupos y textos)
static func _fx_in_meta(node: Node) -> bool:
	return node is Line2D or _PathFxA.is_group(node) \
		or (node.has_meta("shape_type") and String(node.get_meta("shape_type")).begins_with("text"))

const _BrushRA = preload("res://script_gdscript/shapes/brush_stroke_render.gd")

## «Expandir»: la forma resultante de los efectos de forma pasa a ser el
## trazado del objeto (Illustrator: Expandir apariencia). Devuelve el nuevo
## objeto (un trazado, o un grupo si hay varias piezas; en un trazo de
## pincel, trazos de pincel con el mismo estilo).
func expand_shape_fx(node: Node) -> Node2D:
	if not node_has_shape_fx(node):
		return null
	var n2 := node as Node2D
	var parent := n2.get_parent()
	if parent == null:
		return null
	if n2 is Line2D:
		return _expand_line_fx(n2 as Line2D, parent)
	if _PathFxA.is_group(n2):
		return _expand_group_fx(n2)
	if _TextShapeA.has_shape(n2):
		return _expand_text_fx(n2, parent)
	var closed_src: bool = bool(n2.get("closed")) if "closed" in n2 else true
	var closed := closed_src or _PathFxA._offset_closes(n2)
	var rings: Array = _PathFxA.effective_geometry(n2)
	if rings.is_empty():
		return null
	var keep_fx: Array = []
	for fx in n2.get("effects"):
		if not (fx is Dictionary and _PathFxA.is_shape_fx(String(fx.get("type", "")))):
			keep_fx.append(fx)
	var pieces: Array = []
	var result: Node2D = _Geometry.expand_offset(n2)
	for g in _PathFxA._groups(n2, rings) if result == null else []:
		var ring: PackedVector2Array = g[0]
		if ring.size() < 2:
			continue
		var path := VectorPath.new()
		path.closed = closed and ring.size() >= 3
		path.curve = _Simplify.points_to_curve(ring, path.closed, 0.05)
		var holes: Array[Curve2D] = []
		for h in g.slice(1):
			holes.append(_Simplify.points_to_curve(h, true, 0.05))
		if not holes.is_empty():
			path.subpaths = holes
		for k in ["fill_color", "stroke_color", "stroke_width", "stroke_join", "stroke_style", "fill_gradient", "fill_gradient_type", "fill_gradient_angle"]:
			if k in n2 and k in path:
				path.set(k, n2.get(k))
		path.effects = keep_fx.duplicate(true)
		pieces.append(path)
	if pieces.is_empty() and result == null:
		return null
	if result != null:
		pass
	elif pieces.size() == 1:
		result = pieces[0]
		result.transform = n2.transform
	else:
		result = Node2D.new()
		result.set_meta("shape_type", "group")
		result.transform = n2.transform
		for i in pieces.size():
			(pieces[i] as Node).name = "%s %d" % [n2.name, i + 1]
			result.add_child(pieces[i])
	result.name = String(n2.name)
	var sm := _n("SelectionManager")
	if sm and sm.has_method("is_selected") and sm.is_selected(n2):
		sm.deselect(n2)
	var swap := func(a: Node, b: Node) -> void:
		if is_instance_valid(a) and a.get_parent() == parent:
			var i0 := a.get_index()
			parent.remove_child(a)
			parent.add_child(b)
			parent.move_child(b, i0)
			b.owner = parent if "artboard_size" in parent else parent.owner
			for ch in b.get_children():
				ch.owner = b.owner
	swap.call(n2, result)
	_record("Expandir efectos de forma",
		func() -> void: swap.call(n2, result),
		func() -> void: swap.call(result, n2),
		false)
	return result

## Trazo de pincel: cada eje resultante pasa a ser un trazo de pincel normal
## (mismo estilo, grosor, presión y efectos de apariencia).
func _expand_line_fx(line: Line2D, parent: Node) -> Node2D:
	var axes: Array = _BrushRA.fx_axes(line)
	var keep_fx: Array = []
	for fx in line.get_meta("effects", []):
		if not (fx is Dictionary and _PathFxA.is_shape_fx(String(fx.get("type", "")))):
			keep_fx.append((fx as Dictionary).duplicate(true))
	var pieces: Array = []
	for a in axes:
		var l2 := line.duplicate() as Line2D
		for m in ["_pfx_axes", "_pfx_axes_key", "_vo_local_bounds"]:
			if l2.has_meta(m):
				l2.remove_meta(m)
		l2.points = a
		if keep_fx.is_empty():
			l2.remove_meta("effects")
		else:
			l2.set_meta("effects", keep_fx.duplicate(true))
		pieces.append(l2)
	if pieces.is_empty():
		return null
	var result: Node2D
	if pieces.size() == 1:
		result = pieces[0]
	else:
		result = Node2D.new()
		result.set_meta("shape_type", "group")
		result.transform = line.transform
		for i in pieces.size():
			var pc: Line2D = pieces[i]
			pc.transform = Transform2D.IDENTITY
			pc.name = "%s %d" % [line.name, i + 1]
			result.add_child(pc)
	result.name = String(line.name)
	var sm := _n("SelectionManager")
	if sm and sm.has_method("is_selected") and sm.is_selected(line):
		sm.deselect(line)
	var TF = load("res://script_gdscript/text/text_fx.gd")
	var swap := func(a: Node, b: Node) -> void:
		if is_instance_valid(a) and a.get_parent() == parent:
			var i0 := a.get_index()
			parent.remove_child(a)
			parent.add_child(b)
			parent.move_child(b, i0)
			b.owner = parent if "artboard_size" in parent else parent.owner
			for ch in b.get_children():
				if ch is Line2D:
					ch.owner = b.owner
					TF.sync(ch)
			if b is Line2D:
				TF.sync(b)
	swap.call(line, result)
	_record("Expandir efectos de forma",
		func() -> void: swap.call(line, result),
		func() -> void: swap.call(result, line),
		false)
	return result


## Grupo: todo lo que contiene pasa a ser su forma resultante (con los efectos
## del grupo ya aplicados) y el grupo se queda sin efectos de forma.
func _expand_group_fx(g: Node2D) -> Node2D:
	# caja de referencia fija durante toda la operación (no cambia al ir
	# sustituyendo piezas)
	_PathFxA.group_ref(g)
	var leaves: Array = []
	_collect_fx_leaves(g, leaves)
	begin("Expandir efectos de forma")
	for leaf in leaves:
		if is_instance_valid(leaf):
			expand_shape_fx(leaf)
	var keep: Array = []
	for fx in g.get_meta("effects", []):
		if not (fx is Dictionary and _PathFxA.is_shape_fx(String(fx.get("type", "")))):
			keep.append(fx)
	set_prop(g, "effects", keep)
	end()
	return g

func _collect_fx_leaves(n: Node, out: Array) -> void:
	for c in n.get_children():
		if not (c is Node2D) or c.has_meta(&"_vectopen_internal"):
			continue
		if _PathFxA.is_group(c):
			_PathFxA.group_ref(c)
			_collect_fx_leaves(c, out)
		elif node_has_shape_fx(c):
			out.append(c)

## Texto: las letras deformadas pasan a ser trazados (cada letra con sus huecos
## y el color de su tramo), en un grupo con el nombre del texto.
func _expand_text_fx(t: Node2D, parent: Node) -> Node2D:
	var tf = t.get_node_or_null("TextFx")
	if tf == null:
		load("res://script_gdscript/text/text_fx.gd").sync(t)
		tf = t.get_node_or_null("TextFx")
	var geo = tf._geom() if tf else null
	if geo == null or not geo.has_method("glyph_shapes"):
		return null
	var runs: Array = geo._effective_runs()
	var base_col: Color = t.get_meta("text_color") if t.has_meta("text_color") and t.get_meta("text_color") is Color else Color.BLACK
	var keep_fx: Array = []
	for fx in t.get_meta("effects", []):
		if not (fx is Dictionary and _PathFxA.is_shape_fx(String(fx.get("type", "")))):
			keep_fx.append((fx as Dictionary).duplicate(true))
	var result := Node2D.new()
	result.set_meta("shape_type", "group")
	result.transform = t.transform
	result.name = String(t.name)
	var i := 0
	for gl in geo.glyph_shapes():
		var col := base_col
		var ri: int = gl["run"]
		if ri >= 0 and ri < runs.size() and runs[ri] is Dictionary and runs[ri].has("color"):
			col = runs[ri]["color"]
		for o in gl["outers"]:
			var path := VectorPath.new()
			var cv := Curve2D.new()
			for p in o:
				cv.add_point(p)
			path.curve = cv
			path.closed = true
			var subs: Array[Curve2D] = []
			for h in gl["holes"]:
				if Geometry2D.is_point_in_polygon((h as PackedVector2Array)[0], o):
					var hc := Curve2D.new()
					for p in h:
						hc.add_point(p)
					subs.append(hc)
			path.subpaths = subs
			path.fill_color = col
			path.stroke_width = 0.0
			path.effects = keep_fx.duplicate(true)
			i += 1
			path.name = "%s %d" % [t.name, i]
			result.add_child(path)
	if result.get_child_count() == 0:
		result.free()
		return null
	var sm := _n("SelectionManager")
	if sm and sm.has_method("is_selected") and sm.is_selected(t):
		sm.deselect(t)
	var swap := func(a: Node, b: Node) -> void:
		if is_instance_valid(a) and a.get_parent() == parent:
			var i0 := a.get_index()
			parent.remove_child(a)
			parent.add_child(b)
			parent.move_child(b, i0)
			b.owner = parent if "artboard_size" in parent else parent.owner
			for ch in b.get_children():
				if ch is Node2D and not ch.has_meta(&"_vectopen_internal"):
					ch.owner = b.owner
	swap.call(t, result)
	_record("Expandir efectos de forma",
		func() -> void: swap.call(t, result),
		func() -> void: swap.call(result, t),
		false)
	return result

# ── IMPRESIÓN (print_service.gd) ─────────────────────────────────────────────
const _PrintS = preload("res://script_gdscript/system/print_service.gd")

func print_dialog() -> Window:
	return load("res://script_gdscript/ui/print_dialog.gd").open(_host.get_tree() if _host else Engine.get_main_loop())

func printers() -> Dictionary:
	return _PrintS.printers()

## Usar con await (los efectos, filtros y 3D se dibujan antes de imprimir).
func print_pages(printer_name: String, settings: Dictionary = {}) -> Dictionary:
	var mgr := ArtboardManager.find(_host.get_tree()) if _host else null
	var all_p: Array = mgr.all_artboards() if mgr else []
	var cur: Node = mgr.active_artboard if mgr else null
	var pages := _PrintS.pick_pages(all_p, cur, settings)
	return _PrintS.print_document(pages, printer_name, settings, await _PrintS.prepare(pages))


# ── EDICIÓN DE TRAZADOS (path_cut.gd) ────────────────────────────────────────
const _PathCut = preload("res://script_gdscript/shapes/path_cut.gd")

## Sustituye `removed` por `added` (mismo padre y sitio que cada original)
## en UN paso de deshacer. `added` = [[original, [nodos nuevos]]…].
func _replace_pieces(pairs: Array, action: String) -> Array:
	var sm := _n("SelectionManager")
	var swap := func(forward: bool) -> void:
		for pr in pairs:
			var src: Node = pr[0]
			var news: Array = pr[1]
			var parent: Node = pr[2]
			if not is_instance_valid(parent):
				continue
			if forward:
				if is_instance_valid(src) and src.get_parent() == parent:
					var i0 := src.get_index()
					if sm and sm.has_method("is_selected") and sm.is_selected(src):
						sm.deselect(src)
					parent.remove_child(src)
					for k in news.size():
						var nn: Node = news[k]
						if nn.get_parent() == null:
							parent.add_child(nn)
							parent.move_child(nn, mini(i0 + k, parent.get_child_count() - 1))
							nn.owner = parent if "artboard_size" in parent else parent.owner
							for ch in nn.get_children():
								ch.owner = nn.owner
			else:
				var at := -1
				for nn in news:
					if is_instance_valid(nn) and nn.get_parent() == parent:
						if at < 0:
							at = nn.get_index()
						if sm and sm.has_method("is_selected") and sm.is_selected(nn):
							sm.deselect(nn)
						parent.remove_child(nn)
				if is_instance_valid(src) and src.get_parent() == null:
					parent.add_child(src)
					if at >= 0:
						parent.move_child(src, mini(at, parent.get_child_count() - 1))
	swap.call(true)
	_record(action, func() -> void: swap.call(true), func() -> void: swap.call(false), false)
	var out: Array = []
	for pr in pairs:
		out.append_array(pr[1])
	return out

func _pieces_to_nodes(src: Node2D, pieces: Array) -> Array:
	var news: Array = []
	for pc in pieces:
		var nn := _PathCut.make_piece(src, pc[0], bool(pc[1]))
		news.append(nn)
	for i in news.size():
		(news[i] as Node).name = "%s %d" % [src.name, i + 1] if news.size() > 1 else String(src.name)
	return news

func knife(nodes: Array, line_global: PackedVector2Array) -> Array:
	var pairs: Array = []
	for n in nodes:
		if not _PathCut.editable(n):
			continue
		var pcs: Array = _PathCut.knife_pieces(n, line_global)
		if pcs.size() >= 2:
			pairs.append([n, _pieces_to_nodes(n, pcs), n.get_parent()])
	return _replace_pieces(pairs, "Cuchillo") if not pairs.is_empty() else []

func erase_vector(nodes: Array, stroke_global: PackedVector2Array, width: float) -> Array:
	var pairs: Array = []
	for n in nodes:
		if not _PathCut.editable(n):
			continue
		var pcs = _PathCut.erase_pieces(n, stroke_global, width)
		if pcs == null:
			continue
		pairs.append([n, _pieces_to_nodes(n, pcs), n.get_parent()])
	return _replace_pieces(pairs, "Borrador vectorial") if not pairs.is_empty() else []

func scissors(node: Node, at_global: Vector2, tol: float = 6.0) -> Array:
	if not _PathCut.editable(node):
		return []
	var pcs: Array = _PathCut.scissor_pieces(node, at_global, tol)
	if pcs.is_empty():
		return []
	return _replace_pieces([[node, _pieces_to_nodes(node, pcs), node.get_parent()]], "Tijeras")

# ── RECORTE Y UNIÓN INTELIGENTE (shapes/paths/) ──────────────────────────────
const _Trim = preload("res://script_gdscript/shapes/paths/path_trim.gd")
const _Joining = preload("res://script_gdscript/shapes/paths/path_joining.gd")
const _Geometry = preload("res://script_gdscript/shapes/paths/path_geometry.gd")

## Trazados y figuras de la página que se pueden recortar (también en grupos).
func page_paths(ab: Node = null) -> Array:
	var out: Array = []
	var stack: Array = [ab if ab else artboard()]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n == null:
			continue
		for c in n.get_children():
			if not (c is CanvasItem) or not (c as CanvasItem).visible or bool(c.get_meta("locked", false)) \
					or c.has_meta(&"_vectopen_internal"):
				continue
			if _PathCut.editable(c):
				out.append(c)
			elif String(c.get_meta("shape_type", "")) == "group":
				stack.append(c)
	return out

## Aplica un recorte ya decidido (path_trim.gd). Devuelve los objetos nuevos.
func apply_trim(pairs: Array, action: String = "Recorte inteligente") -> Array:
	return _replace_pieces(pairs, action) if not pairs.is_empty() else []

## Quita de `node` el tramo entre cruces más cercano a `at_global`.
func trim_section(node: Node, at_global: Vector2, others: Variant = [], join: bool = true) -> Array:
	if not _PathCut.editable(node):
		return []
	var list := _as_list(others)
	var pool: Array = _Trim.pool_of(list if not list.is_empty() else page_paths())
	var best: Dictionary = {}
	var hit: Dictionary = {}
	for st in pool:
		if st["node"] == node:
			var c: Dictionary = _Trim.X.closest(st, at_global)
			if hit.is_empty() or c["d"] < hit["d"]:
				hit = c
				best = st
	if best.is_empty():
		return []
	var secs: Array = _Trim.sections(best, _Trim.cuts(best, pool))
	return apply_trim(_Trim.without([[best, secs, [_Trim.section_at(best, secs, hit["s"])]]], pool, join))

## Quita todos los tramos que toca la línea `line_global`.
func trim_stroke(nodes: Variant, line_global: PackedVector2Array, join: bool = true) -> Array:
	var pool: Array = _Trim.pool_of(_as_list(nodes))
	return apply_trim(_Trim.without(_Trim.touched_by(line_global, pool), pool, join))

## Quita las puntas sueltas que asoman tras los cruces de `nodes`. Cuántas.
func trim_ends(nodes: Variant, join: bool = true) -> int:
	var pool: Array = _Trim.pool_of(_as_list(nodes))
	var picks: Array = []
	var total := 0
	for st in pool:
		var secs: Array = _Trim.sections(st, _Trim.cuts(st, pool))
		var gone: Array = _Trim.tails(st, secs, pool)
		total += gone.size()
		picks.append([st, secs, gone])
	if total > 0:
		var news := apply_trim(_Trim.without(picks, pool, join), "Limpiar puntas sueltas")
		if not news.is_empty():
			select(news)
	return total

## Engancha `path` (recién dibujado) a los trazados que cruza y quita lo que
## sobra (path_joining.gd). Devuelve el resultado, o `path` si no había nada.
func join_path(path: Node2D, nodes: Variant = [], options: Dictionary = {}) -> Node2D:
	if not _PathCut.editable(path) or path.get_parent() == null:
		return path
	var list := _as_list(nodes)
	if list.is_empty():
		list = page_paths().filter(func(n: Node) -> bool: return n.get_parent() == path.get_parent())
	var todo: Dictionary = _Joining.plan(path, list, options)
	if todo.is_empty():
		return path
	var pairs: Array = _Trim.rebuild(todo["touched"], todo)
	var news := apply_trim(pairs, "Unión inteligente")
	if news.is_empty():
		return path
	# el que lleva el trazo nuevo: el que no estaba en el sitio de otro, o el unido
	var out: Node2D = news[0]
	for pr in pairs:
		if is_same(pr[0], path) and not (pr[1] as Array).is_empty():
			out = pr[1][0]
	select([out])
	return out

## DESPLAZAR (path_offset.gd): un trazado nuevo e independiente, a `distance`
## px de cada objeto (negativo: hacia dentro). options: join, miter, side, cap,
## reverse (ver PathGeometry.offset_of) y replace (quita el original).
## Devuelve los nuevos; los que desaparecen al encoger no salen.
func offset_path(nodes: Variant, distance: float, options: Dictionary = {}) -> Array:
	var made: Array = []
	for n in _as_list(nodes):
		if _PathCut.editable(n) and n.get_parent() != null:
			var nn := _Geometry.offset_node(n, distance, options)
			if nn != null:
				nn.name = tr("%s · desplazado") % n.name
				made.append([n, nn, n.get_parent()])
	if made.is_empty():
		return []
	var news: Array = made.map(func(m: Array) -> Node2D: return m[1])
	if bool(options.get("replace", false)):
		_replace_pieces(made.map(func(m: Array) -> Array: return [m[0], [m[1]], m[2]]), "Desplazar trazado")
	else:
		# el que crece tapa al original: va detrás; el que encoge, delante
		var sm := _n("SelectionManager")
		var put := func(on: bool) -> void:
			for m in made:
				if on and m[1].get_parent() == null and is_instance_valid(m[2]):
					m[2].add_child(m[1])
					var at: int = m[0].get_index() if is_instance_valid(m[0]) and m[0].get_parent() == m[2] else -1
					if at >= 0:
						m[2].move_child(m[1], at if distance > 0.0 and _PathCut.is_closed(m[0]) else at + 1)
					m[1].owner = m[2] if "artboard_size" in m[2] else m[2].owner
				elif not on and is_instance_valid(m[1]) and m[1].get_parent() == m[2]:
					if sm and sm.is_selected(m[1]):
						sm.deselect(m[1])
					m[2].remove_child(m[1])
		put.call(true)
		_record("Desplazar trazado", func() -> void: put.call(true), func() -> void: put.call(false), false)
	select(news)
	return news

func outline_stroke(node: Node) -> Node2D:
	if not _PathCut.editable(node):
		return null
	var n2 := node as Node2D
	var rings: Array = _PathCut.outline_pieces(n2)
	if rings.is_empty():
		return null
	var parent := n2.get_parent() as Node2D
	var inv := parent.global_transform.affine_inverse() if parent else Transform2D.IDENTITY
	var outlines: Array = []
	for ring in rings:
		var path := _PathCut.make_piece(n2, ring[0], true)
		path.fill_color = n2.get("stroke_color")
		path.stroke_width = 0.0
		if "fill_gradient" in path:
			path.set("fill_gradient", null)
		var subs: Array[Curve2D] = []
		for hi in range(1, (ring as Array).size()):
			var hc := Curve2D.new()
			for p in (inv * (ring[hi] as PackedVector2Array)):
				hc.add_point(p - path.position)
			subs.append(hc)
		if not subs.is_empty() and "subpaths" in path:
			path.subpaths = subs
		path.name = "%s · trazo" % n2.name
		outlines.append(path)
	var news: Array = []
	var has_fill: bool = "fill_color" in n2 and (n2.get("fill_color") as Color).a > 0.0 and _PathCut.is_closed(n2)
	if has_fill:
		var fill_pieces: Array = []
		for poly in _PathCut.global_polys(n2):
			fill_pieces.append([poly, true])
		for fp in _pieces_to_nodes(n2, fill_pieces):
			(fp as VectorPath).stroke_width = 0.0
			news.append(fp)
	news.append_array(outlines)
	var result: Node2D
	if news.size() == 1:
		result = news[0]
	else:
		result = Node2D.new()
		result.set_meta("shape_type", "group")
		result.name = String(n2.name)
		for nn in news:
			result.add_child(nn)
	_replace_pieces([[n2, [result], parent]], "Contornear trazo")
	return result


# ── VECTOR → 3D (extrude3d.gd) ───────────────────────────────────────────────
## Convierte una figura, trazado o GRUPO en un modelo 3D real (extrusión con
## bisel): cada pieza conserva su color (relleno y trazo). Sustituye al
## original en el mismo sitio; un Ctrl+Z lo devuelve. params: {depth, bevel,
## material ("matte" | "glossy" | "metal" | "plastic"), rotation: Vector3}.
## Devuelve el VectorModel3D o null.
func to_3d(node: Node, params: Dictionary = {}) -> Node2D:
	if not is_instance_valid(node) or not (node is Node2D) or not (node.get_parent() is Node2D):
		error("to_3d: hace falta una figura, un trazado o un grupo del lienzo")
		return null
	var n2 := node as Node2D
	var parent := n2.get_parent() as Node2D
	var X = load("res://script_gdscript/shapes/extrude3d.gd")
	var pieces: Array = X.pieces_of(n2, parent)
	if pieces.is_empty():
		error("to_3d: «%s» no tiene relleno ni trazo que extruir" % n2.name)
		return null
	var bb := Rect2()
	var first := true
	for pc in pieces:
		for r in pc["rings"]:
			for q in (r as PackedVector2Array):
				if first:
					bb = Rect2(q, Vector2.ZERO)
					first = false
				else:
					bb = bb.expand(q)
	var c := bb.get_center()
	for pc in pieces:
		var moved: Array = []
		for r in pc["rings"]:
			var t := PackedVector2Array(r)
			for i in t.size():
				t[i] -= c
			moved.append(t)
		pc["rings"] = moved
	var side := maxf(bb.size.x, bb.size.y)
	var m = load("res://script_gdscript/shapes/VectorModel3D.gd").new()
	m.name = "%s 3D" % n2.name
	m.size = Vector2(maxf(48.0, bb.size.x * 1.35), maxf(48.0, bb.size.y * 1.35))
	m.position = c
	if "doc_position" in m:
		m.doc_position = DVec2.from_v2(c)
	var depth := float(params.get("depth", clampf(side * 0.12, 4.0, 400.0)))
	var bevel := float(params.get("bevel", depth * 0.12))
	m.light_preset = "Gráfico"
	m.light_rotation = Vector3(-42.0, -35.0, 0.0)   # luz de arriba a la izquierda (la sombra cae abajo a la derecha)
	m.fit_on_build = true
	m.mode3d = String(params.get("mode", "extrude"))
	# el giro ANTES de construir: el encuadre inicial lo tiene en cuenta
	m.model_rotation = params.get("rotation", Vector3(-18.0, 26.0, 0.0))
	m.set_extrude(pieces, depth, bevel, String(params.get("material", "glossy")))
	# NO DESTRUCTIVO: el dibujo original se guarda DENTRO del modelo (oculto);
	# «Editar forma» lo enseña y el 3D se rehace desde él.
	var idx := n2.get_index()
	var gxf := n2.global_transform
	var sm := _n("SelectionManager")
	var put := func() -> void:
		if sm and sm.has_method("is_selected") and sm.is_selected(n2):
			sm.deselect(n2)
		parent.add_child(m)
		parent.move_child(m, mini(idx, parent.get_child_count() - 1))
		m.owner = parent if "artboard_size" in parent else parent.owner
		n2.get_parent().remove_child(n2)
		m.add_child(n2)
		n2.global_transform = gxf
		n2.owner = m.owner
		m.set_source(n2)
	var take := func() -> void:
		if sm and sm.has_method("is_selected") and sm.is_selected(m):
			sm.deselect(m)
		if n2.get_parent():
			n2.get_parent().remove_child(n2)
		parent.add_child(n2)
		parent.move_child(n2, mini(idx, parent.get_child_count() - 1))
		n2.global_transform = gxf
		n2.visible = true
		n2.modulate.a = 1.0
		if n2.has_meta(&"source_2d"):
			n2.remove_meta(&"source_2d")
		if m.get_parent():
			m.get_parent().remove_child(m)
	put.call()
	_record("Convertir en 3D", put, take, false)
	if sm and sm.has_method("select"):
		sm.select(m)
	return m

## «Volver a 2D»: saca el dibujo original del modelo (tal cual, editable) y
## quita el modelo. Un Ctrl+Z lo devuelve.
func release_3d(model: Node) -> Node2D:
	if not is_instance_valid(model) or not model.has_method("source_2d") or model.source_2d() == null:
		error("release_3d: el modelo no guarda su dibujo 2D")
		return null
	if model.editing_source:
		model.set_editing(false)
	var src: Node2D = model.source_2d()
	var parent: Node = model.get_parent()
	var idx: int = model.get_index()
	var gxf := src.global_transform
	var sm := _n("SelectionManager")
	var out := func() -> void:
		if sm and sm.has_method("is_selected") and sm.is_selected(model):
			sm.deselect(model)
		src.get_parent().remove_child(src)
		parent.add_child(src)
		parent.move_child(src, mini(idx, parent.get_child_count() - 1))
		src.global_transform = gxf
		src.visible = true
		src.modulate.a = 1.0
		src.owner = parent if "artboard_size" in parent else parent.owner
		parent.remove_child(model)
	var back := func() -> void:
		if sm and sm.has_method("is_selected") and sm.is_selected(src):
			sm.deselect(src)
		parent.add_child(model)
		parent.move_child(model, mini(idx, parent.get_child_count() - 1))
		src.get_parent().remove_child(src)
		model.add_child(src)
		src.global_transform = gxf
		model.set_source(src)
	out.call()
	_record("Volver a 2D", out, back, false)
	if sm and sm.has_method("select"):
		sm.select(src)
	return src

## Editar el dibujo 2D de un modelo 3D en vivo (true) o terminar (false).
func edit_3d_source(model: Node, on: bool = true) -> bool:
	if not is_instance_valid(model) or not model.has_method("set_editing") or model.source_2d() == null:
		return false
	model.set_editing(on)
	var sm := _n("SelectionManager")
	if sm and sm.has_method("select"):
		sm.select(model.source_2d() if on else model)
	return true

## MANIQUÍ 3D de personaje (como Clip Studio): una figura articulada de
## referencia en la página activa. pose: "stand", "walk", "run", "sit",
## "wave", "think", "jump", "hero", "tpose". Devuelve el modelo.
func add_mannequin(pos: Vector2 = Vector2.INF, pose: String = "stand", height_px: float = 420.0) -> Node2D:
	var ab: Node2D = artboard()
	if ab == null:
		error("add_mannequin: no hay página activa")
		return null
	var M = load("res://script_gdscript/shapes/mannequin3d.gd")
	var m = load("res://script_gdscript/shapes/VectorModel3D.gd").new()
	m.size = Vector2(height_px * 0.75, height_px)
	var parent: Node2D = ab.get_node_or_null("VectorDrawingLayer") if ab.get_node_or_null("VectorDrawingLayer") else ab
	m.name = NameUtils.unique_child_name(parent, "Maniquí")
	var at: Vector2 = pos if pos != Vector2.INF else (ab.get("artboard_size") * 0.5 if "artboard_size" in ab else Vector2(400, 300))
	m.position = at
	if "doc_position" in m:
		m.doc_position = DVec2.from_v2(at)
	m.light_preset = "Estudio"
	m.camera_distance = 3.2
	var d: Dictionary = M.default_data()
	d["pose"] = M.pose_copy(pose)
	m.set_mannequin(d)
	m.model_rotation = Vector3(0, 20, 0)
	var sm := _n("SelectionManager")
	var put := func() -> void:
		parent.add_child(m)
		m.owner = parent if "artboard_size" in parent else parent.owner
	var take := func() -> void:
		if sm and sm.has_method("is_selected") and sm.is_selected(m):
			sm.deselect(m)
		if m.get_parent():
			m.get_parent().remove_child(m)
	put.call()
	_record("Añadir maniquí", put, take, false)
	if sm and sm.has_method("select"):
		sm.select(m)
	return m

## FIGURA 3D BÁSICA: "cube", "sphere", "cylinder", "cone", "pyramid", "torus",
## "capsule" o "prism", en `pos` (centro de la página si se omite), con su
## color y material (matte · glossy · metal · plastic). Con deshacer.
func add_primitive(kind: String, pos: Vector2 = Vector2.INF, side_px: float = 260.0, color: Color = Color(0.27, 0.55, 0.95), material: String = "glossy") -> Node2D:
	var M3 = load("res://script_gdscript/shapes/VectorModel3D.gd")
	if not (kind in M3.PRIMITIVES):
		error("add_primitive: tipo desconocido «%s». Usa %s" % [kind, str(M3.PRIMITIVES)])
		return null
	var ab: Node2D = artboard()
	if ab == null:
		error("add_primitive: no hay página activa")
		return null
	var m = M3.new()
	m.size = Vector2(side_px, side_px)
	var parent: Node2D = ab.get_node_or_null("VectorDrawingLayer") if ab.get_node_or_null("VectorDrawingLayer") else ab
	m.name = NameUtils.unique_child_name(parent, {"cube": "Cubo", "sphere": "Esfera", "cylinder": "Cilindro", "cone": "Cono", "pyramid": "Pirámide",
		"torus": "Toro", "capsule": "Cápsula", "prism": "Prisma"}.get(kind, "Figura 3D"))
	var at: Vector2 = pos if pos != Vector2.INF else (ab.get("artboard_size") * 0.5 if "artboard_size" in ab else Vector2(400, 300))
	m.position = at
	if "doc_position" in m:
		m.doc_position = DVec2.from_v2(at)
	m.light_preset = "Estudio"
	m.extrude_material = material
	m.prim_color = color
	m.prim_kind = kind
	m.model_rotation = Vector3(22.0, 32.0, 0.0) if kind in ["cube", "pyramid", "prism"] else Vector3(20.0, 0.0, 0.0)
	var sm := _n("SelectionManager")
	var put := func() -> void:
		parent.add_child(m)
		m.owner = parent if "artboard_size" in parent else parent.owner
	var take := func() -> void:
		if sm and sm.has_method("is_selected") and sm.is_selected(m):
			sm.deselect(m)
		if m.get_parent():
			m.get_parent().remove_child(m)
	put.call()
	_record("Añadir %s" % m.name, put, take, false)
	if sm and sm.has_method("select"):
		sm.select(m)
	return m

## Pose del maniquí (con deshacer).
func set_mannequin_pose(model: Node, pose: String) -> bool:
	if not is_instance_valid(model) or not model.has_method("is_mannequin") or not model.is_mannequin():
		return false
	var M = load("res://script_gdscript/shapes/mannequin3d.gd")
	var before: Dictionary = (model.mannequin as Dictionary).duplicate(true)
	var after: Dictionary = before.duplicate(true)
	after["pose"] = M.pose_copy(pose)
	model.set_mannequin(after)
	_record("Pose del maniquí", func() -> void: model.set_mannequin(after), func() -> void: model.set_mannequin(before), false)
	return true

## Exporta un modelo 3D a .glb (con materiales) o .obj (solo geometría).
func export_3d(model: Node, path: String) -> bool:
	if not is_instance_valid(model) or not model.has_method("export_mesh"):
		error("export_3d: el objeto no es un modelo 3D")
		return false
	return model.export_mesh(path)

## CONTORNOS del modelo 3D como trazados Bézier: un grupo con la silueta y las
## líneas que se ven desde su cámara, encima del modelo. opts: detail (0..1,
## cantos y pliegues), silhouette (relleno), width (px), color, fill.
func trace_3d(model: Node, opts: Dictionary = {}) -> Node2D:
	if not is_instance_valid(model) or not model is VectorModel3D or model.get_parent() == null:
		error("trace_3d: el objeto no es un modelo 3D")
		return null
	var g: Node2D = load("res://script_gdscript/shapes/model_trace.gd").to_vectors(model, opts)
	if g == null:
		error("trace_3d: no hay nada que dibujar desde esta cámara")
		return null
	var parent := model.get_parent()
	g.name = NameUtils.unique_child_name(parent, String(g.name))
	var sm := _n("SelectionManager")
	var put := func() -> void:
		parent.add_child(g)
		if is_instance_valid(model) and model.get_parent() == parent:
			parent.move_child(g, model.get_index() + 1)
		g.owner = model.owner
		for c in g.get_children():
			c.owner = g.owner
		_host.get_tree().call_group(&"_vectopen_layers_panel", "structure_changed")
	var take := func() -> void:
		if sm and sm.is_selected(g):
			sm.deselect(g)
		if g.get_parent():
			g.get_parent().remove_child(g)
		_host.get_tree().call_group(&"_vectopen_layers_panel", "structure_changed")
	put.call()
	_record("Contornos a vector", put, take, false)
	if sm and sm.has_method("select"):
		sm.select(g)
	return g

# ── RECOLOREAR ILUSTRACIÓN (recolor.gd) ──────────────────────────────────────
const _Recolor = preload("res://script_gdscript/shapes/recolor.gd")

func artwork_colors(nodes: Array) -> Array:
	return _Recolor.colors(nodes)

## Paleta calculada: kind = analogous, complementary, split, triadic, tetradic,
## mono, golden o cosine. El primer color es `base`.
func make_palette(kind: String, base: Color, count: int = 5, variant: int = 0) -> Array[Color]:
	return _Palettes.make(kind, base, count, variant)

const _Palettes = preload("res://script_gdscript/shapes/palettes.gd")

func recolor(nodes: Array, mapping: Dictionary = {}, adjust: Dictionary = {}) -> int:
	var norm := {}
	for k in mapping:
		var key := String(k) if k is String else (k as Color).to_html(false)
		norm[key.trim_prefix("#").to_lower()] = mapping[k] if mapping[k] is Color else Color(String(mapping[k]))
	var changes: Array = _Recolor.plan(nodes, norm, adjust)
	if changes.is_empty():
		return 0
	begin("Recolorear ilustración")
	for ch in changes:
		var n: Node = ch[0]
		var prop: String = ch[1]
		if prop == "@text_color":
			var before = n.get_meta("text_color")
			var after: Color = ch[2]
			var apply_tc := func(c: Color) -> void:
				if is_instance_valid(n):
					n.set_meta("text_color", c)
					var ic := _n("InspectorCore")
					if ic and ic.has_method("_write"):
						ic._write(n, "text_color", c)
			apply_tc.call(after)
			_record("text_color", func() -> void: apply_tc.call(after), func() -> void: apply_tc.call(before), true)
		else:
			set_prop(n, prop, ch[2])
	end()
	return changes.size()


# ── SECTORES DE EXPORTACIÓN (export_slices.gd) ───────────────────────────────
const _Slices = preload("res://script_gdscript/system/export_slices.gd")

func add_slice(rect: Rect2, slice_name: String = "Sector") -> Node2D:
	var r := VectorRectangle.new()
	r.name = slice_name
	r.size = rect.size
	r.position = rect.get_center()
	r.fill_color = Color(0.95, 0.3, 0.55, 0.06)
	r.stroke_color = Color(0.95, 0.3, 0.55, 0.9)
	r.stroke_width = 1.0
	r.stroke_style = 1
	r.set_meta(_Slices.META, true)
	r.visibility_layer = 2   # solo el editor lo dibuja (como las guías)
	return add(r)

## Usar con await. Lo mismo que «Exportar sectores…» del menú.
func export_slices(dir: String, formats: Array = ["png"], scales: Array = [1.0, 2.0]) -> Array:
	var ab := artboard()
	if ab == null:
		error("export_slices: no hay página activa")
		return []
	return await _Slices.export_full(ab, ProjectSettings.globalize_path(dir) if dir.begins_with("user://") or dir.begins_with("res://") else dir, formats, scales)
