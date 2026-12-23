// =============================================================================
// RUTA: res://script_gdscript/utils/regla_contraste.gdshader
// CONTRASTE AUTOMÁTICO de guías y rayas de la regla: mira el color que hay
// DETRÁS de cada punto y aclara u oscurece la línea lo justo para llegar al
// contraste pedido (4,5 : 1, el mínimo de texto de las WCAG). Una misma línea
// puede ser clara sobre el lienzo oscuro y oscura sobre la página blanca.
// =============================================================================
shader_type canvas_item;
render_mode unshaded;

uniform sampler2D pantalla : hint_screen_texture, repeat_disable, filter_linear;
uniform bool automatico = true;
uniform bool tinta = false;       // rayas y números: directamente blanco o negro
uniform float objetivo = 4.5;

float a_lineal(float c) {
	return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4);
}

float luminancia(vec3 c) {
	return 0.2126 * a_lineal(c.r) + 0.7152 * a_lineal(c.g) + 0.0722 * a_lineal(c.b);
}

float contraste(float a, float b) {
	return (max(a, b) + 0.05) / (min(a, b) + 0.05);
}

void fragment() {
	if (automatico) {
		// media de los alrededores: sin motas al pasar por letras o bordes
		vec2 p = SCREEN_PIXEL_SIZE * 5.0;
		vec3 f = texture(pantalla, SCREEN_UV).rgb * 2.0;
		f += texture(pantalla, SCREEN_UV + vec2(p.x, 0.0)).rgb;
		f += texture(pantalla, SCREEN_UV - vec2(p.x, 0.0)).rgb;
		f += texture(pantalla, SCREEN_UV + vec2(0.0, p.y)).rgb;
		f += texture(pantalla, SCREEN_UV - vec2(0.0, p.y)).rgb;
		float l = luminancia(f / 6.0);
		vec3 meta = l > 0.179 ? vec3(0.0) : vec3(1.0);
		vec3 c = COLOR.rgb;
		if (tinta) {
			c = meta;
		} else {
			for (int i = 1; i <= 10; i++) {
				if (contraste(luminancia(c), l) >= objetivo) {
					break;
				}
				c = mix(COLOR.rgb, meta, float(i) / 10.0);
			}
		}
		COLOR = vec4(c, COLOR.a);
	}
}
