shader_type canvas_item;
// Animated eldritch fog + drifting embers for the meta menus.
uniform vec4 tint : source_color = vec4(0.38, 0.14, 0.5, 1.0);
uniform vec4 tint2 : source_color = vec4(0.08, 0.35, 0.4, 1.0);
uniform float speed = 0.06;
uniform float fog_amount = 0.7;
uniform float mote_amount = 0.6;
uniform float vignette = 0.9;
uniform vec2 res = vec2(1280.0, 720.0);

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 5; i++) {
		v += a * noise(p);
		p = p * 2.03 + vec2(7.1, 3.7);
		a *= 0.5;
	}
	return v;
}

void fragment() {
	float t = TIME * speed;
	vec2 uv = UV;
	vec2 p = vec2(uv.x * res.x / res.y, uv.y);
	float q = fbm(p * 1.7 + vec2(t, -t * 0.6));
	float r = fbm(p * 2.4 + vec2(q * 1.6, q) - vec2(t * 0.8, 0.0));
	float fog = smoothstep(0.25, 0.95, r);
	vec3 base = mix(vec3(0.015, 0.012, 0.03), vec3(0.04, 0.03, 0.07), uv.y);
	vec3 col = base + mix(tint.rgb, tint2.rgb, q) * fog * fog_amount;
	// faint lighthouse-like beam sweeping from the top
	float beam = pow(max(0.0, sin(uv.x * 3.1 + sin(TIME * 0.12) * 2.2 + uv.y * 1.3)), 24.0) * (1.0 - uv.y) * 0.1;
	col += vec3(0.7, 0.55, 0.35) * beam;
	// drifting embers
	float motes = 0.0;
	for (int i = 0; i < 3; i++) {
		float fi = float(i);
		vec2 g = p * (7.0 + fi * 6.0);
		g.y += TIME * (0.25 + fi * 0.18);
		g.x += sin(TIME * 0.3 + fi) * 0.4;
		vec2 id = floor(g);
		vec2 f = fract(g) - 0.5;
		float h = hash(id + fi * 17.0);
		vec2 off = (vec2(hash(id * 1.3 + 3.0), hash(id * 2.7 + 5.0)) - 0.5) * 0.7;
		float d = length(f - off);
		float m = smoothstep(0.07, 0.0, d) * step(0.6, h);
		motes += m * (0.5 + 0.5 * sin(TIME * 2.0 + h * 40.0)) / (1.0 + fi);
	}
	col += vec3(0.95, 0.62, 0.3) * motes * mote_amount;
	float v = length((uv - 0.5) * vec2(1.15, 1.0) * 1.7);
	col *= 1.0 - vignette * smoothstep(0.4, 1.15, v);
	COLOR = vec4(col, 1.0);
}
