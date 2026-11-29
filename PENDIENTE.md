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
Orden propuesto: A (base) → B → C → resto.

### A. Efectos de trazado en vivo (como los LPE de Inkscape)
Pila NO destructiva por objeto (se guardan en el .vtc, se reordenan, se
apagan y «Aplicar» los convierte en trazado normal). Muchas herramientas de B
y D salen de aquí como un efecto más:
- Desplazar (offset) · Esquinas (redondear / biselar por nodo) · Afilar
  (taper) / trazo de potencia (anchura variable editable en el lienzo)
- Patrón a lo largo del trazado · Doblar (bend) · Envolvente / deformar
  (arco, onda, bandera, malla) · Perspectiva
- Rotar copias · Simetría / espejo · Repetición (radial, cuadrícula)
- Aspereza (roughen) · Boceto (sketch) · Tramado (hatches) · Interpolar
  subtrazados · Nudo (knot) · Medir segmentos
- Panel «Efectos de trazado» con la lista; tiradores en el lienzo

### B. Sistema de impresión (no existe)
- Diálogo propio: impresora, copias, páginas (todas / rango / actual),
  tamaño y orientación, ajustar / escala 100 % / mosaico para carteles,
  marcas de corte y sangrado, vista previa
- Por debajo: el documento se exporta a PDF (ya existe) y se manda al
  sistema: Linux y macOS con CUPS (`lpstat` para la lista, `lp -d` para
  imprimir); Windows con su cola de impresión (PowerShell o una pequeña
  función nativa)
- Ctrl+P; recordar la última impresora y ajustes

### C. Edición de trazados (destructivas, del día a día)
- Contornear trazo (cualquier borde → figura; hoy solo trazos de pincel)
- Cuchillo y Tijeras · Borrador vectorial para figuras
- Herramienta Anchura (si no sale ya de A)

### D. Color profesional
- Degradado de malla / libre · Recolorear ilustración (todos los colores de
  la selección a la vez, armonías)
- CMYK real, tintas planas, sobreimpresión y PDF/X para imprenta (enlaza con B)

### E. Tipografía
- Texto que rodea objetos · Funciones OpenType en el panel (ligaduras,
  versalitas, numerales, alternativas)

### F. Flujo de trabajo
- Componentes con variantes (sobre Símbolos) · Sectores de exportación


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
