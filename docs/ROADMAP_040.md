# Vectopen 0.4.0 — Hoja de Ruta de Funciones Avanzadas

> Documento vivo de implementación incremental. Cada fase se entrega con código modular en `script_gdscript/`, UI directa en el lienzo (reduciendo dependencia de paneles) y pruebas automatizadas en Godot 4.7.

## Fase 1 — Fusión (`Blend`) 2.0 + Interpolación / 3D Falso sin capas + UI directa en lienzo ✅
- **Pasos ocultos en Capas**: todos los nodos `_blend_step` se marcan con `_vectopen_internal = true` (el panel Capas muestra 1 sola fila limpia; al pulsar *Expandir* vuelven a ser capas normales).
- **Interpolación de 1 solo objeto (`Blend.make_transform`)**: crea volumen **3D Falso**, extrusión degradada o estela cinética desde un único texto, figura o trazo (desplazamiento X/Y, escala final, rotación, color final perceptual OKLab, opacidad final, `front_on_top`, curvatura `bend`). Accesible con `Alt+clic` / doble clic en `BlendTool`.
- **Tiradores directos en el lienzo (`blend_handles.gd`)**: espina visible, tirador de profundidad/dirección 3D (`offset` con `Shift` a 45°), tirador ámbar de curvatura (`bend`), tirador cian de escala (`end_scale` / `mid_scale`) y píldora rápida `− N +` de pasos (`Shift+clic` ±10) directo en el lienzo con un único paso de deshacer.

## Fase 2 — Texto avanzado (En trazado universal · Dentro de polígono · Envolvente en lienzo) ✅
- **Texto dentro de cualquier polígono / forma (*Fluir en marco / Area Type*)**: cálculo de franjas horizontales dentro de polígonos convexos/cóncavos, círculos, estrellas y curvas cerradas; relleno interior (*padding*), alineación y reflujo en vivo.
- **Texto en trazado (`Path`) universal**: unir cualquier Texto + `VectorPath` / `VectorCircle` / `VectorStar` / `VectorPolygon`, vivo al editar los nodos del trazado, con tiradores ▶ / ◀ / ◆ en el lienzo.
- **Envolvente interactiva (`Envelope Warp`)**: presets de texto (*Bandera, Pez, Elevar, Arco superior/inferior, Perspectiva*) + malla 2×2 / 3×3 arrastrable directo en el lienzo.

## Fase 3 — Sistema Paramétrico de Geometría (CAD Vectorial) *(Prioridad alta)* ✅
- **Variables y expresiones del documento**: `ancho = alto * 1.5`, variables globales/locales con recálculo reactivo.
- **Motor de restricciones geométricas (solver iterativo)**: paralelo, perpendicular, tangente, distancia exacta, ángulo, radio, simetría e igualdad de longitudes.
- **Dimensiones inteligentes y relaciones entre objetos**: cotas editables directo en el lienzo; al cambiar una pieza, el resto conserva proporciones y distancias.
- **Detección inteligente**: sugiere automáticamente restricciones cuando dos geometrías casi coinciden.

## Fase 4 — Sistema de Materiales Vectoriales (`Vector Materials`) ✅
- **Biblioteca compartida de materiales 2D**: Metal (oro, plata, cromo), vidrio/transparencia, plástico, goma, madera, texturas procedurales, ruido/grano, relieves/biseles, reflejos/luces, sombras físicas y materiales animados.
- **Shader GPU unificado (`CanvasItem`)**: parámetros editables en vivo y compartidos entre múltiples objetos (editar un material actualiza todos los vinculados).

## Fase 5 — Deformación Inteligente por Topología (Malla + Nodos conmutables) ✅
- Deformación estructural con densidad de malla configurable, chinchetas (*pins*) en el lienzo, **zonas protegidas (máscara de rigidez)**, **simetría en vivo**, deformación multi-objeto conectado y prevención de auto-intersecciones.
- Conmutación limpia entre **modo Malla** y **modo Nodos**.

## Fase 6 — Diseño Responsivo y Restricciones de Composición ✅
- Presets adaptativos: **A4, A3, Móvil, Tablet, Pantalla panorámica, Cartel publicitario**.
- Reglas de composición por objeto: mantener márgenes y distancias, cambiar orientación, reorganizar columnas, ocultar elementos secundarios por tamaño, escalar tipografía y reordenar imagen + texto automáticamente.
