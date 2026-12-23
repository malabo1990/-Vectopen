// =============================================================================
// EFECTOS DE APARIENCIA de grupos e imágenes (pestaña Efectos) dentro del pase
// de los filtros (filter_fx.gdshader): desenfoque, tramado, superposiciones,
// brillo y sombra interior, 3D, bisel, extrusión, contorno y sombra. Leen el
// render del objeto (`st`), así valen para cualquier contenido (texto en curva,
// máscaras, fusión 3D…) y apilar varios no añade pases.
// Mismas fórmulas que text_fx_light / text_fx_inner / fx_light (.gdshaderinc).
// =============================================================================

uniform sampler2D u_fx_grad : filter_linear, repeat_disable;
// 6 por luz: dirección+modo · tamaño, relieve, suavizar, opacidad · difuso,
// especular, brillo, ambiente · luz+opacidad · especular+opacidad · ambiente+perfil
uniform vec4 u_lt[12];

vec4 look_over(vec4 top, vec4 under) { return top + under * (1.0 - top.a); }

float look_blur_a(vec2 p, vec2 px, float r) {
	return fx_gauss_tex(st, to_screen(p) * px, px, max(r * u_zoom, 0.5) * 0.5).a;
}

// Alfa engordado `r` (unidades locales): anillos de lecturas.
float look_grow(vec2 p, vec2 px, float r) {
	float a = fetch(p, px).a;
	for (int i = 0; i < 32; i++) {
		if (a > 0.995) return 1.0;
		float t = 6.2831853 * float(i) / 32.0;
		vec2 d = vec2(cos(t), sin(t)) * r;
		a = max(a, fetch(p + d, px).a);
		if ((i & 1) == 0) a = max(a, fetch(p + d * 0.66, px).a);
		if ((i & 3) == 0) a = max(a, fetch(p + d * 0.33, px).a);
	}
	return a;
}

vec3 look_dist(vec3 ag, float sig) {
	float y = 2.0 * clamp(ag.x, 0.0005, 0.9995) - 1.0;
	return vec3(-sig * atanh(y) / 0.7978846, -sig * (2.0 / (0.7978846 * max(1.0 - y * y, 0.002))) * ag.yz);
}

vec4 look_light(int b, vec4 cur, vec2 p, vec2 px) {
	vec3 L = normalize(u_lt[b].xyz);
	bool bevel = u_lt[b].w > 0.5;
	float size = max(u_lt[b + 1].x, 0.001);
	float relief = u_lt[b + 1].y;
	float soften = u_lt[b + 1].z;
	vec4 k2 = u_lt[b + 2];
	int code = int(u_lt[b + 5].w + 0.5);
	int prof = code % 8;
	int sty = bevel ? code / 8 : 0;
	float zoom = max(u_zoom, 0.0001);
	float sz_px = max(size * zoom, 0.5);
	vec2 uv = to_screen(p) * px;
	bool bump = !bevel && prof == 0;
	float sig = bump ? sz_px / 10.0 : sz_px * 0.5;
	vec3 ag = fx_gauss_tex_grad(st, uv, px, sig);
	vec2 dh;
	float d_px = 0.0;
	if (bump) {
		dh = 0.3 * ag.yz;
	} else {
		vec3 ds = look_dist(fx_gauss_tex_grad(st, uv, px, 1.5), 1.5);
		vec3 d = mix(look_dist(ag, sig), ds, 1.0 - smoothstep(3.5, 5.5, abs(ds.x)));
		d.x = fetch(p, px).a > 0.5 ? min(d.x, 0.0) : max(d.x, 0.0);
		d_px = d.x;
		float du = d_px / zoom;
		float t = clamp(-du / size, 0.0, 1.0);
		float dt = -1.0 / size;
		if (sty == 1) { t = clamp(1.0 - du / size, 0.0, 1.0); }
		if (sty == 2) { t = clamp(0.5 - du / (2.0 * size), 0.0, 1.0); dt = -0.5 / size; }
		if (sty == 3) { t = clamp(abs(du) / size, 0.0, 1.0); dt = sign(du) / size; }
		float dp = 1.0;
		if (prof == 2) { float u = 1.0 - t; dp = u / max(sqrt(max(1.0 - u * u, 0.0)), 0.08); }
		if (prof == 3) { dp = 1.5707963 * cos(t * 1.5707963); }
		dh = (t > 0.0 && t < 1.0) ? dp * dt * d.yz / zoom : vec2(0.0);
	}
	float inside = cur.a > 0.0001 ? 1.0 : 0.0;
	float k_in = (sty == 1 ? 0.0 : inside) * u_lt[b + 1].w;
	float k_out = sty >= 1 ? step(d_px, sz_px + soften * zoom + 2.0) * u_lt[b + 1].w : 0.0;
	if (k_in + k_out < 0.001) return cur;
	vec3 N = normalize(vec3(-relief * dh * zoom / (1.0 + soften * zoom / max(sz_px, 1.0)), 1.0));
	vec3 lc = u_lt[b + 3].rgb;
	vec3 ac = u_lt[b + 5].rgb;
	vec3 m;
	vec3 sc = lc;
	float sa;
	float dark;
	float ndl = dot(N, L);
	if (bevel) {
		float lz = max(L.z, 0.02);
		dark = clamp((lz - ndl) / lz, 0.0, 1.0) * u_lt[b + 4].w;
		sa = clamp((ndl - lz) / max(1.0 - lz, 0.02), 0.0, 1.0) * u_lt[b + 3].w;
		m = mix(vec3(1.0), ac, dark);
	} else {
		float lz = max(L.z, 0.05);
		ndl = max(ndl, 0.0);
		float shade = mix(1.0, clamp(ndl / lz, 0.0, 1.0), k2.x);
		float hi = clamp((ndl - lz) / max(1.0 - lz, 0.05), 0.0, 1.0) * 0.85 * k2.x;
		m = mix(vec3(shade), ac, k2.w);
		dark = 0.0;
		vec3 H = normalize(L + vec3(0.0, 0.0, 1.0));
		float e = mix(1.5, 48.0, k2.z * k2.z);
		float sp0 = pow(max(H.z, 0.0), e);
		float spec = max(pow(max(dot(N, H), 0.0), e) - sp0, 0.0) / max(1.0 - sp0, 0.001) * k2.y;
		sa = clamp(hi + spec, 0.0, 1.0);
		sc = (hi * lc + spec * u_lt[b + 4].rgb * lc) / max(hi + spec, 0.0001);
	}
	vec3 rgb = unpremul(cur);
	rgb = mix(rgb, rgb * m, k_in);
	rgb = mix(rgb, sc, sa * k_in);
	cur.rgb = rgb * cur.a;
	if (k_out > 0.0 && cur.a < 0.999) {   // por fuera: sombra y luz sobre lo de debajo
		vec4 lay = vec4(ac, 1.0) * dark * k_out;
		lay = look_over(vec4(sc, 1.0) * sa * k_out, lay);
		cur = look_over(cur, lay);
	}
	return cur;
}

