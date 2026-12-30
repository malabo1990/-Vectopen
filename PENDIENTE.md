# PENDIENTE — Lo que queda por hacer

**Proyecto:** Vectopen (Godot 4.7, GDScript)
**Fecha:** 2026-12-30 · versión publicada: **0.3.3** · siguiente:
**0.3.4** (cada arreglo nuevo se apunta en `docs/releases/0.3.4.md`; no se
publica sin el visto bueno del usuario). Las secciones 1 y 2 son de noviembre
y no se han repasado punto por punto.

**Solo trabajo abierto.** Lo terminado se QUITA de este documento (queda en
git: `git log -p PENDIENTE.md`). Versiones completas anteriores en
`docs/archive/`.

Reglas: `CLAUDE.md` (no editar `.tscn` a mano…) y `docs/design/UI_DESIGN.md`
(regla 5: **cero azul** en botones activos; lo activo como las pestañas de
Capas: gris elevado y borde fino). Pruebas e2e en la Huion (`--screen 1`);
suite unitaria y `test/run_debugger_check.sh` (0 avisos) antes de cada commit.

**Android, encontrado al publicar la 0.3.3 (ya pasaba en la 0.3.2):** si el
sistema recrea la ventana mientras Vectopen aún carga (primeros ~8 s; visto en
el emulador recién encendido y con el equipo ocupado), Godot destruye el motor
a medias y la app se cierra (`EGL_BAD_SURFACE` → `Destroying Godot Engine` →
`SIGSEGV` en `GLThread`). Con el equipo libre abrió bien 5 de 5 veces. Ideas: declarar más
`configChanges` en el manifiesto y acortar la carga inicial.

---

## 1. Rendimiento con muchos elementos

Referencia: `scene_benchmark_e2e` (`E2E_ENV="BENCH_N=… BENCH_MODE=high|low"`)
y `big_selection_drag_e2e` (`E2E_ENV="BIG_N=…"`, arrastre real con Mover).
50 000 rectángulos (2026-11-24): crear 3,9 s; quieto 113 ms por fotograma;
arrastrar 184 ms por fotograma (manejador 54 ms); soltar ~4 s.

| ID | Punto | Estado |
|---|---|---|
| VAL-39 | Memoria por figura (`memory_per_item_e2e`): rectángulo 19,5 → 12,8 KB (borde en bandas rellenas, DVec2 al pedirlos). Queda: nodo + script de Godot (~7 KB; ~75 B por variable del script) y las listas de triángulos de relleno y trazo (~3 KB cada una) en estrellas y polígonos (~23 KB) | Mejorado; el resto es del motor |
| MEM-06 | Texto: ~48 KB (Label 22 KB, texto nativo 13 KB, contenedor 2,5 KB). La Label NO se puede ocultar: dibuja los contornos vectoriales con mucho zoom (probado: text_render / text_consistency fallan). Bajar exige sustituir la Label (85 sitios) | Abierto |

### Lotes (500 000 figuras) — `bulk_tile.gd`, `bulk_geom.gd`, `bulk_lod.gd`

Hecho (2026-11-30): bloques de 512 figuras sencillas con una malla; clic /
rectángulo sacan figuras como nodos en su sitio; guardado en el mismo JSON;
varios hilos; detalle de elipses por zoom. Prueba: `bulk_benchmark_e2e`
(`E2E_ENV="BULK_N=500000"`) y `test/canvas/BulkTile_test.gd`. Queda:

- Editar un **lote entero** desde el Inspector (color de todas sus figuras):
  ahora solo se mueve / escala / borra / duplica como bloque.
- Colores globales, Recolorear y Buscar no ven las figuras de un lote hasta
  sacarlas.
- Abrir 500 000 figuras: ~3,6 s solo en leer el JSON del archivo (formato
  compatible). Un bloque binario opcional lo bajaría a <1 s (rompe la
  compatibilidad con versiones antiguas → decisión del usuario).
- Sin resaltado al pasar el ratón por figuras de un lote.

### Arranque (para «mitad de VectorCraft» en abrir)

