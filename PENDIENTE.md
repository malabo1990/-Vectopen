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

- **[usuario 2026-11-29]** La sombra y el desenfoque se ven OPACOS: deben verse
  transparentes (dejar ver lo de detrás). Hacer después de la lista 1–6.


## 3. Defectos y pruebas abiertos

| ID | Fallo | Estado |
|---|---|---|
| — | Al cerrar queda 1 `RefCounted` (referencias 0). Acotado (clean_exit_e2e con QUIT_AT_FRAME, QUIT_DIRECT, FREE_AUTOLOADS, FREE_NODES): nace al TERMINAR las fases de arranque (fotograma 40–50); no es ningún autoload, ni los paneles de las fases, ni el camino de cierre, ni las clases nativas sueltas. Inofensivo | Abierto (menor) |
| — | `text_format_e2e` falla (3: Escape sale de edición, Ctrl+Alt+. grosor, Ctrl+arrastre de esquina) también SIN los cambios de hoy | Abierto |
| — | Batería de regresión con ventana: quedan 135 de 196 pruebas por pasar (se paró por falta de memoria; cerrar Firefox antes) | Pendiente |

## 4. Solo el usuario

- **[usuario]** PLAT-08: interfaz para Android y tabletas (la APK es una vista
  previa).
- **[usuario]** Firmar los binarios de Windows y macOS (hace falta comprar un
  certificado).
