# .vtp — formato de documento de Vectopen (contenedor VTC2)

Especificación **del formato tal como está implementado hoy** (2026-11-21;
0.2.3-beta publicada y 0.2.4-beta en preparación), seguida de una lista de
mejoras posibles. Todo lo que se afirma aquí está comprobado en el código y en
archivos reales; las referencias `archivo:línea` apuntan a la implementación.

- Implementación: `scripts/canvas/canvas_serializer.gd` (contenedor y figuras),
  `autoloads/ProjectManager.gd` (cabecera y flujo), `autoloads/SaveManager.gd`
  (autoguardado), `script_gdscript/system/io_guard.gd` (copias de Recuperar).
- Muestra real analizada:
  `~/.local/share/godot/app_userdata/Vectopen/recovery/2026-11-11_00-44-10_antes-de-salir.vtp`
  (magic `VTC2`, manifest de 126 B, 1 página, 3 figuras).

---

## 1. Resumen

`.vtp` es el documento de trabajo de Vectopen. No es texto: es un **contenedor
binario plano y direccionable** (`VTC2`) con un manifest JSON comprimido y un
bloque JSON comprimido por página. La extensión `.vtc` es la anterior y sigue
abriéndose; al guardar se escribe `.vtp` al lado y el original se conserva
(`ProjectManager.gd:30-42`, `:257-260`).

| Propiedad | Valor |
|---|---|
| Magic | `VTC2` (4 bytes ASCII) — **no** dice `VTP` |
| Extensión | `.vtp` (documento), `.vtc` (legado, mismo contenido) |
| Endianness | little-endian (`store_32` / `get_32`) |
| Compresión | gzip (`FileAccess.COMPRESSION_GZIP`) en manifest y en cada página |
| Manifest | JSON UTF-8 comprimido, cabeceras y sin figuras |
| Página | JSON UTF-8 comprimido: **array** de figuras, sin envoltorio |
| Versión de figuras | `v: 2` (`canvas_serializer.gd:34`) |
| Versión del modelo de proyecto | `version: 3` (en la cabecera de `ProjectManager`) |
| Carga | perezosa por página: leer el manifest no lee las figuras |
| Escritura | atómica: `.tmp` → comprobar → reemplazar |
| Integridad | solo tamaño de archivo + número de páginas del manifest |

---

## 2. Contenedor binario

```
offset 0     "VTC2"                     4 bytes
offset 4     uint32 manifest_len        LE
offset 8     manifest (JSON, gzip)      manifest_len bytes
offset 8+manifest_len                   región de datos:
                                        chunk de página 0
                                        chunk de página 1
                                        ...
```

Reglas:

- `manifest.artboards[i].off` es el desplazamiento del chunk **dentro de la
  región de datos**, no dentro del archivo: la posición absoluta es
  `8 + manifest_len + off`.
- `len` = bytes comprimidos, `rlen` = bytes sin comprimir. Al descomprimir se
  pide exactamente `rlen` (`read_vtc_chunk_raw`, `canvas_serializer.gd:89-97`).
- Leer una página cuesta 1 `seek` + 1 `get_buffer` + 1 descompresión, O(1)
  (`canvas_serializer.gd:36-51`).
- El orden de `artboards` es el orden de las páginas en el documento; no hay
  campo de índice aparte.
- No hay tabla de recursos, checksum, miniatura, ni bloque de metadatos fuera
  del manifest.

### 2.1. Por qué no es un ZIP

El comentario del código lo deja medido: `ZIPReader.read_file(nombre)` recorre
el directorio central de forma lineal, así que releer N páginas al guardar es
O(N²) (3,7 s con 1000 páginas). De ahí el contenedor plano con offsets
(`canvas_serializer.gd:37-39`).

---

## 3. Manifest (JSON comprimido)

Claves reales, todas opcionales salvo `v`, `artboards` y `loose`:

| Clave | Tipo | Contenido |
|---|---|---|
| `v` | int | Versión del esquema de figuras. Hoy `2` |
| `version` | int | Versión del modelo de proyecto. Hoy `3` (solo en guardado normal) |
| `project` | object | `{name, artboards{}, layers{}, created_at}` |
| `session` | object | `{camera_zoom, camera_offset, rulers_visible, grid_visible, open_panels}` |
| `timestamp` | float | Unix time del guardado |
| `app_version` | string | Hoy **hardcodeado** `"Vectopen 1.0"` |
| `artboards` | array | Cabeceras de página (ver 3.1) |
| `loose` | array | Figuras fuera de toda página (mismo esquema que una figura) |
| `text_styles` | array | Estilos de texto con nombre (opcional, ver 3.3) |
| `symbols` | object | Componentes vinculados `{id: {name, content}}` (opcional) |
| `doc_colors` | array | Colores globales del documento (opcional) |

