# VECTOPEN v0.3.3
## Pattern Studio, Procedural Pattern Art & 3D Human Reference Studio

**Proyecto:** Vectopen  
**Versión objetivo:** 0.3.3  
**Tipo:** Propuesta técnica y funcional  
**Estado:** Planificación de desarrollo  
**Tecnología actual:** Godot 4.x / GDScript  
**Objetivo:** Ampliar las herramientas creativas, generativas y de referencia anatómica sin comprometer el rendimiento del editor.

---

# 1. Objetivos de la versión 0.3.3

La versión 0.3.3 propone ampliar Vectopen mediante tres áreas principales:

1. Mejorar el panel Pattern con dos espacios de trabajo independientes.
2. Incorporar un sistema de generación artística procedural.
3. Investigar e integrar Google GNM como módulo opcional de referencias humanas 3D.

La prioridad es mantener una arquitectura modular, ligera y extensible.

# 2. Pattern Studio

## 2.1. Organización de la interfaz

El panel Pattern tendrá dos pestañas:

- **Pattern**
- **Procedural Pattern Art**

Ambas compartirán el espacio de trabajo, pero utilizarán motores independientes.

## 2.2. Pestaña Pattern

Orientada a crear, organizar y editar patrones gráficos tradicionales.

Tipos de patrones:

- Geometric Pattern
- Decorative Pattern
- Floral Pattern
- Grid Pattern
- Checkerboard
- Ornamental Pattern
- Symmetrical Pattern
- Repeating Pattern
- Tessellation
- Seamless Pattern

Propiedades configurables:

- Scale
- Rotation
- Spacing
- Repeat X / Y
- Offset X / Y
- Horizontal / Vertical
- Symmetry
- Tile Size

Objetivo: facilitar la creación de patrones repetitivos y composiciones geométricas para ilustración y diseño gráfico.

# 3. Procedural Pattern Art

## 3.1. Concepto

Crear un entorno de generación artística mediante algoritmos matemáticos, geometría, ruido y sistemas de distribución.

No depender de inteligencia artificial generativa. Los resultados deben generarse mediante algoritmos reproducibles y parámetros controlables.

## 3.2. Catálogo de generadores

**A. Halftone y puntos**
- Classic Halftone
- Radial Halftone
- Linear Halftone
- Wave Halftone
- Concentric Halftone
- Spiral Halftone
- Stochastic Halftone
- Voronoi Dots
- Hexagonal Halftone
- 3D Halftone
- Dot Matrix
- Organic Dot Field
- Stippling

**B. Geometría**
- Tessellation
- Guilloché
- Geometric Pattern
- Op Art

**C. Sistemas orgánicos**
- Voronoi Cells
- Perlin Noise
- Reaction-Diffusion
- Fractal Pattern

**D. Líneas y movimiento**
- Contour Lines
- Flow Field
- Moiré
- String Art

**E. Volumen y profundidad**
- Low Poly
- Isometric Pattern
- Wireframe
- Parametric Design

## 3.3. Controles universales

Los generadores deben disponer de parámetros configurables según sus necesidades:

| Parámetro | Función |
|---|---|
| Seed | Control de aleatoriedad reproducible |
| Scale | Tamaño |
| Density | Densidad |
| Complexity | Complejidad |
| Frequency | Frecuencia |
| Amplitude | Intensidad |
| Rotation | Rotación |
| Randomness | Variación aleatoria |
| Spacing | Separación |
| Contrast | Contraste |

No todos los parámetros deben aparecer en todos los generadores. La interfaz mostrará únicamente los controles compatibles.

## 3.4. Motor procedural

Se propone separar los generadores del núcleo del editor.

**PatternEngine**
- Repetición.
- Simetría.
- Mosaicos.
- Distribución geométrica.

**ProceduralArtEngine**
- Generadores matemáticos.
- Distribución de puntos.
- Campos vectoriales.
- Sistemas fractales.
- Ruido procedural.
- Simulaciones gráficas.

## 3.5. Sistemas de salida

