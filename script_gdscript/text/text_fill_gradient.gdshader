shader_type canvas_item;
// Degradado del relleno de un texto con sus dos puntos (inicio y fin) en la
// caja del texto. UV = posición 0..1 en esa caja. Mover los puntos solo cambia
// uniformes: no se repinta ninguna letra. Mismas fórmulas que VectorShape.
uniform sampler2D u_ramp : filter_linear, repeat_disable;
uniform vec2 u_p0 = vec2(0.1, 0.5);
uniform vec2 u_p1 = vec2(0.9, 0.5);
uniform vec2 u_size = vec2(100.0);
uniform int u_type = 0;

void fragment() {
	float t;
	vec2 d = UV - u_p0;
	vec2 a = u_p1 - u_p0;
	if (u_type == 0) {
		t = dot(d, a) / max(dot(a, a), 1e-6);
	} else if (u_type == 2) {
		t = fract((atan(d.y, d.x) - atan(a.y, a.x)) / TAU);
	} else {
		vec2 q = d * u_size;
		vec2 ap = a * u_size;
		float r = max(length(ap), 0.001);
		vec2 e = ap / r;
		vec2 m = vec2(dot(q, e), dot(q, vec2(-e.y, e.x)));
		if (u_type == 1) {
			t = length(q) / r;
		} else if (u_type == 3) {
			t = (abs(m.x) + abs(m.y)) / r;
		} else if (u_type == 4) {
			t = max(abs(m.x), abs(m.y)) / r;
		} else if (u_type == 5) {
			t = fract(fract(atan(m.y, m.x) / TAU) + length(q) / r * 2.0);
		} else {
			t = abs(m.x) / r;
		}
	}
	COLOR = texture(u_ramp, vec2(clamp(t, 0.0, 1.0) * (255.0 / 256.0) + 0.5 / 256.0, 0.5)) * COLOR;
}
