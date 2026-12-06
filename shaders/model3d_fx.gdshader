// =============================================================================
// EFECTOS DE CAPA SOBRE UN MODELO 3D (VectorModel3D). El modelo se ve como
// una imagen con alfa (su render): los efectos siguen su SILUETA real, no su
// recuadro. Un canvas item por efecto, con este shader:
//   0 sombra paralela (detrás)        1 contorno (detrás, solo fuera)
//   2 sombra interior (delante)       3 resplandor interior (delante)
//   4 superposición de color          5 superposición de degradado
//   6 desenfoque (sustituye al dibujo del modelo)
// El quad cubre el recuadro del modelo + margen; UV del quad → UV del render.
// =============================================================================
shader_type canvas_item;
render_mode blend_mix;

uniform sampler2D u_tex : filter_linear_mipmap, repeat_disable;
uniform sampler2D u_grad : filter_linear, repeat_disable;
uniform int u_mode = 0;
uniform vec2 u_quad_pos;      // quad (espacio local del modelo)
uniform vec2 u_quad_size;
uniform vec2 u_rect_pos;      // recuadro del modelo (espacio local)
uniform vec2 u_rect_size;
uniform vec2 u_tex_size = vec2(256.0);
uniform vec2 u_offset = vec2(0.0);   // px locales
uniform float u_blur = 0.0;          // px locales (σ = blur / 2)
uniform float u_spread = 0.0;        // 0..1
uniform float u_width = 2.0;         // contorno, px locales
uniform vec4 u_color : source_color = vec4(0.0, 0.0, 0.0, 0.5);
uniform float u_opacity = 1.0;

float alpha_at(vec2 uv, float lod) {
	if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0) {
		return 0.0;
	}
	return textureLod(u_tex, uv, lod).a;
}

// alfa desenfocado: rejilla 9×9 sobre el mip en el que σ ≈ 1,5 texels
float alpha_blur(vec2 uv, float sigma_tx) {
	if (sigma_tx < 0.3) {
		return alpha_at(uv, 0.0);
	}
	float lod = max(0.0, log2(sigma_tx / 1.5));
	vec2 st = (0.75 * sigma_tx) / u_tex_size;
	float acc = 0.0;
	float ws = 0.0;
	for (int j = -4; j <= 4; j++) {
		for (int i = -4; i <= 4; i++) {
			vec2 o = vec2(float(i), float(j));
			float w = exp(-0.28125 * dot(o, o));
			acc += alpha_at(uv + o * st, lod) * w;
			ws += w;
		}
	}
	return acc / ws;
}

// color premultiplicado desenfocado (sin halos oscuros en el borde)
vec4 color_blur(vec2 uv, float sigma_tx) {
	float lod = max(0.0, log2(max(sigma_tx, 0.3) / 1.5));
	vec2 st = (0.75 * max(sigma_tx, 0.3)) / u_tex_size;
	vec4 acc = vec4(0.0);
	float ws = 0.0;
	for (int j = -4; j <= 4; j++) {
		for (int i = -4; i <= 4; i++) {
			vec2 o = vec2(float(i), float(j));
			float w = exp(-0.28125 * dot(o, o));
			vec2 q = uv + o * st;
			vec4 c = (q.x < 0.0 || q.y < 0.0 || q.x > 1.0 || q.y > 1.0) ? vec4(0.0) : textureLod(u_tex, q, lod);
			acc += vec4(c.rgb * c.a, c.a) * w;
			ws += w;
		}
	}
	acc /= ws;
	return acc.a > 0.0001 ? vec4(acc.rgb / acc.a, acc.a) : vec4(0.0);
}

void fragment() {
	vec2 local = u_quad_pos + UV * u_quad_size;
	vec2 uv = (local - u_rect_pos) / u_rect_size;
	float tx_per_px = u_tex_size.x / max(u_rect_size.x, 1.0);
	float sigma_tx = u_blur * 0.5 * tx_per_px;
	if (u_mode == 0) {
		vec2 suv = (local - u_offset - u_rect_pos) / u_rect_size;
		float a = alpha_blur(suv, sigma_tx);
		a = clamp(a / max(1.0 - u_spread, 0.02), 0.0, 1.0);
		COLOR = vec4(u_color.rgb, u_color.a * a);
	} else if (u_mode == 1) {
		// dilatación: máximo del alfa en un disco de radio = ancho
		float r = u_width * tx_per_px;
		float a = alpha_at(uv, 0.0);
		for (int k = 0; k < 24; k++) {
			float ang = 6.2831853 * float(k) / 24.0;
			vec2 d = vec2(cos(ang), sin(ang)) / u_tex_size;
			a = max(a, alpha_at(uv + d * r, 0.0));
			a = max(a, alpha_at(uv + d * r * 0.5, 0.0));
		}
		COLOR = vec4(u_color.rgb, u_color.a * smoothstep(0.05, 0.5, a));
	} else if (u_mode == 2) {
		float inside = alpha_at(uv, 0.0);
		vec2 suv = (local - u_offset - u_rect_pos) / u_rect_size;
		float b = alpha_blur(suv, max(sigma_tx, 0.5));
		b = clamp(b / max(1.0 - u_spread, 0.02), 0.0, 1.0);
		COLOR = vec4(u_color.rgb, u_color.a * (1.0 - b) * inside);
	} else if (u_mode == 3) {
		float inside = alpha_at(uv, 0.0);
		float b = alpha_blur(uv, max(sigma_tx, 0.5));
		COLOR = vec4(u_color.rgb, u_color.a * u_opacity * clamp((1.0 - b) * 1.6, 0.0, 1.0) * inside);
	} else if (u_mode == 4) {
		float inside = alpha_at(uv, 0.0);
		COLOR = vec4(u_color.rgb, u_color.a * u_opacity * inside);
	} else if (u_mode == 5) {
		// la textura del degradado ya lleva el ángulo (text_fx._gradient_texture)
		float inside = alpha_at(uv, 0.0);
		vec4 g = texture(u_grad, clamp(uv, 0.0, 1.0));
		COLOR = vec4(g.rgb, g.a * u_opacity * inside);
	} else {
		COLOR = color_blur(uv, sigma_tx);
	}
}
