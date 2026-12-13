shader_type canvas_item;

// =============================================================================
// Vectopen Principled Vector Materials (PBR 2D estilo Blender / Godot)
// Soporta 7 texturas procedurales, reflejos metálicos, Rim/Clearcoat, Emisión,
// Ambient Occlusion (sombra física), Vidrio Fresnel, Bisel, Grano y Animación.
// =============================================================================
uniform vec4 base_tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float tint_mix : hint_range(0.0, 1.0) = 0.0;
uniform float metallic : hint_range(0.0, 1.0) = 0.0;
uniform float roughness : hint_range(0.02, 1.0) = 0.45;
uniform float spec_intensity : hint_range(0.0, 2.5) = 0.8;
uniform float fresnel_rim : hint_range(0.0, 1.5) = 0.25;
uniform float glass_amount : hint_range(0.0, 1.0) = 0.0;
uniform float bevel_strength : hint_range(0.0, 1.0) = 0.30;
uniform float ao_strength : hint_range(0.0, 1.0) = 0.15;
uniform vec4 emission_color : source_color = vec4(0.20, 0.85, 1.0, 1.0);
uniform float emission_strength : hint_range(0.0, 2.0) = 0.0;
uniform float grain_amount : hint_range(0.0, 1.0) = 0.0;
uniform float grain_scale : hint_range(2.0, 200.0) = 48.0;
uniform int pattern_type : hint_range(0, 6) = 0; // 0=Liso, 1=Cepillado, 2=Madera, 3=Mármol, 4=Carbono, 5=Holográfico, 6=Cristal
uniform float pattern_scale : hint_range(0.2, 4.0) = 1.0;
uniform float light_angle : hint_range(-3.14159, 3.14159) = -0.785;
uniform float anim_speed : hint_range(0.0, 5.0) = 0.0;

varying vec2 v_local;

void vertex() {
	v_local = VERTEX;
}

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 4; i++) {
		v += amp * value_noise(p);
		p = p * 2.03 + vec2(17.1, 31.7);
		amp *= 0.5;
	}
	return v;
}

vec3 rainbow_irid(float t) {
	return 0.52 + 0.48 * cos(6.28318 * (t + vec3(0.0, 0.33, 0.67)));
}