La cabecera la construye `ProjectManager.gd:282-288`; el resto lo añade
`write_vtc` (`canvas_serializer.gd:565-592`).

### 3.1. Cabecera de página

```json
{
  "name": "Artboard",
  "pos":  [100.0, 100.0],
  "size": [1920.0, 1080.0],
  "page": { "fill": [1,1,1,1], "layout_margin": 20, "layout_columns": 3,
            "layout_gutter": 5, "bleed": 3 },
  "off": 0, "len": 7586, "rlen": 19168
}
```

- `page` solo aparece con las props distintas del valor por defecto
  (`_page_props`, `canvas_serializer.gd:174-183`): el blanco de página no se
  escribe si es blanco, y `layout_columns` solo si no es 1.
- `off/len/rlen` los calcula el escritor; un lector externo no debe fiarse de
  ellos sin comprobarlos contra el tamaño real del archivo (ver §7).

### 3.2. Modelo `project` (heredado)

`project.artboards` y `project.layers` vienen del modelo de datos antiguo. **El
contenido real del lienzo son los nodos de escena**, no ese modelo
(`canvas_serializer.gd:3-5`). Hoy `project` viaja en el archivo pero:

- `layers` normalmente va vacío y no describe las capas reales (que se derivan
  del árbol de nodos).
- `modified_at` existe en `ProjectData` pero **no se serializa**
  (`ProjectManager.gd:1009-1023`), así que ningún archivo guarda cuándo se
  modificó.
- `name` y `created_at` sí se conservan; es lo único que se usa al reabrir
  (`ProjectManager.gd:352-353`).

### 3.3. Estructuras auxiliares del manifest

**Estilos de texto** (`text_styles.to_data`): array de
`{id, name, props{...}}` con los colores como `"#rrggbbaa"`.

**Componentes vinculados** (`symbols.to_data`): objeto
`{id: {name, content}}`, donde `content` es la serialización de las figuras
canónicas del componente. Cada copia guarda su `symbol_id` y, si tiene retoques
locales, `symbol_overrides` (`canvas_serializer.gd:849-854`).

**Colores globales** (`doc_colors.to_data`): array de
`{id, name, color: "#rrggbbaa"}`.

---

## 4. Chunk de página (JSON comprimido)

Cada chunk es un **array JSON** de figuras. No lleva cabecera ni versión
propia: hereda la `v` del manifest.

```json
[
  {"kind": "rect", "name": "Rectangulo", "pos": [10,20], "rot": 0,
   "scale": [1,1], "visible": true, "size": [100,50], "corner": 8,
   "fill": [1,0,0,1], "stroke": [0,0,0,1], "stroke_w": 2},
  ...
]
```

### 4.1. Campos comunes a todas las figuras

| Campo | Tipo | Notas |
|---|---|---|
| `kind` | string | Tipo (tabla 4.2). Sin `kind` la figura se descarta al abrir |
| `name` | string | Nombre del nodo. **Se usa como referencia** en enlaces de párrafo |
| `pos` | `[x,y]` | `position` del nodo, relativa a su padre |
| `rot` | float | Radianes |
| `scale` | `[x,y]` | |
| `visible` | bool | |
| `children` | array | Figuras anidadas, mismo esquema, recursivo |
| `locked` | bool | Solo si está bloqueada |
| `modulate` / `self_modulate` | `[r,g,b,a]` | Solo si no es blanco |
| `z` / `z_abs` | int / bool | `z_index` y `z_as_relative` |
| `clip` | int | `clip_children` (máscara de recorte) |
| `clip_mask` / `clip_mask_target` | bool / string | Máscara stencil de grupo/texto |
| `light_mask`, `vis_layer` | int | Solo si no es 1 |
| `blend_mode` | string | Modo de fusión del panel Capas |
| `material` | object | `{mat:"shader", shader_path|shader_code, params{}}` o `{mat:"canvas", blend, light}` |
| `fx` / `layer_fx` / `filters` / `fx_meta` / `custom_shader` | varios | Efectos CPU, filtros y shader del usuario |
| `symbol_id` / `symbol_overrides` | string / object | Copia de componente vinculado |
| `fill_global` / `stroke_global` | string | Color global del documento vinculado |
| `table` / `table_cell` | object / `[f,c]` | Tabla: datos; el contenido se regenera |

