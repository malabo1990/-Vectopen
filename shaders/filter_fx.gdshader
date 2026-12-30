// =============================================================================
// FILTROS (pestaña "Filtros" del panel Efectos) — UN pase por objeto.
// Se aplica como material de un canvas group que contiene el render real del
// objeto (figura, texto, imagen…): `st` es ese render (premultiplicado).
// Todo se ancla en coordenadas LOCALES del objeto (u_s2l / u_l2s), así el
// grano, el pixelado o el semitono no "nadan" al mover / hacer zoom.
// Orden fijo: glitch → pixelado → (semitono | aberración cromática) →
//             duotono → grano → neón (brillo por debajo).
// =============================================================================
shader_type canvas_item;
render_mode unshaded;

uniform sampler2D st : hint_screen_texture, filter_linear_mipmap, repeat_disable;

#include "res://shaders/fx_gauss_tex.gdshaderinc"

// pantalla (px del render) <-> local del objeto
uniform vec2 u_l2s_x = vec2(1.0, 0.0);
uniform vec2 u_l2s_y = vec2(0.0, 1.0);
uniform vec2 u_l2s_o = vec2(0.0);
uniform vec2 u_s2l_x = vec2(1.0, 0.0);
uniform vec2 u_s2l_y = vec2(0.0, 1.0);
uniform vec2 u_s2l_o = vec2(0.0);
uniform float u_zoom = 1.0;

uniform bool u_gl_on = false;
uniform float u_gl_amount = 0.35;
uniform float u_gl_shift = 12.0;
uniform float u_gl_band = 6.0;
uniform float u_gl_seed = 1.0;

uniform bool u_px_on = false;
uniform float u_px_size = 8.0;

uniform bool u_ca_on = false;
uniform float u_ca_amount = 3.0;
uniform float u_ca_angle = 0.0;

uniform bool u_ht_on = false;
uniform float u_ht_cell = 8.0;
uniform float u_ht_angle = 0.785398;
uniform float u_ht_scale = 1.0;

uniform bool u_duo_on = false;
uniform vec4 u_duo_dark : source_color = vec4(0.10, 0.05, 0.35, 1.0);
uniform vec4 u_duo_light : source_color = vec4(1.0, 0.55, 0.35, 1.0);
uniform float u_duo_mix = 1.0;

uniform bool u_gr_on = false;
uniform float u_gr_amount = 0.25;
uniform float u_gr_size = 1.0;
uniform bool u_gr_mono = true;

uniform bool u_neon_on = false;
uniform vec4 u_neon_color : source_color = vec4(0.2, 1.0, 0.9, 1.0);
uniform float u_neon_radius = 10.0;
uniform float u_neon_intensity = 1.2;
uniform float u_neon_tint = 0.6;

// ── PILA de filtros nuevos (filter_stack.gd): hasta 16, en el orden de la
// lista. Tres pasadas: distorsión (mueve la coordenada) → detalle (lee
// vecinos) → color / estilo (por píxel). Sin filtros, u_sn = 0: cero coste.
uniform int u_sn = 0;
uniform int u_op[16];
uniform vec4 u_pa[16];
uniform vec4 u_pb[16];
uniform vec4 u_pc[16];
uniform vec4 u_rect = vec4(-50.0, -50.0, 100.0, 100.0);   // x, y, ancho, alto (local)

// PATRÓN fundido con la foto (op 33): el mosaico y su transformación
// (local del objeto → 0..1 del mosaico). Sin ese filtro no se lee.
uniform sampler2D u_pt : filter_linear_mipmap, repeat_enable;
uniform vec2 u_pt_x = vec2(0.02, 0.0);
uniform vec2 u_pt_y = vec2(0.0, 0.02);
uniform vec2 u_pt_o = vec2(0.0);
uniform float u_pt_lod = 0.0;
uniform float u_pt_on = 0.0;   // 0 = el patrón ya no existe

vec2 to_local(vec2 sp) { return u_s2l_x * sp.x + u_s2l_y * sp.y + u_s2l_o; }
vec2 to_screen(vec2 lp) { return u_l2s_x * lp.x + u_l2s_y * lp.y + u_l2s_o; }
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
vec2 rot(vec2 v, float a) { float c = cos(a); float s = sin(a); return vec2(c * v.x - s * v.y, s * v.x + c * v.y); }