Arrancar Vectopen vacío: ~5,1 s hasta el primer fotograma (motor 1,5 s +
compilar las ~82 000 líneas que arrastran los autoloads; Godot 4 no guarda
el bytecode). Abrir un SVG de 500 000 ya solo añade ~0,4 s (se lee mientras
arranca). Bajar de ~2 s exige cargar bajo demanda gran parte de la interfaz
(paneles, herramientas, autoloads ligeros). Medido con VECTOPEN_PERF_FILE.

### Patrones — siguientes pasos
- Patrón en trazos de pincel: por comprobar (en texto ya funciona, 0.3.2).
- Importar `<pattern>` de SVG (hoy el importador lo ignora; la exportación
  sí lo escribe).
- EPS: los patrones salen con su color medio.
- Patrones con filas desplazadas (ladrillo / media gota) para motivos propios.

## 2. Funciones

Pedido del usuario (2026-11-29): herramientas de editor vectorial profesional.
HECHO (2026-11-29): efectos de forma en el panel Efectos con iconos (12),
impresión (Ctrl+P), Cuchillo / Tijeras / Borrador vectorial, Contornear
trazo, Recolorear ilustración, sectores de exportación; efectos de forma
también en trazos de pincel, textos y grupos (el usuario los probó en
pinceles y no hacían nada). Queda:

- **Efectos de forma**, mejoras: los booleanos y el
  Constructor de formas usan el contorno base (como Illustrator sin expandir);
  faltan Afilar / trazo de potencia, Patrón a lo largo del trazado, Doblar,
  Envolvente con malla, Perspectiva, Boceto, Tramado, Interpolar subtrazados.
  Efectos de forma en IMÁGENES sueltas (salen en gris; dentro de un grupo
  la imagen sí se deforma con Arco / Onda / copias…, pero no con Desplazar
  o Zigzag, y «Expandir» el grupo la deja sin deformar). Brillo interior /
  superposiciones solo en la primera copia (la sombra ya va en todas).
- **Color profesional**: degradado de malla / libre; CMYK real, tintas planas,
  sobreimpresión y PDF/X para imprenta.
- **Tipografía**: texto que rodea objetos; funciones OpenType en el panel
  (ligaduras, versalitas, numerales, alternativas) — tocan el texto nativo.
- **Componentes con variantes** (sobre Símbolos).
- Impresión: la vista previa del mosaico dibuja una hoja (sin la rejilla de
  piezas); probar con una impresora real (en este PC no hay ninguna).

## 3. Defectos y pruebas abiertos

| ID | Fallo | Estado |
|---|---|---|
| — | Al cerrar queda 1 `RefCounted` (referencias 0). Acotado (clean_exit_e2e con QUIT_AT_FRAME, QUIT_DIRECT, FREE_AUTOLOADS, FREE_NODES): nace al TERMINAR las fases de arranque (fotograma 40–50); no es ningún autoload, ni los paneles de las fases, ni el camino de cierre, ni las clases nativas sueltas. Inofensivo | Abierto (menor) |
| QA-01 | `quick_access_e2e`: al hacer clic derecho en la punta de una estrella no sale la tarjeta «Esquina», ni después sus parámetros (2 comprobaciones). Anterior al 2026-12-24 | Abierto, sin investigar |
| I18N-01 | Unas 110 etiquetas del acceso rápido (`quick_access.gd`, `quick_access_card.gd`) no están en `translations/vectopen.csv` | Abierto |
| TEST-01 | `ui_many_clones_e2e` falla a veces; `PaletteSaveGrid_test`: 2 fallos según el orden de la suite | Abierto |

## 4. Solo el usuario

- **[usuario]** PLAT-08: interfaz para Android y tabletas (la APK es una vista
  previa).
- **[usuario]** Elegir los iconos nuevos de la barra de pinceles.
- **[usuario]** Probar la app en un Windows y un Mac reales (el vectorizador en Windows está sin confirmar).
- **[usuario]** Firmar los binarios de Windows y macOS (hace falta comprar un
  certificado).
