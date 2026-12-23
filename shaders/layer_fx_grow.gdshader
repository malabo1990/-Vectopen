// Silueta de unas letras engordada en la GPU (contorno y sombra de grupo).
// La malla es UNA por texto (layer_fx.gd, _band_mesh): cada vértice del borde trae
// en UV hacia dónde crece. El grosor llega en el color de cada copia (rojo =
// grosor, verde = borde suavizado, en unidades de la pieza): cambiarlo, o cambiar
// los pasos de una fusión 3D, no calcula nada en el procesador.
shader_type canvas_item;

uniform vec4 u_ink = vec4(1.0);
varying float cover;

void vertex() {
	// color del vértice: R crece, G borde suavizado, A opaco (0 en el filo)
	VERTEX += UV * (COLOR.r + COLOR.g);
	cover = COLOR.a;
}

void fragment() {
	COLOR = vec4(u_ink.rgb, u_ink.a * clamp(cover, 0.0, 1.0));
}
