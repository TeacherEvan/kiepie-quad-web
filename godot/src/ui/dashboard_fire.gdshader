shader_type canvas_item;
render_mode blend_mix;

uniform float u_time = 2.4;
uniform float u_motion = 0.35;
uniform float u_intensity = 0.85;
uniform vec4 u_accent_tint : source_color = vec4(1.0, 0.52, 0.14, 1.0);
uniform float u_layer_mode = 0.0;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	mat2 rot = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	for (int i = 0; i < 3; i++) {
		v += a * vnoise(p);
		p = rot * p * 2.03 + vec2(17.1, 31.7);
		a *= 0.5;
	}
	return v;
}

float ember_layer(vec2 uv, float scale_x, float scale_y, float drift_t) {
	vec2 g = vec2(uv.x * scale_x, (1.0 - uv.y) * scale_y - drift_t);
	vec2 cell = floor(g);
	vec2 local = fract(g) - 0.5;
	float rnd = hash21(cell);
	if (rnd < 0.72) {
		return 0.0;
	}
	vec2 offset = vec2(hash21(cell + 3.1) - 0.5, hash21(cell + 7.7) - 0.5) * 0.58;
	float d = length(local - offset);
	float radius = mix(0.04, 0.11, hash21(cell + 11.3));
	return smoothstep(radius, 0.0, d) * smoothstep(0.72, 0.98, rnd);
}

void fragment() {
	vec2 uv = UV;
	float h = 1.0 - uv.y;
	float t = u_time * u_motion;
	float center_dist = abs(uv.x - 0.5) * 2.0;
	float flank = pow(center_dist, 1.65);

	// Sculpted static flame silhouette: tall glowing flanks + low bottom hearth.
	float lobes = sin(uv.x * 15.0 + 0.7) * 0.08 + sin(uv.x * 27.0 - 1.3) * 0.045;
	float shimmer = sin(t * 1.15 + uv.x * 6.0) * 0.015 * step(0.001, u_motion);
	float env_height = mix(0.38, 0.86, flank) + lobes + shimmer;

	float n1 = fbm(vec2(uv.x * 4.2, h * 2.6 - t * 0.14));
	float n2 = fbm(vec2(uv.x * 7.5 + n1 * 1.1, h * 4.4 - t * 0.24));
	float flame_field = (n1 * 0.56 + n2 * 0.44) + (env_height - h) * 1.35;

	float body = smoothstep(0.26, 0.92, flame_field) * smoothstep(env_height + 0.14, 0.02, h);
	float core = smoothstep(0.58, 1.08, flame_field) * smoothstep(env_height * 0.78, 0.0, h);

	// Keep upper-center calm for text readability on glass cards.
	float center_calm = mix(0.55, 1.0, smoothstep(0.15, 0.78, center_dist));
	body *= center_calm;
	core *= mix(0.65, 1.0, flank);

	// Blackbody fire palette blended subtly with the active vehicle's accent.
	vec3 c_deep = vec3(0.431, 0.071, 0.031);   // #6E1208
	vec3 c_ember = vec3(1.0, 0.337, 0.071);    // #FF5612
	vec3 c_gold = vec3(1.0, 0.667, 0.173);     // #FFAA2C
	vec3 c_core = vec3(1.0, 0.941, 0.722);     // #FFF0B8

	vec3 col = mix(c_deep, c_ember, smoothstep(0.08, 0.55, body));
	col = mix(col, c_gold, smoothstep(0.45, 0.95, body));
	col = mix(col, c_core, smoothstep(0.22, 0.88, core));
	col = mix(col, u_accent_tint.rgb, 0.24 * (1.0 - core * 0.7));

	float embers = ember_layer(uv, 26.0, 16.0, t * 0.18) * 0.85
			+ ember_layer(uv + vec2(0.37, 0.19), 42.0, 26.0, t * 0.26) * 0.60;
	embers *= smoothstep(0.02, 0.78, h) * smoothstep(0.96, 0.18, h) * mix(0.35, 1.0, flank);
	col += mix(c_gold, u_accent_tint.rgb, 0.25) * embers * 1.15;

	float alpha = clamp((body * 0.44 + core * 0.20 + embers * 0.24) * u_intensity, 0.0, 0.62);

	if (u_layer_mode > 0.5) {
		float veil_mask = smoothstep(0.16, 0.0, h) * mix(0.65, 1.0, flank);
		alpha = clamp((body * 0.34 + embers * 0.28) * veil_mask * u_intensity, 0.0, 0.24);
	}

	// OLED / 8-bit anti-banding dither.
	float dither = (hash21(FRAGCOORD.xy) - 0.5) * 0.008;
	col = clamp(col + dither, vec3(0.0), vec3(1.0));
	COLOR = vec4(col, alpha);
}
