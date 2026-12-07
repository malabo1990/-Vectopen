# Vectopen — Rediseño elegante de UI (Septiembre 2026)

> Documento vivo. Versión: 1.0
> Relacionado: `docs/es/guides/PANEL_DE_CAPAS_PROFESIONAL.md`,
> `docs/es/guides/MEJORAS_UI_Y_SISTEMAS_2026.md`,
> `script_gdscript/system/ThemeManager.gd`

Pasada de estilo "Apple / Figma / Sketch" sobre el panel de capas y la barra de
herramientas: superficies blancas sin marco ni sombra, chips de botón, iconos
teñibles y estados claros. Todo el color sale de los tokens de `ThemeManager`
(sin blancos/negros fijos), así que el modo oscuro se hereda solo.

---

## 1. Panel de capas (`script_gdscript/ui/layers_system.gd`, `Layertree.gd`)

### Contenedor
- `_aplicar_tema_panel()`: stylebox del `Panel` = `PANEL_SURFACE`, radio 14,
  **sin borde, sin sombra**, márgenes internos 16/14. Separación del `VBox` 10px
  para que el título "LAYERS", el buscador, la barra de botones y el árbol
  respiren.
- Título: `TEXT_SECONDARY`, 12px, sin stylebox propio (marco invisible).
- Se rehace en `theme_changed` (`_on_theme_changed`).

### Buscador de capas
- `LineEdit` `SearchLayers` (en el `.tscn`, entre el título y la barra).
- Estilo `_btn_sb(INPUT_BG, INPUT_BORDER)` normal / `_btn_sb(INPUT_BG, ACCENT)`
  al foco; `text_changed` → `actualizar_filtro_busqueda()` (soporta
  `is:oculto`, `is:grupo`).

### Barra de botones (`ButtonsBar`)
- Cada icono va **dentro de un chip** gris claro redondeado (`_chip_sb`,
  radio 7, sin borde): se ve al pasar el ratón y al pulsar.
- `custom_minimum_size = 28×28`, separación 6.

### Colores del árbol (`Layertree.gd`)
- **Líneas de jerarquía casi blancas**: `relationship_line_color`,
  `parent_hl_line_color`, `children_hl_line_color` = `Color(0.87, 0.87, 0.90)`.
  Sin línea azul de rama (confundía con la selección).
- **Fila seleccionada**: relleno `ACCENT_SOFT` + borde `ACCENT` (nunca negro).
- **Hover**: verde `AFFIRMATIVE` al 20%.
- Espaciado más justo: `v_separation` 3, `indent_size` 15, líneas de 1px.
- `drop_position_color` = azul sólido (marca de inserción del drag & drop).

### Botones de fila (ojo / candado / máscara)
- **Todas** las filas llevan los 3 botones en columnas fijas (1 ojo, 2 candado,
  3 máscara).
- Color unificado: **ENGAGED = negro** (`PANEL_TEXT`), **DEFECTO/OFF = gris casi
  blanco** `(0.87, 0.87, 0.90)`.
  - Ojo: visible → negro, oculto → gris.
  - Candado: cerrado (bloqueado) → negro, abierto → gris.
  - Máscara: activa → negro, inactiva → gris.
- **Iconos blancos** (`_icon_blanco`): los SVG del proyecto son negros y
  `set_button_color` **multiplica** (modulate) — un negro no se puede aclarar.
  Se reconvierten a blanco (mismo alfa) para poder teñirlos a cualquier tono.
- La máscara usa **iconos distintos** para OFF vs ON, no solo un cambio de color:
  - ON = `res://icon/UI/exclude.svg` (dos formas solapadas = recorte)
  - OFF = `res://icon/UI/frame-alt-empty.svg` (marco vacío)

---

## 2. Máscara de recorte tipo *stencil* (grupos y texto)

**Problema**: en Godot 4, `clip_children` recorta los descendientes a la forma
que **dibuja el propio nodo**. Una figura funciona; un grupo (`Node2D` pelado) o
un texto (`Node2D` + `WorldTextLabel` "DisplayLabel") no dibujan nada → el
recorte queda vacío y los hijos desaparecen. Por eso "el texto no podía
enmascarar a sus hijos".

**Solución** (Illustrator / Affinity): la figura/letras de arriba recortan al
resto. Sin nodo auxiliar nuevo — se reparenta el contenido **bajo** el
nodo-máscara y se pone `clip_children = CLIP_CHILDREN_ONLY` en éste.