Tres modalidades de generación:

1. **Procedural Vector:** creación de curvas Bézier, formas y objetos vectoriales editables.
2. **Procedural Raster:** generación de texturas e imágenes basadas en píxeles.
3. **Procedural Shader:** generación de efectos mediante GPU cuando resulte conveniente.

Prioridad: conservar los parámetros originales y permitir regenerar, modificar y editar los resultados.

La conversión a vectores debe realizarse mediante geometría real o trazado, no simplemente cambiando la extensión de una imagen.

# 4. Google GNM – 3D Human Reference Studio

## 4.1. Descripción

Investigar la integración del ecosistema Google GNM (Generative aNthropometric Model) como herramienta complementaria de ilustración y referencias anatómicas.

GNM ofrece modelos humanos paramétricos 3D que permiten modificar geometría, identidad estadística, expresiones faciales y articulaciones.

Componentes:

- GNM Head: modelo paramétrico de cabeza y rostro.
- GNM Body: modelo unificado de cuerpo, cabeza y manos, actualmente en versión preliminar.
- GNM Head Prediction: sistema de reconstrucción y ajuste de cabezas 3D a partir de imágenes y vídeos.

Repositorio oficial: https://github.com/google/GNM

## 4.2. Funcionalidades propuestas

**A. Human Anatomy Reference**
- Generación de referencias anatómicas.
- Modificación de proporciones corporales.
- Visualización de diferentes tipos de cuerpos.
- Referencias de manos y extremidades.

**B. Head & Face Studio**
- Generación de cabezas.
- Modificación de rasgos faciales.
- Control de expresiones.
- Visualización de ojos, dientes y lengua.

**C. Pose Reference**
- Manipulación de articulaciones.
- Posiciones corporales.
- Referencias de movimiento.
- Diferentes ángulos de cámara.

**D. 3D to Vector Reference**
- Extracción de siluetas.
- Extracción de contornos.
- Generación de líneas estructurales.
- Conversión de contornos a curvas Bézier.
- Exportación de referencias vectoriales SVG.

## 4.3. Flujo de trabajo

1. Abrir 3D Human Reference Studio.
2. Seleccionar GNM Head o GNM Body.
3. Modificar anatomía, proporciones y expresiones.
4. Ajustar la pose y la cámara.
5. Generar una referencia visual.
6. Extraer siluetas o contornos.
7. Convertir los trazados en elementos vectoriales editables.
8. Continuar la ilustración dentro de Vectopen.

Importante: la extracción vectorial será una herramienta de procesamiento adicional de Vectopen. GNM no genera directamente ilustraciones SVG.

## 4.4. Arquitectura de integración

GNM debe mantenerse como módulo externo y opcional.

Propuesta:

- Mantener GNM fuera del núcleo de Vectopen.
- Investigar un adaptador de comunicación independiente.
- Separar el procesamiento Python del editor Godot.
- Evitar cargar dependencias de GNM al iniciar Vectopen.
- Permitir activar y desactivar el módulo.
- Estudiar intercambio de geometría mediante formatos 3D compatibles.
- Permitir exportar referencias y trazados al documento vectorial.

**Requisitos conocidos de GNM:**

- Python 3.12 o superior.
- Implementaciones compatibles con NumPy, JAX, PyTorch y TensorFlow.
- Licencia Apache 2.0.
- GNM Body utiliza una malla unificada de 37.105 vértices.
- GNM Body es una versión preliminar sin pose correctives entrenados.
- Los modelos generan geometría sin cabello, ropa ni texturas fotográficas.

Por tanto, GNM debe considerarse una herramienta de referencia anatómica, no un sustituto de un motor de ilustración o animación completo.

# 5. Arquitectura general propuesta

Separar los componentes para facilitar su mantenimiento y evolución.

