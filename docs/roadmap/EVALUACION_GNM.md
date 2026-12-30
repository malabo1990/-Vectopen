# Evaluación de Google GNM para Vectopen (29-12-2026)

Responde a la parte 4 de `PROPUESTA_033_PATTERN_STUDIO_GNM.md`. Hecho y probado
en local; sin publicar.

## Conclusión
GNM Body sirve y se usa **sin Python**. Primero fue un complemento que descargaba
el modelo entero (79 MB). A petición del autor, ahora **es la figura de serie** del
maniquí 3D, en una versión propia de menos de 1 MB. El complemento se ha retirado.

## La versión de serie
- `assets/models/person/person.res` (953 KB), hecho con `tools/person3d`.
- Tres mallas: 14.000, 4.500 y 1.200 puntos; se dibuja la que toca según el tamaño.
- Diferencia media con el original: 0,9 mm (cuerpo y cara) en la malla grande.
- Leerla: 18 ms, solo al usar la primera persona. Mover un ajuste: unos 8 ms.
- Los documentos de antes conservan la figura que tenían.

## Qué es
- **GNM Body 4.0** (vista previa, 21-12-2026): cuerpo, cara y manos en un solo
  modelo. 37.105 vértices, 74.000 triángulos, 352 parámetros de identidad, 383 de
  expresión y 64 articulaciones. Licencia Apache 2.0, código y modelo.
- **GNM Head**: solo la cabeza (17.821 vértices), con las mismas 383 expresiones.
  Estudiado, no integrado: Body ya incluye la cabeza.
- **GNM Head Prediction**: saca la cabeza de una foto. Descartado: necesita
  Python y librerías pesadas, y es IA sobre fotos de personas.

## Qué se comprobó con el modelo entero (complemento, ya retirado)
- El paquete oficial pide Python 3.12 y TensorFlow. No hace falta: el modelo es
  una suma lineal. Rehecho en GDScript, la diferencia máxima con el código de
  Google es de 0,009 mm.
- Descarga de 79 MB una sola vez, comprobada con su SHA-256. Preparar: unos 3 s en
  segundo plano, sin parar la ventana (fotograma más largo: 76 a 104 ms).
- Mover un deslizador: unos 25 ms. En disco quedan 13 MB.
- 34 deslizadores con nombre (altura, hombros, mandíbula, sonrisa, puño…) en vez de
  735 números sin significado. Sacados del modelo por mínimos cuadrados.
- El documento guarda los ajustes, no la malla. Sin el complemento se ve el
  maniquí de serie con la misma pose.
- Arranque: el complemento no lee el modelo hasta que se usa una persona.

## Contornos a vector
Para maniquíes, figuras 3D y modelos con volumen. Dibuja lo que se ve desde la cámara:
silueta y líneas, como curvas Bézier editables, sin las líneas tapadas.
Entre 0,3 y 0,6 s; la figura de GNM (74.000 triángulos), hasta 0,9 s.

## Límites
- Es una vista previa: Google puede cambiarla.
- Sin correcciones por pose: en flexiones extremas la articulación pierde volumen.
- Cuerpo sin pelo ni ropa, y solo de adultos.
- El pulgar del puño no llega a cerrarse del todo sobre los dedos.