- `_es_contenedor_sin_cuerpo(n)` — decide la ruta (figura con cuerpo vs grupo/texto).
- `_nodo_mascara_de(c)` — grupo: último hijo-figura (Z más alto); texto: hijo
  `DisplayLabel`.
- `_activar_mascara(item, c)` / `_desactivar_mascara(item, c)` — reparent + undo
  con `_accion_undo("Máscara de recorte", do_fn, undo_fn)` (mismo patrón que
  `_agrupar_seleccion`). Metadatos `clip_mask` / `clip_mask_target`.
- `_desagrupar()` desactiva la máscara antes de desagrupar.

### Serializador (`scripts/canvas/canvas_serializer.gd`)
- **Bug latente corregido**: `_serialize_element()` hacía `return` por cada tipo
  de figura/texto **sin serializar los hijos** → las figuras anidadas se perdían
  al guardar. Ahora `base["children"]` para todos los tipos; `_apply_transform()`
  reconstruye recursivamente.
- `_add_visual_state` guarda `clip_mask` / `clip_mask_target`; el loader
  re-ejecuta el reparentado bajo la máscara al cargar.

---

## 3. Barra de herramientas (`scenes/ui/tool.tscn`, `script_gdscript/ui/toolbar.gd`)

Mismo lenguaje visual que el panel de capas.

### Escena
- Todos los botones son `Button` (antes había `TextureButton` mezclados) →
  estilo uniforme.
- Nodo muerto `button_toolmover` (`visible = false`) **eliminado**.
- Iconos que faltaban, ahora asignados desde el set del proyecto:
  | Botón | Icono |
  |---|---|
  | selección | `navigation.svg` |
  | mover | `navigation_BLACK.svg` |
  | bézier | `design_nodoblack.svg` (curva con nodos de control) |
  | dibujar / pincel | `draw.svg` (trazo libre) |
  | imagen | `media-image.svg` |
  | formas | `hexagon-plus.svg` → abre panel `polygon` |
  | texto | `text-square.svg` → abre panel `text` |
  | mesa de trabajo | `frame-alt.svg` |
  | capas | `folder-tree.svg` → abre panel `Selector` |
- Panel: `StyleBoxFlat` blanco, radio 14 (el `toolbar.gd` lo sobrescribe en
  runtime desde `PANEL_SURFACE`, sin borde ni sombra).

### `toolbar.gd` (antes era un stub vacío)
- `_aplicar_tema()` — panel + chips + iconos, reconstruido en `theme_changed`.
- `_preparar_iconos()` — `focus_mode = NONE`, `icon_alignment = CENTER`
  (los iconos van **centrados** en el botón), reconversión a blanco (`_blanco`).
- Estado de herramienta ACTIVA: **chip gris claro** (`SURFACE_RAISED`) + icono
  **negro**. Inactiva: icono gris medio `(0.44)`. Hover: icono negro. **Sin azul.**
- Sincronización del estado activo:
  - clic en un botón → señal `pressed` (cubre herramientas + toggles de panel).
  - atajos de teclado (V/M/B/T…) → `GlobalEvents.data_tool_changed`
    (lo emite `ToolManager` para las herramientas que gestiona).
  - Los botones-panel (bézier-toggle) se marcan activos mientras su panel está
    visible.
- API `actualizar_botones_visuales(...)` mantenida por compatibilidad con
  `canvas.gd::_sincronizar_ui_toolbar` (tolera objeto o `String`).

> Nota: `class_name ToolbarContainer` se retiró — el validador lo marcaba como
> "hides a global script class" y nada lo usaba como tipo (todo es *duck typing*
> vía `has_method`).

---

## 4. Tokens de UI (`ThemeManager.Slot`)

Revisión de la paleta. Se **añadieron 2 tokens semánticos** (el `enum` solo
crece, cero riesgo para lo existente) para dejar de calcular colores a mano en
varios sitios:

| Slot | Claro | Oscuro | Uso |
|---|---|---|---|
| `SURFACE_RAISED` | `#E6E6EB` (`0.902`) | `rgba(255,255,255,0.10)` | chip/fila resaltada: herramienta activa en la barra, selección suave |
| `ACCENT_SOFT` | `rgba(0,122,255,0.14)` | `rgba(10,132,255,0.20)` | relleno de selección (fila del árbol, `Tree.selected_color`) |