| Módulo | Responsabilidad |
|---|---|
| PatternEngine | Patrones tradicionales |
| ProceduralArtEngine | Arte generativo procedural |
| GeometryEngine | Operaciones geométricas |
| NoiseEngine | Ruido matemático |
| VectorFieldEngine | Campos vectoriales |
| FractalEngine | Generación fractal |
| ParametricEngine | Geometría paramétrica |
| GNMAdapter | Comunicación con Google GNM |
| VectorTraceEngine | Extracción de contornos y curvas |
| ExportEngine | Exportación de resultados |

Los motores deben poder evolucionar independientemente.

# 6. Rendimiento y compatibilidad

Uno de los objetivos fundamentales de Vectopen es mantener un editor ligero y compatible con equipos de diferentes capacidades.

Requisitos:

- No cargar módulos opcionales innecesariamente.
- Evitar dependencias pesadas en el arranque.
- Separar procesamiento CPU y GPU.
- Permitir generación por lotes.
- Evitar bloquear la interfaz durante operaciones largas.
- Utilizar shaders solamente cuando aporten ventajas reales.
- Permitir exportaciones vectoriales editables.
- Mantener una alternativa raster cuando la vectorización no sea adecuada.

GNM tendrá requisitos adicionales y no será obligatorio para utilizar Pattern Studio.

# 7. Prioridades de desarrollo

**Prioridad 1 — Pattern Studio**
- Añadir las dos pestañas.
- Organizar los patrones tradicionales.
- Crear la interfaz de selección y propiedades.
- Implementar PatternEngine.

**Prioridad 2 — Procedural Pattern Art**
- Implementar los generadores básicos.
- Añadir Seed y controles universales.
- Incorporar Halftone, Voronoi, Fractal y Flow Field.
- Añadir regeneración y edición de parámetros.
- Implementar salidas vectoriales y raster.

**Prioridad 3 — Google GNM**
- Estudiar GNM Head.
- Evaluar GNM Body.
- Crear una prueba de integración externa.
- Probar visualización y manipulación 3D.
- Investigar extracción de contornos.
- Evaluar conversión a SVG.

La integración de GNM debe considerarse experimental hasta completar las pruebas de rendimiento, compatibilidad y experiencia de usuario.

# 8. Criterios de aceptación

> Estado a 29-12-2026: hecho y probado en local, sin publicar. GNM, en `EVALUACION_GNM.md`: Head se ha estudiado sin integrarlo, porque Body ya trae la cabeza. La salida por shader se ha dejado fuera: hay salida vectorial y de imagen.

La versión 0.3.3 deberá cumplir los siguientes objetivos funcionales:

- [x] Panel Pattern con dos pestañas independientes.
- [x] PatternEngine separado de ProceduralArtEngine.
- [x] Catálogo organizado de generadores.
- [x] Parámetros editables por generador.
- [x] Seed reproducible.
- [x] Regeneración sin perder la configuración.
- [x] Exportación de resultados vectoriales cuando corresponda.
- [x] Exportación raster.
- [x] Prueba funcional de generación procedural.
- [x] Evaluación de GNM Head.
- [x] Evaluación de GNM Body.
- [x] Prototipo de referencia anatómica 3D.
- [x] Investigación de extracción de siluetas y contornos.
- [x] Comprobación de que los módulos opcionales no perjudican el arranque del editor.

# 9. Resultado esperado

Vectopen v0.3.3 pretende ampliar el editor hacia un entorno de diseño gráfico, geometría generativa y creación de referencias visuales.

La combinación de patrones tradicionales, arte procedural y referencias humanas 3D puede ofrecer nuevas posibilidades creativas sin convertir Vectopen en un programa excesivamente pesado.

**Principio de desarrollo:** modularidad, edición no destructiva, generación reproducible, compatibilidad y rendimiento.

---

**Documentación técnica de referencia**

- Google GNM: https://github.com/google/GNM
- GNM Body: https://google.github.io/GNM/body/
- Licencia: Apache 2.0.
- Vectopen: https://github.com/malabo1990/-vectopen

**Documento de planificación de Vectopen v0.3.3.**

*Este documento define una propuesta de funcionalidades y arquitectura. No implica que las características estén ya implementadas ni que formen parte de una versión publicada.*