vec4 fetch(vec2 lp, vec2 px) { return textureLod(st, to_screen(lp) * px, 0.0); }

vec3 unpremul(vec4 c) { return c.a > 0.0001 ? c.rgb / c.a : vec3(0.0); }

float luma(vec3 c) { return dot(c, vec3(0.299, 0.587, 0.114)); }
vec2 rect_center() { return u_rect.xy + u_rect.zw * 0.5; }

vec3 rgb2hsv(vec3 c) {
	vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
	vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
	float d = q.x - min(q.w, q.y);
	return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + 1e-10)), d / (q.x + 1e-10), q.x);
}
vec3 hsv2rgb(vec3 c) {
	vec3 p = abs(fract(c.xxx + vec3(1.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0);
	return c.z * mix(vec3(1.0), clamp(p - 1.0, 0.0, 1.0), c.y);
}
vec3 sepia_of(vec3 c) {
	return clamp(vec3(dot(c, vec3(0.393, 0.769, 0.189)), dot(c, vec3(0.349, 0.686, 0.168)),
		dot(c, vec3(0.272, 0.534, 0.131))), 0.0, 1.0);
}
float bayer4(vec2 p) {
	ivec2 i = ivec2(mod(floor(p), 4.0));
	int idx = i.x + i.y * 4;
	float m[16] = float[](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
	return (m[idx] + 0.5) / 16.0;
}
// Sobel de la luminancia (premultiplicada: el borde del objeto también cuenta).
float sobel(vec2 lp, vec2 px, float r) {
	float tl = luma(fetch(lp + vec2(-r, -r), px).rgb); float t = luma(fetch(lp + vec2(0.0, -r), px).rgb);
	float tr = luma(fetch(lp + vec2(r, -r), px).rgb); float l = luma(fetch(lp + vec2(-r, 0.0), px).rgb);
	float rr = luma(fetch(lp + vec2(r, 0.0), px).rgb); float bl = luma(fetch(lp + vec2(-r, r), px).rgb);
	float b = luma(fetch(lp + vec2(0.0, r), px).rgb); float br = luma(fetch(lp + vec2(r, r), px).rgb);
	float gx = -tl - 2.0 * l - bl + tr + 2.0 * rr + br;
	float gy = -tl - 2.0 * t - tr + bl + 2.0 * b + br;
	return length(vec2(gx, gy));
}

#include "res://shaders/filter_fx_look.gdshaderinc"

// Distorsión: mueve la coordenada local de lectura.
vec2 stack_distort(int op, vec4 a, vec2 p) {
	vec2 c0 = rect_center();
	float half_size = max(u_rect.z, u_rect.w) * 0.5;
	if (op == 27) {            // remolino
		float R = max(half_size * a.y / 100.0, 1.0);
		vec2 d = p - c0;
		float r = length(d);
		if (r < R) {
			float k = 1.0 - r / R;
			p = c0 + rot(d, radians(a.x) * k * k);
		}
	} else if (op == 28) {     // ondas
		float ang = radians(a.z);
		vec2 v = rot(p - c0, -ang);
		v.x += a.x * sin(6.2831853 * v.y / max(a.y, 1.0));
		p = c0 + rot(v, ang);
	} else if (op == 29) {     // caleidoscopio
		float n = max(floor(a.x), 2.0);
		float seg = 6.2831853 / n;
		vec2 d = p - c0;
		float ang = atan(d.y, d.x) - radians(a.y);
		ang = mod(ang, seg);
		ang = abs(ang - seg * 0.5);
		p = c0 + rot(vec2(length(d), 0.0), ang + radians(a.y));
	}
	return p;
}

// Detalle: lee los vecinos (en unidades locales del lienzo).
vec4 stack_detail(int op, vec4 a, vec4 ca, vec4 cb, vec4 cur, vec2 p, vec2 px) {
	float one = 1.0 / max(u_zoom, 0.05);   // 1 px de pantalla en local
	if (op == 18) {            // enfocar (máscara de enfoque)
		float r = max(a.y, 0.25);
		vec4 avg = (fetch(p + vec2(r, 0.0), px) + fetch(p - vec2(r, 0.0), px)
			+ fetch(p + vec2(0.0, r), px) + fetch(p - vec2(0.0, r), px)) * 0.25;
		vec4 o = cur + (fetch(p, px) - avg) * (a.x / 100.0);
		return clamp(o, vec4(0.0), vec4(o.a));
	} else if (op == 19) {     // relieve
		vec2 d = vec2(cos(radians(a.y)), sin(radians(a.y))) * one * 1.5;
		vec4 s1 = fetch(p + d, px);
		vec4 s2 = fetch(p - d, px);
		float e = (luma(s1.rgb) + s1.a * 0.3) - (luma(s2.rgb) + s2.a * 0.3);
		vec3 g = vec3(clamp(0.5 + e * a.x / 100.0, 0.0, 1.0));
		return vec4(mix(cur.rgb, g * cur.a, a.z / 100.0), cur.a);
	} else if (op == 20 || op == 21 || op == 23) {   // bordes / boceto / cómic
		float m = clamp(sobel(p, px, one) * (op == 23 ? a.y : a.x) / 100.0, 0.0, 1.0);
		vec3 u = unpremul(cur);
		if (op == 23) {
			float l = max(a.x, 2.0) - 1.0;
			vec3 post = floor(clamp(u, 0.0, 1.0) * l + 0.5) / l;
			return vec4(post * (1.0 - m) * cur.a, cur.a);
		}
		float k = a.y / 100.0;
		float oa = max(cur.a, m * k);
		vec3 o = op == 20 ? mix(cb.rgb, ca.rgb, m) : vec3(1.0 - m * 0.9) * vec3(0.98, 0.97, 0.94);
		return vec4(mix(u, o, k) * oa, oa);
	} else if (op == 22) {     // óleo (Kuwahara, 4 cuadrantes de 3×3)
		float r = max(a.x, 1.0) * 0.5;
		vec3 best = cur.rgb;
		float best_v = 1e9;
		float best_a = cur.a;
		for (int q = 0; q < 4; q++) {
			vec2 dir = vec2(q == 0 || q == 2 ? -1.0 : 1.0, q < 2 ? -1.0 : 1.0);
			vec4 sum = vec4(0.0);
			vec3 sum2 = vec3(0.0);
			for (int j = 0; j < 9; j++) {
				vec2 o = vec2(float(j % 3), float(j / 3)) * r * dir;
				vec4 s = fetch(p + o, px);
				sum += s;
				sum2 += s.rgb * s.rgb;
			}
			vec3 mean = sum.rgb / 9.0;
			vec3 var3 = sum2 / 9.0 - mean * mean;
			float v = var3.r + var3.g + var3.b;
			if (v < best_v) {
				best_v = v;
				best = mean;
				best_a = sum.a / 9.0;
			}
		}
		return vec4(best, best_a);
	} else if (op == 24) {     // desenfoque de movimiento
		vec2 d = vec2(cos(radians(a.y)), sin(radians(a.y))) * a.x;
		vec4 sum = vec4(0.0);
		for (int j = 0; j < 13; j++) {
			sum += fetch(p + d * (float(j) / 12.0 - 0.5), px);
		}
		return sum / 13.0;
	} else if (op == 25) {     // desenfoque radial (zoom)
		vec2 c0 = rect_center();
		vec4 sum = vec4(0.0);
		for (int j = 0; j < 13; j++) {
			float k = 1.0 - a.x / 100.0 * 0.35 * float(j) / 12.0;
			sum += fetch(c0 + (p - c0) * k, px);
		}
		return sum / 13.0;
	} else if (op == 26) {     // resplandor
		vec4 b = fx_gauss_tex(st, to_screen(p) * px, px, max(a.x * u_zoom, 1.0) * 0.5);
		vec3 hi = max(unpremul(b) - vec3(a.z / 100.0), vec3(0.0)) * b.a;
		vec4 o = cur + vec4(hi * a.y / 100.0 * 1.5, 0.0);
		o.a = max(o.a, clamp(luma(hi) * a.y / 100.0, 0.0, 1.0));
		return vec4(min(o.rgb, vec3(o.a)), o.a);
	}
	return cur;
}

// Color / estilo: por píxel, sobre el color sin premultiplicar.
// Fusión de una tinta `s` sobre la foto `b` (fórmulas estándar, W3C).
vec3 blend_ink(int m, vec3 b, vec3 s) {
	if (m == 1) return b * s;                                          // multiplicar
	if (m == 2) return b + s - b * s;                                  // pantalla
	if (m == 3) return mix(2.0 * b * s, 1.0 - 2.0 * (1.0 - b) * (1.0 - s), step(vec3(0.5), b));   // superponer
	if (m == 4) return mix(b - (1.0 - 2.0 * s) * b * (1.0 - b),
		b + (2.0 * s - 1.0) * (sqrt(max(b, vec3(0.0))) - b), step(vec3(0.5), s));   // luz suave
	if (m == 5) return min(b, s);                                      // oscurecer
	if (m == 6) return max(b, s);                                      // aclarar
	if (m == 7) {                                                      // color: la luz de la foto
		vec3 c = s + (luma(b) - luma(s));
		float l = luma(c);
		float lo = min(min(c.r, c.g), c.b);
		float hi = max(max(c.r, c.g), c.b);
		if (lo < 0.0) c = l + (c - l) * l / max(l - lo, 0.0001);
		if (hi > 1.0) c = l + (c - l) * (1.0 - l) / max(hi - l, 0.0001);
		return c;
	}
	if (m == 8) return abs(b - s);                                     // diferencia
	return s;
}

// Parecido de `c` al color `k` sin contar apenas la sombra que le caiga: la
// camiseta roja sigue siendo roja en sus pliegues.
float color_gap(vec3 c, vec3 k) {
	vec3 nc = c / max(max(max(c.r, c.g), c.b), 0.08);
	vec3 nk = k / max(max(max(k.r, k.g), k.b), 0.08);
	float sat = 1.0 - min(min(nk.r, nk.g), nk.b);
	return length(nc - nk) * 0.6 + abs(luma(c) - luma(k)) * mix(0.9, 0.2, smoothstep(0.1, 0.5, sat));
}

vec3 stack_color(int op, vec4 a, vec4 b, vec4 cc, vec3 c, vec2 lp, vec2 p, vec2 px) {
	if (op == 1) {             // brillo y contraste
		c += a.x / 100.0 * 0.6;
		float k = a.y >= 0.0 ? 1.0 + a.y / 100.0 * 2.0 : 1.0 + a.y / 100.0;
		return (c - 0.5) * k + 0.5;
	} else if (op == 2) {      // exposición
		c *= exp2(a.x);
		return pow(max(c, vec3(0.0)), vec3(1.0 / max(a.y, 0.05)));
	} else if (op == 3) {      // tono y saturación
		vec3 h = rgb2hsv(clamp(c, 0.0, 1.0));
		h.x = fract(h.x + a.x / 360.0);
		c = hsv2rgb(h);
		c = mix(vec3(luma(c)), c, 1.0 + a.y / 100.0);
		return a.z >= 0.0 ? mix(c, vec3(1.0), a.z / 100.0) : mix(c, vec3(0.0), -a.z / 100.0);
	} else if (op == 4) {      // intensidad (vibrance)
		float sat = max(max(c.r, c.g), c.b) - min(min(c.r, c.g), c.b);
		return mix(vec3(luma(c)), c, 1.0 + a.x / 100.0 * (1.0 - sat));
	} else if (op == 5) {      // temperatura y matiz
		return c + vec3(a.x, -a.y * 0.6, -a.x) / 100.0 * 0.25 + vec3(a.y, 0.0, a.y) / 100.0 * 0.1;
	} else if (op == 6) {      // invertir
		return mix(c, 1.0 - c, a.x / 100.0);
	} else if (op == 7) {      // posterizar
		float l = max(a.x, 2.0) - 1.0;
		return floor(clamp(c, 0.0, 1.0) * l + 0.5) / l;
	} else if (op == 8) {      // umbral
		float s = max(a.y / 100.0, 0.001);
		float t = smoothstep(a.x / 100.0 - s, a.x / 100.0 + s, luma(c));
		return mix(b.rgb, cc.rgb, t);
	} else if (op == 9) {      // sepia
		return mix(c, sepia_of(c), a.x / 100.0);
	} else if (op == 10) {     // blanco y negro con mezcla de canales
		return vec3(clamp(dot(c, a.xyz / 100.0), 0.0, 1.0));
	} else if (op == 11) {     // virado partido
		float w = smoothstep(0.0, 1.0, clamp(luma(c) - a.y / 200.0, 0.0, 1.0));
		vec3 tone = mix(b.rgb, cc.rgb, w);
		vec3 soft = mix(2.0 * c * tone + c * c * (1.0 - 2.0 * tone),
			sqrt(max(c, vec3(0.0))) * (2.0 * tone - 1.0) + 2.0 * c * (1.0 - tone), step(0.5, tone));
		return mix(c, soft, a.x / 100.0);
	} else if (op == 12) {     // solarizar
		return mix(c, 1.0 - c, step(vec3(a.x / 100.0), c));
	} else if (op == 13) {     // proceso cruzado
		vec3 x = clamp(c, 0.0, 1.0);
		vec3 o = vec3(smoothstep(0.05, 0.95, x.r), x.g * 1.05 + 0.02 * sin(x.g * 3.14159), x.b * 0.7 + 0.18);
		return mix(c, o, a.x / 100.0);
	} else if (op == 14) {     // cámara térmica
		float l = clamp(luma(c), 0.0, 1.0);
		vec3 t = l < 0.25 ? mix(vec3(0.0, 0.0, 0.2), vec3(0.3, 0.0, 0.7), l * 4.0)
			: l < 0.5 ? mix(vec3(0.3, 0.0, 0.7), vec3(0.95, 0.1, 0.25), (l - 0.25) * 4.0)
			: l < 0.75 ? mix(vec3(0.95, 0.1, 0.25), vec3(1.0, 0.75, 0.0), (l - 0.5) * 4.0)
			: mix(vec3(1.0, 0.75, 0.0), vec3(1.0), (l - 0.75) * 4.0);
		return mix(c, t, a.x / 100.0);
	} else if (op == 15) {     // visión nocturna
		float l = luma(c) * a.x / 100.0 + (hash(floor(lp / max(1.0 / max(u_zoom, 0.05), 0.25))) - 0.5) * a.y / 100.0 * 0.5;
		return vec3(0.12, 1.0, 0.25) * clamp(l, 0.0, 1.0);
	} else if (op == 16 || op == 17) {   // viñeta / foto antigua
		vec2 h = max(u_rect.zw * 0.5, vec2(1.0));
		float d = length((lp - rect_center()) / h);
		if (op == 16) {
			float v = smoothstep(a.y / 100.0, a.y / 100.0 + max(a.z, 1.0) / 100.0, d);
			return mix(c, b.rgb, v * a.x / 100.0);
		}
		vec3 o = mix(c, sepia_of(c), 0.85);
		o = mix(o, vec3(0.92, 0.86, 0.72), a.z / 100.0 * 0.6);
		o *= 1.0 - smoothstep(0.45, 1.35, d) * a.y / 100.0;
		o += (hash(floor(lp)) - 0.5) * 0.06;
		return mix(c, o, a.x / 100.0);
	} else if (op == 30) {     // trama Bayer
		float l = max(a.x, 2.0) - 1.0;
		float th = bayer4(lp / max(a.y, 0.25)) - 0.5;
		return floor(clamp(c, 0.0, 1.0) * l + 0.5 + th) / l;
	} else if (op == 31) {     // líneas CRT
		float line = 0.5 + 0.5 * cos(lp.y / max(a.x, 0.5) * 6.2831853);
		return c * (1.0 - a.y / 100.0 * (1.0 - line));
	} else if (op == 32) {     // plumilla
		float l = luma(c);
		float sp = max(a.x, 1.0);
		float aa = 0.5 / max(sp * u_zoom, 1.0) * 4.0;
		float ink = 0.0;
		float h1 = abs(fract((lp.x + lp.y) / sp) - 0.5);
		float h2 = abs(fract((lp.x - lp.y) / sp) - 0.5);
		float h3 = abs(fract(lp.y / sp) - 0.5);
		if (l < 0.8) ink = max(ink, 1.0 - smoothstep(0.08, 0.08 + aa, h1));
		if (l < 0.55) ink = max(ink, 1.0 - smoothstep(0.08, 0.08 + aa, h2));
		if (l < 0.3) ink = max(ink, 1.0 - smoothstep(0.1, 0.1 + aa, h3));
		return mix(c, mix(cc.rgb, b.rgb, ink), a.y / 100.0);
	} else if (op == 33) {     // patrón fundido: a = modo, cantidad, relieve, respetar
		float side = max(u_rect.z, u_rect.w);
		vec2 q = lp;
		if (a.z != 0.0) {      // la luz de la foto (alisada) empuja el dibujo: sigue los pliegues
			float r = side * 0.008;
			float h = luma(unpremul(fetch(lp, px))) * 2.0
				+ luma(unpremul(fetch(lp + vec2(r, 0.0), px))) + luma(unpremul(fetch(lp - vec2(r, 0.0), px)))
				+ luma(unpremul(fetch(lp + vec2(0.0, r), px))) + luma(unpremul(fetch(lp - vec2(0.0, r), px)));
			q += vec2(h / 6.0 - 0.5) * a.z / 100.0 * side * 0.08;
		}
		vec4 t = textureLod(u_pt, u_pt_x * q.x + u_pt_y * q.y + u_pt_o, u_pt_lod);
		float l = luma(c);
		float w = t.a * u_pt_on * a.y / 100.0;
		w *= mix(1.0, smoothstep(0.02, 0.3, l) * (1.0 - smoothstep(0.72, 0.98, l)), a.w / 100.0);
		int zone = int(cc.x + 0.5);
		float tol = cc.y / 100.0;
		if (zone == 1) w *= smoothstep(0.85 - tol, 1.15 - tol, l);            // solo las luces
		else if (zone == 2) w *= 1.0 - smoothstep(tol - 0.15, tol + 0.15, l);   // solo las sombras
		else if (zone == 3) w *= 1.0 - smoothstep(tol * 0.75, tol * 1.1 + 0.01, color_gap(c, b.rgb));   // solo un color
		return mix(c, clamp(blend_ink(int(a.x + 0.5), clamp(c, 0.0, 1.0), t.rgb), 0.0, 1.0), w);
	}
	return c;
}

void fragment() {
	vec2 px = SCREEN_PIXEL_SIZE;
	vec2 sp = SCREEN_UV / px;
	vec2 lp = to_local(sp);
	vec2 slp = lp;

	// ── Glitch: franjas horizontales (en local) desplazadas al azar ─────────
	float split = 0.0;
	if (u_gl_on) {
		float band = floor(lp.y / max(u_gl_band, 0.5));
		float h = hash(vec2(band, u_gl_seed));
		if (h < u_gl_amount) {
			float h2 = hash(vec2(band * 1.7 + 3.0, u_gl_seed * 2.3 + 1.0));
			slp.x += (h2 - 0.5) * 2.0 * u_gl_shift;
			split = u_gl_shift * 0.2;
		}
	}
	// ── Pila: distorsiones (antes de leer) ──────────────────────────────────
	if (u_sn > 0) {
		for (int i = 0; i < 16; i++) {
			if (i >= u_sn) break;
			if (u_op[i] >= 27 && u_op[i] <= 29) slp = stack_distort(u_op[i], u_pa[i], slp);
		}
	}
	// ── Pixelado (bloques en unidades del lienzo) ───────────────────────────
	if (u_px_on) {
		float s = max(u_px_size, 0.5);
		slp = (floor(slp / s) + 0.5) * s;
	}

	vec4 c;
	if (u_ht_on) {
		// ── Semitono: puntos en una rejilla girada; tamaño ∝ oscuridad ──────
		// Se evalúan las 4 celdas más cercanas: así los puntos grandes se
		// solapan en círculos en vez de cortarse en rombos por su celda.
		float cell = max(u_ht_cell, 1.0);
		vec2 q = rot(slp, -u_ht_angle) / cell;
		vec2 b0 = floor(q - 0.5);
		float aa = 1.0 / max(cell * u_zoom, 1.0);
		c = vec4(0.0);
		for (int k = 0; k < 4; k++) {
			vec2 cid = b0 + vec2(float(k & 1), float(k >> 1)) + 0.5;
			vec4 cc = fetch(rot(cid * cell, u_ht_angle), px);
			if (cc.a < 0.002) {
				continue;
			}
			vec3 rgb = unpremul(cc);
			float lum = dot(rgb, vec3(0.299, 0.587, 0.114));
			float dark = clamp((1.0 - lum) * 0.85 + 0.15, 0.0, 1.0);
			float r = min(sqrt(dark) * 0.62 * u_ht_scale, 0.95);
			float cov = (1.0 - smoothstep(r - aa, r + aa, length(q - cid))) * cc.a;
			if (cov > c.a) {
				c = vec4(rgb, 1.0) * cov;
			}
		}
	} else {
		float ca = (u_ca_on ? u_ca_amount : 0.0) + split;
		if (ca > 0.0) {
			// ── Aberración cromática: R y B desplazados en sentidos opuestos ─
			vec2 d = vec2(cos(u_ca_angle), sin(u_ca_angle)) * ca;
			vec4 r = fetch(slp + d, px);
			vec4 g = fetch(slp, px);
			vec4 b = fetch(slp - d, px);
			// Cada canal lleva su propia cobertura: donde un canal "falta"
			// se ilumina (como sobre papel claro) → franjas de color también
			// en tinta negra, en vez de copias negras desplazadas.
			float a = max(max(r.a, g.a), b.a);
			c = vec4(r.r + (a - r.a), g.g + (a - g.a), b.b + (a - b.a), a);
		} else {
			c = fetch(slp, px);
		}
	}

	// ── Pila: detalle y luego color / estilo, en el orden de la lista ───────
	if (u_sn > 0) {
		for (int i = 0; i < 16; i++) {
			if (i >= u_sn) break;
			int op = u_op[i];
			if ((op >= 18 && op <= 26)) c = stack_detail(op, u_pa[i], u_pb[i], u_pc[i], c, slp, px);
		}
		// efectos de apariencia del grupo / imagen (antes que los de color)
		for (int i = 0; i < 16; i++) {
			if (i >= u_sn) break;
			if (u_op[i] >= 40) c = stack_look(u_op[i], u_pa[i], u_pb[i], c, slp, px);
		}
		if (c.a > 0.0001) {
			vec3 rgb = c.rgb / c.a;
			for (int i = 0; i < 16; i++) {
				if (i >= u_sn) break;
				int op = u_op[i];
				if (op < 18 || (op >= 30 && op < 40)) rgb = stack_color(op, u_pa[i], u_pb[i], u_pc[i], rgb, slp, slp, px);
			}
			c.rgb = clamp(rgb, 0.0, 1.0) * c.a;
		}
	}
	// ── Duotono: luminancia → degradado sombra/luz ──────────────────────────
	if (u_duo_on && c.a > 0.0001) {
		vec3 rgb = c.rgb / c.a;
		float lum = dot(rgb, vec3(0.299, 0.587, 0.114));
		vec3 duo = mix(u_duo_dark.rgb, u_duo_light.rgb, smoothstep(0.0, 1.0, lum));
		c.rgb = mix(rgb, duo, u_duo_mix) * c.a;
	}
	// ── Grano (ruido fijo, anclado al objeto) ───────────────────────────────
	if (u_gr_on && c.a > 0.0001) {
		vec2 cell = floor(lp / max(u_gr_size, 0.25));
		vec3 n;
		if (u_gr_mono) {
			n = vec3(hash(cell) - 0.5);
		} else {
			n = vec3(hash(cell), hash(cell + 17.3), hash(cell + 41.7)) - 0.5;
		}
		c.rgb = clamp(c.rgb + n * u_gr_amount * 2.0 * c.a, vec3(0.0), vec3(c.a));
	}
	// ── Neón: color emisivo + halo (alfa desenfocado con mipmaps) ───────────
	if (u_neon_on) {
		// halo = alfa con desenfoque gaussiano real (σ = radio / 2)
		float rs = max(u_neon_radius * u_zoom, 1.0);
		float g = clamp(fx_gauss_tex(st, SCREEN_UV, px, rs * 0.5).a * 1.6, 0.0, 1.0);
		if (c.a > 0.0001) {
			vec3 rgb = c.rgb / c.a;
			vec3 hot = mix(u_neon_color.rgb, vec3(1.0), 0.35);
			rgb = mix(rgb, hot, u_neon_tint);
			c.rgb = rgb * c.a;
		}
		float halo = clamp(g * u_neon_intensity, 0.0, 1.0) * u_neon_color.a;
		c = c + vec4(u_neon_color.rgb, 1.0) * halo * (1.0 - c.a);
	}

	COLOR = c.a > 0.0001 ? vec4(c.rgb / c.a, c.a) : vec4(0.0);
}