- `toolbar.gd` usa `SURFACE_RAISED` para el chip de la herramienta activa.
- `ACCENT_SOFT` es el token canónico para tintes de selección de aquí en
  adelante (hoy `Layertree.gd` y el `Tree` del tema calculan `Color(ACCENT, 0.2)`
  en línea; migrar a `ACCENT_SOFT` cuando se toquen).

El resto de la paleta clara se mantiene (ya validada por el usuario):
`PANEL_SURFACE #F8F8FA`, `ACCENT #007AFF`, `AFFIRMATIVE #34C759`,
`BUTTON_HOVER #F0F0F4`, `BUTTON_PRESSED #E5E5EA`, `TEXT_SECONDARY #6C6C70`,
`TEXT_DISABLED #8E8E93`, `BORDER #D1D1D6`.

`ThemeConfigPanel` recoge los 2 slots nuevos automáticamente (itera
`SLOT_NAMES`) — son editables y persistibles como cualquier otro.

---

## 5. Verificación

- **En vivo (MCP)**: barra de herramientas y panel de capas renderizan correctos
  en modo claro; herramienta activa resaltada en negro (no azul); iconos
  centrados; el estado activo salta al pulsar cada botón. `get_errors` = 0.
- **Máscara**: círculo recortado a un rectángulo / figura vista solo a través de
  las letras — correcto en vivo, 0 errores.
- **gdUnit4**: `CanvasEditor_test` + `LayerSystem_test` → 21/21, 0 errores,
  0 fallos. Suite completa sin regresiones.

---

## 6. Limitaciones de la entrada sintética (recordatorio)

Verificado y documentado en esta sesión: `Viewport.get_mouse_position()` (y por
tanto `Node2D.get_global_mouse_position()`) **nunca** se actualiza con eventos
sintéticos (`Input.parse_input_event` / MCP `send_input`). Los clics y arrastres
sobre el lienzo y el drag & drop del `Tree` **no** se pueden verificar en vivo
por MCP — se validan con tests unitarios + confirmación del usuario con ratón
real.

---

## 7. Panel de Trazos y Editor de Curvas Bézier (`scenes/ui/panel_trazos.tscn`, `panel_trazos.gd`)

Rediseño completo siguiendo la estética Studio con chips grises monocromáticos:

### Fila de Color y Fila de Grosor Separadas
- **Antes**: El control `ColorPickerButton` y el `SpinBox` compartían la misma fila apretada, resultando en un control de grosor excesivamente comprimido.
- **Ahora**:
  - `RowColor`: Etiqueta "Color" a la izquierda y `ColorPickerButton` a la derecha.
  - `RowGrosor`: Etiqueta "Grosor" a la izquierda y el `SpinBox` (`spin_box.tscn`) abajo en su propia fila independiente con ancho natural de 68px, sin compresión visual.

### Paleta Monocromática de Chips Grises (Cero Azul)
- Siguiendo la convención visual de `tool.tscn` y `layout.tscn`:
  - **Estado Activo**: Fondo chip gris neutro `SURFACE_RAISED` (`#D8D8DC` / `Color(0.85, 0.85, 0.88)`), borde sutil (`Color(0.70, 0.71, 0.75)`) e icono en grafito/negro (`Color(0.10, 0.10, 0.12)`).
  - **Estado Inactivo**: Chip claro (`Color(0.95, 0.95, 0.97)`), borde muy suave (`Color(0.86, 0.87, 0.90)`) e icono en gris medio (`Color(0.44, 0.44, 0.47)`).
  - **Botón de Curva Inferior**: El botón `BtnToggleCurve` ("▼ Editor Perfil Cónico") adopta el chip gris redondeado, pasando a gris oscuro al desplegarse.
  - **Editor Bézier**: Presets lineales, curvos y poligonales estilizados en grises neutros sin saturaciones azules discordantes.

---

## 8. Panel de Tipografía (`scenes/ui/panel_tooltext.tscn`, `rich_text_label_slider_size.gd`)

Rediseño a superficie blanca Studio preservando al 100% la jerarquía y estructura técnica:

### Preservación de Estructura
- Se respetaron rigurosamente todos los identificadores, nombres de nodo, rutas y scripts exportados (`Panel/Label/HSlider`, `Button_font/Panel_font`, `BoxContainer2`, `BoxContainer4`, etc.).

