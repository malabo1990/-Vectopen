# PENDIENTE — Lo que queda por hacer

**Proyecto:** Vectopen (Godot 4.7, GDScript)
**Fecha:** 2026-11-29 · versión publicada: **0.2.4-beta** · siguiente:
**0.2.5-beta** (borrador de notas en `docs/releases/0.2.5-beta.md`; no se
publica sin el visto bueno del usuario)

**Solo trabajo abierto.** Lo terminado se QUITA de este documento (queda en
git: `git log -p PENDIENTE.md`). Versiones completas anteriores en
`docs/archive/`.

Reglas: `CLAUDE.md` (no editar `.tscn` a mano…) y `docs/design/UI_DESIGN.md`
(regla 5: **cero azul** en botones activos; lo activo como las pestañas de
Capas: gris elevado y borde fino). Pruebas e2e en la Huion (`--screen 1`);
suite unitaria y `test/run_debugger_check.sh` (0 avisos) antes de cada commit.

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

## 2. Funciones

Pedido del usuario (2026-11-29): herramientas de editor vectorial profesional.
HECHO (2026-11-29): efectos de forma en el panel Efectos con iconos (12),
impresión (Ctrl+P), Cuchillo / Tijeras / Borrador vectorial, Contornear
trazo, Recolorear ilustración, sectores de exportación; efectos de forma
también en trazos de pincel, textos y grupos (el usuario los probó en
pinceles y no hacían nada). Queda:

- **Efectos de forma**, mejoras: la sombra / apariencia se dibuja sobre la
  PRIMERA pieza cuando hay copias (repetición, espejo); los booleanos y el
  Constructor de formas usan el contorno base (como Illustrator sin expandir);
  faltan Afilar / trazo de potencia, Patrón a lo largo del trazado, Doblar,
  Envolvente con malla, Perspectiva, Boceto, Tramado, Interpolar subtrazados.
  Efectos de forma en IMÁGENES sueltas (salen en gris; dentro de un grupo
  la imagen no se deforma). La sombra de un GRUPO (LayerFx) aún usa el
  contorno sin los efectos de forma del grupo.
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
| VAL-40 | `letter_fx_e2e`: Esc no sale de la edición y la caja del texto cambia al salir (3 fallos; abierto desde antes) | Abierto |
| — | Inspector **Pro**: campos bajos fuera de la ventana sin desplazamiento (`paragraph_panel_e2e`: el campo de tamaño en y = 945 queda fuera; `inspector_keyboard_focus_e2e`: «Esquina ↗» → la «p» cambia a Párrafo). El panel Pro no tiene barra de desplazamiento | Abierto |
| — | `text_format_e2e`: falló en la batería y al repetirla una vez; pasa sola con el entorno limpio (sin otra ventana de Vectopen ni la tecla Esc atascada de ydotool) | Vigilar |

## 4. Solo el usuario

- **[usuario]** PLAT-08: interfaz para Android y tabletas (la APK es una vista
  previa).
- **[usuario]** Firmar los binarios de Windows y macOS (hace falta comprar un
  certificado).
