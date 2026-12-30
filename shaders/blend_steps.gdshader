// =============================================================================
// RUTA: res://shaders/blend_steps.gdshader
// TODOS los pasos de una Fusión en un solo objeto (blend_steps_view.gd). La
// tarjeta gráfica mezcla los dos contornos, coloca cada paso, le da grosor a su
// línea y le pone el color o el degradado.
//   geo:   un texel por punto → (A.x, A.y, B.x, B.y), alrededor de su centro
//   steps: una columna por paso, siete filas (ver ROWS en el script)
//   ramp:  degradado mezclado; cada fila, un momento entre A y B
// Vértices: VERTEX = (punto, pieza) · UV = (punto anterior, punto siguiente).
// UV.x ≤ −2: triángulo suelto, ya en su sitio (paso = −UV.x − 2).
// =============================================================================
shader_type canvas_item;

uniform sampler2D geo : filter_nearest, repeat_disable;
uniform sampler2D steps : filter_nearest, repeat_disable;
uniform sampler2D ramp : filter_linear, repeat_disable;
uniform bool has_grad = false;
uniform float miter_limit = 4.0;
// Silueta para el contorno y la sombra del GRUPO: todo de un color, engordada
// `grow` por cada lado y con las esquinas redondas (piezas 10 a 16).
uniform bool silhouette = false;
uniform float grow = 0.0;
uniform vec4 ink = vec4(1.0);

varying vec2 v_uv;
varying flat vec4 v_ends;   // p0, p1 del degradado
varying flat vec4 v_kind;   // tipo (−1: color liso), fila de la rampa, tamaño de la caja

vec4 row(int r, int i) {
	return texelFetch(steps, ivec2(i, r), 0);
}

vec2 at(float k, float t, vec4 m, vec2 o) {
	vec4 g = texelFetch(geo, ivec2(int(k + 0.5), 0), 0);
	vec2 q = mix(g.xy, g.zw, t);
	return m.xy * q.x + m.zw * q.y + o;
}

vec2 unit(vec2 v) {
	float l = length(v);
	return l > 1e-5 ? v / l : vec2(0.0);
}