### Estética de Superficie Studio
- Contenedor principal en blanco puro con esquinas redondeadas de 12px, borde sutil de 1px y sombra suave Apple.
- Marco de previsualización de la "A" con fondo claro limpio y delimitación tenue.
- **Navegador de Fuentes (`Panel_font`)**: Ventana emergente en blanco puro con sombra suave, buscador de fuentes claro y listado tipográfico con texto negro legible de alto contraste.
- **Chips de Alineación y Formato**: Botones de alineación horizontal (`left`, `center`, `fill`, `right`), transformación de caja (`AA`, `Aa`, `aa`, `aA`) y estilo (`Regular`, `Bold`, etc.) con chips grises monocromáticos.

---

## 9. Panel de Inicio / Menú Contextual (`scenes/ui/tool_in_mouse.tscn`, `clickrigth_nodo.gd`)

Actualización integral del menú contextual del botón derecho (Tab 0):

### Corrección Semántica de Íconos
- Se corrigió el error histórico donde `dribbble.svg` estaba asignado erróneamente tanto a **Duplicate** como a **Remove**.
- **Duplicate**: Asignado a `res://icon/UI/copy.svg`.
- **Remove**: Asignado a `res://icon/UI/trash.svg`. Incorpora estilo de hover destructivo suave (fondo rosa tenue `#FDE8E8`, borde `#F8B4B4` y tipografía `#D9383A`).
- **Rename**: Asignado a `res://icon/UI/design-pencil.svg`.
- **Name**: Asignado a `res://icon/UI/text-square.svg`.

### Limpieza de Strings y Chips Grises
- Eliminados los saltos de línea residuales (`\n`) en el texto de los botones.
- Todos los botones de acción usan chips con esquinas de 6px, fondo `#F5F5F7`, borde `#E5E5EA` y tipografía grafito oscuro `#1E1E22`.

---

## 10. Panel de Alineación y Distribución (`TOOLS ALINEACION`)

Modernización de la pestaña 1 de `tool_in_mouse.tscn`:

### Reemplazo de `ColorRect`s por Íconos Vectoriales SVG
- La matriz 4×4 (`GridContainer`) reemplazó los 16 `ColorRect` toscos por botones interactivos equipados con SVG limpios:
  - Bordes y esquinas: `border-tl.svg`, `border-top.svg`, `border-tr.svg`, `border-left.svg`, `border-right.svg`, `border-bl.svg`, `border-bottom.svg`, `border-br.svg`.
  - Puntos interiores y centro: `border-inner.svg`, `center-align.svg`, etc.
  - Celdas con chips de 30×30px, esquinas de 4px y estados hover/pressed en escala de grises.

### Barras de Alineación y Distribución
- **Fila Horizontal (`HBoxContainer4`)**: Alinear Izquierda, Centro Horizontal, Derecha y Distribuir Horizontal.
- **Fila Vertical (`HBoxContainer5`)**: Alinear Arriba, Centro Vertical (Middle), Abajo y Distribuir Vertical.
- Eliminados los contenedores vacíos obsoletos (`HBoxContainer2` y `HBoxContainer3`).
- Conexión con `InspectorCore.align()` e `InspectorCore.distribute()`, permitiendo deshacer/rehacer con `Ctrl+Z` / `Ctrl+Y`.

---

## 11. Barra de Pestañas Superiores (`button_tab_tools2`)

- **Ícono de Alineación**: Se sustituyó el ícono `exclude.svg` en Tab 1 por `res://icon/UI/align-center-horizontal.svg`.
- **Indicador de Pestaña Activa**: La pestaña seleccionada se resalta con chip gris activo `#D8D8DC` y borde `#B0B0B8`, mientras que las inactivas permanecen en `#F5F5F7`.

---

## 12. Verificación Automatizada y en Tiempo Real (Septiembre 2026)

- **GdUnit4 CLI**:
  - `test/ui/ContextMenu_test.gd`: **9 de 9 pruebas pasaron con éxito (0 fallos, 0 errores, exit code 0)**.
  - Verificaciones cubiertas: conexiones de menú contextual, borrado vía `MoveTool`, sincronización de grosor/color de trazo con undo, tamaño de texto con slider, navegador de fuentes, alineación de texto, íconos de inicio, operaciones de matriz de alineación/distribución y cambio visual de pestañas.
- **Ejecución Standalone en Vivo (Godot 4.7 + Vulkan)**:
  - Escenas de verificación creadas: `scenes/test_stroke_realtime.tscn` y `scenes/test_mouse_menu_realtime.tscn`.
  - Capturas generadas y validadas en vivo con el motor en tiempo real.
