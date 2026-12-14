shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled;
// UI aim guide (range preview). A flat ground quad (vertex xz in -1..1, scaled by the node to `ext`) drawn from a signed
// distance field: faint fill + soft inner edge + thin crisp outline + dark halo (readable on light and dark floors).
// Deliberately NOT additive and has no glow / runes, so it cannot be mistaken for skill VFX (fx_ground.gdshader).
// shape: 0 disc, 1 rect (half extents ext), 2 cone (radius ext.x, half angle `half`, axis +z), 3 ring only
// style: 0 solid outline, 1 dashed outline, 2 dashed + thin inner ring (cast range), 3 dotted (out of range marker)
uniform int shape = 0;
uniform vec2 ext = vec2(1.0);   // quad half extents (node scale carries the same value)
uniform vec2 sz = vec2(1.0);    // shape half extents / radius (sz.x)
uniform float half_angle = 0.7;
uniform vec4 col : source_color = vec4(1.0);
uniform vec4 halo_col : source_color = vec4(0.04, 0.03, 0.06, 1.0);
uniform float fill_a = 0.1;
uniform float line_a = 0.6;
uniform float halo_a = 0.4;
uniform float line_w = 0.075;
uniform float soft = 0.5;
uniform float edge_boost = 0.85;
uniform int style = 0;
uniform float dash_len = 0.34;
uniform float dash_gap = 0.26;
uniform float inner_a = 0.22;
uniform float quality = 1.0;
uniform float opacity = 1.0;

varying vec2 lp;

void vertex() {
	lp = VERTEX.xz * ext;
}

float sd_pie(vec2 p, vec2 c, float r) {
	p.x = abs(p.x);
	float l = length(p) - r;
	float m = length(p - c * clamp(dot(p, c), 0.0, r));
	return max(l, m * sign(c.y * p.x - c.x * p.y));
}

void fragment() {
	float d;
	float arc = 0.0;
	float rad = sz.x;
	if (shape == 1) {
		vec2 q = abs(lp) - sz;
		d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0);
	} else if (shape == 2) {
		d = sd_pie(vec2(lp.x, lp.y), vec2(sin(half_angle), cos(half_angle)), sz.x);
	} else {
		d = length(lp) - rad;
	}
	float aa = max(fwidth(d), 0.001) * 1.2;
	float w = line_w;
	// outline centred just inside the boundary
	float ld = abs(d + w * 0.5);
	float line = 1.0 - smoothstep(w * 0.5 - aa * 0.5, w * 0.5 + aa, ld);
	float hal = 1.0 - smoothstep(w * 0.5 + 0.02, w * 1.5 + 0.06 + aa, ld);
	float dash = 1.0;
	if (style >= 1 && shape != 1) {
		float circ = 6.2831853 * max(rad, 0.5);
		float period = dash_len + dash_gap;
		float n = max(floor(circ / period), 6.0);
		float u = fract(atan(lp.y, lp.x) / 6.2831853 * n);
		float duty = style == 3 ? 0.3 : dash_len / period;
		dash = smoothstep(0.0, 0.04, u) * (1.0 - smoothstep(duty - 0.04, duty, u));
	} else if (style >= 1) {
		float t = (lp.x + lp.y) / (dash_len + dash_gap);
		dash = step(fract(t), dash_len / (dash_len + dash_gap));
	}
	line *= dash;
	float inside = 1.0 - smoothstep(-aa, 0.0, d);
	float edge = smoothstep(-soft, 0.0, d) * inside * edge_boost * quality;
	float fa = fill_a * inside * (1.0 + edge);
	float la = line_a * line;
	float ha = halo_a * hal * (1.0 - line) * dash * quality;
	float ia = 0.0;
	if (style == 2 && quality > 0.5) {
		float ir = abs(d + 0.28 + w * 0.5);
		ia = inner_a * (1.0 - smoothstep(w * 0.25, w * 0.5 + aa, ir)) * inside;
	}
	if (shape == 3) { fa = 0.0; }
	float a_col = clamp(fa + la + ia, 0.0, 1.0);
	float total = clamp(a_col + ha, 0.0, 1.0) * opacity;
	if (total < 0.004) { discard; }
	vec3 c = mix(halo_col.rgb, col.rgb, a_col / max(a_col + ha, 0.0001));
	ALBEDO = c;
	ALPHA = total;
}