vec4 look_extrude(vec4 a, vec4 cur, vec2 p, vec2 px) {
	if (cur.a > 0.995 || a.x < 0.05) return cur;
	vec2 dir = vec2(cos(a.y), sin(a.y));
	int n = int(clamp(ceil(a.x * u_zoom), 2.0, 64.0));
	for (int i = 1; i <= n; i++) {
		float t = float(i) / float(n);
		vec2 q = p - dir * a.x * t;
		vec4 s = fetch(q, px);
		if (s.a < 0.5) continue;
		vec3 g = fx_gauss_tex_grad(st, to_screen(q) * px, px, 1.5);
		vec2 nrm = length(g.yz) > 0.0001 ? -normalize(g.yz) : dir;
		vec3 base = unpremul(s);
		if (luma(base) < 0.12) base = mix(base, vec3(0.55, 0.56, 0.6), 0.7);
		vec3 lit = mix(base, vec3(1.0), 0.45 * a.z);
		vec3 dk = base * (1.0 - 0.65 * a.w);
		vec3 col = mix(dk, lit, clamp(dot(nrm, rot(dir, -0.8726646)) * 0.5 + 0.5, 0.0, 1.0));
		col *= 1.0 - (0.35 + 0.4 * a.w) * t;
		return look_over(cur, vec4(col, 1.0));
	}
	return cur;
}

vec4 stack_look(int op, vec4 a, vec4 b, vec4 cur, vec2 p, vec2 px) {
	if (op == 40) {            // desenfoque (gaussiano, movimiento, radial, giro)
		vec4 o;
		int ty = int(a.z + 0.5);
		if (ty == 0) {
			o = fx_gauss_tex(st, to_screen(p) * px, px, max(a.x * u_zoom, 0.0) * 0.5);
		} else {
			vec2 c0 = rect_center();
			o = vec4(0.0);
			for (int j = 0; j < 24; j++) {
				float t = float(j) / 23.0 - 0.5;
				vec2 q = p + vec2(cos(a.w), sin(a.w)) * a.x * 2.0 * t;
				if (ty == 2) q = c0 + (p - c0) * (1.0 + a.x / 50.0 * t);
				if (ty == 3) q = c0 + rot(p - c0, radians(a.x) * t);
				o += fetch(q, px);
			}
			o /= 24.0;
		}
		return a.y > 0.5 ? vec4(unpremul(o) * cur.a, cur.a) : o;
	} else if (op == 41) {     // tramado: franjas de `grosor` cada `separación`
		float v = rot(p, -a.y).y;
		float d = abs(fract(v / max(a.x, 0.5)) - 0.5) * max(a.x, 0.5);
		float aa = 0.6 / max(u_zoom, 0.05);
		return cur * (1.0 - smoothstep(a.z * 0.5 - aa, a.z * 0.5 + aa, d));
	} else if (op == 42) {     // superposición de color
		return vec4(mix(cur.rgb, b.rgb * cur.a, b.a * a.x), cur.a);
	} else if (op == 43) {     // superposición de degradado
		vec4 g = textureLod(u_fx_grad, (p - u_rect.xy) / max(u_rect.zw, vec2(0.001)), 0.0);
		return vec4(mix(cur.rgb, g.rgb * cur.a, g.a * a.x), cur.a);
	} else if (op == 44 || op == 45) {   // brillo / sombra interior
		if (cur.a < 0.001) return cur;
		float m = clamp(look_blur_a(p - a.xy, px, a.z), 0.0, 1.0);
		float k = clamp((1.0 - m) * a.w, 0.0, 1.0) * b.a;
		return vec4(mix(cur.rgb, b.rgb * cur.a, k), cur.a);
	} else if (op == 46) {
		return look_light(int(a.x + 0.5), cur, p, px);
	} else if (op == 47) {
		return look_extrude(a, cur, p, px);
	} else if (op == 48) {     // contorno
		if (cur.a > 0.995) return cur;
		return look_over(cur, vec4(b.rgb, 1.0) * b.a * look_grow(p, px, a.x));
	} else if (op == 49) {     // sombra proyectada
		if (cur.a > 0.995) return cur;
		float s = clamp(look_blur_a(p - a.xy, px, a.z + a.w) * (1.0 + 2.0 * a.w / max(a.z + a.w, 0.5)), 0.0, 1.0);
		return look_over(cur, vec4(b.rgb, 1.0) * b.a * s);
	}
	return cur;
}
