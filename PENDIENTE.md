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
| — | **Dibujar con todo a la vista.** 2 llamadas de dibujo por figura (relleno + trazo); Godot no agrupa polígonos de figuras distintas. Propuesta: con zoom pequeño y miles de figuras, dibujar cada página en una textura (SubViewport con el mismo world_2d) y mostrarla mientras no cambie; exige ocultar el contenido real (visibility_layer) | En curso |
| — | **Dormir páginas lejanas** (CullManager `stream_artboards`): apagado, nunca funcionó; probar con documentos de muchas páginas antes de activarlo | En curso |
| VAL-39 | 50 000 elementos en modo débil: hasta 3 GB (≈ 31 KB por elemento: nodo de Godot 2,6 KB, variables del script 5,7 KB, borde 2 KB, historial 2 KB) | Abierto |
| MEM-06 | Texto: ~35 KB por texto (nodo + Label oculto + texto nativo); el Label oculto lo usan 85 sitios | Abierto |

## 2. Funciones

- Luces: el **patrón del gobo** en SVG / PDF (hoy sale como luz puntual).
- VTP Preview: separar «decodificar a modelo de documento» de «instanciar
  nodos» (núcleo común editor / visor / futuro runtime web). Decisión de
  arquitectura: **acordar con el usuario** antes de empezar.

## 3. Defectos y pruebas abiertos

| ID | Fallo | Estado |
|---|---|---|
| — | Al cerrar queda 1 `RefCounted` sin liberar, creado DURANTE el cierre; descartados todos los scripts del proyecto y sus clases internas. Falta probar quitando autoloads (MCPRuntime, VectopenMCPServer) con el editor CERRADO (`project.godot`) | Abierto (menor) |
| — | `blur_quality_e2e` falla (también en la 0.2.3) | Abierto |
| — | Batería de regresión con ventana: quedan 135 de 196 pruebas por pasar (se paró por falta de memoria; cerrar Firefox antes) | Pendiente |

## 4. Solo el usuario

- **[usuario]** PLAT-08: interfaz para Android y tabletas (la APK es una vista
  previa).
- **[usuario]** Firmar los binarios de Windows y macOS (hace falta comprar un
  certificado).