Todo esto lo escribe `_serialize_element` (`canvas_serializer.gd:219-227`) y
`_add_visual_state` (`:837-923`).

### 4.2. Tipos de figura y campos propios

| `kind` | Nodo Godot | Campos propios (además de estilo) |
|---|---|---|
| `circle` | `VectorCircle` | `size`, `shape_mode`, `start_angle_deg`, `end_angle_deg`, `inner_radius_ratio` |
| `rect` | `VectorRectangle` | `size`, `corner`, `corners[4]` (solo si las 4 esquinas difieren) |
| `star` | `VectorStar` | `size`, `points_count`, `inner_radius_ratio`, `corner_radius`, `inner_corner_radius`, `star_angle` |
| `poly` | `VectorPolygon` | `verts`, `closed`, `regular`, `sides`, `radius`, `corner_radius`, `poly_angle`, `poly_aspect`, `base_verts`, `m_shape_kind`, `m_drop_radius`, `m_drop_rotation`, `m_drop_curvature` |
| `boolean` | `VectorBoolean` | `operation` (`union`/`subtract`/…); los operandos son `children` |
| `path` | `Path2D` + `VectorPath.gd` | `pts`, `in`, `out`, `path_closed`, `subs[]` (subtrazados), `stroke_*` completos, `stroke_grad`, `fill`, `stroke`, `stroke_w` |
| `line` | `Line2D` | `pts`, `width`, `color`, `fill_grad`, `brush_grad` + `brush_grad_a/b`, `brush_style`, `pencil_grade`, `brush_obj`, `brush_ref`, `brush_texture`, `brush_geo`, `brush_color_jitter`, `nib_angle`, `caps`, `stroke_profile`, `hq`, `fx` |
| `polygon2d` | `Polygon2D` | `verts`, `color` |
| `text` | contenedor `Node2D` | `text_kind`, `text`, `font_size`, `line_spacing`, `letter_spacing`, `font_family`, `font_weight`, `font_italic`, `text_color`, `text_outline*`, `text_align`, `text_valign`, `indent_*`, `width`, `height`, `columns`, `column_gap`, `runs[]`, `story_runs[]`, `raw_story_text`, `next_paragraph`/`prev_paragraph`, `frame_id`, `text_style`, `text_fill_grad`, `letter_proportions`/`letter_wave`/`letter_tracking_ramp`, `fx` |
| `image` | `Sprite2D` | `centered`, `tex_path` (si es `res://`) **o** `tex_png_b64` (PNG en base64 si no lo es) |
| `3d` / `model3d` | `VectorModel3D` | `size`, `model_path` (**ruta externa**), `model_rotation`, `camera_distance`, `camera_fov`, `light_energy`, `light_rotation`, `view{yaw,pitch,target,ortho}`, `lighting{preset,shadows,color,ambient}` |
| `group` | `Node2D` | Solo `children`; se marca `shape_type = "group"` al reconstruir |

### 4.3. Estilo de figura (`_add_style`, `canvas_serializer.gd:479-502`)

| Campo | Tipo | Cuándo se escribe |
|---|---|---|
| `fill` / `stroke` | `[r,g,b,a]` | Siempre |
| `stroke_w` | float | Siempre |
| `fill_grad` | objeto degradado | Si el relleno es degradado |
| `stroke_grad` | objeto degradado | Si el trazo es degradado |
| `fx` | array | Si hay efectos (`{type, params, enabled}` o dict) |
| `stroke_style`, `stroke_align`, `stroke_dash_len/gap/offset/pattern`, `stroke_join`, `stroke_miter_limit`, `stroke_behind_fill` | varios | Solo si difieren del valor por defecto (`_SHAPE_STROKE_DEFAULTS`, `:119-121`) |

### 4.4. Degradados (`:505-514`)

```json
{ "type": 0, "angle": 0.0, "stops": [[0.0,[r,g,b,a]], [1.0,[r,g,b,a]]],
  "p0": [x,y], "p1": [x,y] }
```

`p0/p1` solo existen en el relleno de figuras (degradado 2D con puntos); el
trazo usa solo `type`, `angle` y `stops`.