void fragment() {
	vec4 src = COLOR;
	vec4 tex = texture(TEXTURE, UV);
	vec4 col = src * tex;
	if (col.a < 0.002) {
		discard;
	}

	float ps = max(pattern_scale, 0.1);
	vec2 lp = v_local * ps;
	vec2 centered = sin(v_local / 52.0);
	vec3 rgb = mix(col.rgb, base_tint.rgb, tint_mix);
	float local_rough = roughness;
	float phase = (anim_speed > 0.001) ? TIME * anim_speed : 0.0;

	// 1. 7 Texturas procedurales avanzadas
	if (pattern_type == 1) {
		// Metal cepillado anisotrópico
		float streak = value_noise(vec2(lp.x * 0.035, lp.y * 0.72));
		float micro = value_noise(vec2(lp.x * 0.09, lp.y * 1.4));
		rgb *= (0.84 + 0.24 * streak + 0.08 * micro);
		local_rough = clamp(roughness + (streak - 0.5) * 0.14, 0.03, 1.0);
	} else if (pattern_type == 2) {
		// Madera orgánica (vetas fBm)
		float n = fbm(lp * vec2(0.025, 0.08)) * 3.0;
		float rings = sin((lp.y * 0.12 + n) * 6.28318) * 0.5 + 0.5;
		rgb = mix(rgb * 0.58, rgb * 1.22, rings);
		local_rough = clamp(roughness + (1.0 - rings) * 0.15, 0.05, 1.0);
	} else if (pattern_type == 3) {
		// Mármol con vetas minerales
		float turb = fbm(lp * 0.035);
		float vein = abs(sin((lp.x * 0.04 + lp.y * 0.03 + turb * 3.2) * 3.14159));
		float sharp_vein = pow(1.0 - vein, 5.0);
		rgb = mix(rgb * 1.06, rgb * 0.42, sharp_vein * 0.85);
		local_rough = mix(roughness * 0.7, roughness, sharp_vein);
	} else if (pattern_type == 4) {
		// Fibra de carbono tejida (twill 2x2)
		vec2 cell = lp * 0.18;
		float diag = floor(cell.x) + floor(cell.y);
		float weave = mod(diag, 2.0);
		vec2 f = fract(cell);
		float shade = mix(sin(f.x * 3.14159), sin(f.y * 3.14159), weave);
		rgb *= (0.55 + 0.58 * shade);
		local_rough = mix(0.45, 0.14, shade);
	} else if (pattern_type == 5) {
		// Holográfico / Iridiscente (arcoíris Fresnel animado)
		float wave = dot(lp * 0.012, vec2(0.8, 0.6)) + fbm(lp * 0.015) * 0.6 + phase * 0.25;
		vec3 holo = rainbow_irid(wave);
		rgb = mix(rgb, holo, 0.68);
	} else if (pattern_type == 6) {
		// Cristal / Vidrio esmerilado con cáustica
		float caust = fbm(lp * 0.045 + vec2(phase * 0.15, -phase * 0.1));
		rgb = mix(rgb, rgb + vec3(0.28, 0.34, 0.40) * caust, 0.55);
	}

	// 2. Dirección de luz, bisel 2D y oclusión ambiental (sombra física interna)
	vec2 ldir = vec2(cos(light_angle), sin(light_angle));
	float bevel = dot(centered, ldir) * 0.5;
	rgb += vec3(bevel * bevel_strength * 0.28);
	float ao = clamp(0.5 - bevel, 0.0, 1.0);
	rgb *= (1.0 - ao * ao_strength * 0.45);

	// 3. PBR Metálico, Especular y Rim/Clearcoat (estilo Principled BSDF)
	float band = dot(v_local / 88.0, ldir) + sin(phase) * 0.55;
	float gloss = mix(22.0, 2.2, local_rough);
	float spec = pow(max(0.0, cos(band * 1.7)), gloss) * spec_intensity * 0.62;
	float env = 0.5 + 0.5 * sin(band * 3.14159);
	if (metallic > 0.01) {
		vec3 metal_refl = mix(rgb * 0.52, rgb * 1.38 + vec3(0.16), env);
		rgb = mix(rgb, metal_refl, metallic * 0.88);
	}
	vec3 spec_col = mix(vec3(1.0), rgb + vec3(0.32), metallic);
	rgb += spec_col * spec * (0.35 + 0.65 * (1.0 - local_rough));

	// Rim / Clearcoat Fresnel
	if (fresnel_rim > 0.01) {
		float rim_v = pow(clamp(abs(sin(band * 2.1 + 0.7)), 0.0, 1.0), 3.0);
		rgb += mix(vec3(0.95, 0.98, 1.0), spec_col, metallic * 0.5) * rim_v * fresnel_rim * 0.36;
	}

	// 4. Emisión / Auto-iluminación (neón / pantallas / acentos)
	if (emission_strength > 0.005) {
		float pulse = (anim_speed > 0.001) ? (0.75 + 0.25 * sin(phase * 2.5)) : 1.0;
		rgb += emission_color.rgb * emission_strength * 0.55 * pulse;
	}

	// 5. Vidrio y transparencia Fresnel
	float alpha = col.a;
	if (glass_amount > 0.01) {
		float rim_g = clamp(abs(sin(band * 2.2)), 0.0, 1.0);
		rgb = mix(rgb, vec3(0.92, 0.97, 1.0), glass_amount * (0.20 + 0.38 * rim_g));
		alpha *= mix(1.0, 0.28 + 0.58 * rim_g, glass_amount);
	}

	// 6. Ruido y grano fino
	if (grain_amount > 0.005) {
		float g = (hash21(floor(v_local * (grain_scale / 64.0)) + vec2(floor(phase * 8.0), 0.0)) - 0.5) * grain_amount * 0.34;
		rgb += vec3(g);
	}

	COLOR = vec4(clamp(rgb, 0.0, 1.0), clamp(alpha, 0.0, 1.0));
}
