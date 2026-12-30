# Vectopen 0.3.x — hoja de ruta (decidida el 2026-12-15)

Filosofía: **algoritmos, no IA generativa**. Geometría real (nodos, Bézier,
rellenos, trazos), reproducible (semilla), rápida, sin internet ni créditos.
Todo no destructivo cuando se pueda: el objeto guarda sus parámetros y se
edita siempre; «Convertir en trazados» lo vuelve objetos normales.
Diferencia con Graphite: tiradores en el lienzo, no grafo de nodos, y todo
funciona con texto, pincel, 3D, materiales, luces y filtros.

Lo de InDesign (estilos de párrafo/carácter, documentos largos) va en **0.4**.

## 0.3.2 — Párrafo completo + pulido
**Publicada el 2026-12-24.** Hecho: espacio entre párrafos, sangrías, letra
capital, viñetas, numeración, tabuladores y F11. Fuera del plan entraron también el
texto en curva con todas las herramientas, los contenedores, los efectos en grupos y la
exportación igual al lienzo (`docs/releases/0.3.2.md`).
**Sin hacer**: guiones al partir palabras, retícula base y parte de las traducciones.

- Espacio antes / después de párrafo.
- Letra capital (drop cap).
- Viñetas y numeración.
- Tabulaciones.
- Guiones al partir palabras (por idioma).
- Retícula base (baseline grid).
- Ya existe: alineación/justificado, sangrías, interlineado, columnas, enlazar marcos.
- Pulido: ventana nunca arranca en pantalla completa + F11 (hecho);
  traducción zh_TW de yoyomaimai (issue #10); textos sin traducir (hecho el
  2026-12-29 para la 0.3.3: unos 850 textos; quedan mensajes sueltos) (panel
  Tableta, tarjeta de clic derecho, «Colocar vinculado», pista del buscador,
  «fuera del artboard», «Dimensiones»); triángulo de «Tipo por esquina».

## 0.3.3 — Repetición y distribución
**Publicada el 2026-12-30** (`docs/releases/0.3.3.md`). Adelanta casi toda la 0.3.4
(recortar, unión inteligente, simplificar, suavizar, desplazar y relleno inteligente)
y buena parte de la 0.3.5 (generadores). **Sin hacer**: guiones y retícula base.

Nota (2026-12-29): el usuario pide seguir con este bloque: entra en la 0.3.3
junto con los arreglos de `docs/releases/0.3.3.md`. «Repetir» y su enlace con
las variables CAD, hechos. También Pattern Studio, armonías de color y arte
procedural (`PROPUESTA_033_PATTERN_STUDIO_GNM.md`), que adelanta casi todo el
bloque 0.3.5: queda de él el L-System y deformar con ruido. Y de la parte 3D:
«Contornos a vector» y el maniquí nuevo, la Persona 3D, ya de serie (`EVALUACION_GNM.md`).

Un objeto «Repetir» en vivo con tiradores: cuadrícula, radial, espejo,
a lo largo de un trazado (adaptado a esquinas), aleatorio con disco de
Poisson (sin solaparse, semilla). Clones/instancias de símbolos. Enlazable a
variables CAD («copias = ancho / 40»). Paletas matemáticas (armonías).

## 0.3.4 — Motor de trazados
Nota (2026-12-30): adelantado a la 0.3.3 a petición del usuario: simplificar, suavizar,
curvas paralelas y offset dinámico, además de Recortar y Unión inteligente.
También el Relleno inteligente (zonas cerradas por líneas): `script_gdscript/shapes/fill/`.
Quedan: reconstruir, redondear esquinas en el lienzo, simetrizar y
reconocer formas. Se hacen sobre `script_gdscript/shapes/paths/`.

Simplificar, reconstruir, suavizar (Chaikin), redondear esquinas en el
lienzo, curvas paralelas, offset dinámico, simetrizar, reconocer formas
(círculo/rectángulo/estrella dibujados a mano → perfectos).

## 0.3.5 — Generadores abstractos
Objeto «Generador» común (parámetros + semilla + tiradores + convertir en
trazados). Voronoi y Delaunay (Godot trae triangulate_delaunay), teselaciones,
L-System, fractales, ruido Perlin/Simplex (FastNoiseLite) para deformar,
marching squares, proyección isométrica.

## 0.3.6 — Generadores de naturaleza (sobre el motor de 0.3.5)
Primera tanda (vectorial de verdad, rápida):
- Árbol: L-System + Bézier con trazo de ancho variable (ramas, profundidad,
  ángulo, variación, hojas). Tipos: ramificado, pino, palmera, seco.
- Planta: hoja, flor (filotaxis, ángulo áureo), hierba, helecho (fractal),
  enredadera a lo largo de un trazado.
- Nube: unión de círculos (Clipper) + contorno con ruido; cúmulo, estrato,
  cirro, estilizada.
- Terreno: crestas con ruido 1D en capas, color por profundidad (montañas,
  colinas, dunas, islas).
- Rocas y cristales: celdas Voronoi + desplazamiento.
- Agua: olas (seno + ruido), ondas concéntricas, río a lo largo de un trazado.
- Cielo: estrellas (Poisson), luna, sol, rayo (desplazamiento del punto medio).
- Decoración: mandala, guilloche, espirógrafo.
Más adelante (0.4+): fuego/humo por partículas, reacción-difusión,
simulación de fluidos, ciudades, galaxias/nebulosas (campos raster →
marching squares; más costoso).

## Calendario estimado (calculado el 2026-12-15)
Ritmo real en GitHub: 7 versiones en 48 días (0.2.0-alpha 28-oct → 0.3.1
14-dic), una cada 7 días; las grandes tardaron 14 (0.2.3 → 0.2.4).
«Ritmo actual» = 1 semana por versión pequeña; «con margen» = +50 %,
Navidad y trabajo en paralelo con IHTML.

| Versión | Contenido | Ritmo actual | Con margen |
|---|---|---|---|
| 0.3.2 | Párrafo completo + pulido | 21-dic-2026 | 3-ene-2027 |
| 0.3.3 | Repetición y distribución | 28-dic-2026 | 17-ene-2027 |
| 0.3.4 | Motor de trazados | 4-ene-2027 | 31-ene-2027 |
| 0.3.5 | Generadores abstractos | 11-ene-2027 | 14-feb-2027 |
| 0.3.6 | Naturaleza procedural (2 semanas) | 25-ene-2027 | 7-mar-2027 |
| 0.4.0 | Documento tipo InDesign (3 semanas) | 15-feb-2027 | 4-abr-2027 |
| 0.5.0 | Generadores pesados: fuego, humo, fluidos, ciudades, galaxias (3 semanas) | 8-mar-2027 | 2-may-2027 |