### 4.5. Texto enriquecido (`:1275-1315`)

`runs` y `story_runs` son arrays de tramos consecutivos:

```json
{ "length": 12, "color": [0,0,0,1], "bold": false, "italic": false,
  "underline": false, "size": 24.0,
  "weight": 600, "strikethrough": true, "letter_spacing": 0.5,
  "baseline_shift": 0.0, "opacity": 1.0, "family": "Inter",
  "stroke_color": [0,0,0,1], "stroke_width": 0.0 }
```

Solo se escriben las claves que no están en su valor por defecto, salvo
`length`, `color`, `bold`, `italic`, `underline` y `size`, que van siempre.

### 4.6. Vectores con tipo (`_enc_param`, `:1000-1014`)

Para materiales, efectos y shaders, un valor que JSON no entiende se etiqueta:

```json
{"__t": "col", "v": [r,g,b,a]}
{"__t": "v2",  "v": [x,y]}
{"__t": "v3",  "v": [x,y,z]}
```

Lo que no se puede codificar (texturas, RID…) se omite en silencio.

---

## 5. Flujo de guardado

1. `SaveManager` marca el documento como modificado tras cada paso de
   historial y arranca un temporizador de **2 s** (`SaveManager.gd:17,73-85`).
2. `DataRepository.save_project` → `ProjectManager.save_project`
   (`:243-272`), que normaliza la extensión (`.vtc` → `.vtp`, sin extensión →
   `.vtp`, `.json` se respeta).
3. `write_vtc` (`canvas_serializer.gd:531-629`):
   1. Reúne los bytes **ya comprimidos** de cada página. Una página dormida e
      intacta se copia tal cual desde el archivo original (O(1)) sin
      descomprimirla (`_artboard_chunk_compressed`, `:680-701`).
   2. Calcula `off/len/rlen` de cada página y escribe el manifest.
   3. Escribe a `<archivo>.tmp`, comprueba tamaño exacto y que el manifest se
      relea con el número esperado de páginas (`_vtc_file_ok`, `:633-642`).
   4. Reemplaza el destino con renombrado; en Windows aparta el original a
      `.old` y lo borra al final (`_replace_file`, `:647-663`).
   5. Reposiciona las páginas que siguen dormidas para que apunten al archivo
      nuevo (`rebase_lazy`), y cierra el handle de lectura cacheado.
4. Si algo falla, el archivo anterior no se toca y se avisa por
   `GlobalEvents.user_notice` (`:666-675`).

### 5.1. Carga

- `read_vtc_manifest` lee solo cabecera + manifest (`:705-719`).
- `rebuild_from_vtc` crea las páginas **dormidas** con fuente perezosa
  (`:734-766`): no se instancia ninguna figura hasta que la página se ve.
- `rebuild_container` se usa para el formato antiguo con `canvas` inline
  (`:773-809`).
- El primer artboard se despierta al abrir para que no se vea vacío.

### 5.2. Copias de Recuperar

`IoGuard.snapshot_if_unsaved` escribe un `.vtp` normal en
`user://recovery/` (máximo uno cada 2 min, 10 últimos), **pero con cabecera
vacía**: `write_vtc(path, container, {}, false)` (`io_guard.gd:151-173`).
Consecuencia real, visible en las muestras: el archivo solo tiene
`{artboards, loose, v}`, sin `project` ni `session`.

---

## 6. Compatibilidad y versionado

| Caso | Comportamiento |
|---|---|
| `.vtp` actual | Manifest `VTC2`, `v: 2`, `version: 3` |
| `.vtc` actual | Mismo `VTC2`; al guardar pasa a `.vtp` junto al original |
| `.vtc`/`.vtp` antiguo | Si el magic no es `VTC2`: se intenta gzip + JSON, y luego texto plano (`ProjectManager.gd:329-341`) |
| `.json` | Copia legible sin comprimir, con `canvas` inline (`:302-310`) |
| Versión futura (`v`/`version` mayor) | **No se rechaza**: se parsea tal cual; las claves desconocidas se ignoran |
| `.vectres` | Resource nativo antiguo (`script_gdscript/data/DataResourceManager.gd`); ya no se usa en el flujo de guardado |

No hay comprobación de versión ni migrador: la compatibilidad es "leer lo que
se entienda". Un archivo con figuras nuevas abierto en una versión vieja pierde
esas figuras sin avisar.

---

