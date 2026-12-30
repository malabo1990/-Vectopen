# Persona del maniquí 3D

`person.res` sale del modelo **GNM Body 4.0** de Google
(https://github.com/google/GNM, https://huggingface.co/google/gnm-v4), licencia
**Apache 2.0**: ver `LICENSE-APACHE-2.0.txt`. Sin relación con Google ni aval suyo.

**Versión modificada**: tres mallas con menos puntos (14.000, 4.500 y 1.200 en vez
de 37.105), 34 ajustes con nombre en vez de 735 parámetros, y números redondeados
y comprimidos. De 79 MB a menos de 1 MB.

Rehacerlo (hace falta `gnm_body.npz`, que no está en el repositorio):
`tools/person3d/bake.py` y después `tools/person3d/to_res.gd`. Lo usa
`script_gdscript/shapes/person3d.gd`.
