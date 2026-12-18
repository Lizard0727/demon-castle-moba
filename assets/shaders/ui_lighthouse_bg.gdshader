shader_type canvas_item;
// Title / boot backdrop (灯塔守夜): night fog over a dark sea, moon, a rotating lighthouse beam that
// sweeps across the fog and the water, moonlight on the waves, rising embers and a lightning flash.
// The castle, cliff, tower and tentacles are drawn on top by LighthouseScene (src/meta/widgets/lighthouse_scene.gd).
uniform vec2 res = vec2(1280.0, 720.0);
uniform vec2 lamp = vec2(0.105, 0.447);      // lighthouse lamp, UV
uniform vec2 moon = vec2(0.74, 0.2);
uniform float horizon = 0.672;
uniform float beam_speed = 0.45;             // turns of the lens per second / TAU
uniform float beam_len = 1.25;
uniform float flash = 0.0;                   // 0..1, set by the script for lightning
uniform float dim = 1.0;                     // boot screen runs a little darker
uniform float t_offset = 0.0;
uniform vec4 fog_a : source_color = vec4(0.36, 0.14, 0.5, 1.0);
uniform vec4 fog_b : source_color = vec4(0.08, 0.3, 0.38, 1.0);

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

// Light of the rotating beam at aspect-corrected point p (lamp at lp). c = cos(rotation): its sign is the side the
// beam points to, |c| how far it reaches (a beam turning towards the viewer gets short and bright).
float beam_at(vec2 p, vec2 lp, float c) {
	vec2 d = p - lp;
	if (d.x * c <= 0.0) {
		return 0.0;
	}
	float reach = abs(c) * beam_len + 0.02;
	float along = abs(d.x) / reach;
	float spread = 0.012 + abs(d.x) * 0.085;
	float off = d.y + abs(d.x) * 0.06;     // the beam tips slightly upwards
	float core = exp(-(off * off) / (spread * spread));
	return core * (1.0 - smoothstep(0.55, 1.0, along));
}

void fragment() {
	float t = TIME + t_offset;
	vec2 uv = UV;
	float asp = res.x / res.y;
	vec2 p = vec2(uv.x * asp, uv.y);
	vec2 lp = vec2(lamp.x * asp, lamp.y);
	float rot = t * beam_speed * 6.2831853;
	float c = cos(rot);
	float facing = max(0.0, sin(rot));     // > 0: the lens faces the viewer

	// sky + fog
	float q = fbm(p * 1.7 + vec2(t * 0.05, -t * 0.03));
	float r = fbm(p * 2.4 + vec2(q * 1.6, q) - vec2(t * 0.04, 0.0));
	float fog = smoothstep(0.25, 0.95, r);
	vec3 col = mix(vec3(0.015, 0.012, 0.03), vec3(0.045, 0.032, 0.075), uv.y);
	col += mix(fog_a.rgb, fog_b.rgb, q) * fog * 0.55;
	// moon + halo
	vec2 mp = vec2(moon.x * asp, moon.y);
	float md = length(p - mp);
	col += vec3(0.9, 0.74, 0.5) * exp(-md * md * 60.0) * 0.42;
	col += vec3(1.0, 0.93, 0.78) * smoothstep(0.032, 0.026, md) * (0.55 + 0.3 * fog);

	float sky = 1.0 - smoothstep(horizon - 0.004, horizon + 0.004, uv.y);
	// beam: brighter inside the fog, like light catching mist
	float b = beam_at(p, lp, c);
	col += vec3(0.98, 0.8, 0.46) * b * (0.22 + 0.5 * fog) * sky;

	// sea
	if (uv.y > horizon) {
		float depth = (uv.y - horizon) / (1.0 - horizon);
		float wv = fbm(vec2(p.x * 9.0 + t * 0.05, depth * 40.0 / (0.25 + depth) - t * 0.35));
		float wv2 = noise(vec2(p.x * 30.0 - t * 0.2, uv.y * 140.0 + t * 0.6));
		vec3 sea = mix(vec3(0.015, 0.02, 0.04), vec3(0.03, 0.045, 0.075), wv) * (1.0 - depth * 0.35);
		// moonlight column
		float colw = 0.022 + depth * 0.06;
		float mc = exp(-pow((p.x - mp.x) / colw, 2.0));
		sea += vec3(0.95, 0.75, 0.42) * mc * smoothstep(0.6, 0.78, wv * 0.55 + wv2 * 0.5) * (0.75 - depth * 0.35);
		sea += vec3(0.9, 0.75, 0.5) * mc * 0.04;
		// beam glints on the water on the side it points to
		float side = step(0.0, (p.x - lp.x) * c);
		float bw = exp(-pow((depth - 0.12) * 5.0, 2.0)) * side * (1.0 - smoothstep(0.0, abs(c) * beam_len, abs(p.x - lp.x)));
		sea += vec3(0.95, 0.8, 0.5) * bw * smoothstep(0.75, 0.9, wv2) * 0.3;
		col = mix(col, sea, smoothstep(horizon, horizon + 0.006, uv.y));
	}

	// lamp flare when the lens faces the viewer
	float ld = length(p - lp);
	col += vec3(1.0, 0.85, 0.55) * exp(-ld * ld * 900.0) * (0.35 + 1.2 * facing * facing);
	col += vec3(1.0, 0.75, 0.4) * exp(-ld * 22.0) * 0.18 * facing;
	col += vec3(1.0, 0.8, 0.5) * exp(-pow(p.y - lp.y, 2.0) * 9000.0) * exp(-abs(p.x - lp.x) * 3.0) * facing * facing * 0.35;

	// rising embers
	float motes = 0.0;
	for (int i = 0; i < 3; i++) {
		float fi = float(i);
		vec2 g = p * (7.0 + fi * 6.0);
		g.y += t * (0.22 + fi * 0.15);
		g.x += sin(t * 0.3 + fi) * 0.4;
		vec2 id = floor(g);
		vec2 f = fract(g) - 0.5;
		float h = hash(id + fi * 17.0);
		vec2 o = (vec2(hash(id * 1.3 + 3.0), hash(id * 2.7 + 5.0)) - 0.5) * 0.7;
		float m = smoothstep(0.05, 0.0, length(f - o)) * step(0.86, h);
		motes += m * (0.5 + 0.5 * sin(t * 2.0 + h * 40.0)) / (1.0 + fi);
	}
	col += vec3(0.95, 0.62, 0.3) * motes * 0.5 * (1.0 - smoothstep(horizon - 0.05, horizon + 0.05, uv.y) * 0.7);

	// lightning: the whole sky lights up cold for a moment
	col += vec3(0.55, 0.52, 0.85) * flash * (0.45 + 0.9 * fog) * (0.35 + 0.65 * sky);

	float v = length((uv - 0.5) * vec2(1.15, 1.0) * 1.7);
	col *= 1.0 - 0.85 * smoothstep(0.45, 1.2, v);
	COLOR = vec4(col * dim, 1.0);
}