## 7. Lo que un lector externo NO debe asumir

- Que `len`/`rlen`/`off` sean válidos: hoy no se comprueban contra el tamaño
  del archivo antes de reservar memoria.
- Que el JSON sea pequeño: `decompress_dynamic(-1, gzip)` descomprime sin
  límite y `manifest_len` se toma sin tope.
- Que `name` sea único o estable: es el nombre del nodo, no un ID.
- Que las imágenes estén dentro: solo se embeben en base64 las texturas que no
  son `res://`. Las de `res://` y los modelos 3D quedan como ruta.
- Que las fuentes existan: se guarda la familia por nombre, no el archivo.

---

## 8. Mejoras propuestas

Ordenadas por relación impacto/riesgo. No están implementadas ni aprobadas.

### 8.1. Integridad y robustez (alto)

1. **Checksum por bloque.** SHA-256 (o CRC32) del manifest y de cada chunk en
   la cabecera. Hoy solo se comprueba el tamaño total y el número de páginas:
   un bit torcido en un chunk pasa el guardado y revienta al abrir esa página.
2. **Validar cotas antes de reservar.** `manifest_len`, `off`, `len`, `rlen`
   deben comprobarse contra el tamaño real y contra un máximo configurable.
   `decompress_dynamic(-1, …)` con un gzip-bomb de 4 KB puede pedir GB de RAM.
3. **Rechazar versiones futuras con mensaje claro** (`v` > 2, `version` > 3) o
   abrir en modo solo lectura, en vez de perder figuras en silencio.
4. **Magic coherente.** `VTC2` en archivos `.vtp` desconcierta a `file` y a
   cualquier herramienta. Propuesta de cabecera v3:
   `"VTP1"` + `uint16 esquema` + `uint8 compresión` (0 ninguno, 1 gzip,
   2 zstd) + `uint32 manifest_len` + checksum. Mantiene offsets y permite
   cambiar compresión sin romper.

### 8.2. Portabilidad del documento (alto)

5. **Empaquetar recursos.** Las imágenes `res://` y los modelos 3D se guardan
   por ruta: mover el `.vtp` de máquina los deja rotos. Añadir tabla de assets
   en el manifest (`{hash, mime, bytes|ruta_relativa}`) con deduplicación y una
   orden «Empaquetar recursos» / «Vincular recursos».
6. **Fuentes.** Guardar familia + archivo (o subconjunto embebido) + hash; hoy
   una fuente ausente cae a la del sistema sin aviso, y el texto cambia de
   métricas al abrir en otra máquina.
7. **Guías y origen de reglas dentro del documento.** Hoy `RulerSettings` las
   guarda como preferencia de la aplicación (`ConfigFile`), no en el `.vtp`:
   dos documentos distintos comparten las mismas guías.

### 8.3. Rendimiento y tamaño (medio)

8. **zstd opcional.** Godot ya trae `COMPRESSION_ZSTD`: mejor ratio y mucha
   más velocidad que gzip, sobre todo en páginas grandes de texto/JSON.
9. **Escritura en streaming.** `write_vtc` acumula **todos** los chunks
   comprimidos en memoria (`comp_chunks`) antes de abrir el archivo: en un
   documento de 1 GB se necesitan otros ~1 GB de RAM. Con offsets calculados
   en una primera pasada se puede escribir chunk a chunk.
10. **Reescribir solo la página tocada.** La pereza actual solo vale para
    páginas dormidas: una página despierta se vuelve a serializar y comprimir
    **entera** en cada guardado (`_artboard_chunk_compressed`, `:692-701`),
    aunque solo haya cambiado un rectángulo. En una página de 10 000 figuras
    eso son decenas de MB de JSON por cada autoguardado de 2 s. Con un flag de
    "página sucia" se puede copiar el chunk comprimido como ya se hace con las
    dormidas.
11. **Guardar la sesión aparte.** Cámara, zoom y paneles solo se escriben
    cuando hay además un cambio de historial (el autoguardado únicamente
    escucha `history_changed`, `SaveManager.gd:73-76`): mover la vista y
    cerrar pierde el encuadre. Un sidecar de sesión (o guardarla al salir)
    resuelve las dos cosas sin reescribir el documento.
12. **Puntos más compactos.** `[[x,y],…]` duplica corchetes y comas; un array
    plano `[x0,y0,x1,y1,…]`, o enteros cuantizados a 0,01 px, reduce el JSON
    un 30-50 % antes de comprimir.