void vertex() {
	bool loose = UV.x < -1.5;
	int i = loose ? int(-UV.x - 1.5) : int(INSTANCE_CUSTOM.x + 0.5);
	vec4 s0 = row(0, i);
	vec4 m = row(1, i);
	vec4 s2 = row(2, i);
	int kind = loose ? 0 : int(VERTEX.y + 0.5);
	float k = VERTEX.x;
	vec2 pos = loose ? VERTEX : at(k, s0.x, m, s2.xy);
	v_kind = vec4(-1.0);
	v_uv = vec2(0.0);
	v_ends = vec4(0.0);
	if (kind == 0) {
		vec4 c = row(3, i);
		if (silhouette) {
			c = vec4(1.0);
		} else if (has_grad) {
			vec4 box = row(5, i);
			v_uv = (pos - box.xy) / max(box.zw, vec2(0.001));
			v_ends = row(6, i);
			v_kind = vec4(s2.z, s0.w, box.zw);
			c = vec4(1.0);
		}
		// (*=: trae la opacidad del objeto)
		COLOR *= silhouette ? ink : vec4(c.rgb, c.a * s0.z);
	} else {
		vec4 c = row(4, i);
		mat4 to_screen = CANVAS_MATRIX * MODEL_MATRIX;
		float thin = 1.0 / max(max(length(to_screen[0].xy), length(to_screen[1].xy)), 1e-6);
		float w = s0.y;
		float a = c.a * s0.z;
		if (silhouette) {
			c = ink;
			a = ink.a;
			// + medio píxel de pantalla por lado, como el contorno de las demás figuras
			w = (row(4, i).a > 0.01 ? w : 0.0) + (grow > 0.0 ? grow * 2.0 + thin : 0.0);
		} else if (w < thin) {   // por debajo de 1 px de pantalla: 1 px atenuado
			a *= w / thin;
			w = thin;
		}
		float h = w * 0.5;
		vec2 v0 = pos - at(UV.x, s0.x, m, s2.xy);
		vec2 v1 = at(UV.y, s0.x, m, s2.xy) - pos;
		vec2 d0 = unit(v0);
		vec2 d1 = unit(v1);
		if (d0 == vec2(0.0)) d0 = d1;
		if (d1 == vec2(0.0)) d1 = d0;
		vec2 n0 = vec2(-d0.y, d0.x);
		vec2 n1 = vec2(-d1.y, d1.x);
		vec2 md = unit(n0 + n1);
		float len = h / max(dot(md, n1), 0.0001);
		float turn = d0.x * d1.y - d0.y * d1.x;
		float outer = turn > 0.0 ? -1.0 : 1.0;   // lado de fuera de la esquina
		bool sharp = len > h * miter_limit || md == vec2(0.0);
		float reach = min(length(v0), length(v1));
		float in_len = min(len, sqrt(h * h + reach * reach));
		if (silhouette && kind >= 3) {
			if (kind <= 6) {
				pos += (kind == 4 || kind == 6 ? n1 : n0) * ((kind == 3 || kind == 4) ? h : -h);
			} else if (kind >= 10) {
				float an = atan(turn, dot(d0, d1)) * float(kind - 10) / 6.0;
				pos += vec2(n0.x * cos(an) - n0.y * sin(an), n0.x * sin(an) + n0.y * cos(an)) * outer * h;
			}
		} else
		// 1/2: compartidos (+ / −) · 3/4: llegada y salida del lado + · 5/6: del −
		// 7, 8 y 9: el triángulo que cierra una esquina cortada (dentro y sus dos picos)
		if (kind <= 6) {
			float side = (kind == 1 || kind == 3 || kind == 4) ? 1.0 : -1.0;
			bool leaving = kind == 4 || kind == 6;
			if (side != outer && len - h > 0.02) {
				pos += md * side * in_len;
			} else if (sharp) {
				pos += kind <= 2 ? md * side * h * miter_limit : (leaving ? n1 : n0) * side * h;
			} else {
				pos += md * side * len;
			}
		} else if (sharp) {
			pos += kind == 7 ? -md * outer * in_len : (kind == 8 ? n0 : n1) * outer * h;
		}
		if (w <= 0.0 || a <= 0.0) pos = s2.xy;
		COLOR *= vec4(c.rgb, a);
	}
	VERTEX = pos;
}

float offset_at(vec2 uv, int type, vec2 p0, vec2 p1, vec2 size) {
	if (type == 0) {
		vec2 d = p1 - p0;
		return dot(uv - p0, d) / max(dot(d, d), 1e-9);
	}
	if (type == 1) {
		vec2 k = size / max(max(size.x, size.y), 0.001);
		return length((uv - p0) * k) / max(length((p1 - p0) * k), 1e-6);
	}
	if (type == 2) {
		vec2 d = p1 - p0;
		vec2 q = uv - p0;
		return fract((atan(q.y, q.x) - atan(d.y, d.x)) / TAU);
	}
	vec2 sz = max(size, vec2(1.0));
	vec2 d2 = (p1 - p0) * sz;
	float radius = max(length(d2), 0.001);
	float turn = -atan(d2.y, d2.x);
	vec2 v = (uv - p0) * sz;
	v = vec2(v.x * cos(turn) - v.y * sin(turn), v.x * sin(turn) + v.y * cos(turn));
	if (type == 3) return (abs(v.x) + abs(v.y)) / radius;
	if (type == 4) return max(abs(v.x), abs(v.y)) / radius;
	if (type == 5) return fract(fract(atan(v.y, v.x) / TAU) + (length(v) / radius) * 2.0);
	return abs(v.x) / radius;
}

void fragment() {
	if (v_kind.x > -0.5) {
		vec2 n = vec2(textureSize(ramp, 0));
		float o = clamp(offset_at(v_uv, int(v_kind.x + 0.5), v_ends.xy, v_ends.zw, v_kind.zw), 0.0, 1.0);
		COLOR *= textureLod(ramp, vec2((o * (n.x - 1.0) + 0.5) / n.x, (v_kind.y * (n.y - 1.0) + 0.5) / n.y), 0.0);
	}
}