- **Godot MCP Server**:
  - Servidor WebSocket activo en puerto 6515 / 6520 (`VectopenMCPServer.gd`).
  - Sincronización continua de recursos mediante `rescan_filesystem`.

---

## 13. Tema claro coherente, paneles laterales unificados y ventanitas de Smart (Diciembre 2026, 0.3.0)

### 13.1 Causa raíz del «blanco al pasar el ratón»
Los paneles que cuelgan de un `CanvasLayer` (Capas, Páginas, Recursos, inspector, barras) **no heredan** el tema asignado a la ventana raíz. Todo lo que no fijaban a mano (color de texto e icono con el ratón encima, estado «activado + ratón encima», fondos de botones sin estilo propio, casillas) salía del tema por defecto de Godot, que es oscuro: texto e iconos blancos sobre gris claro y botones gris oscuro.

**Solución** (`ThemeManager._apply_theme_resource`): además de `root.theme`, se copian al tema por defecto de Godot:
- todos los **colores** del tema de Vectopen;
- los fondos de `Button`, `OptionButton` y `MenuButton` (normal, hover, pressed, hover_pressed, disabled, focus) **con los márgenes del de Godot**, para no cambiar el tamaño de ningún panel;
- los iconos de `CheckBox` / `CheckButton` (interruptores).

El tema define también `hover_pressed`, `font_hover_pressed_color` e `icon_hover_pressed_color`, y las clases hijas de Button (`CheckBox`, `CheckButton`, `MenuButton`, `LinkButton`, `ColorPickerButton`) heredan los colores de Button.

### 13.2 Reglas de estilo compartidas (`fx_ui.gd`)
- `FxUI.style_chip(b)`: botón «chip» de las barras laterales, igual que la barra de Capas: relleno suave sin borde, esquinas de 7 px; activado = tinte de acento con borde de acento; todos los estados con colores del tema.
- `FxUI.style_section_title(l)`: títulos de sección en versalitas de 10 px y gris (COLORES DEL DOCUMENTO, COMPONENTES, RETÍCULA, PÁGINA MAESTRA).
- Casillas = **interruptores** en toda la app (`ToolPanelStyle._switch_tex`: verde encendido, gris suave apagado). `ProUIStyle.style_check` y el tema usan la versión compacta de 26×16, que no hace más alta la fila.

### 13.3 Pestañas Capas / Páginas / Recursos (`layers_system.gd`)
- Las tres iguales, con **todos** los estados: gris claro; casi blanco con el ratón encima; la activa blanca con borde de acento; texto siempre oscuro (claro en el tema oscuro).
- El título del panel sigue a la pestaña (CAPAS / PÁGINAS / RECURSOS).

### 13.4 Páginas (`pages_panel.gd`)
- Modos Simple / Pliegos / Rejilla con iconos dibujados (`ModeButton`), no caracteres ▯ ▦.
- Celdas con la forma real de las páginas (sin el hueco bajo la miniatura); resaltado al pasar el ratón; con pocas páginas la zona de miniaturas mide lo que su contenido.
- La barra cabe en el lateral de Modern (240 px).

### 13.5 Recursos (`assets_panel.gd`, `doc_colors_row.gd`, `components_section.gd`)
- Títulos de sección iguales, con el «+» en la misma fila; miniaturas en tarjetas sin caja propia y el nombre en una línea con «…»; textos de ayuda en gris.

### 13.6 Inspector de Modern (`docked_inspector.gd`)
- La flecha de los módulos plegables es un chevron fino a la **derecha**, a 10 px del marco (› plegado, ⌄ abierto); los botones de la cabecera quedan a su izquierda.

### 13.7 Ventanitas de Smart
- **Tamaño de página o elemento** (`transform_panel.gd`): se coloca junto a la tarjeta flotante entera, en el lado con más sitio (antes, junto al bloque «Diseño», que es más estrecho, y tapaba el inspector). «Girar 90°» con el texto junto al dibujo; la lupa del buscador sin cortar.
- **Tonos del color** (`ColorPaletteTool.gd`): a la medida de su contenido y con el código de cada tono debajo de la muestra.

### 13.8 Pruebas
`ui_hover_contrast_e2e` (contraste de todos los botones con el ratón encima, en 3 modos × 2 temas: 153 casos → 0), `ui_tabs_hover_e2e` (pestañas, interruptores y botones de Páginas con el ratón de verdad), `smart_popups_e2e`, `inspector_chevron_e2e`.