### 8.4. Modelo de datos (medio)

13. **ID estable por figura.** Hoy no hay `id`: solo `name`. Sin ID no se
    puede hacer diff/merge externo, comentarios anclados, recursos vinculados
    por objeto ni renombrar sin romper enlaces (los párrafos encadenados usan
    `next_paragraph` = nombre del nodo). Añadir `id` (UUID) y guardar las
    referencias por ID, con el nombre solo como etiqueta.
14. **Limpiar el modelo muerto.** `project.layers`/`project.artboards` viajan
    en cada archivo pero no describen el lienzo. O se eliminan, o pasan a ser
    la fuente de verdad de capas y páginas. Tener dos verdades invita a bugs.
15. **Metadatos correctos.** `app_version` está fijo en `"Vectopen 1.0"`
    (`ProjectManager.gd:287`) aunque la app es 0.2.4-beta; `modified_at` no se
    guarda. Escribir la versión real (`ProjectSettings
    application/config/version`, como hace `Updater.gd:43`) y `modified_at`.
16. **Cabecera en las copias de Recuperar.** Ahora van con `{}`
    (`io_guard.gd:169`): al abrir una recuperación se pierde el nombre del
    proyecto y la sesión (zoom, paneles). Copiar la misma cabecera del guardado
    normal cuesta unos bytes.

### 8.5. Funciones de formato que faltan (medio/bajo)

17. **Miniatura** PNG de la primera página en el manifest: diálogos de archivo
    del sistema, web y previsualización sin abrir el documento.
18. **Metadatos de documento**: título, autor, descripción, palabras clave,
    licencia, unidad (mm/px), perfil de color/ICC y DPI. Hoy solo hay nombre.
19. **Comentarios/anotaciones** por objeto o por punto (revisión de diseño) y
    su exportación.
20. **Ajustes de impresión** (marcas, pliegos, sangrado por página y no global)
    si se va en serio con la maquetación editorial.
21. **Cifrado opcional y firma** para plantillas que se distribuyen.
22. **Historial persistente** (opcional, tipo Affinity): hoy el undo vive solo
    en memoria y se pierde al cerrar.

### 8.6. Seguridad al abrir archivos de terceros

23. Un `.vtp` puede traer `shader_code` y `shader_path` que se cargan y
    compilan al abrir (`_apply_material`, `:974-995`). Un shader malicioso o
    roto puede colgar la GPU. Convendría un modo «abrir sin efectos» o límites
    de instrucciones/tiempo, y no cargar rutas `res://` arbitrarias desde un
    documento no confiable.
24. Igual con `tex_path` y `model_path`: validar que apunten dentro de
    `res://` esperado o pedir confirmación.

---

## 9. Cómo verificar cambios en el formato

- Pruebas existentes: `test/canvas/CanvasSerializer_test.gd`,
  `test/canvas/ArtboardStreaming_test.gd`, `test/canvas/VtcSaveSafety_test.gd`,
  `test/autoloads/SaveFlow_test.gd`, `test/system/IoGuard_test.gd`.
- Inspección rápida de un archivo sin abrir Vectopen:

```bash
python3 - documento.vtp <<'EOF'
import sys, struct, gzip, json
d = open(sys.argv[1], 'rb').read()
mlen = struct.unpack('<I', d[4:8])[0]
m = json.loads(gzip.decompress(d[8:8+mlen]))
base = 8 + mlen
print("manifest:", {k: v for k, v in m.items() if k != "artboards"})
for a in m["artboards"]:
    raw = gzip.decompress(d[base+a["off"]:base+a["off"]+a["len"]])
    els = json.loads(raw)
    print(a["name"], a["size"], "figuras:", len(els))
EOF
```

---

## 10. Referencias

- `scripts/canvas/canvas_serializer.gd` — contenedor, figuras, estados visuales.
- `autoloads/ProjectManager.gd:27-399` — extensión, cabecera, guardar/cargar.
- `autoloads/SaveManager.gd` — autoguardado y salida.
- `script_gdscript/system/io_guard.gd:147-185` — copias de Recuperar.
- `script_gdscript/shapes/symbols.gd`, `global_colors.gd`,
  `script_gdscript/text/text_styles.gd` — estructuras del manifest.
- `docs/es/reference/VOP_FORMAT.md` — formato de **intercambio** (`.vop`), no
  el de trabajo.
